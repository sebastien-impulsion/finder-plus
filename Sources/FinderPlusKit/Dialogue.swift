import CoreGraphics
import Foundation

/// Ce que l'Accessibilité dit d'un élément d'interface, relevé une fois (pour décider sans rappeler l'app).
public struct ApercuAX: Equatable {
    public var role: String
    public var sousRole: String?
    public var identifiant: String?
    /// Titre, ou à défaut description (les boutons des fenêtres d'ouverture ont un titre).
    public var titre: String?
    public var enfants: [ApercuAX]

    public init(role: String, sousRole: String? = nil, identifiant: String? = nil, titre: String? = nil, enfants: [ApercuAX] = []) {
        self.role = role
        self.sousRole = sousRole
        self.identifiant = identifiant
        self.titre = titre
        self.enfants = enfants
    }

    /// Tous les éléments, celui-ci compris, en largeur d'abord.
    public var tous: [ApercuAX] {
        var file = [self]
        var i = 0
        while i < file.count { file.append(contentsOf: file[i].enfants); i += 1 }
        return file
    }

    /// Résumé d'une ligne pour le journal.
    public var resume: String {
        let boutons = tous.filter { $0.role == "AXButton" }.compactMap(\.titre).filter { !$0.isEmpty }
        return "\(role)/\(sousRole ?? "-") id=\(identifiant ?? "-") titre=\(titre ?? "-") boutons=\(boutons)"
    }
}

/// Fenêtres « Ouvrir » et « Enregistrer » des apps (NSOpenPanel, NSSavePanel), dont celles qui
/// s'ouvrent pour envoyer un fichier sur un site. On les reconnaît à leur identifiant d'Accessibilité
/// quand AppKit le donne, sinon à leur forme : un bouton Annuler, un bouton qui valide (Ouvrir,
/// Enregistrer, Choisir, Importer…) et un navigateur de fichiers (barre latérale, liste ou colonnes).
public enum Dialogue {
    static let identifiants: Set<String> = ["open-panel", "save-panel", "NSOpenPanel", "NSSavePanel"]
    static let titresFenetre: Set<String> = ["ouvrir", "open", "enregistrer", "enregistrer sous", "save", "save as", "choisir",
                                              "choose", "importer", "import", "sélectionner", "select", "choisir un fichier",
                                              "choose file", "choose files", "upload", "téléverser", "exporter", "export"]
    static let boutonsValider: Set<String> = ["ouvrir", "open", "enregistrer", "save", "choisir", "choose", "sélectionner", "select",
                                              "importer", "import", "téléverser", "upload", "joindre", "attach", "insérer", "insert",
                                              "ajouter", "add", "envoyer", "send", "exporter", "export", "déplacer", "move", "copier", "copy"]
    static let boutonsAnnuler: Set<String> = ["annuler", "cancel"]
    /// Ce qui montre un navigateur de fichiers dans la fenêtre.
    static let rolesNavigateur: Set<String> = ["AXOutline", "AXBrowser", "AXSplitGroup"]

    static func normaliser(_ s: String?) -> String {
        (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "…."))
            .lowercased()
    }

    /// Vaut-il la peine d'examiner cette fenêtre en détail ? (Une fenêtre ordinaire, par exemple une page
    /// de Chrome, peut contenir des milliers d'éléments : on ne la parcourt pas.)
    public static func candidate(role: String, sousRole: String?, identifiant: String?, titre: String?) -> Bool {
        if role == "AXSheet" { return true }
        if let id = identifiant, identifiants.contains(id) { return true }
        guard role == "AXWindow" else { return false }
        if sousRole == "AXDialog" || sousRole == "AXSystemDialog" || sousRole == "AXFloatingWindow" { return true }
        return titresFenetre.contains(normaliser(titre))
    }

    /// Vrai si l'élément (feuille ou fenêtre) est une fenêtre d'ouverture ou d'enregistrement de fichiers.
    public static func estPanneauFichiers(_ a: ApercuAX) -> Bool {
        let elements = a.tous
        if elements.contains(where: { $0.identifiant.map(identifiants.contains) ?? false }) { return true }
        let titresBoutons = Set(elements.filter { $0.role == "AXButton" }.map { normaliser($0.titre) })
        guard !titresBoutons.isDisjoint(with: boutonsAnnuler), !titresBoutons.isDisjoint(with: boutonsValider) else { return false }
        return elements.contains { rolesNavigateur.contains($0.role) }
    }

    /// Place de la barre au repos : sur le menu « Où » et le champ de recherche qui le suit sur la même
    /// ligne (la barre fait les deux). nil si la place manque ou s'il n'y a pas de menu « Où ».
    public static func cadreRepos(ou: CGRect?, recherche: CGRect?, largeurMin: CGFloat = 160) -> CGRect? {
        guard let ou, ou.width > 0, ou.height > 0 else { return nil }
        var zone = ou
        if let r = recherche, abs(r.midY - ou.midY) < 8, r.minX >= ou.maxX - 1 {
            zone = CGRect(x: ou.minX, y: ou.minY, width: r.maxX - ou.minX, height: ou.height)
        }
        guard zone.width >= largeurMin else { return nil }
        return CGRect(x: zone.minX, y: ou.minY, width: zone.width, height: max(ou.height, 26))
    }

    /// Dossier ouvert dans le dialogue, d'après les fichiers affichés : le dossier parent des lignes
    /// dont le nom affiché est celui du menu « Où ». Le plus fréquent l'emporte (des sous-dossiers peuvent
    /// être dépliés dans la liste). nil si aucun ne correspond (dossier vide, présentation inconnue).
    public static func dossierCourant(lignes: [String], nomAffiche: String?,
                                      nomPour: (String) -> String = { FileManager.default.displayName(atPath: $0) }) -> String? {
        guard let nom = nomAffiche, !nom.isEmpty else { return nil }
        var compte: [String: Int] = [:]
        for l in lignes {
            let parent = (l as NSString).deletingLastPathComponent
            guard !parent.isEmpty else { continue }
            compte[parent, default: 0] += 1
        }
        let cible = normaliser(nom)
        return compte.filter { normaliser(nomPour($0.key)) == cible || normaliser(($0.key as NSString).lastPathComponent) == cible }
            .max { a, b in a.value != b.value ? a.value < b.value : a.key.count > b.key.count }?.key
    }

    /// Place de la barre pendant la saisie : en haut de la fenêtre, centrée, sur sa barre d'outils.
    /// Coordonnées Accessibilité (origine en haut à gauche, y vers le bas).
    public static func cadreBarre(fenetre: CGRect, largeurMax: Double, hauteur: CGFloat = 38) -> CGRect {
        let largeur = min(CGFloat(largeurMax), max(260, fenetre.width - 40))
        return CGRect(x: (fenetre.midX - largeur / 2).rounded(), y: fenetre.minY + 7, width: largeur, height: hauteur)
    }
}
