import Foundation

/// Transforme ce que l'on tape ou colle dans la barre en chemin absolu.
/// Accepte : ~ et ~/…, chemins absolus, chemins relatifs au dossier ouvert, URL file://,
/// guillemets autour (droits, typographiques, chevrons) et espaces échappées façon Terminal (`Mon\ dossier`).
public enum Saisie {
    /// Renvoie nil si la saisie est vide une fois nettoyée.
    public static func interpreter(_ texte: String, dossierCourant: String?, maison: String) -> String? {
        var t = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        t = retirerGuillemets(t)
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }

        if t.lowercased().hasPrefix("file://") {
            guard let url = URL(string: t) ?? URL(string: t.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "") else { return nil }
            t = url.path
            guard !t.isEmpty else { return nil }
        } else {
            t = retirerEchappements(t)
        }

        let absolu: String
        if t == "~" {
            absolu = maison
        } else if t.hasPrefix("~/") {
            absolu = maison + String(t.dropFirst(1))
        } else if t.hasPrefix("/") {
            absolu = t
        } else {
            let base = dossierCourant ?? maison
            absolu = (base as NSString).appendingPathComponent(t)
        }
        return normaliser(absolu)
    }

    /// Résout . et .., retire les / en trop et le / final (sauf pour la racine).
    public static func normaliser(_ chemin: String) -> String {
        var pile: [String] = []
        for composant in chemin.split(separator: "/", omittingEmptySubsequences: true) {
            switch composant {
            case ".": continue
            case "..": if !pile.isEmpty { pile.removeLast() }
            default: pile.append(String(composant))
            }
        }
        return "/" + pile.joined(separator: "/")
    }

    /// Affiche ~ à la place du dossier personnel.
    public static func abreger(_ chemin: String, maison: String) -> String {
        if chemin == maison { return "~" }
        if chemin.hasPrefix(maison + "/") { return "~" + chemin.dropFirst(maison.count) }
        return chemin
    }

    static func retirerGuillemets(_ t: String) -> String {
        let paires: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("\u{201C}", "\u{201D}"), ("\u{2018}", "\u{2019}"), ("«", "»")]
        var s = t
        var change = true
        while change, s.count >= 2 {
            change = false
            for (o, f) in paires where s.first == o && s.last == f {
                s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                change = true
                break
            }
        }
        return s
    }

    /// `Mon\ dossier` → `Mon dossier` (copie depuis le Terminal). Un \ isolé en fin de texte est gardé.
    static func retirerEchappements(_ t: String) -> String {
        guard t.contains("\\") else { return t }
        var resultat = ""
        var echappe = false
        for c in t {
            if echappe { resultat.append(c); echappe = false }
            else if c == "\\" { echappe = true }
            else { resultat.append(c) }
        }
        if echappe { resultat.append("\\") }
        return resultat
    }
}
