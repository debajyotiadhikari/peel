# Contributing to Peel

Thank you for helping make Peel better! Every change should uphold our core guarantee: **no broken, corrupt, or silently wrong files ever reach disk — and zero-setup builds must stay effortless for everyday Mac users.**

## Local Development (macOS Apple Silicon)

End users do **not** need Homebrew (all media engines are bundled inside the `.dmg`). For building from source:

```bash
brew install rust ffmpeg webp exiftool
./scripts/build_app.sh
open build/Peel.app
```

`scripts/build_app.sh` compiles the Rust engine, `peel-native` (CoreGraphics / ImageIO / PDFKit / Vision), `PeelApp` (AppKit Liquid Glass UI), runs `scripts/bundle_media_deps.py` to relocate `ffmpeg`, `ffprobe`, `cwebp`, all transitive dylibs, and standalone Perl `exiftool` into `Peel.app/Contents/Resources/vendor/`, and verifies `codesign --verify --deep --strict`.

## Rules for Adding a New Format or Tool

1. Add the format variant to `crates/core-engine/src/lib.rs`.
2. Add reliable magic-byte or header detection in `crates/core-engine/src/probe.rs` (never trust extensions blindly).
3. Add explicit typed routing in `crates/core-engine/src/matrix.rs`.
4. Add post-conversion validation in `crates/core-engine/src/verify.rs`.
5. Keep every primary radial wheel **≤ 7 calm rounded petals** (use context-aware visibility and progressive disclosure into studio windows — never clutter the wheel).
6. Test **both** valid output **and** corrupt/empty rejection with zero leftover `.peel-tmp-*` or `peel-pass-*` files.
7. Run the zero-setup check (`env -i PATH=/usr/bin:/bin HOME=/tmp ./build/Peel.app/Contents/MacOS/peel doctor --json`), `cargo test --workspace`, and `./scripts/build_app.sh` with **zero compiler warnings**.

## Release Documentation Checklist (Required on Every Version Push)

- Update `Cargo.toml`, `scripts/build_app.sh`, `packaging/Casks/peel.rb`, and `macos-ui/PeelSettings.swift` version numbers.
- Update `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `LICENSE` (if copyright/notices change), `CHANGELOG.md`, and `THIRD_PARTY_LICENSES.md` (if bundled tools change).
- Regenerate and visually inspect UI previews (`PeelApp --render-v2-previews <dir>`) before tagging.
- Verify `ubuntu-latest` CI passes green (`cargo test --workspace` + shell checks + pure-Rust smoke tests).

## Pull Requests

Keep PRs focused, include before/after screenshots for UI changes, and list the exact format pairs or tools you verified on macOS.
