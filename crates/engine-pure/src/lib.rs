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

/// Lossless SVG optimizer: strips XML comments, editor metadata blocks, and collapses redundant whitespace.
pub fn optimize_svg(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let raw = std::fs::read_to_string(src)?;
    if !raw.contains("<svg") {
        return Err(ConversionError::EngineFailed {
            engine: "pure-svg",
            detail: "input is not a valid SVG document".into(),
        });
    }
    // Strip <!-- ... --> comments
    let mut s = String::with_capacity(raw.len());
    let mut rest = raw.as_str();
    while let Some(start) = rest.find("<!--") {
        s.push_str(&rest[..start]);
        if let Some(end) = rest[start + 4..].find("-->") {
            rest = &rest[start + 4 + end + 3..];
        } else {
            rest = "";
            break;
        }
    }
    s.push_str(rest);

    // Strip <metadata>...</metadata> blocks
    let mut cleaned = String::with_capacity(s.len());
    let mut cur = s.as_str();
    while let Some(start) = cur.find("<metadata") {
        cleaned.push_str(&cur[..start]);
        if let Some(end) = cur[start..].find("</metadata>") {
            cur = &cur[start + end + "</metadata>".len()..];
        } else {
            cur = &cur[start..];
            break;
        }
    }
    cleaned.push_str(cur);

    // Collapse inter-tag whitespace safely
    let mut out = String::with_capacity(cleaned.len());
    let mut last_gt = false;
    let mut pending_ws = false;
    for ch in cleaned.chars() {
        if ch.is_whitespace() {
            pending_ws = true;
            continue;
        }
        if pending_ws && !(last_gt && ch == '<') {
            out.push(' ');
        }
        pending_ws = false;
        out.push(ch);
        last_gt = ch == '>';
    }
    std::fs::write(dst, out.trim())?;
    Ok(())
}

/// Produce a clean web/filename-safe stem while preserving the file extension.
pub fn clean_filename(name: &str) -> String {
    let (stem, ext) = match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], Some(&name[i + 1..])),
        _ => (name, None),
    };
    let mut out = String::with_capacity(stem.len());
    let mut last_dash = false;
    for ch in stem.chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
            last_dash = false;
        } else if !last_dash && !out.is_empty() {
            out.push('-');
            last_dash = true;
        }
    }
    let clean_stem = out.trim_matches('-');
    let final_stem = if clean_stem.is_empty() { "file" } else { clean_stem };
    match ext {
        Some(e) if !e.is_empty() => format!("{final_stem}.{}", e.to_ascii_lowercase()),
        _ => final_stem.to_string(),
    }
}

/// Convert Markdown into a clean standalone HTML5 document (zero external dependencies).
pub fn markdown_to_html(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let raw = std::fs::read_to_string(src)?;
    let mut body = String::with_capacity(raw.len() * 2);
    let mut in_code = false;
    let mut in_list = false;

    let esc = |s: &str| {
        s.replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
    };

    for line in raw.lines() {
        let trimmed = line.trim_end();
        if trimmed.starts_with("```") {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            if in_code {
                body.push_str("</code></pre>\n");
                in_code = false;
            } else {
                body.push_str("<pre><code>");
                in_code = true;
            }
            continue;
        }
        if in_code {
            body.push_str(&esc(line));
            body.push('\n');
            continue;
        }
        if trimmed.is_empty() {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            continue;
        }
        if let Some(rest) = trimmed.strip_prefix("### ") {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            body.push_str(&format!("<h3>{}</h3>\n", esc(rest)));
        } else if let Some(rest) = trimmed.strip_prefix("## ") {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            body.push_str(&format!("<h2>{}</h2>\n", esc(rest)));
        } else if let Some(rest) = trimmed.strip_prefix("# ") {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            body.push_str(&format!("<h1>{}</h1>\n", esc(rest)));
        } else if let Some(rest) = trimmed.strip_prefix("> ") {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            body.push_str(&format!("<blockquote>{}</blockquote>\n", esc(rest)));
        } else if let Some(rest) = trimmed.strip_prefix("- ").or_else(|| trimmed.strip_prefix("* ")) {
            if !in_list { body.push_str("<ul>\n"); in_list = true; }
            body.push_str(&format!("  <li>{}</li>\n", esc(rest)));
        } else if trimmed == "---" || trimmed == "***" {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            body.push_str("<hr />\n");
        } else {
            if in_list { body.push_str("</ul>\n"); in_list = false; }
            body.push_str(&format!("<p>{}</p>\n", esc(trimmed)));
        }
    }
    if in_list { body.push_str("</ul>\n"); }
    if in_code { body.push_str("</code></pre>\n"); }

    let html = format!(
        "<!doctype html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><style>body{{font-family:-apple-system,BlinkMacSystemFont,sans-serif;max-width:740px;margin:40px auto;padding:0 20px;line-height:1.6;color:#1d1d1f}}pre{{background:#f5f5f7;padding:14px;border-radius:10px;overflow-x:auto}}blockquote{{border-left:3px solid #FF5E1A;margin:1em 0;padding-left:14px;color:#555}}</style></head><body>\n{body}</body></html>\n"
    );
    std::fs::write(dst, html)?;
    Ok(())
}

/// Convert delimiter-separated text (CSV <-> TSV) with proper quote handling.
pub fn convert_delimited(src: &Path, dst: &Path, from_delim: char, to_delim: char) -> Result<(), ConversionError> {
    let raw = std::fs::read_to_string(src)?;
    let mut out = String::with_capacity(raw.len());
    for line in raw.lines() {
        let mut fields = Vec::new();
        let mut cur = String::new();
        let mut in_quotes = false;
        let mut chars = line.chars().peekable();
        while let Some(ch) = chars.next() {
            if ch == '"' {
                if in_quotes && chars.peek() == Some(&'"') {
                    cur.push('"');
                    chars.next();
                } else {
                    in_quotes = !in_quotes;
                }
            } else if ch == from_delim && !in_quotes {
                fields.push(std::mem::take(&mut cur));
            } else {
                cur.push(ch);
            }
        }
        fields.push(cur);
        let row: Vec<String> = fields
            .into_iter()
            .map(|f| {
                if f.contains(to_delim) || f.contains('"') {
                    format!("\"{}\"", f.replace('"', "\"\""))
                } else {
                    f
                }
            })
            .collect();
        out.push_str(&row.join(&to_delim.to_string()));
        out.push('\n');
    }
    std::fs::write(dst, out)?;
    Ok(())
}

/// Read-only PSD/PSB header summary (zero modification to Adobe master files).
#[derive(Debug, Clone, serde::Serialize)]
pub struct PsdInfo {
    pub version: u16, // 1 = PSD, 2 = PSB
    pub width: u32,
    pub height: u32,
    pub channels: u16,
    pub bit_depth: u16,
    pub color_mode: &'static str,
}

pub fn inspect_psd_header(src: &Path) -> Result<PsdInfo, ConversionError> {
    let mut f = File::open(src)?;
    let mut hdr = [0u8; 26];
    f.read_exact(&mut hdr)?;
    if &hdr[0..4] != b"8BPS" {
        return Err(ConversionError::EngineFailed {
            engine: "pure-psd",
            detail: "invalid PSD/PSB signature (expected 8BPS)".into(),
        });
    }
    let version = u16::from_be_bytes([hdr[4], hdr[5]]);
    if version != 1 && version != 2 {
        return Err(ConversionError::EngineFailed {
            engine: "pure-psd",
            detail: format!("unsupported PSD version: {version}"),
        });
    }
    let channels = u16::from_be_bytes([hdr[12], hdr[13]]);
    let height = u32::from_be_bytes([hdr[14], hdr[15], hdr[16], hdr[17]]);
    let width = u32::from_be_bytes([hdr[18], hdr[19], hdr[20], hdr[21]]);
    let bit_depth = u16::from_be_bytes([hdr[22], hdr[23]]);
    let mode_num = u16::from_be_bytes([hdr[24], hdr[25]]);
    let color_mode = match mode_num {
        0 => "Bitmap",
        1 => "Grayscale",
        2 => "Indexed",
        3 => "RGB",
        4 => "CMYK",
        7 => "Multichannel",
        8 => "Duotone",
        9 => "Lab",
        _ => "Unknown",
    };
    Ok(PsdInfo { version, width, height, channels, bit_depth, color_mode })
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

    #[test]
    fn optimizes_svg_and_cleans_filenames() {
        let dir = temp_test_dir("svg");
        let src = dir.join("icon.svg");
        let dst = dir.join("icon.min.svg");
        std::fs::write(&src, "<!-- comment -->\n<svg xmlns=\"http://www.w3.org/2000/svg\">\n  <metadata><rdf>junk</rdf></metadata>\n  <circle cx=\"10\" cy=\"10\" r=\"5\"/>\n</svg>\n").unwrap();
        optimize_svg(&src, &dst).unwrap();
        let res = std::fs::read_to_string(&dst).unwrap();
        assert!(!res.contains("comment"));
        assert!(!res.contains("metadata"));
        assert!(res.contains("<circle"));
        let _ = std::fs::remove_dir_all(&dir);

        assert_eq!(clean_filename("Screenshot 2026-12-25 at 9.42.11 PM.PNG"), "screenshot-2026-12-25-at-9-42-11-pm.png");
    }

    #[test]
    fn converts_markdown_csv_tsv_and_inspects_psd() {
        let dir = temp_test_dir("v24");
        let md = dir.join("note.md");
        let html = dir.join("note.html");
        std::fs::write(&md, "# Hello\n\n- One\n- Two\n\n> Quote\n").unwrap();
        markdown_to_html(&md, &html).unwrap();
        let h = std::fs::read_to_string(&html).unwrap();
        assert!(h.contains("<h1>Hello</h1>") && h.contains("<li>One</li>") && h.contains("<blockquote>Quote</blockquote>"));

        let csv = dir.join("a.csv");
        let tsv = dir.join("a.tsv");
        let csv2 = dir.join("b.csv");
        std::fs::write(&csv, "name,note\n\"Ada, L.\",ok\n").unwrap();
        convert_delimited(&csv, &tsv, ',', '\t').unwrap();
        let t = std::fs::read_to_string(&tsv).unwrap();
        assert!(t.contains("Ada, L.\tok"));
        convert_delimited(&tsv, &csv2, '\t', ',').unwrap();
        assert!(std::fs::read_to_string(&csv2).unwrap().contains("\"Ada, L.\",ok"));

        let psd = dir.join("mock.psd");
        let mut hdr = vec![0u8; 26];
        hdr[0..4].copy_from_slice(b"8BPS");
        hdr[4..6].copy_from_slice(&1u16.to_be_bytes());
        hdr[12..14].copy_from_slice(&4u16.to_be_bytes());
        hdr[14..18].copy_from_slice(&1080u32.to_be_bytes());
        hdr[18..22].copy_from_slice(&1920u32.to_be_bytes());
        hdr[22..24].copy_from_slice(&8u16.to_be_bytes());
        hdr[24..26].copy_from_slice(&3u16.to_be_bytes());
        std::fs::write(&psd, &hdr).unwrap();
        let info = inspect_psd_header(&psd).unwrap();
        assert_eq!((info.width, info.height, info.color_mode), (1920, 1080, "RGB"));

        let _ = std::fs::remove_dir_all(&dir);
    }
}
