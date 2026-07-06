#!/bin/bash
# Build a shareable DMG: fresh app build, staged with an /Applications symlink,
# compressed. The app is ad-hoc signed (not notarized), so recipients must
# approve it once via System Settings → Privacy & Security → "Open Anyway".
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/make-app.sh

STAGING="build/dmg-staging"
DMG="build/BrowserTabSearch.dmg"
rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R build/BrowserTabSearch.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"

hdiutil create -volname "Browser Tab Search" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGING"

echo "Built $DMG"
