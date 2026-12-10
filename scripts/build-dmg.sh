#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Info.plist")}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Rekorder.app"
DMG_PATH="$BUILD_DIR/Rekorder-${VERSION}.dmg"
STAGING_DIR="$BUILD_DIR/dmg-staging"

"$ROOT_DIR/scripts/build-app.sh" release

echo "==> Creating DMG at $DMG_PATH..."
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"
cp -R "$APP_BUNDLE" "$STAGING_DIR/Rekorder.app"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create \
    -volname "Rekorder $VERSION" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

rm -rf "$STAGING_DIR"

echo "==> Done! DMG created at:"
echo "    $DMG_PATH"
ls -lh "$DMG_PATH"
