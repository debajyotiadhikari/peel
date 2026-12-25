# Peel Format Matrix

Every `(Source, Target)` pair below is explicitly typed in `crates/core-engine/src/matrix.rs`.
Nothing is guessed by file extension.

## Images

| Source Formats | Target Formats | Engine | Critical Rules | Verification Gate |
|---|---|---|---|---|
| `JPEG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP`, `GIF` | `JPEG` | macOS ImageIO / `sips` (fallback: FFmpeg) | Flatten alpha to white; bake EXIF orientation; convert Display P3 → sRGB | Magic bytes (`FF D8 FF`), non-zero, readable dimensions |
| `JPEG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP`, `GIF` | `PNG` | macOS ImageIO / `sips` (fallback: FFmpeg) | Preserve alpha channel; bake EXIF orientation | Magic bytes (`89 50 4E 47`), non-zero, readable dimensions |
| `JPEG`, `PNG`, `HEIC`, `TIFF`, `BMP` | `WebP` | FFmpeg (`libwebp`) | Preserve alpha for PNG/TIFF; quality default 85 | Magic bytes (`RIFF....WEBP`), `ffprobe` valid stream |
| `JPEG`, `PNG`, `WebP`, `TIFF`, `BMP` | `HEIC` | macOS ImageIO / `sips` | Preserve color profile cleanly | Magic bytes (`ftypheic`/`ftypheix`), readable dimensions |
| `JPEG`, `PNG`, `HEIC`, `WebP`, `BMP` | `TIFF` | macOS ImageIO / `sips` | LZW lossless compression | Magic bytes (`II*\0` or `MM\0*`), readable dimensions |
| `JPEG`, `PNG`, `HEIC`, `WebP`, `TIFF` | `BMP` | macOS ImageIO / `sips` | Standard uncompressed bitmap | Magic bytes (`BM`), readable dimensions |
| `JPEG`, `PNG`, `HEIC`, `WebP`, `TIFF`, `BMP` | `PDF` | macOS ImageIO / `sips` | Fit page, bake orientation | Magic bytes (`%PDF-`) + `%%EOF` marker |

## Video

| Source Formats | Target Formats | Engine | Critical Rules | Verification Gate |
|---|---|---|---|---|
| `MOV`, `MKV`, `AVI`, `WMV`, `WebM`, `MP4` | `MP4` | FFmpeg | Remux if compatible H.264/HEVC+AAC; else `libx264`/`aac`, `yuv420p`, even dims, `+faststart` | `ffprobe` container + video stream + duration ±1% |
| `MP4`, `MKV`, `AVI`, `WMV`, `WebM`, `MOV` | `MOV` | FFmpeg | `yuv420p`, even dims, Apple-compatible audio (`aac`) | `ffprobe` container + video stream + duration ±1% |
| `MP4`, `MOV`, `AVI`, `WMV`, `WebM`, `MKV` | `MKV` | FFmpeg | Stream copy where valid; safe fallback transcode | `ffprobe` container + video stream + duration ±1% |
| `MP4`, `MOV`, `MKV`, `AVI`, `WMV` | `WebM` | FFmpeg | `libvpx-vp9` + `libopus`, even dims | `ffprobe` container + video stream + duration ±1% |
| `MP4`, `MOV`, `MKV`, `AVI`, `WMV`, `WebM` | `GIF` | FFmpeg | 2-pass `palettegen` + `paletteuse`, capped fps/width | Magic bytes (`GIF89a`/`GIF87a`), non-zero |
| `MP4`, `MOV`, `MKV`, `AVI`, `WMV`, `WebM` | `MP3`, `M4A`, `WAV`, `FLAC` | FFmpeg | Require audio stream (`-vn`); fail fast if silent video | `ffprobe` audio stream + duration ±1% |

## Audio

| Source Formats | Target Formats | Engine | Critical Rules | Verification Gate |
|---|---|---|---|---|
| `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF` | `MP3` | FFmpeg (`libmp3lame`) | VBR/CBR 192k default | `ffprobe` audio stream + duration ±1% |
| `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF` | `M4A` | FFmpeg (`aac`) | `192k`, `+faststart` | `ffprobe` audio stream + duration ±1% |
| `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF` | `WAV` | FFmpeg (`pcm_s16le`) | Lossless PCM | `ffprobe` audio stream + duration ±1% |
| `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF` | `FLAC` | FFmpeg (`flac`) | Lossless compressed | `ffprobe` audio stream + duration ±1% |
| `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF` | `OGG` | FFmpeg (`libvorbis`) | Quality 5 default | `ffprobe` audio stream + duration ±1% |
| `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF` | `Opus` | FFmpeg (`libopus`) | 128k default | `ffprobe` audio stream + duration ±1% |
| `MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `Opus`, `AIFF` | `AIFF` | FFmpeg (`pcm_s16be`) | Lossless big-endian PCM | `ffprobe` audio stream + duration ±1% |

## Subtitles

| Source Formats | Target Formats | Engine | Critical Rules | Verification Gate |
|---|---|---|---|---|
| `SRT` | `VTT` | Pure Rust | Strict UTF-8, preserve cue ordering, convert `,` → `.` timestamps | Re-parse output with `WEBVTT` header + monotonic cues |
| `VTT` | `SRT` | Pure Rust | Strict UTF-8, strip header/notes, convert `.` → `,` timestamps | Re-parse output with sequential indices + monotonic cues |

## Archives

| Source Formats | Target Formats | Engine | Critical Rules | Verification Gate |
|---|---|---|---|---|
| `ZIP` | `TAR`, `TAR.GZ` | Pure Rust | Reject path traversal (`..` / absolute paths) | Re-read archive headers & count entries |
| `TAR`, `TAR.GZ` | `ZIP` | Pure Rust | Reject path traversal (`..` / absolute paths) | Re-read ZIP central directory & count entries |
