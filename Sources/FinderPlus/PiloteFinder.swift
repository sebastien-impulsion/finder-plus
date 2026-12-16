import AppKit
import Carbon

/// Lit le dossier de la fenêtre Finder au premier plan et l'y fait aller, par Apple Events.
/// Rien n'est envoyé tant que la permission « Automatisation › Finder » n'est pas accordée :
/// la demande ne part que du menu, à l'initiative de l'utilisateur.
final class PiloteFinder {
    enum Permission { case autorisee, refusee, aDemander, inconnue }

    private static let source = """
    on etat()
        with timeout of 3 seconds
            tell application "Finder"
                if (count of Finder windows) is 0 then return {"", ""}
                set w to front Finder window
                set n to name of w
                try
                    return {POSIX path of (target of w as alias), n}
                on error
                    return {"", n}
                end try
            end tell
        end timeout
    end etat

    on aller_dossier(p)
        set d to (POSIX file p) as alias
        with timeout of 5 seconds
            tell application "Finder"
                if (count of Finder windows) is 0 then
                    open d
                else
                    set target of front Finder window to d
                end if
            end tell
        end timeout
        return "ok"
    end aller_dossier

    on montrer_fichier(p)
        set f to (POSIX file p) as alias
        with timeout of 5 seconds
            tell application "Finder"
                set d to container of f
                if (count of Finder windows) is 0 then
                    open d
                else
                    set target of front Finder window to d
                end if
                select f
            end tell
        end timeout
        return "ok"
    end montrer_fichier
    """

    private lazy var script: NSAppleScript? = {
        let s = NSAppleScript(source: Self.source)
        var erreur: NSDictionary?
        if s?.compileAndReturnError(&erreur) != true { journal("script Finder non compilé : \(erreur ?? [:])") }
        return s
    }()

    private(set) var permission: Permission = .inconnue {
        didSet { if permission != oldValue { surChangement?(permission) } }
    }
    /// Appelé quand la permission change (accordée dans Réglages Système, refusée…).
    var surChangement: ((Permission) -> Void)?

    /// Vérifie sans rien demander (aucune fenêtre).
    @discardableResult
    func verifierPermission() -> Permission {
        permission = Self.statut(demander: false)
        return permission
    }

    /// Affiche la demande système (appelé seulement depuis le menu). Bloquant : lancé hors du fil principal.
    func demanderPermission(fin: @escaping (Permission) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Self.statut(demander: true)
            DispatchQueue.main.async { self.permission = p; fin(p) }
        }
    }

    private static func statut(demander: Bool) -> Permission {
        let cible = NSAppleEventDescriptor(bundleIdentifier: bundleFinder)
        guard let desc = cible.aeDesc else { return .inconnue }
        let s = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, demander)
        switch s {
        case noErr: return .autorisee
        case OSStatus(errAEEventNotPermitted): return .refusee
        case OSStatus(errAEEventWouldRequireUserConsent): return .aDemander
        default: return .inconnue // -600 : Finder pas lancé
        }
    }

    /// (chemin absolu ou nil, nom de la fenêtre ou nil). nil si la permission manque.
    func etat() -> (chemin: String?, nom: String?)? {
        guard permission == .autorisee || verifierPermission() == .autorisee,
              let r = appeler("etat", []) else { return nil }
        let chemin = r.atIndex(1)?.stringValue ?? ""
        let nom = r.atIndex(2)?.stringValue ?? ""
        return (chemin.isEmpty ? nil : chemin, nom.isEmpty ? nil : nom)
    }

    /// Fait aller la fenêtre au premier plan vers ce dossier (ou montre ce fichier dans son dossier).
    /// Sans permission, ouvre le dossier dans une nouvelle fenêtre par NSWorkspace.
    func aller(vers chemin: String, estDossier: Bool) -> Bool {
        if permission == .autorisee || verifierPermission() == .autorisee {
            if appeler(estDossier ? "aller_dossier" : "montrer_fichier", [chemin]) != nil { return true }
        }
        journal("Apple Events indisponibles, ouverture par NSWorkspace")
        if estDossier { return NSWorkspace.shared.open(URL(fileURLWithPath: chemin, isDirectory: true)) }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: chemin)])
        return true
    }

    private func appeler(_ nom: String, _ arguments: [String]) -> NSAppleEventDescriptor? {
        guard let script else { return nil }
        let liste = NSAppleEventDescriptor.list()
        for (i, a) in arguments.enumerated() { liste.insert(NSAppleEventDescriptor(string: a), at: i + 1) }
        let evenement = NSAppleEventDescriptor(eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
                                               targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID),
                                               transactionID: AETransactionID(kAnyTransactionID))
        evenement.setParam(NSAppleEventDescriptor(string: nom), forKeyword: AEKeyword(keyASSubroutineName))
        evenement.setParam(liste, forKeyword: keyDirectObject)
        var erreur: NSDictionary?
        let r = script.executeAppleEvent(evenement, error: &erreur)
        if let erreur {
            journal("\(nom) : \(erreur[NSAppleScript.errorMessage] ?? erreur)")
            if (erreur[NSAppleScript.errorNumber] as? Int) == -1743 { permission = .refusee }
            return nil
        }
        return r
    }
}
