# Finder+

*A Windows Explorer–style address bar for the macOS Finder: always visible on the front Finder window, ⌘L to type a path with Tab completion, or a name to search apps, folders and files with Spotlight. Also works in Open/Save dialogs. The app's interface and this README are in French. MIT licence.*


Une barre d'adresse façon Explorateur Windows pour le Finder. Elle est toujours visible sur la fenêtre Finder
au premier plan. ⌘L la sélectionne, on tape un chemin, Tab complète, Entrée y va. On peut aussi y taper un nom :
elle cherche alors les applications, dossiers et fichiers par Spotlight, sans passer par la recherche du Finder.

Apple ne permet plus d'ajouter quoi que ce soit dans la fenêtre du Finder. Finder+ est donc une petite app
de la barre des menus, qui pose sa barre sur la zone du titre de la fenêtre et la suit quand on la déplace
ou la redimensionne. La barre affiche le chemin complet, dont le nom du dossier ouvert : le titre n'est pas perdu.

Anciennement « Adresse » (jusqu'à la version 0.5). Les réglages de l'ancienne version sont repris.

## Installation

**Avec l'app toute prête.** Dans « Releases » du dépôt, télécharge le zip de la dernière version. Ouvre `Finder+-<version>.zip` et glisse `Finder+.app` dans `Applications`. L'app n'est pas notariée par Apple : au premier lancement, macOS refuse de
l'ouvrir. Va alors dans Réglages Système, Confidentialité et sécurité, et clique « Ouvrir quand même » en bas.
Une seule fois.

**En la compilant.** Il faut les outils de développement d'Apple (`xcode-select --install` s'ils manquent).

```sh
git clone https://github.com/sebastien-impulsion/finder-plus.git
cd finder-plus
./scripts/build-app.sh   # compile, signe, installe dans ~/Applications ; ne lance rien
```

macOS 14 ou plus récent, Mac Apple Silicon.

## Premier lancement

1. Ouvre `Finder+.app` (double-clic). Une icône apparaît dans la barre des menus, pas dans le Dock.
2. Dans son menu, clique « Autoriser l'Accessibilité… » : Réglages Système s'ouvre sur Confidentialité et
   sécurité, Accessibilité, où Finder+ figure déjà, décochée. Coche-la. Elle sert à suivre la fenêtre du Finder
   et à capter ⌘L. La barre apparaît dans les 2 secondes, sans relancer l'app.
3. Toujours dans le menu, clique « Autoriser le pilotage du Finder… » et accepte. Il sert à lire le dossier
   ouvert et à y faire aller la fenêtre.
4. Facultatif : « Ouvrir à l'ouverture de session ».

Finder+ ne demande rien d'elle-même : les deux demandes partent seulement de ces entrées du menu, ou de la
pastille orange « Autoriser… » que la barre affiche à droite tant qu'une permission manque (un clic dessus fait
la même chose). L'icône du menu montre aussi un triangle d'avertissement, mais elle peut se cacher derrière
l'encoche de l'écran : la pastille, elle, se voit.

## Utilisation

| Action | Effet |
| --- | --- |
| ⌘L (Finder au premier plan) | Sélectionne la barre, chemin entier sélectionné |
| Clic dans la barre | Pareil |
| Taper | Liste des sous-dossiers qui commencent par ce qu'on tape (casse et accents ignorés), et les résultats de recherche si c'est un nom |
| Tab | Accepte le dossier surligné, sinon complète jusqu'au début commun |
| ↑ ↓ | Choisit dans la liste |
| Entrée | Y va. Pour un fichier, ouvre son dossier et le sélectionne |
| Échap | Ferme la liste, puis annule et rend la main au Finder |
| Clic sur un dossier du chemin | Y va directement |
| Glisser la barre | Déplace la fenêtre du Finder (la barre couvre la zone du titre) |
| Clic droit | Modifier le chemin, copier le chemin |
| ⌘A ⌘C ⌘X ⌘V ⌘Z ⇧⌘Z | Pendant la saisie : tout sélectionner, copier, couper, coller, annuler, rétablir |

## Recherche par nom

Tout ce qui n'a pas l'air d'un chemin (pas de `/`, ne commence ni par `~`, `.`, un guillemet ou `file:`) et fait
au moins 2 caractères est aussi cherché dans Spotlight. Chaque mot tapé doit commencer un mot du nom, casse et
accents ignorés : « atelier nov » trouve « Atelier 13 nov 2026 » et « atelier-projets-novembre-2026 ».

La recherche est permissive :
- le pluriel est cherché au singulier : « photos seb » trouve « photo-profil-sebastien » et « Photos Sébastien » ;
- la ponctuation sépare les mots (« photo-seb », « 16 nov. ») et les lettres seules sont ignorées (« l'agence ») ;
- si moins de 8 résultats exacts, une seconde passe tolère une faute de frappe par mot (deux au-delà de
  7 lettres ; aucune pour les mots de 3 lettres ou moins) : lettre en trop, en moins, remplacée ou inversée.
  « mentorta nov » et « onbaording » trouvent leurs dossiers. Ces résultats viennent après tous les exacts.

La liste montre d'abord les sous-dossiers du dossier ouvert qui commencent par la saisie, puis jusqu'à
5 applications, 15 dossiers et 25 fichiers, chacun avec son icône et son emplacement en gris. Dans chaque groupe,
les dossiers de code (`src`, `components`, `tmp`, `_ARCHIVE…`…) passent en dernier, puis le nom le plus proche
de la saisie, le plus récemment ouvert, le chemin le moins profond.

| Touche | Effet sur un résultat |
| --- | --- |
| Entrée | Dossier : la fenêtre du Finder y va. Application : la lance. Fichier : l'ouvre avec son app |
| ⌘Entrée (ou ⌘clic) | Le montre sélectionné dans son dossier, dans la fenêtre du Finder |
| Tab | Met son chemin dans la barre (avec un `/` pour un dossier, pour continuer au clavier) |

La première ligne est surlignée d'office : Entrée l'ouvre, sauf si le texte tapé est un chemin qui existe.
Entrée tapée avant l'arrivée des résultats ouvre le premier dès qu'il arrive.

Où : tous les dossiers de la maison sauf `~/Library`, plus iCloud Drive et `~/Library/CloudStorage`
(Google Drive…), `/Applications` et `/System/Applications`. Écartés : `node_modules`, `.git` et tout ce qui est
caché, `DerivedData`, `__pycache__`, `Pods`, `venv`, et le contenu des paquets (`.app`, `.photoslibrary`…).

Pour voir ce que la barre proposerait, sans rien afficher :
`~/Applications/Finder+.app/Contents/MacOS/FinderPlus --recherche mentorat nov`

## Dans les fenêtres « Ouvrir » et « Enregistrer »

Quand une app affiche une fenêtre pour choisir ou enregistrer un fichier (envoyer un document sur un site dans
Chrome, joindre un fichier, Enregistrer sous…), la barre s'y pose, toujours visible, à la place du menu « Où »
et du champ de recherche (elle fait les deux). Au repos, elle montre le chemin du dossier ouvert en fil
d'Ariane cliquable. Ce chemin n'est donné nulle part : Finder+ le déduit des adresses des fichiers listés,
vérifiées par le nom du menu « Où » (dossier vide : le nom seul). La barre s'efface quand « Aller au dossier »
ou une autre feuille recouvre le dialogue, et suit la fenêtre quand elle bouge.

⌘L ou un clic dans la barre : saisie, mêmes complétion et recherche que dans le Finder. Faute de place (dialogue
étroit, enregistrement replié sans menu « Où »), ⌘L ouvre une barre temporaire en haut du dialogue. Entrée fait aller la fenêtre au dossier choisi, ou y sélectionne
le fichier : un second Entrée l'ouvre ou l'envoie, comme d'habitude. Les chemins relatifs partent de la maison.

Aucune app ne laisse piloter ces fenêtres de l'extérieur. Finder+ ouvre donc « Aller au dossier » (⇧⌘G), y tape
le chemin et valide, comme Alfred ou LaunchBar. Les touches sont cherchées dans la disposition du clavier en
cours (une disposition française personnalisée peut mettre le « q » là où un QWERTY a le « a » : un ⌘A envoyé à
l'aveugle aurait fait ⌘Q). `FinderPlus --touches` affiche les codes utilisés.

Les fenêtres sont reconnues par l'Accessibilité : feuille ou fenêtre de dialogue, avec un bouton Annuler, un
bouton qui valide (Ouvrir, Enregistrer, Choisir, Importer…) et un navigateur de fichiers. Une alerte
« Enregistrer les modifications ? » n'en est pas une. Une fenêtre ordinaire (une page de Chrome) n'est jamais
parcourue. Chaque fenêtre examinée laisse une ligne « dialogue reconnu / écarté » dans le journal. ⌘L n'est
capté que tant qu'un tel dialogue est ouvert ; s'il s'est fermé sans que Finder+ le voie, ⌘L est rendu à l'app.
Réglage `dialogues` (`true` par défaut) pour couper ce mode.

## Chemins

On peut taper ou coller : `~/Projets`, `/Applications`, un chemin relatif au dossier ouvert (`videos`, `..`),
un chemin entre guillemets, un chemin copié du Terminal (`Claude\ Code`), ou une URL `file://`.
Un chemin qui n'existe pas fait trembler la barre, bordée de rouge, sans fenêtre d'alerte.

Finder+ n'a pas de menu Édition (app de barre des menus) : les raccourcis ⌘A, ⌘C, ⌘X, ⌘V et ⌘Z sont donc
traités par la barre elle-même. Avant la version 0.3, ils ne faisaient rien.

⌘L remplace « Créer un alias » du Finder, seulement quand une fenêtre de navigation du Finder est au premier
plan. « Créer un alias » reste dans le menu Fichier, et sur le bureau ⌘L garde son rôle d'origine.

Le ⌘L envoyé par un bouton de la souris Naga (Naga Control) marche aussi : Finder+ le capte par un filtre
d'événements, car un raccourci Carbon classique ne voit pas les touches envoyées par un autre programme
(vérifié le 14 nov. 2026). Toutes les frappes du Mac passent par ce filtre tant que le Finder est devant : il
tourne donc sur son propre fil, pour qu'une attente du Finder (Apple Events, jusqu'à 3 s) ne gèle jamais le clavier.

## Quand la barre n'apparaît pas

- Finder pas au premier plan, bureau sans fenêtre, fenêtre Infos, Coup d'œil, plein écran ou fenêtre réduite : c'est voulu.
- Fenêtre trop étroite : la barre passe en bande sous la barre d'outils (réglage `position`).
- Sans la permission Accessibilité : pas de barre permanente, mais ⌘L ouvre une barre le temps d'une saisie
  (clavier seulement, pas la souris Naga), avec la pastille « Autoriser l'Accessibilité ». C'est ce qui arrive
  après tout changement d'identifiant de l'app (le renommage d'Adresse en Finder+, le 15 nov. 2026) :
  macOS rattache les permissions à l'identifiant, il faut les redonner.
- Pour savoir où en est l'app en cours : `~/Library/Logs/Finder+.log` (une ligne « permissions : … » à chaque
  changement), ou `--diagnostic`, qui recopie cette ligne. Les lignes « Accessibilité » et « Pilotage » du
  diagnostic lui-même décrivent le terminal qui le lance, pas l'app.
- Sans le pilotage du Finder : la barre montre le titre de la fenêtre, et Entrée ouvre le dossier dans une nouvelle fenêtre.

## Réglages

`~/Library/Application Support/Finder+/reglages.json`, créé au premier lancement. Menu : « Ouvrir reglages.json »,
puis « Recharger les réglages ».

| Clé | Défaut | Rôle |
| --- | --- | --- |
| `actif` | `true` | Barre et ⌘L actifs |
| `position` | `"auto"` | `"auto"` (zone du titre, sinon dessous), `"barre-outils"` (cachée si pas la place), `"dessous"` |
| `largeurMin` | `180` | En dessous, la barre ne tient pas dans la barre d'outils |
| `largeurMax` | `900` | Largeur maximale |
| `filAriane` | `true` | Au repos : dossiers cliquables, ou simple texte du chemin |
| `dossiersCaches` | `false` | Proposer les dossiers cachés (sinon seulement si l'on tape un « . ») |
| `dialogues` | `true` | ⌘L dans les fenêtres « Ouvrir » et « Enregistrer » des autres apps |
| `decalageX`, `decalageY` | `0` | Ajustement à l'œil, en points |

## Développement

- `swift test` : saisie des chemins, complétion, recherche (détection, requête, exclusions, classement), fil d'Ariane, placement (avec les mesures réelles du Finder
  de macOS 26.5), réglages, détection de ⌘L.
- `swift run finderplus-rendu <dossier>` : rendu hors écran de la barre en PNG, en clair et en sombre, sans rien afficher.
- `~/Applications/Finder+.app/Contents/MacOS/FinderPlus --diagnostic` : lit la fenêtre Finder au premier plan
  (lecture seule), affiche la place calculée pour la barre et le dossier, puis quitte. Aucune fenêtre.
- `~/Applications/Finder+.app/Contents/MacOS/FinderPlus --dialogue` : dialogues « Ouvrir » / « Enregistrer » ouverts
  et ce que la barre y afficherait (place, dossier), en lecture seule.
- `./scripts/build-app.sh` : compile, signe (Apple Development), installe dans `~/Applications`. Ne lance pas l'app.
- Journal : `~/Library/Logs/Finder+.log`.

Code : `FinderPlusKit` (logique testable, dont `Recherche.swift`), `FinderPlusUI` (vues de la barre et de la liste), `Finder+` (app : suivi du
Finder par l'Accessibilité, pilotage par Apple Events, filtre ⌘L, panneaux, `RechercheSpotlight.swift`), `finderplus-rendu` (rendu PNG).

## Licence

MIT. Voir `LICENSE`.
