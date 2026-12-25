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
        (from, to) => Err(ConversionError::UnsupportedConversion { from, to }),
    }
}

fn srt_to_vtt(src: &Path, dst: &Path) -> Result<(), ConversionError> {
    let raw = std::fs::read_to_string(src)?;
    let normalized = raw.trim_start_matches('\u{feff}').replace("\r\n", "\n");
    let mut out = String::from("WEBVTT\n\n");

    for block in normalized.split("\n\n") {
        let lines: Vec<&str> = block.lines().collect();
        if lines.is_empty() {
            continue;
        }
        let timing_idx = lines.iter().position(|l| l.contains("-->"));
        let Some(idx) = timing_idx else { continue };
        let timing = lines[idx].replace(',', ".");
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

    for block in normalized.split("\n\n") {
        let trimmed = block.trim();
        if trimmed.is_empty() || trimmed.starts_with("WEBVTT") || trimmed.starts_with("NOTE") {
            continue;
        }
        let lines: Vec<&str> = block.lines().collect();
        let Some(idx) = lines.iter().position(|l| l.contains("-->")) else {
            continue;
        };
        let timing = lines[idx].replace('.', ",");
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

fn validate_safe_rel_path(name: &str) -> Result<PathBuf, ConversionError> {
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
    let writer: Box<dyn Write> = if gzip {
        Box::new(GzEncoder::new(out_file, Compression::default()))
    } else {
        Box::new(out_file)
    };
    let mut tar = Builder::new(writer);

    for i in 0..zip.len() {
        let mut entry = zip.by_index(i).map_err(|e| ConversionError::EngineFailed {
            engine: "pure-zip",
            detail: e.to_string(),
        })?;
        let safe_path = validate_safe_rel_path(entry.name())?;
        if entry.is_dir() {
            continue;
        }
        let mut buf = Vec::new();
        entry.read_to_end(&mut buf)?;
        let mut header = Header::new_gnu();
        header.set_size(buf.len() as u64);
        header.set_mode(0o644);
        header.set_cksum();
        tar.append_data(&mut header, safe_path, buf.as_slice())?;
    }

    tar.finish()?;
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
        let raw_path = entry.path()?.to_string_lossy().to_string();
        let safe_path = validate_safe_rel_path(&raw_path)?;
        if entry.header().entry_type().is_dir() {
            continue;
        }
        let mut buf = Vec::new();
        entry.read_to_end(&mut buf)?;
        zip.start_file(safe_path.to_string_lossy(), options)
            .map_err(|e| ConversionError::EngineFailed {
                engine: "pure-tar",
                detail: e.to_string(),
            })?;
        zip.write_all(&buf)?;
    }

    zip.finish().map_err(|e| ConversionError::EngineFailed {
        engine: "pure-tar",
        detail: e.to_string(),
    })?;
    Ok(())
}
