//! Safe atomic file replacement, strict size-gain validation, backup / macOS Trash, and undo restore.

use std::ffi::CString;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use serde::{Deserialize, Serialize};

use crate::PithError;

static TMP_COUNTER: AtomicU64 = AtomicU64::new(1);

/// How original files are backed up prior to atomic in-place replacement.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(tag = "mode", content = "dir", rename_all = "snake_case")]
pub enum BackupPolicy {
    /// Overwrite atomically without keeping a backup copy (default for bare CLI).
    #[default]
    None,
    /// Move a copy of the original file to macOS system Trash (`~/.Trash`) and record its path.
    Trash,
    /// Save the original file into a dedicated undo/backup directory.
    BackupDir(PathBuf),
}

#[derive(Debug, Clone)]
pub struct CommitOutcome {
    pub output_path: PathBuf,
    pub optimized: bool,
    pub new_size: u64,
    pub backup_path: Option<PathBuf>,
}

struct TempPathGuard(Option<PathBuf>);

impl TempPathGuard {
    fn new(path: PathBuf) -> Self {
        Self(Some(path))
    }
    fn disarm(&mut self) {
        self.0 = None;
    }
}

impl Drop for TempPathGuard {
    fn drop(&mut self) {
        if let Some(ref p) = self.0 {
            let _ = fs::remove_file(p);
        }
    }
}

struct TempDirGuard(Option<PathBuf>);

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        if let Some(ref d) = self.0 {
            let _ = fs::remove_dir_all(d);
        }
    }
}

/// Check that an in-place target file is writable before spending CPU cycles optimizing it.
pub fn ensure_writable_in_place(path: &Path) -> Result<(), PithError> {
    let meta = fs::metadata(path)?;
    if meta.permissions().readonly() {
        return Err(PithError::ReadOnly(path.to_path_buf()));
    }
    let c_path = CString::new(path.as_os_str().as_bytes())
        .map_err(|_| PithError::Io(std::io::Error::other("Path contains interior NUL byte")))?;
    let rc = unsafe { libc::access(c_path.as_ptr(), libc::W_OK) };
    if rc != 0 {
        return Err(PithError::ReadOnly(path.to_path_buf()));
    }
    Ok(())
}

fn unique_token() -> String {
    let pid = std::process::id();
    let seq = TMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.subsec_nanos())
        .unwrap_or(0);
    format!("{pid}-{seq}-{nanos:08x}")
}

/// Commit optimized bytes according to Pith's strict redlines:
/// 1. Write to a sibling temporary file in the target's parent directory and `sync_all()`.
/// 2. Enforce strict gain check (`candidate.len() < original_bytes.len()`).
/// 3. Perform backup (`BackupDir` or macOS `Trash`) before atomic `rename(tmp, target)`.
pub fn commit_optimized_file(
    source_path: &Path,
    original_bytes: &[u8],
    candidate_bytes: &[u8],
    dry_run: bool,
    output_target: Option<&Path>,
    backup_policy: &BackupPolicy,
    item_id: Option<&str>,
) -> Result<CommitOutcome, PithError> {
    let original_size = original_bytes.len() as u64;
    let candidate_size = candidate_bytes.len() as u64;
    let strictly_smaller = candidate_size > 0 && candidate_size < original_size;

    let target_path = output_target.unwrap_or(source_path);
    let is_in_place = output_target.is_none() || paths_refer_to_same_file(source_path, target_path);

    if dry_run {
        return Ok(CommitOutcome {
            output_path: target_path.to_path_buf(),
            optimized: strictly_smaller,
            new_size: if strictly_smaller {
                candidate_size
            } else {
                original_size
            },
            backup_path: None,
        });
    }

    if is_in_place {
        if !strictly_smaller {
            // Redline: keep original file 100% untouched (same inode, mtime, permissions).
            return Ok(CommitOutcome {
                output_path: source_path.to_path_buf(),
                optimized: false,
                new_size: original_size,
                backup_path: None,
            });
        }

        ensure_writable_in_place(source_path)?;
        let src_meta = fs::metadata(source_path)?;
        let parent = source_path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or_else(|| Path::new("."));

        let token = unique_token();
        let tmp_path = parent.join(format!(".pith-tmp-{token}"));
        let mut tmp_guard = TempPathGuard::new(tmp_path.clone());

        {
            let mut f = OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&tmp_path)?;
            f.write_all(candidate_bytes)?;
            f.sync_all()?;
            let _ = f.set_permissions(src_meta.permissions());
        }

        // Back up original file BEFORE atomic rename so target path is never missing or unrecoverable.
        let backup_path = match backup_policy {
            BackupPolicy::None => None,
            BackupPolicy::BackupDir(dir) => {
                fs::create_dir_all(dir)?;
                let file_name = source_path
                    .file_name()
                    .and_then(|n| n.to_str())
                    .unwrap_or("image");
                let epoch_ms = std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .map(|d| d.as_millis())
                    .unwrap_or(0);
                let id_part = item_id
                    .map(|s| s.replace(['/', '\\', ':'], "_"))
                    .unwrap_or_else(|| "item".into());
                let dst = dir.join(format!("pith-backup-{epoch_ms}-{token}-{id_part}_{file_name}"));
                fs::copy(source_path, &dst)?;
                Some(dst)
            }
            BackupPolicy::Trash => Some(stage_and_trash_original(source_path, parent, &token)?),
        };

        fs::rename(&tmp_path, source_path)?;
        tmp_guard.disarm();

        Ok(CommitOutcome {
            output_path: source_path.to_path_buf(),
            optimized: true,
            new_size: candidate_size,
            backup_path,
        })
    } else {
        // Save-as (`--output <dir>`) mode: never modifies `source_path`.
        let parent = target_path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or_else(|| Path::new("."));
        fs::create_dir_all(parent)?;

        let bytes_to_write = if strictly_smaller {
            candidate_bytes
        } else {
            original_bytes
        };

        let token = unique_token();
        let tmp_path = parent.join(format!(".pith-tmp-{token}"));
        let mut tmp_guard = TempPathGuard::new(tmp_path.clone());

        {
            let mut f = OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&tmp_path)?;
            f.write_all(bytes_to_write)?;
            f.sync_all()?;
            if let Ok(src_meta) = fs::metadata(source_path) {
                let mut perms = src_meta.permissions();
                if perms.readonly() {
                    // Ensure exported files in output_dir remain user-manageable
                    #[allow(clippy::permissions_set_readonly_false)]
                    perms.set_readonly(false);
                }
                let _ = f.set_permissions(perms);
            }
        }

        fs::rename(&tmp_path, target_path)?;
        tmp_guard.disarm();

        Ok(CommitOutcome {
            output_path: target_path.to_path_buf(),
            optimized: strictly_smaller,
            new_size: bytes_to_write.len() as u64,
            backup_path: None,
        })
    }
}

/// Restore an original file atomically from its backup path (`BackupDir` or `~/.Trash`).
pub fn restore_from_backup(backup_path: &Path, target_path: &Path) -> Result<(), PithError> {
    if !backup_path.exists() {
        return Err(PithError::Io(std::io::Error::new(
            std::io::ErrorKind::NotFound,
            format!("Backup file no longer exists: {}", backup_path.display()),
        )));
    }

    let parent = target_path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent)?;

    let token = unique_token();
    let tmp_path = parent.join(format!(".pith-restore-{token}"));
    let mut tmp_guard = TempPathGuard::new(tmp_path.clone());

    fs::copy(backup_path, &tmp_path)?;
    if let Ok(target_meta) = fs::metadata(target_path) {
        let _ = fs::set_permissions(&tmp_path, target_meta.permissions());
    }
    fs::rename(&tmp_path, target_path)?;
    tmp_guard.disarm();

    Ok(())
}

fn paths_refer_to_same_file(a: &Path, b: &Path) -> bool {
    if a == b {
        return true;
    }
    use std::os::unix::fs::MetadataExt;
    match (fs::metadata(a), fs::metadata(b)) {
        (Ok(ma), Ok(mb)) => ma.dev() == mb.dev() && ma.ino() == mb.ino(),
        _ => false,
    }
}

fn stage_and_trash_original(
    source_path: &Path,
    parent: &Path,
    token: &str,
) -> Result<PathBuf, PithError> {
    let stage_dir = parent.join(format!(".pith-trash-{token}"));
    fs::create_dir(&stage_dir)?;
    let _dir_guard = TempDirGuard(Some(stage_dir.clone()));

    let file_name = source_path
        .file_name()
        .unwrap_or_else(|| std::ffi::OsStr::new("image"));
    let staged_file = stage_dir.join(file_name);

    // O(1) hard link on same volume, falling back to copy if cross-link blocked.
    if fs::hard_link(source_path, &staged_file).is_err() {
        fs::copy(source_path, &staged_file)?;
    }

    macos_move_to_trash(&staged_file)
}

#[cfg(target_os = "macos")]
fn macos_move_to_trash(path: &Path) -> Result<PathBuf, PithError> {
    unsafe extern "C" {
        fn pith_macos_trash_file(
            src_path: *const libc::c_char,
            out_trashed_path: *mut libc::c_char,
            out_cap: usize,
            out_err: *mut libc::c_char,
            err_cap: usize,
        ) -> libc::c_int;
    }

    let c_src = CString::new(path.as_os_str().as_bytes())
        .map_err(|_| PithError::Io(std::io::Error::other("Path contains NUL byte")))?;
    let mut out_buf = vec![0u8; 4096];
    let mut err_buf = vec![0u8; 1024];

    let rc = unsafe {
        pith_macos_trash_file(
            c_src.as_ptr(),
            out_buf.as_mut_ptr().cast(),
            out_buf.len(),
            err_buf.as_mut_ptr().cast(),
            err_buf.len(),
        )
    };

    if rc != 0 {
        let err_msg = std::ffi::CStr::from_bytes_until_nul(&err_buf)
            .map(|s| s.to_string_lossy().into_owned())
            .unwrap_or_else(|_| "Failed to move original file to Trash".into());
        return Err(PithError::Trash(err_msg));
    }

    let trashed_str = std::ffi::CStr::from_bytes_until_nul(&out_buf)
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default();
    Ok(PathBuf::from(trashed_str))
}

#[cfg(not(target_os = "macos"))]
fn macos_move_to_trash(_path: &Path) -> Result<PathBuf, PithError> {
    Err(PithError::Trash(
        "System Trash is only supported on macOS".into(),
    ))
}
