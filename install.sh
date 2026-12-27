#!/usr/bin/env bash
set -euo pipefail

REPO="debajyotiadhikari/peel"
APP_DEST="/Applications/Peel.app"
APP_STAGE="/Applications/.Peel.app.new"
CLI_LINK="/opt/homebrew/bin/peel"
SUPPORT_DIR="$HOME/Library/Application Support/Peel"

stop_peel() {
  pkill -f "^/Applications/Peel\.app/Contents/MacOS/PeelApp$" 2>/dev/null || true
  pkill -f "^/Applications/Peel\.app/Contents/MacOS/peel serve$" 2>/dev/null || true
  sleep 0.4
}

if [ "${1:-}" = "--uninstall" ]; then
  echo "Uninstalling Peel..."
  stop_peel
  rm -rf "$APP_DEST" "$APP_STAGE"
  if [ -L "$CLI_LINK" ]; then
    TARGET="$(readlink "$CLI_LINK" || true)"
    case "$TARGET" in
      "$APP_DEST/Contents/MacOS/peel") rm -f "$CLI_LINK" ;;
      *) echo "Leaving $CLI_LINK (points to $TARGET)" ;;
    esac
  fi
  echo "Removed $APP_DEST."
  echo "Settings remain at: $SUPPORT_DIR (remove manually if desired)."
  exit 0
fi

echo "==> Peel Installer for macOS (Apple Silicon)"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Error: Peel is macOS-only." >&2
  exit 1
fi
if [ "$(uname -m)" != "arm64" ]; then
  echo "Error: Prebuilt releases currently target Apple Silicon (arm64)." >&2
  echo "Build from source: https://github.com/$REPO" >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Fetching latest release from github.com/$REPO ..."
RELEASE_JSON="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest")"
ZIP_URL="$(echo "$RELEASE_JSON" | grep -oE "https://github\.com/$REPO/releases/download/[^\" ]+-arm64\.zip" | head -n 1)"
SUMS_URL="$(echo "$RELEASE_JSON" | grep -oE "https://github\.com/$REPO/releases/download/[^\" ]+/SHA256SUMS\.txt" | head -n 1)"

if [ -z "$ZIP_URL" ] || [ -z "$SUMS_URL" ]; then
  echo "Error: Could not find valid release assets for $REPO." >&2
  exit 1
fi

ZIP_NAME="$(basename "$ZIP_URL")"
case "$ZIP_NAME" in
  *..*|*/*) echo "Error: Unsafe asset filename: $ZIP_NAME" >&2; exit 1 ;;
esac

curl -fsSL "$ZIP_URL" -o "$TMP_DIR/$ZIP_NAME"
curl -fsSL "$SUMS_URL" -o "$TMP_DIR/SHA256SUMS.txt"

echo "==> Verifying SHA-256 checksum..."
(cd "$TMP_DIR" && grep -F "  $ZIP_NAME" SHA256SUMS.txt | shasum -a 256 -c -)

echo "==> Extracting and staging $APP_DEST ..."
ditto -x -k "$TMP_DIR/$ZIP_NAME" "$TMP_DIR/extracted"
if [ ! -x "$TMP_DIR/extracted/Peel.app/Contents/MacOS/PeelApp" ]; then
  echo "Error: Archive did not contain a valid Peel.app bundle." >&2
  exit 1
fi

stop_peel
rm -rf "$APP_STAGE"
cp -R "$TMP_DIR/extracted/Peel.app" "$APP_STAGE"
rm -rf "$APP_DEST"
mv "$APP_STAGE" "$APP_DEST"

xattr -dr com.apple.quarantine "$APP_DEST" 2>/dev/null || true

if [ -d "/opt/homebrew/bin" ] && [ -w "/opt/homebrew/bin" ] && { [ ! -e "$CLI_LINK" ] || [ -L "$CLI_LINK" ]; }; then
  ln -sf "$APP_DEST/Contents/MacOS/peel" "$CLI_LINK"
fi

# On older macOS versions (13–26), bundled Homebrew dylibs built on macOS 27 may not load.
# Verify the bundled tools actually execute; only fall back to Homebrew if needed.
BUNDLED_FFMPEG="$APP_DEST/Contents/Resources/vendor/bin/ffmpeg"
BUNDLED_CWEBP="$APP_DEST/Contents/Resources/vendor/bin/cwebp"
NEED_COMPAT=0
if [ -x "$BUNDLED_FFMPEG" ] && ! "$BUNDLED_FFMPEG" -version >/dev/null 2>&1; then
  NEED_COMPAT=1
fi
if [ -x "$BUNDLED_CWEBP" ] && ! "$BUNDLED_CWEBP" -version >/dev/null 2>&1; then
  NEED_COMPAT=1
fi
if [ "$NEED_COMPAT" -eq 1 ]; then
  echo "==> Older macOS detected ($(sw_vers -productVersion)); setting up compatible media tools..."
  if command -v brew >/dev/null 2>&1; then
    brew install ffmpeg webp exiftool
    echo "==> Compatible media tools installed. Peel will use them automatically."
  else
    echo "==> Tip: Install Homebrew (https://brew.sh) and run 'brew install ffmpeg webp exiftool'"
    echo "    for full video & WebP support on this macOS version."
  fi
fi

open "$APP_DEST"

echo ""
echo "Peel installed and running silently in your menu bar!"
echo "  • Right-click any file in Finder → Quick Actions → Peel: Convert…"
echo "  • Select file(s) in Finder and press ⌃⌥Space"
echo "  • Hold Shift / Cmd / Ctrl while dragging (grant Accessibility in Peel Settings)"
echo "  • Uninstall anytime: curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | bash -s -- --uninstall"
