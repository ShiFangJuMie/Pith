//! Lossless & Smart Perceptual (TinyPNG-grade) PNG / APNG optimization.
//!
//! - `QualityMode::Lossless`: `oxipng` bit-exact optimization (`optimize_alpha = false`), preserving
//!   truecolor RGB/RGBA on Display P3 PNGs so macOS `ImageIO` never drops wide-gamut profiles.
//! - `QualityMode::Smart`: Two-stage TinyPNG-beating pipeline:
//!   1. `libimgquant` v3 (OKLab variance-based median cut + Hartigan k-means + ordered palette)
//!      quantizes 24/32-bit RGBA down to an adaptive 256-color palette with alpha & dithering;
//!   2. `oxipng` (`libdeflater` level 12 / `zopfli`) squeezes the resulting indexed DEFLATE stream,
//!      preserving Retina `pHYs`, `cICP`, `iCCP`, and non-1 `eXIf` Orientation.

use std::num::NonZeroU64;

use oxipng::{Deflater, FilterStrategy, Options, StripChunks, ZopfliOptions, indexset};

use crate::exif_orientation::{
    build_minimal_tiff_orientation, parse_exif_orientation_from_tiff_or_exif,
};
use crate::{OptimizeOptions, PithError, Preset, QualityMode};

const PNG_SIGNATURE: [u8; 8] = [0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A];

pub fn is_png(bytes: &[u8]) -> bool {
    bytes.starts_with(&PNG_SIGNATURE)
}

pub fn optimize_png(data: &[u8], options: &OptimizeOptions) -> Result<Vec<u8>, PithError> {
    if !is_png(data) {
        return Err(PithError::InvalidFormat("Invalid PNG signature".into()));
    }

    // Animated PNG (`acTL`) always uses multi-frame lossless oxipng path to preserve all frames.
    if options.quality_mode == QualityMode::Smart && find_png_chunk(data, *b"acTL").is_none() {
        if let Some(smart_bytes) = try_optimize_png_smart(data, options)? {
            if smart_bytes.len() < data.len() {
                return Ok(smart_bytes);
            }
            // Only compute full lossless fallback when quantized output wasn't smaller than input
            let lossless = optimize_png_lossless(data, options, false)?;
            return Ok(if smart_bytes.len() < lossless.len() {
                smart_bytes
            } else {
                lossless
            });
        }
    }

    optimize_png_lossless(data, options, false)
}

fn try_optimize_png_smart(
    data: &[u8],
    options: &OptimizeOptions,
) -> Result<Option<Vec<u8>>, PithError> {
    let orig_phys = find_png_chunk(data, *b"pHYs").map(<[u8]>::to_vec);
    let orig_cicp = if !options.strip_icc {
        find_png_chunk(data, *b"cICP").map(<[u8]>::to_vec)
    } else {
        None
    };
    let orig_exif_orientation = if !options.keep_metadata {
        extract_png_exif_orientation(data)
    } else {
        None
    };

    let decoded = libimgquant::png_io::decode(data)
        .map_err(|e| PithError::Codec(format!("PNG decode failed: {e}")))?;

    // Match TinyPNG / pngquant behavior: min_q = 0 ensures complex multi-gradient graphics never
    // silently abort back to 24-bit RGBA, while target_q uses the fewest palette colors needed!
    let (speed, target_q, dither) = match options.preset {
        Preset::Fast => (4, 92, 0.85),
        Preset::Standard => (2, 82, 0.85),
        Preset::Max => (1, 70, 0.75),
    };

    let mut attr = libimgquant::new();
    let _ = attr.set_speed(speed);
    let _ = attr.set_max_colors(256);
    let _ = attr.set_quality(0, target_q);

    let gamma = decoded.image_gamma();
    let mut meta = decoded.metadata();
    if options.strip_icc {
        meta.icc_profile = None;
    }

    let width = decoded.width;
    let height = decoded.height;
    let Ok(mut img) = attr.new_image(decoded.pixels, width, height, gamma) else {
        return Ok(None);
    };

    let mut q_res = match attr.quantize(&mut img) {
        Ok(res) => res,
        Err(libimgquant::Error::QualityTooLow) => {
            // Image has too much photographic complexity for 256 colors at min_q; fall back to lossless
            return Ok(None);
        }
        Err(e) => return Err(PithError::Codec(format!("PNG quantization failed: {e}"))),
    };

    let _ = q_res.set_dithering_level(dither);
    let (palette, indices) = q_res
        .remapped(&mut img)
        .map_err(|e| PithError::Codec(format!("PNG palette remap failed: {e}")))?;

    let mut indexed_png = libimgquant::png_io::encode_indexed(&palette, &indices, width, height, &meta)
        .map_err(|e| PithError::Codec(format!("Indexed PNG encode failed: {e}")))?;

    if let Some(ref phys) = orig_phys {
        indexed_png = inject_png_chunk_before_idat(&indexed_png, *b"pHYs", phys);
    }
    if let Some(ref cicp) = orig_cicp {
        indexed_png = inject_png_chunk_before_idat(&indexed_png, *b"cICP", cicp);
    }

    // Stage 2: Run oxipng (allowing indexed palette & bit-depth compression!) to beat TinyPNG's DEFLATE!
    let mut refined = match optimize_png_lossless(&indexed_png, options, true) {
        Ok(b) if b.len() < indexed_png.len() => b,
        _ => indexed_png,
    };

    if let Some(orient) = orig_exif_orientation
        && (2..=8).contains(&orient)
    {
        refined = inject_png_minimal_exif_orientation(&refined, orient);
    }

    Ok(Some(refined))
}

fn optimize_png_lossless(
    data: &[u8],
    options: &OptimizeOptions,
    allow_indexed_with_icc: bool,
) -> Result<Vec<u8>, PithError> {
    let orig_exif_orientation = if !options.keep_metadata {
        extract_png_exif_orientation(data)
    } else {
        None
    };

    let mut oxi_opts = if allow_indexed_with_icc {
        // On palette-indexed PNGs, PNG spec 12.7 notes `None` / `Entropy` filters win while
        // spatial delta filters (`Sub`/`Average`/`Paeth`/brute-force) waste 10x CPU without gain.
        match options.preset {
            Preset::Fast => {
                let mut o = Options::from_preset(1);
                o.filters = indexset! { FilterStrategy::NONE };
                o
            }
            Preset::Standard => {
                let mut o = Options::from_preset(3);
                o.filters = indexset! { FilterStrategy::NONE, FilterStrategy::Entropy };
                o.deflater = Deflater::Libdeflater { compression: 12 };
                o
            }
            Preset::Max => {
                let mut o = Options::from_preset(4);
                o.filters = indexset! { FilterStrategy::NONE, FilterStrategy::Entropy };
                let mut z = ZopfliOptions::default();
                if let Some(iters) = NonZeroU64::new(5) {
                    z.iteration_count = iters;
                }
                o.deflater = Deflater::Zopfli(z);
                o
            }
        }
    } else {
        match options.preset {
            Preset::Fast => Options::from_preset(1),
            Preset::Standard => Options::from_preset(3),
            Preset::Max => {
                let mut o = Options::from_preset(6);
                let mut z = ZopfliOptions::default();
                if let Some(iters) = NonZeroU64::new(8) {
                    z.iteration_count = iters;
                }
                o.deflater = Deflater::Zopfli(z);
                o
            }
        }
    };

    oxi_opts.optimize_alpha = allow_indexed_with_icc;
    oxi_opts.scale_16 = false;
    oxi_opts.fix_errors = false;

    if !allow_indexed_with_icc
        && !options.strip_icc
        && (has_png_iccp_chunk(data) || has_non_srgb_cicp_chunk(data))
    {
        oxi_opts.palette_reduction = false;
        oxi_opts.grayscale_reduction = false;
        oxi_opts.bit_depth_reduction = false;
    }

    oxi_opts.strip = match (options.keep_metadata, options.strip_icc) {
        (true, false) => StripChunks::None,
        (true, true) => StripChunks::Strip(indexset! { *b"iCCP" }),
        (false, false) => StripChunks::Keep(indexset! {
            *b"cICP",
            *b"iCCP",
            *b"sRGB",
            *b"gAMA",
            *b"cHRM",
            *b"mDCV",
            *b"cLLI",
            *b"pHYs",
            *b"acTL",
            *b"fcTL",
            *b"fdAT",
        }),
        (false, true) => StripChunks::Keep(indexset! {
            *b"cICP",
            *b"sRGB",
            *b"gAMA",
            *b"cHRM",
            *b"mDCV",
            *b"cLLI",
            *b"pHYs",
            *b"acTL",
            *b"fcTL",
            *b"fdAT",
        }),
    };

    oxi_opts.force = !options.keep_metadata || options.strip_icc;

    let mut optimized = oxipng::optimize_from_memory(data, &oxi_opts)
        .map_err(|e| PithError::Codec(format!("PNG optimization failed: {e}")))?;

    if let Some(orient) = orig_exif_orientation
        && (2..=8).contains(&orient)
    {
        optimized = inject_png_minimal_exif_orientation(&optimized, orient);
    }

    Ok(optimized)
}

pub fn has_png_iccp_chunk(data: &[u8]) -> bool {
    find_png_chunk(data, *b"iCCP").is_some()
}

pub fn has_non_srgb_cicp_chunk(data: &[u8]) -> bool {
    if let Some(cicp) = find_png_chunk(data, *b"cICP") {
        return cicp.len() >= 2 && (cicp[0] != 1 || cicp[1] != 13);
    }
    false
}

pub fn find_png_chunk(data: &[u8], target: [u8; 4]) -> Option<&[u8]> {
    if !is_png(data) {
        return None;
    }
    let mut pos = 8;
    while pos + 12 <= data.len() {
        let len = u32::from_be_bytes([data[pos], data[pos + 1], data[pos + 2], data[pos + 3]])
            as usize;
        let name = [data[pos + 4], data[pos + 5], data[pos + 6], data[pos + 7]];
        let data_start = pos + 8;
        let data_end = data_start.checked_add(len)?;
        let crc_end = data_end.checked_add(4)?;
        if crc_end > data.len() {
            return None;
        }
        if name == target {
            return Some(&data[data_start..data_end]);
        }
        pos = crc_end;
    }
    None
}

fn extract_png_exif_orientation(data: &[u8]) -> Option<u16> {
    let exif_chunk = find_png_chunk(data, *b"eXIf")?;
    parse_exif_orientation_from_tiff_or_exif(exif_chunk)
}

fn inject_png_minimal_exif_orientation(png: &[u8], orientation: u16) -> Vec<u8> {
    let tiff = build_minimal_tiff_orientation(orientation);
    inject_png_chunk_before_idat(png, *b"eXIf", &tiff)
}

fn inject_png_chunk_before_idat(png: &[u8], chunk_name: [u8; 4], payload: &[u8]) -> Vec<u8> {
    if !is_png(png) || find_png_chunk(png, chunk_name).is_some() {
        return png.to_vec();
    }
    let mut pos = 8;
    let mut insert_at = None;
    while pos + 12 <= png.len() {
        let len =
            u32::from_be_bytes([png[pos], png[pos + 1], png[pos + 2], png[pos + 3]]) as usize;
        let name = [png[pos + 4], png[pos + 5], png[pos + 6], png[pos + 7]];
        if name == *b"PLTE" || name == *b"IDAT" || name == *b"acTL" || name == *b"fcTL" {
            // Note: `pHYs`, `cICP`, `iCCP`, `eXIf` are all valid before `PLTE` and `IDAT`!
            insert_at = Some(pos);
            break;
        }
        let Some(next) = pos.checked_add(12 + len) else {
            return png.to_vec();
        };
        pos = next;
    }

    let Some(insert_pos) = insert_at else {
        return png.to_vec();
    };

    let mut chunk = Vec::with_capacity(12 + payload.len());
    chunk.extend_from_slice(&(payload.len() as u32).to_be_bytes());
    chunk.extend_from_slice(&chunk_name);
    chunk.extend_from_slice(payload);
    let crc = png_crc32(&chunk[4..]);
    chunk.extend_from_slice(&crc.to_be_bytes());

    let mut out = Vec::with_capacity(png.len() + chunk.len());
    out.extend_from_slice(&png[..insert_pos]);
    out.extend_from_slice(&chunk);
    out.extend_from_slice(&png[insert_pos..]);
    out
}

fn png_crc32(bytes: &[u8]) -> u32 {
    let mut crc: u32 = 0xFFFF_FFFF;
    for &b in bytes {
        crc ^= u32::from(b);
        for _ in 0..8 {
            if (crc & 1) != 0 {
                crc = (crc >> 1) ^ 0xEDB8_8320;
            } else {
                crc >>= 1;
            }
        }
    }
    !crc
}
