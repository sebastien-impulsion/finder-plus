import FinderPlusKit
import AppKit

// Mode diagnostic, sans aucune fenêtre ni icône : lit la fenêtre Finder au premier plan (lecture seule),
// calcule la place de la barre et l'affiche, puis quitte. Usage : FinderPlus --diagnostic
if CommandLine.arguments.contains("--diagnostic") {
    Diagnostic.lancer()
    exit(0)
}

// Recherche par nom, sans fenêtre : affiche ce que la barre proposerait. Usage : FinderPlus --recherche <mots>
if let i = CommandLine.arguments.firstIndex(of: "--recherche") {
    let texte = CommandLine.arguments.dropFirst(i + 1).joined(separator: " ")
    let debut = Date()
    let resultats = RechercheSpotlight().chercherEtAttendre(texte)
    print("« \(texte) » : \(resultats.count) résultats en \(Int(Date().timeIntervalSince(debut) * 1000)) ms")
    for c in resultats { print("  [\(c.genre)] \(c.nom)    \(c.detail ?? "")") }
    exit(0)
}

// Touches utilisées pour piloter « Aller au dossier », selon la disposition du clavier. Usage : FinderPlus --touches
if CommandLine.arguments.contains("--touches") {
    for c in ["g", "l", "a", "q"] { print("\(c) → code \(PiloteDialogue.codeTouche(pour: Character(c)).map(String.init) ?? "?")") }
    exit(0)
}

// Dialogues « Ouvrir » / « Enregistrer » ouverts, et ce que la barre y afficherait (lecture seule).
// Usage : FinderPlus --dialogue
if CommandLine.arguments.contains("--dialogue") {
    var aucun = true
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.bundleIdentifier != bundleFinder {
        let suivi = SuiviDialogues()
        suivi.demarrer(pid: app.processIdentifier)
        suivi.evaluer()
        if let d = suivi.dialogue {
            aucun = false
            print("\(app.localizedName ?? "?") : dialogue \(d.cadre)")
            print("  barre au repos : \(d.cadreBarre.map { "\($0)" } ?? "pas de place")")
            print("  menu « Où » : \(d.nomDossier ?? "?") ; dossier : \(d.chemin ?? "inconnu") ; recouvert : \(d.recouvert)")
        }
        suivi.arreter()
    }
    if aucun { print("aucun dialogue Ouvrir/Enregistrer ouvert") }
    exit(0)
}

// App de barre des menus : pas d'icône dans le Dock (LSUIElement dans Info.plist, et .accessory ici).
let app = NSApplication.shared
let delegue = DelegueApp()
app.delegate = delegue
app.setActivationPolicy(.accessory)
app.run()
