import Foundation

/// Réglages lus dans `~/Library/Application Support/Finder+/reglages.json`.
/// Tout champ absent garde sa valeur par défaut ; le fichier est créé au premier lancement.
public struct Reglages: Codable, Equatable {
    /// La barre est-elle affichée et ⌘L actif ?
    public var actif = true
    /// "auto", "barre-outils" ou "dessous".
    public var position: ModePlacement = .auto
    public var largeurMin: Double = 180
    public var largeurMax: Double = 900
    /// Au repos : fil d'Ariane cliquable (true) ou simple texte du chemin (false).
    public var filAriane = true
    /// Montrer les dossiers cachés dans la complétion (sinon seulement si l'on tape un « . »).
    public var dossiersCaches = false
    /// ⌘L dans les fenêtres « Ouvrir » et « Enregistrer » des autres apps (envoi d'un fichier sur un site…).
    public var dialogues = true
    /// Décalage manuel de la barre, en points, si on veut l'ajuster à l'œil.
    public var decalageX: Double = 0
    public var decalageY: Double = 0

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Reglages()
        actif = try c.decodeIfPresent(Bool.self, forKey: .actif) ?? d.actif
        position = (try? c.decodeIfPresent(ModePlacement.self, forKey: .position)) ?? d.position
        largeurMin = try c.decodeIfPresent(Double.self, forKey: .largeurMin) ?? d.largeurMin
        largeurMax = try c.decodeIfPresent(Double.self, forKey: .largeurMax) ?? d.largeurMax
        filAriane = try c.decodeIfPresent(Bool.self, forKey: .filAriane) ?? d.filAriane
        dossiersCaches = try c.decodeIfPresent(Bool.self, forKey: .dossiersCaches) ?? d.dossiersCaches
        dialogues = try c.decodeIfPresent(Bool.self, forKey: .dialogues) ?? d.dialogues
        decalageX = try c.decodeIfPresent(Double.self, forKey: .decalageX) ?? d.decalageX
        decalageY = try c.decodeIfPresent(Double.self, forKey: .decalageY) ?? d.decalageY
    }

    public static var dossier: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Finder+", isDirectory: true)
    }
    public static var fichier: URL { dossier.appendingPathComponent("reglages.json") }
    /// Réglages de l'outil quand il s'appelait « Adresse » (jusqu'au 15 nov. 2026), repris au premier lancement.
    static var ancienFichier: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Adresse/reglages.json")
    }

    /// Lit le fichier ; renvoie les réglages et un message d'erreur s'il est illisible (défauts alors utilisés).
    public static func charger(depuis url: URL = fichier) -> (Reglages, String?) {
        let fm = FileManager.default
        if url == fichier, !fm.fileExists(atPath: url.path), fm.fileExists(atPath: ancienFichier.path) {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: ancienFichier, to: url)
        }
        guard let donnees = try? Data(contentsOf: url) else {
            let defauts = Reglages()
            try? defauts.enregistrer(vers: url)
            return (defauts, nil)
        }
        do { return (try JSONDecoder().decode(Reglages.self, from: donnees), nil) }
        catch { return (Reglages(), "reglages.json illisible, réglages par défaut utilisés") }
    }

    public func enregistrer(vers url: URL = fichier) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encodeur = JSONEncoder()
        encodeur.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encodeur.encode(self).write(to: url, options: .atomic)
    }
}
