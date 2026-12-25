# Peel

**A fast, local, open-source macOS file converter written in Rust.**  
Clean-room alternative to zero-click radial wheel converters — built around one rule: **no broken files ever reach disk.**

- **100% offline.** Your files never leave your Mac.
- **Zero-trust verification.** Every output is re-opened, probed, and validated *before* it is atomically renamed into place.
- **Clean shutdown.** Every child process runs in its own process group; quitting kills active jobs and cleans up temp files.

---

## Quick Start (macOS Apple Silicon)

### 1. Install Dependencies
```bash
brew install rust ffmpeg webp exiftool gh
```

### 2. Build & Launch the macOS Menu-Bar App (`Peel.app`)
```bash
./scripts/build_app.sh
open build/Peel.app
```
- Drag files directly onto the radial wheel (or click **Choose Files...**).
- Hold **`Shift` + Drag** to summon the floating wheel near your cursor.
- Click **Shut Down** (window header or menu bar) to terminate active jobs, remove leftover `.peel-tmp-*` files, and quit cleanly.

### 3. CLI Build & Environment Check
```bash
cargo build --release
./target/release/peel doctor
```

### 3. Convert Files
```bash
# Single file conversion (auto-verifies output before commit)
./target/release/peel convert photo.heic --to jpg

# Batch convert mixed files to a target format
./target/release/peel convert ./inputs/* --to png

# Inspect what the real format of a file is (ignores extension)
./target/release/peel probe mystery.bin

# Print the full typed conversion matrix
./target/release/peel matrix

# Cleanly stop any running peel jobs and remove leftover temp files
./target/release/peel shutdown
```

---

## Architecture

See [ARCHITECTURE.md](./ARCHITECTURE.md) for the full 6-stage pipeline and macOS radial wheel design, and [FORMAT_MATRIX.md](./FORMAT_MATRIX.md) for every supported format pair, engine assignment, and post-conversion check.

```text
peel/
├── crates/
│   ├── core-engine/    # probe, typed matrix, atomic writer, verification gates
│   ├── engine-ffmpeg/  # typed FFmpeg/FFprobe builder + process-group killer
│   ├── engine-macos/   # native macOS ImageIO / sips / PDFKit / Vision bridge
│   ├── engine-pure/    # pure Rust archives (ZIP/TAR/GZIP) & strict SRT/VTT AST
│   └── peel-cli/       # CLI runner, doctor, matrix, shutdown
├── scripts/
│   └── generate_corpus.sh
└── .github/workflows/ci.yml
```

## License

MIT — see [LICENSE](./LICENSE).
