import CoreGraphics

/// Où poser la barre sur la fenêtre du Finder. Tous les cadres sont en coordonnées d'écran
/// « Accessibilité » : origine en haut à gauche de l'écran principal, y vers le bas.
public struct EntreesPlacement {
    public var fenetre: CGRect
    public var barreOutils: CGRect?
    /// Zone du titre de la fenêtre. Sur macOS 26, elle occupe tout l'espace libre entre
    /// Précédent/Suivant et les boutons de présentation.
    public var zoneTitre: CGRect?
    /// Contrôles de la barre d'outils (boutons, recherche…) et boutons rouge/orange/vert.
    public var obstacles: [CGRect]

    public init(fenetre: CGRect, barreOutils: CGRect?, zoneTitre: CGRect?, obstacles: [CGRect]) {
        self.fenetre = fenetre
        self.barreOutils = barreOutils
        self.zoneTitre = zoneTitre
        self.obstacles = obstacles
    }
}

public enum ModePlacement: String, Codable {
    /// Zone du titre si elle est assez large, sinon le plus grand espace libre, sinon sous la barre d'outils.
    case auto
    /// Dans la barre d'outils seulement (cachée si la place manque).
    case barreOutils = "barre-outils"
    /// Toujours en bande sous la barre d'outils.
    case dessous
}

public struct Placement: Equatable {
    public enum Lieu: Equatable { case titre, espaceLibre, dessous }
    public let cadre: CGRect
    public let lieu: Lieu
    /// Distances aux bords de la fenêtre, pour suivre un déplacement ou un redimensionnement en direct
    /// sans relire l'Accessibilité : le titre est ancré à gauche et à droite.
    public let margeGauche: CGFloat
    public let margeDroite: CGFloat
    public let margeHaut: CGFloat

    /// Cadre de la barre pour une fenêtre qui bouge, à partir des marges mesurées au repos.
    public func suivre(fenetre: CGRect, largeurMin: CGFloat, largeurMax: CGFloat) -> CGRect? {
        var largeur = fenetre.width - margeGauche - margeDroite
        if lieu == .dessous { largeur = min(largeur, largeurMax) }
        guard largeur >= largeurMin else { return nil }
        largeur = min(largeur, largeurMax)
        return CGRect(x: fenetre.minX + margeGauche, y: fenetre.minY + margeHaut, width: largeur, height: cadre.height)
    }
}

public enum CalculPlacement {
    public static let marge: CGFloat = 6
    public static let hauteurParDefaut: CGFloat = 34
    public static let hauteurDessous: CGFloat = 30

    public static func calculer(_ e: EntreesPlacement, mode: ModePlacement, largeurMin: CGFloat, largeurMax: CGFloat) -> Placement? {
        guard e.fenetre.width > 0, e.fenetre.height > 0 else { return nil }
        if mode != .dessous, let barre = e.barreOutils, barre.height > 0 {
            let hauteur = hauteurControles(e.obstacles, barre: barre)
            let y = barre.minY + ((barre.height - hauteur) / 2).rounded()
            if let zone = zoneLibre(e, barre: barre), zone.width - 2 * marge >= largeurMin {
                let largeur = min(zone.width - 2 * marge, largeurMax)
                let cadre = CGRect(x: zone.minX + marge, y: y, width: largeur, height: hauteur)
                let lieu: Placement.Lieu = e.zoneTitre.map { abs($0.minX - zone.minX) < 1 } == true ? .titre : .espaceLibre
                return Placement(cadre: cadre, lieu: lieu,
                                 margeGauche: cadre.minX - e.fenetre.minX,
                                 margeDroite: e.fenetre.maxX - (zone.maxX - marge),
                                 margeHaut: cadre.minY - e.fenetre.minY)
            }
            if mode == .barreOutils { return nil }
        }
        // Repli : une bande juste sous la barre d'outils (ou sous la barre de titre s'il n'y en a pas).
        let basBarre = e.barreOutils.map { $0.maxY } ?? (e.fenetre.minY + 28)
        let largeur = min(e.fenetre.width - 24, largeurMax)
        guard largeur >= largeurMin else { return nil }
        let cadre = CGRect(x: e.fenetre.minX + 12, y: basBarre + 6, width: largeur, height: hauteurDessous)
        return Placement(cadre: cadre, lieu: .dessous, margeGauche: 12, margeDroite: 12, margeHaut: cadre.minY - e.fenetre.minY)
    }

    /// La zone du titre, rognée par les contrôles qui la chevauchent ; à défaut, le plus grand espace
    /// horizontal libre de la barre d'outils.
    static func zoneLibre(_ e: EntreesPlacement, barre: CGRect) -> CGRect? {
        let obstacles = e.obstacles.filter { $0.intersects(barre) || ($0.midY >= barre.minY && $0.midY <= barre.maxY) }
        let gauche = max(barre.minX, e.fenetre.minX)
        let droite = min(barre.maxX, e.fenetre.maxX)
        if let titre = e.zoneTitre, titre.width > 0, titre.midY >= barre.minY, titre.midY <= barre.maxY {
            let debut = max(titre.minX, gauche)
            let fin = min(titre.maxX, droite)
            if let meilleur = plusGrandIntervalle(de: debut, a: fin, obstacles: obstacles) {
                return CGRect(x: meilleur.0, y: barre.minY, width: meilleur.1 - meilleur.0, height: barre.height)
            }
        }
        guard let meilleur = plusGrandIntervalle(de: gauche, a: droite, obstacles: obstacles) else { return nil }
        return CGRect(x: meilleur.0, y: barre.minY, width: meilleur.1 - meilleur.0, height: barre.height)
    }

    static func plusGrandIntervalle(de debut: CGFloat, a fin: CGFloat, obstacles: [CGRect]) -> (CGFloat, CGFloat)? {
        guard fin > debut else { return nil }
        let tries = obstacles.map { ($0.minX, $0.maxX) }.filter { $0.1 > debut && $0.0 < fin }.sorted { $0.0 < $1.0 }
        var meilleur: (CGFloat, CGFloat)?
        var curseur = debut
        for (a, b) in tries {
            if a > curseur, (meilleur.map { $0.1 - $0.0 } ?? 0) < a - curseur { meilleur = (curseur, a) }
            curseur = max(curseur, b)
        }
        if fin > curseur, (meilleur.map { $0.1 - $0.0 } ?? 0) < fin - curseur { meilleur = (curseur, fin) }
        return meilleur
    }

    /// Même hauteur que les contrôles du Finder (38 px sur macOS 26) : la plus grande hauteur
    /// parmi les contrôles nettement plus petits que la barre d'outils.
    static func hauteurControles(_ obstacles: [CGRect], barre: CGRect) -> CGFloat {
        let hauteurs = obstacles.map(\.height).filter { $0 >= 20 && $0 <= barre.height - 8 }
        guard let h = hauteurs.max() else { return min(hauteurParDefaut, max(barre.height - 12, 20)) }
        return h
    }
}
