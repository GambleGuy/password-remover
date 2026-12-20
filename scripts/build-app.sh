#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Passwort-Entferner"
EXECUTABLE_NAME="PasswortEntferner"
CONFIGURATION="${CONFIGURATION:-release}"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Fehler: Diese App braucht macOS mit Xcode oder den Command Line Tools." >&2
    exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
    echo "Fehler: Swift wurde nicht gefunden. Installiere Xcode oder die Command Line Tools." >&2
    exit 1
fi

BUILD_ARGS=(-c "$CONFIGURATION")
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi

echo "→ Baue $EXECUTABLE_NAME ($CONFIGURATION) …"
swift build "${BUILD_ARGS[@]}"

BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
BINARY="$BIN_DIR/$EXECUTABLE_NAME"

if [[ ! -x "$BINARY" ]]; then
    echo "Fehler: Das Programm wurde nicht unter $BINARY gefunden." >&2
    exit 1
fi

echo "→ Erstelle App-Bundle …"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BINARY" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"
cp "$ROOT_DIR/Support/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

PLIST="$APP_BUNDLE/Contents/Info.plist"

if [[ -n "${MARKETING_VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $MARKETING_VERSION" "$PLIST"
fi

if [[ -n "${BUILD_NUMBER:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"
fi

if [[ -n "${UPDATE_REPOSITORY:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :UpdateRepository $UPDATE_REPOSITORY" "$PLIST"
fi

if [[ -f "$ROOT_DIR/Support/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Support/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

if command -v codesign >/dev/null 2>&1; then
    echo "→ Signiere die App lokal (ad hoc) …"
    codesign --force --sign - "$APP_BUNDLE" >/dev/null
fi

echo ""
echo "Fertig: $APP_BUNDLE"
echo "Starten: open \"$APP_BUNDLE\""
