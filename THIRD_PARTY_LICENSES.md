# Third-Party Notices & Licenses

Peel itself is MIT-licensed (see `LICENSE`). To provide a **100% zero-setup experience** on Apple Silicon Macs without requiring Homebrew, `Peel.app` bundles unmodified third-party open-source media binaries inside `Peel.app/Contents/Resources/vendor/`:

## 1. FFmpeg & FFprobe (and linked codecs)
- **Project:** https://ffmpeg.org/
- **License:** GPL-3.0 (when compiled with `libx264` / `libx265` / Homebrew default flags) and LGPL-2.1+ / BSD / MIT for individual codecs (`libvpx`, `libsvtav1`, `libopus`, `flac`, `libmp3lame`, etc.).
- **Source:** Built from official upstream sources distributed via Homebrew (`https://github.com/Homebrew/homebrew-core/blob/HEAD/Formula/f/ffmpeg.rb`).
- **Relocation:** Dynamic library paths are relocated to `@loader_path` inside `Peel.app/Contents/Resources/vendor/lib/` via `scripts/bundle_media_deps.py`.

## 2. libwebp (`cwebp`)
- **Project:** https://chromium.googlesource.com/webm/libwebp
- **License:** BSD-3-Clause
- **Source:** https://github.com/Homebrew/homebrew-core/blob/HEAD/Formula/w/webp.rb

## 3. ExifTool
- **Project:** https://exiftool.org/
- **License:** Perl Artistic License / GPL-1.0+
- **Source:** https://github.com/Homebrew/homebrew-core/blob/HEAD/Formula/e/exiftool.rb
- Executed directly via macOS's built-in `/usr/bin/perl`.

## 4. Rust Crates
See `Cargo.toml` / `Cargo.lock` (`anyhow`, `clap`, `flate2`, `infer`, `serde`, `serde_json`, `tar`, `thiserror`, `uuid`, `zip`).
