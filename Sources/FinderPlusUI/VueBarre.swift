import FinderPlusKit
import AppKit

/// Champ de saisie sans bordure ni fond : la capsule de la barre fait office de cadre.
public final class ChampAdresse: NSTextField {
    override public init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 13)
        textColor = .labelColor
        usesSingleLineMode = true
        lineBreakMode = .byClipping
        cell?.isScrollable = true
        cell?.wraps = false
        placeholderString = "Un chemin (~/Documents) ou un nom à chercher"
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }
}

/// La barre d'adresse : une capsule posée sur la zone du titre du Finder.
/// Au repos elle montre le fil d'Ariane cliquable ; en édition, un champ texte.
public final class VueBarre: NSView {
    /// Marge transparente autour de la capsule, pour son ombre. Le panneau est plus grand d'autant.
    public static let marge: CGFloat = 4

    public var segments: [Segment] = [] { didSet { reorganiser() } }
    /// Pour les fenêtres sans dossier réel (Récents, AirDrop, recherche…).
    public var titreSpecial: String? { didSet { reorganiser() } }
    /// Au repos : fil d'Ariane (true) ou texte du chemin abrégé (false).
    public var filAriane = true { didSet { reorganiser() } }
    public var cheminAbrege = "" { didSet { reorganiser() } }
    public var icone: NSImage? { didSet { needsDisplay = true } }
    public var erreur = false { didSet { needsDisplay = true } }
    /// Permission manquante : pastille orange cliquable à droite de la capsule (nil : rien).
    public var avis: String? { didSet { if avis != oldValue { reorganiser() } } }
    public var surClicAvis: (() -> Void)?
    public private(set) var enEdition = false

    public let champ = ChampAdresse(frame: .zero)
    public var surClicSegment: ((Segment) -> Void)?
    public var surDemandeEdition: (() -> Void)?
    /// Glisser la barre au repos : point de départ et point actuel, en coordonnées d'écran AppKit.
    public var surGlisser: ((NSPoint, NSPoint) -> Void)?
    public var surFinGlisser: (() -> Void)?
    public var surMenu: (() -> NSMenu?)?
    private var debutSouris: NSPoint?
    private var glisse = false

    private struct Zone { let rect: NSRect; let segment: Segment?; let ellipse: Bool }
    private var zones: [Zone] = []
    private var separateurs: [NSRect] = []
    private var survolee: Int?
    private var appuyee: Int?

    private let police = NSFont.systemFont(ofSize: 13)
    private let policeDernier = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private let rembourrage: CGFloat = 7
    private let largeurSeparateur: CGFloat = 14

    override public init(frame: NSRect) {
        super.init(frame: frame)
        champ.isHidden = true
        addSubview(champ)
    }

    required init?(coder: NSCoder) { fatalError("non utilisé") }

    override public var isFlipped: Bool { true }
    override public func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public var capsule: NSRect { bounds.insetBy(dx: Self.marge, dy: Self.marge) }
    private var zoneContenu: NSRect {
        let c = capsule
        let gauche = c.minX + 12 + 18 + 7
        let droite = rectAvis.map { $0.minX - 8 } ?? c.maxX - 12
        return NSRect(x: gauche, y: c.minY, width: max(0, droite - gauche), height: c.height)
    }

    private let policeAvis = NSFont.systemFont(ofSize: 11, weight: .semibold)

    /// Pastille de l'avis : texte et symbole, ou symbole seul si la capsule est étroite.
    private var rectAvis: NSRect? {
        guard let avis else { return nil }
        let c = capsule
        let hauteur = min(c.height - 10, 22)
        let texte = c.width >= 360 ? ceil((avis as NSString).size(withAttributes: [.font: policeAvis]).width) + 6 : 0
        let largeur = 8 + 14 + texte + 8
        return NSRect(x: c.maxX - 8 - largeur, y: (c.midY - hauteur / 2).rounded(), width: largeur, height: hauteur)
    }

    public func commencerEdition(texte: String) {
        enEdition = true
        champ.stringValue = texte
        champ.isHidden = false
        survolee = nil
        reorganiser()
    }

    public func terminerEdition() {
        enEdition = false
        champ.isHidden = true
        erreur = false
        reorganiser()
    }

    override public func layout() {
        super.layout()
        reorganiser()
    }

    override public func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        reorganiser()
    }

    private func reorganiser() {
        let contenu = zoneContenu
        let hauteurTexte = ceil(police.ascender - police.descender + police.leading) + 2
        champ.frame = NSRect(x: contenu.minX - 2, y: (contenu.midY - hauteurTexte / 2).rounded(), width: contenu.width + 2, height: hauteurTexte)
        zones = []
        separateurs = []
        if !enEdition { calculerZones(dans: contenu) }
        updateTrackingAreas()
        needsDisplay = true
    }

    private func largeur(_ texte: String, symbole: String?, dernier: Bool) -> CGFloat {
        let attributs: [NSAttributedString.Key: Any] = [.font: dernier ? policeDernier : police]
        var l = ceil((texte as NSString).size(withAttributes: attributs).width) + 2 * rembourrage
        if symbole != nil { l += 20 }
        return l
    }

    private func calculerZones(dans contenu: NSRect) {
        // Barre du Finder (38 px) : pastilles de 26 ; barre d'un dialogue (26 px) : un peu moins de marge.
        let hauteurPastille = contenu.height >= 34 ? min(contenu.height - 10, 26) : max(contenu.height - 6, 14)
        let y = (contenu.midY - hauteurPastille / 2).rounded()
        if let special = titreSpecial {
            let l = min(largeur(special, symbole: nil, dernier: true), contenu.width)
            zones = [Zone(rect: NSRect(x: contenu.minX, y: y, width: l, height: hauteurPastille), segment: nil, ellipse: false)]
            return
        }
        if !filAriane {
            let l = min(largeur(cheminAbrege, symbole: nil, dernier: false), contenu.width)
            zones = [Zone(rect: NSRect(x: contenu.minX, y: y, width: l, height: hauteurPastille), segment: nil, ellipse: false)]
            return
        }
        guard !segments.isEmpty else { return }
        let largeurs = segments.enumerated().map { largeur($0.element.titre, symbole: $0.element.symbole, dernier: $0.offset == segments.count - 1) }
        let largeurEllipse = largeur("…", symbole: nil, dernier: false)
        let (debut, ellipse) = FilAriane.visibles(largeurs: largeurs, separateur: largeurSeparateur, ellipse: largeurEllipse, disponible: contenu.width)
        var x = contenu.minX
        if ellipse {
            zones.append(Zone(rect: NSRect(x: x, y: y, width: largeurEllipse, height: hauteurPastille), segment: nil, ellipse: true))
            x += largeurEllipse
            separateurs.append(NSRect(x: x, y: y, width: largeurSeparateur, height: hauteurPastille))
            x += largeurSeparateur
        }
        for i in debut..<segments.count {
            let l = min(largeurs[i], max(0, contenu.maxX - x))
            zones.append(Zone(rect: NSRect(x: x, y: y, width: l, height: hauteurPastille), segment: segments[i], ellipse: false))
            x += l
            if i < segments.count - 1 {
                separateurs.append(NSRect(x: x, y: y, width: largeurSeparateur, height: hauteurPastille))
                x += largeurSeparateur
            }
        }
    }

    // MARK: Dessin

    override public func draw(_ dirtyRect: NSRect) {
        let c = capsule
        let rayon = c.height / 2
        let forme = NSBezierPath(roundedRect: c, xRadius: rayon, yRadius: rayon)

        NSGraphicsContext.saveGraphicsState()
        let ombre = NSShadow()
        ombre.shadowColor = Couleurs.ombre
        ombre.shadowBlurRadius = 3
        ombre.shadowOffset = NSSize(width: 0, height: -1)
        ombre.set()
        Couleurs.fond.setFill()
        forme.fill()
        NSGraphicsContext.restoreGraphicsState()

        if erreur {
            NSColor.systemRed.setStroke()
            let b = NSBezierPath(roundedRect: c.insetBy(dx: 1, dy: 1), xRadius: rayon - 1, yRadius: rayon - 1)
            b.lineWidth = 2
            b.stroke()
        } else if enEdition {
            NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
            let b = NSBezierPath(roundedRect: c.insetBy(dx: 1, dy: 1), xRadius: rayon - 1, yRadius: rayon - 1)
            b.lineWidth = 2
            b.stroke()
        } else {
            Couleurs.bordure.setStroke()
            let b = NSBezierPath(roundedRect: c.insetBy(dx: 0.5, dy: 0.5), xRadius: rayon - 0.5, yRadius: rayon - 0.5)
            b.lineWidth = 1
            b.stroke()
        }

        let image = icone ?? NSImage(systemSymbolName: titreSpecial == nil ? "folder" : "sparkle.magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))?.teintee(.secondaryLabelColor)
        image?.draw(in: NSRect(x: c.minX + 12, y: (c.midY - 9).rounded(), width: 18, height: 18),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        dessinerAvis()

        guard !enEdition else { return }
        if let special = titreSpecial {
            dessinerTexte(special, dans: zones.first?.rect ?? .zero, police: policeDernier, couleur: .secondaryLabelColor)
            return
        }
        if !filAriane {
            dessinerTexte(cheminAbrege, dans: zones.first?.rect ?? .zero, police: police, couleur: .labelColor)
            return
        }
        for (i, zone) in zones.enumerated() {
            if i == appuyee || i == survolee {
                (i == appuyee ? Couleurs.appui : Couleurs.survol).setFill()
                NSBezierPath(roundedRect: zone.rect, xRadius: zone.rect.height / 2, yRadius: zone.rect.height / 2).fill()
            }
            let dernier = zone.segment != nil && zone.segment == segments.last
            var texteRect = zone.rect
            if let symbole = zone.segment?.symbole,
               let img = NSImage(systemSymbolName: symbole, accessibilityDescription: nil)?
                   .withSymbolConfiguration(.init(pointSize: 12, weight: .regular)) {
                let teinte = img.teintee(NSColor.secondaryLabelColor)
                let taille = img.size
                let r = NSRect(x: zone.rect.minX + rembourrage, y: (zone.rect.midY - taille.height / 2).rounded(), width: taille.width, height: taille.height)
                teinte.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                texteRect.origin.x += 20
                texteRect.size.width -= 20
            }
            dessinerTexte(zone.ellipse ? "…" : zone.segment?.titre ?? "", dans: texteRect,
                          police: dernier ? policeDernier : police, couleur: dernier ? .labelColor : .secondaryLabelColor)
        }
        let chevron = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))?.teintee(.tertiaryLabelColor)
        for s in separateurs {
            guard let chevron else { continue }
            let t = chevron.size
            chevron.draw(in: NSRect(x: (s.midX - t.width / 2).rounded(), y: (s.midY - t.height / 2).rounded(), width: t.width, height: t.height),
                         from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private func dessinerAvis() {
        guard let avis, let r = rectAvis else { return }
        NSColor.systemOrange.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        if let symbole = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: avis)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))?.teintee(.systemOrange) {
            let t = symbole.size
            symbole.draw(in: NSRect(x: r.minX + 8 + (14 - t.width) / 2, y: (r.midY - t.height / 2).rounded(), width: t.width, height: t.height),
                         from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        guard r.width > 30 else { return }
        let attributs: [NSAttributedString.Key: Any] = [.font: policeAvis, .foregroundColor: NSColor.systemOrange]
        let h = ceil(policeAvis.ascender - policeAvis.descender)
        (avis as NSString).draw(with: NSRect(x: r.minX + 8 + 14 + 6, y: (r.midY - h / 2).rounded() - 0.5, width: r.width - 36, height: h + 1),
                                options: [.usesLineFragmentOrigin], attributes: attributs)
    }

    private func dessinerTexte(_ texte: String, dans rect: NSRect, police: NSFont, couleur: NSColor) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        let attributs: [NSAttributedString.Key: Any] = [.font: police, .foregroundColor: couleur, .paragraphStyle: style]
        let hauteur = ceil(police.ascender - police.descender)
        let r = NSRect(x: rect.minX + rembourrage, y: (rect.midY - hauteur / 2).rounded() - 0.5,
                       width: max(0, rect.width - 2 * rembourrage), height: hauteur + 1)
        (texte as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributs)
    }

    // MARK: Souris (l'app n'est jamais active : suivi « activeAlways »)

    override public func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private func zone(en point: NSPoint) -> Int? { zones.firstIndex { $0.rect.contains(point) && ($0.segment != nil || $0.ellipse) } }

    override public func mouseMoved(with event: NSEvent) {
        guard !enEdition else { return }
        let i = zone(en: convert(event.locationInWindow, from: nil))
        if i != survolee { survolee = i; needsDisplay = true }
    }

    override public func mouseExited(with event: NSEvent) {
        if survolee != nil || appuyee != nil { survolee = nil; appuyee = nil; needsDisplay = true }
    }

    override public func mouseDown(with event: NSEvent) {
        if let r = rectAvis, r.contains(convert(event.locationInWindow, from: nil)) {
            surClicAvis?()
            return
        }
        guard !enEdition else { super.mouseDown(with: event); return }
        debutSouris = NSEvent.mouseLocation
        glisse = false
        guard event.clickCount < 2 else { return }
        appuyee = zone(en: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override public func mouseDragged(with event: NSEvent) {
        guard !enEdition, let debut = debutSouris else { super.mouseDragged(with: event); return }
        let p = NSEvent.mouseLocation
        if !glisse, hypot(p.x - debut.x, p.y - debut.y) > 3 {
            glisse = true
            appuyee = nil
            needsDisplay = true
        }
        if glisse { surGlisser?(debut, p) }
    }

    override public func mouseUp(with event: NSEvent) {
        guard !enEdition else { super.mouseUp(with: event); return }
        defer { appuyee = nil; debutSouris = nil; needsDisplay = true }
        if glisse { glisse = false; surFinGlisser?(); return }
        guard event.clickCount < 2 else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let r = rectAvis, r.contains(point) { return }
        let i = zone(en: point)
        guard let i, i == appuyee else {
            if appuyee == nil, capsule.contains(point) { surDemandeEdition?() }
            return
        }
        let z = zones[i]
        if z.ellipse || z.segment == segments.last || z.segment == nil { surDemandeEdition?() }
        else if let s = z.segment { surClicSegment?(s) }
    }

    override public func menu(for event: NSEvent) -> NSMenu? { surMenu?() }
}

extension NSImage {
    /// Copie du symbole dans la couleur voulue (les symboles SF dessinés à la main restent noirs sinon).
    func teintee(_ couleur: NSColor) -> NSImage {
        let copie = NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            couleur.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        copie.isTemplate = false
        return copie
    }
}
