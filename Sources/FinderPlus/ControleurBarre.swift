import FinderPlusKit
import FinderPlusUI
import AppKit

/// La barre posée sur la fenêtre Finder : affichage, édition, complétion, navigation.
final class ControleurBarre: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    private let vue = VueBarre(frame: NSRect(x: 0, y: 0, width: 400, height: 46))
    private let vueListe = VueSuggestions(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
    private lazy var panneau = PanneauFlottant(contenu: vue)
    private lazy var panneauListe = PanneauFlottant(contenu: vueListe)
    private let completeur = Completeur()
    private let recherche = RechercheSpotlight()
    /// Derniers résultats de recherche reçus, et la saisie qu'ils concernent.
    private var resultats: (saisie: String, candidats: [Candidat]) = ("", [])
    /// En recherche, la première ligne est surlignée d'office ; vrai tant que l'on n'a pas choisi soi-même.
    private var surligneAuto = false
    /// Entrée tapée avant l'arrivée des résultats : on ouvrira le premier dès qu'il arrive.
    private var validationEnAttente: (saisie: String, montrer: Bool)?
    private var moniteurClavier: Any?
    private let maison = NSHomeDirectory()
    private let nomDisque = (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? "Macintosh HD"

    var reglages = Reglages() {
        didSet {
            vue.filAriane = reglages.filAriane
            completeur.afficherCaches = reglages.dossiersCaches
            recherche.afficherCaches = reglages.dossiersCaches
        }
    }
    let pilote: PiloteFinder
    let suivi: SuiviFinder

    private(set) var cheminCourant: String?
    /// Fenêtre « Ouvrir » ou « Enregistrer » sur laquelle la barre est posée (nil : le Finder).
    private(set) var dialogue: DialogueOuvert? { didSet { vue.avis = dialogue == nil ? avis : nil } }
    /// Le fil d'Ariane montre le dossier d'un dialogue (à remplacer par celui du Finder au retour).
    private var afficheDialogue = false
    /// Prévient le suivi des dialogues du dossier visé, utile si la liste de ce dossier est vide.
    var surCheminAttendu: ((String) -> Void)?
    /// Dossier de départ des chemins relatifs et de la complétion : celui du Finder, ou celui du dialogue
    /// s'il est connu (sinon la maison).
    private var dossierCourant: String? { dialogue != nil ? dialogue?.chemin : cheminCourant }
    private var placement: Placement?
    /// Sans Accessibilité, la barre n'apparaît que le temps d'une édition.
    private var temporaire = false
    private var debutGlisser: (souris: NSPoint, fenetre: CGPoint, panneau: NSPoint)?

    var enEdition: Bool { vue.enEdition }
    var visible: Bool { panneau.isVisible }
    /// Permission manquante, montrée dans la barre du Finder (nil : tout est accordé). Jamais sur un dialogue,
    /// qui n'a besoin que de l'Accessibilité, forcément accordée pour qu'on le voie.
    var avis: String? { didSet { vue.avis = dialogue == nil ? avis : nil } }
    var surClicAvis: (() -> Void)? {
        get { vue.surClicAvis }
        set { vue.surClicAvis = newValue }
    }

    init(pilote: PiloteFinder, suivi: SuiviFinder) {
        self.pilote = pilote
        self.suivi = suivi
        super.init()
        vue.champ.delegate = self
        panneau.delegate = self
        vue.surDemandeEdition = { [weak self] in
            guard let self else { return }
            if let d = self.dialogue { self.editerDialogue(d) } else { self.editer() }
        }
        vue.surClicSegment = { [weak self] s in self?.naviguer(vers: s.chemin) }
        vue.surGlisser = { [weak self] debut, actuel in self?.glisser(debut: debut, actuel: actuel) }
        vue.surFinGlisser = { [weak self] in self?.debutGlisser = nil; self?.suivi.relire() }
        vue.surMenu = { [weak self] in self?.menuContextuel() }
        vueListe.surClic = { [weak self] i in self?.choisir(i) }
        recherche.surResultats = { [weak self] saisie, c, fin in self?.recevoir(saisie, c, fin: fin) }
        moniteurClavier = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.vue.enEdition else { return e }
            return self.raccourciEdition(e) ? nil : e
        }
    }

    // MARK: Position

    /// Pose la barre sur la fenêtre (cadre AX de la fenêtre et entrées de placement), ou la cache.
    func appliquer(_ etat: EtatFenetre?) {
        guard reglages.actif, let etat,
              let p = CalculPlacement.calculer(etat.entrees, mode: reglages.position,
                                               largeurMin: reglages.largeurMin, largeurMax: reglages.largeurMax) else {
            // Pendant l'édition, la barre a le clavier : le Finder peut alors ne plus signaler de fenêtre
            // focalisée. On garde la barre telle quelle jusqu'à la fin de l'édition.
            if vue.enEdition && reglages.actif { return }
            placement = nil
            if !temporaire { cacher() }
            return
        }
        placement = p
        temporaire = false
        poser(cadreAX: p.cadre)
    }

    /// Pendant un glisser de la fenêtre : on suit sans relire l'Accessibilité.
    func suivreEnDirect(fenetre: CGRect) {
        guard let p = placement, panneau.isVisible else { return }
        guard let cadre = p.suivre(fenetre: fenetre, largeurMin: reglages.largeurMin, largeurMax: reglages.largeurMax) else {
            panneau.orderOut(nil)
            return
        }
        poser(cadreAX: cadre)
    }

    private func poser(cadreAX: CGRect) {
        var r = Ecran.versCocoa(cadreAX).insetBy(dx: -VueBarre.marge, dy: -VueBarre.marge)
        r.origin.x += reglages.decalageX
        r.origin.y -= reglages.decalageY
        if panneau.frame != r { panneau.setFrame(r, display: true) }
        if !panneau.isVisible { panneau.orderFrontRegardless() }
        if panneauListe.isVisible { placerListe() }
    }

    func cacher() {
        if vue.enEdition { terminerEdition(rendreLaMain: false) }
        panneauListe.orderOut(nil)
        panneau.orderOut(nil)
        temporaire = false
    }

    // MARK: Dialogues « Ouvrir » et « Enregistrer »

    /// Pose la barre sur le dialogue (sur son menu « Où » et sa recherche), la met à jour, ou la retire (nil).
    func appliquerDialogue(_ d: DialogueOuvert?) {
        guard let d, reglages.actif else {
            guard dialogue != nil else { return }
            if vue.enEdition { terminerEdition(rendreLaMain: false) }
            dialogue = nil
            vueListe.dansDialogue = false
            panneauListe.orderOut(nil)
            panneau.orderOut(nil)
            temporaire = false
            return
        }
        dialogue = d
        vueListe.dansDialogue = true
        // Pendant la saisie, on ne touche à rien.
        guard !vue.enEdition else { return }
        afficheDialogue = true
        afficher(chemin: d.chemin, nom: d.nomDossier ?? "Dossier")
        guard !d.recouvert, let cadre = d.cadreBarre else {
            panneauListe.orderOut(nil)
            panneau.orderOut(nil)
            return
        }
        temporaire = false
        placement = nil
        poser(cadreAX: cadre)
    }

    /// Retour au Finder : la barre reprend le dossier du Finder.
    func quitterDialogue() {
        appliquerDialogue(nil)
        if afficheDialogue {
            afficheDialogue = false
            cheminCourant = nil
            mettreAJourDossier()
        }
    }

    // MARK: Dossier affiché

    func mettreAJourDossier() {
        guard !vue.enEdition else { return }
        if let e = pilote.etat() {
            afficher(chemin: e.chemin.map(Saisie.normaliser), nom: e.nom)
        } else {
            // Sans Apple Events, on montre au moins le titre de la fenêtre.
            afficher(chemin: nil, nom: suivi.etat?.titre)
        }
    }

    private func afficher(chemin: String?, nom: String?) {
        cheminCourant = chemin
        if let chemin {
            vue.titreSpecial = nil
            vue.segments = FilAriane.segments(chemin: chemin, maison: maison, nomDisqueSysteme: nomDisque)
            vue.cheminAbrege = Saisie.abreger(chemin, maison: maison)
            vue.icone = NSWorkspace.shared.icon(forFile: chemin)
        } else {
            vue.segments = []
            vue.titreSpecial = nom ?? "Finder"
            vue.icone = nil
        }
    }

    // MARK: Édition

    /// ⌘L ou clic dans la barre.
    func editer() {
        if !panneau.isVisible {
            // Pas de place dans la barre d'outils ou pas d'Accessibilité : barre temporaire sous la barre d'outils.
            guard let pid = applicationFinder()?.processIdentifier else { return }
            let fenetre = suivi.etat?.cadre ?? SuiviFinder.fenetreFinderSansAX(pid: pid)
            guard let fenetre else { NSSound.beep(); return }
            let e = suivi.etat?.entrees ?? EntreesPlacement(fenetre: fenetre, barreOutils: CGRect(x: fenetre.minX, y: fenetre.minY, width: fenetre.width, height: 52),
                                                            zoneTitre: nil, obstacles: [])
            guard let p = CalculPlacement.calculer(e, mode: .dessous, largeurMin: 120, largeurMax: reglages.largeurMax) else { NSSound.beep(); return }
            temporaire = true
            if cheminCourant == nil { mettreAJourDossier() }
            poser(cadreAX: p.cadre)
        }
        completeur.viderCache()
        if !vue.enEdition { vue.commencerEdition(texte: cheminCourant.map { Saisie.abreger($0, maison: maison) } ?? "") }
        panneau.autoriserClavier = true
        panneau.makeKeyAndOrderFront(nil)
        panneau.makeFirstResponder(vue.champ)
        vue.champ.currentEditor()?.selectAll(nil)
        vueListe.surligne = nil
        cacherListe()
    }

    /// ⌘L ou clic dans un dialogue « Ouvrir » ou « Enregistrer » : saisie dans la barre posée sur le dialogue,
    /// ou, faute de place, dans une barre temporaire en haut du dialogue.
    func editerDialogue(_ d: DialogueOuvert) {
        if vue.enEdition {
            vue.champ.currentEditor()?.selectAll(nil)
            return
        }
        dialogue = d
        vueListe.dansDialogue = true
        let posee = panneau.isVisible && !temporaire && d.cadreBarre != nil && !d.recouvert
        if !posee {
            temporaire = true
            vue.titreSpecial = nil
            vue.icone = nil
            poser(cadreAX: Dialogue.cadreBarre(fenetre: d.cadre, largeurMax: reglages.largeurMax))
        }
        completeur.viderCache()
        vue.commencerEdition(texte: d.chemin.map { Saisie.abreger($0, maison: maison) } ?? "")
        panneau.autoriserClavier = true
        panneau.makeKeyAndOrderFront(nil)
        panneau.makeFirstResponder(vue.champ)
        vue.champ.currentEditor()?.selectAll(nil)
        vueListe.surligne = nil
        cacherListe()
    }

    private func terminerEdition(rendreLaMain: Bool) {
        guard vue.enEdition else { return }
        recherche.annuler()
        resultats = ("", [])
        validationEnAttente = nil
        surligneAuto = false
        vue.terminerEdition()
        cacherListe()
        panneau.makeFirstResponder(nil)
        panneau.autoriserClavier = false
        if temporaire {
            temporaire = false
            panneau.orderOut(nil)
        } else if panneau.isVisible {
            // Le panneau rend le clavier : sorti puis remis devant, sans pouvoir redevenir actif.
            panneau.orderOut(nil)
            panneau.orderFrontRegardless()
        }
        if let d = dialogue {
            // Le dialogue reste suivi tant qu'il est ouvert : la barre posée dessus y reste.
            if rendreLaMain { PiloteDialogue.rendreLaMain(d) }
        } else if rendreLaMain {
            suivi.rendreLaMain()
        }
    }

    func annuler() {
        terminerEdition(rendreLaMain: true)
    }

    /// Entrée (ou ⌘Entrée si `montrer`) : la ligne surlignée, sinon le chemin tapé, sinon le premier
    /// résultat de recherche (attendu s'il n'est pas encore arrivé).
    private func valider(montrer: Bool = false) {
        let texte = vue.champ.stringValue
        let liste = vueListe.suggestions
        let tape = Saisie.interpreter(texte, dossierCourant: dossierCourant, maison: maison)
        var choix: Candidat?
        if panneauListe.isVisible, let i = vueListe.surligne, liste.candidats.indices.contains(i) { choix = liste.candidats[i] }
        // Ligne surlignée d'office : un chemin tapé qui existe vraiment passe avant.
        if let c = choix, surligneAuto, let tape, tape != c.chemin, FileManager.default.fileExists(atPath: tape) { choix = nil }
        if let c = choix { ouvrir(c, montrer: montrer); return }
        if let tape, FileManager.default.fileExists(atPath: tape) {
            if montrer { montrerDansFinder(tape) } else { naviguer(vers: tape) }
            return
        }
        let cle = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        if Recherche.estRecherche(texte), resultats.saisie != cle {
            validationEnAttente = (cle, montrer)
            recherche.chercher(cle, delai: 0)
            return
        }
        guard tape != nil else { annuler(); return }
        signalerErreur()
    }

    /// Ouvre un candidat : un dossier dans la fenêtre du Finder, une app la lance, un fichier s'ouvre
    /// avec son app. `montrer` : sélectionne l'élément dans la fenêtre du Finder à la place.
    private func ouvrir(_ c: Candidat, montrer: Bool) {
        if dialogue != nil { allerDansDialogue(c.chemin); return }
        if montrer { montrerDansFinder(c.chemin); return }
        switch c.genre {
        case .sousDossier, .dossier:
            naviguer(vers: c.chemin)
        case .application:
            terminerEdition(rendreLaMain: false)
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: c.chemin), configuration: NSWorkspace.OpenConfiguration()) { _, erreur in
                if let erreur { journal("lancer \(c.chemin) : \(erreur.localizedDescription)") }
            }
            journal("lancer : \(c.chemin)")
        case .fichier:
            guard FileManager.default.fileExists(atPath: c.chemin) else { signalerErreur(); return }
            terminerEdition(rendreLaMain: false)
            NSWorkspace.shared.open(URL(fileURLWithPath: c.chemin))
            journal("ouvrir : \(c.chemin)")
        }
    }

    /// Montre l'élément sélectionné dans son dossier, dans la fenêtre du Finder.
    private func montrerDansFinder(_ chemin: String) {
        if dialogue != nil { allerDansDialogue(chemin); return }
        guard FileManager.default.fileExists(atPath: chemin), pilote.aller(vers: chemin, estDossier: false) else {
            if vue.enEdition { signalerErreur() } else { NSSound.beep() }
            return
        }
        journal("montrer : \(chemin)")
        if vue.enEdition { terminerEdition(rendreLaMain: true) }
        afficher(chemin: (chemin as NSString).deletingLastPathComponent, nom: nil)
    }

    private func naviguer(vers chemin: String) {
        if dialogue != nil { allerDansDialogue(chemin); return }
        var estDossier: ObjCBool = false
        guard FileManager.default.fileExists(atPath: chemin, isDirectory: &estDossier) else {
            if vue.enEdition { signalerErreur() } else { NSSound.beep() }
            return
        }
        let paquet = (try? URL(fileURLWithPath: chemin).resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        let dossier = estDossier.boolValue && !paquet
        guard pilote.aller(vers: chemin, estDossier: dossier) else {
            if vue.enEdition { signalerErreur() } else { NSSound.beep() }
            return
        }
        journal("aller : \(chemin)")
        if vue.enEdition { terminerEdition(rendreLaMain: true) }
        afficher(chemin: dossier ? chemin : (chemin as NSString).deletingLastPathComponent, nom: nil)
    }

    /// Fait aller le dialogue vers ce dossier, ou y sélectionne ce fichier (Entrée l'ouvrira ensuite).
    private func allerDansDialogue(_ chemin: String) {
        var estDossier: ObjCBool = false
        guard let d = dialogue, FileManager.default.fileExists(atPath: chemin, isDirectory: &estDossier) else {
            if vue.enEdition { signalerErreur() } else { NSSound.beep() }
            return
        }
        let paquet = (try? URL(fileURLWithPath: chemin).resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        surCheminAttendu?(estDossier.boolValue && !paquet ? chemin : (chemin as NSString).deletingLastPathComponent)
        terminerEdition(rendreLaMain: false)
        PiloteDialogue.aller(vers: chemin, dans: d) { ok in
            if !ok { NSSound.beep() }
        }
    }

    private func signalerErreur() {
        vue.erreur = true
        let origine = panneau.frame.origin
        let pas: [CGFloat] = [-8, 8, -6, 6, -3, 3, 0]
        for (i, dx) in pas.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.035 * Double(i)) { [weak self] in
                self?.panneau.setFrameOrigin(NSPoint(x: origine.x + dx, y: origine.y))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in self?.vue.erreur = false }
    }

    // MARK: Complétion

    /// Sous-dossiers qui complètent la saisie ; si elle ressemble à un nom, suivis des résultats Spotlight.
    private func mettreAJourSuggestions(surligne: Int? = nil) {
        let texte = vue.champ.stringValue
        let locale = completeur.suggestions(pour: texte, dossierCourant: dossierCourant, maison: maison)
        let s: Suggestions
        if Recherche.estRecherche(texte) {
            let cle = texte.trimmingCharacters(in: .whitespacesAndNewlines)
            let termes = Recherche.termes(cle)
            recherche.chercher(cle)
            let locaux = Array(locale.candidats.prefix(6))
            let chemins = Set(locaux.map(\.chemin))
            // En attendant les résultats de la nouvelle saisie, on garde ceux de la précédente qui collent encore.
            let frais = resultats.saisie == cle
            let trouves = resultats.candidats.filter {
                !chemins.contains($0.chemin) && (frais || Recherche.plages(nom: $0.nom, termes: termes).count == termes.count)
            }
            s = Suggestions(base: locale.base, prefixe: locale.prefixe, candidats: locaux + trouves, termes: termes)
        } else {
            recherche.annuler()
            resultats = ("", [])
            s = locale
        }
        vueListe.suggestions = s
        if s.recherche, surligne == nil {
            vueListe.surligne = s.candidats.isEmpty ? nil : 0
            surligneAuto = true
        } else {
            vueListe.surligne = surligne
            surligneAuto = false
        }
        if s.candidats.isEmpty { cacherListe() } else { placerListe() }
    }

    private func recevoir(_ saisie: String, _ candidats: [Candidat], fin: Bool) {
        guard vue.enEdition, saisie == vue.champ.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        let liste = vueListe.suggestions.candidats
        let choisi = surligneAuto ? nil : vueListe.surligne.flatMap { liste.indices.contains($0) ? liste[$0].chemin : nil }
        resultats = (saisie, candidats)
        if let attente = validationEnAttente, attente.saisie == saisie {
            if let premier = candidats.first {
                validationEnAttente = nil
                ouvrir(premier, montrer: attente.montrer)
                return
            }
            if fin { validationEnAttente = nil; signalerErreur() }
        }
        mettreAJourSuggestions()
        if let choisi, let i = vueListe.suggestions.candidats.firstIndex(where: { $0.chemin == choisi }) {
            vueListe.surligne = i
            surligneAuto = false
        }
    }

    private func placerListe() {
        let capsule = panneau.frame.insetBy(dx: VueBarre.marge, dy: VueBarre.marge)
        let hauteur = VueSuggestions.hauteur(pour: vueListe.suggestions.candidats.count)
        let largeur = max(capsule.width, vueListe.suggestions.recherche ? 440 : 320) + 2 * VueSuggestions.marge
        let r = NSRect(x: capsule.minX - VueSuggestions.marge, y: capsule.minY - 4 + VueSuggestions.marge - hauteur, width: largeur, height: hauteur)
        panneauListe.setFrame(r, display: true)
        if !panneauListe.isVisible {
            panneauListe.orderFrontRegardless()
            panneau.addChildWindow(panneauListe, ordered: .above)
        }
    }

    private func cacherListe() {
        if panneauListe.parent != nil { panneau.removeChildWindow(panneauListe) }
        panneauListe.orderOut(nil)
    }

    private func choisir(_ i: Int) {
        guard vueListe.suggestions.candidats.indices.contains(i) else { return }
        ouvrir(vueListe.suggestions.candidats[i], montrer: NSEvent.modifierFlags.contains(.command))
    }

    /// Raccourcis ⌘ pendant l'édition. Finder+ n'a pas de menu Édition (app de barre des menus) : sans
    /// ceci, ⌘A, ⌘C, ⌘V, ⌘X et ⌘Z ne font rien dans le champ. ⌘Entrée montre dans le Finder au lieu
    /// d'ouvrir (le champ ne le distingue pas d'Entrée). Lettres lues selon la disposition du clavier (AZERTY).
    private func raccourciEdition(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
        guard mods.contains(.command) else { return false }
        if e.keyCode == 36 || e.keyCode == 76 { valider(montrer: true); return true }
        guard mods == .command || mods == [.command, .shift],
              let editeur = vue.champ.currentEditor() as? NSTextView else { return false }
        switch (e.charactersIgnoringModifiers ?? "").lowercased() {
        case "a": editeur.selectAll(nil)
        case "c": editeur.copy(nil)
        case "x": editeur.cut(nil)
        case "v": editeur.paste(nil)
        case "z": mods.contains(.shift) ? editeur.undoManager?.redo() : editeur.undoManager?.undo()
        default: return false
        }
        return true
    }

    private func mettreTexte(_ texte: String) {
        vue.champ.stringValue = texte
        if let editeur = vue.champ.currentEditor() {
            editeur.selectedRange = NSRange(location: (texte as NSString).length, length: 0)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        vue.erreur = false
        mettreAJourSuggestions()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selecteur: Selector) -> Bool {
        let n = vueListe.suggestions.candidats.count
        switch selecteur {
        case #selector(NSResponder.insertTab(_:)):
            if !panneauListe.isVisible { mettreAJourSuggestions() }
            let r = Completeur.tab(texte: vue.champ.stringValue, suggestions: vueListe.suggestions, surligne: vueListe.surligne)
            if r.texte != vue.champ.stringValue {
                mettreTexte(r.texte)
                mettreAJourSuggestions(surligne: r.surligne)
            } else if let s = r.surligne, panneauListe.isVisible {
                vueListe.surligne = s
            } else if vueListe.suggestions.candidats.isEmpty {
                NSSound.beep()
            }
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            return true
        case #selector(NSResponder.moveDown(_:)):
            if !panneauListe.isVisible { mettreAJourSuggestions(surligne: 0); return true }
            guard n > 0 else { return true }
            vueListe.surligne = min((vueListe.surligne ?? -1) + 1, n - 1)
            surligneAuto = false
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard panneauListe.isVisible, let s = vueListe.surligne else { return true }
            vueListe.surligne = s > 0 ? s - 1 : nil
            surligneAuto = false
            return true
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)):
            valider()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            if panneauListe.isVisible {
                recherche.annuler()
                validationEnAttente = nil
                cacherListe()
                vueListe.surligne = nil
                surligneAuto = false
            } else {
                annuler()
            }
            return true
        default:
            return false
        }
    }

    /// Un clic ailleurs (dans la fenêtre du Finder…) fait perdre le clavier : on annule l'édition.
    func windowDidResignKey(_ notification: Notification) {
        guard vue.enEdition else { return }
        terminerEdition(rendreLaMain: false)
    }

    // MARK: Glisser la barre = déplacer la fenêtre du Finder

    private func glisser(debut: NSPoint, actuel: NSPoint) {
        // Sur un dialogue, la barre ne déplace rien (une feuille suit sa fenêtre).
        guard dialogue == nil, let cadre = suivi.etat?.cadre else { return }
        if debutGlisser == nil { debutGlisser = (debut, cadre.origin, panneau.frame.origin) }
        guard let d = debutGlisser else { return }
        let dx = actuel.x - d.souris.x
        let dy = actuel.y - d.souris.y
        suivi.deplacerFenetre(vers: CGPoint(x: d.fenetre.x + dx, y: d.fenetre.y - dy))
        panneau.setFrameOrigin(NSPoint(x: d.panneau.x + dx, y: d.panneau.y + dy))
    }

    private func menuContextuel() -> NSMenu {
        let menu = NSMenu()
        let modifier = NSMenuItem(title: "Modifier le chemin (⌘L)", action: #selector(menuModifier), keyEquivalent: "")
        modifier.target = self
        menu.addItem(modifier)
        let copier = NSMenuItem(title: "Copier le chemin", action: #selector(menuCopier), keyEquivalent: "")
        copier.target = self
        copier.isEnabled = cheminCourant != nil
        menu.addItem(copier)
        return menu
    }

    @objc private func menuModifier() { editer() }

    @objc private func menuCopier() {
        guard let c = cheminCourant else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(c, forType: .string)
    }
}
