//! Strictly lossless WebP optimization via statically linked `libwebp` + `libwebpmux`.
//!
//! Guarantees:
//! - Lossless WebP (`VP8L`): re-encoded with `lossless=1, exact=1` so RGBA pixel buffers match 100%
//!   bit-for-bit (including RGB channels underneath transparent `A == 0` pixels).
//! - Lossy WebP (`VP8`) & Animated WebP (`ANIM`): image frames are NEVER re-encoded (zero generation loss);
//!   only redundant `EXIF`/`XMP` container chunks are stripped when `keep_metadata == false`.
//! - Embedded `ICCP` Color Profile (e.g. Display P3) is preserved by default.

use std::ffi::{c_char, c_int, c_void};
use std::ptr;

use crate::exif_orientation::{
    build_minimal_tiff_orientation, parse_exif_orientation_from_tiff_or_exif,
};
use crate::{OptimizeOptions, PithError, Preset, QualityMode};

unsafe extern "C" {
    fn pith_webp_inspect(
        data: *const u8,
        len: usize,
        out_width: *mut c_int,
        out_height: *mut c_int,
        out_has_alpha: *mut c_int,
        out_has_animation: *mut c_int,
        out_format: *mut c_int,
    ) -> c_int;

    fn pith_webp_decode_rgba(
        data: *const u8,
        len: usize,
        out_width: *mut c_int,
        out_height: *mut c_int,
        out_rgba: *mut *mut u8,
    ) -> c_int;

    fn pith_webp_encode_lossless_rgba(
        rgba: *const u8,
        width: c_int,
        height: c_int,
        level: c_int,
        out_buf: *mut *mut u8,
        out_len: *mut usize,
    ) -> c_int;

    fn pith_webp_encode_smart_rgba(
        rgba: *const u8,
        width: c_int,
        height: c_int,
        quality: f32,
        method: c_int,
        out_buf: *mut *mut u8,
        out_len: *mut usize,
    ) -> c_int;

    fn pith_webp_get_chunk(
        data: *const u8,
        len: usize,
        fourcc: *const c_char,
        out_buf: *mut *mut u8,
        out_len: *mut usize,
    ) -> c_int;

    fn pith_webp_remux(
        orig_data: *const u8,
        orig_len: usize,
        new_image_data: *const u8,
        new_image_len: usize,
        keep_metadata: c_int,
        strip_icc: c_int,
        min_exif_data: *const u8,
        min_exif_len: usize,
        out_buf: *mut *mut u8,
        out_len: *mut usize,
    ) -> c_int;

    fn pith_webp_free(ptr: *mut c_void);
}

struct WebpPtrGuard(*mut u8);

impl Drop for WebpPtrGuard {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { pith_webp_free(self.0.cast()) };
        }
    }
}

struct FreeGuard(*mut u8);

impl Drop for FreeGuard {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // `WebPMemoryWriter` uses `malloc`/`free` inside libwebp (`WebPSafeMalloc` -> `free` via `WebPMemoryWriterClear`),
            // which matches `WebPFree`.
            unsafe { pith_webp_free(self.0.cast()) };
        }
    }
}

pub fn is_webp(bytes: &[u8]) -> bool {
    bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP"
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WebpInfo {
    pub width: u32,
    pub height: u32,
    pub has_alpha: bool,
    pub has_animation: bool,
    /// 0 = mixed/undefined, 1 = lossy (VP8), 2 = lossless (VP8L)
    pub format: i32,
}

pub fn inspect_webp(data: &[u8]) -> Result<WebpInfo, PithError> {
    if !is_webp(data) {
        return Err(PithError::InvalidFormat("Invalid RIFF/WEBP header".into()));
    }
    let (mut w, mut h, mut alpha, mut anim, mut fmt) = (0, 0, 0, 0, 0);
    let rc = unsafe {
        pith_webp_inspect(
            data.as_ptr(),
            data.len(),
            &mut w,
            &mut h,
            &mut alpha,
            &mut anim,
            &mut fmt,
        )
    };
    if rc != 0 || w <= 0 || h <= 0 {
        return Err(PithError::Codec(
            "Invalid or corrupted WebP bitstream".into(),
        ));
    }
    Ok(WebpInfo {
        width: w as u32,
        height: h as u32,
        has_alpha: alpha != 0,
        has_animation: anim != 0,
        format: fmt,
    })
}

/// Optimize WebP strictly losslessly.
pub fn optimize_webp(data: &[u8], options: &OptimizeOptions) -> Result<Vec<u8>, PithError> {
    let info = inspect_webp(data)?;

    // Check if EXIF contains non-1 Orientation when stripping metadata
    let min_exif_opt: Option<[u8; 26]> = if !options.keep_metadata {
        extract_webp_chunk(data, *b"EXIF")?
            .and_then(|exif| parse_exif_orientation_from_tiff_or_exif(&exif))
            .filter(|&o| (2..=8).contains(&o))
            .map(build_minimal_tiff_orientation)
    } else {
        None
    };

    let (min_exif_ptr, min_exif_len) = match &min_exif_opt {
        Some(arr) => (arr.as_ptr(), arr.len()),
        None => (ptr::null(), 0),
    };

    // Smart Perceptual Mode on non-animated WebP: Sharp-YUV perceptual encoding
    if !info.has_animation && options.quality_mode == QualityMode::Smart {
        let (w, h, rgba) = decode_webp_rgba8(data)?;
        let (quality, method) = match options.preset {
            Preset::Fast => (85.0_f32, 3),
            Preset::Standard => (78.0_f32, 5),
            Preset::Max => (72.0_f32, 6),
        };
        let mut enc_ptr: *mut u8 = ptr::null_mut();
        let mut enc_len: usize = 0;
        let enc_rc = unsafe {
            pith_webp_encode_smart_rgba(
                rgba.as_ptr(),
                w as c_int,
                h as c_int,
                quality,
                method,
                &mut enc_ptr,
                &mut enc_len,
            )
        };
        let _enc_guard = FreeGuard(enc_ptr);
        if enc_rc == 0 && !enc_ptr.is_null() && enc_len > 0 {
            let mut out_ptr: *mut u8 = ptr::null_mut();
            let mut out_len: usize = 0;
            let mux_rc = unsafe {
                pith_webp_remux(
                    data.as_ptr(),
                    data.len(),
                    enc_ptr,
                    enc_len,
                    c_int::from(options.keep_metadata),
                    c_int::from(options.strip_icc),
                    min_exif_ptr,
                    min_exif_len,
                    &mut out_ptr,
                    &mut out_len,
                )
            };
            let _out_guard = WebpPtrGuard(out_ptr);
            if mux_rc == 0 && !out_ptr.is_null() && out_len > 0 {
                return Ok(unsafe { std::slice::from_raw_parts(out_ptr, out_len).to_vec() });
            }
        }
    }

    // Pure lossless single-frame WebP (`VP8L`, format == 2): decode & re-encode losslessly with `exact = 1`.
    if !info.has_animation && info.format == 2 {
        let (w, h, rgba) = decode_webp_rgba8(data)?;
        let level = match options.preset {
            Preset::Fast => 3,
            Preset::Standard => 6,
            Preset::Max => 9,
        };

        let mut enc_ptr: *mut u8 = ptr::null_mut();
        let mut enc_len: usize = 0;
        let enc_rc = unsafe {
            pith_webp_encode_lossless_rgba(
                rgba.as_ptr(),
                w as c_int,
                h as c_int,
                level,
                &mut enc_ptr,
                &mut enc_len,
            )
        };
        let _enc_guard = FreeGuard(enc_ptr);
        if enc_rc != 0 || enc_ptr.is_null() || enc_len == 0 {
            return Err(PithError::Codec(
                "WebP lossless encoding failed".into(),
            ));
        }

        let mut out_ptr: *mut u8 = ptr::null_mut();
        let mut out_len: usize = 0;
        let mux_rc = unsafe {
            pith_webp_remux(
                data.as_ptr(),
                data.len(),
                enc_ptr,
                enc_len,
                c_int::from(options.keep_metadata),
                c_int::from(options.strip_icc),
                min_exif_ptr,
                min_exif_len,
                &mut out_ptr,
                &mut out_len,
            )
        };
        let _out_guard = WebpPtrGuard(out_ptr);
        if mux_rc != 0 || out_ptr.is_null() || out_len == 0 {
            return Err(PithError::Codec("WebP container remux failed".into()));
        }

        let out = unsafe { std::slice::from_raw_parts(out_ptr, out_len).to_vec() };
        Ok(out)
    } else {
        // Lossy (`VP8`) or Animated WebP: NEVER re-encode image frames!
        // First verify the frame data actually decodes cleanly (if non-animated) so corrupt VP8 bitstreams fail!
        if !info.has_animation {
            let _ = decode_webp_rgba8(data)?;
        }

        if options.keep_metadata && !options.strip_icc {
            return Ok(data.to_vec());
        }

        let mut out_ptr: *mut u8 = ptr::null_mut();
        let mut out_len: usize = 0;
        let mux_rc = unsafe {
            pith_webp_remux(
                data.as_ptr(),
                data.len(),
                ptr::null(),
                0,
                c_int::from(options.keep_metadata),
                c_int::from(options.strip_icc),
                min_exif_ptr,
                min_exif_len,
                &mut out_ptr,
                &mut out_len,
            )
        };
        let _out_guard = WebpPtrGuard(out_ptr);
        if mux_rc != 0 || out_ptr.is_null() || out_len == 0 {
            return Err(PithError::Codec("WebP metadata strip failed".into()));
        }

        let out = unsafe { std::slice::from_raw_parts(out_ptr, out_len).to_vec() };
        Ok(out)
    }
}

/// Decode a single-frame WebP image to packed 8-bit RGBA pixels (`width, height, rgba_bytes`).
pub fn decode_webp_rgba8(data: &[u8]) -> Result<(u32, u32, Vec<u8>), PithError> {
    if !is_webp(data) {
        return Err(PithError::InvalidFormat("Invalid WebP header".into()));
    }
    let mut w: c_int = 0;
    let mut h: c_int = 0;
    let mut rgba_ptr: *mut u8 = ptr::null_mut();
    let rc =
        unsafe { pith_webp_decode_rgba(data.as_ptr(), data.len(), &mut w, &mut h, &mut rgba_ptr) };
    let _guard = WebpPtrGuard(rgba_ptr);
    if rc != 0 || rgba_ptr.is_null() || w <= 0 || h <= 0 {
        return Err(PithError::Codec("Failed to decode WebP bitstream".into()));
    }
    let len = (w as usize) * (h as usize) * 4;
    let rgba = unsafe { std::slice::from_raw_parts(rgba_ptr, len).to_vec() };
    Ok((w as u32, h as u32, rgba))
}

/// Extract a raw 4CC chunk (e.g. `*b"ICCP"`, `*b"EXIF"`, `*b"XMP "`) from a WebP container.
pub fn extract_webp_chunk(data: &[u8], fourcc: [u8; 4]) -> Result<Option<Vec<u8>>, PithError> {
    if !is_webp(data) {
        return Err(PithError::InvalidFormat("Invalid WebP header".into()));
    }
    let mut ptr: *mut u8 = ptr::null_mut();
    let mut len: usize = 0;
    let rc = unsafe {
        pith_webp_get_chunk(
            data.as_ptr(),
            data.len(),
            fourcc.as_ptr().cast(),
            &mut ptr,
            &mut len,
        )
    };
    let _guard = WebpPtrGuard(ptr);
    if rc < 0 {
        return Err(PithError::Codec("Invalid WebP mux container".into()));
    }
    if rc == 0 || ptr.is_null() || len == 0 {
        Ok(None)
    } else {
        Ok(Some(unsafe { std::slice::from_raw_parts(ptr, len).to_vec() }))
    }
}
