import FinderPlusKit
import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class DelegueApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var element: NSStatusItem!
    private let pilote = PiloteFinder()
    private let suivi = SuiviFinder()
    private let suiviDialogues = SuiviDialogues()
    private lazy var barre = ControleurBarre(pilote: pilote, suivi: suivi)
    private var reglages = Reglages()
    private var erreurReglages: String?
    private var idRaccourci: UInt32?
    private let filtre = FiltreClavier()
    private var finderActif = false
    /// Dernier état connu de l'Accessibilité (sa perte ou son octroi relance le suivi).
    private var accessibilite = false
    /// Sonde l'Accessibilité toutes les 2 s tant qu'elle manque, pour que la barre apparaisse dès qu'elle est accordée.
    private var minuteriePermissions: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        (reglages, erreurReglages) = Reglages.charger()
        barre.reglages = reglages

        element = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        element.menu = menu
        mettreAJourIcone()

        suivi.surEtat = { [weak self] etat in self?.etatFenetre(etat) }
        suivi.surChangementDossier = { [weak self] in self?.barre.mettreAJourDossier() }
        suivi.surDeplacementDirect = { [weak self] cadre in self?.barre.suivreEnDirect(fenetre: cadre) }
        filtre.surCommandeL = { [weak self] in self?.commandeL() }
        suiviDialogues.surEtat = { [weak self] d in self?.dialogueChange(d) }
        barre.surCheminAttendu = { [weak self] c in self?.suiviDialogues.cheminAttendu = c }
        barre.surClicAvis = { [weak self] in self?.reglerPermissionManquante() }

        let centre = NSWorkspace.shared.notificationCenter
        centre.addObserver(self, selector: #selector(appActivee(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        centre.addObserver(self, selector: #selector(appQuittee(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)

        pilote.verifierPermission()
        accessibilite = SuiviFinder.accessibiliteAccordee
        journal("démarrée ; \(etatPermissions)")
        pilote.surChangement = { [weak self] _ in
            guard let self else { return }
            journal("permissions : \(self.etatPermissions)")
            self.permissionsChangees()
        }
        permissionsChangees()
        if let app = NSWorkspace.shared.frontmostApplication { basculer(app) }
    }

    // MARK: Permissions

    private var etatPermissions: String {
        "Accessibilité \(accessibilite ? "accordée" : "absente"), pilotage du Finder \(pilote.permission)"
    }

    /// Accessibilité accordée ou retirée pendant que Finder+ tourne : on repart de zéro sur l'app au premier
    /// plan, sans attendre un changement d'app. Vrai si c'était le cas.
    @discardableResult
    private func verifierAccessibilite() -> Bool {
        let ax = SuiviFinder.accessibiliteAccordee
        // Pendant une saisie, on ne retire pas la barre sous les doigts : la prochaine vérification s'en chargera.
        guard ax != accessibilite, !barre.enEdition else { return false }
        accessibilite = ax
        journal("permissions : \(etatPermissions)")
        finderActif = false
        suivi.arreter()
        suiviDialogues.arreter()
        barre.cacher()
        retirerRaccourci()
        permissionsChangees()
        if let app = NSWorkspace.shared.frontmostApplication { basculer(app) }
        return true
    }

    /// Icône du menu, pastille de la barre et sondage, selon les permissions.
    private func permissionsChangees() {
        mettreAJourIcone()
        if !accessibilite {
            barre.avis = "Autoriser l'Accessibilité"
        } else if pilote.permission == .aDemander || pilote.permission == .refusee {
            barre.avis = "Autoriser le pilotage du Finder"
        } else {
            barre.avis = nil
        }
        if accessibilite {
            minuteriePermissions?.invalidate()
            minuteriePermissions = nil
        } else if minuteriePermissions == nil {
            let m = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.verifierAccessibilite() }
            m.tolerance = 1
            minuteriePermissions = m
        }
    }

    /// Clic sur la pastille de la barre : la permission qui manque, dans l'ordre où elles comptent.
    private func reglerPermissionManquante() {
        if !SuiviFinder.accessibiliteAccordee { demanderAccessibilite() }
        else if pilote.permission == .refusee { ouvrirReglagesAutomatisation() }
        else { demanderFinder() }
    }

    // MARK: Finder au premier plan ou non

    @objc private func appActivee(_ n: Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if verifierAccessibilite() { return }
        basculer(app)
    }

    @objc private func appQuittee(_ n: Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == bundleFinder else { return }
        finderActif = false
        suivi.arreter()
        barre.cacher()
        retirerRaccourci()
    }

    private func basculer(_ app: NSRunningApplication) {
        // Notre propre panneau ne rend jamais Finder+ active ; si elle l'est (menu, réglages), on se cache.
        guard app.bundleIdentifier == bundleFinder, reglages.actif else {
            if finderActif || barre.visible {
                finderActif = false
                suivi.arreter()
                barre.cacher()
                retirerRaccourci()
            }
            // Autre app : on guette ses fenêtres « Ouvrir » et « Enregistrer ».
            if reglages.actif, reglages.dialogues, app.processIdentifier != getpid(), SuiviFinder.accessibiliteAccordee {
                suiviDialogues.demarrer(pid: app.processIdentifier)
            } else {
                suiviDialogues.arreter()
            }
            return
        }
        suiviDialogues.arreter()
        finderActif = true
        barre.quitterDialogue()
        if SuiviFinder.accessibiliteAccordee {
            suivi.demarrer(pid: app.processIdentifier)
        } else {
            // Sans Accessibilité : pas de barre permanente, mais ⌘L ouvre une barre temporaire.
            barre.mettreAJourDossier()
            enregistrerRaccourci()
        }
    }

    private func etatFenetre(_ etat: EtatFenetre?) {
        guard finderActif else { return }
        barre.appliquer(etat)
        // ⌘L n'est pris au Finder que si une fenêtre de navigation est au premier plan :
        // sur le bureau, « Créer un alias » garde son raccourci.
        if etat != nil { enregistrerRaccourci() } else if !barre.enEdition { retirerRaccourci() }
    }

    /// Une fenêtre « Ouvrir » ou « Enregistrer » apparaît ou disparaît dans l'app au premier plan.
    private func dialogueChange(_ d: DialogueOuvert?) {
        guard !finderActif else { return }
        barre.appliquerDialogue(d)
        if d != nil { enregistrerRaccourci() } else if !barre.enEdition { retirerRaccourci() }
    }

    /// ⌘L capté : barre du Finder, ou barre dans le dialogue. Si le dialogue s'est fermé sans qu'on le
    /// voie, ⌘L est rendu à l'app (dans Chrome : sa barre d'adresse).
    private func commandeL() {
        if finderActif { barre.editer(); return }
        suiviDialogues.evaluer()
        if let d = suiviDialogues.dialogue {
            barre.editerDialogue(d)
            return
        }
        retirerRaccourci()
        FiltreClavier.reposterCommandeL()
    }

    /// ⌘L : par le filtre d'événements si l'Accessibilité est accordée (il voit aussi le ⌘L de la Naga),
    /// sinon par un raccourci Carbon (clavier seulement).
    private func enregistrerRaccourci() {
        if SuiviFinder.accessibiliteAccordee {
            if idRaccourci != nil { retirerCarbon() }
            if !filtre.actif, !filtre.activer() { enregistrerCarbon() }
        } else {
            enregistrerCarbon()
        }
    }

    private func enregistrerCarbon() {
        guard idRaccourci == nil else { return }
        idRaccourci = CentreRaccourcis.partage.enregistrer(code: UInt32(kVK_ANSI_L), modificateurs: UInt32(cmdKey)) { [weak self] in
            self?.commandeL()
        }
        if idRaccourci == nil { journal("⌘L n'a pas pu être enregistré") }
    }

    private func retirerCarbon() {
        if let id = idRaccourci { CentreRaccourcis.partage.retirer(id) }
        idRaccourci = nil
    }

    private func retirerRaccourci() {
        filtre.desactiver()
        retirerCarbon()
    }

    // MARK: Menu de la barre des menus

    private var problemes: Bool {
        !SuiviFinder.accessibiliteAccordee || pilote.permission != .autorisee || erreurReglages != nil
    }

    private func mettreAJourIcone() {
        let nom = problemes ? "exclamationmark.triangle" : "rectangle.and.pencil.and.ellipsis"
        let image = NSImage(systemSymbolName: nom, accessibilityDescription: "Finder+")
        image?.isTemplate = true
        element.button?.image = image
        element.button?.toolTip = "Finder+ : barre d'adresse du Finder (⌘L)"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        verifierAccessibilite()
        pilote.verifierPermission()
        mettreAJourIcone()
        menu.removeAllItems()

        let actif = ajouter(menu, "Barre d'adresse active", #selector(basculerActif))
        actif.state = reglages.actif ? .on : .off
        menu.addItem(.separator())

        if SuiviFinder.accessibiliteAccordee {
            info(menu, "✓ Accessibilité accordée (suivi de la fenêtre)")
        } else {
            ajouter(menu, "⚠︎ Autoriser l'Accessibilité…", #selector(demanderAccessibilite))
        }
        switch pilote.permission {
        case .autorisee: info(menu, "✓ Pilotage du Finder autorisé")
        case .aDemander, .inconnue: ajouter(menu, "⚠︎ Autoriser le pilotage du Finder…", #selector(demanderFinder))
        case .refusee: ajouter(menu, "⚠︎ Pilotage du Finder refusé, ouvrir les réglages…", #selector(ouvrirReglagesAutomatisation))
        }
        if let erreurReglages { info(menu, "⚠︎ \(erreurReglages)") }
        menu.addItem(.separator())

        info(menu, "⌘L dans le Finder : modifier le chemin ou chercher")
        if reglages.dialogues { info(menu, "⌘L dans une fenêtre Ouvrir ou Enregistrer : y aller") }
        info(menu, "Tab compléter, ↑↓ choisir, Entrée ouvrir, Échap annuler")
        info(menu, "Clic sur un dossier du chemin pour y aller")
        menu.addItem(.separator())

        ajouter(menu, "Ouvrir reglages.json", #selector(ouvrirFichierReglages))
        ajouter(menu, "Recharger les réglages", #selector(rechargerReglages))
        let demarrage = ajouter(menu, "Ouvrir à l'ouverture de session", #selector(basculerDemarrage))
        demarrage.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        ajouter(menu, "Quitter Finder+", #selector(quitter))
    }

    @discardableResult
    private func ajouter(_ menu: NSMenu, _ titre: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: titre, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    private func info(_ menu: NSMenu, _ titre: String) {
        let item = NSMenuItem(title: titre, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @objc private func basculerActif() {
        reglages.actif.toggle()
        enregistrerReglages()
        if reglages.actif, let app = NSWorkspace.shared.frontmostApplication { basculer(app) }
        else { finderActif = false; suivi.arreter(); suiviDialogues.arreter(); barre.cacher(); retirerRaccourci() }
    }

    @objc private func demanderAccessibilite() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard !AXIsProcessTrustedWithOptions(options) else { return }
        journal("Accessibilité demandée")
        // macOS ne pose sa question qu'une fois : dès que Finder+ figure dans la liste, même décochée (c'est le cas
        // dès son premier lancement, et après chaque changement d'identifiant), plus rien ne s'affiche. On ouvre
        // donc la page où la cocher.
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func demanderFinder() {
        // Le changement de permission est journalisé et affiché par pilote.surChangement.
        pilote.demanderPermission { [weak self] p in
            if p == .refusee { self?.ouvrirReglagesAutomatisation() }
        }
    }

    @objc private func ouvrirReglagesAutomatisation() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    @objc private func ouvrirFichierReglages() {
        if !FileManager.default.fileExists(atPath: Reglages.fichier.path) { try? reglages.enregistrer() }
        NSWorkspace.shared.open(Reglages.fichier)
    }

    @objc private func rechargerReglages() {
        (reglages, erreurReglages) = Reglages.charger()
        barre.reglages = reglages
        mettreAJourIcone()
        if let app = NSWorkspace.shared.frontmostApplication { basculer(app) }
    }

    private func enregistrerReglages() {
        do { try reglages.enregistrer() } catch { journal("réglages non enregistrés : \(error.localizedDescription)") }
        barre.reglages = reglages
    }

    @objc private func basculerDemarrage() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            journal("ouverture de session : \(error.localizedDescription)")
        }
    }

    @objc private func quitter() { NSApp.terminate(nil) }
}
