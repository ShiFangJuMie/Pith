//! Multi-threaded batch execution & cancellation support powered by `rayon`.

use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Instant;

use rayon::prelude::*;

use crate::atomic::{commit_optimized_file, ensure_writable_in_place};
use crate::scanner::DiscoveredFile;
use crate::{
    FileOutcome, FileStatus, ImageFormat, OptimizeOptions, PithError, optimize_bytes,
};

/// Cooperative cancellation controller supporting both single-item and global batch cancellation.
#[derive(Debug, Default, Clone)]
pub struct CancelRegistry {
    cancel_all: Arc<AtomicBool>,
    cancelled_ids: Arc<Mutex<HashSet<String>>>,
}

impl CancelRegistry {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn cancel_all(&self) {
        self.cancel_all.store(true, Ordering::SeqCst);
    }

    pub fn reset_global(&self) {
        self.cancel_all.store(false, Ordering::SeqCst);
    }

    pub fn cancel_id(&self, id: impl Into<String>) {
        if let Ok(mut set) = self.cancelled_ids.lock() {
            set.insert(id.into());
        }
    }

    pub fn is_cancelled(&self, id: &str) -> bool {
        if self.cancel_all.load(Ordering::SeqCst) {
            return true;
        }
        if let Ok(set) = self.cancelled_ids.lock() {
            set.contains(id)
        } else {
            false
        }
    }
}

#[derive(Debug, Clone)]
pub struct QueuedTask {
    pub id: String,
    pub discovered: DiscoveredFile,
}

/// Default worker thread count: `max(1, logical_cpus - 1)` so desktop UI stays responsive.
pub fn default_worker_threads() -> usize {
    std::thread::available_parallelism()
        .map(|n| n.get().saturating_sub(1).max(1))
        .unwrap_or(2)
}

pub fn build_thread_pool(jobs: Option<usize>) -> Result<rayon::ThreadPool, PithError> {
    let n = jobs.unwrap_or_else(default_worker_threads).max(1);
    rayon::ThreadPoolBuilder::new()
        .num_threads(n)
        .build()
        .map_err(|e| PithError::Codec(format!("Failed to initialize thread pool: {e}")))
}

/// Compute destination path when `--output <dir>` or `output_suffix` is set, preserving original file untouched.
pub fn resolve_output_target(
    file: &DiscoveredFile,
    output_dir: Option<&Path>,
    output_suffix: Option<&str>,
) -> Option<PathBuf> {
    let suffix = output_suffix.filter(|s| !s.is_empty());

    if let Some(out_root) = output_dir {
        let base_target = if let Some(ref base) = file.base_dir
            && let Ok(rel) = file.path.strip_prefix(base)
            && !rel.as_os_str().is_empty()
        {
            out_root.join(rel)
        } else {
            let name = file
                .path
                .file_name()
                .unwrap_or_else(|| std::ffi::OsStr::new("output"));
            out_root.join(name)
        };
        return Some(match suffix {
            Some(sfx) => append_stem_suffix(&base_target, sfx),
            None => base_target,
        });
    }

    suffix.map(|sfx| append_stem_suffix(&file.path, sfx))
}

fn append_stem_suffix(path: &Path, suffix: &str) -> PathBuf {
    let parent = path.parent().unwrap_or_else(|| Path::new("."));
    let stem = path
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("image");
    let new_name = match path.extension().and_then(|e| e.to_str()) {
        Some(ext) if !ext.is_empty() => format!("{stem}{suffix}.{ext}"),
        _ => format!("{stem}{suffix}"),
    };
    parent.join(new_name)
}

/// Process a single `QueuedTask` end-to-end with strict atomic replacement and cancellation checks.
pub fn process_single_task<FStart, FProgress>(
    task: &QueuedTask,
    options: &OptimizeOptions,
    cancel: &CancelRegistry,
    on_start: FStart,
    on_progress: FProgress,
) -> FileOutcome
where
    FStart: FnOnce(&QueuedTask),
    FProgress: Fn(&QueuedTask, f32),
{
    let started_at = Instant::now();
    let path = &task.discovered.path;
    let output_target = resolve_output_target(
        &task.discovered,
        options.output_dir.as_deref(),
        options.output_suffix.as_deref(),
    );

    if cancel.is_cancelled(&task.id) {
        return FileOutcome::cancelled(
            task.id.clone(),
            path.clone(),
            task.discovered.format,
            task.discovered.original_size,
        );
    }

    on_start(task);
    on_progress(task, 0.1);

    let step = || -> Result<FileOutcome, PithError> {
        // Fast fail on read-only files in in-place mode before reading/encoding
        if !options.dry_run && output_target.is_none() {
            ensure_writable_in_place(path)?;
        }

        let original_bytes = fs::read(path)?;
        let original_size = original_bytes.len() as u64;

        let real_format = ImageFormat::detect_from_bytes(&original_bytes).ok_or_else(|| {
            PithError::InvalidFormat(format!(
                "Unrecognized or corrupted image header in {}",
                path.display()
            ))
        })?;

        if cancel.is_cancelled(&task.id) {
            return Ok(FileOutcome::cancelled(
                task.id.clone(),
                path.clone(),
                real_format,
                original_size,
            ));
        }

        on_progress(task, 0.35);
        let candidate_bytes = optimize_bytes(&original_bytes, real_format, options)?;
        on_progress(task, 0.85);

        // Second cancellation check BEFORE touching disk!
        if cancel.is_cancelled(&task.id) {
            return Ok(FileOutcome::cancelled(
                task.id.clone(),
                path.clone(),
                real_format,
                original_size,
            ));
        }

        let commit = commit_optimized_file(
            path,
            &original_bytes,
            &candidate_bytes,
            options.dry_run,
            output_target.as_deref(),
            &options.backup_policy,
            Some(&task.id),
        )?;

        on_progress(task, 1.0);

        let duration_ms = started_at.elapsed().as_millis() as u64;
        let saved_bytes = original_size.saturating_sub(commit.new_size);
        let saved_percent = if original_size > 0 && saved_bytes > 0 {
            (saved_bytes as f64 / original_size as f64) * 100.0
        } else {
            0.0
        };

        Ok(FileOutcome {
            id: task.id.clone(),
            path: path.clone(),
            output_path: commit.output_path,
            format: real_format,
            status: if commit.optimized {
                FileStatus::Optimized
            } else {
                FileStatus::Skipped
            },
            original_size,
            new_size: commit.new_size,
            saved_bytes,
            saved_percent,
            duration_ms,
            backup_path: commit.backup_path,
            error: None,
        })
    };

    match step() {
        Ok(outcome) => outcome,
        Err(err) => FileOutcome {
            id: task.id.clone(),
            path: path.clone(),
            output_path: output_target.unwrap_or_else(|| path.clone()),
            format: task.discovered.format,
            status: FileStatus::Failed,
            original_size: task.discovered.original_size,
            new_size: task.discovered.original_size,
            saved_bytes: 0,
            saved_percent: 0.0,
            duration_ms: started_at.elapsed().as_millis() as u64,
            backup_path: None,
            error: Some(err.to_string()),
        },
    }
}

/// Process a batch of tasks in parallel on the supplied `rayon::ThreadPool`.
pub fn process_batch_in_pool<FStart, FProgress, FDone>(
    pool: &rayon::ThreadPool,
    tasks: &[QueuedTask],
    options: &OptimizeOptions,
    cancel: &CancelRegistry,
    on_start: FStart,
    on_progress: FProgress,
    on_done: FDone,
) -> Vec<FileOutcome>
where
    FStart: Fn(&QueuedTask) + Sync,
    FProgress: Fn(&QueuedTask, f32) + Sync,
    FDone: Fn(&FileOutcome) + Sync,
{
    pool.install(|| {
        tasks
            .par_iter()
            .map(|task| {
                let outcome =
                    process_single_task(task, options, cancel, |t| on_start(t), &on_progress);
                on_done(&outcome);
                outcome
            })
            .collect()
    })
}
