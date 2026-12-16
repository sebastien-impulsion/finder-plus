import XCTest
@testable import FinderPlusKit

final class SaisieTests: XCTestCase {
    let maison = "/Users/seb"

    func testTildeEtAbsolu() {
        XCTAssertEqual(Saisie.interpreter("~", dossierCourant: nil, maison: maison), "/Users/seb")
        XCTAssertEqual(Saisie.interpreter("~/projects/", dossierCourant: nil, maison: maison), "/Users/seb/projects")
        XCTAssertEqual(Saisie.interpreter("/Applications", dossierCourant: nil, maison: maison), "/Applications")
        XCTAssertEqual(Saisie.interpreter("/", dossierCourant: nil, maison: maison), "/")
        XCTAssertNil(Saisie.interpreter("   ", dossierCourant: nil, maison: maison))
    }

    func testRelatifEtPoints() {
        XCTAssertEqual(Saisie.interpreter("videos", dossierCourant: "/Users/seb/projects", maison: maison), "/Users/seb/projects/videos")
        XCTAssertEqual(Saisie.interpreter("..", dossierCourant: "/Users/seb/projects", maison: maison), "/Users/seb")
        XCTAssertEqual(Saisie.interpreter("~/a/./b/../c//", dossierCourant: nil, maison: maison), "/Users/seb/a/c")
        XCTAssertEqual(Saisie.interpreter("docs", dossierCourant: nil, maison: maison), "/Users/seb/docs")
        XCTAssertEqual(Saisie.interpreter("/..", dossierCourant: nil, maison: maison), "/")
    }

    func testCollerGuillemetsEchappementsEtURL() {
        XCTAssertEqual(Saisie.interpreter("  \"/Users/seb/Mon dossier\"\n", dossierCourant: nil, maison: maison), "/Users/seb/Mon dossier")
        XCTAssertEqual(Saisie.interpreter("'~/a b'", dossierCourant: nil, maison: maison), "/Users/seb/a b")
        XCTAssertEqual(Saisie.interpreter("\u{201C}~/x\u{201D}", dossierCourant: nil, maison: maison), "/Users/seb/x")
        XCTAssertEqual(Saisie.interpreter("~/Claude\\ Code/05\\ -\\ Projets", dossierCourant: nil, maison: maison), "/Users/seb/Claude Code/05 - Projets")
        XCTAssertEqual(Saisie.interpreter("file:///Users/seb/Mon%20dossier/", dossierCourant: nil, maison: maison), "/Users/seb/Mon dossier")
        XCTAssertEqual(Saisie.interpreter("FILE:///tmp", dossierCourant: nil, maison: maison), "/tmp")
    }

    func testAbreger() {
        XCTAssertEqual(Saisie.abreger("/Users/seb", maison: maison), "~")
        XCTAssertEqual(Saisie.abreger("/Users/seb/projects", maison: maison), "~/projects")
        XCTAssertEqual(Saisie.abreger("/Users/sebastien", maison: maison), "/Users/sebastien")
        XCTAssertEqual(Saisie.abreger("/Applications", maison: maison), "/Applications")
    }
}

final class CompletionTests: XCTestCase {
    var racine: String!

    override func setUpWithError() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("adresse-tests-\(UUID().uuidString)")
        racine = url.path
        let fm = FileManager.default
        for d in ["Videos", "vidéos-brutes", "Visuels", "Documents", ".cache", "Outil.app/Contents", "Musique"] {
            try fm.createDirectory(atPath: racine + "/" + d, withIntermediateDirectories: true)
        }
        fm.createFile(atPath: racine + "/video.mp4", contents: Data())
        try fm.createSymbolicLink(atPath: racine + "/raccourci-docs", withDestinationPath: racine + "/Documents")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: racine) }

    func testPrefixeInsensibleCasseEtAccents() {
        let c = Completeur()
        let s = c.suggestions(pour: racine + "/vi", dossierCourant: nil, maison: "/nulle-part")
        XCTAssertEqual(s.base, racine + "/")
        XCTAssertEqual(s.prefixe, "vi")
        XCTAssertEqual(s.candidats.map(\.nom), ["Videos", "vidéos-brutes", "Visuels"])
        XCTAssertEqual(s.candidats.first?.chemin, racine + "/Videos")
        XCTAssertEqual(s.candidats.first?.texte, racine + "/Videos")
        // « vide » doit trouver « vidéos-brutes » (accent ignoré) mais pas « Videos ».
        XCTAssertEqual(c.suggestions(pour: racine + "/vidé", dossierCourant: nil, maison: "/x").candidats.map(\.nom), ["Videos", "vidéos-brutes"])
    }

    func testFichiersPaquetsEtCachesExclus() {
        let c = Completeur()
        let noms = c.suggestions(pour: racine + "/", dossierCourant: nil, maison: "/x").candidats.map(\.nom)
        XCTAssertEqual(noms, ["Documents", "Musique", "raccourci-docs", "Videos", "vidéos-brutes", "Visuels"])
        XCTAssertFalse(noms.contains("Outil.app"))
        XCTAssertFalse(noms.contains("video.mp4"))
        XCTAssertEqual(c.suggestions(pour: racine + "/.c", dossierCourant: nil, maison: "/x").candidats.map(\.nom), [".cache"])
        c.afficherCaches = true
        c.viderCache()
        XCTAssertTrue(c.suggestions(pour: racine + "/", dossierCourant: nil, maison: "/x").candidats.map(\.nom).contains(".cache"))
    }

    func testRelatifAuDossierCourantEtTilde() {
        let c = Completeur()
        let s = c.suggestions(pour: "Mu", dossierCourant: racine, maison: "/x")
        XCTAssertEqual(s.base, "")
        XCTAssertEqual(s.candidats.map(\.texte), ["Musique"])
        let t = c.suggestions(pour: "~/Do", dossierCourant: nil, maison: racine)
        XCTAssertEqual(t.base, "~/")
        XCTAssertEqual(t.candidats.map(\.texte), ["~/Documents"])
        XCTAssertEqual(c.suggestions(pour: "~", dossierCourant: nil, maison: racine).base, "~/")
        XCTAssertTrue(c.suggestions(pour: "/dossier/inexistant/a", dossierCourant: nil, maison: "/x").candidats.isEmpty)
    }

    func testTab() {
        let c = Completeur()
        let s = c.suggestions(pour: racine + "/V", dossierCourant: nil, maison: "/x")
        // Plusieurs candidats : début commun « Vi » puis premier surligné.
        let premier = Completeur.tab(texte: racine + "/V", suggestions: s, surligne: nil)
        XCTAssertEqual(premier.texte, racine + "/Vi")
        XCTAssertEqual(premier.surligne, 0)
        // Un candidat surligné est accepté avec un / final.
        XCTAssertEqual(Completeur.tab(texte: racine + "/V", suggestions: s, surligne: 2).texte, racine + "/Visuels/")
        // Candidat unique.
        let u = c.suggestions(pour: racine + "/Mu", dossierCourant: nil, maison: "/x")
        XCTAssertEqual(Completeur.tab(texte: racine + "/Mu", suggestions: u, surligne: nil).texte, racine + "/Musique/")
        XCTAssertEqual(Completeur.prefixeCommun(["Videos", "vidéos", "Visuels"]), "Vi")
        XCTAssertEqual(Completeur.prefixeCommun([]), "")
    }
}

final class FilArianeTests: XCTestCase {
    let maison = "/Users/seb"

    func testMaisonEtSousDossiers() {
        let s = FilAriane.segments(chemin: "/Users/seb/projects/videos", maison: maison)
        XCTAssertEqual(s.map(\.titre), ["seb", "projects", "videos"])
        XCTAssertEqual(s.map(\.chemin), ["/Users/seb", "/Users/seb/projects", "/Users/seb/projects/videos"])
        XCTAssertEqual(s.first?.symbole, "house")
        XCTAssertEqual(FilAriane.segments(chemin: "/Users/seb", maison: maison).count, 1)
    }

    func testDisqueVolumesEtServices() {
        XCTAssertEqual(FilAriane.segments(chemin: "/Applications/Utilities", maison: maison).map(\.titre), ["Macintosh HD", "Applications", "Utilities"])
        XCTAssertEqual(FilAriane.segments(chemin: "/", maison: maison).map(\.chemin), ["/"])
        let v = FilAriane.segments(chemin: "/Volumes/CARTE_SD/DCIM", maison: maison)
        XCTAssertEqual(v.map(\.titre), ["CARTE_SD", "DCIM"])
        XCTAssertEqual(v.map(\.chemin), ["/Volumes/CARTE_SD", "/Volumes/CARTE_SD/DCIM"])
        let i = FilAriane.segments(chemin: "/Users/seb/Library/Mobile Documents/com~apple~CloudDocs/Factures", maison: maison)
        XCTAssertEqual(i.map(\.titre), ["iCloud Drive", "Factures"])
        let g = FilAriane.segments(chemin: "/Users/seb/Library/CloudStorage/GoogleDrive-name@example.com/Mon Drive", maison: maison)
        XCTAssertEqual(g.map(\.titre), ["Google Drive (name@example.com)", "Mon Drive"])
        XCTAssertEqual(FilAriane.segments(chemin: "/Users/seb/.Trash", maison: maison).map(\.titre), ["Corbeille"])
    }

    func testVisibles() {
        // Tout tient.
        XCTAssertEqual(FilAriane.visibles(largeurs: [50, 60, 70], separateur: 10, ellipse: 20, disponible: 500).debut, 0)
        // Il faut couper : on garde les derniers.
        let r = FilAriane.visibles(largeurs: [100, 100, 100, 100], separateur: 10, ellipse: 20, disponible: 250)
        XCTAssertEqual(r.debut, 2)
        XCTAssertTrue(r.ellipse)
        // Le dernier segment est toujours gardé, même trop long.
        XCTAssertEqual(FilAriane.visibles(largeurs: [100, 900], separateur: 10, ellipse: 20, disponible: 300).debut, 1)
    }
}

final class PlacementTests: XCTestCase {
    /// Mesures réelles du Finder de macOS 26.5 (fenêtre « Téléchargements » plein écran 1920 × 1080, barre latérale visible).
    func reel(fenetre: CGRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)) -> EntreesPlacement {
        EntreesPlacement(
            fenetre: fenetre,
            barreOutils: CGRect(x: 0, y: 0, width: 1920, height: 52),
            zoneTitre: CGRect(x: 314, y: 0, width: 863, height: 52),
            obstacles: [
                CGRect(x: 18, y: 18, width: 16, height: 16), CGRect(x: 41, y: 18, width: 16, height: 16), CGRect(x: 64, y: 18, width: 16, height: 16),
                CGRect(x: 237, y: 8, width: 36, height: 36), CGRect(x: 274, y: 8, width: 36, height: 36),
                CGRect(x: 1181, y: 8, width: 37, height: 36), CGRect(x: 1293, y: 8, width: 36, height: 36),
                CGRect(x: 1341, y: 0, width: 58, height: 52), CGRect(x: 1399, y: 0, width: 41, height: 52),
                CGRect(x: 1586, y: 7, width: 327, height: 38),
            ])
    }

    func testZoneDuTitreFinderReel() throws {
        let p = try XCTUnwrap(CalculPlacement.calculer(reel(), mode: .auto, largeurMin: 180, largeurMax: 900))
        XCTAssertEqual(p.lieu, .titre)
        XCTAssertEqual(p.cadre, CGRect(x: 320, y: 7, width: 851, height: 38))
        // Largeur plafonnée.
        let q = try XCTUnwrap(CalculPlacement.calculer(reel(), mode: .auto, largeurMin: 180, largeurMax: 600))
        XCTAssertEqual(q.cadre.width, 600)
        XCTAssertEqual(q.cadre.minX, 320)
    }

    func testSuiviEnDirect() throws {
        let p = try XCTUnwrap(CalculPlacement.calculer(reel(), mode: .auto, largeurMin: 180, largeurMax: 900))
        // Fenêtre déplacée de 100, 50 : même cadre décalé.
        XCTAssertEqual(p.suivre(fenetre: CGRect(x: 100, y: 50, width: 1920, height: 1080), largeurMin: 180, largeurMax: 900),
                       CGRect(x: 420, y: 57, width: 851, height: 38))
        // Fenêtre rétrécie de 400 : la barre rétrécit d'autant (le titre est ancré des deux côtés).
        XCTAssertEqual(p.suivre(fenetre: CGRect(x: 0, y: 0, width: 1520, height: 900), largeurMin: 180, largeurMax: 900)?.width, 451)
        // Trop étroite : cachée.
        XCTAssertNil(p.suivre(fenetre: CGRect(x: 0, y: 0, width: 1200, height: 900), largeurMin: 180, largeurMax: 900))
    }

    func testTitreChevaucheParUnControle() throws {
        var e = reel()
        // Un bouton personnalisé posé au milieu de la zone du titre : on garde le plus grand morceau.
        e.obstacles.append(CGRect(x: 500, y: 8, width: 36, height: 36))
        let p = try XCTUnwrap(CalculPlacement.calculer(e, mode: .auto, largeurMin: 180, largeurMax: 900))
        XCTAssertEqual(p.cadre.minX, 542)
        XCTAssertEqual(p.cadre.maxX, 1171)
        XCTAssertEqual(p.lieu, .espaceLibre)
    }

    func testSansTitreEspaceLibre() throws {
        var e = reel()
        e.zoneTitre = nil
        let p = try XCTUnwrap(CalculPlacement.calculer(e, mode: .auto, largeurMin: 180, largeurMax: 900))
        // Plus grand espace : entre Précédent/Suivant (310) et les présentations (1181).
        XCTAssertEqual(p.cadre.minX, 316)
        XCTAssertEqual(p.lieu, .espaceLibre)
    }

    func testFenetreEtroiteEtModes() throws {
        var e = reel(fenetre: CGRect(x: 0, y: 0, width: 600, height: 500))
        e.barreOutils = CGRect(x: 0, y: 0, width: 600, height: 52)
        e.zoneTitre = CGRect(x: 314, y: 0, width: 100, height: 52)
        e.obstacles = [CGRect(x: 237, y: 8, width: 73, height: 36), CGRect(x: 420, y: 8, width: 170, height: 36)]
        // Auto : pas la place dans la barre d'outils, repli sous la barre.
        let p = try XCTUnwrap(CalculPlacement.calculer(e, mode: .auto, largeurMin: 180, largeurMax: 900))
        XCTAssertEqual(p.lieu, .dessous)
        XCTAssertEqual(p.cadre, CGRect(x: 12, y: 58, width: 576, height: 30))
        // Mode barre d'outils seulement : rien.
        XCTAssertNil(CalculPlacement.calculer(e, mode: .barreOutils, largeurMin: 180, largeurMax: 900))
        // Mode dessous forcé sur une grande fenêtre.
        let d = try XCTUnwrap(CalculPlacement.calculer(reel(), mode: .dessous, largeurMin: 180, largeurMax: 900))
        XCTAssertEqual(d.cadre, CGRect(x: 12, y: 58, width: 900, height: 30))
    }

    func testIntervalles() {
        let r = CalculPlacement.plusGrandIntervalle(de: 0, a: 100, obstacles: [CGRect(x: 10, y: 0, width: 10, height: 1), CGRect(x: 60, y: 0, width: 10, height: 1)])
        XCTAssertEqual(r?.0, 20)
        XCTAssertEqual(r?.1, 60)
        XCTAssertNil(CalculPlacement.plusGrandIntervalle(de: 0, a: 10, obstacles: [CGRect(x: -5, y: 0, width: 30, height: 1)]))
    }
}

final class ReglagesTests: XCTestCase {
    func testChampsAbsentsEtInconnus() throws {
        let json = #"{"position": "dessous", "largeurMax": 700, "inconnu": 3}"#
        let r = try JSONDecoder().decode(Reglages.self, from: Data(json.utf8))
        XCTAssertEqual(r.position, .dessous)
        XCTAssertEqual(r.largeurMax, 700)
        XCTAssertTrue(r.actif)
        XCTAssertTrue(r.filAriane)
        let mauvais = try JSONDecoder().decode(Reglages.self, from: Data(#"{"position": "nimporte"}"#.utf8))
        XCTAssertEqual(mauvais.position, .auto)
    }

    func testAllerRetourFichier() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("adresse-\(UUID().uuidString)/reglages.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let (defauts, erreur) = Reglages.charger(depuis: url)
        XCTAssertNil(erreur)
        XCTAssertEqual(defauts, Reglages())
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        try Data("{ pas du json".utf8).write(to: url)
        XCTAssertNotNil(Reglages.charger(depuis: url).1)
    }
}

final class RaccourciTests: XCTestCase {
    func testCommandeLSeule() {
        XCTAssertTrue(Raccourci.estCommandeL(code: 0x25, drapeaux: .maskCommand))
        XCTAssertTrue(Raccourci.estCommandeL(code: 0x25, drapeaux: [.maskCommand, .maskAlphaShift, .maskSecondaryFn]))
        XCTAssertFalse(Raccourci.estCommandeL(code: 0x25, drapeaux: [.maskCommand, .maskShift]))
        XCTAssertFalse(Raccourci.estCommandeL(code: 0x25, drapeaux: [.maskCommand, .maskAlternate]))
        XCTAssertFalse(Raccourci.estCommandeL(code: 0x25, drapeaux: []))
        XCTAssertFalse(Raccourci.estCommandeL(code: 0x26, drapeaux: .maskCommand))
    }
}

final class RechercheTests: XCTestCase {
    let maison = "/Users/seb"

    func testCheminOuRecherche() {
        XCTAssertTrue(Recherche.estRecherche("facture"))
        XCTAssertTrue(Recherche.estRecherche("  mentorat nov "))
        XCTAssertFalse(Recherche.estRecherche("f"))
        XCTAssertFalse(Recherche.estRecherche("~/Documents"))
        XCTAssertFalse(Recherche.estRecherche("projects/videos"))
        XCTAssertFalse(Recherche.estRecherche(".."))
        XCTAssertFalse(Recherche.estRecherche("\"Mon dossier\""))
        XCTAssertFalse(Recherche.estRecherche("file:///tmp"))
    }

    func testRequeteEtEchappement() {
        XCTAssertEqual(Recherche.requete(termes: ["mentorat", "nov"]),
                       "(kMDItemDisplayName == \"mentorat*\"cdw || kMDItemFSName == \"mentorat*\"cdw) && (kMDItemDisplayName == \"nov*\"cdw || kMDItemFSName == \"nov*\"cdw)")
        XCTAssertEqual(Recherche.echapper("a\"b*c?d\\e"), "a\\\"b\\*c\\?d\\\\e")
        XCTAssertEqual(Recherche.termes("  a  b\tc "), ["a", "b", "c"])
    }

    func testExclusions() {
        XCTAssertTrue(Recherche.ecarte("/Users/seb/projects/crm/node_modules/react", maison: maison))
        XCTAssertTrue(Recherche.ecarte("/Users/seb/projects/crm/.git/config", maison: maison))
        XCTAssertTrue(Recherche.ecarte("/Users/seb/Library/Caches/x", maison: maison))
        XCTAssertTrue(Recherche.ecarte("/Applications/Xcode.app/Contents/Resources/x.png", maison: maison))
        XCTAssertFalse(Recherche.ecarte("/Applications/Xcode.app", maison: maison))
        XCTAssertFalse(Recherche.ecarte("/Users/seb/Library/Mobile Documents/com~apple~CloudDocs/Facture.pdf", maison: maison))
        XCTAssertFalse(Recherche.ecarte("/Users/seb/Library/CloudStorage/GoogleDrive-x/Mon Drive/Devis.pdf", maison: maison))
        XCTAssertFalse(Recherche.ecarte("/Users/seb/Documents/Factures", maison: maison))
        XCTAssertTrue(Recherche.ecarte("/Users/seb/.claude/notes.md", maison: maison))
        XCTAssertFalse(Recherche.ecarte("/Users/seb/.claude/notes.md", maison: maison, caches: true))
        XCTAssertEqual(Recherche.portees(maison: maison, contenu: ["Library", ".Trash", "Documents", "Applications"]),
                       ["/Users/seb/Applications", "/Users/seb/Documents", "/Users/seb/Library/Mobile Documents/com~apple~CloudDocs",
                        "/Users/seb/Library/CloudStorage", "/Applications", "/System/Applications"])
    }

    func testGenre() {
        XCTAssertEqual(Recherche.genre(types: ["com.apple.application-bundle", "com.apple.package", "public.directory"]), .application)
        XCTAssertEqual(Recherche.genre(types: ["public.folder", "public.directory"]), .dossier)
        XCTAssertEqual(Recherche.genre(types: ["com.apple.photos.library", "com.apple.package", "public.directory"]), .fichier)
        XCTAssertEqual(Recherche.genre(types: ["com.adobe.pdf", "public.data"]), .fichier)
    }

    func testClassement() {
        let vieux = Date(timeIntervalSince1970: 0), recent = Date()
        let e: [Recherche.Element] = [
            .init(chemin: "/Users/seb/Documents/Factures 2025/facture-mars.pdf", nom: "facture-mars.pdf", genre: .fichier, dernierUsage: vieux),
            .init(chemin: "/Users/seb/Documents/Factures", nom: "Factures", genre: .dossier, dernierUsage: vieux),
            .init(chemin: "/Users/seb/Desktop/facture.pdf", nom: "facture.pdf", genre: .fichier, dernierUsage: vieux),
            .init(chemin: "/Users/seb/Documents/Factures 2025", nom: "Factures 2025", genre: .dossier, dernierUsage: recent),
            .init(chemin: "/Applications/Facturation.app", nom: "Facturation.app", genre: .application, dernierUsage: nil),
            .init(chemin: "/Users/seb/dev/node_modules/facture", nom: "facture", genre: .dossier, dernierUsage: recent),
            .init(chemin: "/Users/seb/Documents/Factures", nom: "Factures", genre: .dossier, dernierUsage: vieux),
        ]
        let c = Recherche.classer(e, saisie: "facture", maison: maison)
        // À proximité égale du nom (« Factures », « Factures 2025 »), le plus récemment utilisé passe devant.
        XCTAssertEqual(c.map(\.nom), ["Facturation", "Factures 2025", "Factures", "facture.pdf", "facture-mars.pdf"])
        XCTAssertEqual(c.map(\.genre), [.application, .dossier, .dossier, .fichier, .fichier])
        XCTAssertEqual(c[2].texte, "~/Documents/Factures")
        XCTAssertEqual(c[2].detail, "~/Documents")
        XCTAssertEqual(c[0].detail, "/Applications")
    }

    func testPlagesEnGras() {
        let nom = "Mentorat Atelier novembre"
        let p = Recherche.plages(nom: nom, termes: ["nov", "mentorat"]).map { String(nom[$0]) }
        XCTAssertEqual(p, ["nov", "Mentorat"])
        XCTAssertEqual(Recherche.plages(nom: "rémunération", termes: ["remu"]).map { String("rémunération"[$0]) }, ["rému"])
        // Pas au milieu d'un mot.
        XCTAssertTrue(Recherche.plages(nom: "montage", termes: ["tage"]).isEmpty)
        XCTAssertEqual(Recherche.plages(nom: "montage-4k.mp4", termes: ["4k"]).count, 1)
        XCTAssertEqual(Recherche.plages(nom: "HiggsfieldFinal", termes: ["final"]).count, 1)
    }

    func testTabSurResultats() {
        let s = Suggestions(base: "", prefixe: "fac", candidats: [
            Candidat(nom: "Factures", texte: "~/Documents/Factures", chemin: "/Users/seb/Documents/Factures", genre: .dossier, detail: "~/Documents"),
            Candidat(nom: "facture.pdf", texte: "~/Desktop/facture.pdf", chemin: "/Users/seb/Desktop/facture.pdf", genre: .fichier, detail: "~/Desktop"),
        ], termes: ["fac"])
        XCTAssertEqual(Completeur.tab(texte: "fac", suggestions: s, surligne: 0).texte, "~/Documents/Factures/")
        XCTAssertEqual(Completeur.tab(texte: "fac", suggestions: s, surligne: 1).texte, "~/Desktop/facture.pdf")
        // Sans ligne choisie et sans sous-dossier local : on surligne la première.
        XCTAssertEqual(Completeur.tab(texte: "fac", suggestions: s, surligne: nil).texte, "fac")
        XCTAssertEqual(Completeur.tab(texte: "fac", suggestions: s, surligne: nil).surligne, 0)
    }
}

final class RechercheBruitTests: XCTestCase {
    func testDossiersDeCodeApres() {
        let e: [Recherche.Element] = [
            .init(chemin: "/Users/seb/projects/crm/src/app/api/calcom", nom: "calcom", genre: .dossier, dernierUsage: nil),
            .init(chemin: "/Users/seb/Documents/GitHub/_ARCHIVE-academie/calculators", nom: "calculators", genre: .dossier, dernierUsage: nil),
            .init(chemin: "/Users/seb/projects/course/ressources/calculateurs", nom: "calculateurs", genre: .dossier, dernierUsage: nil),
        ]
        XCTAssertEqual(Recherche.classer(e, saisie: "calc", maison: "/Users/seb").map(\.nom), ["calculateurs", "calculators", "calcom"])
    }
}

final class RechercheBruitAvantNomTests: XCTestCase {
    func testNomExactDansLeCodeApresUnPrefixeAilleurs() {
        let e: [Recherche.Element] = [
            .init(chemin: "/Users/seb/projects/crm/src/app/api/facture", nom: "facture", genre: .dossier, dernierUsage: nil),
            .init(chemin: "/Users/seb/Drive/01 - ADMIN/Factures", nom: "Factures", genre: .dossier, dernierUsage: nil),
        ]
        XCTAssertEqual(Recherche.classer(e, saisie: "facture", maison: "/Users/seb").map(\.chemin).first, "/Users/seb/Drive/01 - ADMIN/Factures")
    }
}

/// 14 nov. 2026 : « photos seb » doit trouver « photo seb », et une faute de frappe ne doit pas tout vider.
final class RecherchePermissiveTests: XCTestCase {
    func testMotsTapes() {
        XCTAssertEqual(Recherche.termes("photos seb"), ["photo", "seb"])
        XCTAssertEqual(Recherche.termes("photo-seb"), ["photo", "seb"])
        XCTAssertEqual(Recherche.termes("16 nov. 2026"), ["16", "nov", "2026"])
        XCTAssertEqual(Recherche.termes("l'agence"), ["agence"])
        XCTAssertEqual(Recherche.termes("vidéos travaux bus"), ["vidéo", "travau", "bus"])
        XCTAssertEqual(Recherche.termes("rushes"), ["rushe"])
        XCTAssertEqual(Recherche.termes("2025s 1000"), ["2025", "1000"])
    }

    func testRequeteLarge() {
        XCTAssertEqual(Recherche.requeteLarge(termes: ["mentorta", "nov"]),
                       Recherche.requete(termes: ["men", "nov"]))
        XCTAssertNil(Recherche.requeteLarge(termes: ["seb", "nov"]))
    }

    func testFautesTolerees() {
        XCTAssertTrue(Recherche.approche(nom: "Mentorat 13 nov 2026", termes: ["mentorta", "nov"]))   // inversion
        XCTAssertTrue(Recherche.approche(nom: "Mentorat 13 nov 2026", termes: ["mentrat"]))           // lettre en moins
        XCTAssertTrue(Recherche.approche(nom: "Onboarding Mentorat", termes: ["onbaording"]))         // inversion, mot long
        XCTAssertTrue(Recherche.approche(nom: "photo seb.jpg", termes: ["photso"]))
        XCTAssertTrue(Recherche.approche(nom: "HiggsfieldFinal.mp4", termes: ["finla"]))
        XCTAssertFalse(Recherche.approche(nom: "Mentorat 13 nov 2026", termes: ["mentorat", "dec"]))  // mot court : exact
        XCTAssertFalse(Recherche.approche(nom: "Factures", termes: ["photo"]))
        XCTAssertEqual(Recherche.distance(Array("abc"), Array("acb")), 1)
        XCTAssertEqual(Recherche.distance(Array("kitten"), Array("sitting")), 3)
    }

    func testPluriel() {
        let e: [Recherche.Element] = [
            .init(chemin: "/Users/seb/Pictures/photo seb", nom: "photo seb", genre: .dossier, dernierUsage: nil),
            .init(chemin: "/Users/seb/Pictures/photos seb 2024", nom: "photos seb 2024", genre: .dossier, dernierUsage: nil),
        ]
        let c = Recherche.classer(e, saisie: "photos seb", maison: "/Users/seb")
        XCTAssertEqual(c.map(\.nom), ["photo seb", "photos seb 2024"])
        XCTAssertEqual(Recherche.plages(nom: "photos seb 2024", termes: Recherche.termes("photos seb")).count, 2)
    }

    func testApprochesApresExacts() {
        let e: [Recherche.Element] = [
            .init(chemin: "/Users/seb/a/Mentorat novembre", nom: "Mentorat novembre", genre: .dossier, dernierUsage: Date(), approche: true),
            .init(chemin: "/Users/seb/b/Mentorta", nom: "Mentorta", genre: .dossier, dernierUsage: nil),
        ]
        XCTAssertEqual(Recherche.classer(e, saisie: "mentorta", maison: "/Users/seb").map(\.nom), ["Mentorta", "Mentorat novembre"])
    }
}

final class RechercheOrdreApprochesTests: XCTestCase {
    func testFichierExactAvantDossierApproche() {
        let e: [Recherche.Element] = [
            .init(chemin: "/Users/seb/projects/opencut/rust", nom: "rust", genre: .dossier, dernierUsage: nil, approche: true),
            .init(chemin: "/Users/seb/videos/rush.mp4", nom: "rush.mp4", genre: .fichier, dernierUsage: nil),
            .init(chemin: "/Users/seb/Movies/rushes", nom: "rushes", genre: .dossier, dernierUsage: nil),
        ]
        XCTAssertEqual(Recherche.classer(e, saisie: "rushs", maison: "/Users/seb").map(\.nom), ["rushes", "rush.mp4", "rust"])
    }
}

final class DialogueTests: XCTestCase {
    /// Forme d'une feuille « Ouvrir » telle que la décrit AppKit (boutons au premier niveau, navigateur dans un groupe).
    let feuilleOuvrir = ApercuAX(role: "AXSheet", enfants: [
        ApercuAX(role: "AXSplitGroup", enfants: [ApercuAX(role: "AXScrollArea", enfants: [ApercuAX(role: "AXOutline")])]),
        ApercuAX(role: "AXButton", titre: "Annuler"),
        ApercuAX(role: "AXButton", titre: "Ouvrir"),
    ])

    func testReconnuParSaForme() {
        XCTAssertTrue(Dialogue.estPanneauFichiers(feuilleOuvrir))
        let envoi = ApercuAX(role: "AXWindow", sousRole: "AXDialog", titre: "Choose File", enfants: [
            ApercuAX(role: "AXGroup", enfants: [ApercuAX(role: "AXBrowser"), ApercuAX(role: "AXButton", titre: "Cancel"),
                                                ApercuAX(role: "AXButton", titre: "Upload")]),
        ])
        XCTAssertTrue(Dialogue.estPanneauFichiers(envoi))
    }

    func testReconnuParIdentifiant() {
        XCTAssertTrue(Dialogue.estPanneauFichiers(ApercuAX(role: "AXWindow", identifiant: "save-panel")))
        XCTAssertTrue(Dialogue.candidate(role: "AXWindow", sousRole: "AXStandardWindow", identifiant: "open-panel", titre: nil))
    }

    func testAlerteEcartee() {
        // « Enregistrer les modifications ? » : Annuler + Enregistrer, mais aucun navigateur de fichiers.
        let alerte = ApercuAX(role: "AXSheet", enfants: [
            ApercuAX(role: "AXStaticText", titre: "Voulez-vous enregistrer les modifications ?"),
            ApercuAX(role: "AXButton", titre: "Ne pas enregistrer"),
            ApercuAX(role: "AXButton", titre: "Annuler"),
            ApercuAX(role: "AXButton", titre: "Enregistrer"),
        ])
        XCTAssertFalse(Dialogue.estPanneauFichiers(alerte))
    }

    func testCandidates() {
        XCTAssertTrue(Dialogue.candidate(role: "AXSheet", sousRole: nil, identifiant: nil, titre: nil))
        XCTAssertTrue(Dialogue.candidate(role: "AXWindow", sousRole: "AXDialog", identifiant: nil, titre: "Ouvrir"))
        XCTAssertTrue(Dialogue.candidate(role: "AXWindow", sousRole: "AXStandardWindow", identifiant: nil, titre: "Ouvrir"))
        // Une fenêtre ordinaire de Chrome n'est jamais parcourue.
        XCTAssertFalse(Dialogue.candidate(role: "AXWindow", sousRole: "AXStandardWindow", identifiant: nil, titre: "Gmail - Boîte de réception"))
    }

    func testPlacement() {
        let r = Dialogue.cadreBarre(fenetre: CGRect(x: 100, y: 200, width: 800, height: 500), largeurMax: 900)
        XCTAssertEqual(r, CGRect(x: 120, y: 207, width: 760, height: 38))
        XCTAssertEqual(Dialogue.cadreBarre(fenetre: CGRect(x: 0, y: 0, width: 2000, height: 500), largeurMax: 900).width, 900)
    }
}

final class DialogueReposTests: XCTestCase {
    /// Mesures réelles d'une feuille « Ouvrir » (app Claude, macOS 26, 14 nov. 2026), relatives à la feuille.
    func testPlaceSurOuEtRecherche() {
        let ou = CGRect(x: 427, y: 19, width: 232, height: 26)
        let recherche = CGRect(x: 666, y: 19, width: 196, height: 26)
        XCTAssertEqual(Dialogue.cadreRepos(ou: ou, recherche: recherche), CGRect(x: 427, y: 19, width: 435, height: 26))
        // Recherche ailleurs (autre ligne) : le menu « Où » seul.
        XCTAssertEqual(Dialogue.cadreRepos(ou: ou, recherche: CGRect(x: 666, y: 300, width: 196, height: 26)), CGRect(x: 427, y: 19, width: 232, height: 26))
        XCTAssertNil(Dialogue.cadreRepos(ou: CGRect(x: 0, y: 0, width: 120, height: 26), recherche: nil))
        XCTAssertNil(Dialogue.cadreRepos(ou: nil, recherche: recherche))
    }

    func testDossierCourant() {
        let noms = ["/Users/seb/Documents": "Documents", "/Users/seb/Documents/Factures": "Factures", "/Users/seb/Downloads": "Téléchargements"]
        let nomPour: (String) -> String = { noms[$0] ?? ($0 as NSString).lastPathComponent }
        let lignes = ["/Users/seb/Documents/a.pdf", "/Users/seb/Documents/Factures", "/Users/seb/Documents/Factures/f1.pdf",
                      "/Users/seb/Documents/b.pdf", "/Users/seb/Documents/Factures/f2.pdf"]
        XCTAssertEqual(Dialogue.dossierCourant(lignes: lignes, nomAffiche: "Documents", nomPour: nomPour), "/Users/seb/Documents")
        // Nom localisé : « Téléchargements » pour ~/Downloads.
        XCTAssertEqual(Dialogue.dossierCourant(lignes: ["/Users/seb/Downloads/x.zip"], nomAffiche: "Téléchargements", nomPour: nomPour), "/Users/seb/Downloads")
        XCTAssertNil(Dialogue.dossierCourant(lignes: [], nomAffiche: "Documents", nomPour: nomPour))
        XCTAssertNil(Dialogue.dossierCourant(lignes: ["/Users/seb/Downloads/x.zip"], nomAffiche: "Documents", nomPour: nomPour))
    }
}
