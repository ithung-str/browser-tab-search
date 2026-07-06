#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

swift build -c release

APP="build/BrowserTabSearch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/BrowserTabSearch "$APP/Contents/MacOS/"
# SPM resource bundles resolve from Bundle.main.bundleURL (the .app root) —
# copy ALL of them: ours AND dependencies' (KeyboardShortcuts has one; without
# it the shortcut recorder crashes on machines without our .build directory).
for bundle in .build/release/*.bundle; do
  cp -R "$bundle" "$APP/"
done
cp scripts/Info.plist "$APP/Contents/Info.plist"

codesign --force --no-strict -s - "$APP"

echo "Built $APP"
echo "Install: cp -R $APP /Applications/"
