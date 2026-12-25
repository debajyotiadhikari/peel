# Security Policy

## Local-Only Guarantee
Peel runs **100% offline**. It never uploads your files, never opens listening TCP ports, and never includes analytics or telemetry.

## Archive & Subprocess Safety
- Archive converters stream entries safely and reject path traversal (`..`), absolute paths, backslashes, null bytes, and symlinks.
- External tools (`ffmpeg`, `ffprobe`, `cwebp`, `sips`, `textutil`, `exiftool`) are always invoked via direct argument arrays (`Command::arg`), never through a shell.
- `install.sh` verifies `SHA256SUMS.txt` before installing `/Applications/Peel.app`.

## Reporting a Vulnerability
Please open a private security advisory on GitHub or contact the maintainer directly via GitHub instead of posting exploit details publicly.
