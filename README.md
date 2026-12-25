<div align="center">
  <img src="docs/assets/icon.png" width="124" height="124" alt="Peel App Icon" />
  <h1>Peel</h1>
  <p><strong>The effortless, private file converter &amp; shrinker for Mac — right where you work.</strong></p>
  <p>Convert, shrink, mute, zip, merge PDFs, and clean private metadata in seconds.<br />No websites. No uploading. No subscriptions. 100% free &amp; offline.</p>

  <p>
    <a href="https://github.com/debajyotiadhikari/peel/releases/latest"><img src="https://img.shields.io/github/v/release/debajyotiadhikari/peel?style=flat-square&color=FF5E1A&label=release" alt="Latest Release" /></a>
    <a href="https://github.com/debajyotiadhikari/peel/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/debajyotiadhikari/peel/ci.yml?style=flat-square&label=CI" alt="CI" /></a>
    <img src="https://img.shields.io/badge/macOS-13%2B%20Apple%20Silicon-111111?style=flat-square&logo=apple" alt="macOS Apple Silicon" />
    <img src="https://img.shields.io/badge/engine-Rust%20%2B%20Swift-FF5E1A?style=flat-square&logo=rust&logoColor=white" alt="Rust + Swift" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-30D158?style=flat-square" alt="MIT License" /></a>
    <a href="#support-peel"><img src="https://img.shields.io/badge/support-buy%20me%20a%20coffee-FFDD00?style=flat-square&logo=buy-me-a-coffee&logoColor=black" alt="Support Peel" /></a>
  </p>
</div>

<p align="center">
  <img src="docs/assets/hero-showcase.png" alt="Peel v2.0 — Liquid Glass Convert, Tools, and Actions Wheels" width="100%" />
</p>

---

## What is Peel?

Normally, turning an iPhone `.heic` photo into a `.jpg`, shrinking a huge video for WhatsApp, or merging two PDFs means opening a shady website, uploading your private files, waiting, dodging pop-ups, and downloading the result.

**Peel fixes that forever.** It lives quietly in your Mac's menu bar (`0%` idle CPU, zero clutter). Whenever you need to convert, shrink, or act on a file, a sleek **Liquid Glass wheel** pops open around your cursor — hover a petal, click or drop, and you're done in a second. **Your files never leave your Mac.**

---

## How It Works (in 4 Simple Steps)

<p align="center">
  <img src="docs/assets/how-it-works.png" alt="How Peel Works — 4 Simple Steps" width="100%" />
</p>

### 4 Ways to Open Peel (Pick What Feels Natural)

| Way to Use Peel | How | Needs Permission? |
|---|---|---|
| **Right-Click in Finder** | Right-click any file → **Quick Actions / Services** → *Peel: Convert…*, *Compress Copy*, *Strip Metadata*, or *Pack ZIP* | None |
| **Keyboard Shortcut (`⌃⌥Space`)** | Select file(s) in Finder and press **`⌃⌥Space`** (press again or **`Esc`** to hide) | Finder Automation |
| **Hold Key + Drag** | Hold **`Shift`** (Convert), **`Cmd`** (Tools), or **`Ctrl`** (Actions) while dragging any file | Accessibility |
| **Menu Bar Icon** | Click the Peel icon to open **Show Drop Wheel** (click **"Drop files"** inside to browse), or drag files straight onto the icon | None |

---

## Real-World Things You Can Do

<p align="center">
  <img src="docs/assets/use-cases.png" alt="Real-World Peel Use Cases" width="100%" />
</p>

### Gallery — Every Wheel Mode in Action

| Light Convert Wheel | Dark Tools Wheel |
| :---: | :---: |
| <img src="docs/assets/wheel-image.png" width="390" alt="Light Convert Wheel" /> | <img src="docs/assets/wheel-dark-tools.png" width="390" alt="Dark Tools Wheel" /> |

| Dual-Ring Overflow Fan (`VIDEO` / `AUDIO` / `MORE`) | Quick File Actions (`⌃`) |
| :---: | :---: |
| <img src="docs/assets/wheel-video-fan.png" width="390" alt="Video Dual-Ring Fan" /> | <img src="docs/assets/wheel-actions.png" width="390" alt="File Actions Wheel" /> |

| Empty Drop Hub (Click to Browse!) | Compact Progress Pill |
| :---: | :---: |
| <img src="docs/assets/wheel-empty-drop.png" width="390" alt="Empty Drop Hub" /> | <img src="docs/assets/wheel-progress.png" width="390" alt="Progress Pill" /> |

---

## Complete Feature List (Plain English)

### 1. Convert Almost Anything — **41 Verified Formats & Codecs (300+ Pairs)**
- **Photos & Images:** Convert between `JPG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP`, `GIF` — or turn images straight into a `PDF`. Rotation and colors are automatically preserved.
- **Videos:** Convert between `MP4 (H.264)`, **`H.265 (HEVC)`** (much smaller!), **`AV1`** (smallest modern codec), **`ProRes 422`** (video editing), `WebM (VP9)`, `MOV`, `MKV`, `AVI`, `WMV`, `M4V`, `FLV`, `TS`, `3GP`, animated **`GIF`**, or extract any audio format.
- **Audio & Music:** Convert between `MP3`, `M4A`, **`ALAC`** (Apple Lossless), `WAV`, `FLAC`, `OGG`, `Opus` (tiny voice files), `AIFF`, `AAC`, and `WMA`.
- **Documents:** Convert between `DOCX`, `RTF`, `TXT`, `HTML`, and `ODT` using built-in macOS `textutil`.
- **Subtitles:** Convert `SRT ↔ VTT` cleanly without breaking timestamps, or strip timestamps to **plain `TXT`**.
- **Archives:** Convert between `ZIP ↔ TAR ↔ TAR.GZ`, pack multiple files/folders, or **safely extract** archives into a clean sibling folder.

### 2. Smart Tools (`⌘ Tools` — Shown Automatically for Your File Type)
- **Shrink Studio (Video, Photo, Audio & PDF):** Choose **1-click Upload Limit chips** (`200 KB`, `2 MB`, `10 MB`, `25 MB`, `50%`, `75%`) or enter an exact MB target / percentage. Includes live preview with Peel's signature curled corner, `H.265` / `AV1` / `WebM` / `H.264` codec picker, resolution cap, honest PDF rasterization warning, and **Never-Bigger Guard** (refuses to save a bloated output if the file is already optimal).
- **1-Click Background Removal (`NO BG`):** Offline foreground cutout to transparent PNG using Apple Vision (macOS 14+).
- **Offline Text Grabber (`OCR TEXT`):** Extracts text from photos, screenshots, and scanned PDFs straight to your clipboard — zero cloud uploads.
- **Mute Video (Instant & Lossless):** Removes the audio track from any video in a split second with zero re-encoding.
- **Strip Metadata (`CLEAN`):** Wipes hidden GPS location, camera serial numbers, and timestamps while preserving image rotation and color profile.
- **Scan QR Code (`SCAN QR`):** Reads QR codes inside any image offline and copies the result to your clipboard.
- **PDF Merge & Split:** Combine multiple PDFs into one, or split a PDF into individual pages.
- **Windows-Clean ZIP & Safe Extract:** Strips hidden macOS junk (`.DS_Store`, `__MACOSX`, `._*`) when packing, and safely extracts `ZIP`/`TAR`/`TAR.GZ` (protected against ZipSlip traversal, symlinks, and decompression bombs).
- **Peel Clipboard:** Click **Peel Clipboard** in the menu bar to convert, shrink, OCR, or remove the background from a copied screenshot or image without saving a temp file first.

### 3. Quick File Actions (`⌃ Actions` — Works on Any File)
- **AirDrop** — open macOS AirDrop right with your selected file(s).
- **Float Shelf** — pin files into a sleek translucent edge shelf. Press **`Space`** to Quick Look any file, or drag items straight into Slack, Mail, Finder, or your browser.
- **Copy Files** — put the actual files on your clipboard, ready to paste anywhere in Finder.
- **Move…** — pick a destination folder and move files safely.
- **Copy Path** — copy the full POSIX file path(s) to your clipboard.
- **Open Terminal** — jump straight into the file's folder using your preferred terminal (`Terminal`, `iTerm`, `Ghostty`, `Warp`, or `Kitty`, chosen in Settings).

### 4. Thoughtful Native macOS Touches
- **Works in Light & Dark Mode** — matches your Mac automatically (or pick your preferred theme in Settings `⌘,`).
- **Customizable Favorite Formats** — pin the formats you use most to the main wheel ring; everything else sits neatly in expandable `VIDEO`, `AUDIO`, and `MORE` arcs.
- **Safe Saving by Default** — keeps your original file untouched beside the converted copy (with an optional *Replace Original → Move to Trash* setting that stays 100% recoverable).
- **Instant Dismiss** — press **`Esc`** (works without Accessibility permission!), click outside the wheel, click the `Esc` pill, or press `⌃⌥Space` again.
- **Built-in Shut Down Button** — click **Shut Down** in the menu bar or Settings to cleanly cancel running tasks, remove temporary files, and quit completely.

---

## Install in 10 Seconds

### Option 1: One-Line Terminal Installer (Recommended — Apple Silicon)
```bash
curl -fsSL https://raw.githubusercontent.com/debajyotiadhikari/peel/main/install.sh | bash
```
Checks Homebrew tools (`ffmpeg`, `webp`, `exiftool`), downloads the latest release, **verifies its SHA-256 checksum**, installs `/Applications/Peel.app`, links `/opt/homebrew/bin/peel`, and launches silently into your menu bar.

### Option 2: Download Self-Contained `.dmg` or `.zip` (100% Zero Setup!)
- Grab **`Peel-2.1.0-arm64.dmg`** (drag Peel to Applications) — **`ffmpeg`, `ffprobe`, `cwebp`, and `exiftool` are ALL bundled inside!** No Homebrew, no Terminal, zero extra installs needed on a brand-new Apple Silicon Mac.
- Also available as **`Peel-2.1.0-arm64.zip`** or standalone CLI on **[GitHub Releases](https://github.com/debajyotiadhikari/peel/releases/latest)**.
- *First launch note:* Peel is currently ad-hoc signed (no paid Apple Developer ID yet). If macOS warns on a browser download, open **System Settings → Privacy & Security → Open Anyway**, or use Option 1 above.
- *Third-party licenses:* See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

### Option 3: Build from Source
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

## Zero-Broken-Files Architecture

<p align="center">
  <img src="docs/assets/workflow.jpg" alt="Peel 3-Stage Pipeline — Summon, Verify, Deliver" width="100%" />
</p>

1. **Magic-byte inspection** — Peel reads the real file header instead of trusting extensions (so a misnamed or corrupt file is caught before anything starts).
2. **Atomic safe writes** — converts to a hidden `.peel-tmp-*` file first and never silently overwrites an existing file (`file (2).ext`).
3. **Strict post-verification** — re-opens every output to verify container signatures, pixel dimensions, PDF page count, audio/video streams, duration, archive CRCs, and subtitle timestamps before committing.

---

## Full Format Table

<details>
<summary><strong>Click to expand all 41 supported formats &amp; codecs</strong></summary>

| Family | Formats &amp; Codecs | Engine |
|---|---|---|
| **Images (7)** | `JPG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP`, `GIF` (+ `→ PDF`) | `peel-native` (CoreGraphics / ImageIO) + `cwebp` |
| **Video (13)** | `MP4`, `H.265 (HEVC)`, `AV1`, `WebM (VP9)`, `ProRes 422`, `MOV`, `MKV`, `AVI`, `WMV`, `M4V`, `FLV`, `TS`, `3GP` (+ `→ GIF` &amp; audio) | FFmpeg + FFprobe (`-nostdin`, `killpg`, 2-pass target-%/MB shrink) |
| **Audio (10)** | `MP3`, `M4A`, `ALAC`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF`, `AAC`, `WMA` | FFmpeg + FFprobe |
| **Documents (6)** | `PDF` (image→PDF, compress, merge, split), `DOCX`, `RTF`, `TXT`, `HTML`, `ODT` | PDFKit + built-in macOS `textutil` |
| **Subtitles (2)** | `SRT`, `VTT` (`→ TXT` plain dialogue export) | Pure Rust |
| **Archives (3)** | `ZIP`, `TAR`, `TAR.GZ` (streaming, ZIP64, safe extract) | Pure Rust |

</details>

---

## Command-Line (CLI) Power Tools

Everything in the app also works cleanly from Terminal:

```bash
peel convert photo.heic --to webp --preset balanced
peel compress clip.mp4 --target-pct 50 --codec h265 --max-height 1080
peel compress clip.mp4 --target-bytes 25000000 --codec av1
peel mute clip.mp4
peel strip-metadata photo.jpg
peel archive ./folder --to targz
peel extract archive.zip
peel sub-txt captions.srt
peel doctor
peel matrix
```

---

## Frequently Asked Questions (FAQ)

<details>
<summary><strong>Is Peel really free? Any limits or watermarks?</strong></summary>
Yes — 100% free, open source (MIT license), zero watermarks, zero accounts, zero subscriptions, and no file-count limits.
</details>

<details>
<summary><strong>Do my photos, videos, or PDFs ever get uploaded anywhere?</strong></summary>
Never. Every conversion runs locally on your Mac's own processor using Rust, Apple's built-in frameworks, and open-source tools (`ffmpeg`, `webp`, `exiftool`). Peel works identically with Wi-Fi turned completely off.
</details>

<details>
<summary><strong>Will Peel delete or break my original files?</strong></summary>
No. By default, Peel always saves a brand-new verified copy right beside your original. Even if you opt into <em>Replace Original</em> in Settings, Peel waits until the new file passes verification and moves the original to the Mac <strong>Trash</strong> so you can always recover it.
</details>

<details>
<summary><strong>How do I stop or quit Peel completely?</strong></summary>
Click the Peel icon in the top-right menu bar and hit the red <strong>Shut Down</strong> button (also in Settings → About). It cancels any active job, sweeps temp files, and exits completely.
</details>

---

## Support Peel

If Peel saves you time every day, you're welcome to support ongoing development (completely optional — Peel stays 100% free and open source forever).

- **GitHub Sponsors / Global Cards / UPI QR:** *Coming soon — share your preferred link or QR to enable.*

## Documentation &amp; License

- [CHANGELOG.md](CHANGELOG.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [FORMAT_MATRIX.md](FORMAT_MATRIX.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)
- Built from scratch (clean-room, zero proprietary code/assets). Peel is licensed under [MIT](LICENSE); bundled media engines carry their respective upstream licenses in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
