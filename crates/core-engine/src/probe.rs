use crate::{ConversionError, Format};
use flate2::read::GzDecoder;
use serde::{Deserialize, Serialize};
use std::fs::File;
use std::io::Read;
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProbeInfo {
    pub format: Format,
    pub size_bytes: u64,
    pub has_alpha_hint: bool,
    pub mime: String,
}

/// Detect the real format of a file using magic bytes + lightweight header parsing.
/// Never trusts the filename extension blindly (only uses it as a disambiguator
/// for identical container families like MOV/MP4/M4A).
pub fn probe_file(path: &Path) -> Result<ProbeInfo, ConversionError> {
    if !path.exists() {
        return Err(ConversionError::NotFound(path.to_path_buf()));
    }
    let meta = std::fs::metadata(path)?;
    if meta.is_dir() {
        return Err(ConversionError::UnknownFormat(path.to_path_buf()));
    }
    if meta.len() == 0 {
        return Err(ConversionError::EmptyFile(path.to_path_buf()));
    }

    let mut file = File::open(path)?;
    let mut header = vec![0u8; 4096.min(meta.len() as usize)];
    let n = file.read(&mut header)?;
    header.truncate(n);

    let ext_hint = path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.to_ascii_lowercase())
        .unwrap_or_default();

    // 1. Check magic bytes via `infer`
    if let Some(kind) = infer::get(&header) {
        let mime = kind.mime_type().to_string();
        let format = match kind.mime_type() {
            "image/jpeg" => Some(Format::Jpg),
            "image/png" => Some(Format::Png),
            "image/heif" | "image/heif-sequence" => Some(Format::Heic),
            "image/webp" => Some(Format::Webp),
            "image/tiff" => Some(Format::Tiff),
            "image/bmp" => Some(Format::Bmp),
            "image/gif" => Some(Format::Gif),
            "application/pdf" => Some(Format::Pdf),
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" => Some(Format::Docx),
            "application/vnd.oasis.opendocument.text" => Some(Format::Odt),
            "application/rtf" | "text/rtf" => Some(Format::Rtf),
            "text/html" => Some(Format::Html),
            "application/zip" => match ext_hint.as_str() {
                "docx" => Some(Format::Docx),
                "odt" => Some(Format::Odt),
                _ => Some(Format::Zip),
            },
            "application/x-tar" => Some(Format::Tar),
            "application/gzip" => {
                if is_tar_gz(path) {
                    Some(Format::TarGz)
                } else {
                    None
                }
            }
            "video/mp4" => match ext_hint.as_str() {
                "m4a" => Some(Format::M4a),
                "m4v" => Some(Format::M4v),
                "mov" => Some(Format::Mov),
                _ => Some(Format::Mp4),
            },
            "video/quicktime" => Some(Format::Mov),
            "video/x-matroska" => Some(Format::Mkv),
            "video/x-msvideo" => Some(Format::Avi),
            "video/x-ms-wmv" => Some(Format::Wmv),
            "video/webm" => Some(Format::Webm),
            "video/x-m4v" => Some(Format::M4v),
            "video/x-flv" => Some(Format::Flv),
            "video/mp2t" => Some(Format::Ts),
            "video/3gpp" | "video/3gpp2" => Some(Format::ThreeGp),
            "audio/mpeg" => Some(Format::Mp3),
            "audio/m4a" | "audio/x-m4a" => Some(Format::M4a),
            "audio/aac" | "audio/x-aac" => Some(Format::Aac),
            "audio/wav" | "audio/x-wav" => Some(Format::Wav),
            "audio/flac" | "audio/x-flac" => Some(Format::Flac),
            "audio/ogg" => Some(Format::Ogg),
            "audio/opus" => Some(Format::Opus),
            "audio/aiff" | "audio/x-aiff" => Some(Format::Aiff),
            "audio/x-ms-wma" => Some(Format::Wma),
            _ => None,
        };

        if let Some(fmt) = format {
            return Ok(ProbeInfo {
                format: fmt,
                size_bytes: meta.len(),
                has_alpha_hint: matches!(fmt, Format::Png | Format::Webp | Format::Gif | Format::Tiff),
                mime,
            });
        }
    }

    // 2. Check ISO-BMFF `ftyp` boxes for HEIC/M4A/MOV variants
    if header.len() >= 12 && &header[4..8] == b"ftyp" {
        let brand = &header[8..12];
        if matches!(brand, b"heic" | b"heix" | b"hevc" | b"hevx" | b"mif1" | b"msf1") {
            return Ok(ProbeInfo {
                format: Format::Heic,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "image/heic".to_string(),
            });
        }
        if brand == b"M4A " {
            return Ok(ProbeInfo {
                format: Format::M4a,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "audio/mp4".to_string(),
            });
        }
        if brand == b"qt  " {
            return Ok(ProbeInfo {
                format: Format::Mov,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "video/quicktime".to_string(),
            });
        }
        if matches!(brand, b"3gp4" | b"3gp5" | b"3gp6" | b"3gp7" | b"3g2a" | b"3g2b") {
            return Ok(ProbeInfo {
                format: Format::ThreeGp,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "video/3gpp".to_string(),
            });
        }
    }

    // 2b. MPEG-TS sync byte `0x47` every 188 bytes
    if header.len() >= 377 && header[0] == 0x47 && header[188] == 0x47 && header[376] == 0x47 {
        return Ok(ProbeInfo {
            format: Format::Ts,
            size_bytes: meta.len(),
            has_alpha_hint: false,
            mime: "video/mp2t".to_string(),
        });
    }

    // 3. Check text-based subtitle & document formats (safely trim partial UTF-8 char at 4096 boundary)
    let valid_slice = match std::str::from_utf8(&header) {
        Ok(s) => s,
        Err(e) => std::str::from_utf8(&header[..e.valid_up_to()]).unwrap_or(""),
    };
    if !valid_slice.is_empty() {
        let trimmed = valid_slice.trim_start_matches('\u{feff}').trim_start();
        if trimmed.starts_with("WEBVTT") {
            return Ok(ProbeInfo {
                format: Format::Vtt,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "text/vtt".to_string(),
            });
        }
        if looks_like_srt(trimmed) {
            return Ok(ProbeInfo {
                format: Format::Srt,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "application/x-subrip".to_string(),
            });
        }
        if trimmed.starts_with("{\\rtf") {
            return Ok(ProbeInfo {
                format: Format::Rtf,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "application/rtf".to_string(),
            });
        }
        let lower = trimmed.to_ascii_lowercase();
        let html_head = lower.trim_start();
        if html_head.starts_with("<!doctype html")
            || html_head.starts_with("<html")
            || (html_head.starts_with("<!--") && html_head.contains("<html"))
        {
            return Ok(ProbeInfo {
                format: Format::Html,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "text/html".to_string(),
            });
        }
        if matches!(ext_hint.as_str(), "txt" | "text") {
            return Ok(ProbeInfo {
                format: Format::Txt,
                size_bytes: meta.len(),
                has_alpha_hint: false,
                mime: "text/plain".to_string(),
            });
        }
    }

    Err(ConversionError::UnknownFormat(path.to_path_buf()))
}

fn looks_like_srt(text: &str) -> bool {
    text.lines().any(|line| {
        let Some((l, r)) = line.split_once("-->") else { return false };
        let l = l.trim();
        let r = r.split_whitespace().next().unwrap_or("");
        is_srt_ts(l) && is_srt_ts(r)
    })
}

fn is_srt_ts(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() == 12
        && bytes[2] == b':'
        && bytes[5] == b':'
        && bytes[8] == b','
        && [0, 1, 3, 4, 6, 7, 9, 10, 11].iter().all(|&i| bytes[i].is_ascii_digit())
}

fn is_tar_gz(path: &Path) -> bool {
    let Ok(f) = File::open(path) else { return false };
    let mut gz = GzDecoder::new(f);
    let mut buf = [0u8; 512];
    let mut total = 0usize;
    while total < buf.len() {
        match gz.read(&mut buf[total..]) {
            Ok(0) => break,
            Ok(n) => total += n,
            Err(_) => return false,
        }
    }
    total >= 262 && &buf[257..262] == b"ustar"
}
