import AppKit

/// Journal dans ~/Library/Logs/Finder+.log (et la console).
func journal(_ message: String) {
    NSLog("Finder+ : %@", message)
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Finder+.log")
    let ligne = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    if let poignee = try? FileHandle(forWritingTo: url) {
        poignee.seekToEndOfFile()
        poignee.write(Data(ligne.utf8))
        try? poignee.close()
    } else {
        try? Data(ligne.utf8).write(to: url)
    }
}

/// Conversions entre les coordonnées « Accessibilité » (origine en haut à gauche de l'écran principal,
/// y vers le bas, comme CGWindowList) et celles d'AppKit (origine en bas à gauche, y vers le haut).
enum Ecran {
    static var hauteurPrincipal: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func versCocoa(_ r: CGRect) -> NSRect {
        NSRect(x: r.minX, y: hauteurPrincipal - r.maxY, width: r.width, height: r.height)
    }

    static func versAX(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x, y: hauteurPrincipal - p.y) }
}

let bundleFinder = "com.apple.finder"

func applicationFinder() -> NSRunningApplication? {
    NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleFinder }
}
