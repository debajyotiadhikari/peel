# Changelog

All notable changes to Peel are documented here (Keep a Changelog format).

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
