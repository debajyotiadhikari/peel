use crate::{ConversionError, Engine, Family, Format};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConversionPlan {
    pub from: Format,
    pub to: Format,
    pub engine: Engine,
    pub requires_audio_stream: bool,
    pub flatten_alpha_white: bool,
    pub allow_remux: bool,
}

/// Resolve the exact typed ConversionPlan for a (source, target) pair.
/// Nothing is guessed at runtime.
pub fn plan(from: Format, to: Format) -> Result<ConversionPlan, ConversionError> {
    if from == to {
        return Err(ConversionError::UnsupportedConversion { from, to });
    }

    let engine = match (from.family(), to.family(), from, to) {
        // Subtitles — pure Rust strict AST parser
        (Family::Subtitle, Family::Subtitle, Format::Srt, Format::Vtt)
        | (Family::Subtitle, Family::Subtitle, Format::Vtt, Format::Srt) => Engine::PureRust,

        // Archives — pure Rust with path traversal protection
        (Family::Archive, Family::Archive, Format::Zip, Format::Tar)
        | (Family::Archive, Family::Archive, Format::Zip, Format::TarGz)
        | (Family::Archive, Family::Archive, Format::Tar, Format::Zip)
        | (Family::Archive, Family::Archive, Format::TarGz, Format::Zip) => Engine::PureRust,

        // Images -> WebP (FFmpeg libwebp handles alpha + quality reliably)
        (Family::Image, Family::Image, _, Format::Webp) => Engine::Ffmpeg,

        // Images -> Images / PDF (macOS ImageIO/sips handles Display P3, HEIC, EXIF orientation natively)
        (Family::Image, Family::Image, _, _)
        | (Family::Image, Family::Document, _, Format::Pdf) => Engine::MacosNative,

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
        requires_audio_stream: from.family() == Family::Video && to.family() == Family::Audio,
        flatten_alpha_white: from.family() == Family::Image && to == Format::Jpg,
        allow_remux: matches!(
            (from, to),
            (Format::Mov, Format::Mp4) | (Format::Mkv, Format::Mp4) | (Format::Mp4, Format::Mkv)
        ),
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
    Format::Mov,
    Format::Mkv,
    Format::Avi,
    Format::Wmv,
    Format::Webm,
    Format::Mp3,
    Format::M4a,
    Format::Wav,
    Format::Flac,
    Format::Ogg,
    Format::Opus,
    Format::Aiff,
    Format::Pdf,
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
