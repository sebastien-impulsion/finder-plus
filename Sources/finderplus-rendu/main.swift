import FinderPlusKit
import FinderPlusUI
import AppKit

// Rendu hors écran de la barre, sans aucune fenêtre affichée.
// Usage : finderplus-rendu <dossier de sortie>
// Produit, en clair et en sombre : repos (fil d'Ariane), repos étroit (ellipse), fenêtre spéciale,
// édition avec la liste de complétion, et erreur.

let sortie = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".", isDirectory: true)
try FileManager.default.createDirectory(at: sortie, withIntermediateDirectories: true)

// Un faux dossier personnel, pour une complétion réaliste.
let maison = FileManager.default.temporaryDirectory.appendingPathComponent("finderplus-rendu-\(getpid())/user").path
for d in ["projects/videos/ads-ia", "projects/videos/mentorat-lecons-2026-11", "projects/videos/montage-claude-code",
          "projects/videos/motion-projects-15s", "projects/videos/client-motion-20s", "projects/videos/youtube",
          "projects/videos/Mentorat 13 nov 2026", "projects/academie", "Movies/Mentorat 13 nov 2026",
          "projects/course/slides/coaching/mentorat-projects-novembre-2026", "Downloads", "Documents"] {
    try FileManager.default.createDirectory(atPath: maison + "/" + d, withIntermediateDirectories: true)
}
defer { try? FileManager.default.removeItem(atPath: (maison as NSString).deletingLastPathComponent) }
for f in ["Downloads/Onboarding Mentorat Atelier - 16 nov. 2026.pdf", "Documents/mentorat-nov-2026.json",
          "Downloads/Mentorat novembre, planning.numbers"] {
    FileManager.default.createFile(atPath: maison + "/" + f, contents: Data())
}

let _ = NSApplication.shared

func bitmap(_ vue: NSView) -> NSBitmapImageRep {
    vue.layoutSubtreeIfNeeded()
    let rep = vue.bitmapImageRepForCachingDisplay(in: vue.bounds)!
    vue.cacheDisplay(in: vue.bounds, to: rep)
    return rep
}

func barre(largeur: CGFloat, chemin: String?, special: String? = nil, apparence: NSAppearance) -> VueBarre {
    let v = VueBarre(frame: NSRect(x: 0, y: 0, width: largeur + 2 * VueBarre.marge, height: 38 + 2 * VueBarre.marge))
    v.appearance = apparence
    if let chemin {
        v.segments = FilAriane.segments(chemin: chemin, maison: maison)
        v.cheminAbrege = Saisie.abreger(chemin, maison: maison)
        v.icone = NSWorkspace.shared.icon(for: .folder)
    }
    v.titreSpecial = special
    return v
}

/// Compose une scène : une bande façon barre d'outils du Finder, la barre, et éventuellement la liste dessous.
func scene(_ nom: String, apparence: NSAppearance, barre b: VueBarre, liste: VueSuggestions? = nil) throws {
    let sombre = apparence.name == .darkAqua
    let largeur = b.bounds.width + 120
    let hauteurListe = liste?.bounds.height ?? 0
    let hauteur = 52 + max(hauteurListe - 6, 0) + 30
    let image = NSImage(size: NSSize(width: largeur, height: hauteur), flipped: true) { _ in
        (sombre ? NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1) : NSColor(srgbRed: 0.97, green: 0.97, blue: 0.97, alpha: 1)).setFill()
        NSRect(x: 0, y: 0, width: largeur, height: hauteur).fill()
        (sombre ? NSColor(srgbRed: 0.21, green: 0.21, blue: 0.22, alpha: 1) : NSColor(srgbRed: 0.92, green: 0.92, blue: 0.93, alpha: 1)).setFill()
        NSRect(x: 0, y: 0, width: largeur, height: 52).fill()
        // Précédent / Suivant, pour l'échelle.
        (sombre ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 1, alpha: 1)).setFill()
        NSBezierPath(roundedRect: NSRect(x: 14, y: 7, width: 75, height: 38), xRadius: 19, yRadius: 19).fill()
        bitmap(b).draw(in: NSRect(x: 100 - VueBarre.marge, y: 7 - VueBarre.marge, width: b.bounds.width, height: b.bounds.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        if let liste {
            bitmap(liste).draw(in: NSRect(x: 100 - VueSuggestions.marge, y: 45 + 2 - VueSuggestions.marge + 4, width: liste.bounds.width, height: liste.bounds.height),
                               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        return true
    }
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try rep.representation(using: .png, properties: [:])!.write(to: sortie.appendingPathComponent("\(nom)-\(sombre ? "sombre" : "clair").png"))
}

for apparence in [NSAppearance(named: .aqua)!, NSAppearance(named: .darkAqua)!] {
    let chemin = maison + "/projects/videos/ads-ia"
    try scene("1-repos", apparence: apparence, barre: barre(largeur: 640, chemin: chemin, apparence: apparence))
    try scene("2-repos-etroit", apparence: apparence,
              barre: barre(largeur: 300, chemin: maison + "/Library/CloudStorage/GoogleDrive-name@example.com/Mon Drive/02 - AGENCE/Exports", apparence: apparence))
    try scene("3-special", apparence: apparence, barre: barre(largeur: 640, chemin: nil, special: "Récents", apparence: apparence))

    let b = barre(largeur: 640, chemin: maison + "/projects/videos", apparence: apparence)
    b.commencerEdition(texte: "~/projects/videos/m")
    let completeur = Completeur()
    let s = completeur.suggestions(pour: "~/projects/videos/m", dossierCourant: nil, maison: maison)
    let liste = VueSuggestions(frame: NSRect(x: 0, y: 0, width: 640 + 2 * VueSuggestions.marge, height: VueSuggestions.hauteur(pour: s.candidats.count)))
    liste.appearance = apparence
    liste.suggestions = s
    liste.surligne = 1
    try scene("4-edition", apparence: apparence, barre: b, liste: liste)

    let e = barre(largeur: 640, chemin: maison, apparence: apparence)
    e.commencerEdition(texte: "~/dossier/qui/nexiste/pas")
    e.erreur = true
    try scene("5-erreur", apparence: apparence, barre: e)

    // Recherche par nom : des dossiers et des fichiers trouvés par Spotlight, avec leur emplacement.
    let r = barre(largeur: 640, chemin: maison, apparence: apparence)
    r.commencerEdition(texte: "mentorat nov")
    let trouves: [Recherche.Element] = [
        .init(chemin: maison + "/Movies/Mentorat 13 nov 2026", nom: "Mentorat 13 nov 2026", genre: .dossier, dernierUsage: Date()),
        .init(chemin: maison + "/projects/course/slides/coaching/mentorat-projects-novembre-2026",
              nom: "mentorat-projects-novembre-2026", genre: .dossier, dernierUsage: nil),
        .init(chemin: maison + "/Downloads/Onboarding Mentorat Atelier - 16 nov. 2026.pdf",
              nom: "Onboarding Mentorat Atelier - 16 nov. 2026.pdf", genre: .fichier, dernierUsage: Date()),
        .init(chemin: maison + "/Downloads/Mentorat novembre, planning.numbers", nom: "Mentorat novembre, planning.numbers",
              genre: .fichier, dernierUsage: nil),
        .init(chemin: maison + "/Documents/mentorat-nov-2026.json", nom: "mentorat-nov-2026.json", genre: .fichier, dernierUsage: nil),
        .init(chemin: "/System/Applications/Calculator.app", nom: "Calculatrice", genre: .application, dernierUsage: nil),
    ]
    let sr = Suggestions(base: "", prefixe: "mentorat nov", candidats: Recherche.classer(trouves, saisie: "mentorat nov", maison: maison),
                         termes: ["mentorat", "nov"])
    let lr = VueSuggestions(frame: NSRect(x: 0, y: 0, width: 640 + 2 * VueSuggestions.marge, height: VueSuggestions.hauteur(pour: sr.candidats.count)))
    lr.appearance = apparence
    lr.suggestions = sr
    lr.surligne = 1
    try scene("6-recherche", apparence: apparence, barre: r, liste: lr)

    // Barre posée sur un dialogue « Ouvrir » : à la place du menu « Où » et de la recherche (26 px de haut).
    let dlg = VueBarre(frame: NSRect(x: 0, y: 0, width: 435 + 2 * VueBarre.marge, height: 26 + 2 * VueBarre.marge))
    dlg.appearance = apparence
    dlg.segments = FilAriane.segments(chemin: maison + "/Documents", maison: maison)
    dlg.cheminAbrege = "~/Documents"
    dlg.icone = NSWorkspace.shared.icon(for: .folder)
    try scene("7-dialogue", apparence: apparence, barre: dlg)
    let dlg2 = VueBarre(frame: NSRect(x: 0, y: 0, width: 435 + 2 * VueBarre.marge, height: 26 + 2 * VueBarre.marge))
    dlg2.appearance = apparence
    dlg2.segments = FilAriane.segments(chemin: maison + "/projects/videos/Mentorat 13 nov 2026", maison: maison)
    dlg2.icone = NSWorkspace.shared.icon(for: .folder)
    try scene("8-dialogue-long", apparence: apparence, barre: dlg2)

    // Permission manquante : pastille orange cliquable à droite (sans Accessibilité, la barre de ⌘L ;
    // sans pilotage du Finder, la barre permanente qui ne montre que le titre de la fenêtre).
    let ax = barre(largeur: 640, chemin: maison + "/projects", apparence: apparence)
    ax.avis = "Autoriser l'Accessibilité"
    ax.commencerEdition(texte: "~/projects")
    try scene("9-avis-accessibilite", apparence: apparence, barre: ax)
    let fi = barre(largeur: 640, chemin: nil, special: "Téléchargements", apparence: apparence)
    fi.avis = "Autoriser le pilotage du Finder"
    try scene("10-avis-finder", apparence: apparence, barre: fi)
    let et = barre(largeur: 300, chemin: maison + "/projects/videos", apparence: apparence)
    et.avis = "Autoriser l'Accessibilité"
    try scene("11-avis-etroit", apparence: apparence, barre: et)
}
print("rendus écrits dans \(sortie.path)")
