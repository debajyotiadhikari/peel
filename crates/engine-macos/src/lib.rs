use core_engine::matrix::ConversionPlan;
use core_engine::{ConversionError, Format};
use std::path::Path;
use std::process::Command;

/// Convert images / image-to-PDF using macOS native ImageIO via `/usr/bin/sips`.
/// Handles HEIC, Display P3 color profiles, and EXIF orientation natively.
pub fn convert(plan: &ConversionPlan, src: &Path, dst: &Path) -> Result<(), ConversionError> {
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

    if plan.to == Format::Jpg {
        cmd.arg("-s").arg("formatOptions").arg("90");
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

    // Verify readable pixel dimensions for image outputs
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
    }

    Ok(())
}
