# Code Signing Policy — Peel

Free code signing provided by [SignPath.io](https://signpath.io/), certificate by [SignPath Foundation](https://signpath.org/).

## Project Information
- **Project:** Peel
- **Repository:** https://github.com/debajyotiadhikari/peel
- **License:** MIT License
- **Purpose:** Free, open-source, 100% offline file converter and utility toolkit for macOS and Windows.

## Signed Artifacts
Only binaries built reproducibly by GitHub Actions from tagged commits on `main` are eligible for signing:
- `peel.exe` (Rust conversion & verification engine / CLI)
- `PeelApp.exe` (Windows system tray, radial wheel, drag-and-drop, and onboarding UI)
- `Peel-Setup-<version>-x64.exe` (Inno Setup single-file per-user installer)

Third-party binaries bundled inside the installer (`ffmpeg.exe`, `ffprobe.exe`, `cwebp.exe`) retain their original upstream provenance and licenses as documented in `THIRD_PARTY_LICENSES.md`.

## Security & Privacy
- Peel performs all file conversions locally with zero telemetry, zero ads, and zero cloud uploads.
- Peel never transfers or modifies files outside paths explicitly selected by the user.
- Code signing keys are managed exclusively by SignPath Foundation and never stored in GitHub or on developer machines.

## Committers & Reviewers
- **Author & Approver:** Debajyoti Adhikari ([@debajyotiadhikari](https://github.com/debajyotiadhikari))
- Pull requests and release builds are reviewed manually before signing is triggered.
