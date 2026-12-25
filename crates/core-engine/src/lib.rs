pub mod atomic;
pub mod matrix;
pub mod probe;
pub mod verify;

use serde::{Deserialize, Serialize};
use std::path::PathBuf;
use thiserror::Error;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Family {
    Image,
    Video,
    Audio,
    Document,
    Subtitle,
    Archive,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Format {
    // Images
    Jpg,
    Png,
    Heic,
    Webp,
    Tiff,
    Bmp,
    Gif,
    // Video
    Mp4,
    Mov,
    Mkv,
    Avi,
    Wmv,
    Webm,
    // Audio
    Mp3,
    M4a,
    Wav,
    Flac,
    Ogg,
    Opus,
    Aiff,
    // Document
    Pdf,
    // Subtitles
    Srt,
    Vtt,
    // Archives
    Zip,
    Tar,
    TarGz,
}

impl Format {
    pub fn family(self) -> Family {
        match self {
            Format::Jpg | Format::Png | Format::Heic | Format::Webp | Format::Tiff | Format::Bmp | Format::Gif => Family::Image,
            Format::Mp4 | Format::Mov | Format::Mkv | Format::Avi | Format::Wmv | Format::Webm => Family::Video,
            Format::Mp3 | Format::M4a | Format::Wav | Format::Flac | Format::Ogg | Format::Opus | Format::Aiff => Family::Audio,
            Format::Pdf => Family::Document,
            Format::Srt | Format::Vtt => Family::Subtitle,
            Format::Zip | Format::Tar | Format::TarGz => Family::Archive,
        }
    }

    pub fn ext(self) -> &'static str {
        match self {
            Format::Jpg => "jpg",
            Format::Png => "png",
            Format::Heic => "heic",
            Format::Webp => "webp",
            Format::Tiff => "tiff",
            Format::Bmp => "bmp",
            Format::Gif => "gif",
            Format::Mp4 => "mp4",
            Format::Mov => "mov",
            Format::Mkv => "mkv",
            Format::Avi => "avi",
            Format::Wmv => "wmv",
            Format::Webm => "webm",
            Format::Mp3 => "mp3",
            Format::M4a => "m4a",
            Format::Wav => "wav",
            Format::Flac => "flac",
            Format::Ogg => "ogg",
            Format::Opus => "opus",
            Format::Aiff => "aiff",
            Format::Pdf => "pdf",
            Format::Srt => "srt",
            Format::Vtt => "vtt",
            Format::Zip => "zip",
            Format::Tar => "tar",
            Format::TarGz => "tar.gz",
        }
    }

    pub fn from_name(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().trim_start_matches('.') {
            "jpg" | "jpeg" => Some(Format::Jpg),
            "png" => Some(Format::Png),
            "heic" | "heif" => Some(Format::Heic),
            "webp" => Some(Format::Webp),
            "tif" | "tiff" => Some(Format::Tiff),
            "bmp" => Some(Format::Bmp),
            "gif" => Some(Format::Gif),
            "mp4" => Some(Format::Mp4),
            "mov" => Some(Format::Mov),
            "mkv" => Some(Format::Mkv),
            "avi" => Some(Format::Avi),
            "wmv" => Some(Format::Wmv),
            "webm" => Some(Format::Webm),
            "mp3" => Some(Format::Mp3),
            "m4a" => Some(Format::M4a),
            "wav" => Some(Format::Wav),
            "flac" => Some(Format::Flac),
            "ogg" => Some(Format::Ogg),
            "opus" => Some(Format::Opus),
            "aiff" | "aif" => Some(Format::Aiff),
            "pdf" => Some(Format::Pdf),
            "srt" => Some(Format::Srt),
            "vtt" => Some(Format::Vtt),
            "zip" => Some(Format::Zip),
            "tar" => Some(Format::Tar),
            "targz" | "tar.gz" | "tgz" => Some(Format::TarGz),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Engine {
    Ffmpeg,
    MacosNative,
    PureRust,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConversionReceipt {
    pub source: PathBuf,
    pub output: PathBuf,
    pub source_format: Format,
    pub target_format: Format,
    pub engine: Engine,
    pub output_bytes: u64,
    pub verified: bool,
}

#[derive(Debug, Error)]
pub enum ConversionError {
    #[error("file not found: {0}")]
    NotFound(PathBuf),

    #[error("empty input file (0 bytes): {0}")]
    EmptyFile(PathBuf),

    #[error("unrecognized or corrupt input format: {0}")]
    UnknownFormat(PathBuf),

    #[error("unsupported conversion: {from:?} -> {to:?}")]
    UnsupportedConversion { from: Format, to: Format },

    #[error("missing required audio stream for conversion to {to:?}")]
    MissingAudioStream { to: Format },

    #[error("engine '{engine}' failed: {detail}")]
    EngineFailed { engine: &'static str, detail: String },

    #[error("verification gate failed ({stage}): {detail}")]
    VerificationFailed { stage: &'static str, detail: String },

    #[error("unsafe archive entry path rejected: {0}")]
    UnsafeArchivePath(String),

    #[error("i/o error: {0}")]
    Io(#[from] std::io::Error),
}
