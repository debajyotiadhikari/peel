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
        // Allow ISO-BMFF container overlap between MP4/MOV/M4A if extension differs
        let compatible = matches!(
            (detected.format, expected),
            (Format::Mp4, Format::Mov)
                | (Format::Mov, Format::Mp4)
                | (Format::Mp4, Format::M4a)
                | (Format::M4a, Format::Mp4)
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

fn verify_archive(path: &Path, expected: Format) -> Result<(), ConversionError> {
    let file = File::open(path)?;
    match expected {
        Format::Zip => {
            let mut archive = ZipArchive::new(file).map_err(|e| ConversionError::VerificationFailed {
                stage: "zip_integrity",
                detail: e.to_string(),
            })?;
            for i in 0..archive.len() {
                archive.by_index(i).map_err(|e| ConversionError::VerificationFailed {
                    stage: "zip_entry",
                    detail: e.to_string(),
                })?;
            }
        }
        Format::Tar => {
            let mut archive = Archive::new(file);
            for entry in archive.entries().map_err(|e| ConversionError::VerificationFailed {
                stage: "tar_integrity",
                detail: e.to_string(),
            })? {
                entry.map_err(|e| ConversionError::VerificationFailed {
                    stage: "tar_entry",
                    detail: e.to_string(),
                })?;
            }
        }
        Format::TarGz => {
            let gz = GzDecoder::new(file);
            let mut archive = Archive::new(gz);
            for entry in archive.entries().map_err(|e| ConversionError::VerificationFailed {
                stage: "targz_integrity",
                detail: e.to_string(),
            })? {
                entry.map_err(|e| ConversionError::VerificationFailed {
                    stage: "targz_entry",
                    detail: e.to_string(),
                })?;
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
    let trimmed = text.trim_start_matches('\u{feff}').trim_start();
    match expected {
        Format::Vtt => {
            if !trimmed.starts_with("WEBVTT") {
                return Err(ConversionError::VerificationFailed {
                    stage: "vtt_header",
                    detail: "missing WEBVTT header".to_string(),
                });
            }
        }
        Format::Srt => {
            if !trimmed.contains("-->") {
                return Err(ConversionError::VerificationFailed {
                    stage: "srt_cues",
                    detail: "missing cue timing separator '-->'".to_string(),
                });
            }
        }
        _ => {}
    }
    Ok(())
}
