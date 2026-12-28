mod xplat_tools;

use anyhow::{bail, Context, Result};
use clap::{Parser, Subcommand};
use core_engine::atomic::{cleanup_orphans, AtomicTempFile};
use core_engine::matrix::{self, QualityPreset, ALL_FORMATS};
use core_engine::probe::probe_file;
use core_engine::verify::verify_output;
use core_engine::{ConversionError, ConversionReceipt, Engine, Format};
use engine_ffmpeg::ProcessRegistry;
use serde::Deserialize;
use serde_json::json;
use std::collections::HashSet;
use std::io::{BufRead, BufReader, Write};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::{Arc, Mutex};

#[derive(Parser)]
#[command(name = "peel", about = "Airtight local macOS file converter in Rust")]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Convert one or more files with full pre-probe and post-verification
    Convert {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long)]
        to: String,

        #[arg(long, default_value = "balanced")]
        preset: String,

        #[arg(long)]
        out_dir: Option<PathBuf>,

        #[arg(long)]
        json: bool,
    },

    /// Smart same-format compression (safe non-destructive copy)
    Compress {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long, default_value = "compact")]
        preset: String,

        /// Optional target percentage of original file size (10-95)
        #[arg(long)]
        target_pct: Option<u32>,

        /// Optional exact target size in bytes (overrides --target-pct)
        #[arg(long)]
        target_bytes: Option<u64>,

        /// Optional codec override for video target-size shrink (h264, h265, av1, webm)
        #[arg(long)]
        codec: Option<String>,

        /// Optional maximum video height (e.g. 1080, 720, 480)
        #[arg(long)]
        max_height: Option<u32>,

        #[arg(long)]
        json: bool,
    },

    /// Losslessly strip audio track from video files (-c:v copy -an)
    Mute {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long)]
        json: bool,
    },

    /// Safely extract ZIP, TAR, or TAR.GZ archives into a sibling folder
    Extract {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long)]
        json: bool,
    },

    /// Export plain spoken dialogue text from SRT or VTT subtitles
    SubTxt {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long)]
        json: bool,
    },

    /// Fast lossless trim of video/audio between start and end seconds
    Trim {
        input: PathBuf,
        #[arg(long, default_value_t = 0.0)]
        start: f64,
        #[arg(long)]
        end: Option<f64>,
    },

    /// Change video playback speed (0.25x - 4.0x) with pitch-preserving audio
    Speed {
        input: PathBuf,
        #[arg(long, default_value_t = 1.5)]
        factor: f64,
    },

    /// Save a full-resolution PNG frame from a video
    Snapshot {
        input: PathBuf,
        #[arg(long, default_value_t = 0.0)]
        at: f64,
    },

    /// Loudness-normalize audio to -16 LUFS broadcast standard
    Normalize {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,
    },

    /// Render an orange waveform visualizer MP4 from an audio file
    Visualize {
        input: PathBuf,
    },

    /// Losslessly minify SVG files (strips comments, metadata, redundant whitespace)
    OptimizeSvg {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,
    },

    /// Rename files to clean lowercase web-safe names (kebab-case)
    CleanNames {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,
    },

    /// Read-only scan of a folder to estimate space savings (Reclaim Space)
    ScanFolder {
        dir: PathBuf,
        #[arg(long)]
        json: bool,
    },

    /// Convert Markdown (.md) to standalone HTML
    MdHtml {
        input: PathBuf,
    },

    /// Convert CSV to TSV or TSV to CSV
    Table {
        input: PathBuf,
        #[arg(long)]
        to: String,
    },

    /// Read-only Adobe PSD/PSB header inspector (never modifies original)
    InspectPsd {
        input: PathBuf,
    },

    /// Convert one or more images into a PDF using pure Rust (cross-platform)
    ImageToPdf {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,
    },

    /// Merge two or more PDF files into one combined PDF (cross-platform)
    PdfMerge {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,
    },

    /// Split a PDF into individual single-page PDFs (cross-platform)
    PdfSplit {
        input: PathBuf,
    },

    /// Scan an image offline for QR codes (cross-platform)
    ScanQr {
        input: PathBuf,
    },

    /// Extract plain text from a .docx file offline (cross-platform)
    DocxTxt {
        input: PathBuf,
    },

    /// Strip metadata into a clean verified copy via exiftool
    StripMetadata {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long)]
        json: bool,
    },

    /// Pack files/directories into a verified ZIP or TAR.GZ archive
    Archive {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long, default_value = "zip")]
        to: String,

        #[arg(long)]
        json: bool,
    },

    /// Inspect a file's real format using magic bytes (ignores extension)
    Probe {
        file: PathBuf,
    },

    /// Return valid common target formats for one or more input files
    Targets {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long)]
        json: bool,
    },

    /// Print the full typed conversion matrix
    Matrix,

    /// Verify local engine dependencies
    Doctor {
        #[arg(long)]
        json: bool,
    },

    /// Run persistent NDJSON daemon over stdin/stdout (used by Peel.app)
    Serve,

    /// Stop active peel jobs and clean up leftover temporary files
    Shutdown {
        #[arg(long)]
        dir: Option<PathBuf>,
    },
}

fn main() -> Result<()> {
    let cli = Cli::parse();

    match cli.command {
        Commands::Convert { inputs, to, preset, out_dir, json } => {
            let target = Format::from_name(&to)
                .with_context(|| format!("unknown target format: '{to}'"))?;
            let q = QualityPreset::from_name(&preset)
                .with_context(|| format!("unknown preset: '{preset}' (use max, balanced, compact, tiny)"))?;

            let mut receipts = Vec::new();
            let mut failed = 0usize;
            for input in &inputs {
                match run_conversion(input, target, q, out_dir.as_deref(), None, |_| {}) {
                    Ok((receipt, _)) => {
                        if !json {
                            println!(
                                "OK  {} -> {} ({:?}, {} bytes, verified)",
                                receipt.source.display(),
                                receipt.output.display(),
                                receipt.engine,
                                receipt.output_bytes
                            );
                        }
                        receipts.push(receipt);
                    }
                    Err(e) => {
                        failed += 1;
                        eprintln!("ERR {}: {e}", input.display());
                    }
                }
            }
            if json {
                println!("{}", serde_json::to_string_pretty(&receipts)?);
            }
            if failed > 0 {
                bail!("{failed} conversion(s) failed; no broken files were written");
            }
        }

        Commands::Compress { inputs, preset, target_pct, target_bytes, codec, max_height, json } => {
            let q = QualityPreset::from_name(&preset)
                .with_context(|| format!("unknown preset: '{preset}' (use max, balanced, compact, tiny)"))?;
            let mut receipts = Vec::new();
            let mut failed = 0usize;
            for input in &inputs {
                let res = if target_bytes.is_some() || target_pct.is_some() {
                    let target_fmt = codec.as_deref().and_then(Format::from_name);
                    let pct = target_pct.unwrap_or(50).clamp(10, 95);
                    run_shrink_target(input, pct, target_bytes, target_fmt, max_height, None, |_| {})
                } else {
                    run_compress(input, q, None, |_| {})
                };
                match res {
                    Ok((receipt, _)) => {
                        if !json {
                            println!("OK  {} -> {} ({} bytes, verified)", input.display(), receipt.output.display(), receipt.output_bytes);
                        }
                        receipts.push(receipt);
                    }
                    Err(e) => {
                        failed += 1;
                        eprintln!("ERR {}: {e}", input.display());
                    }
                }
            }
            if json {
                println!("{}", serde_json::to_string_pretty(&receipts)?);
            }
            if failed > 0 {
                bail!("{failed} compression(s) failed");
            }
        }

        Commands::Mute { inputs, json } => {
            let mut receipts = Vec::new();
            let mut failed = 0usize;
            for input in &inputs {
                match run_mute_video(input, None, |_| {}) {
                    Ok((receipt, _)) => {
                        if !json {
                            println!("OK  {} -> {} ({} bytes, muted)", input.display(), receipt.output.display(), receipt.output_bytes);
                        }
                        receipts.push(receipt);
                    }
                    Err(e) => {
                        failed += 1;
                        eprintln!("ERR {}: {e}", input.display());
                    }
                }
            }
            if json {
                println!("{}", serde_json::to_string_pretty(&receipts)?);
            }
            if failed > 0 {
                bail!("{failed} mute(s) failed");
            }
        }

        Commands::Extract { inputs, json } => {
            let mut outputs = Vec::new();
            let mut failed = 0usize;
            for input in &inputs {
                match run_extract_archive(input) {
                    Ok((out_dir, count)) => {
                        if !json {
                            println!("OK  {} -> {} ({count} file(s))", input.display(), out_dir.display());
                        }
                        outputs.push(out_dir);
                    }
                    Err(e) => {
                        failed += 1;
                        eprintln!("ERR {}: {e}", input.display());
                    }
                }
            }
            if json {
                println!("{}", serde_json::to_string_pretty(&outputs)?);
            }
            if failed > 0 {
                bail!("{failed} extraction(s) failed");
            }
        }

        Commands::SubTxt { inputs, json } => {
            let mut receipts = Vec::new();
            let mut failed = 0usize;
            for input in &inputs {
                match run_subtitle_txt(input) {
                    Ok((receipt, _)) => {
                        if !json {
                            println!("OK  {} -> {} ({} bytes)", input.display(), receipt.output.display(), receipt.output_bytes);
                        }
                        receipts.push(receipt);
                    }
                    Err(e) => {
                        failed += 1;
                        eprintln!("ERR {}: {e}", input.display());
                    }
                }
            }
            if json {
                println!("{}", serde_json::to_string_pretty(&receipts)?);
            }
            if failed > 0 {
                bail!("{failed} subtitle export(s) failed");
            }
        }

        Commands::Trim { input, start, end } => {
            let info = probe_file(&input)?;
            let stem = core_engine::atomic::clean_stem(&input);
            let synthetic = input.with_file_name(format!("{stem}-trimmed.{}", info.format.ext()));
            let tmp = AtomicTempFile::new(&synthetic, info.format, input.parent())?;
            engine_ffmpeg::trim_media(&input, tmp.temp_path(), start, end, info.format, None, |_| {})?;
            let bytes = verify_output(tmp.temp_path(), info.format)?;
            let out = tmp.commit()?;
            println!("OK  {} -> {} ({bytes} bytes, trimmed)", input.display(), out.display());
        }

        Commands::Speed { input, factor } => {
            let _ = probe_file(&input)?;
            let stem = core_engine::atomic::clean_stem(&input);
            let tag = format!("{factor:.2}x").replace('.', "p");
            let synthetic = input.with_file_name(format!("{stem}-{tag}.mp4"));
            let tmp = AtomicTempFile::new(&synthetic, Format::Mp4, input.parent())?;
            engine_ffmpeg::speed_video(&input, tmp.temp_path(), factor, Format::Mp4, None, |_| {})?;
            let bytes = verify_output(tmp.temp_path(), Format::Mp4)?;
            let out = tmp.commit()?;
            println!("OK  {} -> {} ({bytes} bytes, {factor}x)", input.display(), out.display());
        }

        Commands::Snapshot { input, at } => {
            let stem = core_engine::atomic::clean_stem(&input);
            let synthetic = input.with_file_name(format!("{stem}-frame.png"));
            let tmp = AtomicTempFile::new(&synthetic, Format::Png, input.parent())?;
            engine_ffmpeg::snapshot_video(&input, tmp.temp_path(), at)?;
            let bytes = verify_output(tmp.temp_path(), Format::Png)?;
            let out = tmp.commit()?;
            println!("OK  {} -> {} ({bytes} bytes, snapshot)", input.display(), out.display());
        }

        Commands::Normalize { inputs } => {
            for input in &inputs {
                let info = probe_file(input)?;
                let stem = core_engine::atomic::clean_stem(input);
                let out_fmt = match info.format { Format::Flac | Format::Wav | Format::Alac | Format::Aiff => info.format, _ => Format::Mp3 };
                let synthetic = input.with_file_name(format!("{stem}-norm.{}", out_fmt.ext()));
                let tmp = AtomicTempFile::new(&synthetic, out_fmt, input.parent())?;
                engine_ffmpeg::normalize_audio(input, tmp.temp_path(), out_fmt, None, |_| {})?;
                let bytes = verify_output(tmp.temp_path(), out_fmt)?;
                let out = tmp.commit()?;
                println!("OK  {} -> {} ({bytes} bytes, -16 LUFS)", input.display(), out.display());
            }
        }

        Commands::Visualize { input } => {
            let stem = core_engine::atomic::clean_stem(&input);
            let synthetic = input.with_file_name(format!("{stem}-wave.mp4"));
            let tmp = AtomicTempFile::new(&synthetic, Format::Mp4, input.parent())?;
            engine_ffmpeg::audio_visualizer(&input, tmp.temp_path(), None, |_| {})?;
            let bytes = verify_output(tmp.temp_path(), Format::Mp4)?;
            let out = tmp.commit()?;
            println!("OK  {} -> {} ({bytes} bytes, visualizer)", input.display(), out.display());
        }

        Commands::OptimizeSvg { inputs } => {
            for input in &inputs {
                let stem = input.file_stem().and_then(|s| s.to_str()).unwrap_or("image");
                let parent = input.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or_else(|| Path::new("."));
                let mut out = parent.join(format!("{stem}-min.svg"));
                let mut idx = 2usize;
                while out.exists() {
                    out = parent.join(format!("{stem}-min ({idx}).svg"));
                    idx += 1;
                }
                engine_pure::optimize_svg(input, &out)?;
                let bytes = std::fs::metadata(&out)?.len();
                println!("OK  {} -> {} ({bytes} bytes, minified SVG)", input.display(), out.display());
            }
        }

        Commands::CleanNames { inputs } => {
            for input in &inputs {
                let Some(fname) = input.file_name().and_then(|n| n.to_str()) else { continue };
                let cleaned = engine_pure::clean_filename(fname);
                let target = input.with_file_name(&cleaned);
                if target == *input {
                    println!("SKIP {} (already clean)", input.display());
                } else if target.exists() {
                    eprintln!("SKIP {} ({cleaned} already exists)", input.display());
                } else {
                    std::fs::rename(input, &target)?;
                    println!("OK  {} -> {}", input.display(), target.display());
                }
            }
        }

        Commands::ScanFolder { dir, json: as_json } => {
            let mut img_bytes = 0u64; let mut img_n = 0usize;
            let mut vid_bytes = 0u64; let mut vid_n = 0usize;
            let mut pdf_bytes = 0u64; let mut pdf_n = 0usize;
            let mut psd_bytes = 0u64; let mut psd_n = 0usize;
            if let Ok(entries) = std::fs::read_dir(&dir) {
                for entry in entries.flatten() {
                    let p = entry.path();
                    if !p.is_file() { continue; }
                    let sz = entry.metadata().map(|m| m.len()).unwrap_or(0);
                    let ext = p.extension().and_then(|e| e.to_str()).unwrap_or("").to_ascii_lowercase();
                    match ext.as_str() {
                        "png" | "jpg" | "jpeg" | "heic" | "tiff" | "bmp" => { img_bytes += sz; img_n += 1; }
                        "mp4" | "mov" | "mkv" | "avi" | "wmv" | "webm" => { vid_bytes += sz; vid_n += 1; }
                        "pdf" => { pdf_bytes += sz; pdf_n += 1; }
                        "psd" | "psb" => { psd_bytes += sz; psd_n += 1; }
                        _ => {}
                    }
                }
            }
            let total = img_bytes + vid_bytes + pdf_bytes + psd_bytes;
            let est_after = (img_bytes as f64 * 0.25 + vid_bytes as f64 * 0.35 + pdf_bytes as f64 * 0.45 + psd_bytes as f64 * 0.55) as u64;
            let est_save = total.saturating_sub(est_after);
            let report = json!({
                "directory": dir,
                "total_bytes": total,
                "estimated_after_bytes": est_after,
                "estimated_savings_bytes": est_save,
                "categories": {
                    "images": { "count": img_n, "bytes": img_bytes },
                    "videos": { "count": vid_n, "bytes": vid_bytes },
                    "pdfs": { "count": pdf_n, "bytes": pdf_bytes },
                    "psd": { "count": psd_n, "bytes": psd_bytes },
                }
            });
            if as_json {
                println!("{}", serde_json::to_string_pretty(&report)?);
            } else {
                println!("Folder: {}", dir.display());
                println!("  Images: {img_n} ({img_bytes} bytes)");
                println!("  Videos: {vid_n} ({vid_bytes} bytes)");
                println!("  PDFs:   {pdf_n} ({pdf_bytes} bytes)");
                println!("  PSDs:   {psd_n} ({psd_bytes} bytes)");
                println!("Estimated savings: ~{} MB", est_save / 1_048_576);
            }
        }

        Commands::MdHtml { input } => {
            let stem = input.file_stem().and_then(|s| s.to_str()).unwrap_or("document");
            let parent = input.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or_else(|| Path::new("."));
            let out = parent.join(format!("{stem}.html"));
            engine_pure::markdown_to_html(&input, &out)?;
            println!("OK  {} -> {} ({} bytes)", input.display(), out.display(), std::fs::metadata(&out)?.len());
        }

        Commands::Table { input, to } => {
            let ext = input.extension().and_then(|e| e.to_str()).unwrap_or("").to_ascii_lowercase();
            let to_l = to.to_ascii_lowercase();
            let (from_d, to_d) = match (ext.as_str(), to_l.as_str()) {
                ("csv", "tsv") => (',', '\t'),
                ("tsv", "csv") => ('\t', ','),
                _ => bail!("supported table conversions: csv <-> tsv"),
            };
            let stem = input.file_stem().and_then(|s| s.to_str()).unwrap_or("table");
            let parent = input.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or_else(|| Path::new("."));
            let out = parent.join(format!("{stem}.{to_l}"));
            engine_pure::convert_delimited(&input, &out, from_d, to_d)?;
            println!("OK  {} -> {} ({} bytes)", input.display(), out.display(), std::fs::metadata(&out)?.len());
        }

        Commands::InspectPsd { input } => {
            let info = engine_pure::inspect_psd_header(&input)?;
            println!("{}", serde_json::to_string_pretty(&info)?);
        }

        Commands::StripMetadata { inputs, json } => {
            let mut receipts = Vec::new();
            let mut failed = 0usize;
            for input in &inputs {
                match run_strip_metadata(input) {
                    Ok(path) => {
                        if !json {
                            println!("OK  {} -> {} (metadata stripped, verified)", input.display(), path.display());
                        }
                        receipts.push(path);
                    }
                    Err(e) => {
                        failed += 1;
                        eprintln!("ERR {}: {e}", input.display());
                    }
                }
            }
            if json {
                println!("{}", serde_json::to_string_pretty(&receipts)?);
            }
            if failed > 0 {
                bail!("{failed} metadata strip(s) failed");
            }
        }

        Commands::Archive { inputs, to, json } => {
            let target = Format::from_name(&to).with_context(|| format!("unknown archive format: '{to}'"))?;
            let path = run_archive_create(&inputs, target)?;
            if json {
                println!("{}", serde_json::to_string(&json!({ "output": path }))?);
            } else {
                println!("OK  packed {} item(s) -> {} (verified)", inputs.len(), path.display());
            }
        }

        Commands::Probe { file } => {
            let info = probe_file(&file)?;
            println!("{}", serde_json::to_string_pretty(&info)?);
        }

        Commands::Targets { inputs, json } => {
            let mut formats = Vec::with_capacity(inputs.len());
            for input in &inputs {
                formats.push(probe_file(input)?.format);
            }
            let targets = matrix::common_targets(&formats);
            let exts: Vec<&str> = targets.iter().map(|t| t.ext()).collect();
            if json {
                println!("{}", serde_json::to_string(&exts)?);
            } else {
                println!("{}", exts.join(", "));
            }
        }

        Commands::Matrix => {
            for &from in ALL_FORMATS {
                let targets = matrix::targets_for(from);
                if targets.is_empty() {
                    continue;
                }
                let list: Vec<&str> = targets.iter().map(|t| t.ext()).collect();
                println!("{:<6} -> {}", from.ext(), list.join(", "));
            }
        }

        Commands::Doctor { json } => {
            let checks = run_doctor();
            if json {
                println!("{}", serde_json::to_string(&checks)?);
            } else {
                for c in checks {
                    let badge = if c.ok {
                        "[OK]      "
                    } else if c.required {
                        "[MISSING] "
                    } else {
                        "[OPTIONAL]"
                    };
                    println!("{badge} {} — {}", c.name, c.detail);
                }
            }
        }

        Commands::ImageToPdf { inputs } => {
            for input in &inputs {
                let stem = core_engine::atomic::clean_stem(input);
                let out = input.with_file_name(format!("{stem}.pdf"));
                let out = if out.exists() { input.with_file_name(format!("{stem}-peel.pdf")) } else { out };
                xplat_tools::image_to_pdf(input, &out)?;
                println!("OK  {} -> {} (pure-rust-pdf)", input.display(), out.display());
            }
        }

        Commands::PdfMerge { inputs } => {
            let first = &inputs[0];
            let stem = core_engine::atomic::clean_stem(first);
            let out = first.with_file_name(format!("{stem}-merged.pdf"));
            let pages = xplat_tools::pdf_merge(&inputs, &out)?;
            println!("OK  merged {pages} page(s) -> {}", out.display());
        }

        Commands::PdfSplit { input } => {
            let outs = xplat_tools::pdf_split(&input)?;
            println!("OK  split into {} page(s) in {}", outs.len(), outs[0].parent().unwrap_or(Path::new(".")).display());
        }

        Commands::ScanQr { input } => {
            let found = xplat_tools::scan_qr(&input)?;
            if found.is_empty() {
                bail!("No QR code detected in {}", input.display());
            }
            for item in found {
                println!("{item}");
            }
        }

        Commands::DocxTxt { input } => {
            let stem = core_engine::atomic::clean_stem(&input);
            let out = input.with_file_name(format!("{stem}.txt"));
            let out = if out.exists() { input.with_file_name(format!("{stem}-peel.txt")) } else { out };
            let chars = xplat_tools::docx_to_txt(&input, &out)?;
            println!("OK  {} -> {} ({chars} chars)", input.display(), out.display());
        }

        Commands::Serve => {
            run_serve_loop()?;
        }

        Commands::Shutdown { dir } => {
            let sweep = dir.unwrap_or_else(|| PathBuf::from("."));
            let removed = cleanup_orphans(&sweep);
            println!("Peel shutdown complete. Removed {removed} temporary file(s) from {}.", sweep.display());
        }
    }

    Ok(())
}

// MARK: - Core Operations

fn run_conversion<F>(
    src: &Path,
    target: Format,
    preset: QualityPreset,
    out_dir: Option<&Path>,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(ConversionReceipt, f64)>
where
    F: FnMut(engine_ffmpeg::ProgressEvent),
{
    let info = probe_file(src)?;
    let plan = matrix::plan_with_preset(info.format, target, preset)?;
    let tmp = AtomicTempFile::new(src, target, out_dir)?;

    match plan.engine {
        Engine::Ffmpeg => engine_ffmpeg::convert_with_progress(&plan, src, tmp.temp_path(), registry, &mut on_progress)?,
        Engine::MacosNative => run_native_or_ffmpeg(&plan, src, tmp.temp_path())?,
        Engine::PureRust => engine_pure::convert(&plan, src, tmp.temp_path())?,
    }

    let output_bytes = verify_output(tmp.temp_path(), target)?;
    if target == Format::Pdf {
        engine_macos::verify_pdf_native(tmp.temp_path())?;
    }
    let final_path = tmp.commit()?;
    let savings_pct = compute_savings(info.size_bytes, output_bytes);

    Ok((
        ConversionReceipt {
            source: src.to_path_buf(),
            output: final_path,
            source_format: info.format,
            target_format: target,
            engine: plan.engine,
            output_bytes,
            verified: true,
        },
        savings_pct,
    ))
}

fn run_compress<F>(
    src: &Path,
    preset: QualityPreset,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(ConversionReceipt, f64)>
where
    F: FnMut(engine_ffmpeg::ProgressEvent),
{
    let info = probe_file(src)?;
    let plan = matrix::compression_plan(info.format, preset)?;
    let stem = src.file_stem().and_then(|s| s.to_str()).unwrap_or("file");
    let synthetic = src.with_file_name(format!("{stem}-compressed.{}", info.format.ext()));
    let tmp = AtomicTempFile::new(&synthetic, info.format, src.parent())?;

    match plan.engine {
        Engine::Ffmpeg => engine_ffmpeg::convert_with_progress(&plan, src, tmp.temp_path(), registry, &mut on_progress)?,
        Engine::MacosNative => run_native_or_ffmpeg(&plan, src, tmp.temp_path())?,
        Engine::PureRust => bail!("compression not supported for {:?}", info.format),
    }

    let output_bytes = verify_output(tmp.temp_path(), info.format)?;
    // Never-Bigger Guard: reject compressed copy if it failed to reduce file size
    if output_bytes >= info.size_bytes {
        bail!(
            "already optimal ({} bytes) — compressed output ({output_bytes} bytes) was not smaller; try a lower target or H.265/WebM",
            info.size_bytes
        );
    }
    let final_path = tmp.commit()?;
    let savings_pct = compute_savings(info.size_bytes, output_bytes);

    Ok((
        ConversionReceipt {
            source: src.to_path_buf(),
            output: final_path,
            source_format: info.format,
            target_format: info.format,
            engine: plan.engine,
            output_bytes,
            verified: true,
        },
        savings_pct,
    ))
}

fn run_shrink_target<F>(
    src: &Path,
    target_pct: u32,
    explicit_target_bytes: Option<u64>,
    codec_override: Option<Format>,
    max_height: Option<u32>,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(ConversionReceipt, f64)>
where
    F: FnMut(engine_ffmpeg::ProgressEvent),
{
    let info = probe_file(src)?;
    let effective_pct = if let Some(b) = explicit_target_bytes {
        (((b as f64) / (info.size_bytes.max(1) as f64)) * 100.0).round().clamp(5.0, 98.0) as u32
    } else {
        target_pct.clamp(10, 95)
    };
    let target_bytes = explicit_target_bytes
        .map(|b| b.max(1024))
        .unwrap_or_else(|| ((info.size_bytes as f64) * (target_pct.clamp(10, 95) as f64 / 100.0)).max(1024.0) as u64);
    let out_fmt = match info.format.family() {
        core_engine::Family::Video => codec_override.unwrap_or(Format::H265),
        _ => info.format,
    };
    let stem = core_engine::atomic::clean_stem(src);
    let synthetic = src.with_file_name(format!("{stem}-shrunk.{}", out_fmt.ext()));
    let tmp = AtomicTempFile::new(&synthetic, out_fmt, src.parent())?;

    let engine = match info.format.family() {
        core_engine::Family::Video => {
            engine_ffmpeg::shrink_video_to_target(src, tmp.temp_path(), target_bytes, out_fmt, max_height, registry, &mut on_progress)?;
            Engine::Ffmpeg
        }
        _ => {
            let preset = if effective_pct <= 25 {
                QualityPreset::Tiny
            } else if effective_pct <= 55 {
                QualityPreset::Compact
            } else if effective_pct <= 80 {
                QualityPreset::Balanced
            } else {
                QualityPreset::Max
            };
            let plan = matrix::compression_plan(info.format, preset)?;
            match plan.engine {
                Engine::Ffmpeg => engine_ffmpeg::convert_with_progress(&plan, src, tmp.temp_path(), registry, &mut on_progress)?,
                Engine::MacosNative => run_native_or_ffmpeg(&plan, src, tmp.temp_path())?,
                Engine::PureRust => bail!("target shrink not supported for {:?}", info.format),
            }
            plan.engine
        }
    };

    let output_bytes = verify_output(tmp.temp_path(), out_fmt)?;
    if output_bytes >= info.size_bytes {
        bail!(
            "already optimal ({} bytes) — shrunk output ({output_bytes} bytes) was not smaller; try H.265/WebM or a lower %",
            info.size_bytes
        );
    }
    let final_path = tmp.commit()?;
    let savings_pct = compute_savings(info.size_bytes, output_bytes);
    Ok((
        ConversionReceipt {
            source: src.to_path_buf(),
            output: final_path,
            source_format: info.format,
            target_format: out_fmt,
            engine,
            output_bytes,
            verified: true,
        },
        savings_pct,
    ))
}

fn run_native_or_ffmpeg(plan: &core_engine::matrix::ConversionPlan, src: &Path, dst: &Path) -> Result<(), ConversionError> {
    #[cfg(target_os = "macos")]
    {
        return engine_macos::convert(plan, src, dst);
    }
    #[cfg(not(target_os = "macos"))]
    {
        use core_engine::Family;
        if plan.to == Format::Pdf && matches!(plan.from.family(), Family::Image) {
            return xplat_tools::image_to_pdf(src, dst).map_err(|e| ConversionError::EngineFailed {
                engine: "pure-rust-pdf",
                detail: e.to_string(),
            });
        }
        if !matches!(plan.to.family(), Family::Image) {
            return Err(ConversionError::EngineFailed {
                engine: "peel-windows",
                detail: format!("{:?} conversion is not yet supported on Windows", plan.to),
            });
        }
        let mut cmd = Command::new(engine_ffmpeg::find_bin("ffmpeg"));
        cmd.arg("-y").arg("-v").arg("error").arg("-i").arg(engine_ffmpeg::safe_path_arg(src));
        match plan.to {
            Format::Jpg => {
                let q = match plan.preset {
                    QualityPreset::Max => "2",
                    QualityPreset::Balanced => "4",
                    QualityPreset::Compact => "9",
                    QualityPreset::Tiny => "18",
                };
                cmd.args(["-q:v", q]);
            }
            Format::Webp => {
                let q = match plan.preset {
                    QualityPreset::Max => "92",
                    QualityPreset::Balanced => "82",
                    QualityPreset::Compact => "64",
                    QualityPreset::Tiny => "42",
                };
                cmd.args(["-c:v", "libwebp", "-q:v", q]);
            }
            Format::Png => {
                cmd.args(["-compression_level", "6"]);
            }
            _ => {}
        }
        cmd.arg(dst);
        let out = cmd.output().map_err(|e| ConversionError::EngineFailed {
            engine: "ffmpeg",
            detail: format!("failed to launch ffmpeg: {e}"),
        })?;
        if !out.status.success() {
            return Err(ConversionError::EngineFailed {
                engine: "ffmpeg",
                detail: String::from_utf8_lossy(&out.stderr).trim().to_string(),
            });
        }
        Ok(())
    }
}

fn run_strip_metadata(src: &Path) -> Result<PathBuf> {
    let info = probe_file(src)?;
    let stem = core_engine::atomic::clean_stem(src);
    let synthetic = src.with_file_name(format!("{stem}-clean.{}", info.format.ext()));
    let tmp = AtomicTempFile::new(&synthetic, info.format, src.parent())?;

    let exif_attempt = Command::new(engine_ffmpeg::find_bin("exiftool"))
        .arg("-all=")
        .arg("-TagsFromFile")
        .arg("@")
        .arg("-Orientation")
        .arg("-ICC_Profile")
        .arg("-o")
        .arg(tmp.temp_path())
        .arg(engine_ffmpeg::safe_path_arg(src))
        .output();

    let used_exif = match exif_attempt {
        Ok(out) if out.status.success() => true,
        _ => false,
    };

    if !used_exif {
        // Portable fallback (used on Windows when exiftool is not installed): strip tags via bundled ffmpeg
        let out = Command::new(engine_ffmpeg::find_bin("ffmpeg"))
            .arg("-y")
            .arg("-v")
            .arg("error")
            .arg("-i")
            .arg(engine_ffmpeg::safe_path_arg(src))
            .arg("-map_metadata")
            .arg("-1")
            .arg("-c")
            .arg("copy")
            .arg(tmp.temp_path())
            .output()
            .context("failed to strip metadata via ffmpeg (exiftool not installed)")?;

        if !out.status.success() {
            // Some image formats (e.g. PNG/WebP) reject stream copy with -map_metadata -1; re-encode cleanly
            let out2 = Command::new(engine_ffmpeg::find_bin("ffmpeg"))
                .arg("-y")
                .arg("-v")
                .arg("error")
                .arg("-i")
                .arg(engine_ffmpeg::safe_path_arg(src))
                .arg("-map_metadata")
                .arg("-1")
                .arg(tmp.temp_path())
                .output()
                .context("failed to strip metadata via ffmpeg")?;
            if !out2.status.success() {
                return Err(ConversionError::EngineFailed {
                    engine: "ffmpeg",
                    detail: String::from_utf8_lossy(&out2.stderr).trim().to_string(),
                }
                .into());
            }
        }
    }

    verify_output(tmp.temp_path(), info.format)?;
    Ok(tmp.commit()?)
}

fn run_mute_video<F>(
    src: &Path,
    registry: Option<&ProcessRegistry>,
    mut on_progress: F,
) -> Result<(ConversionReceipt, f64)>
where
    F: FnMut(engine_ffmpeg::ProgressEvent),
{
    let info = probe_file(src)?;
    let stem = core_engine::atomic::clean_stem(src);
    let synthetic = src.with_file_name(format!("{stem}-muted.{}", info.format.ext()));
    let tmp = AtomicTempFile::new(&synthetic, info.format, src.parent())?;
    engine_ffmpeg::mute_video(src, tmp.temp_path(), info.format, registry, &mut on_progress)?;
    let output_bytes = verify_output(tmp.temp_path(), info.format)?;
    let final_path = tmp.commit()?;
    let savings_pct = compute_savings(info.size_bytes, output_bytes);
    Ok((
        ConversionReceipt {
            source: src.to_path_buf(),
            output: final_path,
            source_format: info.format,
            target_format: info.format,
            engine: Engine::Ffmpeg,
            output_bytes,
            verified: true,
        },
        savings_pct,
    ))
}

fn run_extract_archive(src: &Path) -> Result<(PathBuf, usize)> {
    let info = probe_file(src)?;
    let stem = core_engine::atomic::clean_stem(src);
    let parent = src.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or_else(|| Path::new("."));
    let mut out_dir = parent.join(&stem);
    let mut idx = 2usize;
    while out_dir.exists() {
        out_dir = parent.join(format!("{stem} ({idx})"));
        idx += 1;
    }
    match engine_pure::extract_archive(src, &out_dir, info.format) {
        Ok(count) => Ok((out_dir, count)),
        Err(e) => {
            let _ = std::fs::remove_dir_all(&out_dir);
            Err(e.into())
        }
    }
}

fn run_subtitle_txt(src: &Path) -> Result<(ConversionReceipt, f64)> {
    let info = probe_file(src)?;
    if !matches!(info.format, Format::Srt | Format::Vtt) {
        bail!("expected .srt or .vtt subtitle file, got {:?}", info.format);
    }
    let stem = core_engine::atomic::clean_stem(src);
    let synthetic = src.with_file_name(format!("{stem}.txt"));
    let tmp = AtomicTempFile::new(&synthetic, Format::Txt, src.parent())?;
    engine_pure::subtitle_to_txt(src, tmp.temp_path())?;
    let output_bytes = std::fs::metadata(tmp.temp_path())?.len();
    let final_path = tmp.commit()?;
    let savings_pct = compute_savings(info.size_bytes, output_bytes);
    Ok((
        ConversionReceipt {
            source: src.to_path_buf(),
            output: final_path,
            source_format: info.format,
            target_format: Format::Txt,
            engine: Engine::PureRust,
            output_bytes,
            verified: true,
        },
        savings_pct,
    ))
}

fn run_archive_create(inputs: &[PathBuf], target: Format) -> Result<PathBuf> {
    if !matches!(target, Format::Zip | Format::TarGz) {
        bail!("archive creation supports zip or tar.gz");
    }
    let first = inputs.first().context("no input files provided")?;
    let base_name = if inputs.len() == 1 {
        first.file_stem().and_then(|s| s.to_str()).unwrap_or("archive").to_string()
    } else {
        "Archive".to_string()
    };
    let parent = first.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or_else(|| Path::new("."));
    let synthetic = parent.join(format!("{base_name}.{}", target.ext()));
    let tmp = AtomicTempFile::new(&synthetic, target, Some(parent))?;

    engine_pure::create_archive(inputs, tmp.temp_path(), target)?;
    verify_output(tmp.temp_path(), target)?;
    Ok(tmp.commit()?)
}

fn compute_savings(src_bytes: u64, dst_bytes: u64) -> f64 {
    if src_bytes == 0 {
        return 0.0;
    }
    ((src_bytes as f64 - dst_bytes as f64) / src_bytes as f64) * 100.0
}

// MARK: - Persistent NDJSON Daemon (`peel serve`)

#[derive(Debug, Deserialize)]
struct ServeRequest {
    id: u64,
    cmd: String,
    #[serde(default)]
    paths: Vec<PathBuf>,
    to: Option<String>,
    preset: Option<String>,
    target_pct: Option<u32>,
    target_bytes: Option<u64>,
    codec: Option<String>,
    max_height: Option<u32>,
    start_secs: Option<f64>,
    end_secs: Option<f64>,
    factor: Option<f64>,
}

fn emit_json(writer: &Arc<Mutex<std::io::Stdout>>, value: serde_json::Value) {
    if let Ok(mut out) = writer.lock() {
        let _ = writeln!(out, "{value}");
        let _ = out.flush();
    }
}

fn run_serve_loop() -> Result<()> {
    let stdout = Arc::new(Mutex::new(std::io::stdout()));
    let registry = ProcessRegistry::default();
    let touched_dirs: Arc<Mutex<HashSet<PathBuf>>> = Arc::new(Mutex::new(HashSet::new()));

    let stdin = std::io::stdin();
    for line in BufReader::new(stdin.lock()).lines().map_while(Result::ok) {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let req: ServeRequest = match serde_json::from_str(trimmed) {
            Ok(r) => r,
            Err(e) => {
                emit_json(&stdout, json!({ "id": 0, "event": "error", "detail": format!("bad json: {e}") }));
                continue;
            }
        };

        // Record directories so shutdown always sweeps any leftover temp files
        if let Ok(mut dirs) = touched_dirs.lock() {
            for p in &req.paths {
                if let Some(parent) = p.parent().filter(|d| !d.as_os_str().is_empty()) {
                    dirs.insert(parent.to_path_buf());
                }
            }
        }

        match req.cmd.as_str() {
            "ping" => {
                emit_json(&stdout, json!({ "id": req.id, "event": "pong" }));
            }

            "doctor" => {
                let caps = engine_ffmpeg::probe_capabilities();
                emit_json(&stdout, json!({ "id": req.id, "event": "doctor", "checks": run_doctor(), "capabilities": caps }));
            }

            "cancel" => {
                registry.kill_all();
                emit_json(&stdout, json!({ "id": req.id, "event": "cancelled" }));
            }

            "shutdown" => {
                registry.kill_all();
                let mut removed = 0usize;
                if let Ok(dirs) = touched_dirs.lock() {
                    for d in dirs.iter() {
                        removed += cleanup_orphans(d);
                    }
                }
                emit_json(&stdout, json!({ "id": req.id, "event": "shutdown_ack", "removed_tmp": removed }));
                break;
            }

            "probe_targets" => {
                let mut formats = Vec::new();
                let mut total_bytes = 0u64;
                let mut err_msg: Option<String> = None;
                for p in &req.paths {
                    match probe_file(p) {
                        Ok(info) => {
                            total_bytes += info.size_bytes;
                            formats.push(info.format);
                        }
                        Err(e) => {
                            err_msg = Some(e.to_string());
                            break;
                        }
                    }
                }
                if let Some(detail) = err_msg {
                    emit_json(&stdout, json!({ "id": req.id, "event": "failed", "stage": "probe", "detail": detail }));
                } else {
                    let common = matrix::common_targets(&formats);
                    let src_exts: Vec<&str> = formats.iter().map(|f| f.ext()).collect();
                    let target_exts: Vec<&str> = common.iter().map(|f| f.ext()).collect();
                    emit_json(
                        &stdout,
                        json!({
                            "id": req.id,
                            "event": "targets",
                            "source_formats": src_exts,
                            "formats": target_exts,
                            "total_bytes": total_bytes,
                            "count": req.paths.len()
                        }),
                    );
                }
            }

            "convert" => {
                let out = stdout.clone();
                let reg = registry.clone();
                std::thread::spawn(move || {
                    let Some(to_raw) = req.to.as_deref() else {
                        emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "args", "detail": "missing 'to'" }));
                        return;
                    };
                    let Some(target) = Format::from_name(to_raw) else {
                        emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "args", "detail": format!("unknown format '{to_raw}'") }));
                        return;
                    };
                    let preset = req.preset.as_deref().and_then(QualityPreset::from_name).unwrap_or_default();
                    let total = req.paths.len().max(1);
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": total, "to": target.ext() }));

                    let mut completed = Vec::new();
                    for (idx, p) in req.paths.iter().enumerate() {
                        let base_pct = (idx as f32 / total as f32) * 100.0;
                        let span_pct = 100.0 / total as f32;
                        let res = run_conversion(p, target, preset, None, Some(&reg), |ev| {
                            let pct = base_pct + (ev.percent / 100.0) * span_pct;
                            emit_json(&out, json!({
                                "id": req.id,
                                "event": "progress",
                                "pct": pct,
                                "speed": ev.speed,
                                "eta_secs": ev.eta_secs
                            }));
                        });
                        match res {
                            Ok((receipt, savings_pct)) => {
                                emit_json(&out, json!({ "id": req.id, "event": "verifying", "stage": "committed" }));
                                completed.push(json!({ "receipt": receipt, "savings_pct": savings_pct }));
                            }
                            Err(e) => {
                                emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "convert", "detail": e.to_string() }));
                                return;
                            }
                        }
                    }
                    emit_json(&out, json!({ "id": req.id, "event": "completed", "items": completed }));
                });
            }

            "shrink" => {
                let out = stdout.clone();
                let reg = registry.clone();
                reg.reset_cancel();
                std::thread::spawn(move || {
                    let pct = req.target_pct.unwrap_or(50).clamp(10, 95);
                    let codec_fmt = req.codec.as_deref().and_then(Format::from_name);
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": req.paths.len(), "to": format!("{pct}%") }));
                    let mut completed = Vec::new();
                    for p in &req.paths {
                        if reg.is_cancelled() {
                            emit_json(&out, json!({ "id": req.id, "event": "cancelled" }));
                            return;
                        }
                        match run_shrink_target(p, pct, req.target_bytes, codec_fmt, req.max_height, Some(&reg), |ev| {
                            emit_json(&out, json!({ "id": req.id, "event": "progress", "pct": ev.percent, "speed": ev.speed, "eta_secs": ev.eta_secs }));
                        }) {
                            Ok((receipt, savings_pct)) => {
                                completed.push(json!({ "receipt": receipt, "savings_pct": savings_pct }));
                            }
                            Err(e) => {
                                if reg.is_cancelled() {
                                    emit_json(&out, json!({ "id": req.id, "event": "cancelled" }));
                                } else {
                                    emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "shrink", "detail": e.to_string() }));
                                }
                                return;
                            }
                        }
                    }
                    emit_json(&out, json!({ "id": req.id, "event": "completed", "items": completed }));
                });
            }

            "compress" => {
                let out = stdout.clone();
                let reg = registry.clone();
                std::thread::spawn(move || {
                    let preset = req.preset.as_deref().and_then(QualityPreset::from_name).unwrap_or(QualityPreset::Compact);
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": req.paths.len(), "to": "compressed" }));
                    let mut completed = Vec::new();
                    for p in &req.paths {
                        match run_compress(p, preset, Some(&reg), |ev| {
                            emit_json(&out, json!({ "id": req.id, "event": "progress", "pct": ev.percent, "speed": ev.speed, "eta_secs": ev.eta_secs }));
                        }) {
                            Ok((receipt, savings_pct)) => {
                                completed.push(json!({ "receipt": receipt, "savings_pct": savings_pct }));
                            }
                            Err(e) => {
                                emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "compress", "detail": e.to_string() }));
                                return;
                            }
                        }
                    }
                    emit_json(&out, json!({ "id": req.id, "event": "completed", "items": completed }));
                });
            }

            "strip_metadata" => {
                let out = stdout.clone();
                std::thread::spawn(move || {
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": req.paths.len(), "to": "clean" }));
                    let mut completed = Vec::new();
                    for p in &req.paths {
                        match run_strip_metadata(p) {
                            Ok(path) => {
                                let bytes = std::fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
                                completed.push(json!({
                                    "receipt": {
                                        "source": p,
                                        "output": path,
                                        "output_bytes": bytes,
                                        "engine": "exiftool",
                                        "verified": true
                                    },
                                    "savings_pct": 0.0
                                }));
                            }
                            Err(e) => {
                                emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "strip_metadata", "detail": e.to_string() }));
                                return;
                            }
                        }
                    }
                    emit_json(&out, json!({ "id": req.id, "event": "completed", "items": completed }));
                });
            }

            "mute" => {
                let out = stdout.clone();
                let reg = registry.clone();
                reg.reset_cancel();
                std::thread::spawn(move || {
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": req.paths.len(), "to": "muted" }));
                    let mut completed = Vec::new();
                    for p in &req.paths {
                        match run_mute_video(p, Some(&reg), |ev| {
                            emit_json(&out, json!({ "id": req.id, "event": "progress", "pct": ev.percent, "speed": ev.speed, "eta_secs": ev.eta_secs }));
                        }) {
                            Ok((receipt, savings_pct)) => completed.push(json!({ "receipt": receipt, "savings_pct": savings_pct })),
                            Err(e) => {
                                emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "mute", "detail": e.to_string() }));
                                return;
                            }
                        }
                    }
                    emit_json(&out, json!({ "id": req.id, "event": "completed", "items": completed }));
                });
            }

            "extract" => {
                let out = stdout.clone();
                std::thread::spawn(move || {
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": req.paths.len(), "to": "extracted" }));
                    let mut completed = Vec::new();
                    for p in &req.paths {
                        match run_extract_archive(p) {
                            Ok((dir, _)) => {
                                completed.push(json!({
                                    "receipt": {
                                        "source": p,
                                        "output": dir,
                                        "output_bytes": 0,
                                        "engine": "purerust",
                                        "verified": true
                                    },
                                    "savings_pct": 0.0
                                }));
                            }
                            Err(e) => {
                                emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "extract", "detail": e.to_string() }));
                                return;
                            }
                        }
                    }
                    emit_json(&out, json!({ "id": req.id, "event": "completed", "items": completed }));
                });
            }

            "sub_txt" => {
                let out = stdout.clone();
                std::thread::spawn(move || {
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": req.paths.len(), "to": "txt" }));
                    let mut completed = Vec::new();
                    for p in &req.paths {
                        match run_subtitle_txt(p) {
                            Ok((receipt, savings_pct)) => completed.push(json!({ "receipt": receipt, "savings_pct": savings_pct })),
                            Err(e) => {
                                emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "sub_txt", "detail": e.to_string() }));
                                return;
                            }
                        }
                    }
                    emit_json(&out, json!({ "id": req.id, "event": "completed", "items": completed }));
                });
            }

            "trim" => {
                let out = stdout.clone();
                let reg = registry.clone();
                reg.reset_cancel();
                std::thread::spawn(move || {
                    let Some(p) = req.paths.first() else {
                        emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "trim", "detail": "missing input path" }));
                        return;
                    };
                    let info = match probe_file(p) {
                        Ok(i) => i,
                        Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "trim", "detail": e.to_string() })); return; }
                    };
                    let stem = core_engine::atomic::clean_stem(p);
                    let synthetic = p.with_file_name(format!("{stem}-trimmed.{}", info.format.ext()));
                    let tmp = match AtomicTempFile::new(&synthetic, info.format, p.parent()) {
                        Ok(t) => t,
                        Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "trim", "detail": e.to_string() })); return; }
                    };
                    match engine_ffmpeg::trim_media(p, tmp.temp_path(), req.start_secs.unwrap_or(0.0), req.end_secs, info.format, Some(&reg), |ev| {
                        emit_json(&out, json!({ "id": req.id, "event": "progress", "pct": ev.percent, "speed": ev.speed }));
                    }).and_then(|_| verify_output(tmp.temp_path(), info.format)) {
                        Ok(bytes) => {
                            if let Ok(final_p) = tmp.commit() {
                                emit_json(&out, json!({ "id": req.id, "event": "completed", "items": [{ "receipt": { "source": p, "output": final_p, "output_bytes": bytes, "engine": "ffmpeg", "verified": true }, "savings_pct": compute_savings(info.size_bytes, bytes) }] }));
                            }
                        }
                        Err(e) => emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "trim", "detail": e.to_string() })),
                    }
                });
            }

            "speed" => {
                let out = stdout.clone();
                let reg = registry.clone();
                reg.reset_cancel();
                std::thread::spawn(move || {
                    let Some(p) = req.paths.first() else { return; };
                    let factor = req.factor.unwrap_or(1.5).clamp(0.25, 4.0);
                    let info = match probe_file(p) { Ok(i) => i, Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "speed", "detail": e.to_string() })); return; } };
                    let stem = core_engine::atomic::clean_stem(p);
                    let synthetic = p.with_file_name(format!("{stem}-speed.mp4"));
                    let tmp = match AtomicTempFile::new(&synthetic, Format::Mp4, p.parent()) { Ok(t) => t, Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "speed", "detail": e.to_string() })); return; } };
                    match engine_ffmpeg::speed_video(p, tmp.temp_path(), factor, Format::Mp4, Some(&reg), |ev| {
                        emit_json(&out, json!({ "id": req.id, "event": "progress", "pct": ev.percent, "speed": ev.speed }));
                    }).and_then(|_| verify_output(tmp.temp_path(), Format::Mp4)) {
                        Ok(bytes) => {
                            if let Ok(final_p) = tmp.commit() {
                                emit_json(&out, json!({ "id": req.id, "event": "completed", "items": [{ "receipt": { "source": p, "output": final_p, "output_bytes": bytes, "engine": "ffmpeg", "verified": true }, "savings_pct": compute_savings(info.size_bytes, bytes) }] }));
                            }
                        }
                        Err(e) => emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "speed", "detail": e.to_string() })),
                    }
                });
            }

            "snapshot" => {
                let out = stdout.clone();
                std::thread::spawn(move || {
                    let Some(p) = req.paths.first() else { return; };
                    let stem = core_engine::atomic::clean_stem(p);
                    let synthetic = p.with_file_name(format!("{stem}-frame.png"));
                    let tmp = match AtomicTempFile::new(&synthetic, Format::Png, p.parent()) { Ok(t) => t, Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "snapshot", "detail": e.to_string() })); return; } };
                    match engine_ffmpeg::snapshot_video(p, tmp.temp_path(), req.start_secs.unwrap_or(0.0)).and_then(|_| verify_output(tmp.temp_path(), Format::Png)) {
                        Ok(bytes) => {
                            if let Ok(final_p) = tmp.commit() {
                                emit_json(&out, json!({ "id": req.id, "event": "completed", "items": [{ "receipt": { "source": p, "output": final_p, "output_bytes": bytes, "engine": "ffmpeg", "verified": true }, "savings_pct": 0.0 }] }));
                            }
                        }
                        Err(e) => emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "snapshot", "detail": e.to_string() })),
                    }
                });
            }

            "normalize" => {
                let out = stdout.clone();
                let reg = registry.clone();
                reg.reset_cancel();
                std::thread::spawn(move || {
                    let Some(p) = req.paths.first() else { return; };
                    let info = match probe_file(p) { Ok(i) => i, Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "normalize", "detail": e.to_string() })); return; } };
                    let out_fmt = match info.format { Format::Flac | Format::Wav | Format::Alac | Format::Aiff => info.format, _ => Format::Mp3 };
                    let stem = core_engine::atomic::clean_stem(p);
                    let synthetic = p.with_file_name(format!("{stem}-norm.{}", out_fmt.ext()));
                    let tmp = match AtomicTempFile::new(&synthetic, out_fmt, p.parent()) { Ok(t) => t, Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "normalize", "detail": e.to_string() })); return; } };
                    match engine_ffmpeg::normalize_audio(p, tmp.temp_path(), out_fmt, Some(&reg), |ev| {
                        emit_json(&out, json!({ "id": req.id, "event": "progress", "pct": ev.percent, "speed": ev.speed }));
                    }).and_then(|_| verify_output(tmp.temp_path(), out_fmt)) {
                        Ok(bytes) => {
                            if let Ok(final_p) = tmp.commit() {
                                emit_json(&out, json!({ "id": req.id, "event": "completed", "items": [{ "receipt": { "source": p, "output": final_p, "output_bytes": bytes, "engine": "ffmpeg", "verified": true }, "savings_pct": compute_savings(info.size_bytes, bytes) }] }));
                            }
                        }
                        Err(e) => emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "normalize", "detail": e.to_string() })),
                    }
                });
            }

            "visualize" => {
                let out = stdout.clone();
                let reg = registry.clone();
                reg.reset_cancel();
                std::thread::spawn(move || {
                    let Some(p) = req.paths.first() else { return; };
                    let stem = core_engine::atomic::clean_stem(p);
                    let synthetic = p.with_file_name(format!("{stem}-wave.mp4"));
                    let tmp = match AtomicTempFile::new(&synthetic, Format::Mp4, p.parent()) { Ok(t) => t, Err(e) => { emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "visualize", "detail": e.to_string() })); return; } };
                    match engine_ffmpeg::audio_visualizer(p, tmp.temp_path(), Some(&reg), |ev| {
                        emit_json(&out, json!({ "id": req.id, "event": "progress", "pct": ev.percent, "speed": ev.speed }));
                    }).and_then(|_| verify_output(tmp.temp_path(), Format::Mp4)) {
                        Ok(bytes) => {
                            if let Ok(final_p) = tmp.commit() {
                                emit_json(&out, json!({ "id": req.id, "event": "completed", "items": [{ "receipt": { "source": p, "output": final_p, "output_bytes": bytes, "engine": "ffmpeg", "verified": true }, "savings_pct": 0.0 }] }));
                            }
                        }
                        Err(e) => emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "visualize", "detail": e.to_string() })),
                    }
                });
            }

            "archive_create" => {
                let out = stdout.clone();
                std::thread::spawn(move || {
                    let target = req.to.as_deref().and_then(Format::from_name).unwrap_or(Format::Zip);
                    emit_json(&out, json!({ "id": req.id, "event": "started", "count": req.paths.len(), "to": target.ext() }));
                    match run_archive_create(&req.paths, target) {
                        Ok(path) => {
                            let bytes = std::fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
                            emit_json(&out, json!({
                                "id": req.id,
                                "event": "completed",
                                "items": [{
                                    "receipt": {
                                        "source": req.paths.first(),
                                        "output": path,
                                        "output_bytes": bytes,
                                        "engine": "purerust",
                                        "verified": true
                                    },
                                    "savings_pct": 0.0
                                }]
                            }));
                        }
                        Err(e) => {
                            emit_json(&out, json!({ "id": req.id, "event": "failed", "stage": "archive", "detail": e.to_string() }));
                        }
                    }
                });
            }

            other => {
                emit_json(&stdout, json!({ "id": req.id, "event": "failed", "stage": "cmd", "detail": format!("unknown cmd '{other}'") }));
            }
        }
    }

    // Ensure child FFmpeg processes never outlive stdin EOF
    registry.kill_all();
    Ok(())
}

// MARK: - Doctor

#[derive(serde::Serialize)]
struct DoctorCheck {
    name: String,
    ok: bool,
    required: bool,
    detail: String,
}

fn run_doctor() -> Vec<DoctorCheck> {
    let mut checks = vec![
        check_bin("ffmpeg", &["-version"], true),
        check_bin("ffprobe", &["-version"], true),
        check_bin("cwebp", &["-version"], true),
    ];
    #[cfg(target_os = "macos")]
    {
        checks.push(check_bin("/usr/bin/sips", &["--version"], true));
        checks.push(check_bin("/usr/bin/textutil", &["-help"], true));
    }
    checks.push(check_bin("exiftool", &["-ver"], false));
    #[cfg(target_os = "macos")]
    {
        let has_native = engine_macos::find_native_helper().is_some();
        checks.push(DoctorCheck {
            name: "peel-native".to_string(),
            ok: has_native,
            required: false,
            detail: if has_native { "bundled".into() } else { "fallback to sips".into() },
        });
    }
    checks
}

fn check_bin(name: &str, args: &[&str], required: bool) -> DoctorCheck {
    let resolved = if name.starts_with('/') {
        PathBuf::from(name)
    } else {
        engine_ffmpeg::find_bin(name)
    };
    match Command::new(&resolved).args(args).output() {
        Ok(out) if out.status.success() => {
            let first = String::from_utf8_lossy(&out.stdout)
                .lines()
                .next()
                .unwrap_or("ok")
                .trim()
                .to_string();
            DoctorCheck {
                name: name.to_string(),
                ok: true,
                required,
                detail: first,
            }
        }
        _ => DoctorCheck {
            name: name.to_string(),
            ok: false,
            required,
            detail: "not found".to_string(),
        },
    }
}
