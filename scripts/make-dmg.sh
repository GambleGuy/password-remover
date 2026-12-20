#!/bin/bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
    echo "Benutzung: scripts/make-dmg.sh <App-Pfad> <DMG-Pfad>" >&2
    exit 1
fi

APP_PATH="$1"
DMG_PATH="$2"

if [[ ! -d "$APP_PATH" ]]; then
    echo "Fehler: $APP_PATH wurde nicht gefunden." >&2
    exit 1
fi

STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGING_DIR"' EXIT

ditto "$APP_PATH" "$STAGING_DIR/$(basename "$APP_PATH")"
ln -s /Applications "$STAGING_DIR/Programme"

mkdir -p "$(dirname "$DMG_PATH")"
rm -f "$DMG_PATH"

hdiutil create \
    -volname "Passwort-Entferner" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

echo "DMG erstellt: $DMG_PATH"
