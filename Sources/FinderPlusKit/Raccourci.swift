import CoreGraphics

public enum Raccourci {
    /// Code de touche de L (même position en QWERTY et en AZERTY).
    public static let codeL: Int64 = 0x25

    /// ⌘L seul : ni ⇧, ni ⌥, ni ⌃. Verrouillage majuscules, fn et pavé numérique sont tolérés.
    public static func estCommandeL(code: Int64, drapeaux: CGEventFlags) -> Bool {
        code == codeL && drapeaux.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]) == .maskCommand
    }
}
