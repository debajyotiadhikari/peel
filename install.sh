#!/usr/bin/env bash
set -euo pipefail

REPO="debajyotiadhikari/peel"
APP_DEST="/Applications/Peel.app"
CLI_LINK="/opt/homebrew/bin/peel"
SUPPORT_DIR="$HOME/Library/Application Support/Peel"

# Uninstall mode
if [ "${1:-}" = "--uninstall" ]; then
  echo "Uninstalling Peel..."
  pkill -x PeelApp 2>/dev/null || true
  pkill -f "peel serve" 2>/dev/null || true
  sleep 0.4
  rm -rf "$APP_DEST"
  if [ -L "$CLI_LINK" ]; then rm -f "$CLI_LINK"; fi
  echo "Removed $APP_DEST and $CLI_LINK."
  echo "Settings remain at: $SUPPORT_DIR (remove manually if desired)."
  exit 0
fi

echo "==> Peel Installer for macOS (Apple Silicon)"

# 1. Verify macOS arm64
if [ "$(uname -s)" != "Darwin" ]; then
  echo "Error: Peel is macOS-only." >&2
  exit 1
fi
if [ "$(uname -m)" != "arm64" ]; then
  echo "Error: Prebuilt releases currently target Apple Silicon (arm64)." >&2
  echo "You can still build from source: https://github.com/$REPO" >&2
  exit 1
fi

# 2. Ensure Homebrew runtime dependencies exist (never forces upgrades)
if command -v brew >/dev/null 2>&1; then
  MISSING=()
  command -v ffmpeg   >/dev/null 2>&1 || MISSING+=(ffmpeg)
  command -v cwebp    >/dev/null 2>&1 || MISSING+=(webp)
  command -v exiftool >/dev/null 2>&1 || MISSING+=(exiftool)
  if [ ${#MISSING[@]} -gt 0 ]; then
    echo "==> Installing missing dependencies via Homebrew: ${MISSING[*]}"
    brew install "${MISSING[@]}"
  else
    echo "==> Runtime dependencies OK (ffmpeg, webp, exiftool)."
  fi
else
  echo "Warning: Homebrew not found. Install ffmpeg, webp, and exiftool for full codec support." >&2
fi

# 3. Fetch latest GitHub Release ZIP + SHA256SUMS.txt
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Fetching latest release from github.com/$REPO ..."
RELEASE_JSON="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest")"
ZIP_URL="$(echo "$RELEASE_JSON" | python3 -c "import sys,json; assets=json.load(sys.stdin)['assets']; print(next(a['browser_download_url'] for a in assets if a['name'].endswith('-arm64.zip')))")"
SUMS_URL="$(echo "$RELEASE_JSON" | python3 -c "import sys,json; assets=json.load(sys.stdin)['assets']; print(next(a['browser_download_url'] for a in assets if a['name']=='SHA256SUMS.txt'))")"
ZIP_NAME="$(basename "$ZIP_URL")"

curl -fsSL "$ZIP_URL" -o "$TMP_DIR/$ZIP_NAME"
curl -fsSL "$SUMS_URL" -o "$TMP_DIR/SHA256SUMS.txt"

# 4. Verify SHA-256 checksum strictly before extracting
echo "==> Verifying SHA-256 checksum..."
(cd "$TMP_DIR" && grep "  $ZIP_NAME$" SHA256SUMS.txt | shasum -a 256 -c -)

# 5. Gracefully stop running Peel and atomically install into /Applications
echo "==> Installing $APP_DEST ..."
pkill -x PeelApp 2>/dev/null || true
pkill -f "peel serve" 2>/dev/null || true
sleep 0.3

ditto -x -k "$TMP_DIR/$ZIP_NAME" "$TMP_DIR/extracted"
rm -rf "$APP_DEST"
mv "$TMP_DIR/extracted/Peel.app" "$APP_DEST"

# Peel is currently ad-hoc signed (no paid Apple Developer ID notarization yet).
# Clear quarantine on this explicit Terminal install so it launches smoothly.
xattr -dr com.apple.quarantine "$APP_DEST" 2>/dev/null || true

# 6. Link CLI into /opt/homebrew/bin/peel when writable
if [ -d "/opt/homebrew/bin" ] && [ -w "/opt/homebrew/bin" ]; then
  ln -sf "$APP_DEST/Contents/MacOS/peel" "$CLI_LINK"
fi

# 7. Launch silently into the menu bar
open "$APP_DEST"

echo ""
echo "Peel installed and running silently in your menu bar!"
echo "  • Right-click any file in Finder → Quick Actions → Peel: Convert…"
echo "  • Select file(s) in Finder and press ⌃⌥Space"
echo "  • Hold Shift / Cmd / Ctrl while dragging (grant Accessibility in Peel Settings)"
echo "  • Uninstall anytime: curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | bash -s -- --uninstall"
