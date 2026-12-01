#!/bin/bash
# Baut Icon Hider und lädt die fertige App als GitHub-Release hoch.
#
#   scripts/release.sh            Version aus Resources/Info.plist, Release „v<Version>“
#   scripts/release.sh --dry-run  nur bauen und packen, nichts hochladen
#
# Gibt es das Release schon, wird die App darin ersetzt. Braucht die GitHub-CLI (`gh`),
# angemeldet beim Konto, dem das Repository gehört.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$HOME/Library/Caches/IconHider/build}"
export BUILD_DIR
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
TAG="v$VERSION"
APP="$BUILD_DIR/IconHider.app"
ZIP="$BUILD_DIR/IconHider-$VERSION.zip"

"$ROOT/scripts/build.sh"

echo "==> Packe $ZIP"
codesign --verify --deep --strict "$APP"
rm -f "$ZIP"
# Ohne Mac-Zusatzdaten (._-Dateien mit erweiterten Attributen) packen; die Signatur hängt nicht daran.
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
echo "    $(du -h "$ZIP" | cut -f1)"

if [[ "${1:-}" == "--dry-run" ]]; then
  echo "==> Probelauf: nichts hochgeladen."
  exit 0
fi

NOTES="$(mktemp)"
trap 'rm -f "$NOTES"' EXIT
cat > "$NOTES" <<EOF
Fertige App zum Herunterladen: **IconHider-$VERSION.zip** (unten unter „Assets“).

**Voraussetzungen:** macOS 27 auf einem Mac mit Apple-Chip.

**Installieren**
1. Zip herunterladen und doppelklicken.
2. \`IconHider.app\` nach **/Applications** ziehen (Pflicht – sonst versteckt macOS auch den eigenen Knopf).
3. Öffnen. Die App ist nicht von Apple beglaubigt; macOS blockiert sie beim ersten Mal.
   Dann: Systemeinstellungen › Datenschutz & Sicherheit › ganz unten „Dennoch öffnen“ und bestätigen.
   Alternativ im Terminal: \`xattr -dr com.apple.quarantine /Applications/IconHider.app\`
4. Rechtsklick auf den Pfeil in der Menüleiste › Einstellungen › Bedienungshilfen „Freigeben …“.

Icon Hider nutzt eine private Apple-Schnittstelle; ein macOS-Update kann sie ändern. Details im README.
EOF

if gh release view "$TAG" >/dev/null 2>&1; then
  echo "==> Ersetze die App im bestehenden Release $TAG"
  gh release upload "$TAG" "$ZIP" --clobber
else
  echo "==> Lege Release $TAG an"
  gh release create "$TAG" "$ZIP" --title "Icon Hider $VERSION" --notes-file "$NOTES"
fi
echo "==> Fertig: $(gh release view "$TAG" --json url --jq .url)"
