#!/bin/sh
# Construit « Finder+.app » et l'installe dans ~/Applications. Ne lance jamais l'app d'elle-même :
# elle n'est relancée que si elle tournait déjà au moment de l'installation (sinon la barre disparaît
# jusqu'à ce que quelqu'un pense à la rouvrir).
set -e
cd "$(dirname "$0")/.."
VERSION="0.6.2"
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)

swift build -c release --product FinderPlus
APP=".dist/Finder+.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/FinderPlus "$APP/Contents/MacOS/FinderPlus"

# Icône : dessinée par scripts/icone.swift puis déclinée à toutes les tailles.
ICONES=".dist/FinderPlus.iconset"
rm -rf "$ICONES" && mkdir -p "$ICONES"
swift scripts/icone.swift .dist/icone-1024.png
for t in 16 32 128 256 512; do
  sips -z $t $t .dist/icone-1024.png --out "$ICONES/icon_${t}x${t}.png" >/dev/null
  d=$((t * 2))
  sips -z $d $d .dist/icone-1024.png --out "$ICONES/icon_${t}x${t}@2x.png" >/dev/null
done
iconutil -c icns "$ICONES" -o "$APP/Contents/Resources/FinderPlus.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.impulsion.finder-plus</string>
<key>CFBundleName</key><string>Finder+</string>
<key>CFBundleDisplayName</key><string>Finder+</string>
<key>CFBundleExecutable</key><string>FinderPlus</string>
<key>CFBundleIconFile</key><string>FinderPlus</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleDevelopmentRegion</key><string>fr</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Finder+ lit le dossier ouvert dans la fenêtre du Finder pour l'afficher dans la barre, et y fait aller la fenêtre quand vous tapez un chemin. Rien d'autre n'est lu ni envoyé.</string>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Signature Apple Development (celle de Sébastien de préférence, sinon la première trouvée, sinon ad hoc) : les permissions Accessibilité et
# Automatisation restent accordées d'une version à l'autre. Avec une signature ad hoc, macOS les redemande.
IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development: sebastien/ {print $2; exit}')
[ -z "$IDENTITY" ] && IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign -s "${IDENTITY:--}" -f "$APP"
codesign --verify --strict "$APP"

# Archive à joindre à une version GitHub (pour l'installer sans compiler).
rm -f .dist/Finder+-*.zip
ditto -c -k --keepParent "$APP" ".dist/Finder+-$VERSION.zip"

mkdir -p "$HOME/Applications"
TOURNAIT=0
if pkill -x FinderPlus 2>/dev/null; then TOURNAIT=1; fi
rm -rf "$HOME/Applications/Finder+.app"
cp -R "$APP" "$HOME/Applications/"
if [ "$TOURNAIT" = 1 ]; then
  open -g "$HOME/Applications/Finder+.app"
  echo "installée et relancée : $HOME/Applications/Finder+.app (version $VERSION)"
else
  echo "installée : $HOME/Applications/Finder+.app (version $VERSION, à lancer toi-même)"
fi
