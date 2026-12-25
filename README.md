# Peel

**Optical-glass local file converter for macOS, powered by Rust.**  
Clean-room, open-source alternative to zero-click radial wheel converters — engineered around one rule: **no broken, corrupt, or silently wrong files ever reach disk.**

- **100% offline.** Your files never leave your Mac.
- **Zero-trust verification.** Every output is re-opened, structurally verified (magic bytes, FFprobe streams/duration, ImageIO dimensions, PDFKit page count, archive CRC/streaming read, strict subtitle timestamps), and atomically renamed into place.
- **Optical Glass Dual-Ring Wheel.** Borderless frosted HUD, semantic color families with SF Symbols, direct drop-on-wedge conversion, Force Touch haptics, live QuickLook hub thumbnails, and smooth radial progress arcs.
- **3 Context Wheels:**
  - **`Shift + Drag`** → **Convert Wheel** (smart dual-ring grouping when > 8 formats; press `Option` to cycle `MAX` / `BALANCED` / `COMPACT`)
  - **`Cmd + Drag`** → **Tools Wheel** (Shrink/Compress, Strip Metadata, Merge/Split PDF, Vision QR Scan, Pack ZIP/TAR.GZ)
  - **`Ctrl + Drag`** → **Actions Wheel** (AirDrop, Floating Shelf, Copy Path, Open Terminal, Quick Look)
- **Clean Shut Down.** Prominent **Shut Down Peel** button in the menu bar kills all active child FFmpeg process groups (`killpg`), sweeps leftover `.peel-tmp-*` files, and exits with zero orphan processes.

---

## Quick Start (macOS Apple Silicon)

### 1. Install Dependencies
```bash
brew install rust ffmpeg webp exiftool
```

### 2. Build & Launch `Peel.app` (v0.2.0)
```bash
./scripts/build_app.sh
open build/Peel.app
```
`build_app.sh` compiles:
- `target/release/peel` (Rust core engine + persistent NDJSON `peel serve` daemon)
- `build/peel-native` (CoreGraphics/ImageIO alpha flattening + EXIF orientation + PDFKit + Vision QR)
- `build/AppIcon.icns` (procedural macOS HIG squircle icon across all 10 sizes)
- `build/Peel.app` (self-contained ad-hoc signed bundle)

### 3. CLI Usage
```bash
# Convert with quality preset (max | balanced | compact)
./target/release/peel convert photo.heic --to webp --preset balanced

# Compress, strip metadata, or pack archives
./target/release/peel compress video.mp4 --preset compact
./target/release/peel strip-metadata photo.jpg
./target/release/peel archive ./file1 ./file2 --to targz

# Health check, format matrix, and clean shutdown
./target/release/peel doctor
./target/release/peel matrix
./target/release/peel shutdown
```

---

## Architecture

- [ARCHITECTURE.md](./ARCHITECTURE.md) — 6-stage atomic pipeline, verification gates, and process lifecycle.
- [FORMAT_MATRIX.md](./FORMAT_MATRIX.md) — every supported `(source, target)` pair and engine assignment.

```text
peel/
├── crates/
│   ├── core-engine/    # magic-byte probe, typed matrix, atomic temp writer, strict verifier
│   ├── engine-ffmpeg/  # FFmpeg/FFprobe, attached_pic filter, HDR BT.709, killpg, progress pipe
│   ├── engine-macos/   # peel-native ImageIO/PDFKit bridge (+ sips fallback)
│   ├── engine-pure/    # streaming ZIP/TAR/TAR.GZ + strict SRT/VTT timestamp parser
│   └── peel-cli/       # CLI + persistent NDJSON `peel serve` daemon
├── macos-ui/
│   ├── PeelTheme.swift      # semantic colors, SF Symbols, dual-ring layout, template icon
│   ├── PeelIPC.swift        # NDJSON client for `peel serve` + `peel-native`
│   ├── PeelWheelView.swift  # borderless frosted-glass radial wheel + haptics + spring physics
│   ├── PeelApp.swift        # 3 wheels, toast pill, shelf pocket, control center, Shut Down
│   └── peel-native.swift    # ImageIO/CoreGraphics white-alpha flatten, PDFKit, Vision QR
└── scripts/
    ├── generate_icon.swift  # procedural AppIcon.icns generator
    ├── generate_corpus.sh   # edge-case test corpus generator
    └── build_app.sh         # builds complete self-contained Peel.app
```

## License

MIT — see [LICENSE](./LICENSE).
