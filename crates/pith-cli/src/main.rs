mod worker;

use std::path::PathBuf;
use std::process::ExitCode;
use std::time::Instant;

use clap::Parser;
use pith_core::{
    BackupPolicy, CancelRegistry, FileOutcome, FileStatus, OptimizeOptions, Preset, QualityMode,
    QueuedTask, build_thread_pool, process_batch_in_pool, scan_paths,
};
use serde::Serialize;

#[derive(Debug, Parser)]
#[command(
    name = "pith",
    version,
    about = "Offline, strictly lossless batch image optimizer for macOS (PNG, JPEG, WebP, SVG)"
)]
struct Cli {
    /// Files or directories to optimize recursively
    #[arg(value_name = "PATHS")]
    paths: Vec<PathBuf>,

    /// Quality mode: lossless (bit-exact) | smart (TinyPNG-grade perceptual)
    #[arg(short = 'm', long = "mode", default_value = "lossless")]
    mode: QualityMode,

    /// Shorthand for `--mode smart` (TinyPNG-grade perceptual compression)
    #[arg(long = "smart", default_value_t = false)]
    smart: bool,

    /// Compression effort preset: fast | standard | max
    #[arg(short = 'p', long = "preset", default_value = "standard")]
    preset: Preset,

    /// Preserve all EXIF, XMP, IPTC, and editor comment metadata
    #[arg(long = "keep-metadata", default_value_t = false)]
    keep_metadata: bool,

    /// Strip embedded ICC color profiles (default: false; Display P3 ICC is preserved by default)
    #[arg(long = "strip-icc", default_value_t = false)]
    strip_icc: bool,

    /// Simulate compression and report potential savings without modifying disk files
    #[arg(short = 'n', long = "dry-run", default_value_t = false)]
    dry_run: bool,

    /// Save outputs into a separate directory instead of replacing files in place
    #[arg(short = 'o', long = "output", value_name = "DIR")]
    output: Option<PathBuf>,

    /// Save outputs as sibling copies with filename suffix (e.g. `--suffix _min` -> `photo_min.png`)
    #[arg(long = "suffix", value_name = "SUFFIX")]
    suffix: Option<String>,

    /// Number of parallel worker threads (default: logical CPUs - 1)
    #[arg(short = 'j', long = "jobs", value_name = "N")]
    jobs: Option<usize>,

    /// Move original files to macOS Trash before atomic replacement
    #[arg(long = "trash", default_value_t = false)]
    trash: bool,

    /// Back up original files into a directory before atomic replacement
    #[arg(long = "backup-dir", value_name = "DIR")]
    backup_dir: Option<PathBuf>,

    /// Output final summary and file results as structured JSON
    #[arg(long = "json", default_value_t = false)]
    json: bool,

    /// Run persistent NDJSON streaming worker protocol over stdin/stdout (used by PithApp)
    #[arg(long = "worker-json", default_value_t = false)]
    worker_json: bool,
}

#[derive(Debug, Serialize)]
struct CliJsonReport {
    dry_run: bool,
    preset: Preset,
    total_files: usize,
    optimized_files: usize,
    skipped_files: usize,
    failed_files: usize,
    total_original_bytes: u64,
    total_new_bytes: u64,
    total_saved_bytes: u64,
    total_saved_percent: f64,
    duration_ms: u64,
    files: Vec<FileOutcome>,
}

fn main() -> ExitCode {
    let cli = Cli::parse();

    if cli.worker_json {
        if let Err(err) = worker::run_worker_json(cli.jobs) {
            eprintln!("pith worker error: {err}");
            return ExitCode::FAILURE;
        }
        return ExitCode::SUCCESS;
    }

    if cli.paths.is_empty() {
        eprintln!("Error: Please provide one or more image files or directories (or `--help`).");
        return ExitCode::from(2);
    }

    let backup_policy = if let Some(dir) = cli.backup_dir {
        BackupPolicy::BackupDir(dir)
    } else if cli.trash {
        BackupPolicy::Trash
    } else {
        BackupPolicy::None
    };

    let quality_mode = if cli.smart {
        QualityMode::Smart
    } else {
        cli.mode
    };

    let options = OptimizeOptions {
        quality_mode,
        preset: cli.preset,
        keep_metadata: cli.keep_metadata,
        strip_icc: cli.strip_icc,
        dry_run: cli.dry_run,
        output_dir: cli.output,
        output_suffix: cli.suffix,
        backup_policy,
    };

    let pool = match build_thread_pool(cli.jobs) {
        Ok(p) => p,
        Err(e) => {
            eprintln!("Error: {e}");
            return ExitCode::FAILURE;
        }
    };

    let started = Instant::now();
    let discovered = scan_paths(&cli.paths);
    let tasks: Vec<QueuedTask> = discovered
        .into_iter()
        .enumerate()
        .map(|(i, d)| QueuedTask {
            id: format!("cli-{}", i + 1),
            discovered: d,
        })
        .collect();

    let cancel = CancelRegistry::new();
    let json_mode = cli.json;

    let outcomes = process_batch_in_pool(
        &pool,
        &tasks,
        &options,
        &cancel,
        |_| {},
        |_, _| {},
        |outcome| {
            if !json_mode {
                print_human_line(outcome, options.dry_run);
            }
        },
    );

    let duration_ms = started.elapsed().as_millis() as u64;
    let mut optimized_files = 0usize;
    let mut skipped_files = 0usize;
    let mut failed_files = 0usize;
    let mut total_original_bytes = 0u64;
    let mut total_new_bytes = 0u64;
    let mut total_saved_bytes = 0u64;

    for o in &outcomes {
        match o.status {
            FileStatus::Optimized => {
                optimized_files += 1;
                total_original_bytes += o.original_size;
                total_new_bytes += o.new_size;
                total_saved_bytes += o.saved_bytes;
            }
            FileStatus::Skipped => {
                skipped_files += 1;
                total_original_bytes += o.original_size;
                total_new_bytes += o.new_size;
            }
            FileStatus::Failed => {
                failed_files += 1;
            }
            FileStatus::Cancelled => {}
        }
    }

    let total_saved_percent = if total_original_bytes > 0 && total_saved_bytes > 0 {
        (total_saved_bytes as f64 / total_original_bytes as f64) * 100.0
    } else {
        0.0
    };

    if cli.json {
        let report = CliJsonReport {
            dry_run: options.dry_run,
            preset: options.preset,
            total_files: outcomes.len(),
            optimized_files,
            skipped_files,
            failed_files,
            total_original_bytes,
            total_new_bytes,
            total_saved_bytes,
            total_saved_percent,
            duration_ms,
            files: outcomes,
        };
        println!(
            "{}",
            serde_json::to_string_pretty(&report).unwrap_or_else(|_| "{}".into())
        );
    } else {
        let prefix = if options.dry_run { "[DRY-RUN] " } else { "" };
        println!(
            "\n{prefix}Processed {} file(s) in {} ms: {} optimized, {} already optimal, {} failed — saved {} ({:.1}%)",
            outcomes.len(),
            duration_ms,
            optimized_files,
            skipped_files,
            failed_files,
            format_bytes(total_saved_bytes),
            total_saved_percent
        );
    }

    if failed_files > 0 {
        ExitCode::FAILURE
    } else {
        ExitCode::SUCCESS
    }
}

fn print_human_line(o: &FileOutcome, dry_run: bool) {
    let tag = if dry_run { " [dry-run]" } else { "" };
    match o.status {
        FileStatus::Optimized => {
            println!(
                "✓ {}{}  {} → {}  (-{:.1}%, -{})  [{} ms]",
                o.path.display(),
                tag,
                format_bytes(o.original_size),
                format_bytes(o.new_size),
                o.saved_percent,
                format_bytes(o.saved_bytes),
                o.duration_ms
            );
        }
        FileStatus::Skipped => {
            println!(
                "• {}{}  {}  (already optimal)",
                o.path.display(),
                tag,
                format_bytes(o.original_size)
            );
        }
        FileStatus::Failed => {
            eprintln!(
                "✗ {}  FAILED: {}",
                o.path.display(),
                o.error.as_deref().unwrap_or("unknown error")
            );
        }
        FileStatus::Cancelled => {
            println!("- {}  (cancelled)", o.path.display());
        }
    }
}

fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1000.0;
    const MB: f64 = KB * 1000.0;
    let b = bytes as f64;
    if b >= MB {
        format!("{:.2} MB", b / MB)
    } else if b >= KB {
        format!("{:.1} KB", b / KB)
    } else {
        format!("{bytes} B")
    }
}
