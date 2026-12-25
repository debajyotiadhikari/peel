# Peel Architecture & Reliability Logic

Peel is designed around a single non-negotiable invariant:

> **A conversion never leaves a broken, truncated, mislabeled, or silently corrupted file on disk.**

---

## 1. Hybrid Architecture (Swift UI & Native Helper + Rust Core Engine)

Pure-Rust codec coverage is uneven for patented/complex formats (HEIC, H.264/HEVC, HDR10/Dolby Vision, VFR video, complex PDFs). Forcing everything through pure Rust creates subtle breakage.

Peel splits responsibilities cleanly between **native Swift (~60%)** and **Rust (~35%)** (with ~5% Shell/Python build and bundling scripts):

- **Swift (`macos-ui/` — ~60% of the repo):** owns the native AppKit menu bar app, Liquid Glass radial wheel, Float Shelf, Shrink Sheet, Settings UI, and the `peel-native` helper calling ImageIO, CoreGraphics, PDFKit, and Vision (OCR, QR, background removal).
- **Rust (`core-engine`, `peel-cli`, daemon — ~35% of the repo):** owns magic-byte detection, routing, atomic file commits, concurrency limits, post-conversion verification, error reporting, and process lifecycle.
- **FFmpeg + FFprobe (`engine-ffmpeg`):** handles video and audio codecs, containers, remuxing, trimming, speed changes, loudness normalization, waveform video, and Apple Silicon VideoToolbox hardware acceleration.
- **Pure Rust (`engine-pure`):** ZIP/TAR/GZIP archives, strict SRT/VTT subtitle parsing & conversion, SVG optimization, PSD header inspection, filename cleanup, Markdown→HTML, and CSV↔TSV.

---

## 2. The 6-Stage Conversion Pipeline

Every conversion passes through the exact same state machine:

```text
Input Path
  │
  ▼
[1] Deep Probe ──────────► Fail fast if missing, empty, encrypted, or corrupt
  │ (magic bytes + ffprobe/ImageIO/PDF check — NEVER trusts file extension)
  ▼
[2] Typed Matrix Router ─► Look up (InputFormat, TargetFormat) -> ConversionPlan
  │ (explicit flags for alpha, HDR, odd dims, silent tracks, ICC profiles)
  ▼
[3] Atomic Temp Writer ──► Output written to .peel-tmp-<uuid>.<ext> in SAME directory
  │ (collision-safe target naming; never touches source or existing file)
  ▼
[4] Verification Gate ───► Re-open & validate temp file strictly
  │   • size > 0 + magic bytes match TargetFormat
  │   • images: readable dimensions & pixel buffer
  │   • audio/video: ffprobe container + expected streams + duration tolerance
  │   • pdf: valid header, xref/EOF marker, expected page count
  │   • archive: entry CRC / header integrity walk
  │   • subtitle: strict UTF-8 + monotonic cue timestamps
  │
  ├─ FAIL ──► Delete temp file immediately + return typed ConversionError
  │
  ▼ PASS
[5] Atomic Commit ───────► rename(tmp_path, final_path) (same filesystem)
  │
  ▼
[6] Clean Receipt ───────► Return ConversionReceipt { source, output, engine, bytes, verified: true }
```

---

## 3. Edge-Case Rules Baked Into Stage 2

| Edge Case | What Usually Breaks | Peel's Rule |
|---|---|---|
| Transparent PNG/WebP → JPG | Garbage or random black background | Explicitly flatten alpha onto solid white (`#FFFFFF`) or user-chosen background |
| iPhone HEIC (Display P3 / EXIF 6,8) → JPG/PNG | Rotated sideways or washed-out colors | Bake EXIF orientation and convert color profile cleanly via ImageIO |
| HDR10 / Dolby Vision MOV → MP4 | Washed-out gray video | Explicitly tone-map or preserve valid `yuv420p`/`yuv420p10le` tags |
| Odd-dimension video (e.g. `1079x1919`) → MP4/H.264 | Encoder crashes with "height not divisible by 2" | Force `scale=trunc(iw/2)*2:trunc(ih/2)*2` |
| Silent video (no audio track) → MP4/WebM | FFmpeg fails trying to map `0:a` | Probe streams first; omit audio flags cleanly when no audio stream exists |
| Already-compatible MOV/MKV → MP4 | Unnecessary lossy re-encode | Remux (`-c copy`) when codecs match MP4 (`H.264`/`HEVC` + `AAC`) with `+faststart` |
| Mixed batch drops | Half the batch fails on invalid pairs | Compute intersection of supported targets before running |
| Existing output file | Silent overwrite / data loss | Auto-increment: `name.ext` → `name (2).ext` |
| Unicode / emoji / spaces in paths | Shell escaping bugs | Pass all args via `Command::arg` (never through a shell) |

---

## 4. Process Lifecycle & Clean Shutdown

Every external process (FFmpeg, FFprobe, sips, exiftool) runs cleanly without shell interpolation. When running as a background daemon or menu-bar app:
- Active child PIDs are recorded in `~/.peel/runtime.json` (and launched in their own process group on macOS).
- The menu-bar **Quit / Shut Down** button (and `peel shutdown` CLI command):
  1. Sends `SIGTERM` (then `SIGKILL` after timeout) to every tracked child process group.
  2. Deletes any leftover `.peel-tmp-*` files tracked for active jobs.
  3. Clears the runtime registry and exits cleanly so zero background processes remain when you close your laptop.

---

## 5. macOS Zero-Click Radial Wheel (Phase 2 UI Shell)

The UI shell sits cleanly on top of `peel-core`:
- **`LSUIElement` menu-bar app** (SwiftUI/AppKit thin shell talking to `peel` over IPC or FFI).
- **`CGEventTap`** monitors left-mouse-drag + modifier key:
  - `Shift + Drag` → **Convert Wheel** (only shows valid targets for the dragged file(s)).
  - `Command + Drag` → **Tools Wheel** (compress, strip metadata, trim, split/merge PDF).
  - `Control + Drag` → **Actions Wheel** (AirDrop, copy path, open Terminal here).
- **Drop-target `NSPanel`** positioned at the cursor implements `NSDraggingDestination` so the user drops directly onto a wedge.
- **Explicit Quit / Shut Down button** inside the menu-bar popover stops the daemon and all active conversion workers.
