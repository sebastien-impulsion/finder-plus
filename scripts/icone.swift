import AppKit

// Dessine l'icône de l'app (1024 px) : tuile bleu nuit, barre d'adresse claire avec un dossier et des chevrons.
// Usage : swift scripts/icone.swift <sortie.png>
let cote: CGFloat = 1024
let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(cote), pixelsHigh: Int(cote), bitsPerSample: 8,
                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                             bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
let marge: CGFloat = 100
let tuile = NSRect(x: marge, y: marge, width: cote - 2 * marge, height: cote - 2 * marge)
NSGradient(starting: NSColor(srgbRed: 0.16, green: 0.36, blue: 0.80, alpha: 1),
           ending: NSColor(srgbRed: 0.08, green: 0.16, blue: 0.42, alpha: 1))!
    .draw(in: NSBezierPath(roundedRect: tuile, xRadius: 185, yRadius: 185), angle: -90)

// Barre d'adresse.
let barre = NSRect(x: 180, y: 430, width: 664, height: 164)
NSColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1).setFill()
NSBezierPath(roundedRect: barre, xRadius: 82, yRadius: 82).fill()

// Petit dossier.
let bleu = NSColor(srgbRed: 0.27, green: 0.62, blue: 0.96, alpha: 1)
bleu.setFill()
NSBezierPath(roundedRect: NSRect(x: 248, y: 470, width: 112, height: 80), xRadius: 14, yRadius: 14).fill()
NSBezierPath(roundedRect: NSRect(x: 248, y: 530, width: 52, height: 30), xRadius: 10, yRadius: 10).fill()

// Chevrons du chemin.
let gris = NSColor(srgbRed: 0.35, green: 0.38, blue: 0.45, alpha: 1)
gris.setStroke()
for x in [430.0, 560.0] {
    let c = NSBezierPath()
    c.move(to: NSPoint(x: x, y: 548))
    c.line(to: NSPoint(x: x + 34, y: 512))
    c.line(to: NSPoint(x: x, y: 476))
    c.lineWidth = 22
    c.lineCapStyle = .round
    c.lineJoinStyle = .round
    c.stroke()
}
// Curseur de saisie au bout.
NSColor(srgbRed: 0.16, green: 0.36, blue: 0.80, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 700, y: 466, width: 18, height: 92), xRadius: 9, yRadius: 9).fill()

// Rappel de ⌘L sous la barre.
let style = NSMutableParagraphStyle()
style.alignment = .center
("⌘L" as NSString).draw(in: NSRect(x: 180, y: 220, width: 664, height: 170),
                        withAttributes: [.font: NSFont.systemFont(ofSize: 150, weight: .semibold),
                                         .foregroundColor: NSColor(white: 1, alpha: 0.92), .paragraphStyle: style])

NSGraphicsContext.current = nil
try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
