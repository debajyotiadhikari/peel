use crate::probe::probe_file;
use crate::{ConversionError, Family, Format};
use flate2::read::GzDecoder;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;
use tar::Archive;
use zip::ZipArchive;

/// Mandatory post-conversion verification gate.
/// No temp file is ever promoted to its final destination unless this passes.
pub fn verify_output(path: &Path, expected: Format) -> Result<u64, ConversionError> {
    if !path.exists() {
        return Err(ConversionError::VerificationFailed {
            stage: "exists",
            detail: format!("output file missing: {}", path.display()),
        });
    }

    let size = std::fs::metadata(path)?.len();
    if size == 0 {
        return Err(ConversionError::VerificationFailed {
            stage: "non_empty",
            detail: "output file is 0 bytes".to_string(),
        });
    }

    // 1. Magic-byte / deep probe must match the expected target format
    let detected = probe_file(path).map_err(|e| ConversionError::VerificationFailed {
        stage: "probe",
        detail: e.to_string(),
    })?;

    if detected.format != expected {
        let compatible = matches!(
            (detected.format, expected),
            (Format::Mp4, Format::Mov)
                | (Format::Mov, Format::Mp4)
                | (Format::Mp4, Format::H265)
                | (Format::H265, Format::Mp4)
                | (Format::Mp4, Format::Av1)
                | (Format::Av1, Format::Mp4)
                | (Format::Mov, Format::Prores)
                | (Format::Prores, Format::Mov)
                | (Format::Mp4, Format::Prores)
                | (Format::Mp4, Format::M4a)
                | (Format::M4a, Format::Mp4)
                | (Format::M4a, Format::Alac)
                | (Format::Alac, Format::M4a)
                | (Format::Mp4, Format::Alac)
                | (Format::Mp4, Format::M4v)
                | (Format::M4v, Format::Mp4)
                | (Format::Mp4, Format::ThreeGp)
                | (Format::ThreeGp, Format::Mp4)
                | (Format::Webm, Format::Mkv)
                | (Format::Mkv, Format::Webm)
                | (Format::Wmv, Format::Wma)
                | (Format::Wma, Format::Wmv)
                | (Format::Zip, Format::Docx)
                | (Format::Zip, Format::Odt)
                | (Format::Docx, Format::Zip)
                | (Format::Odt, Format::Zip)
        );
        if !compatible {
            return Err(ConversionError::VerificationFailed {
                stage: "magic_bytes",
                detail: format!("expected {:?}, detected {:?}", expected, detected.format),
            });
        }
    }

    // 2. Format-family structural validation
    match expected.family() {
        Family::Document if expected == Format::Pdf => verify_pdf_tail(path)?,
        Family::Archive => verify_archive(path, expected)?,
        Family::Subtitle => verify_subtitle(path, expected)?,
        _ => {}
    }

    Ok(size)
}

fn verify_pdf_tail(path: &Path) -> Result<(), ConversionError> {
    let mut file = File::open(path)?;
    let len = file.metadata()?.len();
    let tail_len = len.min(1024) as i64;
    file.seek(SeekFrom::End(-tail_len))?;
    let mut buf = Vec::new();
    file.read_to_end(&mut buf)?;
    let tail = String::from_utf8_lossy(&buf);
    if !tail.contains("%%EOF") {
        return Err(ConversionError::VerificationFailed {
            stage: "pdf_eof",
            detail: "PDF missing %%EOF trailer marker".to_string(),
        });
    }
    Ok(())
}

const MAX_ARCHIVE_BYTES: u64 = 16 * 1024 * 1024 * 1024; // 16 GiB bomb guard

fn verify_archive(path: &Path, expected: Format) -> Result<(), ConversionError> {
    let file = File::open(path)?;
    let mut total_read = 0u64;
    match expected {
        Format::Zip => {
            let mut archive = ZipArchive::new(file).map_err(|e| ConversionError::VerificationFailed {
                stage: "zip_integrity",
                detail: e.to_string(),
            })?;
            for i in 0..archive.len() {
                let entry = archive.by_index(i).map_err(|e| ConversionError::VerificationFailed {
                    stage: "zip_entry",
                    detail: e.to_string(),
                })?;
                let remaining = MAX_ARCHIVE_BYTES.saturating_sub(total_read);
                let copied = std::io::copy(&mut entry.take(remaining + 1), &mut std::io::sink()).map_err(|err| {
                    ConversionError::VerificationFailed {
                        stage: "zip_payload",
                        detail: err.to_string(),
                    }
                })?;
                total_read += copied;
                if total_read > MAX_ARCHIVE_BYTES {
                    return Err(ConversionError::VerificationFailed {
                        stage: "archive_bomb_limit",
                        detail: "archive exceeds 16 GiB safety cap".to_string(),
                    });
                }
            }
        }
        Format::Tar => {
            let mut archive = Archive::new(file);
            for entry in archive.entries().map_err(|e| ConversionError::VerificationFailed {
                stage: "tar_integrity",
                detail: e.to_string(),
            })? {
                let e = entry.map_err(|err| ConversionError::VerificationFailed {
                    stage: "tar_entry",
                    detail: err.to_string(),
                })?;
                let remaining = MAX_ARCHIVE_BYTES.saturating_sub(total_read);
                let copied = std::io::copy(&mut e.take(remaining + 1), &mut std::io::sink()).map_err(|err| {
                    ConversionError::VerificationFailed {
                        stage: "tar_payload",
                        detail: err.to_string(),
                    }
                })?;
                total_read += copied;
                if total_read > MAX_ARCHIVE_BYTES {
                    return Err(ConversionError::VerificationFailed {
                        stage: "archive_bomb_limit",
                        detail: "archive exceeds 16 GiB safety cap".to_string(),
                    });
                }
            }
        }
        Format::TarGz => {
            let gz = GzDecoder::new(file);
            let mut archive = Archive::new(gz);
            for entry in archive.entries().map_err(|e| ConversionError::VerificationFailed {
                stage: "targz_integrity",
                detail: e.to_string(),
            })? {
                let e = entry.map_err(|err| ConversionError::VerificationFailed {
                    stage: "targz_entry",
                    detail: err.to_string(),
                })?;
                let remaining = MAX_ARCHIVE_BYTES.saturating_sub(total_read);
                let copied = std::io::copy(&mut e.take(remaining + 1), &mut std::io::sink()).map_err(|err| {
                    ConversionError::VerificationFailed {
                        stage: "targz_payload",
                        detail: err.to_string(),
                    }
                })?;
                total_read += copied;
                if total_read > MAX_ARCHIVE_BYTES {
                    return Err(ConversionError::VerificationFailed {
                        stage: "archive_bomb_limit",
                        detail: "archive exceeds 16 GiB safety cap".to_string(),
                    });
                }
            }
        }
        _ => {}
    }
    Ok(())
}

fn verify_subtitle(path: &Path, expected: Format) -> Result<(), ConversionError> {
    let text = std::fs::read_to_string(path).map_err(|e| ConversionError::VerificationFailed {
        stage: "utf8",
        detail: e.to_string(),
    })?;
    let trimmed = text.trim_start_matches('\u{feff}').replace("\r\n", "\n");
    let stripped = trimmed.trim_start();

    if expected == Format::Vtt && !stripped.starts_with("WEBVTT") {
        return Err(ConversionError::VerificationFailed {
            stage: "vtt_header",
            detail: "missing WEBVTT header".to_string(),
        });
    }

    let mut last_start_ms: Option<u64> = None;
    let mut cue_count = 0usize;

    for line in stripped.lines() {
        let Some((left, right)) = line.split_once("-->") else {
            continue;
        };
        let start_tok = left.trim();
        let end_tok = right.split_whitespace().next().unwrap_or("");
        let start_ms = parse_ts_ms(start_tok, expected == Format::Vtt).ok_or_else(|| {
            ConversionError::VerificationFailed {
                stage: "subtitle_timestamp",
                detail: format!("invalid start timestamp: '{start_tok}'"),
            }
        })?;
        let end_ms = parse_ts_ms(end_tok, expected == Format::Vtt).ok_or_else(|| {
            ConversionError::VerificationFailed {
                stage: "subtitle_timestamp",
                detail: format!("invalid end timestamp: '{end_tok}'"),
            }
        })?;
        if end_ms < start_ms {
            return Err(ConversionError::VerificationFailed {
                stage: "subtitle_order",
                detail: format!("cue ends before it starts: {start_tok} --> {end_tok}"),
            });
        }
        if let Some(prev) = last_start_ms {
            if start_ms < prev {
                return Err(ConversionError::VerificationFailed {
                    stage: "subtitle_monotonic",
                    detail: format!("non-monotonic cue timing near '{start_tok}'"),
                });
            }
        }
        last_start_ms = Some(start_ms);
        cue_count += 1;
    }

    if cue_count == 0 {
        return Err(ConversionError::VerificationFailed {
            stage: "subtitle_empty",
            detail: "no valid subtitle cues found".to_string(),
        });
    }
    Ok(())
}

fn parse_ts_ms(tok: &str, allow_dot_and_short: bool) -> Option<u64> {
    let sep = if allow_dot_and_short { '.' } else { ',' };
    let (hms, ms_str) = tok.split_once(sep)?;
    if ms_str.len() != 3 || !ms_str.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let ms: u64 = ms_str.parse().ok()?;
    let parts: Vec<&str> = hms.split(':').collect();
    let (h, m, s) = match parts.as_slice() {
        [hh, mm, ss] => (hh.parse::<u64>().ok()?, mm.parse::<u64>().ok()?, ss.parse::<u64>().ok()?),
        [mm, ss] if allow_dot_and_short => (0, mm.parse::<u64>().ok()?, ss.parse::<u64>().ok()?),
        _ => return None,
    };
    if m >= 60 || s >= 60 {
        return None;
    }
    Some(((h * 3600) + (m * 60) + s) * 1000 + ms)
}
