#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="${1:-tests/corpus/generated}"
mkdir -p "$OUT_DIR"

echo "Generating Peel edge-case corpus in $OUT_DIR ..."

# 1. Odd-dimension silent video (1079x721) — classic H.264 failure case
ffmpeg -y -f lavfi -i testsrc=duration=1:size=1079x721:rate=24 \
  -c:v libx264 -pix_fmt yuv420p -vf "pad=ceil(iw/2)*2:ceil(ih/2)*2" \
  "$OUT_DIR/odd_silent.mp4" >/dev/null 2>&1

# 2. Short video WITH audio track
ffmpeg -y -f lavfi -i testsrc=duration=1:size=320x240:rate=24 \
  -f lavfi -i sine=frequency=440:duration=1 \
  -c:v libx264 -pix_fmt yuv420p -c:a aac \
  "$OUT_DIR/av_sample.mp4" >/dev/null 2>&1

# 3. Transparent PNG (tests alpha flattening when converting to JPG)
ffmpeg -y -f lavfi -i color=c=0x00ff00@0.5:size=64x64 \
  -frames:v 1 -pix_fmt rgba "$OUT_DIR/alpha.png" >/dev/null 2>&1

# 4. Short WAV audio
ffmpeg -y -f lavfi -i sine=frequency=523:duration=1 \
  "$OUT_DIR/tone.wav" >/dev/null 2>&1

# 5. Subtitles (SRT + VTT)
cat > "$OUT_DIR/sample.srt" <<'EOF'
1
00:00:00,000 --> 00:00:01,500
Hello Peel

2
00:00:01,500 --> 00:00:03,000
Zero broken files.
EOF

cat > "$OUT_DIR/sample.vtt" <<'EOF'
WEBVTT

00:00:00.000 --> 00:00:01.500
Hello Peel

00:00:01.500 --> 00:00:03.000
Zero broken files.
EOF

# 6. Small ZIP archive
mkdir -p "$OUT_DIR/_zip_src"
echo "peel test payload" > "$OUT_DIR/_zip_src/hello.txt"
(cd "$OUT_DIR/_zip_src" && zip -q "../sample.zip" hello.txt)
rm -rf "$OUT_DIR/_zip_src"

# 7. Corrupt file (should always fail fast, never emit output)
printf '\x00\x01\x02corrupt-data' > "$OUT_DIR/corrupt.mp4"

echo "Corpus generated successfully."
ls -lh "$OUT_DIR"
