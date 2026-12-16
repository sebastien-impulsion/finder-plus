import FinderPlusKit
import AppKit

enum Diagnostic {
    static func lancer() {
        let (reglages, erreur) = Reglages.charger(depuis: FileManager.default.temporaryDirectory.appendingPathComponent("adresse-diagnostic.json"))
        print("réglages par défaut : position \(reglages.position.rawValue), largeur \(Int(reglages.largeurMin))–\(Int(reglages.largeurMax))\(erreur.map { " (\($0))" } ?? "")")
        print("Accessibilité : \(SuiviFinder.accessibiliteAccordee ? "accordée" : "absente")")
        let pilote = PiloteFinder()
        print("Pilotage du Finder : \(pilote.verifierPermission())")
        // Lancé depuis un terminal, ce processus a les permissions du terminal, pas celles de Finder+.app :
        // l'état vu par l'app en cours se lit dans son journal.
        print("  (permissions de ce processus : depuis un terminal, ce sont celles du terminal)")
        print("Finder+ en cours, selon son journal : \(dernieresPermissionsJournal() ?? "rien de journalisé")")
        guard let finder = applicationFinder() else { print("Finder introuvable"); return }
        print("Finder au premier plan : \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleFinder ? "oui" : "non")")
        let suivi = SuiviFinder()
        if SuiviFinder.accessibiliteAccordee {
            if let e = suivi.lireUneFois(pid: finder.processIdentifier) {
                print("fenêtre « \(e.titre ?? "?") » \(e.cadre), identifiant \(e.identifiant.map(String.init) ?? "?")")
                print("barre d'outils \(e.entrees.barreOutils.map { "\($0)" } ?? "aucune"), zone du titre \(e.entrees.zoneTitre.map { "\($0)" } ?? "aucune"), \(e.entrees.obstacles.count) contrôles")
                if let p = CalculPlacement.calculer(e.entrees, mode: reglages.position, largeurMin: reglages.largeurMin, largeurMax: reglages.largeurMax) {
                    print("barre : \(p.lieu) \(p.cadre) (AppKit \(Ecran.versCocoa(p.cadre)))")
                } else {
                    print("barre : pas de place (cachée, ⌘L ouvre une barre temporaire)")
                }
                if let id = e.identifiant, let serveur = SuiviFinder.cadreServeur(id) {
                    print("cadre selon le serveur de fenêtres : \(serveur) \(serveur == e.cadre ? "(identique)" : "(différent)")")
                }
            } else {
                print("pas de fenêtre de navigation au premier plan du Finder (bureau, Infos, plein écran…)")
            }
        }
        if let etat = pilote.etat() {
            let maison = NSHomeDirectory()
            if let c = etat.chemin.map(Saisie.normaliser) {
                print("dossier : \(Saisie.abreger(c, maison: maison))")
                print("fil d'Ariane : " + FilAriane.segments(chemin: c, maison: maison).map(\.titre).joined(separator: " › "))
            } else {
                print("fenêtre sans dossier réel : « \(etat.nom ?? "?") »")
            }
        } else {
            print("dossier : illisible (pilotage du Finder non autorisé ou aucune fenêtre)")
        }
    }

    /// Dernière ligne du journal qui donne l'état des deux permissions (au lancement, puis à chaque changement).
    private static func dernieresPermissionsJournal() -> String? {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Finder+.log")
        guard let texte = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return texte.split(separator: "\n").last { $0.contains("Accessibilité ") && $0.contains("pilotage du Finder ") }.map(String.init)
    }
}
