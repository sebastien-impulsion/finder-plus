import CoreGraphics
import Foundation

/// Un élément cliquable du fil d'Ariane (« ~ › projects › videos »).
public struct Segment: Equatable {
    public let titre: String
    public let chemin: String
    /// Symbole SF affiché devant le titre (maison, disque, iCloud…), ou nil.
    public let symbole: String?

    public init(titre: String, chemin: String, symbole: String? = nil) {
        self.titre = titre
        self.chemin = chemin
        self.symbole = symbole
    }
}

public enum FilAriane {
    /// Découpe un chemin absolu en segments lisibles. Le dossier personnel, iCloud Drive, les dossiers
    /// des services de stockage (Google Drive, OneDrive…), la Corbeille et les volumes ont un titre propre.
    public static func segments(chemin: String, maison: String, nomDisqueSysteme: String = "Macintosh HD") -> [Segment] {
        var racine: Segment
        var reste: String

        let icloud = maison + "/Library/Mobile Documents/com~apple~CloudDocs"
        let stockage = maison + "/Library/CloudStorage/"
        let corbeille = maison + "/.Trash"

        if let suite = suffixe(de: chemin, apres: icloud) {
            racine = Segment(titre: "iCloud Drive", chemin: icloud, symbole: "icloud")
            reste = suite
        } else if chemin.hasPrefix(stockage) {
            let apres = String(chemin.dropFirst(stockage.count))
            let nom = apres.split(separator: "/").first.map(String.init) ?? apres
            racine = Segment(titre: titreStockage(nom), chemin: stockage + nom, symbole: "cloud")
            reste = String(apres.dropFirst(nom.count))
        } else if let suite = suffixe(de: chemin, apres: corbeille) {
            racine = Segment(titre: "Corbeille", chemin: corbeille, symbole: "trash")
            reste = suite
        } else if let suite = suffixe(de: chemin, apres: maison) {
            racine = Segment(titre: (maison as NSString).lastPathComponent, chemin: maison, symbole: "house")
            reste = suite
        } else if chemin.hasPrefix("/Volumes/") {
            let apres = String(chemin.dropFirst("/Volumes/".count))
            let nom = apres.split(separator: "/").first.map(String.init) ?? apres
            racine = Segment(titre: nom, chemin: "/Volumes/" + nom, symbole: "externaldrive")
            reste = String(apres.dropFirst(nom.count))
        } else {
            racine = Segment(titre: nomDisqueSysteme, chemin: "/", symbole: "internaldrive")
            reste = chemin
        }

        var resultat = [racine]
        var courant = racine.chemin
        for composant in reste.split(separator: "/") {
            courant = courant == "/" ? "/" + composant : courant + "/" + composant
            resultat.append(Segment(titre: String(composant), chemin: courant))
        }
        return resultat
    }

    /// « GoogleDrive-name@example.com » → « Google Drive (name@example.com) ».
    static func titreStockage(_ nom: String) -> String {
        let services = ["GoogleDrive": "Google Drive", "OneDrive": "OneDrive", "Dropbox": "Dropbox", "Box": "Box"]
        guard let tiret = nom.firstIndex(of: "-") else { return services[nom] ?? nom }
        let service = String(nom[..<tiret])
        let compte = String(nom[nom.index(after: tiret)...])
        return "\(services[service] ?? service) (\(compte))"
    }

    private static func suffixe(de chemin: String, apres prefixe: String) -> String? {
        if chemin == prefixe { return "" }
        if chemin.hasPrefix(prefixe + "/") { return String(chemin.dropFirst(prefixe.count)) }
        return nil
    }

    /// Quand tout ne tient pas, on garde les derniers segments et on met « … » devant.
    /// Renvoie l'indice du premier segment affiché et s'il faut l'ellipse. Le dernier segment est toujours gardé.
    public static func visibles(largeurs: [CGFloat], separateur: CGFloat, ellipse: CGFloat, disponible: CGFloat) -> (debut: Int, ellipse: Bool) {
        guard !largeurs.isEmpty else { return (0, false) }
        let total = largeurs.reduce(0, +) + separateur * CGFloat(largeurs.count - 1)
        if total <= disponible { return (0, false) }
        var debut = largeurs.count - 1
        var somme = largeurs[debut] + ellipse + separateur
        while debut > 0 {
            let suivant = somme + largeurs[debut - 1] + separateur
            if suivant > disponible { break }
            somme = suivant
            debut -= 1
        }
        return (debut, true)
    }
}
