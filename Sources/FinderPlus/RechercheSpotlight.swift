import FinderPlusKit
import Foundation

/// Interroge Spotlight par nom, sans rien bloquer : la requête tourne en arrière-plan et les
/// résultats arrivent par `surResultats`, sur le fil principal. Une nouvelle frappe annule la précédente.
///
/// Deux passes. La première cherche chaque mot au début d'un mot du nom. Si elle trouve moins de
/// `seuilLarge` résultats, une seconde, plus large (3 premières lettres de chaque mot), garde ce qui
/// ressemble à une faute près (`Recherche.approche`) et l'ajoute après les résultats exacts.
final class RechercheSpotlight {
    /// (saisie cherchée, candidats classés, recherche finie). Appelé au fil de la collecte, puis une dernière fois à la fin.
    var surResultats: ((String, [Candidat], Bool) -> Void)?
    var afficherCaches = false

    /// Au-delà, on ne lit plus les résultats : le classement porte sur les premiers trouvés.
    static let lusMax = 4000
    /// En dessous de ce nombre de résultats exacts, on lance la passe large.
    static let seuilLarge = 8
    private let maison = NSHomeDirectory()
    private var requete: NSMetadataQuery?
    private var saisie = ""
    private var termes: [String] = []
    private var large = false
    /// Résultats de la première passe, gardés pendant la seconde.
    private var exacts: [Recherche.Element] = []
    private var attente: DispatchWorkItem?
    private var observateurs: [NSObjectProtocol] = []

    /// Lance la recherche après un court délai (les frappes rapides n'en lancent qu'une).
    func chercher(_ texte: String, delai: TimeInterval = 0.12) {
        let t = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != saisie || (requete == nil && attente == nil) else { return }
        annuler()
        saisie = t
        let travail = DispatchWorkItem { [weak self] in self?.demarrer() }
        attente = travail
        DispatchQueue.main.asyncAfter(deadline: .now() + delai, execute: travail)
    }

    func annuler() {
        attente?.cancel()
        attente = nil
        arreterRequete()
        requete = nil
        saisie = ""
        exacts = []
        large = false
    }

    private func arreterRequete() {
        requete?.stop()
        observateurs.forEach(NotificationCenter.default.removeObserver)
        observateurs = []
    }

    private func demarrer() {
        attente = nil
        termes = Recherche.termes(saisie)
        large = false
        exacts = []
        guard !termes.isEmpty else { return }
        lancer(Recherche.requete(termes: termes))
    }

    private func lancer(_ chaine: String) {
        guard let predicat = NSPredicate(fromMetadataQueryString: chaine) else {
            journal("requête Spotlight refusée : \(chaine)")
            return
        }
        let q = NSMetadataQuery()
        q.predicate = predicat
        let contenu = (try? FileManager.default.contentsOfDirectory(atPath: maison)) ?? []
        q.searchScopes = Recherche.portees(maison: maison, contenu: contenu)
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        q.notificationBatchingInterval = 0.15
        let centre = NotificationCenter.default
        observateurs = [
            centre.addObserver(forName: .NSMetadataQueryGatheringProgress, object: q, queue: .main) { [weak self] _ in
                self?.lire(q, fin: false)
            },
            centre.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
                self?.lire(q, fin: true)
            },
        ]
        requete = q
        if !q.start() { journal("recherche Spotlight impossible : \(saisie)") }
    }

    private func lire(_ q: NSMetadataQuery, fin: Bool) {
        guard q === requete else { return }
        q.disableUpdates()
        let n = min(q.resultCount, Self.lusMax)
        var elements: [Recherche.Element] = []
        elements.reserveCapacity(n)
        for i in 0..<n {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let chemin = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            if Recherche.ecarte(chemin, maison: maison, caches: afficherCaches) { continue }
            let nomFichier = item.value(forAttribute: NSMetadataItemFSNameKey) as? String ?? (chemin as NSString).lastPathComponent
            let nom = item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String ?? nomFichier
            var approche = false
            if large {
                // Seconde passe : ce qui correspond exactement est déjà dans `exacts` ; on garde le reste
                // s'il ressemble à une faute près.
                let exact = Recherche.plages(nom: nom, termes: termes).count == termes.count
                    || Recherche.plages(nom: nomFichier, termes: termes).count == termes.count
                if exact { continue }
                guard Recherche.approche(nom: nom, termes: termes) || Recherche.approche(nom: nomFichier, termes: termes) else { continue }
                approche = true
            }
            let types = item.value(forAttribute: "kMDItemContentTypeTree") as? [String] ?? []
            // Dernière ouverture réelle seulement : la date de modification avantagerait les dossiers de code.
            let usage = item.value(forAttribute: "kMDItemLastUsedDate") as? Date
            elements.append(.init(chemin: chemin, nom: nom, genre: Recherche.genre(types: types), dernierUsage: usage, approche: approche))
        }
        q.enableUpdates()
        let texte = saisie
        let tous = large ? exacts + elements : elements
        let candidats = Recherche.classer(tous, saisie: texte, maison: maison, caches: afficherCaches)
        guard fin else {
            surResultats?(texte, candidats, false)
            return
        }
        arreterRequete()
        if !large, candidats.count < Self.seuilLarge, let chaine = Recherche.requeteLarge(termes: termes) {
            surResultats?(texte, candidats, false)
            exacts = elements
            large = true
            lancer(chaine)
            return
        }
        surResultats?(texte, candidats, true)
    }

    /// Pour le mode `--recherche` : attend la fin de la recherche (fil principal requis).
    func chercherEtAttendre(_ texte: String, delaiMax: TimeInterval = 8) -> [Candidat] {
        var resultat: [Candidat] = []
        var fini = false
        let precedent = surResultats
        surResultats = { _, c, f in resultat = c; fini = f }
        chercher(texte, delai: 0)
        let limite = Date().addingTimeInterval(delaiMax)
        while !fini, Date() < limite {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        surResultats = precedent
        return resultat
    }
}
