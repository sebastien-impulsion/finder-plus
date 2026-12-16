import FinderPlusKit
import AppKit
import ApplicationServices

/// Une fenêtre « Ouvrir » ou « Enregistrer » ouverte dans une app, et ce qu'on en sait.
struct DialogueOuvert {
    let pid: pid_t
    /// La feuille ou la fenêtre du dialogue.
    let element: AXUIElement
    /// La fenêtre qui la porte (la même si le dialogue est une fenêtre à part).
    let fenetre: AXUIElement
    let cadre: CGRect
    /// Place de la barre au repos, sur le menu « Où » et la recherche (nil : pas de place).
    var cadreBarre: CGRect?
    /// Nom affiché par le menu « Où » (« Documents »).
    var nomDossier: String?
    /// Chemin complet du dossier ouvert, quand on a pu le déduire.
    var chemin: String?
    /// Une autre feuille couvre le dialogue (« Aller au dossier »…) : la barre s'efface.
    var recouvert = false

    func memeAffichage(que autre: DialogueOuvert) -> Bool {
        CFEqual(element, autre.element) && cadre == autre.cadre && cadreBarre == autre.cadreBarre
            && nomDossier == autre.nomDossier && chemin == autre.chemin && recouvert == autre.recouvert
    }
}

/// Repère les fenêtres « Ouvrir » et « Enregistrer » de l'app au premier plan (sauf le Finder), par
/// l'Accessibilité, et les suit : place de la barre, dossier ouvert, recouvrement. Seules les feuilles et
/// les fenêtres de dialogue sont examinées, jamais une fenêtre ordinaire (une page de Chrome peut compter
/// des milliers d'éléments).
final class SuiviDialogues {
    /// Appelé à chaque changement : dialogue apparu, déplacé, changé de dossier, recouvert, ou fermé (nil).
    var surEtat: ((DialogueOuvert?) -> Void)?

    private(set) var dialogue: DialogueOuvert?
    /// Dossier vers lequel Finder+ vient d'envoyer le dialogue : sert si la liste est vide.
    var cheminAttendu: String?

    private var pid: pid_t = 0
    private var application: AXUIElement?
    private var observateur: AXObserver?
    private var evaluationPrevue = false
    /// Feuilles et fenêtres déjà examinées et écartées (alertes…), pour ne pas les reparcourir.
    private var ecartes: [AXUIElement] = []
    /// Éléments du dialogue suivi, et ceux qu'on observe.
    private var parties: (ou: AXUIElement?, recherche: AXUIElement?, fichiers: AXUIElement?)?
    private var observes: [(AXUIElement, String)] = []
    private var relectures = 0

    func demarrer(pid: pid_t) {
        if observateur != nil, pid == self.pid { prevoirEvaluation(); return }
        arreter()
        guard AXIsProcessTrusted() else { return }
        self.pid = pid
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        application = app
        var obs: AXObserver?
        let rappel: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let suivi = Unmanaged<SuiviDialogues>.fromOpaque(refcon).takeUnretainedValue()
            let n = notification as String
            // Un déplacement se suit vite ; le reste attend que la fenêtre ait fini de se construire.
            suivi.prevoirEvaluation(delai: n == kAXMovedNotification || n == kAXResizedNotification ? 0.02 : 0.15)
        }
        guard AXObserverCreate(pid, rappel, &obs) == .success, let obs else { return }
        observateur = obs
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification, kAXSheetCreatedNotification,
                  kAXFocusedUIElementChangedNotification] {
            AXObserverAddNotification(obs, app, n as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        prevoirEvaluation()
    }

    func arreter() {
        oublierObservations()
        if let obs = observateur {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        observateur = nil
        application = nil
        ecartes = []
        parties = nil
        cheminAttendu = nil
        pid = 0
        if dialogue != nil {
            dialogue = nil
            surEtat?(nil)
        }
    }

    func prevoirEvaluation(delai: TimeInterval = 0.15) {
        guard !evaluationPrevue else { return }
        evaluationPrevue = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delai) { [weak self] in
            self?.evaluationPrevue = false
            self?.evaluer()
        }
    }

    func evaluer() {
        guard let app = application else { return }
        guard let fenetre = valeur(app, kAXFocusedWindowAttribute).map({ $0 as! AXUIElement }) else { publier(nil); return }
        var candidats: [AXUIElement] = []
        for e in enfants(fenetre) where chaine(e, kAXRoleAttribute) == kAXSheetRole { candidats.append(e) }
        if Dialogue.candidate(role: chaine(fenetre, kAXRoleAttribute) ?? "", sousRole: chaine(fenetre, kAXSubroleAttribute),
                              identifiant: chaine(fenetre, kAXIdentifierAttribute), titre: chaine(fenetre, kAXTitleAttribute)) {
            candidats.append(fenetre)
        }
        if let d = dialogue, let meme = candidats.first(where: { CFEqual($0, d.element) }) {
            publier(lire(meme, fenetre: fenetre, precedent: d))
            return
        }
        // « Aller au dossier » ouvert par-dessus : le dialogue suivi est toujours là, mais recouvert.
        if let d = dialogue, valeur(d.element, kAXRoleAttribute) != nil, candidats.contains(where: { estDans($0, d.element) }) {
            var r = d
            r.recouvert = true
            publier(r)
            return
        }
        for c in candidats where !ecartes.contains(where: { CFEqual($0, c) }) {
            var budget = 300
            let a = apercu(c, profondeur: 4, budget: &budget)
            let oui = Dialogue.estPanneauFichiers(a)
            journal("dialogue \(oui ? "reconnu" : "écarté") (\(NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?")) : \(a.resume)")
            if oui {
                parties = nil
                cheminAttendu = nil
                publier(lire(c, fenetre: fenetre, precedent: nil))
                return
            }
            ecartes.append(c)
            if ecartes.count > 30 { ecartes.removeFirst() }
        }
        publier(nil)
    }

    private func publier(_ d: DialogueOuvert?) {
        let avant = dialogue
        dialogue = d
        if let d { observer(d) } else if avant != nil { oublierObservations(); parties = nil }
        switch (avant, d) {
        case (nil, nil): return
        case let (a?, b?) where a.memeAffichage(que: b): return
        default: surEtat?(d)
        }
    }

    // MARK: Lecture du dialogue

    private func lire(_ element: AXUIElement, fenetre: AXUIElement, precedent: DialogueOuvert?) -> DialogueOuvert? {
        guard let cadre = SuiviFinder.cadre(element) else { return nil }
        if parties == nil || precedent == nil { parties = trouverParties(element) }
        let ou = parties?.ou
        let nom = ou.flatMap { valeur($0, kAXValueAttribute) as? String }
        var d = DialogueOuvert(pid: pid, element: element, fenetre: fenetre, cadre: cadre)
        d.cadreBarre = Dialogue.cadreRepos(ou: ou.flatMap(SuiviFinder.cadre), recherche: parties?.recherche.flatMap(SuiviFinder.cadre))
        d.nomDossier = nom
        if let p = precedent, p.nomDossier == nom, let c = p.chemin {
            d.chemin = c
        } else {
            if precedent?.nomDossier != nom { relectures = 0 }
            d.chemin = cheminDuDossier(nom: nom)
            // La liste se remplit un peu après le changement de dossier : on relit, trois fois au plus
            // (un dossier vide ne donne jamais de chemin).
            if d.chemin == nil, relectures < 3 {
                relectures += 1
                prevoirEvaluation(delai: 0.4)
            }
        }
        d.recouvert = enfants(element).contains { chaine($0, kAXRoleAttribute) == kAXSheetRole }
            || enfants(fenetre).contains { chaine($0, kAXRoleAttribute) == kAXSheetRole && !CFEqual($0, element) }
        return d
    }

    /// Menu « Où », champ de recherche et liste des fichiers du dialogue.
    private func trouverParties(_ racine: AXUIElement) -> (ou: AXUIElement?, recherche: AXUIElement?, fichiers: AXUIElement?) {
        var ou: AXUIElement?, recherche: AXUIElement?, fichiers: AXUIElement?
        var file: [(AXUIElement, Int)] = [(racine, 0)]
        var i = 0
        while i < file.count, i < 400 {
            let (e, prof) = file[i]
            i += 1
            let role = chaine(e, kAXRoleAttribute) ?? ""
            let id = chaine(e, kAXIdentifierAttribute)
            if ou == nil, role == kAXPopUpButtonRole,
               id == "where popup" || ["où :", "où", "where:", "where"].contains((chaine(e, kAXTitleAttribute) ?? "").lowercased()) {
                ou = e
            }
            if recherche == nil, chaine(e, kAXSubroleAttribute) == kAXSearchFieldSubrole { recherche = e }
            if ["AXOutline", "AXBrowser", "AXList", "AXTable"].contains(role) {
                let description = (chaine(e, kAXDescriptionAttribute) ?? "").lowercased()
                if fichiers == nil, !description.contains("latérale"), !description.contains("sidebar") { fichiers = e }
                continue
            }
            if prof < 6 { file.append(contentsOf: enfants(e).map { ($0, prof + 1) }) }
        }
        return (ou, recherche, fichiers)
    }

    /// Dossier ouvert, déduit des adresses des fichiers listés (vérifiées par le nom du menu « Où »).
    private func cheminDuDossier(nom: String?) -> String? {
        guard let nom else { return nil }
        var lignes: [String] = []
        if let vue = parties?.fichiers {
            var budget = 600
            collecterAdresses(vue, profondeur: 0, budget: &budget, dans: &lignes)
        }
        if let c = Dialogue.dossierCourant(lignes: lignes, nomAffiche: nom) { return c }
        if let attendu = cheminAttendu, Dialogue.dossierCourant(lignes: [attendu + "/x"], nomAffiche: nom) != nil { return attendu }
        return nil
    }

    /// Adresses (AXURL) des premières lignes de la liste, en profondeur d'abord : on s'arrête à 40.
    private func collecterAdresses(_ e: AXUIElement, profondeur: Int, budget: inout Int, dans lignes: inout [String]) {
        guard budget > 0, lignes.count < 40, profondeur < 7 else { return }
        budget -= 1
        if let u = valeur(e, kAXURLAttribute), CFGetTypeID(u) == CFURLGetTypeID() {
            let url = (u as! URL) as NSURL
            if let chemin = (url.filePathURL ?? (url as URL)).path.removingPercentEncoding ?? url.path, !chemin.isEmpty {
                lignes.append(chemin.hasSuffix("/") && chemin.count > 1 ? String(chemin.dropLast()) : chemin)
            }
        }
        for enfant in enfants(e) {
            guard budget > 0, lignes.count < 40 else { break }
            collecterAdresses(enfant, profondeur: profondeur + 1, budget: &budget, dans: &lignes)
        }
    }

    // MARK: Observations propres au dialogue suivi

    private func observer(_ d: DialogueOuvert) {
        guard let obs = observateur else { return }
        var voulus: [(AXUIElement, String)] = [(d.element, kAXUIElementDestroyedNotification), (d.element, kAXMovedNotification),
                                               (d.element, kAXResizedNotification), (d.fenetre, kAXMovedNotification),
                                               (d.fenetre, kAXResizedNotification)]
        if let ou = parties?.ou { voulus.append((ou, kAXValueChangedNotification)) }
        let deja = voulus.allSatisfy { v in observes.contains { CFEqual($0.0, v.0) && $0.1 == v.1 } } && voulus.count == observes.count
        guard !deja else { return }
        oublierObservations()
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for (e, n) in voulus where AXObserverAddNotification(obs, e, n as CFString, refcon) == .success { observes.append((e, n)) }
    }

    private func oublierObservations() {
        if let obs = observateur {
            for (e, n) in observes { AXObserverRemoveNotification(obs, e, n as CFString) }
        }
        observes = []
    }

    // MARK: Accessibilité

    /// Relevé d'un élément et de ses enfants, borné en profondeur et en nombre d'éléments.
    private func apercu(_ e: AXUIElement, profondeur: Int, budget: inout Int) -> ApercuAX {
        budget -= 1
        let role = chaine(e, kAXRoleAttribute) ?? "?"
        var titre = chaine(e, kAXTitleAttribute)
        if titre?.isEmpty ?? true { titre = chaine(e, kAXDescriptionAttribute) }
        var a = ApercuAX(role: role, sousRole: chaine(e, kAXSubroleAttribute), identifiant: chaine(e, kAXIdentifierAttribute), titre: titre)
        // Le contenu d'une liste de fichiers ou d'une page web ne dit rien de plus : on n'y descend pas.
        guard profondeur > 0, budget > 0, !["AXOutline", "AXBrowser", "AXWebArea", "AXTable", "AXList"].contains(role) else { return a }
        for enfant in enfants(e) {
            guard budget > 0 else { break }
            a.enfants.append(apercu(enfant, profondeur: profondeur - 1, budget: &budget))
        }
        return a
    }

    /// Vrai si `e` est `cible` ou l'un de ses descendants directs (feuille posée sur le dialogue).
    private func estDans(_ e: AXUIElement, _ cible: AXUIElement) -> Bool {
        CFEqual(e, cible) || enfants(cible).contains { CFEqual($0, e) }
    }

    private func enfants(_ e: AXUIElement) -> [AXUIElement] { valeur(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    private func valeur(_ e: AXUIElement, _ attribut: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, attribut as CFString, &v) == .success ? v : nil
    }

    private func chaine(_ e: AXUIElement, _ attribut: String) -> String? { valeur(e, attribut) as? String }
}
