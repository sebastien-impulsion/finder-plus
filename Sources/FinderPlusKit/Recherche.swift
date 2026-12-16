import Foundation

/// Recherche par nom dans la barre : quand la saisie n'a pas l'air d'un chemin, Finder+ interroge
/// Spotlight et propose les applications, dossiers et fichiers dont un mot du nom commence par ce
/// que l'on tape (casse et accents ignorés), comme la recherche Spotlight de macOS.
/// Ici, tout ce qui se teste sans Spotlight : détection, requête, exclusions, classement.
public enum Recherche {
    /// Nombre de caractères à partir duquel on interroge Spotlight.
    public static let longueurMin = 2
    public static let maxApplications = 5
    public static let maxDossiers = 15
    public static let maxFichiers = 25

    /// Vrai si la saisie ressemble à un nom à chercher plutôt qu'à un chemin.
    /// Un chemin contient un /, ou commence par ~ . " ' ou file:.
    public static func estRecherche(_ texte: String) -> Bool {
        let t = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= longueurMin, !t.contains("/") else { return false }
        if let c = t.first, "~.\"'\u{201C}\u{2018}«\\".contains(c) { return false }
        if t.lowercased().hasPrefix("file:") { return false }
        return true
    }

    /// Mots de la saisie (au plus 6), rendus plus permissifs :
    /// - coupés aux espaces et à la ponctuation (« photo-seb », « 16 nov. » donnent deux mots) ;
    /// - les lettres seules sont écartées s'il reste d'autres mots (« l'agence » cherche « agence ») ;
    /// - pluriel ramené au singulier (« photos » cherche « photo… », qui trouve aussi « photos »).
    public static func termes(_ texte: String) -> [String] {
        let bruts = texte.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
        let utiles = bruts.contains { $0.count > 1 } ? bruts.filter { $0.count > 1 } : bruts
        return Array(utiles.map(singulier).prefix(6))
    }

    /// « photos » → « photo », « travaux » → « travau » : la recherche par début de mot trouve alors
    /// le singulier comme le pluriel. Les nombres et les mots courts restent tels quels.
    static func singulier(_ mot: String) -> String {
        guard !mot.allSatisfy(\.isNumber), let fin = mot.last?.lowercased() else { return mot }
        if fin == "s", mot.count >= 4 { return String(mot.dropLast()) }
        if fin == "x", mot.count >= 5 { return String(mot.dropLast()) }
        return mot
    }

    /// Seconde passe, quand la première trouve peu : chaque mot de 4 lettres ou plus réduit à ses
    /// 3 premières lettres. Les résultats sont ensuite filtrés par `approche`. nil si rien à élargir.
    public static func requeteLarge(termes: [String]) -> String? {
        guard termes.contains(where: { $0.count >= 4 }) else { return nil }
        return requete(termes: termes.map { $0.count >= 4 ? String($0.prefix(3)) : $0 })
    }

    /// Fautes tolérées pour un mot tapé : aucune jusqu'à 3 lettres, une jusqu'à 7, deux au-delà.
    static func tolerance(_ mot: String) -> Int { mot.count <= 3 ? 0 : (mot.count <= 7 ? 1 : 2) }

    /// Mots d'un nom, pliés (casse, accents) : coupés à la ponctuation, aux majuscules internes
    /// (« HiggsfieldFinal ») et entre lettres et chiffres (« montage4k »).
    static func mots(_ nom: String) -> [String] {
        var resultat: [String] = []
        var courant = ""
        var precedent: Character?
        for c in nom {
            guard c.isLetter || c.isNumber else {
                if !courant.isEmpty { resultat.append(courant); courant = "" }
                precedent = nil
                continue
            }
            if let p = precedent, (p.isLowercase && c.isUppercase) || (p.isLetter && c.isNumber) || (p.isNumber && c.isLetter) {
                resultat.append(courant)
                courant = ""
            }
            courant.append(c)
            precedent = c
        }
        if !courant.isEmpty { resultat.append(courant) }
        return resultat.map(plier)
    }

    /// Vrai si chaque mot tapé ressemble au début d'un mot du nom, à quelques fautes près
    /// (lettre en trop, en moins, remplacée ou deux lettres inversées).
    public static func approche(nom: String, termes: [String]) -> Bool {
        let motsDuNom = mots(nom).map(Array.init)
        return termes.allSatisfy { terme in
            let t = Array(plier(terme))
            let tol = tolerance(terme)
            return motsDuNom.contains { m in
                if m.starts(with: t) { return true }
                guard tol > 0 else { return false }
                return distance(t, m) <= tol || distance(t, Array(m.prefix(t.count))) <= tol
            }
        }
    }

    /// Distance d'édition avec inversion de deux lettres voisines (Damerau, alignement optimal).
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cout = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cout)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[a.count][b.count]
    }

    /// Requête Spotlight : chaque mot tapé doit commencer un mot du nom affiché ou du nom de fichier.
    public static func requete(termes: [String]) -> String {
        termes.map { t in
            let e = echapper(t)
            return "(kMDItemDisplayName == \"\(e)*\"cdw || kMDItemFSName == \"\(e)*\"cdw)"
        }.joined(separator: " && ")
    }

    static func echapper(_ t: String) -> String {
        var r = ""
        for c in t {
            if "\\\"*?".contains(c) { r.append("\\") }
            r.append(c)
        }
        return r
    }

    // MARK: Où chercher, quoi écarter

    /// Dossiers de la maison à fouiller : tous ceux du premier niveau sauf Library et les cachés,
    /// plus iCloud Drive et les disques en ligne (Google Drive…), qui vivent dans Library.
    public static func portees(maison: String, contenu: [String]) -> [String] {
        var p = contenu.filter { !$0.hasPrefix(".") && $0 != "Library" }.sorted().map { maison + "/" + $0 }
        p += [maison + "/Library/Mobile Documents/com~apple~CloudDocs", maison + "/Library/CloudStorage"]
        p += ["/Applications", "/System/Applications"]
        return p
    }

    /// Dossiers de travail qui noieraient les résultats (dépendances, caches de compilation…).
    static let dossiersEcartes: Set<String> = ["node_modules", "DerivedData", "__pycache__", "site-packages",
                                               "Pods", "venv", "bower_components", "vendor"]
    /// Paquets : on propose le paquet lui-même, jamais ce qu'il contient.
    static let paquets: Set<String> = ["app", "bundle", "framework", "plugin", "appex", "kext", "xpc", "photoslibrary",
                                       "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band",
                                       "xcodeproj", "xcworkspace", "xcassets", "playground", "rtfd", "pages", "numbers",
                                       "key", "sparsebundle", "photolibrary", "aplibrary", "lrlibrary", "noindex"]

    /// Vrai si le chemin n'a rien à faire dans les résultats.
    public static func ecarte(_ chemin: String, maison: String, caches: Bool = false) -> Bool {
        if chemin.hasPrefix(maison + "/Library/") {
            let reste = chemin.dropFirst(maison.count + "/Library/".count)
            guard reste.hasPrefix("Mobile Documents/com~apple~CloudDocs/") || reste.hasPrefix("CloudStorage/") else { return true }
        }
        let composants = chemin.split(separator: "/")
        for (i, c) in composants.enumerated() {
            if !caches, c.hasPrefix(".") { return true }
            if dossiersEcartes.contains(String(c)) { return true }
            if i < composants.count - 1, let point = c.lastIndex(of: "."),
               paquets.contains(c[c.index(after: point)...].lowercased()) { return true }
        }
        return false
    }

    // MARK: Classement

    public enum Genre: Equatable { case application, dossier, fichier }

    /// Un résultat brut de Spotlight.
    public struct Element: Equatable {
        public let chemin: String
        public let nom: String
        public let genre: Genre
        public let dernierUsage: Date?
        /// Trouvé par la seconde passe, à une faute près : classé après les résultats exacts.
        public let approche: Bool
        public init(chemin: String, nom: String, genre: Genre, dernierUsage: Date?, approche: Bool = false) {
            self.chemin = chemin
            self.nom = nom
            self.genre = genre
            self.dernierUsage = dernierUsage
            self.approche = approche
        }
    }

    /// Genre d'après l'arbre des types Spotlight (kMDItemContentTypeTree).
    public static func genre(types: [String]) -> Genre {
        if types.contains("com.apple.application-bundle") || types.contains("com.apple.application") { return .application }
        if types.contains("public.folder") && !types.contains("com.apple.package") { return .dossier }
        if types.contains("public.volume") { return .dossier }
        return .fichier
    }

    static func plier(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// 0 : le nom (sans extension) est exactement la saisie ; 1 : il commence par elle ; 2 : sinon.
    /// Mots comparés après pliage et découpe : « photos seb » et « photo-seb.jpg » sont égaux.
    static func score(nom: String, saisie: String) -> Int {
        let s = termes(saisie).map(plier).joined(separator: " ")
        let base = mots((nom as NSString).deletingPathExtension).joined(separator: " ")
        let complet = mots(nom).joined(separator: " ")
        if base == s || complet == s { return 0 }
        if base.hasPrefix(s) { return 1 }
        return 2
    }

    /// Dossiers de code et de travail : leurs résultats passent après tous les autres.
    static let dossiersBruyants: Set<String> = ["src", "lib", "dist", "build", "out", "tmp", "temp", "artifacts", "components",
                                                "workspace", "_db_raw", "api", "public", "assets", "test", "tests"]

    /// 1 si le chemin passe par un dossier de code, une archive ou un clone périmé, sinon 0.
    static func bruit(_ chemin: String) -> Int {
        let composants = chemin.split(separator: "/").dropLast()
        return composants.contains { dossiersBruyants.contains($0.lowercased()) || $0.hasPrefix("_ARCHIVE") } ? 1 : 0
    }

    /// Trie et limite : résultats exacts puis à une faute près ; dans chacun, applications, puis dossiers,
    /// puis fichiers. Dans chaque groupe : hors des dossiers
    /// de code d'abord, puis le nom le plus proche de la saisie, le plus récemment ouvert, le chemin le
    /// moins profond.
    public static func classer(_ elements: [Element], saisie: String, maison: String, caches: Bool = false) -> [Candidat] {
        var vus = Set<String>()
        let gardes = elements.filter { !ecarte($0.chemin, maison: maison, caches: caches) && vus.insert($0.chemin).inserted }
        func trier(_ g: Genre, _ max: Int, approches: Bool) -> [Element] {
            gardes.filter { $0.genre == g && $0.approche == approches }
                .map { (e: $0, s: $0.approche ? 3 : score(nom: $0.nom, saisie: saisie), b: bruit($0.chemin), p: $0.chemin.split(separator: "/").count) }
                .sorted { a, b in
                    if a.b != b.b { return a.b < b.b }
                    if a.s != b.s { return a.s < b.s }
                    let da = a.e.dernierUsage ?? .distantPast, db = b.e.dernierUsage ?? .distantPast
                    if da != db { return da > db }
                    if a.p != b.p { return a.p < b.p }
                    return a.e.nom.localizedStandardCompare(b.e.nom) == .orderedAscending
                }
                .prefix(max).map(\.e)
        }
        // Tous les résultats exacts d'abord, puis ceux trouvés à une faute près, chacun par genre.
        let exacts = trier(.application, maxApplications, approches: false) + trier(.dossier, maxDossiers, approches: false)
            + trier(.fichier, maxFichiers, approches: false)
        func reste(_ g: Genre, _ max: Int) -> Int { Swift.max(0, max - exacts.filter { $0.genre == g }.count) }
        let approches = trier(.application, reste(.application, maxApplications), approches: true)
            + trier(.dossier, reste(.dossier, maxDossiers), approches: true) + trier(.fichier, reste(.fichier, maxFichiers), approches: true)
        let tries = exacts + approches
        return tries.map { e in
            let nom = e.genre == .application && e.nom.lowercased().hasSuffix(".app") ? String(e.nom.dropLast(4)) : e.nom
            let parent = (e.chemin as NSString).deletingLastPathComponent
            let genre: Candidat.Genre = e.genre == .application ? .application : (e.genre == .dossier ? .dossier : .fichier)
            return Candidat(nom: nom, texte: Saisie.abreger(e.chemin, maison: maison), chemin: e.chemin,
                            genre: genre, detail: Saisie.abreger(parent, maison: maison))
        }
    }

    /// Passages du nom à mettre en gras : chaque mot tapé, là où il commence un mot du nom.
    public static func plages(nom: String, termes: [String]) -> [Range<String.Index>] {
        var resultat: [Range<String.Index>] = []
        let options: String.CompareOptions = [.anchored, .caseInsensitive, .diacriticInsensitive]
        for t in termes where !t.isEmpty {
            var i = nom.startIndex
            var precedent: Character?
            while i < nom.endIndex {
                let c = nom[i]
                let debutDeMot = precedent.map { p in
                    !(p.isLetter || p.isNumber) || (p.isLowercase && c.isUppercase) || (p.isLetter && c.isNumber) || (p.isNumber && c.isLetter)
                } ?? true
                if debutDeMot, let r = nom.range(of: t, options: options, range: i..<nom.endIndex) {
                    resultat.append(r)
                    break
                }
                precedent = c
                i = nom.index(after: i)
            }
        }
        return resultat
    }
}
