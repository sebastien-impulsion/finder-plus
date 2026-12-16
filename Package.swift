// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "finder-plus",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "FinderPlus", targets: ["FinderPlus"]),
        .executable(name: "finderplus-rendu", targets: ["finderplus-rendu"]),
    ],
    targets: [
        // Tout ce qui se teste sans écran : saisie des chemins, complétion, fil d'Ariane, placement, réglages.
        .target(name: "FinderPlusKit"),
        // Les vues de la barre et de la liste de complétion, partagées par l'app et l'outil de rendu.
        .target(name: "FinderPlusUI", dependencies: ["FinderPlusKit"]),
        // App de barre des menus, empaquetée en .app par scripts/build-app.sh.
        .executableTarget(name: "FinderPlus", dependencies: ["FinderPlusKit", "FinderPlusUI"]),
        // Rendu hors écran de la barre en PNG, pour vérifier son allure sans rien afficher.
        .executableTarget(name: "finderplus-rendu", dependencies: ["FinderPlusKit", "FinderPlusUI"]),
        .testTarget(name: "FinderPlusKitTests", dependencies: ["FinderPlusKit"]),
    ]
)
