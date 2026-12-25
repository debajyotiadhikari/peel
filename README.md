<div align="center">
  <img src="docs/assets/icon.png" width="112" height="112" alt="Peel App Icon" />
  <h1>Peel</h1>
  <p><strong>Fast, private, zero-click radial file converter for macOS — powered by Rust.</strong></p>
  <p>37 verified formats · 300+ conversion pairs · 100% offline · 0% idle CPU</p>

  <p>
    <a href="https://github.com/debajyotiadhikari/peel/releases/latest"><img src="https://img.shields.io/github/v/release/debajyotiadhikari/peel?style=flat-square&color=FF9F0A&label=release" alt="Latest Release" /></a>
    <a href="https://github.com/debajyotiadhikari/peel/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/debajyotiadhikari/peel/ci.yml?style=flat-square&label=CI" alt="CI" /></a>
    <img src="https://img.shields.io/badge/macOS-13%2B%20Apple%20Silicon-111111?style=flat-square&logo=apple" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/engine-Rust-DEA584?style=flat-square&logo=rust&logoColor=white" alt="Rust" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-30D158?style=flat-square" alt="MIT License" /></a>
  </p>
</div>

---

## Install in 10 Seconds

### One-Line Installer (Recommended — macOS Apple Silicon)
```bash
curl -fsSL https://raw.githubusercontent.com/debajyotiadhikari/peel/main/install.sh | bash
```
Checks Homebrew deps (`ffmpeg`, `webp`, `exiftool`), downloads the latest release `.zip`, **verifies `SHA256SUMS.txt`**, installs `/Applications/Peel.app`, links `/opt/homebrew/bin/peel`, and launches silently into your menu bar.

### Download `.dmg` or `.zip`
- Grab **`Peel-1.0.0-arm64.dmg`** (drag to `Applications`), **`Peel-1.0.0-arm64.zip`**, or the standalone CLI from **[GitHub Releases](https://github.com/debajyotiadhikari/peel/releases/latest)**.
- *Gatekeeper note:* Peel is currently ad-hoc signed (no paid Apple Developer ID notarization yet). If macOS warns on a browser download, open **System Settings → Privacy & Security → Open Anyway**, or use the one-line installer above.

### Build from Source
```bash
git clone https://github.com/debajyotiadhikari/peel.git
cd peel
brew install rust ffmpeg webp exiftool
./scripts/build_app.sh
open build/Peel.app
```

### Uninstall
```bash
curl -fsSL https://raw.githubusercontent.com/debajyotiadhikari/peel/main/install.sh | bash -s -- --uninstall
```

---

## How Peel Works

<p align="center">
  <img src="docs/assets/workflow.jpg" alt="Peel 3-Stage Architecture — Summon, Verify, Deliver" width="100%" />
</p>

Peel launches **silently in your menu bar** (`~0.0%` idle CPU, zero startup popups, never opens a file picker unexpectedly). Summon it only when you want it:

| Trigger | Where It Works | Permission |
|---|---|---|
| **Right-Click → Quick Actions / Services** | Finder, Desktop, Downloads, Open/Save dialogs (`Peel: Convert…`, `Compress Copy`, `Strip Metadata`, `Pack ZIP`) | None |
| **Global Hotkey (`⌃⌥Space`)** | Acts directly on your current Finder selection | Automation (Finder) |
| **Modifier + Drag** | `Shift` Convert · `Cmd` Tools · `Ctrl` Actions (customizable dwell) | Accessibility |
| **Drop on Menu Bar Icon** | Drag any file straight onto the spiral Peel icon | None |

---

## Preview

| Image Wheel & Hover | Dual-Ring Video Fan (`MORE ▸`) |
| :---: | :---: |
| <img src="docs/assets/wheel-image.png" width="380" alt="Image Wheel" /> | <img src="docs/assets/wheel-video-fan.png" width="380" alt="Video Dual-Ring Fan" /> |

| Progress Puck | Verified Commit |
| :---: | :---: |
| <img src="docs/assets/wheel-progress.png" width="380" alt="Progress Puck" /> | <img src="docs/assets/wheel-done.png" width="380" alt="Verified Done" /> |

---

## 37 Verified Formats (300+ Conversion Pairs)

<details>
<summary><strong>Click to expand full format table</strong></summary>

| Family | Formats | Engine |
|---|---|---|
| **Images (7)** | `JPG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP`, `GIF` (+ `→ PDF`) | `peel-native` (CoreGraphics/ImageIO) + `cwebp` |
| **Video (10)** | `MP4`, `MOV`, `MKV`, `AVI`, `WMV`, `WebM`, `M4V`, `FLV`, `TS`, `3GP` (+ `→ GIF` / audio) | FFmpeg + FFprobe (`-nostdin`, `killpg`, HDR BT.709) |
| **Audio (9)** | `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF`, `AAC`, `WMA` | FFmpeg + FFprobe |
| **Documents (6)** | `PDF` (image → PDF, merge, split, verify), `DOCX`, `RTF`, `TXT`, `HTML`, `ODT` | PDFKit + built-in macOS `textutil` |
| **Subtitles (2)** | `SRT`, `VTT` (strict timestamp token parser) | Pure Rust |
| **Archives (3)** | `ZIP`, `TAR`, `TAR.GZ` (streaming, path-traversal safe) | Pure Rust |

</details>

Customize which **favorite formats** sit on your primary ring anytime via **Peel Settings (`⌘,`) → Formats**.

---

## Zero-Broken-Files Guarantee

1. **Magic-byte deep probe** — never trusts file extensions (handles MKV/WebM EBML, MPEG-TS sync bytes, 3GP/HEIC `ftyp`, WMA/WMV ASF, and filters MP3 `attached_pic` cover art).
2. **Atomic temp writes** — writes to `.peel-tmp-<uuid>.<ext>` in the same folder with collision-safe naming (`file (2).ext`).
3. **Mandatory verification gate** — re-opens & validates magic bytes, FFprobe streams/duration, ImageIO pixel dimensions, PDFKit page count, archive streaming CRCs, and monotonic subtitle cues.
4. **Clean Shut Down** — clicking **Shut Down** in the menu bar or Settings kills all active child FFmpeg process groups (`killpg`), sweeps `.peel-tmp-*` files, and exits cleanly.

---

## CLI Usage

```bash
peel convert photo.heic --to webp --preset balanced
peel compress clip.mp4 --preset compact
peel strip-metadata photo.jpg
peel archive ./file1 ./file2 --to targz
peel doctor
peel matrix
peel shutdown
```

## Contributing & Security

- [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [CHANGELOG.md](CHANGELOG.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [FORMAT_MATRIX.md](FORMAT_MATRIX.md)
- Licensed under [MIT](LICENSE).
