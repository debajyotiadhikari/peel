# Security Policy

**Applies to:** Peel `v2.4.0` (macOS 13+ Apple Silicon)

## Local-Only & Privacy Guarantee
- Peel runs **100% offline**. It never uploads your files, never opens listening TCP ports, and includes zero analytics, ads, or telemetry.
- All tools — including **background removal (`NO BG`)**, **OCR (`OCR TEXT`)**, **QR scanning**, **metadata stripping**, **compression**, and **encoding** — execute strictly on your Mac.
- **Permission-free dismissal:** Pressing `Esc` uses a temporary scoped Carbon hotkey registered only while the radial wheel is visible (no global keylogger or Accessibility permission required).

## Atomic File, Archive & Subprocess Safety
- **No silent overwrites:** All outputs write to a hidden `.peel-tmp-<uuid>` sibling file, pass strict verification, and commit via atomic `hard_link` + `remove_file` retry (`file (2).ext` collision safety).
- **Never-Bigger Guard:** Compression modes reject outputs that are equal to or larger than the original file.
- **Archive protection:** `ZIP`, `TAR`, and `TAR.GZ` operations reject path traversal (`..`), absolute paths, backslashes, null bytes, symlinks/hardlinks, and enforce a **16 GiB** decompression/extraction cap (`MAX_EXTRACT_BYTES` / `MAX_ARCHIVE_BYTES`). Windows-clean ZIP creation skips `.DS_Store`, `__MACOSX`, and `._*` junk.
- **Subprocess safety:** External engines (`ffmpeg`, `ffprobe`, `cwebp`, `/usr/bin/sips`, `/usr/bin/textutil`, `exiftool`) are invoked via direct argument arrays (`Command::arg`), never through a shell, with `safe_path_arg` guarding filenames that begin with `-`.
- **Clean cancellation & teardown:** Child FFmpeg processes run in dedicated process groups (`killpg`) with `AtomicBool` cancel flags and private temp passlog directories (`peel-pass-<uuid>`) automatically cleaned on exit or **Shut Down**.
- **Self-contained bundle & integrity:** Bundled binaries inside `Peel.app/Contents/Resources/vendor/` are relocated strictly to `@loader_path` (zero `/opt/homebrew` references), verified via `codesign --verify --deep --strict`, and documented in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md). `install.sh` verifies `SHA256SUMS.txt` before atomically swapping `/Applications/Peel.app`.

## Reporting a Vulnerability
Please open a **private security advisory** on GitHub (`Security → Advisories → Report a vulnerability`) or contact the maintainer directly via GitHub instead of posting exploit details publicly.

Supported versions: **v2.x** (latest release).
