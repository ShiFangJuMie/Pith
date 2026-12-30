//! Recursive directory & file scanner with hidden-dir skipping, symlink-loop protection,
//! and magic-byte + extension format discovery.

use std::collections::HashSet;
use std::fs::{self, File};
use std::io::Read;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use crate::ImageFormat;

#[derive(Debug, Clone)]
pub struct DiscoveredFile {
    pub path: PathBuf,
    /// Root directory if discovered via recursive folder scan (used to preserve relative structure with `--output`).
    pub base_dir: Option<PathBuf>,
    /// Detected format (or expected format from image extension if file header is corrupted).
    pub format: ImageFormat,
    pub original_size: u64,
}

fn format_from_extension(path: &Path) -> Option<ImageFormat> {
    let ext = path.extension()?.to_str()?.to_ascii_lowercase();
    match ext.as_str() {
        "png" | "apng" => Some(ImageFormat::Png),
        "jpg" | "jpeg" | "jpe" | "jfif" => Some(ImageFormat::Jpeg),
        "webp" => Some(ImageFormat::Webp),
        "svg" => Some(ImageFormat::Svg),
        _ => None,
    }
}

fn sniff_file_header(path: &Path, max_bytes: usize) -> Option<ImageFormat> {
    let mut f = File::open(path).ok()?;
    let mut buf = vec![0u8; max_bytes];
    let mut total = 0usize;
    while total < max_bytes {
        match f.read(&mut buf[total..]) {
            Ok(0) => break,
            Ok(n) => total += n,
            Err(_) => break,
        }
    }
    ImageFormat::detect_from_bytes(&buf[..total])
}

/// Scan user-provided files and directories into an ordered list of candidate image tasks.
///
/// Rules:
/// - Hidden directories and hidden files (`.` prefix) are skipped during recursive directory traversal.
/// - Visited `(dev, ino)` pairs prevent symlink infinite loops.
/// - Non-image files inside directories (e.g. `.DS_Store`, `.txt`, `.md`) are silently ignored.
/// - Corrupt files bearing an image extension (`.png`, `.jpg`, `.webp`, `.svg`) ARE included so the
///   engine reports them explicitly as `failed` rather than silently hiding broken assets.
pub fn scan_paths(inputs: &[PathBuf]) -> Vec<DiscoveredFile> {
    let mut results = Vec::new();
    let mut seen_files: HashSet<(u64, u64)> = HashSet::new();

    for input in inputs {
        let Ok(meta) = fs::metadata(input) else {
            // Non-existent path: include as synthetic 0-byte entry so caller gets a clean `failed` event
            let fallback_fmt = format_from_extension(input).unwrap_or(ImageFormat::Png);
            results.push(DiscoveredFile {
                path: input.clone(),
                base_dir: None,
                format: fallback_fmt,
                original_size: 0,
            });
            continue;
        };

        if meta.is_file() {
            let file_id = (meta.dev(), meta.ino());
            if !seen_files.insert(file_id) {
                continue;
            }
            let ext_fmt = format_from_extension(input);
            let header_cap = if ext_fmt == Some(ImageFormat::Svg) {
                65536
            } else {
                4096
            };
            let detected = sniff_file_header(input, header_cap).or(ext_fmt);
            if let Some(format) = detected {
                results.push(DiscoveredFile {
                    path: input.clone(),
                    base_dir: input.parent().map(Path::to_path_buf),
                    format,
                    original_size: meta.len(),
                });
            }
        } else if meta.is_dir() {
            let mut visited_dirs: HashSet<(u64, u64)> = HashSet::new();
            visited_dirs.insert((meta.dev(), meta.ino()));
            walk_directory(
                input,
                input,
                &mut visited_dirs,
                &mut seen_files,
                &mut results,
            );
        }
    }

    results
}

fn walk_directory(
    root_dir: &Path,
    current_dir: &Path,
    visited_dirs: &mut HashSet<(u64, u64)>,
    seen_files: &mut HashSet<(u64, u64)>,
    results: &mut Vec<DiscoveredFile>,
) {
    let Ok(read_dir) = fs::read_dir(current_dir) else {
        return;
    };

    let mut entries: Vec<PathBuf> = read_dir
        .filter_map(|e| e.ok().map(|entry| entry.path()))
        .collect();
    entries.sort();

    for path in entries {
        let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
            continue;
        };
        // Skip hidden files and hidden directories
        if name.starts_with('.') {
            continue;
        }

        let Ok(meta) = fs::metadata(&path) else {
            continue;
        };

        if meta.is_dir() {
            let dir_id = (meta.dev(), meta.ino());
            // Prevent symlink loop!
            if visited_dirs.insert(dir_id) {
                walk_directory(root_dir, &path, visited_dirs, seen_files, results);
                // Keep `dir_id` in `visited_dirs` across the walk to avoid duplicate traversal via sibling symlinks
            }
        } else if meta.is_file() {
            // Inside directories, require either a known image extension or ignore non-image files fast
            let Some(ext_fmt) = format_from_extension(&path) else {
                continue;
            };
            let file_id = (meta.dev(), meta.ino());
            if !seen_files.insert(file_id) {
                continue;
            }
            let header_cap = if ext_fmt == ImageFormat::Svg {
                65536
            } else {
                64
            };
            let format = sniff_file_header(&path, header_cap).unwrap_or(ext_fmt);
            results.push(DiscoveredFile {
                path,
                base_dir: Some(root_dir.to_path_buf()),
                format,
                original_size: meta.len(),
            });
        }
    }
}
