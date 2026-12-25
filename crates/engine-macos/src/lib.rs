use core_engine::matrix::{ConversionPlan, QualityPreset};
use core_engine::{ConversionError, Format};
use std::path::{Path, PathBuf};
use std::process::Command;

/// Locate the optional native CoreGraphics/ImageIO/PDFKit/Vision helper binary
/// bundled inside `Peel.app/Contents/MacOS/peel-native`.
pub fn find_native_helper() -> Option<PathBuf> {
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let sibling = dir.join("peel-native");
            if sibling.is_file() {
                return Some(sibling);
            }
        }
    }
    None
}

/// Convert images / image-to-PDF using macOS native ImageIO + CoreGraphics.
/// Prefers `peel-native` (explicit white-alpha flattening for JPEG, EXIF orientation
/// baking, Display P3 -> sRGB, real pixel read verification) and falls back cleanly
/// to `/usr/bin/sips` when running the standalone CLI without the app bundle.
pub fn convert(plan: &ConversionPlan, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    if plan.from == Format::Pdf && plan.to == Format::Pdf {
        return compress_pdf_native(plan.preset, src, dst);
    }
    if matches!(plan.to, Format::Docx | Format::Rtf | Format::Txt | Format::Html | Format::Odt) {
        return convert_via_textutil(plan.to, src, dst);
    }

    let quality: f64 = match plan.preset {
        QualityPreset::Max => 0.96,
        QualityPreset::Balanced => 0.88,
        QualityPreset::Compact => 0.68,
        QualityPreset::Tiny => 0.40,
    };

    if let Some(helper) = find_native_helper() {
        let out = Command::new(&helper)
            .arg("convert-image")
            .arg("--input")
            .arg(src)
            .arg("--output")
            .arg(dst)
            .arg("--format")
            .arg(plan.to.ext())
            .arg("--quality")
            .arg(format!("{quality:.2}"))
            .arg(if plan.flatten_alpha_white { "--flatten-white" } else { "--keep-alpha" })
            .output()
            .map_err(|e| ConversionError::EngineFailed {
                engine: "peel-native",
                detail: format!("failed to launch peel-native: {e}"),
            })?;

        if !out.status.success() {
            return Err(ConversionError::EngineFailed {
                engine: "peel-native",
                detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
            });
        }
        return Ok(());
    }

    convert_via_sips(plan, src, dst, (quality * 100.0).round() as u32)
}

/// Bake EXIF orientation to a temporary PNG using `peel-native` or `sips`
/// (used prior to `cwebp` so portrait photos never rotate sideways in WebP).
pub fn bake_to_png(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    if let Some(helper) = find_native_helper() {
        let out = Command::new(&helper)
            .arg("convert-image")
            .arg("--input")
            .arg(src)
            .arg("--output")
            .arg(dst)
            .arg("--format")
            .arg("png")
            .arg("--quality")
            .arg("1.0")
            .arg("--keep-alpha")
            .output()
            .map_err(|e| ConversionError::EngineFailed {
                engine: "peel-native",
                detail: e.to_string(),
            })?;
        if out.status.success() {
            return Ok(());
        }
    }

    let sips = Command::new("/usr/bin/sips")
        .arg("-s")
        .arg("format")
        .arg("png")
        .arg(src)
        .arg("--out")
        .arg(dst)
        .output()
        .map_err(|e| ConversionError::EngineFailed {
            engine: "macos-sips",
            detail: format!("failed to stage PNG via sips: {e}"),
        })?;
    if !sips.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "macos-sips",
            detail: String::from_utf8_lossy(&sips.stderr).trim().to_string(),
        });
    }
    Ok(())
}

/// Verify a PDF structurally via PDFKit when `peel-native` is available.
pub fn verify_pdf_native(path: &Path) -> Result<(), ConversionError> {
    let Some(helper) = find_native_helper() else {
        return Ok(());
    };
    let out = Command::new(&helper)
        .arg("verify-pdf")
        .arg("--input")
        .arg(path)
        .output()
        .map_err(|e| ConversionError::VerificationFailed {
            stage: "pdfkit",
            detail: e.to_string(),
        })?;
    if !out.status.success() {
        return Err(ConversionError::VerificationFailed {
            stage: "pdfkit",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }
    Ok(())
}

fn compress_pdf_native(preset: QualityPreset, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let quality = match preset {
        QualityPreset::Max => "0.85",
        QualityPreset::Balanced => "0.65",
        QualityPreset::Compact => "0.45",
        QualityPreset::Tiny => "0.28",
    };
    let helper = find_native_helper().ok_or_else(|| ConversionError::EngineFailed {
        engine: "peel-native",
        detail: "peel-native helper not found next to peel binary".to_string(),
    })?;
    let out = Command::new(&helper)
        .arg("compress-pdf")
        .arg("--input")
        .arg(src)
        .arg("--output")
        .arg(dst)
        .arg("--quality")
        .arg(quality)
        .output()
        .map_err(|e| ConversionError::EngineFailed {
            engine: "peel-native",
            detail: format!("failed to launch peel-native compress-pdf: {e}"),
        })?;
    if !out.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "peel-native",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }
    Ok(())
}

fn convert_via_textutil(to: Format, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let fmt = match to {
        Format::Docx => "docx",
        Format::Rtf => "rtf",
        Format::Txt => "txt",
        Format::Html => "html",
        Format::Odt => "odt",
        _ => {
            return Err(ConversionError::EngineFailed {
                engine: "textutil",
                detail: format!("unsupported document target: {to:?}"),
            });
        }
    };
    let out = Command::new("/usr/bin/textutil")
        .arg("-convert")
        .arg(fmt)
        .arg("-output")
        .arg(dst)
        .arg(src)
        .output()
        .map_err(|e| ConversionError::EngineFailed {
            engine: "textutil",
            detail: format!("failed to launch /usr/bin/textutil: {e}"),
        })?;
    if !out.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "textutil",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }
    Ok(())
}

fn convert_via_sips(
    plan: &ConversionPlan,
    src: &Path,
    dst: &Path,
    quality_pct: u32,
) -> Result<(), ConversionError> {
    let sips_format = match plan.to {
        Format::Jpg => "jpeg",
        Format::Png => "png",
        Format::Heic => "heic",
        Format::Tiff => "tiff",
        Format::Bmp => "bmp",
        Format::Gif => "gif",
        Format::Pdf => "pdf",
        other => {
            return Err(ConversionError::EngineFailed {
                engine: "macos-sips",
                detail: format!("unsupported native target: {other:?}"),
            });
        }
    };

    let mut cmd = Command::new("/usr/bin/sips");
    cmd.arg("-s").arg("format").arg(sips_format);
    if matches!(plan.to, Format::Jpg | Format::Heic) {
        cmd.arg("-s").arg("formatOptions").arg(quality_pct.to_string());
    }
    cmd.arg(src).arg("--out").arg(dst);

    let out = cmd.output().map_err(|e| ConversionError::EngineFailed {
        engine: "macos-sips",
        detail: format!("failed to launch /usr/bin/sips: {e}"),
    })?;

    if !out.status.success() {
        return Err(ConversionError::EngineFailed {
            engine: "macos-sips",
            detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
        });
    }

    if plan.to != Format::Pdf {
        let check = Command::new("/usr/bin/sips")
            .arg("-g")
            .arg("pixelWidth")
            .arg("-g")
            .arg("pixelHeight")
            .arg(dst)
            .output()
            .map_err(|e| ConversionError::VerificationFailed {
                stage: "sips_probe",
                detail: e.to_string(),
            })?;

        if !check.status.success() {
            return Err(ConversionError::VerificationFailed {
                stage: "sips_probe",
                detail: String::from_utf8_lossy(&check.stderr).trim().to_string(),
            });
        }

        let txt = String::from_utf8_lossy(&check.stdout);
        let width = parse_sips_dim(&txt, "pixelWidth").unwrap_or(0);
        let height = parse_sips_dim(&txt, "pixelHeight").unwrap_or(0);
        if width == 0 || height == 0 {
            return Err(ConversionError::VerificationFailed {
                stage: "sips_dimensions",
                detail: format!("invalid output dimensions: {width}x{height}"),
            });
        }
    }

    Ok(())
}

fn parse_sips_dim(output: &str, key: &str) -> Option<u32> {
    output.lines().find_map(|line| {
        let trimmed = line.trim();
        let rest = trimmed.strip_prefix(key)?.trim_start().strip_prefix(':')?;
        rest.trim().parse::<u32>().ok()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_sips_pixel_dimensions() {
        let sample = "/tmp/a.png\n  pixelWidth: 1024\n  pixelHeight: 768\n";
        assert_eq!(parse_sips_dim(sample, "pixelWidth"), Some(1024));
        assert_eq!(parse_sips_dim(sample, "pixelHeight"), Some(768));
    }
}
