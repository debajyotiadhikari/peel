use crate::{ConversionError, Engine, Family, Format};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum QualityPreset {
    Max,
    #[default]
    Balanced,
    Compact,
    Tiny,
}

impl QualityPreset {
    pub fn from_name(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "max" | "lossless" | "high" => Some(Self::Max),
            "balanced" | "default" | "medium" => Some(Self::Balanced),
            "compact" | "small" | "low" => Some(Self::Compact),
            "tiny" | "smallest" | "min" => Some(Self::Tiny),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConversionPlan {
    pub from: Format,
    pub to: Format,
    pub engine: Engine,
    pub preset: QualityPreset,
    pub requires_audio_stream: bool,
    pub flatten_alpha_white: bool,
    pub allow_remux: bool,
}

/// Resolve the exact typed ConversionPlan for a (source, target) pair.
/// Nothing is guessed at runtime.
pub fn plan(from: Format, to: Format) -> Result<ConversionPlan, ConversionError> {
    plan_with_preset(from, to, QualityPreset::Balanced)
}

pub fn plan_with_preset(
    from: Format,
    to: Format,
    preset: QualityPreset,
) -> Result<ConversionPlan, ConversionError> {
    if from == to {
        return Err(ConversionError::UnsupportedConversion { from, to });
    }

    let engine = match (from.family(), to.family(), from, to) {
        // Subtitles — pure Rust strict timestamp AST parser
        (Family::Subtitle, Family::Subtitle, Format::Srt, Format::Vtt)
        | (Family::Subtitle, Family::Subtitle, Format::Vtt, Format::Srt) => Engine::PureRust,

        // Archives — pure Rust streaming with path traversal & symlink protection
        (Family::Archive, Family::Archive, Format::Zip, Format::Tar)
        | (Family::Archive, Family::Archive, Format::Zip, Format::TarGz)
        | (Family::Archive, Family::Archive, Format::Tar, Format::Zip)
        | (Family::Archive, Family::Archive, Format::TarGz, Format::Zip)
        | (Family::Archive, Family::Archive, Format::Tar, Format::TarGz)
        | (Family::Archive, Family::Archive, Format::TarGz, Format::Tar) => Engine::PureRust,

        // Images -> WebP (native orientation bake + libwebp cwebp)
        (Family::Image, Family::Image, _, Format::Webp) => Engine::Ffmpeg,

        // Images -> Images / PDF (macOS native ImageIO / CoreGraphics)
        (Family::Image, Family::Image, _, _)
        | (Family::Image, Family::Document, _, Format::Pdf) => Engine::MacosNative,

        // Rich Text / Office Documents (macOS built-in `/usr/bin/textutil`)
        (Family::Document, Family::Document,
            Format::Docx | Format::Rtf | Format::Txt | Format::Html | Format::Odt,
            Format::Docx | Format::Rtf | Format::Txt | Format::Html | Format::Odt) => Engine::MacosNative,

        // Video -> Video / GIF / Audio
        (Family::Video, Family::Video, _, _)
        | (Family::Video, Family::Image, _, Format::Gif)
        | (Family::Video, Family::Audio, _, _) => Engine::Ffmpeg,

        // Audio -> Audio
        (Family::Audio, Family::Audio, _, _) => Engine::Ffmpeg,

        _ => return Err(ConversionError::UnsupportedConversion { from, to }),
    };

    Ok(ConversionPlan {
        from,
        to,
        engine,
        preset,
        requires_audio_stream: from.family() == Family::Video && to.family() == Family::Audio,
        flatten_alpha_white: from.family() == Family::Image && to == Format::Jpg,
        allow_remux: !matches!(preset, QualityPreset::Compact | QualityPreset::Tiny)
            && matches!(
                (from, to),
                (Format::Mov, Format::Mp4) | (Format::Mkv, Format::Mp4) | (Format::Mp4, Format::Mkv)
            ),
    })
}

/// Build a same-format compression plan for the Tools Wheel.
pub fn compression_plan(from: Format, preset: QualityPreset) -> Result<ConversionPlan, ConversionError> {
    let engine = match from {
        Format::Jpg | Format::Png | Format::Heic | Format::Tiff | Format::Pdf => Engine::MacosNative,
        Format::Webp => Engine::Ffmpeg,
        Format::Mp4 | Format::H265 | Format::Av1 | Format::Mov | Format::Mkv | Format::Webm | Format::Avi | Format::Wmv
        | Format::M4v | Format::Flv | Format::Ts | Format::ThreeGp => Engine::Ffmpeg,
        Format::Mp3 | Format::M4a | Format::Ogg | Format::Opus | Format::Aac | Format::Wma => Engine::Ffmpeg,
        _ => {
            return Err(ConversionError::UnsupportedConversion { from, to: from });
        }
    };

    Ok(ConversionPlan {
        from,
        to: from,
        engine,
        preset,
        requires_audio_stream: false,
        flatten_alpha_white: from == Format::Jpg,
        allow_remux: false,
    })
}

pub const ALL_FORMATS: &[Format] = &[
    Format::Jpg,
    Format::Png,
    Format::Heic,
    Format::Webp,
    Format::Tiff,
    Format::Bmp,
    Format::Gif,
    Format::Mp4,
    Format::H265,
    Format::Av1,
    Format::Prores,
    Format::Mov,
    Format::Mkv,
    Format::Avi,
    Format::Wmv,
    Format::Webm,
    Format::M4v,
    Format::Flv,
    Format::Ts,
    Format::ThreeGp,
    Format::Mp3,
    Format::M4a,
    Format::Alac,
    Format::Wav,
    Format::Flac,
    Format::Ogg,
    Format::Opus,
    Format::Aiff,
    Format::Aac,
    Format::Wma,
    Format::Pdf,
    Format::Docx,
    Format::Rtf,
    Format::Txt,
    Format::Html,
    Format::Odt,
    Format::Srt,
    Format::Vtt,
    Format::Zip,
    Format::Tar,
    Format::TarGz,
];

/// Return every valid target format for a given source format.
pub fn targets_for(from: Format) -> Vec<Format> {
    ALL_FORMATS
        .iter()
        .copied()
        .filter(|&to| plan(from, to).is_ok())
        .collect()
}

/// For mixed-batch drag-and-drop: return only the targets valid for ALL inputs.
pub fn common_targets(sources: &[Format]) -> Vec<Format> {
    let Some((first, rest)) = sources.split_first() else {
        return Vec::new();
    };
    targets_for(*first)
        .into_iter()
        .filter(|&t| rest.iter().all(|&s| plan(s, t).is_ok()))
        .collect()
}
