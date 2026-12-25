use core_engine::matrix::{ConversionPlan, QualityPreset};
use core_engine::{ConversionError, Family, Format};
use serde::Deserialize;
use std::io::{BufRead, BufReader};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};

/// Resolve a CLI binary across Homebrew prefixes and PATH so Peel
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

/// Shared registry of active child process group IDs for instant `killpg` cancellation / shutdown.
#[derive(Clone, Default)]
pub struct ProcessRegistry {
    pgids: Arc<Mutex<Vec<u32>>>,
}

impl ProcessRegistry {
    pub fn register(&self, pgid: u32) {
        if let Ok(mut list) = self.pgids.lock() {
            list.push(pgid);
        }
    }

    pub fn unregister(&self, pgid: u32) {
        if let Ok(mut list) = self.pgids.lock() {
            list.retain(|&p| p != pgid);
        }
    }

    pub fn kill_all(&self) {
        let snapshot: Vec<u32> = self
            .pgids
            .lock()
            .map(|mut v| std::mem::take(&mut *v))
            .unwrap_or_default();
        for pgid in snapshot {
            kill_process_group(pgid);
        }
    }
}

pub fn kill_process_group(pgid: u32) {
    let target = format!("-{pgid}");
    let _ = Command::new("/bin/kill").arg("-TERM").arg(&target).status();
    std::thread::sleep(std::time::Duration::from_millis(250));
    let _ = Command::new("/bin/kill").arg("-KILL").arg(&target).status();
}

#[derive(Debug, Clone)]
pub struct ProgressEvent {
    pub percent: f32,
    pub speed: Option<String>,
    pub eta_secs: Option<f64>,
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
    color_transfer: Option<String>,
    disposition: Option<FfprobeDisposition>,
}

#[derive(Debug, Deserialize)]
struct FfprobeDisposition {
    attached_pic: Option<u8>,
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
    pub is_hdr: bool,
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
    // Exclude embedded album art (`attached_pic == 1`) so MP3s stay pure audio!
    let video = streams.iter().find(|s| {
        s.codec_type.as_deref() == Some("video")
            && s.disposition.as_ref().and_then(|d| d.attached_pic).unwrap_or(0) == 0
    });
    let audio = streams.iter().find(|s| s.codec_type.as_deref() == Some("audio"));
    let is_hdr = video
        .and_then(|v| v.color_transfer.as_deref())
        .is_some_and(|t| matches!(t, "smpte2084" | "arib-std-b67"));
    let duration_secs = parsed
        .format
        .and_then(|f| f.duration)
        .and_then(|d| d.parse::<f64>().ok());

    Ok(MediaInfo {
        has_video: video.is_some(),
        has_audio: audio.is_some(),
        video_codec: video.and_then(|s| s.codec_name.clone()),
        audio_codec: audio.and_then(|s| s.codec_name.clone()),
        is_hdr,
        duration_secs,
    })
}

pub fn convert(plan: &ConversionPlan, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    convert_with_progress(plan, src, dst, None, |_| {})
}

pub fn convert_with_progress<F>(
    plan: &ConversionPlan,
    src: &Path,
    dst: &Path,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    if plan.from.family() == Family::Image && plan.to == Format::Webp {
        return convert_image_to_webp(plan, src, dst);
    }

    let src_info = probe_media(src)?;
    if plan.requires_audio_stream && !src_info.has_audio {
        return Err(ConversionError::MissingAudioStream { to: plan.to });
    }

    let mut cmd = Command::new(find_bin("ffmpeg"));
    cmd.arg("-y")
        .arg("-nostdin")
        .arg("-hide_banner")
        .arg("-loglevel")
        .arg("error")
        .arg("-progress")
        .arg("pipe:1")
        .arg("-nostats")
        .arg("-i")
        .arg(src);

    let can_remux = plan.allow_remux
        && !src_info.is_hdr
        && matches!(src_info.video_codec.as_deref(), Some("h264" | "hevc"))
        && (!src_info.has_audio || matches!(src_info.audio_codec.as_deref(), Some("aac")));

    let (crf_h264, crf_vp9, audio_bitrate) = match plan.preset {
        QualityPreset::Max => ("16", "24", "256k"),
        QualityPreset::Balanced => ("20", "30", "192k"),
        QualityPreset::Compact => ("26", "36", "128k"),
    };

    if can_remux {
        cmd.arg("-map").arg("0:v:0");
        if src_info.has_audio {
            cmd.arg("-map").arg("0:a:0?");
        }
        cmd.arg("-c").arg("copy");
        if matches!(plan.to, Format::Mp4 | Format::Mov) {
            cmd.arg("-movflags").arg("+faststart");
        }
    } else {
        match plan.to {
            Format::Mp4 | Format::Mov | Format::M4v => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                let vf = if src_info.is_hdr {
                    "scale=trunc(iw/2)*2:trunc(ih/2)*2,colorspace=all=bt709:iall=bt2020:fast=1"
                } else {
                    "scale=trunc(iw/2)*2:trunc(ih/2)*2"
                };
                cmd.arg("-vf")
                    .arg(vf)
                    .arg("-c:v")
                    .arg("libx264")
                    .arg("-pix_fmt")
                    .arg("yuv420p")
                    .arg("-preset")
                    .arg("medium")
                    .arg("-crf")
                    .arg(crf_h264)
                    .arg("-movflags")
                    .arg("+faststart");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("aac").arg("-b:a").arg(audio_bitrate);
                }
            }
            Format::Flv => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                cmd.arg("-vf").arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v").arg("flv1")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libmp3lame").arg("-ar").arg("44100").arg("-b:a").arg("128k");
                }
            }
            Format::Ts => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                cmd.arg("-vf").arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v").arg("libx264")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-crf").arg(crf_h264);
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("aac").arg("-b:a").arg(audio_bitrate);
                }
            }
            Format::ThreeGp => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                cmd.arg("-vf").arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v").arg("libx264")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-crf").arg(crf_h264);
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("aac").arg("-ar").arg("44100").arg("-b:a").arg("96k");
                }
            }
            Format::Mkv => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                cmd.arg("-vf")
                    .arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v")
                    .arg("libx264")
                    .arg("-pix_fmt")
                    .arg("yuv420p")
                    .arg("-crf")
                    .arg(crf_h264);
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("aac").arg("-b:a").arg(audio_bitrate);
                }
            }
            Format::Webm => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                cmd.arg("-vf")
                    .arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
                    .arg("-c:v")
                    .arg("libvpx-vp9")
                    .arg("-crf")
                    .arg(crf_vp9)
                    .arg("-b:v")
                    .arg("0");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libopus").arg("-b:a").arg("128k");
                }
            }
            Format::Avi => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                cmd.arg("-c:v").arg("mpeg4").arg("-pix_fmt").arg("yuv420p").arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libmp3lame").arg("-b:a").arg(audio_bitrate);
                }
            }
            Format::Wmv => {
                cmd.arg("-map").arg("0:v:0");
                if src_info.has_audio {
                    cmd.arg("-map").arg("0:a:0?");
                }
                cmd.arg("-c:v").arg("wmv2").arg("-pix_fmt").arg("yuv420p").arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("wmav2").arg("-b:a").arg(audio_bitrate);
                }
            }
            Format::Gif => {
                cmd.arg("-map").arg("0:v:0").arg("-vf").arg(
                    "fps=12,scale=trunc(min(640\\,iw)/2)*2:-2:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
                );
            }
            Format::Mp3 => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("libmp3lame").arg("-b:a").arg(audio_bitrate);
            }
            Format::M4a => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("aac").arg("-b:a").arg(audio_bitrate).arg("-movflags").arg("+faststart");
            }
            Format::Wav => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("pcm_s16le");
            }
            Format::Flac => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("flac");
            }
            Format::Ogg => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("libvorbis").arg("-q:a").arg("5");
            }
            Format::Opus => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("libopus").arg("-b:a").arg("128k");
            }
            Format::Aiff => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("pcm_s16be");
            }
            Format::Aac => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("aac").arg("-b:a").arg(audio_bitrate);
            }
            Format::Wma => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("wmav2").arg("-b:a").arg(audio_bitrate);
            }
            other => {
                return Err(ConversionError::EngineFailed {
                    engine: "ffmpeg",
                    detail: format!("unhandled ffmpeg target: {other:?}"),
                });
            }
        }
    }

    cmd.arg(dst)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .process_group(0);

    let mut child = cmd.spawn().map_err(|e| ConversionError::EngineFailed {
        engine: "ffmpeg",
        detail: format!("failed to launch ffmpeg: {e}"),
    })?;
    let pgid = child.id();
    if let Some(reg) = registry {
        reg.register(pgid);
    }

    // Drain stderr on a background thread so a noisy FFmpeg run can never deadlock pipe buffers
    let stderr_handle = child.stderr.take().map(|err_pipe| {
        std::thread::spawn(move || {
            let mut buf = String::new();
            let mut reader = BufReader::new(err_pipe);
            let _ = std::io::Read::read_to_string(&mut reader, &mut buf);
            buf
        })
    });

    let stdout = child.stdout.take();
    let total_us = src_info.duration_secs.unwrap_or(0.0) * 1_000_000.0;
    if let Some(out_stream) = stdout {
        let reader = BufReader::new(out_stream);
        let mut cur_speed: Option<String> = None;
        let mut cur_us: f64 = 0.0;
        for line in reader.lines().map_while(Result::ok) {
            if let Some(val) = line.strip_prefix("out_time_us=") {
                if let Ok(us) = val.trim().parse::<f64>() {
                    cur_us = us;
                }
            } else if let Some(val) = line.strip_prefix("speed=") {
                let s = val.trim();
                if s != "N/A" {
                    cur_speed = Some(s.to_string());
                }
            } else if line.starts_with("progress=") && total_us > 0.0 {
                let pct = ((cur_us / total_us) * 100.0).clamp(0.0, 99.5) as f32;
                let eta_secs = cur_speed
                    .as_deref()
                    .and_then(|s| s.trim_end_matches('x').parse::<f64>().ok())
                    .filter(|&sp| sp > 0.05)
                    .map(|sp| ((total_us - cur_us).max(0.0) / 1_000_000.0) / sp);
                on_progress(ProgressEvent {
                    percent: pct,
                    speed: cur_speed.clone(),
                    eta_secs,
                });
            }
        }
    }

    let exit = child.wait().map_err(|e| ConversionError::EngineFailed {
        engine: "ffmpeg",
        detail: e.to_string(),
    })?;
    let stderr = stderr_handle
        .and_then(|h| h.join().ok())
        .unwrap_or_default()
        .trim()
        .to_string();
    if let Some(reg) = registry {
        reg.unregister(pgid);
    }

    if !exit.success() {
        return Err(ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: if stderr.is_empty() {
                "cancelled or exited non-zero".to_string()
            } else {
                stderr
            },
        });
    }

    // Strict FFprobe post-conversion verification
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

fn convert_image_to_webp(plan: &ConversionPlan, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let quality = match plan.preset {
        QualityPreset::Max => "95",
        QualityPreset::Balanced => "85",
        QualityPreset::Compact => "68",
    };

    // Stage through PNG for non-native cwebp inputs AND JPEGs/HEICs so EXIF orientation is baked!
    let needs_png_stage = !matches!(plan.from, Format::Png | Format::Webp);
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
                detail: format!("failed to stage orientation-baked PNG for cwebp: {e}"),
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
        .arg(quality)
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
