import FinderPlusKit
import AppKit
import Carbon.HIToolbox

/// Intercepte ⌘L pendant qu'une fenêtre du Finder est au premier plan, par un filtre d'événements
/// (CGEventTap, permission Accessibilité). Contrairement à un raccourci Carbon, il voit aussi les ⌘L
/// synthétiques envoyés par Naga Control (bouton 7 de la souris) : vérifié le 14 nov. 2026, un raccourci
/// Carbon ne se déclenche pas sur un événement posté par CGEventPost, un filtre si.
///
/// Le filtre tourne sur son propre fil, jamais sur le fil principal : toutes les frappes du Mac passent
/// par lui, et le fil principal attend parfois le Finder jusqu'à 3 s (Apple Events). Sur le fil principal,
/// chaque attente gelait le clavier entier.
/// Le filtre n'existe que tant qu'il est activé : aucun coût quand le Finder n'est pas devant.
final class FiltreClavier {
    var surCommandeL: (() -> Void)?

    /// Accédé depuis le fil principal (activer, désactiver) et depuis le fil du filtre (réactivation).
    private let verrou = NSLock()
    private var tap: CFMachPort?
    private var boucle: CFRunLoop?
    /// Seulement lu et écrit sur le fil du filtre.
    private var appuiRetenu = false

    var actif: Bool {
        verrou.lock(); defer { verrou.unlock() }
        return tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
    }

    @discardableResult
    func activer() -> Bool {
        verrou.lock()
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            verrou.unlock()
            return true
        }
        verrou.unlock()

        let masque = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: masque, callback: { _, type, evenement, refcon in
                                            guard let refcon else { return Unmanaged.passUnretained(evenement) }
                                            let filtre = Unmanaged<FiltreClavier>.fromOpaque(refcon).takeUnretainedValue()
                                            return filtre.traiter(type: type, evenement: evenement)
                                        }, userInfo: refcon) else {
            journal("filtre clavier impossible (Accessibilité ?)")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, t, 0)
        let pret = DispatchSemaphore(value: 0)
        var boucleDuFil: CFRunLoop?
        let fil = Thread {
            let rl = CFRunLoopGetCurrent()
            CFRunLoopAddSource(rl, source, .commonModes)
            boucleDuFil = rl
            pret.signal()
            // Rend la main quand on l'arrête (désactiver) ou quand le port est invalidé.
            CFRunLoopRun()
        }
        fil.name = "Finder+, filtre clavier"
        fil.qualityOfService = .userInteractive
        fil.start()
        pret.wait()

        verrou.lock()
        tap = t
        boucle = boucleDuFil
        verrou.unlock()
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    /// Supprime le filtre (et pas seulement le désactive) : plus aucun événement ne passe par Finder+.
    func desactiver() {
        verrou.lock()
        let t = tap
        let rl = boucle
        tap = nil
        boucle = nil
        verrou.unlock()
        if let t {
            CGEvent.tapEnable(tap: t, enable: false)
            CFMachPortInvalidate(t)
        }
        if let rl { CFRunLoopStop(rl) }
    }

    /// Appelé sur le fil du filtre. Ne doit jamais attendre quoi que ce soit.
    private func traiter(type: CGEventType, evenement: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            verrou.lock()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            verrou.unlock()
            appuiRetenu = false
            return Unmanaged.passUnretained(evenement)
        case .keyDown:
            // Nos propres frappes (⌘L rendu à l'app, pilotage d'« Aller au dossier ») passent.
            guard evenement.getIntegerValueField(.eventSourceUserData) != PiloteDialogue.marqueur,
                  Self.estCommandeL(evenement) else { return Unmanaged.passUnretained(evenement) }
            appuiRetenu = true
            if evenement.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                DispatchQueue.main.async { [weak self] in self?.surCommandeL?() }
            }
            return nil
        case .keyUp:
            guard appuiRetenu, evenement.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_L) else {
                return Unmanaged.passUnretained(evenement)
            }
            appuiRetenu = false
            return nil
        default:
            return Unmanaged.passUnretained(evenement)
        }
    }

    /// Renvoie ⌘L à l'app au premier plan, marqué pour que le filtre le laisse passer.
    static func reposterCommandeL() {
        let source = CGEventSource(stateID: .privateState)
        let code = PiloteDialogue.codeTouche(pour: "l") ?? CGKeyCode(kVK_ANSI_L)
        for bas in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: bas) else { continue }
            e.flags = .maskCommand
            e.setIntegerValueField(.eventSourceUserData, value: PiloteDialogue.marqueur)
            e.post(tap: .cghidEventTap)
        }
    }

    /// ⌘L seul (sans ⇧, ⌥ ni ⌃ ; verrouillage majuscules et fn tolérés).
    static func estCommandeL(_ e: CGEvent) -> Bool {
        Raccourci.estCommandeL(code: e.getIntegerValueField(.keyboardEventKeycode), drapeaux: e.flags)
    }
}
