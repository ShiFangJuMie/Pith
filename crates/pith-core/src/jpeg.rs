//! Purely lossless JPEG entropy & DCT structure optimization via statically linked `libturbojpeg` v3.
//!
//! Guarantees:
//! - Never decodes/requantizes pixel DCT coefficients.
//! - Compares Optimized Baseline vs Optimized Progressive in a single entropy-decode pass.
//! - Preserves ICC Color Profile (`APP2`) by default (Display P3 safe).
//! - Applies lossless DCT rotation/flip when stripping EXIF with non-1 Orientation (or preserves a
//!   minimal 38-byte Orientation-only APP1 tag if odd dimensions prevent perfect MCU rotation).

use std::ffi::{CStr, c_char, c_int, c_short, c_uchar, c_void};
use std::ptr;

use crate::exif_orientation::{extract_jpeg_exif_orientation, inject_jpeg_minimal_orientation};
use crate::{OptimizeOptions, PithError, Preset, QualityMode};

const TURBOJPEG_VERSION_NUMBER: c_int = 3_002_000;

const TJINIT_COMPRESS: c_int = 0;
const TJINIT_DECOMPRESS: c_int = 1;
const TJINIT_TRANSFORM: c_int = 2;

const TJPARAM_STOPONWARNING: c_int = 0;
const TJPARAM_QUALITY: c_int = 3;
const TJPARAM_SUBSAMP: c_int = 4;
const TJPARAM_JPEGWIDTH: c_int = 5;
const TJPARAM_JPEGHEIGHT: c_int = 6;
const TJPARAM_OPTIMIZE: c_int = 11;
const TJPARAM_PROGRESSIVE: c_int = 12;
const TJPARAM_LOSSLESS: c_int = 15;
const TJPARAM_SAVEMARKERS: c_int = 25;

const TJSAMP_420: c_int = 2;
const TJPF_RGB: c_int = 0;

const TJXOP_NONE: c_int = 0;
const TJXOP_HFLIP: c_int = 1;
const TJXOP_VFLIP: c_int = 2;
const TJXOP_TRANSPOSE: c_int = 3;
const TJXOP_TRANSVERSE: c_int = 4;
const TJXOP_ROT90: c_int = 5;
const TJXOP_ROT180: c_int = 6;
const TJXOP_ROT270: c_int = 7;

const TJXOPT_PERFECT: c_int = 1 << 0;
const TJXOPT_PROGRESSIVE: c_int = 1 << 5;
const TJXOPT_OPTIMIZE: c_int = 1 << 8;

type TjHandle = *mut c_void;

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct TjRegion {
    x: c_int,
    y: c_int,
    w: c_int,
    h: c_int,
}

type CustomFilterFn = Option<
    unsafe extern "C" fn(
        coeffs: *mut c_short,
        array_region: TjRegion,
        plane_region: TjRegion,
        component_id: c_int,
        transform_id: c_int,
        transform: *mut TjTransform,
    ) -> c_int,
>;

#[repr(C)]
#[derive(Clone, Copy)]
struct TjTransform {
    r: TjRegion,
    op: c_int,
    options: c_int,
    data: *mut c_void,
    custom_filter: CustomFilterFn,
}

unsafe extern "C" {
    fn tj3InitVersion(init_type: c_int, api_version: c_int) -> TjHandle;
    fn tj3Destroy(handle: TjHandle);
    fn tj3GetErrorStr(handle: TjHandle) -> *const c_char;
    fn tj3Set(handle: TjHandle, param: c_int, value: c_int) -> c_int;
    fn tj3Get(handle: TjHandle, param: c_int) -> c_int;
    fn tj3Free(buffer: *mut c_void);
    fn tj3DecompressHeader(handle: TjHandle, jpeg_buf: *const c_uchar, jpeg_size: usize) -> c_int;
    fn tj3GetICCProfile(handle: TjHandle, icc_buf: *mut *mut c_uchar, icc_size: *mut usize)
        -> c_int;
    fn tj3SetICCProfile(handle: TjHandle, icc_buf: *mut c_uchar, icc_size: usize) -> c_int;
    fn tj3Compress8(
        handle: TjHandle,
        src_buf: *const c_uchar,
        width: c_int,
        pitch: c_int,
        height: c_int,
        pixel_format: c_int,
        jpeg_buf: *mut *mut c_uchar,
        jpeg_size: *mut usize,
    ) -> c_int;
    fn tj3Decompress8(
        handle: TjHandle,
        jpeg_buf: *const c_uchar,
        jpeg_size: usize,
        dst_buf: *mut c_uchar,
        pitch: c_int,
        pixel_format: c_int,
    ) -> c_int;
    fn tj3Transform(
        handle: TjHandle,
        jpeg_buf: *const c_uchar,
        jpeg_size: usize,
        n: c_int,
        dst_bufs: *mut *mut c_uchar,
        dst_sizes: *mut usize,
        transforms: *const TjTransform,
    ) -> c_int;
}

struct HandleGuard(TjHandle);

impl HandleGuard {
    fn new(init_type: c_int) -> Result<Self, PithError> {
        let h = unsafe { tj3InitVersion(init_type, TURBOJPEG_VERSION_NUMBER) };
        if h.is_null() {
            return Err(PithError::Codec(format!(
                "Failed to initialize TurboJPEG: {}",
                last_error_str(ptr::null_mut())
            )));
        }
        Ok(Self(h))
    }
}

impl Drop for HandleGuard {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { tj3Destroy(self.0) };
        }
    }
}

struct TjBufGuard(*mut c_uchar);

impl Drop for TjBufGuard {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { tj3Free(self.0.cast()) };
        }
    }
}

fn last_error_str(handle: TjHandle) -> String {
    unsafe {
        let ptr = tj3GetErrorStr(handle);
        if ptr.is_null() {
            "unknown TurboJPEG error".to_string()
        } else {
            CStr::from_ptr(ptr).to_string_lossy().into_owned()
        }
    }
}

pub fn is_jpeg(bytes: &[u8]) -> bool {
    bytes.len() >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF
}

fn exif_orientation_to_tjxop(orientation: u16) -> c_int {
    match orientation {
        2 => TJXOP_HFLIP,
        3 => TJXOP_ROT180,
        4 => TJXOP_VFLIP,
        5 => TJXOP_TRANSPOSE,
        6 => TJXOP_ROT90,
        7 => TJXOP_TRANSVERSE,
        8 => TJXOP_ROT270,
        _ => TJXOP_NONE,
    }
}

/// Optimize a JPEG image (either purely losslessly via Huffman/Progressive DCT transform,
/// or perceptually via TinyJPG-grade visual re-compression when `QualityMode::Smart` is selected).
pub fn optimize_jpeg(data: &[u8], options: &OptimizeOptions) -> Result<Vec<u8>, PithError> {
    let lossless_out = optimize_jpeg_lossless(data, options)?;
    if options.quality_mode == QualityMode::Smart {
        if let Ok(smart_out) = optimize_jpeg_smart(&lossless_out, options)
            && smart_out.len() < lossless_out.len()
        {
            return Ok(smart_out);
        }
    }
    Ok(lossless_out)
}

fn optimize_jpeg_smart(
    oriented_lossless_jpeg: &[u8],
    options: &OptimizeOptions,
) -> Result<Vec<u8>, PithError> {
    let (w, h, rgb) = decode_jpeg_rgb8(oriented_lossless_jpeg)?;
    let icc = if !options.strip_icc {
        extract_jpeg_icc(oriented_lossless_jpeg)?
    } else {
        None
    };
    let remaining_orient = extract_jpeg_exif_orientation(oriented_lossless_jpeg);

    let quality = match options.preset {
        Preset::Fast => 86,
        Preset::Standard => 80,
        Preset::Max => 73,
    };

    let enc = HandleGuard::new(TJINIT_COMPRESS)?;
    unsafe {
        tj3Set(enc.0, TJPARAM_QUALITY, quality);
        tj3Set(enc.0, TJPARAM_SUBSAMP, TJSAMP_420);
        tj3Set(enc.0, TJPARAM_OPTIMIZE, 1);
        tj3Set(enc.0, TJPARAM_PROGRESSIVE, 1);
        if let Some(mut icc_bytes) = icc {
            let _ = tj3SetICCProfile(enc.0, icc_bytes.as_mut_ptr(), icc_bytes.len());
        }

        let mut dst_buf: *mut c_uchar = ptr::null_mut();
        let mut dst_size: usize = 0;
        let rc = tj3Compress8(
            enc.0,
            rgb.as_ptr(),
            w as c_int,
            (w * 3) as c_int,
            h as c_int,
            TJPF_RGB,
            &mut dst_buf,
            &mut dst_size,
        );
        let _guard = TjBufGuard(dst_buf);
        if rc != 0 || dst_buf.is_null() || dst_size == 0 {
            return Err(PithError::Codec(last_error_str(enc.0)));
        }
        let mut out = std::slice::from_raw_parts(dst_buf, dst_size).to_vec();
        if let Some(orient) = remaining_orient
            && (2..=8).contains(&orient)
        {
            out = inject_jpeg_minimal_orientation(&out, orient);
        }
        Ok(out)
    }
}

fn optimize_jpeg_lossless(data: &[u8], options: &OptimizeOptions) -> Result<Vec<u8>, PithError> {
    if !is_jpeg(data) {
        return Err(PithError::InvalidFormat("Invalid JPEG SOI header".into()));
    }

    // Validate header and reject predictive lossless DPCM JPEGs from DCT transform
    {
        let dec = HandleGuard::new(TJINIT_DECOMPRESS)?;
        unsafe {
            tj3Set(dec.0, TJPARAM_STOPONWARNING, 1);
        }
        if unsafe { tj3DecompressHeader(dec.0, data.as_ptr(), data.len()) } != 0 {
            return Err(PithError::Codec(format!(
                "Invalid JPEG header: {}",
                last_error_str(dec.0)
            )));
        }
        let width = unsafe { tj3Get(dec.0, TJPARAM_JPEGWIDTH) };
        let height = unsafe { tj3Get(dec.0, TJPARAM_JPEGHEIGHT) };
        if width <= 0 || height <= 0 {
            return Err(PithError::Codec("JPEG has zero or invalid dimensions".into()));
        }
        if unsafe { tj3Get(dec.0, TJPARAM_LOSSLESS) } == 1 {
            // DPCM lossless JPEG cannot undergo DCT transform; return untouched so it skips safely.
            return Ok(data.to_vec());
        }
    }

    // Determine marker retention policy:
    // 0: strip all extra markers
    // 2: copy all extra markers
    // 3: copy all extra markers except ICC (APP2)
    // 4: strip all extra markers except ICC (APP2)
    let save_markers = match (options.keep_metadata, options.strip_icc) {
        (true, false) => 2,
        (true, true) => 3,
        (false, false) => 4,
        (false, true) => 0,
    };

    let orig_orientation = if !options.keep_metadata {
        extract_jpeg_exif_orientation(data).unwrap_or(1)
    } else {
        1
    };

    let desired_op = exif_orientation_to_tjxop(orig_orientation);
    if desired_op != TJXOP_NONE {
        // Attempt perfect lossless block rotation/flip first.
        match run_lossless_transforms(data, save_markers, desired_op, options.preset) {
            Ok(transformed) => return Ok(transformed),
            Err(_) => {
                // Dimensions were not aligned to iMCU boundary for this orientation;
                // fall back to TJXOP_NONE + preserve minimal 38-byte Orientation-only APP1 tag!
                let unrotated =
                    run_lossless_transforms(data, save_markers, TJXOP_NONE, options.preset)?;
                return Ok(inject_jpeg_minimal_orientation(&unrotated, orig_orientation));
            }
        }
    }

    run_lossless_transforms(data, save_markers, TJXOP_NONE, options.preset)
}

fn run_lossless_transforms(
    data: &[u8],
    save_markers: c_int,
    op: c_int,
    preset: Preset,
) -> Result<Vec<u8>, PithError> {
    let handle = HandleGuard::new(TJINIT_TRANSFORM)?;
    unsafe {
        // Treat corrupt scan warnings as fatal errors so corrupt JPEGs are never overwritten!
        if tj3Set(handle.0, TJPARAM_STOPONWARNING, 1) != 0 {
            return Err(PithError::Codec(last_error_str(handle.0)));
        }
        if tj3Set(handle.0, TJPARAM_SAVEMARKERS, save_markers) != 0 {
            return Err(PithError::Codec(last_error_str(handle.0)));
        }
    }

    let perfect_flag = if op != TJXOP_NONE { TJXOPT_PERFECT } else { 0 };

    match preset {
        Preset::Fast => {
            let transform = TjTransform {
                r: TjRegion::default(),
                op,
                options: TJXOPT_OPTIMIZE | perfect_flag,
                data: ptr::null_mut(),
                custom_filter: None,
            };
            let mut dst_buf: *mut c_uchar = ptr::null_mut();
            let mut dst_size: usize = 0;
            let rc = unsafe {
                tj3Transform(
                    handle.0,
                    data.as_ptr(),
                    data.len(),
                    1,
                    &mut dst_buf,
                    &mut dst_size,
                    &transform,
                )
            };
            let _guard = TjBufGuard(dst_buf);
            if rc != 0 || dst_buf.is_null() || dst_size == 0 {
                return Err(PithError::Codec(format!(
                    "JPEG lossless transform failed: {}",
                    last_error_str(handle.0)
                )));
            }
            let out = unsafe { std::slice::from_raw_parts(dst_buf, dst_size).to_vec() };
            Ok(out)
        }
        Preset::Standard | Preset::Max => {
            // Single source entropy decode -> emit both Optimized Baseline and Optimized Progressive
            let transforms = [
                TjTransform {
                    r: TjRegion::default(),
                    op,
                    options: TJXOPT_OPTIMIZE | perfect_flag,
                    data: ptr::null_mut(),
                    custom_filter: None,
                },
                TjTransform {
                    r: TjRegion::default(),
                    op,
                    options: TJXOPT_PROGRESSIVE | TJXOPT_OPTIMIZE | perfect_flag,
                    data: ptr::null_mut(),
                    custom_filter: None,
                },
            ];
            let mut dst_bufs: [*mut c_uchar; 2] = [ptr::null_mut(), ptr::null_mut()];
            let mut dst_sizes: [usize; 2] = [0, 0];
            let rc = unsafe {
                tj3Transform(
                    handle.0,
                    data.as_ptr(),
                    data.len(),
                    2,
                    dst_bufs.as_mut_ptr(),
                    dst_sizes.as_mut_ptr(),
                    transforms.as_ptr(),
                )
            };
            let _g0 = TjBufGuard(dst_bufs[0]);
            let _g1 = TjBufGuard(dst_bufs[1]);
            if rc != 0
                || dst_bufs[0].is_null()
                || dst_bufs[1].is_null()
                || dst_sizes[0] == 0
                || dst_sizes[1] == 0
            {
                return Err(PithError::Codec(format!(
                    "JPEG lossless transform failed: {}",
                    last_error_str(handle.0)
                )));
            }
            let best_idx = if dst_sizes[1] < dst_sizes[0] { 1 } else { 0 };
            let out =
                unsafe { std::slice::from_raw_parts(dst_bufs[best_idx], dst_sizes[best_idx]).to_vec() };
            Ok(out)
        }
    }
}

/// Extract embedded ICC Color Profile (`APP2` `ICC_PROFILE`) from a JPEG image.
pub fn extract_jpeg_icc(data: &[u8]) -> Result<Option<Vec<u8>>, PithError> {
    let dec = HandleGuard::new(TJINIT_DECOMPRESS)?;
    unsafe {
        tj3Set(dec.0, TJPARAM_STOPONWARNING, 1);
        tj3Set(dec.0, TJPARAM_SAVEMARKERS, 4);
        if tj3DecompressHeader(dec.0, data.as_ptr(), data.len()) != 0 {
            return Err(PithError::Codec(last_error_str(dec.0)));
        }
        let mut icc_ptr: *mut c_uchar = ptr::null_mut();
        let mut icc_len: usize = 0;
        if tj3GetICCProfile(dec.0, &mut icc_ptr, &mut icc_len) != 0 {
            return Err(PithError::Codec(last_error_str(dec.0)));
        }
        let _guard = TjBufGuard(icc_ptr);
        if icc_ptr.is_null() || icc_len == 0 {
            Ok(None)
        } else {
            Ok(Some(std::slice::from_raw_parts(icc_ptr, icc_len).to_vec()))
        }
    }
}

/// Decode a JPEG image to packed 8-bit RGB pixels (`width, height, rgb_bytes`).
pub fn decode_jpeg_rgb8(data: &[u8]) -> Result<(u32, u32, Vec<u8>), PithError> {
    let dec = HandleGuard::new(TJINIT_DECOMPRESS)?;
    unsafe {
        tj3Set(dec.0, TJPARAM_STOPONWARNING, 1);
        if tj3DecompressHeader(dec.0, data.as_ptr(), data.len()) != 0 {
            return Err(PithError::Codec(last_error_str(dec.0)));
        }
        let w = tj3Get(dec.0, TJPARAM_JPEGWIDTH);
        let h = tj3Get(dec.0, TJPARAM_JPEGHEIGHT);
        if w <= 0 || h <= 0 {
            return Err(PithError::Codec("Invalid JPEG dimensions".into()));
        }
        let mut rgb = vec![0u8; (w as usize) * (h as usize) * 3];
        if tj3Decompress8(
            dec.0,
            data.as_ptr(),
            data.len(),
            rgb.as_mut_ptr(),
            w * 3,
            TJPF_RGB,
        ) != 0
        {
            return Err(PithError::Codec(last_error_str(dec.0)));
        }
        Ok((w as u32, h as u32, rgb))
    }
}
