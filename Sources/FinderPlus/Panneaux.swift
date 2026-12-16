import AppKit

/// Panneau sans bord qui ne rend jamais Finder+ active : le Finder reste l'app au premier plan,
/// même quand on tape dans la barre.
final class PanneauFlottant: NSPanel {
    /// Le panneau ne peut prendre le clavier que pendant l'édition.
    var autoriserClavier = false

    init(contenu: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 46),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        contentView = contenu
    }

    override var canBecomeKey: Bool { autoriserClavier }
    override var canBecomeMain: Bool { false }
}
