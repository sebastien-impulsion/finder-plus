import AppKit

/// Couleurs claires et sombres de la barre, résolues selon l'apparence de la vue qui dessine.
enum Couleurs {
    static func dynamique(clair: NSColor, sombre: NSColor) -> NSColor {
        NSColor(name: nil) { apparence in
            apparence.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? sombre : clair
        }
    }

    /// Fond opaque de la capsule : elle recouvre le titre de la fenêtre.
    static let fond = dynamique(clair: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
                                sombre: NSColor(srgbRed: 0.20, green: 0.20, blue: 0.21, alpha: 1))
    static let bordure = dynamique(clair: NSColor(white: 0, alpha: 0.10), sombre: NSColor(white: 1, alpha: 0.13))
    static let survol = dynamique(clair: NSColor(white: 0, alpha: 0.06), sombre: NSColor(white: 1, alpha: 0.09))
    static let appui = dynamique(clair: NSColor(white: 0, alpha: 0.12), sombre: NSColor(white: 1, alpha: 0.16))
    static let ombre = dynamique(clair: NSColor(white: 0, alpha: 0.12), sombre: NSColor(white: 0, alpha: 0.45))
    static let fondListe = dynamique(clair: NSColor(srgbRed: 0.985, green: 0.985, blue: 0.99, alpha: 1),
                                     sombre: NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1))
}
