#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-1.0.0}"
BUILD="$ROOT/build"
DIST="$BUILD/dist"
APP="$BUILD/Peel.app"

if [ ! -x "$APP/Contents/MacOS/PeelApp" ] || [ ! -x "$APP/Contents/MacOS/peel" ] || [ ! -x "$APP/Contents/MacOS/peel-native" ] || [ ! -f "$APP/Contents/Info.plist" ]; then
  "$ROOT/scripts/build_app.sh"
fi

rm -rf "$DIST"
mkdir -p "$DIST"

ZIP_NAME="Peel-${VERSION}-arm64.zip"
DMG_NAME="Peel-${VERSION}-arm64.dmg"
CLI_NAME="Peel-${VERSION}-cli-arm64.tar.gz"

echo "==> Packaging $ZIP_NAME ..."
ditto -c -k --keepParent "$APP" "$DIST/$ZIP_NAME"

echo "==> Packaging $CLI_NAME ..."
tar -czf "$DIST/$CLI_NAME" -C "$APP/Contents/MacOS" peel peel-native

echo "==> Packaging $DMG_NAME (drag-to-Applications)..."
DMG_STAGE="$BUILD/dmg_stage"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
cp -R "$APP" "$DMG_STAGE/Peel.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
  -volname "Peel $VERSION" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -format UDZO \
  "$DIST/$DMG_NAME" >/dev/null
rm -rf "$DMG_STAGE"

echo "==> Writing SHA256SUMS.txt ..."
(cd "$DIST" && shasum -a 256 "$ZIP_NAME" "$DMG_NAME" "$CLI_NAME" > SHA256SUMS.txt)

echo "==> Release artifacts ready in $DIST:"
ls -lh "$DIST"
cat "$DIST/SHA256SUMS.txt"
