#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

swift build -c release

APP="build/BrowserTabSearch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/BrowserTabSearch "$APP/Contents/MacOS/"
cp -R .build/release/BrowserTabSearch_BrowserTabSearch.bundle "$APP/Contents/Resources/"
cp scripts/Info.plist "$APP/Contents/Info.plist"

codesign --force -s - "$APP"

echo "Built $APP"
echo "Install: cp -R $APP /Applications/"
