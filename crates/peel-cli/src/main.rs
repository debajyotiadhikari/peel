use anyhow::{bail, Context, Result};
use clap::{Parser, Subcommand};
use core_engine::atomic::{cleanup_orphans, AtomicTempFile};
use core_engine::matrix::{self, ALL_FORMATS};
use core_engine::probe::probe_file;
use core_engine::verify::verify_output;
use core_engine::{ConversionReceipt, Engine, Format};
use std::path::{Path, PathBuf};
use std::process::Command;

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
        /// Input file path(s)
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        /// Target format (e.g. jpg, png, heic, webp, mp4, mov, mkv, mp3, wav, pdf, srt, vtt, zip, targz)
        #[arg(long)]
        to: String,

        /// Optional output directory (defaults to next to each source file)
        #[arg(long)]
        out_dir: Option<PathBuf>,

        /// Output machine-readable JSON receipts
        #[arg(long)]
        json: bool,
    },

    /// Inspect a file's real format using magic bytes (ignores extension)
    Probe {
        file: PathBuf,
    },

    /// Return valid common target formats for one or more input files (used by Peel.app wheel)
    Targets {
        #[arg(required = true)]
        inputs: Vec<PathBuf>,

        #[arg(long)]
        json: bool,
    },

    /// Print the full typed conversion matrix
    Matrix,

    /// Verify local engine dependencies (ffmpeg, ffprobe, sips, exiftool)
    Doctor,

    /// Stop active peel jobs and clean up leftover temporary files
    Shutdown {
        /// Directory to sweep for orphaned .peel-tmp-* files (defaults to current dir)
        #[arg(long)]
        dir: Option<PathBuf>,
    },
}

fn main() -> Result<()> {
    let cli = Cli::parse();

    match cli.command {
        Commands::Convert { inputs, to, out_dir, json } => {
            let target = Format::from_name(&to)
                .with_context(|| format!("unknown target format: '{to}'"))?;

            let mut receipts = Vec::new();
            let mut failed = 0usize;

            for input in &inputs {
                match run_conversion(input, target, out_dir.as_deref()) {
                    Ok(receipt) => {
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

        Commands::Doctor => {
            check_bin("ffmpeg", &["-version"], true);
            check_bin("ffprobe", &["-version"], true);
            check_bin("cwebp", &["-version"], true);
            check_bin("/usr/bin/sips", &["--version"], true);
            check_bin("exiftool", &["-ver"], false);
        }

        Commands::Shutdown { dir } => {
            let sweep = dir.unwrap_or_else(|| PathBuf::from("."));
            let removed = cleanup_orphans(&sweep);
            println!("Peel shutdown complete. Removed {removed} temporary file(s) from {}.", sweep.display());
        }
    }

    Ok(())
}

fn run_conversion(src: &Path, target: Format, out_dir: Option<&Path>) -> Result<ConversionReceipt> {
    // Stage 1: Deep input probe
    let info = probe_file(src)?;

    // Stage 2: Explicit compatibility plan
    let plan = matrix::plan(info.format, target)?;

    // Stage 3: Atomic temp file in SAME directory as destination
    let tmp = AtomicTempFile::new(src, target, out_dir)?;

    // Execute via routed engine
    match plan.engine {
        Engine::Ffmpeg => engine_ffmpeg::convert(&plan, src, tmp.temp_path())?,
        Engine::MacosNative => engine_macos::convert(&plan, src, tmp.temp_path())?,
        Engine::PureRust => engine_pure::convert(&plan, src, tmp.temp_path())?,
    }

    // Stage 4: Mandatory verification gate (if this fails, AtomicTempFile::drop deletes temp)
    let output_bytes = verify_output(tmp.temp_path(), target)?;

    // Stage 5: Atomic commit
    let final_path = tmp.commit()?;

    Ok(ConversionReceipt {
        source: src.to_path_buf(),
        output: final_path,
        source_format: info.format,
        target_format: target,
        engine: plan.engine,
        output_bytes,
        verified: true,
    })
}

fn check_bin(name: &str, args: &[&str], required: bool) {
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
            println!("[OK]      {name} — {first}");
        }
        _ => {
            if required {
                println!("[MISSING] {name} (required — run `brew install ffmpeg` if ffmpeg/ffprobe)");
            } else {
                println!("[OPTIONAL] {name} not found (recommended for full metadata stripping)");
            }
        }
    }
}
