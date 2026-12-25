#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/build/Peel.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"

echo "==> 1/4 Building Rust engine (peel CLI) in release mode..."
cargo build --manifest-path "$ROOT/Cargo.toml" --workspace --release

echo "==> 2/4 Creating Peel.app bundle..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$CONTENTS/Resources"
cp "$ROOT/target/release/peel" "$MACOS/peel"
chmod +x "$MACOS/peel"

echo "==> 3/4 Compiling native SwiftUI radial wheel app..."
swiftc \
  -O \
  -framework AppKit \
  -framework SwiftUI \
  -framework UniformTypeIdentifiers \
  "$ROOT/macos-ui/PeelApp.swift" \
  -o "$MACOS/PeelApp"

echo "==> 4/4 Writing Info.plist..."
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
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "==> Built: $APP_DIR"
echo "    Launch with: open \"$APP_DIR\""
