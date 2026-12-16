import Foundation

/// Une ligne de la liste déroulante : un sous-dossier complété, ou un résultat de recherche.
public struct Candidat: Equatable {
    public enum Genre: Equatable {
        /// Sous-dossier proposé par la complétion du chemin tapé.
        case sousDossier
        /// Résultats de la recherche par nom (Spotlight).
        case application, dossier, fichier
    }
    public let nom: String
    /// Texte qui remplacera la saisie si on choisit ce candidat (sans / final).
    public let texte: String
    public let chemin: String
    public let genre: Genre
    /// Emplacement affiché en gris à côté du nom (résultats de recherche).
    public let detail: String?

    public init(nom: String, texte: String, chemin: String, genre: Genre = .sousDossier, detail: String? = nil) {
        self.nom = nom
        self.texte = texte
        self.chemin = chemin
        self.genre = genre
        self.detail = detail
    }

    /// Un dossier dans lequel on peut entrer (Tab ajoute alors un / pour enchaîner).
    public var estDossier: Bool { genre == .sousDossier || genre == .dossier }
}

public struct Suggestions: Equatable {
    /// Partie de la saisie conservée telle quelle (jusqu'au dernier / compris).
    public let base: String
    /// Début de nom tapé après le dernier /.
    public let prefixe: String
    public let candidats: [Candidat]
    /// Mots cherchés, quand la liste contient des résultats de recherche (mis en gras dans les noms).
    public let termes: [String]

    public init(base: String, prefixe: String, candidats: [Candidat], termes: [String] = []) {
        self.base = base
        self.prefixe = prefixe
        self.candidats = candidats
        self.termes = termes
    }

    public var recherche: Bool { !termes.isEmpty }
    public static let vide = Suggestions(base: "", prefixe: "", candidats: [])
}

/// Propose les sous-dossiers qui commencent par ce que l'on tape, façon barre d'adresse Windows.
/// Les paquets (.app, .photoslibrary…) sont traités comme des fichiers, donc exclus.
public final class Completeur {
    public var afficherCaches = false
    public var limite = 200
    private var cache: [String: [(nom: String, cache: Bool)]] = [:]
    private let gestionnaire = FileManager.default

    public init() {}

    /// À appeler à chaque nouvelle édition, pour relire les dossiers qui ont pu changer.
    public func viderCache() { cache.removeAll() }

    public func suggestions(pour texte: String, dossierCourant: String?, maison: String) -> Suggestions {
        let saisie = texte.trimmingCharacters(in: .whitespaces)
        guard !saisie.isEmpty else { return .vide }

        let base: String
        let prefixe: String
        let dossier: String?
        if let dernier = saisie.lastIndex(of: "/") {
            base = String(saisie[...dernier])
            prefixe = String(saisie[saisie.index(after: dernier)...])
            dossier = Saisie.interpreter(base, dossierCourant: dossierCourant, maison: maison)
        } else if saisie == "~" {
            return Suggestions(base: "~/", prefixe: "", candidats: candidats(dans: maison, base: "~/", prefixe: ""))
        } else {
            base = ""
            prefixe = saisie
            dossier = dossierCourant ?? maison
        }
        guard let dossier else { return .vide }
        let liste = candidats(dans: dossier, base: base, prefixe: Saisie.retirerEchappements(prefixe))
        return Suggestions(base: base, prefixe: prefixe, candidats: liste)
    }

    private func candidats(dans dossier: String, base: String, prefixe: String) -> [Candidat] {
        let montrerCaches = afficherCaches || prefixe.hasPrefix(".")
        var resultat: [Candidat] = []
        for entree in sousDossiers(de: dossier) where montrerCaches || !entree.cache {
            if !prefixe.isEmpty,
               entree.nom.range(of: prefixe, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) == nil { continue }
            let chemin = dossier == "/" ? "/" + entree.nom : dossier + "/" + entree.nom
            resultat.append(Candidat(nom: entree.nom, texte: base + entree.nom, chemin: chemin))
            if resultat.count >= limite { break }
        }
        return resultat
    }

    private func sousDossiers(de dossier: String) -> [(nom: String, cache: Bool)] {
        if let deja = cache[dossier] { return deja }
        let url = URL(fileURLWithPath: dossier, isDirectory: true)
        let cles: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey]
        let contenu = (try? gestionnaire.contentsOfDirectory(at: url, includingPropertiesForKeys: cles, options: [])) ?? []
        var liste: [(nom: String, cache: Bool)] = []
        for element in contenu {
            guard let valeurs = try? element.resourceValues(forKeys: Set(cles)) else { continue }
            var estDossier = valeurs.isDirectory == true && valeurs.isPackage != true
            if valeurs.isSymbolicLink == true {
                let cible = element.resolvingSymlinksInPath()
                let v = try? cible.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                estDossier = v?.isDirectory == true && v?.isPackage != true
            }
            guard estDossier else { continue }
            let nom = element.lastPathComponent
            liste.append((nom, valeurs.isHidden == true || nom.hasPrefix(".")))
        }
        liste.sort { $0.nom.localizedStandardCompare($1.nom) == .orderedAscending }
        cache[dossier] = liste
        return liste
    }

    /// Début commun aux noms, sans tenir compte de la casse ni des accents (casse du premier nom).
    public static func prefixeCommun(_ noms: [String]) -> String {
        guard var commun = noms.first else { return "" }
        for nom in noms.dropFirst() {
            while !commun.isEmpty,
                  nom.range(of: commun, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) == nil {
                commun.removeLast()
            }
        }
        return commun
    }

    /// Résultat d'un appui sur Tab : le texte à mettre dans la barre et le candidat à surligner.
    /// Un candidat surligné ou unique est accepté (avec un / final pour enchaîner) ;
    /// sinon on complète jusqu'au début commun et on surligne le premier.
    /// Les résultats de recherche ne participent pas au début commun : seuls les sous-dossiers comptent.
    public static func tab(texte: String, suggestions: Suggestions, surligne: Int?) -> (texte: String, surligne: Int?) {
        let c = suggestions.candidats
        guard !c.isEmpty else { return (texte, nil) }
        func accepter(_ x: Candidat) -> String { x.estDossier ? x.texte + "/" : x.texte }
        if let i = surligne, c.indices.contains(i) { return (accepter(c[i]), nil) }
        if c.count == 1 { return (accepter(c[0]), nil) }
        let locaux = c.filter { $0.genre == .sousDossier }
        let commun = prefixeCommun(locaux.map(\.nom))
        let complete = !locaux.isEmpty && commun.count > suggestions.prefixe.count ? suggestions.base + commun : texte
        return (complete, 0)
    }
}
