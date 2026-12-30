//! NDJSON streaming worker (`pith --worker-json`) for macOS `PithApp` IPC.
//!
//! Decouples `stdin` command parsing from `rayon` compression execution so `cancel` and `shutdown`
//! commands take effect immediately even while large batches are actively running.

use std::collections::HashMap;
use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::thread;

use pith_core::{
    BackupPolicy, CancelRegistry, FileOutcome, FileStatus, ImageFormat, OptimizeOptions, Preset,
    QualityMode, QueuedTask, ThreadPool, build_thread_pool, default_worker_threads,
    process_batch_in_pool, restore_from_backup, scan_paths,
};
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
enum WorkerCommand {
    Enqueue {
        #[serde(default)]
        batch_id: Option<String>,
        paths: Vec<PathBuf>,
        #[serde(default)]
        options: WorkerEnqueueOptions,
    },
    Cancel {
        #[serde(default)]
        id: Option<String>,
        #[serde(default)]
        batch_id: Option<String>,
    },
    Restore {
        #[serde(default)]
        id: Option<String>,
        backup_path: PathBuf,
        target_path: PathBuf,
    },
    Shutdown,
}

#[derive(Debug, Clone, Deserialize, Default)]
struct WorkerEnqueueOptions {
    #[serde(default)]
    quality_mode: QualityMode,
    #[serde(default)]
    preset: Preset,
    #[serde(default)]
    keep_metadata: bool,
    #[serde(default)]
    strip_icc: bool,
    #[serde(default)]
    dry_run: bool,
    #[serde(default)]
    output_dir: Option<PathBuf>,
    #[serde(default)]
    output_suffix: Option<String>,
    /// `"none"` | `"trash"` | `"backup_dir"`
    #[serde(default)]
    backup_mode: Option<String>,
    #[serde(default)]
    backup_dir: Option<PathBuf>,
}

impl WorkerEnqueueOptions {
    fn into_core_options(self) -> OptimizeOptions {
        let backup_policy = match self.backup_mode.as_deref() {
            Some("trash") => BackupPolicy::Trash,
            Some("backup_dir") => match self.backup_dir {
                Some(dir) => BackupPolicy::BackupDir(dir),
                None => BackupPolicy::Trash,
            },
            Some("none") | None => {
                if let Some(dir) = self.backup_dir {
                    BackupPolicy::BackupDir(dir)
                } else {
                    BackupPolicy::None
                }
            }
            _ => BackupPolicy::None,
        };

        OptimizeOptions {
            quality_mode: self.quality_mode,
            preset: self.preset,
            keep_metadata: self.keep_metadata,
            strip_icc: self.strip_icc,
            dry_run: self.dry_run,
            output_dir: self.output_dir,
            output_suffix: self.output_suffix,
            backup_policy,
        }
    }
}

#[derive(Debug, Serialize)]
#[serde(tag = "event", rename_all = "snake_case")]
enum WorkerEvent<'a> {
    Ready {
        version: &'a str,
        threads: usize,
    },
    Queued {
        id: &'a str,
        batch_id: &'a str,
        path: &'a PathBuf,
        format: ImageFormat,
        original_size: u64,
    },
    Started {
        id: &'a str,
        batch_id: &'a str,
        path: &'a PathBuf,
    },
    Progress {
        id: &'a str,
        batch_id: &'a str,
        path: &'a PathBuf,
        progress: f32,
    },
    Completed {
        id: &'a str,
        batch_id: &'a str,
        path: &'a PathBuf,
        output_path: &'a PathBuf,
        format: ImageFormat,
        status: FileStatus,
        original_size: u64,
        new_size: u64,
        saved_bytes: u64,
        saved_percent: f64,
        duration_ms: u64,
        #[serde(skip_serializing_if = "Option::is_none")]
        backup_path: &'a Option<PathBuf>,
    },
    Failed {
        id: &'a str,
        batch_id: &'a str,
        path: &'a PathBuf,
        format: ImageFormat,
        original_size: u64,
        error: &'a str,
    },
    Restored {
        #[serde(skip_serializing_if = "Option::is_none")]
        id: Option<&'a str>,
        target_path: &'a PathBuf,
        ok: bool,
        #[serde(skip_serializing_if = "Option::is_none")]
        error: Option<String>,
    },
    BatchCompleted {
        batch_id: &'a str,
        total: usize,
        optimized: usize,
        skipped: usize,
        failed: usize,
        cancelled: usize,
        saved_bytes: u64,
    },
    ProtocolError {
        error: String,
    },
}

#[derive(Clone)]
struct EventEmitter {
    out: Arc<Mutex<io::Stdout>>,
}

impl EventEmitter {
    fn new() -> Self {
        Self {
            out: Arc::new(Mutex::new(io::stdout())),
        }
    }

    fn emit(&self, event: &WorkerEvent<'_>) {
        if let Ok(line) = serde_json::to_string(event)
            && let Ok(mut guard) = self.out.lock()
        {
            let _ = writeln!(guard, "{line}");
            let _ = guard.flush();
        }
    }
}

struct BatchJob {
    batch_id: String,
    paths: Vec<PathBuf>,
    options: OptimizeOptions,
    cancel: CancelRegistry,
}

enum DispatchMsg {
    RunBatch(BatchJob),
    Shutdown,
}

pub fn run_worker_json(jobs: Option<usize>) -> Result<(), String> {
    let num_threads = jobs.unwrap_or_else(default_worker_threads).max(1);
    let pool = Arc::new(build_thread_pool(Some(num_threads)).map_err(|e| e.to_string())?);
    let emitter = EventEmitter::new();

    emitter.emit(&WorkerEvent::Ready {
        version: env!("CARGO_PKG_VERSION"),
        threads: num_threads,
    });

    let active_batches: Arc<Mutex<HashMap<String, CancelRegistry>>> =
        Arc::new(Mutex::new(HashMap::new()));
    let (tx, rx) = mpsc::channel::<DispatchMsg>();

    let worker_pool = Arc::clone(&pool);
    let worker_emitter = emitter.clone();
    let worker_batches = Arc::clone(&active_batches);
    let item_seq = Arc::new(AtomicU64::new(1));
    let worker_item_seq = Arc::clone(&item_seq);

    let handle = thread::spawn(move || {
        while let Ok(msg) = rx.recv() {
            match msg {
                DispatchMsg::Shutdown => break,
                DispatchMsg::RunBatch(job) => {
                    execute_batch(
                        &worker_pool,
                        &worker_emitter,
                        &worker_item_seq,
                        &job,
                    );
                    if let Ok(mut map) = worker_batches.lock() {
                        map.remove(&job.batch_id);
                    }
                }
            }
        }
    });

    let stdin = io::stdin();
    let mut batch_seq: u64 = 1;

    for line_res in stdin.lock().lines() {
        let Ok(line) = line_res else {
            break;
        };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }

        let parsed: Result<WorkerCommand, _> = serde_json::from_str(trimmed);
        match parsed {
            Ok(WorkerCommand::Enqueue {
                batch_id,
                paths,
                options,
            }) => {
                let bid = batch_id.unwrap_or_else(|| {
                    let s = format!("batch-{batch_seq}");
                    batch_seq += 1;
                    s
                });
                let cancel = CancelRegistry::new();
                if let Ok(mut map) = active_batches.lock() {
                    map.insert(bid.clone(), cancel.clone());
                }
                let _ = tx.send(DispatchMsg::RunBatch(BatchJob {
                    batch_id: bid,
                    paths,
                    options: options.into_core_options(),
                    cancel,
                }));
            }
            Ok(WorkerCommand::Cancel { id, batch_id }) => {
                if let Ok(map) = active_batches.lock() {
                    match (batch_id.as_deref(), id.as_deref()) {
                        (Some(bid), Some(item_id)) => {
                            if let Some(reg) = map.get(bid) {
                                reg.cancel_id(item_id);
                            }
                        }
                        (Some(bid), None) => {
                            if let Some(reg) = map.get(bid) {
                                reg.cancel_all();
                            }
                        }
                        (None, Some(item_id)) => {
                            for reg in map.values() {
                                reg.cancel_id(item_id);
                            }
                        }
                        (None, None) => {
                            for reg in map.values() {
                                reg.cancel_all();
                            }
                        }
                    }
                }
            }
            Ok(WorkerCommand::Restore {
                id,
                backup_path,
                target_path,
            }) => match restore_from_backup(&backup_path, &target_path) {
                Ok(()) => emitter.emit(&WorkerEvent::Restored {
                    id: id.as_deref(),
                    target_path: &target_path,
                    ok: true,
                    error: None,
                }),
                Err(e) => emitter.emit(&WorkerEvent::Restored {
                    id: id.as_deref(),
                    target_path: &target_path,
                    ok: false,
                    error: Some(e.to_string()),
                }),
            },
            Ok(WorkerCommand::Shutdown) => {
                if let Ok(map) = active_batches.lock() {
                    for reg in map.values() {
                        reg.cancel_all();
                    }
                }
                let _ = tx.send(DispatchMsg::Shutdown);
                break;
            }
            Err(err) => {
                emitter.emit(&WorkerEvent::ProtocolError {
                    error: format!("Invalid worker command JSON: {err}"),
                });
            }
        }
    }

    drop(tx);
    let _ = handle.join();
    Ok(())
}

fn execute_batch(
    pool: &ThreadPool,
    emitter: &EventEmitter,
    item_seq: &AtomicU64,
    job: &BatchJob,
) {
    let discovered = scan_paths(&job.paths);
    let tasks: Vec<QueuedTask> = discovered
        .into_iter()
        .map(|d| {
            let n = item_seq.fetch_add(1, Ordering::Relaxed);
            QueuedTask {
                id: format!("item-{n}"),
                discovered: d,
            }
        })
        .collect();

    for t in &tasks {
        emitter.emit(&WorkerEvent::Queued {
            id: &t.id,
            batch_id: &job.batch_id,
            path: &t.discovered.path,
            format: t.discovered.format,
            original_size: t.discovered.original_size,
        });
    }

    let outcomes = process_batch_in_pool(
        pool,
        &tasks,
        &job.options,
        &job.cancel,
        |task| {
            emitter.emit(&WorkerEvent::Started {
                id: &task.id,
                batch_id: &job.batch_id,
                path: &task.discovered.path,
            });
        },
        |task, progress| {
            emitter.emit(&WorkerEvent::Progress {
                id: &task.id,
                batch_id: &job.batch_id,
                path: &task.discovered.path,
                progress,
            });
        },
        |outcome: &FileOutcome| match outcome.status {
            FileStatus::Failed => {
                emitter.emit(&WorkerEvent::Failed {
                    id: &outcome.id,
                    batch_id: &job.batch_id,
                    path: &outcome.path,
                    format: outcome.format,
                    original_size: outcome.original_size,
                    error: outcome.error.as_deref().unwrap_or("Unknown error"),
                });
            }
            FileStatus::Optimized | FileStatus::Skipped | FileStatus::Cancelled => {
                emitter.emit(&WorkerEvent::Completed {
                    id: &outcome.id,
                    batch_id: &job.batch_id,
                    path: &outcome.path,
                    output_path: &outcome.output_path,
                    format: outcome.format,
                    status: outcome.status,
                    original_size: outcome.original_size,
                    new_size: outcome.new_size,
                    saved_bytes: outcome.saved_bytes,
                    saved_percent: outcome.saved_percent,
                    duration_ms: outcome.duration_ms,
                    backup_path: &outcome.backup_path,
                });
            }
        },
    );

    let mut optimized = 0usize;
    let mut skipped = 0usize;
    let mut failed = 0usize;
    let mut cancelled = 0usize;
    let mut saved_bytes = 0u64;

    for o in &outcomes {
        match o.status {
            FileStatus::Optimized => {
                optimized += 1;
                saved_bytes += o.saved_bytes;
            }
            FileStatus::Skipped => skipped += 1,
            FileStatus::Failed => failed += 1,
            FileStatus::Cancelled => cancelled += 1,
        }
    }

    emitter.emit(&WorkerEvent::BatchCompleted {
        batch_id: &job.batch_id,
        total: outcomes.len(),
        optimized,
        skipped,
        failed,
        cancelled,
        saved_bytes,
    });
}
