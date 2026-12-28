<div align="center">
  <img src="docs/assets/icon.png" width="132" height="132" alt="Peel App Icon" />
  <h1>Peel</h1>
  <p><strong>Convert, shrink &amp; tidy any file on macOS &amp; Windows — right where you work.</strong></p>
  <p>A fast, private file converter &amp; utility toolkit — Liquid Glass wheel on macOS, Explorer <em>Send to</em> &amp; CLI on Windows.<br />No websites. No uploading. No subscriptions. 100% free &amp; offline.</p>

  <p>
    <a href="https://github.com/debajyotiadhikari/peel/releases/download/v2.4.2/Peel-2.4.2-arm64.dmg"><img src="docs/assets/badges/btn-macos.svg" height="40" alt="Download Peel for macOS (.dmg)" /></a>&nbsp;
    <a href="https://github.com/debajyotiadhikari/peel/releases/download/v2.4.2/Peel-Setup-2.4.2-x64.exe"><img src="docs/assets/badges/btn-windows.svg" height="40" alt="Download Peel for Windows (.exe)" /></a>&nbsp;
    <a href="https://debajyotiadhikari.github.io/peel/"><img src="docs/assets/badges/btn-website.svg" height="40" alt="Visit Website" /></a>
  </p>

  <p>
    <a href="https://github.com/debajyotiadhikari/peel/releases/latest"><img src="docs/assets/badges/badge-release.svg" height="26" alt="v2.4.2" /></a>&nbsp;
    <img src="docs/assets/badges/badge-macos.svg" height="26" alt="macOS 13+ Silicon" />&nbsp;
    <img src="docs/assets/badges/badge-windows.svg" height="26" alt="Windows 10/11 x64" />&nbsp;
    <img src="docs/assets/badges/badge-stack.svg" height="26" alt="Swift + Rust" />&nbsp;
    <a href="LICENSE"><img src="docs/assets/badges/badge-license.svg" height="26" alt="MIT License" /></a>&nbsp;
    <a href="https://www.linkedin.com/in/debajyotiadhikari/"><img src="docs/assets/badges/badge-linkedin.svg" height="26" alt="LinkedIn" /></a>
  </p>
</div>

<p align="center">
  <img src="docs/assets/peel-in-finder.jpg" alt="Peel radial wheel over a Finder file on Mac" width="100%" />
</p>

<p align="center">
  <a href="https://debajyotiadhikari.github.io/peel/assets/peel-award-4k.mp4"><img src="docs/assets/badges/btn-film.svg" height="40" alt="Watch 45s 4K Launch Film (Sound On)" /></a>
</p>

<p align="center">
  <img src="docs/assets/hero-showcase.png" alt="Peel — Liquid Glass Convert, Tools, and Actions Wheels" width="100%" />
</p>

---

## Why People Use Peel

Turning an iPhone `.heic` photo into a `.jpg`, shrinking a huge video for WhatsApp, trimming a quick clip, or locking a PDF usually means opening a shady website, uploading your private files, dodging pop-ups, and waiting for a download.

**Peel replaces all of that.** On **macOS**, it sits quietly in your menu bar (`0%` idle CPU, zero clutter) and pops a **Liquid Glass wheel** right at your cursor. On **Windows (10/11)**, it integrates into File Explorer (**Right-click → Send to → Peel**) plus the full `peel.exe` CLI. Hover a petal or pick a format, and you're done in a second. **Your files never leave your computer.**

---

## How It Works (4 Ways to Open &amp; Quick Actions)

<p align="center">
  <img src="docs/assets/mockup-ways-actions.jpg" alt="4 Ways to Open Peel and Quick File Actions" width="100%" />
</p>

<p align="center">
  <img src="docs/assets/how-it-works.png" alt="How Peel Works — 4 Simple Steps" width="100%" />
</p>

| Way to Open Peel | How | Platform |
|---|---|---|
| **Keyboard Shortcut** | Select file(s) & press **`⌃⌥Space`** (`Control + Option + Space`) | macOS |
| **Keyboard Shortcut** | Press **`Ctrl + Alt + Space`** anywhere (no Option key needed) | Windows |
| **Right-Click Menu** | Right-click file → **Quick Actions / Services** → *Peel* | macOS |
| **Right-Click Menu** | **Windows 11:** Right-click file → **Show more options → Send to → Peel** (or **`Shift + Right-click → Send to → Peel`**) | Windows |
| **Desktop / Tray / Menu Bar** | Click the Peel menu bar icon (macOS), or double-click the **Desktop shortcut / System Tray icon** (Windows) | Both |
| **First-Open Tutorial** | Opens automatically on first launch — reopen anytime via **Guide** | Both |

---

## macOS vs. Windows Feature Comparison

| Feature | macOS (Apple Silicon · 13+) | Windows (10 / 11 · x64) |
|---|---|---|
| **Radial Wheel UI** | ✅ Liquid Glass (`⌃⌥Space`) | ✅ Layered alpha glass (`Ctrl + Alt + Space`, draggable) |
| **Explorer / Finder Selection Capture** | ✅ Finder + Quick Actions | ✅ File Explorer + `Send to → Peel` |
| **First-Open Tutorial** | ✅ 5-step guide + `Guide` button | ✅ 5-step guide + `Guide` button |
| **Image Conversion (`JPG/PNG/WebP/TIFF/BMP/GIF`)** | ✅ Native CoreGraphics + `cwebp` | ✅ Bundled `ffmpeg.exe` + `cwebp` |
| **Image → PDF** | ✅ Native PDFKit | ✅ Pure Rust (`lopdf`) |
| **PDF Merge & Split** | ✅ Native PDFKit | ✅ Pure Rust (`lopdf`) |
| **PDF Compress / Watermark / Lock / Export 2× PNG** | ✅ Native PDFKit | ⏳ Coming next |
| **Video & Audio Conversion (`MP4/H.265/AV1/WebM/MOV/GIF/MP3/FLAC/Opus/WAV`)** | ✅ Bundled `ffmpeg` | ✅ Bundled `ffmpeg.exe` |
| **Shrink Studio (Exact MB / % + Never-Bigger Guard)** | ✅ Full Sheet | ✅ `50%`, `10 MB`, `2 MB` + CLI |
| **Video Trim, Speed, Mute & Snapshot** | ✅ Built-in | ✅ Built-in (Trim & Speed dialogs) |
| **Audio Normalize (`-16 LUFS`) & Waveform MP4** | ✅ Built-in | ✅ Built-in |
| **Metadata Stripping (`CLEAN`)** | ✅ `exiftool` | ✅ `ffmpeg -map_metadata -1` |
| **Offline QR Code Scanner (`SCAN QR`)** | ✅ Apple Vision | ✅ Pure Rust (`rqrr`, copies to clipboard) |
| **DOCX → Plain Text** | ✅ `textutil` | ✅ Pure Rust (`docx-txt`) |
| **Subtitles (`SRT↔VTT→TXT`), Markdown→HTML, CSV↔TSV, SVG Minify, ZIP/TAR** | ✅ Pure Rust | ✅ Pure Rust |
| **Float Shelf (Drag to WhatsApp / Mail / Slack)** | ✅ Built-in | ❌ macOS only |
| **Offline OCR (`OCR TEXT`)** | ✅ Apple Vision | ⏳ Planned (Windows OCR API) |
| **Background Removal (`NO BG`)** | ✅ Apple Vision (macOS 14+) | ❌ macOS 14+ only |
| **Code Signing (Gatekeeper / Smart App Control)** | ⏳ Unsigned (terminal install skips prompt) | ⏳ SignPath Foundation prep ready |

---

## What You Can Do With Peel

<p align="center">
  <img src="docs/assets/use-cases.png" alt="Real-World Peel Use Cases" width="100%" />
</p>

### Gallery — Every Mode in Action

| Light Convert Wheel | Dark Tools Wheel |
| :---: | :---: |
| <img src="docs/assets/wheel-image.png" width="390" alt="Light Convert Wheel" /> | <img src="docs/assets/wheel-dark-tools.png" width="390" alt="Dark Tools Wheel" /> |

| Dual-Ring Overflow Fan (`VIDEO` / `AUDIO` / `MORE`) | Quick File Actions (`⌃`) |
| :---: | :---: |
| <img src="docs/assets/wheel-video-fan.png" width="390" alt="Video Dual-Ring Fan" /> | <img src="docs/assets/wheel-actions.png" width="390" alt="File Actions Wheel" /> |

| Empty Drop Hub (Click to Browse) | Compact Progress Pill |
| :---: | :---: |
| <img src="docs/assets/wheel-empty-drop.png" width="390" alt="Empty Drop Hub" /> | <img src="docs/assets/wheel-progress.png" width="390" alt="Progress Pill" /> |

---

## Everything Included in v2.4.2

<p align="center">
  <img src="docs/assets/peel-toolkit-cards.jpg" alt="Shrink Video, PDF Toolkit, and Audio and Image cards" width="100%" />
</p>

### Video &amp; Audio Studio
<p align="center">
  <img src="docs/assets/mockup-video-audio.jpg" alt="Peel Video and Audio Studio — Trim, Speed, Mute, Snapshot, Normalize, Waveform MP4" width="100%" />
</p>

### Float Shelf — Pin, Drag to Any App, Space to Preview
<p align="center">
  <img src="docs/assets/mockup-float-shelf.jpg" alt="Peel Float Shelf 3-Step Workflow" width="100%" />
</p>

### Folders, Design &amp; Data Tools
<p align="center">
  <img src="docs/assets/mockup-folders-design.jpg" alt="Peel Folders, Design & Data — Scan Folder, Optimize SVG, Inspect PSD, Clean Names, Clean ZIP" width="100%" />
</p>

### Convert Almost Anything — **41 Verified Formats & Codecs (300+ Pairs)**
- **Photos & Images:** `JPG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP`, `GIF`, and `→ PDF`. Rotation and colors are preserved automatically.
- **Videos:** `MP4 (H.264)`, **`H.265 (HEVC)`**, **`AV1`**, **`ProRes 422`**, `WebM (VP9)`, `MOV`, `MKV`, `AVI`, `WMV`, `M4V`, `FLV`, `TS`, `3GP`, animated **`GIF`**, or extract any audio format.
- **Audio & Music:** `MP3`, `M4A`, **`ALAC`** (Apple Lossless), `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF`, `AAC`, and `WMA`.
- **Documents & Data:** `DOCX`, `RTF`, `TXT`, `HTML`, `ODT`, **`Markdown → HTML`**, and **`CSV ↔ TSV`**.
- **Subtitles:** `SRT ↔ VTT` without breaking timestamps, or strip timestamps to plain **`TXT`**.
- **Archives:** `ZIP ↔ TAR ↔ TAR.GZ`, pack multiple files/folders, or safely extract into a sibling folder.

### Smart Tools (`⌘ Tools` — Adapts to Your File Type)
- **Shrink Studio (Video, Photo, Audio & PDF):** Quick chips (`200 KB`, `2 MB`, `10 MB`, `25 MB`, `50%`, `75%`) or custom MB/percentage target. Includes `H.265` / `AV1` / `WebM` / `H.264` codec picker, resolution cap, PDF rasterization warning, and a **Never-Bigger Guard**.
- **Video Tools:** **Trim** clips cleanly (with frame-accurate fallback for short clips), change **Speed** (`0.25×–4×`) with pitch-preserving audio, **Mute** instantly without re-encoding, and export a crisp **Snapshot** PNG frame.
- **Audio Tools:** **Normalize** volume to `-16 LUFS`, **Trim** audio clips, and render a shareable **Waveform MP4** video (`VISUAL`).
- **PDF Toolkit:** **Merge**, **Split**, **Compress**, **Watermark** (`STAMP`), **Lock / Unlock** passwords (writes a clean unencrypted file), export pages to **2× PNG / JPG**, and run offline **OCR Text**.
- **Image & Privacy:** **Remove Background** (`NO BG`, macOS 14+), offline **OCR Text**, **Scan QR Code**, and **Strip Metadata** (`CLEAN`) while preserving orientation and colors.
- **Folders & Design:** **Scan Folder** (read-only space-savings estimate), **Optimize SVG**, **Inspect PSD** (read-only header info), **Clean Filenames**, **Windows-Clean ZIP** (skips `.DS_Store`, `__MACOSX`, `._*`), and **Safe Extract**.
- **Peel Clipboard:** Convert, shrink, OCR, or remove the background from a copied screenshot or image without saving a temp file first.

### Quick File Actions (`⌃ Actions` — Any File or Folder)
- **AirDrop** — open macOS AirDrop straight with your selected files.
- **Float Shelf** — pin files into a translucent edge shelf with **`Space`** Quick Look and drag-out into any app.
- **Copy Files**, **Move…**, **Copy Path**, and **Open Terminal** (`Terminal`, `iTerm`, `Ghostty`, `Warp`, or `Kitty`).

### Native macOS Polish
- Automatic **Light & Dark Mode**, customizable favorite petals, safe copy-by-default saving (optional *Replace Original → Trash*), instant **`Esc`** dismiss, and a built-in **Shut Down** button in the menu bar and Settings.

---

## Install Peel

### macOS (Apple Silicon, macOS 13+)

**1. Terminal (easiest — skips Gatekeeper prompt)**
```bash
curl -fsSL https://raw.githubusercontent.com/debajyotiadhikari/peel/main/install.sh | bash
```
- **Need Homebrew?** No on macOS 27+ (everything is bundled inside `Peel.app`). On older macOS (13–26), the script checks if bundled media tools run and installs compatible ones via Homebrew only if needed.
- Verifies SHA-256, installs `/Applications/Peel.app`, clears the browser quarantine flag, and links the `peel` CLI.

**2. Direct `.dmg` download**
- Download **[Peel-2.4.2-arm64.dmg](https://github.com/debajyotiadhikari/peel/releases/download/v2.4.2/Peel-2.4.2-arm64.dmg)** (32 MB) and drag Peel into Applications.
- Also available as **[Peel-2.4.2-arm64.zip](https://github.com/debajyotiadhikari/peel/releases/download/v2.4.2/Peel-2.4.2-arm64.zip)** (26 MB).
- Because Peel is ad-hoc signed (not Apple-notarized yet), a browser download asks you to open **System Settings → Privacy & Security → Open Anyway** on first launch. Use the terminal command above if you want to skip that step.

---

### Windows (10 / 11, x64)

> The current Windows build includes the full `peel.exe` engine (convert, shrink, trim, speed, mute, snapshot, normalize, waveform, subtitles, archives, SVG, PSD, Markdown, CSV/TSV), bundled `ffmpeg.exe` / `ffprobe.exe` / `cwebp.exe`, and File Explorer **Send to → Peel**. The floating radial wheel UI is currently macOS-only.

**1. Single `.exe` installer (easiest — no admin password)**
- Download **[Peel-Setup-2.4.2-x64.exe](https://github.com/debajyotiadhikari/peel/releases/download/v2.4.2/Peel-Setup-2.4.2-x64.exe)** and run it (Next → Install → Finish).
- Installs per-user into `%LOCALAPPDATA%\Peel`, adds **Send to → Peel** in File Explorer, optionally adds `peel` to your user `PATH`, and registers a standard uninstaller in Settings → Apps.
- Because it isn't code-signed yet, Windows SmartScreen may show **More info → Run anyway** on first launch.

**2. PowerShell (download & run latest installer)**
```powershell
Invoke-WebRequest -Uri "https://github.com/debajyotiadhikari/peel/releases/download/v2.4.2/Peel-Setup-2.4.2-x64.exe" -OutFile "$env:TEMP\Peel-Setup.exe"; Start-Process "$env:TEMP\Peel-Setup.exe"
```

---

### Build from Source (macOS)
```bash
git clone https://github.com/debajyotiadhikari/peel.git
cd peel
brew install rust ffmpeg webp exiftool
./scripts/build_app.sh
open build/Peel.app
```

### Uninstall (macOS)
```bash
curl -fsSL https://raw.githubusercontent.com/debajyotiadhikari/peel/main/install.sh | bash -s -- --uninstall
```
*(On Windows, uninstall Peel normally from **Settings → Apps**.)*

---

## Privacy &amp; Verification Pipeline

<p align="center">
  <img src="docs/assets/mockup-pipeline.jpg" alt="Peel Privacy & Verification Pipeline — Check Header, Temp Write, Verify Output, Save Copy" width="100%" />
</p>

1. **Header inspection** — checks the real file header instead of trusting extensions.
2. **Atomic safe writes** — converts to a hidden `.peel-tmp-*` file first and never silently overwrites (`file (2).ext`).
3. **Post-conversion check** — verifies container signatures, pixel dimensions, PDF pages, streams, duration, archive CRCs, and subtitle timestamps before saving.

**How it's built:** Native **Swift** (~60%) powers the macOS AppKit interface, radial wheel, Float Shelf, Shrink Sheet, and `peel-native` Apple framework helper (ImageIO, CoreGraphics, PDFKit, Vision OCR & background removal). **Rust** (~35%) powers the core conversion engine, atomic file commits, magic-byte inspection, verification gates, FFmpeg orchestration, archives, subtitles, SVG/PSD, and document/table tools. Shell and Python (~5%) handle bundling and installation.

---

## Full Format Table

<details>
<summary><strong>Click to expand all 41 supported formats &amp; codecs</strong></summary>

| Family | Formats &amp; Codecs | Engine |
|---|---|---|
| **Images (7)** | `JPG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP`, `GIF` (+ `→ PDF`) | `peel-native` (CoreGraphics / ImageIO) + `cwebp` |
| **Video (13)** | `MP4`, `H.265 (HEVC)`, `AV1`, `WebM (VP9)`, `ProRes 422`, `MOV`, `MKV`, `AVI`, `WMV`, `M4V`, `FLV`, `TS`, `3GP` (+ `→ GIF` &amp; audio) | FFmpeg + FFprobe |
| **Audio (10)** | `MP3`, `M4A`, `ALAC`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF`, `AAC`, `WMA` | FFmpeg + FFprobe |
| **Documents (6)** | `PDF`, `DOCX`, `RTF`, `TXT`, `HTML`, `ODT` (+ `MD → HTML`, `CSV ↔ TSV`) | PDFKit + `textutil` + Pure Rust |
| **Subtitles (2)** | `SRT`, `VTT` (`→ TXT` plain dialogue export) | Pure Rust |
| **Archives (3)** | `ZIP`, `TAR`, `TAR.GZ` (streaming, ZIP64, safe extract) | Pure Rust |

</details>

---

## CLI Power Tools

```bash
peel convert photo.heic --to webp --preset balanced
peel compress clip.mp4 --target-pct 50 --codec h265 --max-height 1080
peel trim clip.mp4 --start 00:02 --end 00:12
peel speed clip.mp4 --factor 2.0
peel snapshot clip.mp4 --at 00:03
peel normalize podcast.wav
peel visualize track.mp3
peel watermark-pdf deck.pdf --text "DRAFT"
peel lock-pdf secret.pdf --password "pass"
peel pdf-to-images slides.pdf --to png
peel scan-folder ~/Downloads
peel optimize-svg logo.svg
peel inspect-psd poster.psd
peel clean-names ~/Downloads
peel md-html README.md
peel table data.csv --to tsv
peel doctor
```

---

## FAQ

<details>
<summary><strong>Is Peel really free? Any limits or watermarks?</strong></summary>
Yes — 100% free, open source (MIT license), zero watermarks, zero accounts, zero subscriptions, and no file-count limits.
</details>

<details>
<summary><strong>Do my files ever get uploaded anywhere?</strong></summary>
Never. Every conversion runs locally on your computer using Rust, native OS frameworks, and bundled open-source tools (`ffmpeg`, `webp`, `exiftool`). Peel works identically offline on both macOS and Windows.
</details>

<details>
<summary><strong>Will Peel delete or break my original files?</strong></summary>
No. By default, Peel saves a verified copy beside your original. If you opt into <em>Replace Original</em> in Settings, Peel waits until verification succeeds and moves the original to the Mac <strong>Trash</strong>.
</details>

<details>
<summary><strong>How do I quit Peel completely?</strong></summary>
Click the Peel icon in the menu bar and click the red <strong>Shut Down</strong> button (also in Settings).
</details>

---

## Built By

Created by **Debajyoti Adhikari** — connect on **[LinkedIn](https://www.linkedin.com/in/debajyotiadhikari/)**.

## Documentation &amp; License

- [CHANGELOG.md](CHANGELOG.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [FORMAT_MATRIX.md](FORMAT_MATRIX.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)
- Licensed under [MIT](LICENSE). Bundled media engines carry their respective upstream licenses in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
