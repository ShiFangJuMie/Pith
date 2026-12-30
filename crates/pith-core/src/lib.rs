//! `pith-core`: Pure offline, strictly lossless image optimization engine for macOS.

pub mod atomic;
pub mod engine;
pub mod exif_orientation;
pub mod jpeg;
pub mod png;
pub mod scanner;
pub mod svg;
pub mod webp;

use std::fmt;
use std::path::PathBuf;
use std::str::FromStr;

use serde::{Deserialize, Serialize};
use thiserror::Error;

pub use atomic::{BackupPolicy, restore_from_backup};
pub use engine::{
    CancelRegistry, QueuedTask, build_thread_pool, default_worker_threads, process_batch_in_pool,
    process_single_task,
};
pub use rayon::ThreadPool;
pub use scanner::{DiscoveredFile, scan_paths};

#[derive(Debug, Error)]
pub enum PithError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("File is read-only or lacks write permission: {}", .0.display())]
    ReadOnly(PathBuf),

    #[error("Unsupported or invalid image format: {0}")]
    InvalidFormat(String),

    #[error("Codec error: {0}")]
    Codec(String),

    #[error("Trash backup failed: {0}")]
    Trash(String),
}

/// Supported Phase 1 lossless formats.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ImageFormat {
    Png,
    Jpeg,
    Webp,
    Svg,
}

impl ImageFormat {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Png => "png",
            Self::Jpeg => "jpeg",
            Self::Webp => "webp",
            Self::Svg => "svg",
        }
    }

    /// Sniff real image format from file magic bytes / XML header.
    pub fn detect_from_bytes(bytes: &[u8]) -> Option<Self> {
        if png::is_png(bytes) {
            Some(Self::Png)
        } else if jpeg::is_jpeg(bytes) {
            Some(Self::Jpeg)
        } else if webp::is_webp(bytes) {
            Some(Self::Webp)
        } else if svg::is_svg(bytes) {
            Some(Self::Svg)
        } else {
            None
        }
    }
}

impl fmt::Display for ImageFormat {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

/// Lossless compression effort level.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum Preset {
    Fast,
    #[default]
    Standard,
    Max,
}

impl FromStr for Preset {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.trim().to_ascii_lowercase().as_str() {
            "fast" => Ok(Self::Fast),
            "standard" | "default" => Ok(Self::Standard),
            "max" | "extreme" => Ok(Self::Max),
            other => Err(format!(
                "Invalid preset `{other}` (expected `fast`, `standard`, or `max`)"
            )),
        }
    }
}

impl fmt::Display for Preset {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Fast => f.write_str("fast"),
            Self::Standard => f.write_str("standard"),
            Self::Max => f.write_str("max"),
        }
    }
}

/// Quality paradigm: strictly mathematical lossless vs TinyPNG-grade perceptually lossless.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum QualityMode {
    /// 100% bit-exact pixel preservation (default in core & bare CLI).
    #[default]
    Lossless,
    /// Perceptually lossless quantization / high-quality visual encoding (TinyPNG-grade 60%-80% reduction).
    Smart,
}

impl FromStr for QualityMode {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.trim().to_ascii_lowercase().as_str() {
            "lossless" | "strict" | "exact" => Ok(Self::Lossless),
            "smart" | "visual" | "perceptual" | "lossy" => Ok(Self::Smart),
            other => Err(format!(
                "Invalid quality mode `{other}` (expected `lossless` or `smart`)"
            )),
        }
    }
}

impl fmt::Display for QualityMode {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Lossless => f.write_str("lossless"),
            Self::Smart => f.write_str("smart"),
        }
    }
}

/// Configuration for image optimization.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OptimizeOptions {
    #[serde(default)]
    pub quality_mode: QualityMode,
    #[serde(default)]
    pub preset: Preset,
    /// Preserve EXIF / XMP / IPTC / comments (default: `false`, i.e. strip privacy metadata).
    #[serde(default)]
    pub keep_metadata: bool,
    /// Strip ICC Color Profile (default: `false`, i.e. ALWAYS preserve Display P3 / ICC by default).
    #[serde(default)]
    pub strip_icc: bool,
    /// Simulate optimization without writing or modifying disk files.
    #[serde(default)]
    pub dry_run: bool,
    /// Optional save-as output directory (preserves original files untouched).
    #[serde(default)]
    pub output_dir: Option<PathBuf>,
    /// Optional filename stem suffix for same-directory copy output (e.g. `"_min"` -> `photo_min.png`),
    /// preserving the original file untouched.
    #[serde(default)]
    pub output_suffix: Option<String>,
    /// Backup policy for in-place atomic replacement.
    #[serde(default)]
    pub backup_policy: BackupPolicy,
}

impl Default for OptimizeOptions {
    fn default() -> Self {
        Self {
            quality_mode: QualityMode::Lossless,
            preset: Preset::Standard,
            keep_metadata: false,
            strip_icc: false,
            dry_run: false,
            output_dir: None,
            output_suffix: None,
            backup_policy: BackupPolicy::None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum FileStatus {
    Optimized,
    Skipped,
    Cancelled,
    Failed,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FileOutcome {
    pub id: String,
    pub path: PathBuf,
    pub output_path: PathBuf,
    pub format: ImageFormat,
    pub status: FileStatus,
    pub original_size: u64,
    pub new_size: u64,
    pub saved_bytes: u64,
    pub saved_percent: f64,
    pub duration_ms: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub backup_path: Option<PathBuf>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

impl FileOutcome {
    pub fn cancelled(id: String, path: PathBuf, format: ImageFormat, original_size: u64) -> Self {
        Self {
            id,
            output_path: path.clone(),
            path,
            format,
            status: FileStatus::Cancelled,
            original_size,
            new_size: original_size,
            saved_bytes: 0,
            saved_percent: 0.0,
            duration_ms: 0,
            backup_path: None,
            error: None,
        }
    }
}

/// Optimize an in-memory image buffer according to `format` and `options`.
pub fn optimize_bytes(
    data: &[u8],
    format: ImageFormat,
    options: &OptimizeOptions,
) -> Result<Vec<u8>, PithError> {
    match format {
        ImageFormat::Png => png::optimize_png(data, options),
        ImageFormat::Jpeg => jpeg::optimize_jpeg(data, options),
        ImageFormat::Webp => webp::optimize_webp(data, options),
        ImageFormat::Svg => svg::optimize_svg(data, options),
    }
}
