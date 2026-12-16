import FinderPlusKit
import AppKit
import ApplicationServices

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ identifiant: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Ce qu'on sait de la fenêtre Finder au premier plan.
struct EtatFenetre {
    let element: AXUIElement
    let cadre: CGRect
    let entrees: EntreesPlacement
    let identifiant: CGWindowID?
    let titre: String?
}

/// Suit la fenêtre du Finder au premier plan par l'Accessibilité (AXObserver), seulement quand le Finder
/// est actif. Pendant un glisser à la souris, un sondage léger de la position réelle (CGWindowList, 60 Hz)
/// prend le relais, car l'Accessibilité ne signale souvent le déplacement qu'à la fin.
final class SuiviFinder {
    /// Fenêtre à suivre (nil : rien à afficher, par ex. bureau, fenêtre Infos, Coup d'œil, plein écran).
    var surEtat: ((EtatFenetre?) -> Void)?
    /// La fenêtre a pu changer de dossier (titre changé, autre fenêtre, onglet…).
    var surChangementDossier: (() -> Void)?
    /// Position en direct pendant un glisser : cadre réel de la fenêtre.
    var surDeplacementDirect: ((CGRect) -> Void)?

    private var pid: pid_t = 0
    private var application: AXUIElement?
    private var observateur: AXObserver?
    private var fenetreObservee: AXUIElement?
    private var relecturePrevue = false
    private var dossierPrevu = false
    private var moniteurSouris: Any?
    private var minuterie: Timer?
    private var dernierCadreDirect: CGRect?
    private(set) var etat: EtatFenetre?

    var actif: Bool { observateur != nil }

    static var accessibiliteAccordee: Bool { AXIsProcessTrusted() }

    func demarrer(pid: pid_t) {
        if actif, pid == self.pid { relire(); return }
        arreter()
        guard Self.accessibiliteAccordee else { return }
        self.pid = pid
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        application = app
        var obs: AXObserver?
        let rappel: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            Unmanaged<SuiviFinder>.fromOpaque(refcon).takeUnretainedValue().recevoir(notification as String)
        }
        guard AXObserverCreate(pid, rappel, &obs) == .success, let obs else { journal("AXObserverCreate a échoué"); return }
        observateur = obs
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification,
                  kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowMiniaturizedNotification,
                  kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification] {
            AXObserverAddNotification(obs, app, n as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        moniteurSouris = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in self?.debutClic() }
        relire()
        prevoirDossier()
    }

    /// Lecture ponctuelle sans observateur (mode diagnostic).
    func lireUneFois(pid: pid_t) -> EtatFenetre? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        application = app
        defer { application = nil }
        return lireEtat()
    }

    func arreter() {
        if let obs = observateur {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        observateur = nil
        application = nil
        fenetreObservee = nil
        if let m = moniteurSouris { NSEvent.removeMonitor(m) }
        moniteurSouris = nil
        minuterie?.invalidate()
        minuterie = nil
        etat = nil
    }

    private func recevoir(_ notification: String) {
        switch notification {
        case kAXTitleChangedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification:
            prevoirRelecture()
            prevoirDossier()
        case kAXUIElementDestroyedNotification:
            prevoirRelecture()
            prevoirDossier()
        default:
            prevoirRelecture()
        }
    }

    private func prevoirRelecture() {
        guard !relecturePrevue else { return }
        relecturePrevue = true
        DispatchQueue.main.async { [weak self] in
            self?.relecturePrevue = false
            self?.relire()
        }
    }

    private func prevoirDossier() {
        guard !dossierPrevu else { return }
        dossierPrevu = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.dossierPrevu = false
            self?.surChangementDossier?()
        }
    }

    func relire() {
        let nouvel = lireEtat()
        if let e = nouvel, fenetreObservee.map({ !CFEqual($0, e.element) }) ?? true {
            observer(fenetre: e.element)
        }
        etat = nouvel
        surEtat?(nouvel)
    }

    /// Notifications propres à la fenêtre suivie (titre, fermeture), réinscrites à chaque changement de fenêtre.
    private func observer(fenetre: AXUIElement) {
        guard let obs = observateur else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        if let ancienne = fenetreObservee {
            for n in [kAXTitleChangedNotification, kAXUIElementDestroyedNotification, kAXMovedNotification, kAXResizedNotification] {
                AXObserverRemoveNotification(obs, ancienne, n as CFString)
            }
        }
        for n in [kAXTitleChangedNotification, kAXUIElementDestroyedNotification, kAXMovedNotification, kAXResizedNotification] {
            AXObserverAddNotification(obs, fenetre, n as CFString, refcon)
        }
        fenetreObservee = fenetre
    }

    // MARK: Lecture Accessibilité

    private func lireEtat() -> EtatFenetre? {
        guard let app = application,
              let fenetre = valeur(app, kAXFocusedWindowAttribute).map({ $0 as! AXUIElement }),
              chaine(fenetre, kAXRoleAttribute) == kAXWindowRole,
              chaine(fenetre, kAXSubroleAttribute) == kAXStandardWindowSubrole,
              (valeur(fenetre, kAXMinimizedAttribute) as? Bool) != true,
              (valeur(fenetre, "AXFullScreen") as? Bool) != true,
              let cadre = Self.cadre(fenetre) else { return nil }
        let enfants = valeur(fenetre, kAXChildrenAttribute) as? [AXUIElement] ?? []
        // Sans barre d'outils, ce n'est pas une fenêtre de navigation (fenêtre Infos…) ou elle est masquée.
        guard let barre = enfants.first(where: { chaine($0, kAXRoleAttribute) == kAXToolbarRole }),
              let cadreBarre = Self.cadre(barre) else { return nil }
        var obstacles: [CGRect] = []
        for bouton in [kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute] {
            if let b = valeur(fenetre, bouton), let r = Self.cadre(b as! AXUIElement) { obstacles.append(r) }
        }
        collecterControles(barre, profondeur: 0, dans: &obstacles)
        var zoneTitre: CGRect?
        if let t = valeur(fenetre, "AXTitleUIElement") { zoneTitre = Self.cadre(t as! AXUIElement) }
        if zoneTitre == nil,
           let t = enfants.first(where: { chaine($0, kAXRoleAttribute) == kAXStaticTextRole }) { zoneTitre = Self.cadre(t) }
        var identifiant: CGWindowID = 0
        let id = _AXUIElementGetWindow(fenetre, &identifiant) == .success ? identifiant : nil
        return EtatFenetre(element: fenetre, cadre: cadre,
                           entrees: EntreesPlacement(fenetre: cadre, barreOutils: cadreBarre, zoneTitre: zoneTitre, obstacles: obstacles),
                           identifiant: id, titre: chaine(fenetre, kAXTitleAttribute))
    }

    private static let rolesControles: Set<String> = [kAXButtonRole, kAXMenuButtonRole, kAXPopUpButtonRole, kAXRadioButtonRole,
                                                      kAXCheckBoxRole, kAXTextFieldRole, kAXStaticTextRole, kAXSliderRole,
                                                      kAXComboBoxRole, kAXImageRole]

    /// Les contrôles « feuilles » de la barre d'outils (les espaces flexibles ne sont pas des obstacles).
    private func collecterControles(_ element: AXUIElement, profondeur: Int, dans liste: inout [CGRect]) {
        guard profondeur < 5, let enfants = valeur(element, kAXChildrenAttribute) as? [AXUIElement] else { return }
        for e in enfants {
            if let role = chaine(e, kAXRoleAttribute), Self.rolesControles.contains(role) {
                if let r = Self.cadre(e), r.width > 0 { liste.append(r) }
            } else {
                collecterControles(e, profondeur: profondeur + 1, dans: &liste)
            }
        }
    }

    private func valeur(_ e: AXUIElement, _ attribut: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, attribut as CFString, &v) == .success ? v : nil
    }

    private func chaine(_ e: AXUIElement, _ attribut: String) -> String? { valeur(e, attribut) as? String }

    static func cadre(_ e: AXUIElement) -> CGRect? {
        var p: AnyObject?, s: AnyObject?
        guard AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &s) == .success,
              let p, let s else { return nil }
        var point = CGPoint.zero, taille = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &point)
        AXValueGetValue(s as! AXValue, .cgSize, &taille)
        return CGRect(origin: point, size: taille)
    }

    // MARK: Glisser en direct

    private func debutClic() {
        guard etat?.identifiant != nil, minuterie == nil else { return }
        dernierCadreDirect = nil
        let m = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.sonder() }
        RunLoop.main.add(m, forMode: .common)
        minuterie = m
    }

    private func sonder() {
        guard NSEvent.pressedMouseButtons & 1 != 0, let id = etat?.identifiant, let cadre = Self.cadreServeur(id) else {
            minuterie?.invalidate()
            minuterie = nil
            if dernierCadreDirect != nil { relire() }
            return
        }
        if cadre != (dernierCadreDirect ?? etat?.cadre) {
            dernierCadreDirect = cadre
            surDeplacementDirect?(cadre)
        }
    }

    /// Cadre réel d'une fenêtre selon le serveur de fenêtres (aucune permission nécessaire).
    static func cadreServeur(_ id: CGWindowID) -> CGRect? {
        guard let infos = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let bornes = infos.first?[kCGWindowBounds as String] as! CFDictionary? else { return nil }
        return CGRect(dictionaryRepresentation: bornes)
    }

    /// Sans Accessibilité : la fenêtre Finder la plus en avant selon le serveur de fenêtres.
    static func fenetreFinderSansAX(pid: pid_t) -> CGRect? {
        guard let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for i in infos where (i[kCGWindowOwnerPID as String] as? pid_t) == pid && (i[kCGWindowLayer as String] as? Int) == 0 {
            if let b = i[kCGWindowBounds as String] as! CFDictionary?, let r = CGRect(dictionaryRepresentation: b), r.width > 200, r.height > 150 { return r }
        }
        return nil
    }

    // MARK: Rendre la main au Finder, déplacer sa fenêtre

    func rendreLaMain() {
        guard let app = application, let fenetre = etat?.element else {
            applicationFinder()?.activate()
            return
        }
        AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(fenetre, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(fenetre, kAXRaiseAction as CFString)
    }

    func deplacerFenetre(vers origine: CGPoint) {
        guard let fenetre = etat?.element else { return }
        var p = origine
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(fenetre, kAXPositionAttribute as CFString, v) }
    }
}
