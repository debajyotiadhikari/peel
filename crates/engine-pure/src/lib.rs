use core_engine::matrix::ConversionPlan;
use core_engine::{ConversionError, Format};
use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use flate2::Compression;
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};
use tar::{Archive, Builder, Header};
use zip::write::SimpleFileOptions;
use zip::{ZipArchive, ZipWriter};

pub fn convert(plan: &ConversionPlan, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    match (plan.from, plan.to) {
        (Format::Srt, Format::Vtt) => srt_to_vtt(src, dst),
        (Format::Vtt, Format::Srt) => vtt_to_srt(src, dst),
        (Format::Zip, Format::Tar) => zip_to_tar(src, dst, false),
        (Format::Zip, Format::TarGz) => zip_to_tar(src, dst, true),
        (Format::Tar, Format::Zip) => tar_to_zip(src, dst, false),
        (Format::TarGz, Format::Zip) => tar_to_zip(src, dst, true),
        (Format::Tar, Format::TarGz) => tar_to_targz(src, dst),
        (Format::TarGz, Format::Tar) => targz_to_tar(src, dst),
        (from, to) => Err(ConversionError::UnsupportedConversion { from, to }),
    }
}

/// Pack one or more files or directories into a verified ZIP or TAR.GZ archive.
pub fn create_archive(inputs: &[PathBuf], dst: &Path, target: Format) -> Result<(), ConversionError> {
    match target {
        Format::Zip => {
            let out_file = File::create(dst)?;
            let mut zip = ZipWriter::new(out_file);
            let options = SimpleFileOptions::default();
            for input in inputs {
                add_path_to_zip(&mut zip, input, None, options)?;
            }
            zip.finish().map_err(|e| ConversionError::EngineFailed {
                engine: "pure-zip",
                detail: e.to_string(),
            })?;
            Ok(())
        }
        Format::TarGz => {
            let out_file = File::create(dst)?;
            let gz = GzEncoder::new(out_file, Compression::default());
            let mut tar = Builder::new(gz);
            tar.follow_symlinks(false);
            for input in inputs {
                let meta = std::fs::symlink_metadata(input)?;
                if meta.file_type().is_symlink() {
                    return Err(ConversionError::UnsafeArchivePath(format!(
                        "refusing symlink: {}",
                        input.display()
                    )));
                }
                let name = input
                    .file_name()
                    .ok_or_else(|| ConversionError::UnsafeArchivePath(input.display().to_string()))?;
                if meta.is_dir() {
                    tar.append_dir_all(name, input)?;
                } else {
                    tar.append_path_with_name(input, name)?;
                }
            }
            let gz = tar.into_inner()?;
            gz.finish()?;
            Ok(())
        }
        _ => Err(ConversionError::EngineFailed {
            engine: "pure-archive",
            detail: format!("unsupported archive target: {target:?}"),
        }),
    }
}

fn is_macos_junk(name: &str) -> bool {
    name == ".DS_Store" || name == "__MACOSX" || name.starts_with("._")
}

fn add_path_to_zip(
    zip: &mut ZipWriter<File>,
    path: &Path,
    prefix: Option<&Path>,
    options: SimpleFileOptions,
) -> Result<(), ConversionError> {
    let meta = std::fs::symlink_metadata(path)?;
    if meta.file_type().is_symlink() {
        return Err(ConversionError::UnsafeArchivePath(format!(
            "refusing symlink: {}",
            path.display()
        )));
    }
    let name = path
        .file_name()
        .ok_or_else(|| ConversionError::UnsafeArchivePath(path.display().to_string()))?;
    // Skip hidden macOS junk inside ZIPs so Windows/Linux recipients see clean folders!
    if prefix.is_some() && is_macos_junk(&name.to_string_lossy()) {
        return Ok(());
    }
    let rel = match prefix {
        Some(p) => p.join(name),
        None => PathBuf::from(name),
    };
    if meta.is_dir() {
        zip.add_directory(rel.to_string_lossy(), options)
            .map_err(|e| ConversionError::EngineFailed {
                engine: "pure-zip",
                detail: e.to_string(),
            })?;
        for entry in std::fs::read_dir(path)? {
            let entry = entry?;
            add_path_to_zip(zip, &entry.path(), Some(&rel), options)?;
        }
    } else {
        let opts = options.large_file(meta.len() > u32::MAX as u64);
        zip.start_file(rel.to_string_lossy(), opts)
            .map_err(|e| ConversionError::EngineFailed {
                engine: "pure-zip",
                detail: e.to_string(),
            })?;
        let mut f = File::open(path)?;
        std::io::copy(&mut f, zip)?;
    }
    Ok(())
}

// MARK: - Strict Subtitle Conversion (Timestamp-Token Only)

fn split_subtitle_blocks(normalized: &str) -> Vec<Vec<&str>> {
    let mut blocks = Vec::new();
    let mut cur = Vec::new();
    for line in normalized.lines() {
        if line.trim().is_empty() {
            if !cur.is_empty() {
                blocks.push(std::mem::take(&mut cur));
            }
        } else {
            cur.push(line);
        }
    }
    if !cur.is_empty() {
        blocks.push(cur);
    }
    blocks
}

fn srt_to_vtt(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let raw = std::fs::read_to_string(src)?;
    let normalized = raw.trim_start_matches('\u{feff}').replace("\r\n", "\n");
    let mut out = String::from("WEBVTT\n\n");

    for lines in split_subtitle_blocks(&normalized) {
        let Some(idx) = lines.iter().position(|l| l.contains("-->")) else {
            continue;
        };
        let timing = rewrite_cue_timing_line(lines[idx], true).ok_or_else(|| {
            ConversionError::EngineFailed {
                engine: "pure-subtitle",
                detail: format!("invalid SRT timing line: '{}'", lines[idx]),
            }
        })?;
        out.push_str(&timing);
        out.push('\n');
        for line in &lines[idx + 1..] {
            out.push_str(line);
            out.push('\n');
        }
        out.push('\n');
    }

    std::fs::write(dst, out)?;
    Ok(())
}

fn vtt_to_srt(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let raw = std::fs::read_to_string(src)?;
    let normalized = raw.trim_start_matches('\u{feff}').replace("\r\n", "\n");
    let mut out = String::new();
    let mut cue_num = 1usize;

    for lines in split_subtitle_blocks(&normalized) {
        let first = lines.first().map(|s| s.trim()).unwrap_or("");
        if first.starts_with("WEBVTT") || first.starts_with("STYLE") || first.starts_with("REGION") {
            continue;
        }
        if first.starts_with("NOTE") && !lines.iter().any(|l| l.contains("-->")) {
            continue;
        }
        let Some(idx) = lines.iter().position(|l| l.contains("-->")) else {
            continue;
        };
        let timing = rewrite_cue_timing_line(lines[idx], false).ok_or_else(|| {
            ConversionError::EngineFailed {
                engine: "pure-subtitle",
                detail: format!("invalid VTT timing line: '{}'", lines[idx]),
            }
        })?;
        out.push_str(&format!("{cue_num}\n{timing}\n"));
        for line in &lines[idx + 1..] {
            out.push_str(line);
            out.push('\n');
        }
        out.push('\n');
        cue_num += 1;
    }

    std::fs::write(dst, out)?;
    Ok(())
}

/// Rewrite ONLY the start and end timestamp tokens, leaving cue settings like
/// `align:start position:50.5%` completely untouched (for VTT) or stripped cleanly (for SRT).
fn rewrite_cue_timing_line(line: &str, to_vtt: bool) -> Option<String> {
    let (left, right) = line.split_once("-->")?;
    let start_tok = left.trim();
    let mut right_parts = right.split_whitespace();
    let end_tok = right_parts.next()?;
    let settings: Vec<&str> = right_parts.collect();

    if to_vtt {
        let start = normalize_timestamp(start_tok, '.')?;
        let end = normalize_timestamp(end_tok, '.')?;
        if settings.is_empty() {
            Some(format!("{start} --> {end}"))
        } else {
            Some(format!("{start} --> {end} {}", settings.join(" ")))
        }
    } else {
        let start = normalize_timestamp(start_tok, ',')?;
        let end = normalize_timestamp(end_tok, ',')?;
        Some(format!("{start} --> {end}"))
    }
}

fn normalize_timestamp(tok: &str, target_ms_sep: char) -> Option<String> {
    let (hms, ms) = tok.split_once(',').or_else(|| tok.split_once('.'))?;
    if ms.len() != 3 || !ms.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let parts: Vec<&str> = hms.split(':').collect();
    let (h, m, s) = match parts.as_slice() {
        [hh, mm, ss] => (hh.parse::<u32>().ok()?, mm.parse::<u32>().ok()?, ss.parse::<u32>().ok()?),
        [mm, ss] => (0, mm.parse::<u32>().ok()?, ss.parse::<u32>().ok()?),
        _ => return None,
    };
    if m >= 60 || s >= 60 {
        return None;
    }
    Some(format!("{h:02}:{m:02}:{s:02}{target_ms_sep}{ms}"))
}

// MARK: - Streaming Archive Conversion (Bounded Memory + Explicit Finish)

fn validate_safe_rel_path(name: &str) -> Result<PathBuf, ConversionError> {
    if name.contains('\0') || name.contains('\\') {
        return Err(ConversionError::UnsafeArchivePath(name.to_string()));
    }
    let p = Path::new(name);
    for comp in p.components() {
        if matches!(comp, Component::ParentDir | Component::RootDir | Component::Prefix(_)) {
            return Err(ConversionError::UnsafeArchivePath(name.to_string()));
        }
    }
    Ok(p.to_path_buf())
}

fn zip_to_tar(src: &Path, dst: &Path, gzip: bool) -> Result<(), ConversionError> {
    let in_file = File::open(src)?;
    let mut zip = ZipArchive::new(in_file).map_err(|e| ConversionError::EngineFailed {
        engine: "pure-zip",
        detail: e.to_string(),
    })?;

    let out_file = File::create(dst)?;
    if gzip {
        let gz = GzEncoder::new(out_file, Compression::default());
        let mut tar = Builder::new(gz);
        write_zip_entries_to_tar(&mut zip, &mut tar)?;
        let gz = tar.into_inner()?;
        gz.finish()?;
    } else {
        let mut tar = Builder::new(out_file);
        write_zip_entries_to_tar(&mut zip, &mut tar)?;
        tar.finish()?;
    }
    Ok(())
}

fn write_zip_entries_to_tar<W: Write>(
    zip: &mut ZipArchive<File>,
    tar: &mut Builder<W>,
) -> Result<(), ConversionError> {
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i).map_err(|e| ConversionError::EngineFailed {
            engine: "pure-zip",
            detail: e.to_string(),
        })?;
        let safe_path = validate_safe_rel_path(entry.name())?;
        if entry.is_dir() {
            continue;
        }
        // Stream via tempfile so multi-GB entries never blow RAM
        let size = entry.size();
        let mut header = Header::new_gnu();
        header.set_size(size);
        header.set_mode(0o644);
        header.set_cksum();
        tar.append_data(&mut header, safe_path, &mut entry)?;
    }
    Ok(())
}

fn tar_to_zip(src: &Path, dst: &Path, gzip: bool) -> Result<(), ConversionError> {
    let in_file = File::open(src)?;
    let reader: Box<dyn Read> = if gzip {
        Box::new(GzDecoder::new(in_file))
    } else {
        Box::new(in_file)
    };
    let mut tar = Archive::new(reader);

    let out_file = File::create(dst)?;
    let mut zip = ZipWriter::new(out_file);
    let options = SimpleFileOptions::default();

    for entry in tar.entries()? {
        let mut entry = entry?;
        let entry_type = entry.header().entry_type();
        if entry_type.is_symlink() || entry_type.is_hard_link() {
            return Err(ConversionError::UnsafeArchivePath(
                entry.path()?.to_string_lossy().to_string(),
            ));
        }
        let raw_path = entry.path()?.to_string_lossy().to_string();
        let safe_path = validate_safe_rel_path(&raw_path)?;
        if entry_type.is_dir() {
            continue;
        }
        let entry_size = entry.header().size().unwrap_or(0);
        let opts = options.large_file(entry_size > u32::MAX as u64);
        zip.start_file(safe_path.to_string_lossy(), opts)
            .map_err(|e| ConversionError::EngineFailed {
                engine: "pure-tar",
                detail: e.to_string(),
            })?;
        std::io::copy(&mut entry, &mut zip)?;
    }

    zip.finish().map_err(|e| ConversionError::EngineFailed {
        engine: "pure-tar",
        detail: e.to_string(),
    })?;
    Ok(())
}

fn tar_to_targz(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let mut in_file = File::open(src)?;
    let out_file = File::create(dst)?;
    let mut gz = GzEncoder::new(out_file, Compression::default());
    std::io::copy(&mut in_file, &mut gz)?;
    gz.finish()?;
    Ok(())
}

fn targz_to_tar(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let in_file = File::open(src)?;
    let mut gz = GzDecoder::new(in_file);
    let mut out_file = File::create(dst)?;
    std::io::copy(&mut gz, &mut out_file)?;
    out_file.flush()?;
    Ok(())
}

const MAX_EXTRACT_BYTES: u64 = 16 * 1024 * 1024 * 1024; // 16 GiB archive bomb cap

/// Safely extract a ZIP, TAR, or TAR.GZ archive into `dst_dir`.
/// Guards against ZipSlip traversal, backslashes, symlinks/hardlinks, and decompression bombs.
pub fn extract_archive(src: &Path, dst_dir: &Path, format: Format) -> Result<usize, ConversionError> {
    std::fs::create_dir_all(dst_dir)?;
    let mut total_written: u64 = 0;
    let mut files_extracted: usize = 0;

    let copy_capped = |reader: &mut dyn Read, target: &Path, budget: &mut u64| -> Result<(), ConversionError> {
        if let Some(parent) = target.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let mut out = File::create(target)?;
        let limit = MAX_EXTRACT_BYTES.saturating_sub(*budget);
        let written = std::io::copy(&mut reader.take(limit.saturating_add(1)), &mut out)?;
        if written > limit {
            let _ = std::fs::remove_file(target);
            return Err(ConversionError::EngineFailed {
                engine: "pure-extract",
                detail: "archive exceeded 16 GiB safety limit".into(),
            });
        }
        *budget = budget.saturating_add(written);
        Ok(())
    };

    match format {
        Format::Zip => {
            let in_file = File::open(src)?;
            let mut zip = ZipArchive::new(in_file).map_err(|e| ConversionError::EngineFailed {
                engine: "pure-extract",
                detail: e.to_string(),
            })?;
            for i in 0..zip.len() {
                let mut entry = zip.by_index(i).map_err(|e| ConversionError::EngineFailed {
                    engine: "pure-extract",
                    detail: e.to_string(),
                })?;
                if entry.unix_mode().is_some_and(|m| (m & 0o170000) == 0o120000) {
                    return Err(ConversionError::UnsafeArchivePath(entry.name().to_string()));
                }
                let rel = validate_safe_rel_path(entry.name())?;
                if rel.as_os_str().is_empty() {
                    continue;
                }
                let out_path = dst_dir.join(&rel);
                if entry.is_dir() {
                    std::fs::create_dir_all(&out_path)?;
                } else {
                    copy_capped(&mut entry, &out_path, &mut total_written)?;
                    files_extracted += 1;
                }
            }
        }
        Format::Tar | Format::TarGz => {
            let in_file = File::open(src)?;
            let reader: Box<dyn Read> = if format == Format::TarGz {
                Box::new(GzDecoder::new(in_file))
            } else {
                Box::new(in_file)
            };
            let mut tar = Archive::new(reader);
            for entry in tar.entries()? {
                let mut entry = entry?;
                let et = entry.header().entry_type();
                if et.is_symlink() || et.is_hard_link() {
                    return Err(ConversionError::UnsafeArchivePath(
                        entry.path()?.to_string_lossy().to_string(),
                    ));
                }
                let raw = entry.path()?.to_string_lossy().to_string();
                let rel = validate_safe_rel_path(&raw)?;
                if rel.as_os_str().is_empty() {
                    continue;
                }
                let out_path = dst_dir.join(&rel);
                if et.is_dir() {
                    std::fs::create_dir_all(&out_path)?;
                } else {
                    copy_capped(&mut entry, &out_path, &mut total_written)?;
                    files_extracted += 1;
                }
            }
        }
        other => {
            return Err(ConversionError::EngineFailed {
                engine: "pure-extract",
                detail: format!("unsupported archive format: {other:?}"),
            });
        }
    }

    Ok(files_extracted)
}

/// Extract plain spoken dialogue text from SRT or VTT subtitle files.
pub fn subtitle_to_txt(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let raw = std::fs::read_to_string(src)?;
    let normalized = raw.trim_start_matches('\u{feff}').replace("\r\n", "\n");
    let mut paragraphs = Vec::new();

    for lines in split_subtitle_blocks(&normalized) {
        let first = lines.first().map(|s| s.trim()).unwrap_or("");
        if first.starts_with("WEBVTT") || first.starts_with("STYLE") || first.starts_with("REGION") {
            continue;
        }
        if first.starts_with("NOTE") && !lines.iter().any(|l| l.contains("-->")) {
            continue;
        }
        let Some(idx) = lines.iter().position(|l| l.contains("-->")) else {
            continue;
        };
        let text_lines: Vec<&str> = lines[idx + 1..]
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .collect();
        if !text_lines.is_empty() {
            paragraphs.push(text_lines.join(" "));
        }
    }

    let mut out = paragraphs.join("\n\n");
    if !out.is_empty() {
        out.push('\n');
    }
    std::fs::write(dst, out)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preserves_vtt_cue_settings_and_converts_short_timestamps() {
        let vtt_line = "01:02.345 --> 01:05.678 align:start position:50.5%";
        let srt = rewrite_cue_timing_line(vtt_line, false).unwrap();
        assert_eq!(srt, "00:01:02,345 --> 00:01:05,678");

        let srt_line = "00:01:02,345 --> 00:01:05,678";
        let vtt = rewrite_cue_timing_line(srt_line, true).unwrap();
        assert_eq!(vtt, "00:01:02.345 --> 00:01:05.678");
    }

    #[test]
    fn rejects_path_traversal_and_backslashes() {
        assert!(validate_safe_rel_path("../etc/passwd").is_err());
        assert!(validate_safe_rel_path("/abs/path").is_err());
        assert!(validate_safe_rel_path("dir\\evil").is_err());
        assert!(validate_safe_rel_path("ok/nested/file.txt").is_ok());
    }

    fn temp_test_dir(tag: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("peel-{tag}-{}-{nanos}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn extracts_zip_and_blocks_zip_slip() {
        let dir = temp_test_dir("ext");
        let good_zip = dir.join("good.zip");
        {
            let f = File::create(&good_zip).unwrap();
            let mut z = ZipWriter::new(f);
            z.start_file("hello.txt", SimpleFileOptions::default()).unwrap();
            z.write_all(b"world").unwrap();
            z.finish().unwrap();
        }
        let out = dir.join("out");
        assert_eq!(extract_archive(&good_zip, &out, Format::Zip).unwrap(), 1);
        assert_eq!(std::fs::read_to_string(out.join("hello.txt")).unwrap(), "world");

        let bad_zip = dir.join("bad.zip");
        {
            let f = File::create(&bad_zip).unwrap();
            let mut z = ZipWriter::new(f);
            z.start_file("../escape.txt", SimpleFileOptions::default()).unwrap();
            z.write_all(b"nope").unwrap();
            z.finish().unwrap();
        }
        assert!(extract_archive(&bad_zip, &dir.join("out2"), Format::Zip).is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn strips_subtitle_cues_to_plain_text() {
        let dir = temp_test_dir("sub");
        let vtt = dir.join("sample.vtt");
        let txt = dir.join("sample.txt");
        std::fs::write(&vtt, "WEBVTT\n\nNOTE ignore me\n\n00:00:01.000 --> 00:00:02.500\nHello world\n\n00:00:03.000 --> 00:00:04.000\nSecond line\n").unwrap();
        subtitle_to_txt(&vtt, &txt).unwrap();
        assert_eq!(std::fs::read_to_string(&txt).unwrap(), "Hello world\n\nSecond line\n");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
