import FinderPlusKit
import AppKit

/// Liste déroulante sous la barre : sous-dossiers proposés, puis résultats de recherche (icône, nom,
/// emplacement). Dessinée à la main (aucune table), pour rester légère et se rendre hors écran.
public final class VueSuggestions: NSView {
    public static let marge: CGFloat = 8
    public static let hauteurLigne: CGFloat = 26
    public static let lignesMax = 10
    static let hauteurPied: CGFloat = 24

    public var suggestions: Suggestions = .vide { didSet { premiere = 0; ajusterDefilement(); needsDisplay = true } }
    public var surligne: Int? { didSet { ajusterDefilement(); needsDisplay = true } }
    public var surClic: ((Int) -> Void)?
    /// Dans une fenêtre « Ouvrir » ou « Enregistrer » : Entrée y choisit l'élément.
    public var dansDialogue = false { didSet { needsDisplay = true } }

    private var premiere = 0
    private var survolee: Int?
    private let icone = NSWorkspace.shared.icon(for: .folder)
    /// Icônes des résultats de recherche, lues une fois par chemin.
    private var icones: [String: NSImage] = [:]

    private func icone(pour c: Candidat) -> NSImage {
        guard c.genre != .sousDossier else { return icone }
        if let i = icones[c.chemin] { return i }
        if icones.count > 400 { icones.removeAll() }
        let i = NSWorkspace.shared.icon(forFile: c.chemin)
        icones[c.chemin] = i
        return i
    }

    override public var isFlipped: Bool { true }
    override public func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Hauteur totale du panneau (marges d'ombre comprises) pour un nombre de candidats.
    public static func hauteur(pour nombre: Int) -> CGFloat {
        guard nombre > 0 else { return 0 }
        return CGFloat(min(nombre, lignesMax)) * hauteurLigne + 8 + hauteurPied + 2 * marge
    }

    private var cadre: NSRect { bounds.insetBy(dx: Self.marge, dy: Self.marge) }

    private func rectLigne(_ visible: Int) -> NSRect {
        NSRect(x: cadre.minX + 4, y: cadre.minY + 4 + CGFloat(visible) * Self.hauteurLigne, width: cadre.width - 8, height: Self.hauteurLigne)
    }

    private func ajusterDefilement() {
        guard let s = surligne else { return }
        if s < premiere { premiere = s }
        if s >= premiere + Self.lignesMax { premiere = s - Self.lignesMax + 1 }
    }

    override public func draw(_ dirtyRect: NSRect) {
        let candidats = suggestions.candidats
        guard !candidats.isEmpty else { return }
        let forme = NSBezierPath(roundedRect: cadre, xRadius: 12, yRadius: 12)
        NSGraphicsContext.saveGraphicsState()
        let ombre = NSShadow()
        ombre.shadowColor = Couleurs.ombre.withAlphaComponent(0.35)
        ombre.shadowBlurRadius = 7
        ombre.shadowOffset = NSSize(width: 0, height: -2)
        ombre.set()
        Couleurs.fondListe.setFill()
        forme.fill()
        NSGraphicsContext.restoreGraphicsState()
        Couleurs.bordure.setStroke()
        forme.lineWidth = 1
        forme.stroke()

        let police = NSFont.systemFont(ofSize: 13)
        let policeGras = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let derniere = min(candidats.count, premiere + Self.lignesMax)
        for i in premiere..<derniere {
            let r = rectLigne(i - premiere)
            let actif = i == surligne
            if actif {
                NSColor.selectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
            } else if i == survolee {
                Couleurs.survol.setFill()
                NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
            }
            let c = candidats[i]
            icone(pour: c).draw(in: NSRect(x: r.minX + 8, y: (r.midY - 8).rounded(), width: 16, height: 16),
                                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            let nom = c.nom
            let texte = NSMutableAttributedString(string: nom, attributes: [.font: police, .foregroundColor: actif ? NSColor.white : NSColor.labelColor])
            if c.genre == .sousDossier {
                let n = min(suggestions.prefixe.count, nom.count)
                if n > 0 { texte.addAttribute(.font, value: policeGras, range: NSRange(nom.startIndex..<nom.index(nom.startIndex, offsetBy: n), in: nom)) }
            } else {
                for plage in Recherche.plages(nom: nom, termes: suggestions.termes) {
                    texte.addAttribute(.font, value: policeGras, range: NSRange(plage, in: nom))
                }
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingMiddle
            texte.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: texte.length))
            let h = ceil(police.ascender - police.descender)
            let y = (r.midY - h / 2).rounded() - 0.5
            let disponible = r.width - 40
            guard let detail = c.detail, !detail.isEmpty else {
                texte.draw(with: NSRect(x: r.minX + 32, y: y, width: disponible, height: h + 1),
                           options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                continue
            }
            // Nom d'abord (jusqu'aux deux tiers), puis l'emplacement en gris dans la place restante.
            let largeurNom = min(ceil(texte.size().width) + 1, disponible * 0.66)
            texte.draw(with: NSRect(x: r.minX + 32, y: y, width: largeurNom, height: h + 1),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            let xDetail = r.minX + 32 + largeurNom + 10
            let largeurDetail = r.maxX - 8 - xDetail
            if largeurDetail > 30 {
                let petite = NSFont.systemFont(ofSize: 12)
                let hd = ceil(petite.ascender - petite.descender)
                (detail as NSString).draw(with: NSRect(x: xDetail, y: (r.midY - hd / 2).rounded() - 0.5, width: largeurDetail, height: hd + 1),
                                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                          attributes: [.font: petite, .paragraphStyle: style,
                                                       .foregroundColor: actif ? NSColor.white.withAlphaComponent(0.75) : NSColor.secondaryLabelColor])
            }
        }

        // Pied : rappel des touches, et compte si la liste défile.
        let pied = NSRect(x: cadre.minX + 12, y: cadre.maxY - Self.hauteurPied, width: cadre.width - 24, height: Self.hauteurPied)
        Couleurs.bordure.setFill()
        NSRect(x: cadre.minX, y: pied.minY, width: cadre.width, height: 1).fill()
        var aide = dansDialogue
            ? "Tab compléter   ↑↓ choisir   Entrée aller dans la fenêtre   Échap annuler"
            : suggestions.recherche
            ? "↑↓ choisir   Entrée ouvrir   ⌘Entrée montrer dans le Finder   Échap annuler"
            : "Tab compléter   ↑↓ choisir   Entrée ouvrir   Échap annuler"
        if candidats.count > Self.lignesMax {
            aide = "\(candidats.count) \(suggestions.recherche ? "résultats" : "dossiers")   " + aide
        }
        let petite = NSFont.systemFont(ofSize: 11)
        let h = ceil(petite.ascender - petite.descender)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        (aide as NSString).draw(with: NSRect(x: pied.minX, y: (pied.midY - h / 2).rounded(), width: pied.width, height: h + 1),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: petite, .foregroundColor: NSColor.tertiaryLabelColor, .paragraphStyle: style])
    }

    // MARK: Souris

    override public func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private func indice(en point: NSPoint) -> Int? {
        let derniere = min(suggestions.candidats.count, premiere + Self.lignesMax)
        for i in premiere..<max(premiere, derniere) where rectLigne(i - premiere).contains(point) { return i }
        return nil
    }

    override public func mouseMoved(with event: NSEvent) {
        let i = indice(en: convert(event.locationInWindow, from: nil))
        if i != survolee { survolee = i; needsDisplay = true }
    }

    override public func mouseExited(with event: NSEvent) {
        if survolee != nil { survolee = nil; needsDisplay = true }
    }

    override public func mouseDown(with event: NSEvent) {
        if let i = indice(en: convert(event.locationInWindow, from: nil)) { surClic?(i) }
    }

    override public func scrollWheel(with event: NSEvent) {
        let n = suggestions.candidats.count
        guard n > Self.lignesMax else { return }
        let pas = event.scrollingDeltaY > 0 ? -1 : (event.scrollingDeltaY < 0 ? 1 : 0)
        premiere = min(max(0, premiere + pas), n - Self.lignesMax)
        needsDisplay = true
    }
}
