#!/bin/bash
# Baut Icon Hider als .app.
#
#   scripts/build.sh            nur bauen
#   scripts/build.sh --install  bauen, nach /Applications kopieren und starten
#
# Umgebungsvariablen:
#   BUILD_DIR      Build-Ordner (Standard: ~/Library/Caches/IconHider/build,
#                  also außerhalb des Projektordners, falls der in einem Cloud-Sync-Ordner liegt)
#   CONFIG         release (Standard) oder debug
#   SIGN_IDENTITY  Signatur-Identität; ohne Angabe wird ein "Apple Development"-
#                  Zertifikat gesucht, sonst wird ad hoc signiert
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$HOME/Library/Caches/IconHider/build}"
CONFIG="${CONFIG:-release}"
APP_NAME="IconHider"
INSTALL_PATH="/Applications/$APP_NAME.app"

cd "$ROOT"
echo "==> swift build ($CONFIG)"
swift build -c "$CONFIG" --scratch-path "$BUILD_DIR" --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIG" --scratch-path "$BUILD_DIR" --show-bin-path)"

APP="$BUILD_DIR/$APP_NAME.app"
echo "==> App-Bundle: $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# App-Symbol: Icon-Composer-Datei → Assets.car (Glas-Stil ab macOS 26) und AppIcon.icns (Rückfall).
# Die Ebenen zeichnet scripts/make-icon.swift.
echo "==> App-Symbol"
if ! xcrun actool "$ROOT/Resources/AppIcon.icon" --compile "$APP/Contents/Resources" \
     --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon \
     --output-partial-info-plist "$BUILD_DIR/AppIcon-partial.plist" >/dev/null; then
  echo "    actool fehlt oder scheiterte – die App bekommt das Standardsymbol." >&2
fi

IDENTITY="${SIGN_IDENTITY:-}"
IDENTITY_NAME="$IDENTITY"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')"
  IDENTITY_NAME="$IDENTITY"
fi
if [[ -z "$IDENTITY" ]]; then
  # Das lokale Zertifikat aus scripts/create-signing-cert.sh. Selbst erstellt und
  # darum nicht „vertrauenswürdig“ – zum Signieren reicht das. Per Fingerabdruck,
  # damit es eindeutig ist.
  IDENTITY="$(security find-identity -p codesigning 2>/dev/null | awk '/"Icon Hider Local Signing"/ {print $2; exit}')"
  IDENTITY_NAME="Icon Hider Local Signing"
fi
if [[ -n "$IDENTITY" ]]; then
  echo "==> Signiere mit: $IDENTITY_NAME"
  if ! codesign --force --sign "$IDENTITY" "$APP"; then
    echo "    Signieren mit diesem Zertifikat ging nicht, signiere stattdessen ad hoc." >&2
    codesign --force --sign - "$APP"
  fi
else
  echo "==> Kein Entwicklerzertifikat gefunden, signiere ad hoc."
  echo "    Hinweis: macOS vergisst dann die Bedienungshilfen-Freigabe nach jedem neuen Build."
  codesign --force --sign - "$APP"
fi

if [[ "${1:-}" == "--install" ]]; then
  echo "==> Installiere nach $INSTALL_PATH"
  if pgrep -x "$APP_NAME" >/dev/null; then
    pkill -x "$APP_NAME" || true
    sleep 1
  fi
  rm -rf "$INSTALL_PATH"
  ditto "$APP" "$INSTALL_PATH"
  # Finder und Spotlight sollen das neue Symbol gleich zeigen.
  touch "$INSTALL_PATH"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_PATH" >/dev/null 2>&1 || true
  open "$INSTALL_PATH"
  echo "==> Gestartet. Der Pfeil in der Menüleiste ist Icon Hider."
fi
