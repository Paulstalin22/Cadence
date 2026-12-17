#!/bin/bash
# Builds Cadence and packs it into a drag-to-Applications disk image: Cadence-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Cadence.app/Contents/Info.plist)
STAGE="$(mktemp -d)/Cadence"
mkdir -p "$STAGE"
ditto Cadence.app "$STAGE/Cadence.app"
ln -s /Applications "$STAGE/Applications"
cp README.md "$STAGE/Read Me.md"
rm -f "Cadence-$VERSION.dmg"
hdiutil create -volname "Cadence $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "Cadence-$VERSION.dmg" >/dev/null
echo "Made $(pwd)/Cadence-$VERSION.dmg"
