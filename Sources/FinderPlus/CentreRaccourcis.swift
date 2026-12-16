import Carbon.HIToolbox
import Foundation

/// Raccourci global par l'API Carbon RegisterEventHotKey : aucune permission nécessaire, et la touche
/// est consommée tant qu'il est enregistré. Finder+ ne l'enregistre que quand une fenêtre du Finder
/// est au premier plan, pour ne jamais prendre ⌘L aux autres apps.
final class CentreRaccourcis {
    static let partage = CentreRaccourcis()

    private var gestionnaireInstalle = false
    private var actions: [UInt32: () -> Void] = [:]
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var prochainId: UInt32 = 1
    private static let signature: OSType = 0x41_44_52_53 // 'ADRS'

    private func installer() {
        guard !gestionnaireInstalle else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let statut = InstallEventHandler(GetApplicationEventTarget(), { _, evenement, _ -> OSStatus in
            var cle = EventHotKeyID()
            let s = GetEventParameter(evenement, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                      nil, MemoryLayout<EventHotKeyID>.size, nil, &cle)
            guard s == noErr, cle.signature == CentreRaccourcis.signature else { return OSStatus(eventNotHandledErr) }
            let id = cle.id
            DispatchQueue.main.async { CentreRaccourcis.partage.declencher(id) }
            return noErr
        }, 1, &type, nil, nil)
        gestionnaireInstalle = statut == noErr
        if statut != noErr { journal("InstallEventHandler a échoué (\(statut))") }
    }

    /// Renvoie un identifiant, ou nil si macOS refuse (combinaison déjà prise par une autre app).
    func enregistrer(code: UInt32, modificateurs: UInt32, action: @escaping () -> Void) -> UInt32? {
        installer()
        let id = prochainId
        prochainId += 1
        var reference: EventHotKeyRef?
        let statut = RegisterEventHotKey(code, modificateurs, EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &reference)
        guard statut == noErr, let reference else { return nil }
        references[id] = reference
        actions[id] = action
        return id
    }

    func retirer(_ id: UInt32) {
        if let reference = references.removeValue(forKey: id) { UnregisterEventHotKey(reference) }
        actions[id] = nil
    }

    private func declencher(_ id: UInt32) { actions[id]?() }
}
