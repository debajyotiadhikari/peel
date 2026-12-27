use core_engine::matrix::{ConversionPlan, QualityPreset};
use core_engine::{ConversionError, Family, Format};
use serde::{Deserialize, Serialize};
use std::io::{BufRead, BufReader};
#[cfg(unix)]
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use uuid::Uuid;

fn bin_filename(name: &str) -> String {
    if cfg!(windows) && !name.ends_with(".exe") {
        format!("{name}.exe")
    } else {
        name.to_string()
    }
}

fn bin_is_runnable(path: &Path) -> bool {
    if !path.is_file() {
        return false;
    }
    Command::new(path)
        .arg("-version")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok()
}

/// Resolve a CLI binary across bundled app resources first (self-contained DMG / Windows setup),
/// verifying it can actually execute (so older macOS versions automatically fall back to system
/// Homebrew binaries if bundled dylibs require a newer OS), then standard prefixes and PATH.
pub fn find_bin(name: &str) -> PathBuf {
    let fname = bin_filename(name);
    if let Ok(exe) = std::env::current_exe() {
        if let Some(exe_dir) = exe.parent() {
            let candidates = [
                exe_dir.join("../Resources/vendor/bin").join(&fname),
                exe_dir.join("vendor/bin").join(&fname),
                exe_dir.join(&fname),
            ];
            for bundled in candidates {
                if bundled.is_file() && bin_is_runnable(&bundled) {
                    return bundled;
                }
            }
        }
    }
    #[cfg(unix)]
    for prefix in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
        let candidate = Path::new(prefix).join(&fname);
        if candidate.is_file() {
            return candidate;
        }
    }
    PathBuf::from(fname)
}

/// Prevent filenames starting with `-` from being parsed as CLI flags.
pub fn safe_path_arg(path: &Path) -> PathBuf {
    let s = path.to_string_lossy();
    if path.is_relative() && s.starts_with('-') {
        PathBuf::from(format!("./{s}"))
    } else {
        path.to_path_buf()
    }
}

/// Check which encoders the installed FFmpeg actually supports.
#[derive(Debug, Clone, Serialize)]
pub struct EncoderCapabilities {
    pub libx264: bool,
    pub libx265: bool,
    pub libsvtav1: bool,
    pub libvpx_vp9: bool,
    pub prores_ks: bool,
    pub libopus: bool,
    pub libvorbis: bool,
    pub alac: bool,
}

pub fn probe_capabilities() -> EncoderCapabilities {
    let out = Command::new(find_bin("ffmpeg"))
        .arg("-hide_banner")
        .arg("-encoders")
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_string())
        .unwrap_or_default();

    let has = |enc: &str| {
        out.lines().any(|line| {
            line.split_whitespace().nth(1) == Some(enc)
        })
    };

    EncoderCapabilities {
        libx264: has("libx264"),
        libx265: has("libx265"),
        libsvtav1: has("libsvtav1"),
        libvpx_vp9: has("libvpx-vp9"),
        prores_ks: has("prores_ks"),
        libopus: has("libopus"),
        libvorbis: has("libvorbis"),
        alac: has("alac"),
    }
}

/// Shared registry of active child process groups + cancel flag for instant Esc/Shut Down.
#[derive(Clone, Default)]
pub struct ProcessRegistry {
    pgids: Arc<Mutex<Vec<u32>>>,
    cancelled: Arc<AtomicBool>,
}

impl ProcessRegistry {
    pub fn reset_cancel(&self) {
        self.cancelled.store(false, Ordering::SeqCst);
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::SeqCst)
    }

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
        self.cancelled.store(true, Ordering::SeqCst);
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

fn kill_process_group(pgid: u32) {
    #[cfg(unix)]
    {
        let target = format!("-{pgid}");
        let _ = Command::new("/bin/kill").arg("-TERM").arg(&target).status();
        std::thread::sleep(std::time::Duration::from_millis(180));
        let _ = Command::new("/bin/kill").arg("-KILL").arg(&target).status();
    }
    #[cfg(windows)]
    {
        let pid = pgid.to_string();
        let _ = Command::new("taskkill")
            .args(["/T", "/F", "/PID", &pid])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

struct TempPathGuard(PathBuf);
impl Drop for TempPathGuard {
    fn drop(&mut self) {
        if self.0.is_dir() {
            let _ = std::fs::remove_dir_all(&self.0);
        } else if self.0.exists() {
            let _ = std::fs::remove_file(&self.0);
        }
    }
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
    codec_tag_string: Option<String>,
    color_transfer: Option<String>,
    width: Option<u32>,
    height: Option<u32>,
    avg_frame_rate: Option<String>,
    channels: Option<u32>,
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

#[derive(Debug, Clone, Serialize)]
pub struct MediaInfo {
    pub has_video: bool,
    pub has_audio: bool,
    pub video_codec: Option<String>,
    pub video_tag: Option<String>,
    pub audio_codec: Option<String>,
    pub audio_channels: u32,
    pub width: u32,
    pub height: u32,
    pub fps: f64,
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
        .arg(safe_path_arg(path))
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
    let video = streams.iter().find(|s| {
        s.codec_type.as_deref() == Some("video")
            && s.disposition.as_ref().and_then(|d| d.attached_pic).unwrap_or(0) == 0
    });
    let audio = streams.iter().find(|s| s.codec_type.as_deref() == Some("audio"));
    let fps = video
        .and_then(|v| v.avg_frame_rate.as_deref())
        .and_then(parse_ratio)
        .unwrap_or(30.0);
    let is_hdr = video
        .and_then(|v| v.color_transfer.as_deref())
        .is_some_and(|t| matches!(t, "smpte2084" | "arib-std-b67"));
    let duration_secs = parsed
        .format
        .and_then(|f| f.duration)
        .and_then(|d| d.parse::<f64>().ok())
        .filter(|&d| d > 0.0 && d.is_finite());

    Ok(MediaInfo {
        has_video: video.is_some(),
        has_audio: audio.is_some(),
        video_codec: video.and_then(|s| s.codec_name.clone()),
        video_tag: video.and_then(|s| s.codec_tag_string.clone()),
        audio_codec: audio.and_then(|s| s.codec_name.clone()),
        audio_channels: audio.and_then(|s| s.channels).unwrap_or(0),
        width: video.and_then(|s| s.width).unwrap_or(0),
        height: video.and_then(|s| s.height).unwrap_or(0),
        fps,
        is_hdr,
        duration_secs,
    })
}

fn parse_ratio(s: &str) -> Option<f64> {
    let (num, den) = s.split_once('/')?;
    let n: f64 = num.parse().ok()?;
    let d: f64 = den.parse().ok()?;
    if d <= 0.0 || n <= 0.0 {
        return None;
    }
    Some(n / d)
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
    if registry.is_some_and(|r| r.is_cancelled()) {
        return Err(ConversionError::EngineFailed { engine: "ffmpeg", detail: "cancelled".into() });
    }

    if plan.from.family() == Family::Image && plan.to == Format::Webp {
        return convert_image_to_webp(plan, src, dst, registry);
    }

    let src_info = probe_media(src)?;
    if plan.requires_audio_stream && !src_info.has_audio {
        return Err(ConversionError::MissingAudioStream { to: plan.to });
    }

    let mut cmd = base_ffmpeg_cmd(src);
    let can_remux = plan.allow_remux
        && !src_info.is_hdr
        && matches!(src_info.video_codec.as_deref(), Some("h264" | "hevc"))
        && (!src_info.has_audio || matches!(src_info.audio_codec.as_deref(), Some("aac")));

    let (crf_h264, crf_h265, crf_av1, crf_vp9, audio_k, opus_k, ogg_q) = match plan.preset {
        QualityPreset::Max => ("16", "20", "24", "24", "256k", "192k", "7"),
        QualityPreset::Balanced => ("20", "25", "30", "30", "192k", "128k", "5"),
        QualityPreset::Compact => ("26", "30", "36", "36", "128k", "64k", "3"),
        QualityPreset::Tiny => ("31", "34", "42", "42", "96k", "32k", "1"),
    };

    if can_remux {
        if plan.to == Format::Mkv {
            cmd.arg("-map").arg("0");
        } else {
            add_primary_maps(&mut cmd, src_info.has_audio);
        }
        cmd.arg("-c").arg("copy");
        if src_info.video_codec.as_deref() == Some("hevc") && matches!(plan.to, Format::Mp4 | Format::Mov) {
            cmd.arg("-tag:v").arg("hvc1");
        }
        if matches!(plan.to, Format::Mp4 | Format::Mov) {
            cmd.arg("-movflags").arg("+faststart");
        }
    } else {
        let vf_even = "scale=trunc(iw/2)*2:trunc(ih/2)*2";
        let vf_hdr = "scale=trunc(iw/2)*2:trunc(ih/2)*2,colorspace=all=bt709:iall=bt2020:fast=1";
        let vf = if src_info.is_hdr { vf_hdr } else { vf_even };

        match plan.to {
            Format::H265 => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf)
                    .arg("-c:v").arg("libx265")
                    .arg("-tag:v").arg("hvc1")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-preset").arg("medium")
                    .arg("-crf").arg(crf_h265)
                    .arg("-movflags").arg("+faststart");
                add_aac_if(&mut cmd, src_info.has_audio, audio_k);
            }
            Format::Av1 => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf)
                    .arg("-c:v").arg("libsvtav1")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-preset").arg("6")
                    .arg("-crf").arg(crf_av1)
                    .arg("-movflags").arg("+faststart");
                add_aac_if(&mut cmd, src_info.has_audio, audio_k);
            }
            Format::Prores => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf_even)
                    .arg("-c:v").arg("prores_ks")
                    .arg("-profile:v").arg("2")
                    .arg("-pix_fmt").arg("yuv422p10le");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("pcm_s16le");
                }
            }
            Format::Mp4 | Format::Mov | Format::M4v => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf)
                    .arg("-c:v").arg("libx264")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-preset").arg("medium")
                    .arg("-crf").arg(crf_h264)
                    .arg("-movflags").arg("+faststart");
                add_aac_if(&mut cmd, src_info.has_audio, audio_k);
            }
            Format::Mkv => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf)
                    .arg("-c:v").arg("libx264")
                    .arg("-pix_fmt").arg("yuv420p")
                    .arg("-crf").arg(crf_h264);
                add_aac_if(&mut cmd, src_info.has_audio, audio_k);
            }
            Format::Webm => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf)
                    .arg("-c:v").arg("libvpx-vp9")
                    .arg("-crf").arg(crf_vp9)
                    .arg("-b:v").arg("0");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libopus").arg("-b:a").arg(opus_k);
                }
            }
            Format::Avi => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf_even).arg("-c:v").arg("mpeg4").arg("-pix_fmt").arg("yuv420p").arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libmp3lame").arg("-b:a").arg(audio_k);
                }
            }
            Format::Wmv => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf_even).arg("-c:v").arg("wmv2").arg("-pix_fmt").arg("yuv420p").arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("wmav2").arg("-b:a").arg(audio_k);
                }
            }
            Format::Flv => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf_even).arg("-c:v").arg("flv1").arg("-pix_fmt").arg("yuv420p").arg("-q:v").arg("4");
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("libmp3lame").arg("-ar").arg("44100").arg("-b:a").arg(audio_k);
                }
            }
            Format::Ts => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf).arg("-c:v").arg("libx264").arg("-pix_fmt").arg("yuv420p").arg("-crf").arg(crf_h264);
                add_aac_if(&mut cmd, src_info.has_audio, audio_k);
            }
            Format::ThreeGp => {
                add_primary_maps(&mut cmd, src_info.has_audio);
                cmd.arg("-vf").arg(vf).arg("-c:v").arg("libx264").arg("-pix_fmt").arg("yuv420p").arg("-crf").arg(crf_h264);
                if src_info.has_audio {
                    cmd.arg("-c:a").arg("aac").arg("-ar").arg("44100").arg("-b:a").arg("96k");
                }
            }
            Format::Gif => {
                cmd.arg("-map").arg("0:v:0").arg("-vf").arg(
                    "fps=12,scale=trunc(min(640\\,iw)/2)*2:-2:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
                );
            }
            Format::Mp3 => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("libmp3lame").arg("-b:a").arg(audio_k);
            }
            Format::M4a => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("aac").arg("-b:a").arg(audio_k).arg("-movflags").arg("+faststart");
            }
            Format::Alac => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("alac").arg("-movflags").arg("+faststart");
            }
            Format::Wav => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("pcm_s16le");
            }
            Format::Flac => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("flac");
            }
            Format::Ogg => {
                // Homebrew FFmpeg 9.1 omits libvorbis; fall back to built-in vorbis (stereo required!)
                let caps = probe_capabilities();
                cmd.arg("-map").arg("0:a:0").arg("-vn");
                if caps.libvorbis {
                    cmd.arg("-c:a").arg("libvorbis").arg("-q:a").arg(ogg_q);
                } else {
                    cmd.arg("-c:a").arg("vorbis").arg("-strict").arg("-2").arg("-ac").arg("2").arg("-q:a").arg(ogg_q);
                }
            }
            Format::Opus => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("libopus").arg("-b:a").arg(opus_k);
            }
            Format::Aiff => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("pcm_s16be");
            }
            Format::Aac => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("aac").arg("-b:a").arg(audio_k);
            }
            Format::Wma => {
                cmd.arg("-map").arg("0:a:0").arg("-vn").arg("-c:a").arg("wmav2").arg("-b:a").arg(audio_k);
            }
            other => {
                return Err(ConversionError::EngineFailed {
                    engine: "ffmpeg",
                    detail: format!("unhandled ffmpeg target: {other:?}"),
                });
            }
        }
    }

    cmd.arg(safe_path_arg(dst));
    run_ffmpeg_spawn(cmd, src_info.duration_secs.unwrap_or(0.0), registry, &mut on_progress)?;
    verify_media_output(&src_info, dst, plan.to)
}

/// 2-pass target-size video compression with private passlog cleanup,
/// overshoot retry, and codec/duration verification.
pub fn shrink_video_to_target<F>(
    src: &Path,
    dst: &Path,
    target_bytes: u64,
    codec: Format,
    max_height: Option<u32>,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    let src_info = probe_media(src)?;
    let duration = src_info.duration_secs.ok_or_else(|| ConversionError::EngineFailed {
        engine: "ffmpeg",
        detail: "cannot calculate target bitrate without valid video duration".into(),
    })?;

    let pass_dir = std::env::temp_dir().join(format!("peel-pass-{}", Uuid::new_v4()));
    std::fs::create_dir_all(&pass_dir)?;
    let _pass_guard = TempPathGuard(pass_dir.clone());
    let pass_prefix = pass_dir.join("stats");

    let attempt_target = |goal_bytes: u64, prog_base: f32, prog_span: f32, cb: &mut F| -> Result<(), ConversionError> {
        let overhead = if duration < 10.0 || codec == Format::Ts { 0.88 } else { 0.94 };
        let total_kbps = ((goal_bytes as f64 * 8.0) / (duration * 1000.0)) * overhead;
        let audio_kbps = if src_info.has_audio {
            (total_kbps * 0.14).clamp(48.0, 128.0)
        } else {
            0.0
        };
        let video_kbps = (total_kbps - audio_kbps).max(120.0);

        let vf = match max_height {
            Some(h) => format!("scale=-2:trunc(min(ih\\,{h})/2)*2"),
            None => "scale=trunc(iw/2)*2:trunc(ih/2)*2".to_string(),
        };

        let (vcodec, extra_tag, supports_two_pass) = match codec {
            Format::H265 => ("libx265", Some("hvc1"), true),
            Format::Av1 => ("libsvtav1", None, false),
            Format::Webm => ("libvpx-vp9", None, true),
            _ => ("libx264", None, true),
        };

        if supports_two_pass {
            // Pass 1
            if registry.is_some_and(|r| r.is_cancelled()) {
                return Err(ConversionError::EngineFailed { engine: "ffmpeg", detail: "cancelled".into() });
            }
            let mut p1 = base_ffmpeg_cmd(src);
            p1.arg("-map").arg("0:v:0")
                .arg("-vf").arg(&vf)
                .arg("-c:v").arg(vcodec)
                .arg("-b:v").arg(format!("{}k", video_kbps.round() as u64))
                .arg("-pix_fmt").arg("yuv420p")
                .arg("-pass").arg("1")
                .arg("-passlogfile").arg(&pass_prefix)
                .arg("-an")
                .arg("-f").arg("null")
                .arg("/dev/null");
            run_ffmpeg_spawn(p1, duration, registry, &mut |ev| {
                cb(ProgressEvent {
                    percent: prog_base + (ev.percent / 100.0) * (prog_span * 0.45),
                    speed: ev.speed,
                    eta_secs: ev.eta_secs,
                });
            })?;
        }

        // Final encode pass (Pass 2 for 2-pass codecs, single ABR pass for SVT-AV1)
        if registry.is_some_and(|r| r.is_cancelled()) {
            return Err(ConversionError::EngineFailed { engine: "ffmpeg", detail: "cancelled".into() });
        }
        let mut p2 = base_ffmpeg_cmd(src);
        add_primary_maps(&mut p2, src_info.has_audio);
        p2.arg("-vf").arg(&vf)
            .arg("-c:v").arg(vcodec)
            .arg("-b:v").arg(format!("{}k", video_kbps.round() as u64))
            .arg("-pix_fmt").arg("yuv420p");
        if supports_two_pass {
            p2.arg("-pass").arg("2").arg("-passlogfile").arg(&pass_prefix);
        } else {
            p2.arg("-preset").arg("6");
        }
        if let Some(tag) = extra_tag {
            p2.arg("-tag:v").arg(tag);
        }
        if codec != Format::Webm {
            p2.arg("-movflags").arg("+faststart");
        }
        if src_info.has_audio {
            if codec == Format::Webm {
                p2.arg("-c:a").arg("libopus").arg("-b:a").arg(format!("{}k", audio_kbps.round() as u64));
            } else {
                p2.arg("-c:a").arg("aac").arg("-b:a").arg(format!("{}k", audio_kbps.round() as u64));
            }
        }
        p2.arg(safe_path_arg(dst));
        let p2_offset = if supports_two_pass { prog_span * 0.45 } else { 0.0 };
        let p2_weight = if supports_two_pass { prog_span * 0.55 } else { prog_span };
        run_ffmpeg_spawn(p2, duration, registry, &mut |ev| {
            cb(ProgressEvent {
                percent: prog_base + p2_offset + (ev.percent / 100.0) * p2_weight,
                speed: ev.speed,
                eta_secs: ev.eta_secs,
            });
        })
    };

    attempt_target(target_bytes, 0.0, 90.0, &mut on_progress)?;

    // Single corrective retry if output overshot target by >5%
    if let Ok(meta) = std::fs::metadata(dst) {
        if meta.len() > (target_bytes as f64 * 1.05) as u64 {
            let tighter = (target_bytes as f64 * 0.86) as u64;
            let _ = attempt_target(tighter, 50.0, 49.0, &mut on_progress);
        }
    }

    verify_media_output(&src_info, dst, codec)
}

/// Lossless audio removal (stream-copies video track with zero re-encoding).
pub fn mute_video<F>(
    src: &Path,
    dst: &Path,
    target_format: Format,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    let src_info = probe_media(src)?;
    if !src_info.has_video {
        return Err(ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: "input file contains no video stream".into(),
        });
    }
    let mut cmd = base_ffmpeg_cmd(src);
    cmd.arg("-map").arg("0:v:0")
        .arg("-c:v").arg("copy")
        .arg("-an");
    if matches!(target_format, Format::Mp4 | Format::Mov | Format::M4v | Format::H265 | Format::Av1) {
        cmd.arg("-movflags").arg("+faststart");
    }
    cmd.arg(safe_path_arg(dst));
    run_ffmpeg_spawn(cmd, src_info.duration_secs.unwrap_or(0.0), registry, &mut on_progress)?;
    verify_media_output(&src_info, dst, target_format)
}

/// Fast lossless trim between `start_secs` and optional `end_secs`,
/// falling back cleanly to frame-accurate re-encode if stream copy drops the video track
/// (e.g. short clips with a single keyframe).
pub fn trim_media<F>(
    src: &Path,
    dst: &Path,
    start_secs: f64,
    end_secs: Option<f64>,
    target_format: Format,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    let src_info = probe_media(src)?;
    let start = start_secs.max(0.0);
    if let Some(end) = end_secs {
        if end <= start {
            return Err(ConversionError::EngineFailed {
                engine: "ffmpeg",
                detail: "end time must be greater than start time".into(),
            });
        }
    }
    let dur = end_secs.map(|e| e - start).unwrap_or_else(|| (src_info.duration_secs.unwrap_or(0.0) - start).max(0.0));

    let mut expected_info = src_info.clone();
    expected_info.duration_secs = if dur > 0.0 { Some(dur) } else { src_info.duration_secs };

    // Attempt 1: Fast lossless stream copy
    let mut cmd = base_ffmpeg_cmd(src);
    cmd.arg("-ss").arg(format!("{start:.3}"));
    if let Some(end) = end_secs {
        cmd.arg("-to").arg(format!("{end:.3}"));
    }
    cmd.arg("-c").arg("copy");
    if matches!(target_format, Format::Mp4 | Format::Mov | Format::M4v | Format::H265 | Format::Av1) {
        cmd.arg("-movflags").arg("+faststart");
    }
    cmd.arg(safe_path_arg(dst));
    if run_ffmpeg_spawn(cmd, dur, registry, &mut on_progress).is_ok()
        && verify_media_output(&expected_info, dst, target_format).is_ok()
    {
        return Ok(());
    }

    // Attempt 2: Frame-accurate re-encode fallback (fixes single-keyframe / non-IDR cuts)
    let _ = std::fs::remove_file(dst);
    let mut fb = Command::new(find_bin("ffmpeg"));
    fb.arg("-y").arg("-nostdin").arg("-hide_banner").arg("-loglevel").arg("error")
        .arg("-progress").arg("pipe:1").arg("-nostats")
        .arg("-i").arg(safe_path_arg(src))
        .arg("-ss").arg(format!("{start:.3}"));
    if let Some(end) = end_secs {
        fb.arg("-t").arg(format!("{:.3}", end - start));
    }
    if src_info.has_video {
        fb.arg("-map").arg("0:v:0")
            .arg("-vf").arg("scale=trunc(iw/2)*2:trunc(ih/2)*2")
            .arg("-c:v").arg("libx264").arg("-preset").arg("fast").arg("-crf").arg("18").arg("-pix_fmt").arg("yuv420p");
    }
    if src_info.has_audio {
        fb.arg("-map").arg("0:a:0?");
        if src_info.has_video {
            fb.arg("-c:a").arg("aac").arg("-b:a").arg("160k");
        }
    }
    if matches!(target_format, Format::Mp4 | Format::Mov | Format::M4v | Format::H265 | Format::Av1) {
        fb.arg("-movflags").arg("+faststart");
    }
    fb.arg(safe_path_arg(dst));
    run_ffmpeg_spawn(fb, dur, registry, &mut on_progress)?;
    verify_media_output(&expected_info, dst, target_format)
}

/// Change video playback speed (0.25x - 4.0x) with pitch-preserving audio.
pub fn speed_video<F>(
    src: &Path,
    dst: &Path,
    speed: f64,
    target_format: Format,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    let src_info = probe_media(src)?;
    let factor = speed.clamp(0.25, 4.0);
    let mut cmd = base_ffmpeg_cmd(src);
    cmd.arg("-map").arg("0:v:0");
    cmd.arg("-vf").arg(format!("setpts={}*PTS,scale=trunc(iw/2)*2:trunc(ih/2)*2", 1.0 / factor));
    cmd.arg("-c:v").arg("libx264").arg("-preset").arg("medium").arg("-crf").arg("20").arg("-pix_fmt").arg("yuv420p");

    if src_info.has_audio {
        // Chain atempo filters cleanly for factors outside [0.5, 2.0]
        let mut rem = factor;
        let mut filters = Vec::new();
        while rem > 2.0 {
            filters.push("atempo=2.0".to_string());
            rem /= 2.0;
        }
        while rem < 0.5 {
            filters.push("atempo=0.5".to_string());
            rem /= 0.5;
        }
        filters.push(format!("atempo={rem:.4}"));
        cmd.arg("-map").arg("0:a:0").arg("-af").arg(filters.join(",")).arg("-c:a").arg("aac").arg("-b:a").arg("160k");
    }
    if matches!(target_format, Format::Mp4 | Format::Mov | Format::M4v) {
        cmd.arg("-movflags").arg("+faststart");
    }
    cmd.arg(safe_path_arg(dst));
    let expected = (src_info.duration_secs.unwrap_or(0.0) / factor).max(0.0);
    run_ffmpeg_spawn(cmd, expected, registry, &mut on_progress)?;
    let mut expected_info = src_info.clone();
    expected_info.duration_secs = if expected > 0.0 { Some(expected) } else { src_info.duration_secs };
    verify_media_output(&expected_info, dst, target_format)
}

/// Extract a full-resolution PNG video frame at `at_secs`.
pub fn snapshot_video(src: &Path, dst: &Path, at_secs: f64) -> Result<(), ConversionError> {
    let src_info = probe_media(src)?;
    if !src_info.has_video {
        return Err(ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: "input file contains no video stream".into(),
        });
    }
    let ts = at_secs.clamp(0.0, src_info.duration_secs.unwrap_or(0.0));
    let mut cmd = base_ffmpeg_cmd(src);
    cmd.arg("-ss").arg(format!("{ts:.3}"))
        .arg("-frames:v").arg("1")
        .arg(safe_path_arg(dst));
    run_ffmpeg_spawn(cmd, 0.0, None, &mut |_| {})?;
    if !dst.is_file() || std::fs::metadata(dst)?.len() == 0 {
        return Err(ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: "snapshot produced empty output".into(),
        });
    }
    Ok(())
}

/// Loudness-normalize audio to EBU R128 broadcast standard (-16 LUFS, -1.5 dBTP).
pub fn normalize_audio<F>(
    src: &Path,
    dst: &Path,
    target_format: Format,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    let src_info = probe_media(src)?;
    if !src_info.has_audio {
        return Err(ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: "input file contains no audio stream".into(),
        });
    }
    let mut cmd = base_ffmpeg_cmd(src);
    cmd.arg("-map").arg("0:a:0").arg("-vn")
        .arg("-af").arg("loudnorm=I=-16:TP=-1.5:LRA=11");
    match target_format {
        Format::Mp3 => { cmd.arg("-c:a").arg("libmp3lame").arg("-b:a").arg("192k"); }
        Format::Flac => { cmd.arg("-c:a").arg("flac"); }
        Format::Wav => { cmd.arg("-c:a").arg("pcm_s16le"); }
        Format::Alac => { cmd.arg("-c:a").arg("alac"); }
        Format::Aiff => { cmd.arg("-c:a").arg("pcm_s16be"); }
        _ => { cmd.arg("-c:a").arg("aac").arg("-b:a").arg("192k"); }
    }
    cmd.arg(safe_path_arg(dst));
    run_ffmpeg_spawn(cmd, src_info.duration_secs.unwrap_or(0.0), registry, &mut on_progress)?;
    verify_media_output(&src_info, dst, target_format)
}

/// Render an orange waveform visualizer MP4 from any audio file.
pub fn audio_visualizer<F>(
    src: &Path,
    dst: &Path,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    let src_info = probe_media(src)?;
    if !src_info.has_audio {
        return Err(ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: "input file contains no audio stream".into(),
        });
    }
    let mut cmd = base_ffmpeg_cmd(src);
    cmd.arg("-filter_complex").arg("[0:a]showwaves=s=1280x720:mode=cline:colors=#FF5E1A:rate=30,format=yuv420p[v]")
        .arg("-map").arg("[v]")
        .arg("-map").arg("0:a:0")
        .arg("-c:v").arg("libx264").arg("-preset").arg("veryfast").arg("-crf").arg("22")
        .arg("-c:a").arg("aac").arg("-b:a").arg("192k")
        .arg("-movflags").arg("+faststart")
        .arg(safe_path_arg(dst));
    run_ffmpeg_spawn(cmd, src_info.duration_secs.unwrap_or(0.0), registry, &mut on_progress)?;
    verify_media_output(&src_info, dst, Format::Mp4)
}

fn base_ffmpeg_cmd(src: &Path) -> Command {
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
        .arg(safe_path_arg(src));
    cmd
}

fn add_primary_maps(cmd: &mut Command, has_audio: bool) {
    cmd.arg("-map").arg("0:v:0");
    if has_audio {
        cmd.arg("-map").arg("0:a:0?");
    }
}

fn add_aac_if(cmd: &mut Command, has_audio: bool, bitrate: &str) {
    if has_audio {
        cmd.arg("-c:a").arg("aac").arg("-b:a").arg(bitrate);
    }
}

fn run_ffmpeg_spawn<F>(
    mut cmd: Command,
    duration_secs: f64,
    registry: Option<&ProcessRegistry>,
    on_progress: &mut F,
) -> Result<(), ConversionError>
where
    F: FnMut(ProgressEvent),
{
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(unix)]
    cmd.process_group(0);

    let mut child = cmd.spawn().map_err(|e| ConversionError::EngineFailed {
        engine: "ffmpeg",
        detail: format!("failed to launch ffmpeg: {e}"),
    })?;
    let pgid = child.id();
    if let Some(reg) = registry {
        reg.register(pgid);
    }

    let stderr_handle = child.stderr.take().map(|err_pipe| {
        std::thread::spawn(move || {
            let mut buf = String::new();
            let mut reader = BufReader::new(err_pipe);
            let _ = std::io::Read::read_to_string(&mut reader, &mut buf);
            buf
        })
    });

    let total_us = duration_secs * 1_000_000.0;
    if let Some(out_stream) = child.stdout.take() {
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
                on_progress(ProgressEvent { percent: pct, speed: cur_speed.clone(), eta_secs });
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
    Ok(())
}

fn verify_media_output(src_info: &MediaInfo, dst: &Path, target: Format) -> Result<(), ConversionError> {
    if !matches!(target.family(), Family::Video | Family::Audio) {
        return Ok(());
    }
    let dst_info = probe_media(dst)?;
    if target.family() == Family::Video && !dst_info.has_video {
        return Err(ConversionError::VerificationFailed {
            stage: "ffprobe_video_stream",
            detail: "converted video has no video stream".to_string(),
        });
    }
    if target.family() == Family::Audio && !dst_info.has_audio {
        return Err(ConversionError::VerificationFailed {
            stage: "ffprobe_audio_stream",
            detail: "converted audio has no audio stream".to_string(),
        });
    }
    if target == Format::H265 && dst_info.video_codec.as_deref() != Some("hevc") {
        return Err(ConversionError::VerificationFailed {
            stage: "hevc_codec",
            detail: format!("expected hevc stream, got {:?}", dst_info.video_codec),
        });
    }
    if target == Format::Av1 && dst_info.video_codec.as_deref() != Some("av1") {
        return Err(ConversionError::VerificationFailed {
            stage: "av1_codec",
            detail: format!("expected av1 stream, got {:?}", dst_info.video_codec),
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
    Ok(())
}

fn convert_image_to_webp(
    plan: &ConversionPlan,
    src: &Path,
    dst: &Path,
    registry: Option<&ProcessRegistry>,
) -> Result<(), ConversionError> {
    let quality = match plan.preset {
        QualityPreset::Max => "95",
        QualityPreset::Balanced => "85",
        QualityPreset::Compact => "68",
        QualityPreset::Tiny => "45",
    };

    let needs_png_stage = !matches!(plan.from, Format::Png | Format::Webp);
    let _stage_guard: Option<TempPathGuard>;
    let cwebp_input: PathBuf;

    if needs_png_stage {
        let stage_path = dst
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or_else(|| Path::new("."))
            .join(format!(".peel-tmp-stage-{}.png", Uuid::new_v4()));
        #[cfg(target_os = "macos")]
        {
            let sips = Command::new("/usr/bin/sips")
                .arg("-s").arg("format").arg("png")
                .arg(safe_path_arg(src))
                .arg("--out").arg(&stage_path)
                .output()
                .map_err(|e| ConversionError::EngineFailed {
                    engine: "macos-sips",
                    detail: format!("failed to stage PNG for cwebp: {e}"),
                })?;
            if !sips.status.success() {
                let _ = std::fs::remove_file(&stage_path);
                return Err(ConversionError::EngineFailed {
                    engine: "macos-sips",
                    detail: String::from_utf8_lossy(&sips.stderr).trim().to_string(),
                });
            }
        }
        #[cfg(not(target_os = "macos"))]
        {
            let ff = Command::new(find_bin("ffmpeg"))
                .arg("-y").arg("-nostdin").arg("-hide_banner").arg("-loglevel").arg("error")
                .arg("-i").arg(safe_path_arg(src))
                .arg(&stage_path)
                .output()
                .map_err(|e| ConversionError::EngineFailed {
                    engine: "ffmpeg",
                    detail: format!("failed to stage PNG for cwebp: {e}"),
                })?;
            if !ff.status.success() {
                let _ = std::fs::remove_file(&stage_path);
                return Err(ConversionError::EngineFailed {
                    engine: "ffmpeg",
                    detail: String::from_utf8_lossy(&ff.stderr).trim().to_string(),
                });
            }
        }
        cwebp_input = stage_path.clone();
        _stage_guard = Some(TempPathGuard(stage_path));
    } else {
        cwebp_input = src.to_path_buf();
        _stage_guard = None;
    }

    if registry.is_some_and(|r| r.is_cancelled()) {
        return Err(ConversionError::EngineFailed { engine: "cwebp", detail: "cancelled".into() });
    }

    let out = Command::new(find_bin("cwebp"))
        .arg("-quiet")
        .arg("-q").arg(quality)
        .arg(safe_path_arg(&cwebp_input))
        .arg("-o").arg(safe_path_arg(dst))
        .output()
        .map_err(|e| ConversionError::EngineFailed {
            engine: "cwebp",
            detail: format!("failed to launch cwebp: {e}"),
        })?;

    if !out.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "cwebp",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    let info = Command::new(find_bin("ffprobe"))
        .arg("-v").arg("error")
        .arg(safe_path_arg(dst))
        .output()
        .map_err(|e| ConversionError::VerificationFailed { stage: "webp_probe", detail: e.to_string() })?;
    if !info.status.success() {
        return Err(ConversionError::VerificationFailed {
            stage: "webp_probe",
            detail: String::from_utf8_lossy(&info.stderr).trim().to_string(),
        });
    }
    Ok(())
}
