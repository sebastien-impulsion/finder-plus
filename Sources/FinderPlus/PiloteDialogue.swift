import AppKit
import ApplicationServices
import Carbon

/// Fait aller une fenêtre « Ouvrir » ou « Enregistrer » vers un dossier, ou y sélectionne un fichier.
/// Aucune app ne laisse piloter ces fenêtres de l'extérieur ; toutes ont en revanche « Aller au dossier »
/// (⇧⌘G). Finder+ l'ouvre, y tape le chemin et valide, comme Alfred ou LaunchBar.
/// Le pilotage se fait hors du fil principal (on attend que la feuille « Aller au dossier » apparaisse),
/// sauf la lecture de la disposition du clavier : macOS 26 tue l'app si on la lit ailleurs.
enum PiloteDialogue {
    /// Marque posée sur nos frappes (le filtre ⌘L les laisse passer).
    static let marqueur: Int64 = 0x4144_5253 // « ADRS »

    /// Rend le clavier au dialogue (après Échap ou un clic ailleurs).
    static func rendreLaMain(_ d: DialogueOuvert) {
        NSRunningApplication(processIdentifier: d.pid)?.activate()
        AXUIElementPerformAction(d.fenetre, kAXRaiseAction as CFString)
    }

    static func aller(vers chemin: String, dans d: DialogueOuvert, fin: @escaping (Bool) -> Void) {
        rendreLaMain(d)
        let g = codeTouche(pour: "g")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = executer(chemin: chemin, pid: d.pid, toucheG: g)
            DispatchQueue.main.async { fin(ok) }
        }
    }

    private static func executer(chemin: String, pid: pid_t, toucheG: CGKeyCode?) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        // Laisse notre panneau rendre le clavier au dialogue.
        usleep(120_000)
        let avant = focalise(app)
        guard let g = toucheG else { journal("Aller au dossier : touche G introuvable"); return false }
        touche(g, [.maskCommand, .maskShift])

        // Attend le champ « Aller au dossier » (au plus 1,5 s).
        var champ: AXUIElement?
        for _ in 0..<30 {
            usleep(50_000)
            if let f = focalise(app), avant.map({ !CFEqual($0, f) }) ?? true,
               let role = chaine(f, kAXRoleAttribute), role == kAXTextFieldRole || role == kAXComboBoxRole {
                champ = f
                break
            }
        }
        if let champ {
            // On vide le champ (il garde parfois le dernier chemin), puis on tape, comme au clavier :
            // la liste de suggestions d'« Aller au dossier » suit alors la saisie.
            AXUIElementSetAttributeValue(champ, kAXValueAttribute as CFString, "" as CFString)
        } else {
            journal("Aller au dossier : champ non repéré, saisie à l'aveugle")
            usleep(300_000)
        }
        taper(chemin)
        usleep(250_000)
        if let champ, let lu = chaine(champ, kAXValueAttribute), lu != chemin {
            // Saisie déformée (complétion automatique…) : on impose la valeur.
            AXUIElementSetAttributeValue(champ, kAXValueAttribute as CFString, chemin as CFString)
            usleep(100_000)
        }
        touche(CGKeyCode(kVK_Return), [])
        journal("dialogue : aller vers \(chemin)")
        return true
    }

    // MARK: Frappes

    private static func touche(_ code: CGKeyCode, _ drapeaux: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for bas in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: bas) else { continue }
            e.flags = drapeaux
            e.setIntegerValueField(.eventSourceUserData, value: marqueur)
            e.post(tap: .cghidEventTap)
            usleep(8_000)
        }
    }

    /// Tape un texte quelconque (accents compris), sans dépendre de la disposition du clavier.
    private static func taper(_ texte: String) {
        let source = CGEventSource(stateID: .privateState)
        let unites = Array(texte.utf16)
        for debut in stride(from: 0, to: unites.count, by: 16) {
            let morceau = Array(unites[debut..<min(debut + 16, unites.count)])
            for bas in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: bas) else { continue }
                e.flags = []
                e.keyboardSetUnicodeString(stringLength: morceau.count, unicodeString: morceau)
                e.setIntegerValueField(.eventSourceUserData, value: marqueur)
                e.post(tap: .cghidEventTap)
            }
            usleep(6_000)
        }
    }

    /// Code de la touche qui produit ce caractère dans la disposition de clavier en cours (AZERTY…).
    /// Les API de disposition (TIS) n'acceptent que le fil principal : ailleurs, macOS 26 arrête l'app net.
    static func codeTouche(pour caractere: Character) -> CGKeyCode? {
        guard Thread.isMainThread else { return DispatchQueue.main.sync { codeTouche(pour: caractere) } }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return 5 }
        let donnees = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        let cible = String(caractere).lowercased()
        return donnees.withUnsafeBytes { brut -> CGKeyCode? in
            guard let disposition = brut.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in 0..<128 {
                var etat: UInt32 = 0
                var longueur = 0
                var caracteres = [UniChar](repeating: 0, count: 4)
                let r = UCKeyTranslate(disposition, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                       OptionBits(kUCKeyTranslateNoDeadKeysBit), &etat, 4, &longueur, &caracteres)
                if r == noErr, longueur > 0, String(utf16CodeUnits: caracteres, count: longueur) == cible { return CGKeyCode(code) }
            }
            return nil
        } ?? 5
    }

    // MARK: Accessibilité

    private static func focalise(_ app: AXUIElement) -> AXUIElement? {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &v) == .success, let v else { return nil }
        return (v as! AXUIElement)
    }

    private static func chaine(_ e: AXUIElement, _ attribut: String) -> String? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, attribut as CFString, &v) == .success ? v as? String : nil
    }
}
