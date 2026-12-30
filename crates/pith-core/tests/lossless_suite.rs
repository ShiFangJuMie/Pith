//! Comprehensive Phase 1 lossless, Display P3 ICC, EXIF Orientation, and edge-case test suite.

use std::ffi::{c_int, c_uchar, c_void};
use std::fs;
use std::io::Read;
use std::os::unix::fs::{MetadataExt, PermissionsExt, symlink};
use std::path::Path;
use std::ptr;

use flate2::Compression;
use flate2::read::ZlibDecoder;
use flate2::write::ZlibEncoder;
use pith_core::jpeg::{decode_jpeg_rgb8, extract_jpeg_icc};
use pith_core::png::{find_png_chunk, has_png_iccp_chunk};
use pith_core::webp::{decode_webp_rgba8, extract_webp_chunk};
use pith_core::{
    BackupPolicy, CancelRegistry, FileStatus, ImageFormat, OptimizeOptions, Preset, QualityMode,
    QueuedTask, build_thread_pool, optimize_bytes, process_batch_in_pool, restore_from_backup,
    scan_paths,
};
use sha2::{Digest, Sha256};

fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    let digest = h.finalize();
    digest.iter().map(|b| format!("{b:02x}")).collect()
}

/// Load real macOS Display P3 ICC profile (falls back to realistic synthetic ICC header if ever absent).
fn load_display_p3_icc() -> Vec<u8> {
    let candidates = [
        "/System/Library/ColorSync/Profiles/Display P3.icc",
        "/System/Library/ColorSync/Profiles/sRGB Profile.icc",
    ];
    for p in candidates {
        if let Ok(bytes) = fs::read(p)
            && bytes.len() > 128
        {
            return bytes;
        }
    }
    panic!("Expected macOS ColorSync Display P3.icc profile to exist");
}

/// Decode any PNG (RGB, RGBA, Indexed, Grayscale) to canonical 8-bit RGBA pixels using independent `png` crate.
fn independent_decode_png_rgba8(png_bytes: &[u8]) -> (u32, u32, Vec<u8>) {
    let mut decoder = png::Decoder::new(png_bytes);
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().expect("valid PNG info");
    let mut buf = vec![0u8; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).expect("valid PNG frame");
    let raw = &buf[..info.buffer_size()];

    let rgba = match info.color_type {
        png::ColorType::Rgba => raw.to_vec(),
        png::ColorType::Rgb => {
            let mut out = Vec::with_capacity((info.width * info.height * 4) as usize);
            for px in raw.chunks_exact(3) {
                out.extend_from_slice(&[px[0], px[1], px[2], 255]);
            }
            out
        }
        png::ColorType::GrayscaleAlpha => {
            let mut out = Vec::with_capacity((info.width * info.height * 4) as usize);
            for px in raw.chunks_exact(2) {
                out.extend_from_slice(&[px[0], px[0], px[0], px[1]]);
            }
            out
        }
        png::ColorType::Grayscale => {
            let mut out = Vec::with_capacity((info.width * info.height * 4) as usize);
            for &g in raw {
                out.extend_from_slice(&[g, g, g, 255]);
            }
            out
        }
        png::ColorType::Indexed => unreachable!("EXPAND expands indexed PNGs"),
    };

    (info.width, info.height, rgba)
}

fn png_crc32(bytes: &[u8]) -> u32 {
    let mut crc: u32 = 0xFFFF_FFFF;
    for &b in bytes {
        crc ^= u32::from(b);
        for _ in 0..8 {
            crc = if (crc & 1) != 0 {
                (crc >> 1) ^ 0xEDB8_8320
            } else {
                crc >> 1
            };
        }
    }
    !crc
}

fn append_png_chunk(buf: &mut Vec<u8>, name: [u8; 4], payload: &[u8]) {
    buf.extend_from_slice(&(payload.len() as u32).to_be_bytes());
    let start = buf.len();
    buf.extend_from_slice(&name);
    buf.extend_from_slice(payload);
    let crc = png_crc32(&buf[start..]);
    buf.extend_from_slice(&crc.to_be_bytes());
}

/// Build an unoptimized RGBA PNG with optional Display P3 `iCCP` chunk, `tEXt` bloat, and transparent pixels.
fn build_unoptimized_rgba_png(
    width: u32,
    height: u32,
    icc_profile: Option<&[u8]>,
    extra_text_bloat: bool,
) -> Vec<u8> {
    let mut raw_rgba = Vec::with_capacity((width * height * 4) as usize);
    for y in 0..height {
        for x in 0..width {
            let alpha = if (x + y) % 5 == 0 {
                0u8 // Fully transparent pixel with non-zero RGB underneath!
            } else if (x + y) % 3 == 0 {
                128u8
            } else {
                255u8
            };
            let r = ((x * 7 + y * 3 + 41) % 256) as u8;
            let g = ((x * 5 + y * 11 + 97) % 256) as u8;
            let b = ((x * 13 + y * 2 + 19) % 256) as u8;
            raw_rgba.extend_from_slice(&[r, g, b, alpha]);
        }
    }

    // Encode at fastest compression using `png` crate first
    let mut base_png = Vec::new();
    {
        let mut enc = png::Encoder::new(&mut base_png, width, height);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        enc.set_compression(png::Compression::Fast);
        let mut writer = enc.write_header().unwrap();
        writer.write_image_data(&raw_rgba).unwrap();
    }

    // Splice optional `iCCP` and `tEXt` chunks right after `IHDR` (offset 8 + 25 = 33)
    let ihdr_end = 8 + 4 + 4 + 13 + 4;
    let mut out = Vec::with_capacity(base_png.len() + 8192);
    out.extend_from_slice(&base_png[..ihdr_end]);

    if let Some(icc) = icc_profile {
        use std::io::Write;
        let mut iccp_payload = Vec::new();
        iccp_payload.extend_from_slice(b"Display P3\0");
        iccp_payload.push(0); // deflate compression method
        let mut z = ZlibEncoder::new(Vec::new(), Compression::fast());
        z.write_all(icc).unwrap();
        iccp_payload.extend_from_slice(&z.finish().unwrap());
        append_png_chunk(&mut out, *b"iCCP", &iccp_payload);
    }

    if extra_text_bloat {
        let mut comment = b"Comment\0".to_vec();
        comment.extend_from_slice(&vec![b'X'; 4096]);
        append_png_chunk(&mut out, *b"tEXt", &comment);
    }

    out.extend_from_slice(&base_png[ihdr_end..]);
    out
}

fn inflate_png_iccp_profile(png_bytes: &[u8]) -> Option<Vec<u8>> {
    let chunk = find_png_chunk(png_bytes, *b"iCCP")?;
    let nul_pos = chunk.iter().position(|&b| b == 0)?;
    let compressed = chunk.get(nul_pos + 2..)?;
    let mut decoder = ZlibDecoder::new(compressed);
    let mut icc = Vec::new();
    decoder.read_to_end(&mut icc).ok()?;
    Some(icc)
}

/// Encode a baseline unoptimized-Huffman RGB JPEG via TurboJPEG v3, with optional ICC and APP1 EXIF bloat.
fn build_test_jpeg(
    width: u32,
    height: u32,
    icc_profile: Option<&[u8]>,
    exif_orientation: Option<u16>,
    bloat_bytes: usize,
) -> Vec<u8> {
    unsafe extern "C" {
        fn tj3InitVersion(init_type: c_int, api_version: c_int) -> *mut c_void;
        fn tj3Destroy(handle: *mut c_void);
        fn tj3Set(handle: *mut c_void, param: c_int, value: c_int) -> c_int;
        fn tj3SetICCProfile(handle: *mut c_void, icc_buf: *mut c_uchar, icc_size: usize) -> c_int;
        fn tj3Compress8(
            handle: *mut c_void,
            src_buf: *const c_uchar,
            width: c_int,
            pitch: c_int,
            height: c_int,
            pixel_format: c_int,
            jpeg_buf: *mut *mut c_uchar,
            jpeg_size: *mut usize,
        ) -> c_int;
        fn tj3Free(buf: *mut c_void);
    }

    let mut rgb = Vec::with_capacity((width * height * 3) as usize);
    for y in 0..height {
        for x in 0..width {
            // Asymmetric pattern so rotation changes pixels measurably!
            let r = if x < width / 3 { 230 } else { ((x * 3) % 200) as u8 };
            let g = if y < height / 4 { 210 } else { ((y * 5) % 180) as u8 };
            let b = (((x + y * 2) * 7) % 256) as u8;
            rgb.extend_from_slice(&[r, g, b]);
        }
    }

    let raw_jpeg = unsafe {
        let h = tj3InitVersion(0, 3_002_000); // TJINIT_COMPRESS
        assert!(!h.is_null());
        assert_eq!(tj3Set(h, 3, 90), 0); // TJPARAM_QUALITY = 90
        assert_eq!(tj3Set(h, 4, 0), 0); // TJPARAM_SUBSAMP = TJSAMP_444 (8x8 MCU)
        assert_eq!(tj3Set(h, 11, 0), 0); // TJPARAM_OPTIMIZE = 0 (unoptimized default Huffman tables!)
        assert_eq!(tj3Set(h, 12, 0), 0); // TJPARAM_PROGRESSIVE = 0

        if let Some(icc) = icc_profile {
            let mut icc_copy = icc.to_vec();
            assert_eq!(tj3SetICCProfile(h, icc_copy.as_mut_ptr(), icc_copy.len()), 0);
        }

        let mut buf: *mut c_uchar = ptr::null_mut();
        let mut size: usize = 0;
        assert_eq!(
            tj3Compress8(
                h,
                rgb.as_ptr(),
                width as c_int,
                (width * 3) as c_int,
                height as c_int,
                0, // TJPF_RGB
                &mut buf,
                &mut size,
            ),
            0
        );
        let out = std::slice::from_raw_parts(buf, size).to_vec();
        tj3Free(buf.cast());
        tj3Destroy(h);
        out
    };

    // Optionally splice an APP1 EXIF segment + COM bloat right after SOI (0xFF 0xD8)
    let mut final_jpeg = Vec::with_capacity(raw_jpeg.len() + bloat_bytes + 128);
    final_jpeg.extend_from_slice(&raw_jpeg[..2]);

    if let Some(orient) = exif_orientation {
        let tiff = pith_core::exif_orientation::build_minimal_tiff_orientation(orient);
        let mut exif_payload = b"Exif\0\0".to_vec();
        exif_payload.extend_from_slice(&tiff);
        // Pad trailing fake GPS/thumbnail bytes inside APP1 segment
        exif_payload.extend(std::iter::repeat_n(b'G', bloat_bytes));
        let seg_len = (exif_payload.len() + 2) as u16;
        final_jpeg.extend_from_slice(&[0xFF, 0xE1]);
        final_jpeg.extend_from_slice(&seg_len.to_be_bytes());
        final_jpeg.extend_from_slice(&exif_payload);
    } else if bloat_bytes > 0 {
        let comment_len = (bloat_bytes + 2) as u16;
        final_jpeg.extend_from_slice(&[0xFF, 0xFE]); // COM marker
        final_jpeg.extend_from_slice(&comment_len.to_be_bytes());
        final_jpeg.extend(std::iter::repeat_n(b'C', bloat_bytes));
    }

    final_jpeg.extend_from_slice(&raw_jpeg[2..]);
    final_jpeg
}

/// Build a lossless or lossy WebP with optional ICCP, EXIF Orientation, and XMP bloat.
fn build_test_webp(
    width: u32,
    height: u32,
    lossless: bool,
    icc_profile: Option<&[u8]>,
    exif_orientation: Option<u16>,
    xmp_bloat: usize,
) -> Vec<u8> {
    unsafe extern "C" {
        fn pith_webp_encode_lossless_rgba(
            rgba: *const u8,
            width: c_int,
            height: c_int,
            level: c_int,
            out_buf: *mut *mut u8,
            out_len: *mut usize,
        ) -> c_int;
        fn WebPEncodeRGBA(
            rgba: *const u8,
            width: c_int,
            height: c_int,
            stride: c_int,
            quality_factor: f32,
            output: *mut *mut u8,
        ) -> usize;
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
        fn WebPNewInternal(version: c_int) -> *mut c_void;
        fn WebPMuxSetImage(mux: *mut c_void, bitstream: *const WebPDataC, copy_data: c_int)
            -> c_int;
        fn WebPMuxSetChunk(
            mux: *mut c_void,
            fourcc: *const i8,
            chunk_data: *const WebPDataC,
            copy_data: c_int,
        ) -> c_int;
        fn WebPMuxAssemble(mux: *mut c_void, assembled: *mut WebPDataC) -> c_int;
        fn WebPMuxDelete(mux: *mut c_void);
        fn pith_webp_free(ptr: *mut c_void);
    }

    #[repr(C)]
    struct WebPDataC {
        bytes: *const u8,
        size: usize,
    }

    let mut rgba = Vec::with_capacity((width * height * 4) as usize);
    for y in 0..height {
        for x in 0..width {
            let a = if lossless && (x + y) % 4 == 0 {
                0u8 // Transparent pixel with non-zero RGB!
            } else {
                255u8
            };
            let r = ((x * 9 + 33) % 256) as u8;
            let g = ((y * 7 + 88) % 256) as u8;
            let b = (((x ^ y) * 11 + 17) % 256) as u8;
            rgba.extend_from_slice(&[r, g, b, a]);
        }
    }

    let base_webp = unsafe {
        if lossless {
            // Level 0 = fastest/unoptimized lossless VP8L with `exact = 1`
            let mut ptr: *mut u8 = ptr::null_mut();
            let mut len: usize = 0;
            assert_eq!(
                pith_webp_encode_lossless_rgba(
                    rgba.as_ptr(),
                    width as c_int,
                    height as c_int,
                    0,
                    &mut ptr,
                    &mut len,
                ),
                0
            );
            let v = std::slice::from_raw_parts(ptr, len).to_vec();
            pith_webp_free(ptr.cast());
            v
        } else {
            let mut ptr: *mut u8 = ptr::null_mut();
            let len = WebPEncodeRGBA(
                rgba.as_ptr(),
                width as c_int,
                height as c_int,
                (width * 4) as c_int,
                85.0,
                &mut ptr,
            );
            assert!(len > 0 && !ptr.is_null());
            let v = std::slice::from_raw_parts(ptr, len).to_vec();
            pith_webp_free(ptr.cast());
            v
        }
    };

    if icc_profile.is_none() && exif_orientation.is_none() && xmp_bloat == 0 {
        return base_webp;
    }

    unsafe {
        let mux = WebPNewInternal(0x0109);
        assert!(!mux.is_null());
        let img_data = WebPDataC {
            bytes: base_webp.as_ptr(),
            size: base_webp.len(),
        };
        assert_eq!(WebPMuxSetImage(mux, &img_data, 1), 1);

        if let Some(icc) = icc_profile {
            let d = WebPDataC {
                bytes: icc.as_ptr(),
                size: icc.len(),
            };
            assert_eq!(WebPMuxSetChunk(mux, b"ICCP\0".as_ptr().cast(), &d, 1), 1);
        }

        if let Some(orient) = exif_orientation {
            let mut exif = pith_core::exif_orientation::build_minimal_tiff_orientation(orient).to_vec();
            exif.extend(std::iter::repeat_n(b'E', 1024));
            let d = WebPDataC {
                bytes: exif.as_ptr(),
                size: exif.len(),
            };
            assert_eq!(WebPMuxSetChunk(mux, b"EXIF\0".as_ptr().cast(), &d, 1), 1);
        }

        if xmp_bloat > 0 {
            let xmp = vec![b'M'; xmp_bloat];
            let d = WebPDataC {
                bytes: xmp.as_ptr(),
                size: xmp.len(),
            };
            assert_eq!(WebPMuxSetChunk(mux, b"XMP \0".as_ptr().cast(), &d, 1), 1);
        }

        let mut assembled = WebPDataC {
            bytes: ptr::null(),
            size: 0,
        };
        assert_eq!(WebPMuxAssemble(mux, &mut assembled), 1);
        let out = std::slice::from_raw_parts(assembled.bytes, assembled.size).to_vec();
        pith_webp_free(assembled.bytes.cast_mut().cast());
        WebPMuxDelete(mux);
        let _ = pith_webp_remux;
        out
    }
}

#[test]
fn png_transparent_rgba_pixel_hash_and_display_p3_icc_preserved() {
    let p3_icc = load_display_p3_icc();
    let src_png = build_unoptimized_rgba_png(96, 72, Some(&p3_icc), true);
    let (orig_w, orig_h, orig_rgba) = independent_decode_png_rgba8(&src_png);
    let orig_hash = sha256_hex(&orig_rgba);

    for preset in [Preset::Fast, Preset::Standard, Preset::Max] {
        let opts = OptimizeOptions {
            preset,
            keep_metadata: false,
            strip_icc: false,
            ..Default::default()
        };
        let optimized = optimize_bytes(&src_png, ImageFormat::Png, &opts).expect("PNG optimize");
        assert!(
            optimized.len() < src_png.len(),
            "Expected optimized PNG ({}) < source ({}) for preset {preset}",
            optimized.len(),
            src_png.len()
        );

        // 1. Pixel-level 100% lossless RGBA SHA-256 assertion (including RGB under alpha == 0!)
        let (new_w, new_h, new_rgba) = independent_decode_png_rgba8(&optimized);
        assert_eq!((orig_w, orig_h), (new_w, new_h));
        assert_eq!(
            orig_hash,
            sha256_hex(&new_rgba),
            "RGBA pixel SHA-256 mismatch on preset {preset}"
        );

        // 2. Display P3 ICC profile preserved byte-for-byte
        assert!(has_png_iccp_chunk(&optimized), "Display P3 iCCP chunk missing!");
        let extracted_icc = inflate_png_iccp_profile(&optimized).expect("inflate iCCP");
        assert_eq!(extracted_icc, p3_icc, "Display P3 ICC bytes altered!");

        // 3. Redundant tEXt bloat stripped by default
        assert!(find_png_chunk(&optimized, *b"tEXt").is_none());
    }

    // Verify explicit `strip_icc: true` removes iCCP while keeping RGBA pixels identical
    let stripped = optimize_bytes(
        &src_png,
        ImageFormat::Png,
        &OptimizeOptions {
            strip_icc: true,
            ..Default::default()
        },
    )
    .unwrap();
    assert!(!has_png_iccp_chunk(&stripped));
    assert_eq!(orig_hash, sha256_hex(&independent_decode_png_rgba8(&stripped).2));

    // 4. Flat-color (2-color) Display P3 PNG must NOT be reduced to Indexed PLTE,
    //    so macOS ImageIO (`sips -g profile`) still recognizes `profile: Display P3`!
    let mut flat_png = Vec::new();
    {
        let mut raw = Vec::with_capacity(16 * 16 * 4);
        for i in 0..(16 * 16) {
            if i % 2 == 0 {
                raw.extend_from_slice(&[242, 56, 82, 255]);
            } else {
                raw.extend_from_slice(&[31, 199, 133, 255]);
            }
        }
        let mut enc = png::Encoder::new(&mut flat_png, 16, 16);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        let mut w = enc.write_header().unwrap();
        w.write_image_data(&raw).unwrap();
    }
    let ihdr_end = 8 + 4 + 4 + 13 + 4;
    let mut flat_p3_png = Vec::new();
    flat_p3_png.extend_from_slice(&flat_png[..ihdr_end]);
    {
        use std::io::Write;
        let mut iccp_payload = b"Display P3\0\x00".to_vec();
        let mut z = ZlibEncoder::new(Vec::new(), Compression::fast());
        z.write_all(&p3_icc).unwrap();
        iccp_payload.extend_from_slice(&z.finish().unwrap());
        append_png_chunk(&mut flat_p3_png, *b"iCCP", &iccp_payload);
    }
    flat_p3_png.extend_from_slice(&flat_png[ihdr_end..]);

    let opt_flat_p3 =
        optimize_bytes(&flat_p3_png, ImageFormat::Png, &OptimizeOptions::default()).unwrap();
    assert!(find_png_chunk(&opt_flat_p3, *b"PLTE").is_none(), "Display P3 PNG must not use PLTE!");
    if Path::new("/usr/bin/sips").exists() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("flat_p3.png");
        fs::write(&p, &opt_flat_p3).unwrap();
        let out = std::process::Command::new("/usr/bin/sips")
            .args(["-g", "profile", p.to_str().unwrap()])
            .output()
            .unwrap();
        let stdout = String::from_utf8_lossy(&out.stdout);
        assert!(
            stdout.contains("profile: Display P3"),
            "macOS ImageIO failed to recognize Display P3 after PNG optimization: {stdout}"
        );
    }
}

#[test]
fn jpeg_lossless_entropy_display_p3_icc_and_exif_orientation() {
    let p3_icc = load_display_p3_icc();

    // Case 1: Display P3 JPEG with unoptimized Huffman tables + 4 KB COM bloat
    let src_jpeg = build_test_jpeg(128, 96, Some(&p3_icc), None, 4096);
    let (orig_w, orig_h, orig_rgb) = decode_jpeg_rgb8(&src_jpeg).unwrap();
    let orig_rgb_hash = sha256_hex(&orig_rgb);

    let opt_jpeg = optimize_bytes(&src_jpeg, ImageFormat::Jpeg, &OptimizeOptions::default())
        .expect("JPEG lossless optimize");
    assert!(opt_jpeg.len() < src_jpeg.len());

    // Exact decoded RGB hash matches 100% (proving zero DCT requantization!)
    let (new_w, new_h, new_rgb) = decode_jpeg_rgb8(&opt_jpeg).unwrap();
    assert_eq!((orig_w, orig_h), (new_w, new_h));
    assert_eq!(orig_rgb_hash, sha256_hex(&new_rgb));

    // Display P3 ICC profile preserved byte-for-byte
    let out_icc = extract_jpeg_icc(&opt_jpeg).unwrap().expect("ICC must exist");
    assert_eq!(out_icc, p3_icc);

    // Case 2: MCU-aligned vertical photo (64x48, Orientation = 6 -> 90° CW)
    let oriented_mcu = build_test_jpeg(64, 48, Some(&p3_icc), Some(6), 3000);
    let (_, _, pre_rot_rgb) = decode_jpeg_rgb8(&oriented_mcu).unwrap();
    let opt_rot =
        optimize_bytes(&oriented_mcu, ImageFormat::Jpeg, &OptimizeOptions::default()).unwrap();
    assert!(opt_rot.len() < oriented_mcu.len());

    let (rot_w, rot_h, rot_rgb) = decode_jpeg_rgb8(&opt_rot).unwrap();
    assert_eq!((rot_w, rot_h), (48, 64), "Expected lossless 90° CW rotation to 48x64");
    assert_eq!(
        pith_core::exif_orientation::extract_jpeg_exif_orientation(&opt_rot),
        None,
        "EXIF APP1 should be completely stripped after lossless DCT rotation"
    );
    assert_eq!(extract_jpeg_icc(&opt_rot).unwrap().as_deref(), Some(p3_icc.as_slice()));

    // Verify rotated pixel correspondence: source (x, y) -> destination (H - 1 - y, x).
    // Note: separable 2D integer IDCT runs column-pass then row-pass, so transposing DCT blocks
    // swaps pass order (<= 2 LSB fixed-point rounding delta), while a 4x90° (360°) DCT rotation
    // roundtrip restores the exact 100% identical SHA-256 RGB buffer!
    for y in 0..48usize {
        for x in 0..64usize {
            let src_idx = (y * 64 + x) * 3;
            let dst_x = 48 - 1 - y;
            let dst_y = x;
            let dst_idx = (dst_y * 48 + dst_x) * 3;
            for c in 0..3 {
                let diff = pre_rot_rgb[src_idx + c].abs_diff(rot_rgb[dst_idx + c]);
                assert!(
                    diff <= 4,
                    "Unexpected pixel delta {diff} at ({x},{y}) channel {c}"
                );
            }
        }
    }

    // Prove mathematical DCT invertibility: 3 more 90° CW lossless transforms (total 360°) -> 0 diff!
    let mut cur_jpeg = opt_rot.clone();
    for _ in 0..3 {
        let with_orient6 = pith_core::exif_orientation::inject_jpeg_minimal_orientation(&cur_jpeg, 6);
        cur_jpeg =
            optimize_bytes(&with_orient6, ImageFormat::Jpeg, &OptimizeOptions::default()).unwrap();
    }
    let (rt_w, rt_h, rt_rgb) = decode_jpeg_rgb8(&cur_jpeg).unwrap();
    assert_eq!((rt_w, rt_h), (64, 48));
    assert_eq!(
        sha256_hex(&pre_rot_rgb),
        sha256_hex(&rt_rgb),
        "360° (4x 90°) lossless DCT rotation roundtrip must have 100% identical RGB SHA-256!"
    );

    // Case 3: Odd non-MCU-aligned JPEG (65x47, Orientation = 6) -> strips 3 KB GPS bloat,
    // keeps unrotated exact pixels, and preserves minimal Orientation=6 tag!
    let oriented_odd = build_test_jpeg(65, 47, None, Some(6), 3000);
    let (_, _, odd_orig_rgb) = decode_jpeg_rgb8(&oriented_odd).unwrap();
    let opt_odd =
        optimize_bytes(&oriented_odd, ImageFormat::Jpeg, &OptimizeOptions::default()).unwrap();
    assert!(opt_odd.len() + 2500 < oriented_odd.len());
    assert_eq!(
        pith_core::exif_orientation::extract_jpeg_exif_orientation(&opt_odd),
        Some(6),
        "Non-MCU-aligned JPEG must retain minimal Orientation=6 tag so it never turns sideways"
    );
    let (odd_w, odd_h, odd_new_rgb) = decode_jpeg_rgb8(&opt_odd).unwrap();
    assert_eq!((odd_w, odd_h), (65, 47));
    assert_eq!(sha256_hex(&odd_orig_rgb), sha256_hex(&odd_new_rgb));
}

#[test]
fn webp_lossless_exact_rgba_and_lossy_no_reencode_with_display_p3() {
    let p3_icc = load_display_p3_icc();

    // 1. Lossless WebP (VP8L) with transparent pixels + Display P3 ICC + XMP bloat
    let lossless_src = build_test_webp(80, 64, true, Some(&p3_icc), None, 2048);
    let (lw, lh, l_rgba) = decode_webp_rgba8(&lossless_src).unwrap();
    let l_hash = sha256_hex(&l_rgba);

    let lossless_opt =
        optimize_bytes(&lossless_src, ImageFormat::Webp, &OptimizeOptions::default()).unwrap();
    assert!(lossless_opt.len() < lossless_src.len());

    let (nw, nh, n_rgba) = decode_webp_rgba8(&lossless_opt).unwrap();
    assert_eq!((lw, lh), (nw, nh));
    assert_eq!(
        l_hash,
        sha256_hex(&n_rgba),
        "Lossless WebP RGBA SHA-256 (including RGB under alpha==0) must be 100% identical!"
    );
    assert_eq!(
        extract_webp_chunk(&lossless_opt, *b"ICCP").unwrap().as_deref(),
        Some(p3_icc.as_slice())
    );
    assert!(extract_webp_chunk(&lossless_opt, *b"XMP ").unwrap().is_none());

    // 2. Lossy WebP (VP8) with Display P3 ICC + EXIF Orientation=6 + XMP bloat -> NO re-encoding!
    let lossy_src = build_test_webp(80, 64, false, Some(&p3_icc), Some(6), 2048);
    let (_, _, lossy_orig_rgba) = decode_webp_rgba8(&lossy_src).unwrap();
    let lossy_orig_hash = sha256_hex(&lossy_orig_rgba);

    let lossy_opt =
        optimize_bytes(&lossy_src, ImageFormat::Webp, &OptimizeOptions::default()).unwrap();
    assert!(lossy_opt.len() + 2000 < lossy_src.len());

    let (_, _, lossy_new_rgba) = decode_webp_rgba8(&lossy_opt).unwrap();
    assert_eq!(
        lossy_orig_hash,
        sha256_hex(&lossy_new_rgba),
        "Lossy WebP bitstream must never be re-encoded!"
    );
    assert_eq!(
        extract_webp_chunk(&lossy_opt, *b"ICCP").unwrap().as_deref(),
        Some(p3_icc.as_slice())
    );
    let min_exif = extract_webp_chunk(&lossy_opt, *b"EXIF")
        .unwrap()
        .expect("Orientation-only EXIF retained");
    assert_eq!(min_exif.len(), 26);
    assert_eq!(
        pith_core::exif_orientation::parse_exif_orientation_from_tiff_or_exif(&min_exif),
        Some(6)
    );
}

#[test]
fn svg_lossless_cleanup_preserves_semantics_and_text_whitespace() {
    let raw_svg = br##"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
<!-- Exported by Inkscape / Illustrator -->
<svg xmlns="http://www.w3.org/2000/svg"
     xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape"
     xmlns:sodipodi="http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd"
     inkscape:version="1.3.2"
     sodipodi:docname="icon.svg"
     viewBox="  0   0   24   24  "
     xml:space="default">
  <metadata>
    <rdf:RDF>Huge editor metadata block that wastes kilobytes</rdf:RDF>
  </metadata>
  <sodipodi:namedview pagecolor="#ffffff" bordercolor="#666666"/>
  <style>
    .cls-1 { fill: #0a84ff; }
  </style>
  <g id="main-layer" data-name="Layer 1">
    <path class="cls-1" d="  M  2  4  L  22  4  L  12  20  Z  " style="  stroke-width :  2px ; opacity : 0.9 ; "/>
    <text x="4" y="16" xml:space="preserve">  Keep   Exact   Spaces  </text>
  </g>
</svg>"##;

    let opts = OptimizeOptions {
        preset: Preset::Max,
        ..Default::default()
    };
    let opt_svg = optimize_bytes(raw_svg, ImageFormat::Svg, &opts).expect("SVG optimize");
    assert!(opt_svg.len() < raw_svg.len());

    let out_str = std::str::from_utf8(&opt_svg).unwrap();
    assert!(!out_str.contains("<!--"));
    assert!(!out_str.contains("<metadata"));
    assert!(!out_str.contains("sodipodi:"));
    assert!(!out_str.contains("inkscape:"));
    assert!(out_str.contains("viewBox=\"0 0 24 24\""));
    assert!(out_str.contains(".cls-1 { fill: #0a84ff; }"));
    assert!(out_str.contains(">  Keep   Exact   Spaces  </text>"));
}

#[test]
fn edge_cases_already_optimal_corrupt_readonly_backup_restore_and_scanner() {
    let tmp = tempfile::tempdir().unwrap();
    let root = tmp.path();

    // 1. Already optimal PNG -> must report `Skipped` and keep inode untouched
    let optimal_path = root.join("optimal.png");
    let raw_png = build_unoptimized_rgba_png(32, 32, None, false);
    let max_png = optimize_bytes(
        &raw_png,
        ImageFormat::Png,
        &OptimizeOptions {
            preset: Preset::Max,
            ..Default::default()
        },
    )
    .unwrap();
    fs::write(&optimal_path, &max_png).unwrap();
    let orig_ino = fs::metadata(&optimal_path).unwrap().ino();

    // 2. Optimizable PNG with backup_dir + restore verification
    let shrink_path = root.join("shrink.png");
    let bloated_png = build_unoptimized_rgba_png(64, 64, None, true);
    let bloated_hash = sha256_hex(&bloated_png);
    fs::write(&shrink_path, &bloated_png).unwrap();

    // 3. Corrupted files (.png & .jpg) -> must report `Failed` and leave zero temp files
    let corrupt_png = root.join("corrupt.png");
    fs::write(&corrupt_png, b"\x89PNG\r\n\x1a\ntruncated_garbage_idat").unwrap();
    let corrupt_jpg = root.join("corrupt.jpg");
    fs::write(&corrupt_jpg, b"\xFF\xD8\xFF\xE0broken_jpeg_stream").unwrap();

    // 4. Read-only file (0444) -> must refuse in-place overwrite safely
    let readonly_path = root.join("readonly.png");
    fs::write(&readonly_path, &bloated_png).unwrap();
    let mut ro_perms = fs::metadata(&readonly_path).unwrap().permissions();
    ro_perms.set_mode(0o444);
    fs::set_permissions(&readonly_path, ro_perms).unwrap();

    // 5. Hidden directory, non-image file, and symlink loop!
    let hidden_dir = root.join(".hidden_assets");
    fs::create_dir(&hidden_dir).unwrap();
    fs::write(hidden_dir.join("secret.png"), &bloated_png).unwrap();
    fs::write(root.join("README.md"), b"# Not an image").unwrap();
    fs::write(root.join(".DS_Store"), b"macOS metadata").unwrap();

    let sub_dir = root.join("nested");
    fs::create_dir(&sub_dir).unwrap();
    symlink(root, sub_dir.join("loop_back_to_root")).unwrap();

    // Run recursive scanner on `root`
    let discovered = scan_paths(&[root.to_path_buf()]);
    // Should find exactly: corrupt.jpg, corrupt.png, optimal.png, readonly.png, shrink.png (5 files)
    assert_eq!(discovered.len(), 5, "Discovered: {discovered:?}");

    let backup_dir = root.join(".test_backups");
    let pool = build_thread_pool(Some(2)).unwrap();
    let tasks: Vec<QueuedTask> = discovered
        .into_iter()
        .enumerate()
        .map(|(i, d)| QueuedTask {
            id: format!("t-{i}"),
            discovered: d,
        })
        .collect();

    let opts = OptimizeOptions {
        preset: Preset::Standard,
        backup_policy: BackupPolicy::BackupDir(backup_dir.clone()),
        ..Default::default()
    };

    let outcomes = process_batch_in_pool(
        &pool,
        &tasks,
        &opts,
        &CancelRegistry::new(),
        |_| {},
        |_, _| {},
        |_| {},
    );

    let find_outcome = |p: &Path| {
        outcomes
            .iter()
            .find(|o| o.path == p)
            .unwrap_or_else(|| panic!("Missing outcome for {}", p.display()))
    };

    // Assert already optimal file skipped and inode untouched
    let o_opt = find_outcome(&optimal_path);
    assert_eq!(o_opt.status, FileStatus::Skipped);
    assert_eq!(o_opt.saved_bytes, 0);
    assert_eq!(fs::metadata(&optimal_path).unwrap().ino(), orig_ino);

    // Assert shrink.png optimized + backed up + restorable to 100% original bytes
    let o_shrink = find_outcome(&shrink_path);
    assert_eq!(o_shrink.status, FileStatus::Optimized);
    assert!(o_shrink.saved_bytes > 4000);
    let b_path = o_shrink.backup_path.as_ref().expect("backup path present");
    assert!(b_path.exists());
    restore_from_backup(b_path, &shrink_path).expect("restore backup");
    assert_eq!(sha256_hex(&fs::read(&shrink_path).unwrap()), bloated_hash);

    // Assert corrupt files failed cleanly
    assert_eq!(find_outcome(&corrupt_png).status, FileStatus::Failed);
    assert_eq!(find_outcome(&corrupt_jpg).status, FileStatus::Failed);

    // Assert read-only file failed cleanly and kept original bytes
    let o_ro = find_outcome(&readonly_path);
    assert_eq!(o_ro.status, FileStatus::Failed);
    assert!(
        o_ro.error
            .as_deref()
            .unwrap_or_default()
            .contains("read-only")
    );
    assert_eq!(sha256_hex(&fs::read(&readonly_path).unwrap()), bloated_hash);

    // Assert zero leftover `.pith-tmp-*` files
    for entry in fs::read_dir(root).unwrap() {
        let name = entry.unwrap().file_name().to_string_lossy().into_owned();
        assert!(!name.starts_with(".pith-tmp-"), "Leftover temp file: {name}");
    }

    // Restore permissions so tempdir cleans up cleanly
    let mut rw = fs::metadata(&readonly_path).unwrap().permissions();
    rw.set_mode(0o644);
    fs::set_permissions(&readonly_path, rw).unwrap();
}

#[test]
fn smart_perceptual_mode_achieves_tinypng_grade_reduction_and_keeps_icc() {
    let p3_icc = load_display_p3_icc();
    // Build a realistic 400x300 anti-aliased chart/UI graphic with radial gradients, soft shadows, and curves
    let (w, h) = (400u32, 300u32);
    let mut rgba = Vec::with_capacity((w * h * 4) as usize);
    for y in 0..h {
        for x in 0..w {
            let fx = x as f32 / w as f32;
            let fy = y as f32 / h as f32;
            let dx = fx - 0.45;
            let dy = fy - 0.52;
            let dist = (dx * dx + dy * dy).sqrt();
            // Smooth anti-aliased ring + soft radial glow + subtle grain (thousands of unique RGB shades)
            let ring = (1.0 - ((dist - 0.25).abs() * 38.0).clamp(0.0, 1.0)).powi(2);
            let glow = (1.0 - (dist * 2.1).clamp(0.0, 1.0)) * 0.45;
            let noise = (((x * 131 + y * 197) ^ (x * y)) % 7) as f32 / 255.0;
            let r = ((0.96 - glow * 0.4 - ring * 0.7 + noise).clamp(0.0, 1.0) * 255.0) as u8;
            let g = ((0.97 - glow * 0.1 - ring * 0.2 + noise).clamp(0.0, 1.0) * 255.0) as u8;
            let b = ((0.98 + glow * 0.02 - ring * 0.5 + noise).clamp(0.0, 1.0) * 255.0) as u8;
            rgba.extend_from_slice(&[r, g, b, 255]);
        }
    }
    let mut base_png = Vec::new();
    {
        let mut enc = png::Encoder::new(&mut base_png, w, h);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        let mut writer = enc.write_header().unwrap();
        writer.write_image_data(&rgba).unwrap();
    }
    let ihdr_end = 8 + 4 + 4 + 13 + 4;
    let mut chart_png = Vec::new();
    chart_png.extend_from_slice(&base_png[..ihdr_end]);
    {
        use std::io::Write;
        let mut iccp_payload = b"Display P3\0\x00".to_vec();
        let mut z = ZlibEncoder::new(Vec::new(), Compression::fast());
        z.write_all(&p3_icc).unwrap();
        iccp_payload.extend_from_slice(&z.finish().unwrap());
        append_png_chunk(&mut chart_png, *b"iCCP", &iccp_payload);
    }
    chart_png.extend_from_slice(&base_png[ihdr_end..]);

    let lossless = optimize_bytes(&chart_png, ImageFormat::Png, &OptimizeOptions::default()).unwrap();
    let smart = optimize_bytes(
        &chart_png,
        ImageFormat::Png,
        &OptimizeOptions {
            quality_mode: QualityMode::Smart,
            preset: Preset::Standard,
            ..Default::default()
        },
    )
    .expect("smart PNG optimize");

    println!(
        "Realistic chart PNG: raw={} B, strict_lossless={} B, smart_perceptual={} B",
        chart_png.len(),
        lossless.len(),
        smart.len()
    );
    assert!(
        smart.len() * 2 < lossless.len(),
        "Expected Smart perceptual PNG ({}) to be < 50% of strict lossless ({})",
        smart.len(),
        lossless.len()
    );
    assert!(has_png_iccp_chunk(&smart), "ICC profile must remain preserved in Smart PNG");
    let (dw, dh, _) = independent_decode_png_rgba8(&smart);
    assert_eq!((dw, dh), (w, h));
}
