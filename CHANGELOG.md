# Changelog

All notable changes to Peel are documented here (Keep a Changelog format).

## [2.4.0] - 2026-12-26
### Added
- **Video tools:** `trim` (fast stream copy with automatic frame-accurate re-encode fallback), `speed` (`0.25×–4.0×` with pitch-preserving `atempo` chain), and `snapshot` (full-res PNG frame).
- **Audio tools:** `normalize` (`loudnorm` `-16 LUFS`), and `visualize` (waveform MP4).
- **PDF tools:** `watermark-pdf` (diagonal stamp preserving vector pages), `lock-pdf`, `unlock-pdf` (writes clean unencrypted document), and `pdf-to-images` (2× PNG/JPG).
- **Folder & design tools:** `scan-folder` (read-only space-savings preview), `optimize-svg` (lossless comment/metadata/whitespace cleanup), `inspect-psd` (read-only PSD/PSB header summary), `clean-names` (lowercase kebab-case renamer), `md-html` (Markdown to HTML), and `table` (`CSV ↔ TSV` quote-aware converter).
### Fixed
- Fixed `trim` dropping the video track on short single-keyframe clips by falling back to frame-accurate re-encoding when stream copy produces no video stream.
- Fixed `unlock-pdf` retaining original encryption metadata by copying unlocked pages into a fresh `PDFDocument`.

## [2.1.0] - 2026-12-25
### Added
- **Self-contained app bundle:** `scripts/bundle_media_deps.py` bundles `ffmpeg`, `ffprobe`, `cwebp`, all 24 relocated `@loader_path` Mach-O dylibs, and standalone Perl `exiftool` inside `Peel.app/Contents/Resources/vendor/`. Verified working with `env -i PATH=/usr/bin:/bin` (no Homebrew needed). Added `THIRD_PARTY_LICENSES.md`.
- **New app icon and matching menu bar icon.**
- **1-Click Everyday Tools (Wheel Still ≤ 7 Petals):**
  - **`NO BG`** — offline background removal to transparent PNG (`VNGenerateForegroundInstanceMaskRequest`, macOS 14+).
  - **`OCR TEXT`** — offline text extraction from images & PDFs (`VNRecognizeTextRequest`).
  - **1-Click "Make Universal"** (puts `JPG` / `MP4` / `MP3` / `PDF` right at 12 o'clock).
  - **Upload size presets (`200 KB`, `2 MB`, `10 MB`, `25 MB`, `50%`, `75%`)** in Shrink Studio.
  - **Peel Clipboard** button in the menu bar popover.
  - **Windows-Clean ZIP:** automatically skips `.DS_Store`, `__MACOSX`, and `._*` AppleDouble files.

## [2.0.1] - 2026-12-25
### Changed
- **New sculpted Liquid Glass macOS App Icon** (`scripts/generate_icon.swift`) matching Peel v2.0's rounded hollow-donut wheel with a lifted Solar Tangerine petal.
- **Layman-friendly GitHub documentation & visual showcase:** added `hero-showcase.png`, `how-it-works.png`, `use-cases.png`, full plain-English feature list, and FAQ in `README.md`.
- Updated `wheel-image.png` preview to show only currently shipped formats (`GIF`/`JPG` instead of unshipped `AVIF`).
- Moved push CI (`preflight` + `cargo test --workspace` + pure-Rust smoke checks) to `ubuntu-latest` for instant green checks while GitHub's `macos-15` arm64 pool recovers.

## [2.0.0] - 2026-12-25
### Added
- **Liquid Glass Hollow-Donut Wheel (`PeelDesignTokens.swift` + `PeelWheelView.swift`)** — rounded-corner annular petals with parallel `4.6pt` gutters, calm neutral frosted glass at rest, single Solar Tangerine (`#FF5E1A`) hover highlight, pure SF Pro Rounded typography on format petals, unique monochrome SF Symbols per tool/action, and a **clickable bottom mode dock** (`⇧ Convert` / `⌘ Tools` / `⌃ Actions`).
- **Real Edge-Docked Float Shelf (`PeelFloatShelf.swift`)** — stacked thumbnails, native macOS `Space` Quick Look (`QLPreviewPanel`), and drag-straight-out to any app.
- **Tangerine-Parity Actions & Tools:** `COPY`, `MOVE…`, configurable **Terminal App** (`Terminal`, `iTerm`, `Ghostty`, `Warp`, `Kitty`), optional **Replace Original → Trash** (recoverable), **Extract Archive** (ZipSlip/symlink/16 GiB bomb safe), **Mute Video** (lossless `-c:v copy -an`), and **Subtitle → Plain TXT**.
- **Upgraded Shrink Studio:** live QuickLook preview thumbnail with before/after pill, `%` ↔ `Target Size (MB)` toggle, `AV1` codec selector, and `onCancel` restore back to the wheel.
- **Offscreen 2× Preview Harness:** `PeelApp --render-v2-previews <outDir>`.
### Fixed
- **Fixed clicking "DROP FILE" closing the wheel** — now opens `NSOpenPanel` and loads selected files directly into the wheel.
- **Fixed `Esc` failing to dismiss** — registers a **scoped Carbon `kVK_Escape` hotkey** while the wheel is visible (zero Accessibility permission required, never steals `Esc` from other apps).
- Removed dead dark circle slab on overflow fan-outs, removed accidental global `Option` preset monitor, disabled `isMovableByWindowBackground` on the radial wheel, and made `NSGlassEffectView` runtime-looked-up so `macos-15` CI builds cleanly.
- Zero compiler warnings across Rust and Swift 6.

## [1.1.0] - 2026-12-25
### Added
- **Target-% Shrink Sheet (`PeelShrinkSheet.swift`)** — choose `10%–95%` target size (or quick chips `10/25/50/70/90%`), video codec (`H.265`, `AV1`, `WebM`, `H.264`), max resolution cap, honest quality-hit preview, and explicit PDF rasterization notice.
- **2-Pass Video Target Shrink** (`peel compress --target-pct N --codec ... --max-height ...`) with private temp passlogs, overshoot retry, and **Never-Bigger Guard**.
- **New Codecs & Targets:** `H.265 (hvc1)`, `AV1 (libsvtav1)`, `ProRes 422`, and `ALAC`; split wheel overflow groups (`VIDEO ▸`, `AUDIO ▸`, `MORE ▸`) capped at `<= 8` items each to avoid wedge overlap.
- **Security & Reliability Hardening:** atomic non-overwriting `hard_link` commits, archive bomb size caps (`MAX_ARCHIVE_BYTES`), ZIP64 support, symlink-safe `tar.gz`, leading-`-` FFmpeg arg guards, `AtomicBool` cancel flags, `killpg` cleanup, `stdout`/`stderr` async draining in Swift IPC, and `peel doctor` capability + `peel-native` checks.
### Fixed
- Fixed `OGG` encoding when `libvorbis` is missing (falls back cleanly to built-in `vorbis -strict -2 -ac 2`).
- Fixed bare relative filename panic in `atomic.rs` and case-insensitive `.TAR.GZ` stem handling.
- Fixed EXIF orientation transforms in `peel-native.swift` using `CGImageSourceCreateThumbnailAtIndex`.
- Fixed `merge-pdfs` JSON escaping and `compressPDF` cropBox/rotation scaling.
- Preserved `Orientation` and `ICC_Profile` in `peel strip-metadata`.
- Hardened `install.sh`, `build_app.sh` (strict `codesign --verify`), `build_dmg.sh` (includes `peel-native` in CLI tarball), and GitHub Actions (`ci.yml` + `release.yml`).

## [1.0.0] - 2026-12-25
### Added
- **Silent background launch** — Peel sits quietly in the menu bar (`~0.0%` idle CPU) with zero startup popups.
- **4 Native Triggers:** Finder Right-Click (`NSServices` Quick Actions), Global Hotkey on Finder selection (`⌃⌥Space`), Modifier + Drag wheels (`Shift`/`Cmd`/`Ctrl`), and direct Menu Bar Icon drop.
- **Native 5-Tab Settings Window (`⌘,`)** backed by `~/Library/Application Support/Peel/settings.json` (Appearance, Accent, Quality, Pinned Primary Formats, Triggers, Launch at Login, Live Engine Status).
- **37 Verified Formats (300+ pairs):** added `M4V`, `FLV`, `TS`, `3GP`, `AAC`, `WMA`, and `DOCX`/`RTF`/`TXT`/`HTML`/`ODT` via built-in macOS `textutil`.
- **One-line installer (`install.sh` + `--uninstall`)**, automated `.dmg`/`.zip`/CLI `.tar.gz` + `SHA256SUMS.txt` GitHub Releases workflow, and Homebrew Cask template.
### Fixed
- Eliminated the anti-UX bug where clicking empty wheel space popped open a file dialog.
- Fixed MPEG-TS sync-byte probing, 3GP `ftyp` probing, and WMA/WMV ASF container verification.

## [0.2.1] - 2026-12-25
### Fixed
- Fixed `NSVisualEffectView` z-order bug that covered the wheel canvas.
- Fixed 12-o'clock radial gradient dot artifact.
- Added compact progress puck and floating footer pill.

## [0.2.0] - 2026-12-25
### Added
- Optical Glass dual-ring wheel, procedural `AppIcon.icns`, `peel-native` CoreGraphics/PDFKit/Vision helper, and persistent NDJSON `peel serve` daemon.
- Fixed `-nostdin` FFmpeg deadlock, MKV/WebM EBML magic check, compound `.tar.gz` stems, streaming archives, and strict subtitle timing preservation.

## [0.1.0] - 2026-12-25
### Added
- Initial clean-room Rust converter workspace (`core-engine`, `engine-ffmpeg`, `engine-macos`, `engine-pure`, `peel-cli`) and `cwebp` WebP routing.
