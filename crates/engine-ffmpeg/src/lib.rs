use core_engine::matrix::ConversionPlan;
use core_engine::{ConversionError, Family, Format};
use serde::Deserialize;
use std::path::{Path, PathBuf};
use std::process::Command;

/// Resolve a CLI binary across PATH and standard Homebrew prefixes so Peel
/// works identically from Terminal and from a Finder-launched `.app` bundle.
pub fn find_bin(name: &str) -> PathBuf {
    for prefix in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
        let candidate = Path::new(prefix).join(name);
        if candidate.is_file() {
            return candidate;
        }
    }
    PathBuf::from(name)
}

#[derive(Debug, Deserialize)]
struct FfprobeOutput {
    streams: Option<Vec<FfprobeStream>>,
    format: Option<FfprobeFormat>,
}

#[derive(Debug, Deserialize)]
struct FfprobeStream {
    codec_type: Option<String>,
    codec_name: Option<String>,
}

#[derive(Debug, Deserialize)]
struct FfprobeFormat {
    duration: Option<String>,
}

#[derive(Debug, Clone)]
pub struct MediaInfo {
    pub has_video: bool,
    pub has_audio: bool,
    pub video_codec: Option<String>,
    pub audio_codec: Option<String>,
    pub duration_secs: Option<f64>,
}

pub fn probe_media(path: &Path) -> Result<MediaInfo, ConversionError> {
    let out = Command::new(find_bin("ffprobe"))
        .arg("-v")
        .arg("error")
        .arg("-print_format")
        .arg("json")
        .arg("-show_streams")
        .arg("-show_format")
        .arg(path)
        .output()
        .map_err(|e| ConversionError::EngineFailed {
            engine: "ffprobe",
            detail: format!("failed to launch ffprobe (is ffmpeg installed?): {e}"),
        })?;

    if !out.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "ffprobe",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    let parsed: FfprobeOutput =
        serde_json::from_slice(&out.stdout).map_err(|e| ConversionError::EngineFailed {
            engine: "ffprobe",
            detail: format!("invalid ffprobe json: {e}"),
        })?;

    let streams = parsed.streams.unwrap_or_default();
    let video = streams.iter().find(|s| s.codec_type.as_deref() == Some("video"));
    let audio = streams.iter().find(|s| s.codec_type.as_deref() == Some("audio"));
    let duration_secs = parsed
        .format
        .and_then(|f| f.duration)
        .and_then(|d| d.parse::<f64>().ok());

    Ok(MediaInfo {
        has_video: video.is_some(),
        has_audio: audio.is_some(),
        video_codec: video.and_then(|s| s.codec_name.clone()),
        audio_codec: audio.and_then(|s| s.codec_name.clone()),
        duration_secs,
    })
}

pub fn convert(plan: &ConversionPlan, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    // Route Image -> WebP via libwebp CLI (`cwebp`) because Homebrew FFmpeg
    // builds often omit the `libwebp` encoder.
    if plan.from.family() == Family::Image && plan.to == Format::Webp {
        return convert_image_to_webp(plan.from, src, dst);
    }

    let src_info = probe_media(src)?;

    if plan.requires_audio_stream && !src_info.has_audio {
        return Err(ConversionError::MissingAudioStream { to: plan.to });
    }

    let mut cmd = Command::new(find_bin("ffmpeg"));
    cmd.arg("-y").arg("-hide_banner").arg("-loglevel").arg("error").arg("-i").arg(src);

    let can_remux = plan.allow_remux
        && matches!(src_info.video_codec.as_deref(), Some("h264" | "hevc"))
        && (!src_info.has_audio || matches!(src_info.audio_codec.as_deref(), Some("aac")));

    if can_remux {
        cmd.arg("-c").arg("copy");
        if matches!(plan.to, Format::Mp4 | Format::Mov) {
            cmd.arg("-movflags").arg("+faststart");
        }
    } else {
        match plan.to {
            // Image -> WebP
            Format::Webp => {
                cmd.arg("-c:v").arg("libwebp").arg("-quality").arg("85");
            }
            // Video -> MP4 / MOV / MKV / AVI / WMV / WebM
            Format::Mp4 | Format::Mov => {
                cmd.arg("-vf").arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v").arg("libx264")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-preset").arg("medium")
                    .arg("-crf").arg("20")
                    .arg("-movflags").arg("+faststart");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("aac").arg("-b:a").arg("192k");
                }
            }
            Format::Mkv => {
                cmd.arg("-vf").arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v").arg("libx264")
                    .arg("-pix_fmt").arg("yuv420p");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("aac").arg("-b:a").arg("192k");
                }
            }
            Format::Webm => {
                cmd.arg("-vf").arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v").arg("libvpx-vp9")
                    .arg("-crf").arg("30")
                    .arg("-b:v").arg("0");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libopus").arg("-b:a").arg("128k");
                }
            }
            Format::Avi => {
                cmd.arg("-c:v").arg("mpeg4").arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libmp3lame").arg("-b:a").arg("192k");
                }
            }
            Format::Wmv => {
                cmd.arg("-c:v").arg("wmv2").arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("wmav2").arg("-b:a").arg("192k");
                }
            }
            // Video -> GIF (palette-safe single filter graph)
            Format::Gif => {
                cmd.arg("-vf")
                    .arg("fps=12,scale=trunc(min(640\\,iw)/2)*2:-2:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse");
            }
            // Audio targets (also handles Video -> Audio by dropping video)
            Format::Mp3 => {
                cmd.arg("-vn").arg("-c:a").arg("libmp3lame").arg("-b:a").arg("192k");
            }
            Format::M4a => {
                cmd.arg("-vn").arg("-c:a").arg("aac").arg("-b:a").arg("192k").arg("-movflags").arg("+faststart");
            }
            Format::Wav => {
                cmd.arg("-vn").arg("-c:a").arg("pcm_s16le");
            }
            Format::Flac => {
                cmd.arg("-vn").arg("-c:a").arg("flac");
            }
            Format::Ogg => {
                cmd.arg("-vn").arg("-c:a").arg("libvorbis").arg("-q:a").arg("5");
            }
            Format::Opus => {
                cmd.arg("-vn").arg("-c:a").arg("libopus").arg("-b:a").arg("128k");
            }
            Format::Aiff => {
                cmd.arg("-vn").arg("-c:a").arg("pcm_s16be");
            }
            other => {
                return Err(ConversionError::EngineFailed {
                    engine: "ffmpeg",
                    detail: format!("unhandled ffmpeg target: {other:?}"),
                });
            }
        }
    }

    cmd.arg(dst);
    let out = cmd.output().map_err(|e| ConversionError::EngineFailed {
        engine: "ffmpeg",
        detail: format!("failed to launch ffmpeg: {e}"),
    })?;

    if !out.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    // Strict FFprobe post-conversion verification for video & audio outputs
    if matches!(plan.to.family(), Family::Video | Family::Audio) {
        let dst_info = probe_media(dst)?;
        if plan.to.family() == Family::Video && !dst_info.has_video {
            return Err(ConversionError::VerificationFailed {
                stage: "ffprobe_video_stream",
                detail: "converted video has no video stream".to_string(),
            });
        }
        if plan.to.family() == Family::Audio && !dst_info.has_audio {
            return Err(ConversionError::VerificationFailed {
                stage: "ffprobe_audio_stream",
                detail: "converted audio has no audio stream".to_string(),
            });
        }
        if let (Some(src_d), Some(dst_d)) = (src_info.duration_secs, dst_info.duration_secs) {
            if src_d > 0.5 && (src_d - dst_d).abs() > (src_d * 0.05).max(0.75) {
                return Err(ConversionError::VerificationFailed {
                    stage: "ffprobe_duration",
                    detail: format!("duration mismatch: source {src_d:.2}s vs output {dst_d:.2}s"),
                });
            }
        }
    }

    Ok(())
}

fn convert_image_to_webp(from: Format, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let needs_png_stage = !matches!(from, Format::Png | Format::Jpg | Format::Tiff | Format::Webp);
    let staged_png = if needs_png_stage {
        let mut p = dst.to_path_buf();
        p.set_extension("stage.png");
        let sips = Command::new("/usr/bin/sips")
            .arg("-s")
            .arg("format")
            .arg("png")
            .arg(src)
            .arg("--out")
            .arg(&p)
            .output()
            .map_err(|e| ConversionError::EngineFailed {
                engine: "macos-sips",
                detail: format!("failed to stage PNG for cwebp: {e}"),
            })?;
        if !sips.status.success() {
            let _ = std::fs::remove_file(&p);
            return Err(ConversionError::EngineFailed {
                engine: "macos-sips",
                detail: String::from_utf8_lossy(&sips.stderr).trim().to_string(),
            });
        }
        Some(p)
    } else {
        None
    };

    let cwebp_input = staged_png.as_deref().unwrap_or(src);
    let out = Command::new(find_bin("cwebp"))
        .arg("-quiet")
        .arg("-q")
        .arg("85")
        .arg(cwebp_input)
        .arg("-o")
        .arg(dst)
        .output();

    if let Some(ref p) = staged_png {
        let _ = std::fs::remove_file(p);
    }

    let out = out.map_err(|e| ConversionError::EngineFailed {
        engine: "cwebp",
        detail: format!("failed to launch cwebp (install via `brew install webp`): {e}"),
    })?;

    if !out.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "cwebp",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    // Verify the resulting WebP with ffprobe or dwebp
    let info = Command::new(find_bin("ffprobe"))
        .arg("-v")
        .arg("error")
        .arg(dst)
        .output()
        .map_err(|e| ConversionError::VerificationFailed {
            stage: "webp_probe",
            detail: e.to_string(),
        })?;
    if !info.status.success() {
        return Err(ConversionError::VerificationFailed {
            stage: "webp_probe",
            detail: String::from_utf8_lossy(&info.stderr).trim().to_string(),
        });
    }

    Ok(())
}
