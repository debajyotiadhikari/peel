# Changelog

All notable changes to Peel are documented here (Keep a Changelog format).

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
