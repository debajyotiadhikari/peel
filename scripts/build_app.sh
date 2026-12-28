#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
APP_DIR="$BUILD/Peel.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "==> 1/5 Building Rust engine (peel + peel serve) in release mode..."
cargo build --manifest-path "$ROOT/Cargo.toml" --workspace --release

echo "==> 2/5 Ensuring procedural AppIcon.icns..."
mkdir -p "$BUILD"
if [ ! -f "$BUILD/AppIcon.icns" ]; then
  swift "$ROOT/scripts/generate_icon.swift" "$BUILD/AppIcon.icns"
fi

echo "==> 3/5 Compiling peel-native helper (macOS 13.0+ — ImageIO / CoreGraphics / PDFKit / Vision)..."
swiftc -O -target arm64-apple-macos13.0 \
  -framework AppKit \
  -framework CoreGraphics \
  -framework CoreImage \
  -framework ImageIO \
  -framework PDFKit \
  -framework UniformTypeIdentifiers \
  -framework Vision \
  "$ROOT/macos-ui/peel-native.swift" \
  -o "$BUILD/peel-native"

echo "==> 4/5 Compiling Peel.app v2.4.2 (macOS 13.0+)..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"
cp "$ROOT/target/release/peel" "$MACOS/peel"
cp "$BUILD/peel-native" "$MACOS/peel-native"
cp "$BUILD/AppIcon.icns" "$RESOURCES/AppIcon.icns"
chmod +x "$MACOS/peel" "$MACOS/peel-native"

swiftc -O -target arm64-apple-macos13.0 \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework QuickLookThumbnailing \
  -framework QuickLookUI \
  -framework ServiceManagement \
  -framework UniformTypeIdentifiers \
  "$ROOT/macos-ui/PeelDesignTokens.swift" \
  "$ROOT/macos-ui/PeelTheme.swift" \
  "$ROOT/macos-ui/PeelIPC.swift" \
  "$ROOT/macos-ui/PeelShrinkSheet.swift" \
  "$ROOT/macos-ui/PeelFloatShelf.swift" \
  "$ROOT/macos-ui/PeelSettings.swift" \
  "$ROOT/macos-ui/PeelTutorial.swift" \
  "$ROOT/macos-ui/PeelWheelView.swift" \
  "$ROOT/macos-ui/PeelApp.swift" \
  -o "$MACOS/PeelApp"

echo "==> 5/5 Writing Info.plist (with native Finder NSServices)..."
cat > "$CONTENTS/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PeelApp</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.debajyotiadhikari.peel</string>
    <key>CFBundleName</key>
    <string>Peel</string>
    <key>CFBundleDisplayName</key>
    <string>Peel</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.4.2</string>
    <key>CFBundleVersion</key>
    <string>240</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Peel reads your current Finder selection when you press the global shortcut (⌃⌥Space).</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Peel: Convert…</string>
            </dict>
            <key>NSMessage</key>
            <string>peelConvertService</string>
            <key>NSPortName</key>
            <string>Peel</string>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Peel: Compress Copy</string>
            </dict>
            <key>NSMessage</key>
            <string>peelCompressService</string>
            <key>NSPortName</key>
            <string>Peel</string>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Peel: Strip Metadata</string>
            </dict>
            <key>NSMessage</key>
            <string>peelStripMetadataService</string>
            <key>NSPortName</key>
            <string>Peel</string>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Peel: Pack ZIP</string>
            </dict>
            <key>NSMessage</key>
            <string>peelArchiveZipService</string>
            <key>NSPortName</key>
            <string>Peel</string>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "==> 5.5/5 Bundling zero-setup media engines (ffmpeg, ffprobe, cwebp, exiftool)..."
cp "$ROOT/THIRD_PARTY_LICENSES.md" "$RESOURCES/THIRD_PARTY_LICENSES.md"
python3 "$ROOT/scripts/bundle_media_deps.py" "$APP_DIR"

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "==> Built: $APP_DIR"
ls -lh "$MACOS" "$RESOURCES"
echo "    Launch with: open \"$APP_DIR\""
