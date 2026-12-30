//! Minimal, zero-panic EXIF Orientation parser and builder for JPEG, PNG, and WebP.

/// Parse TIFF IFD0 `Orientation` tag (0x0112).
/// Accepts either raw TIFF header (`II*\0` / `MM\0*`) or JPEG-style `Exif\0\0` prefix.
pub fn parse_exif_orientation_from_tiff_or_exif(buf: &[u8]) -> Option<u16> {
    let tiff = if buf.starts_with(b"Exif\0\0") {
        &buf[6..]
    } else {
        buf
    };

    if tiff.len() < 14 {
        return None;
    }

    let little_endian = match &tiff[0..4] {
        [b'I', b'I', 0x2A, 0x00] => true,
        [b'M', b'M', 0x00, 0x2A] => false,
        _ => return None,
    };

    let read_u16 = |offset: usize| -> Option<u16> {
        let bytes = tiff.get(offset..offset + 2)?;
        Some(if little_endian {
            u16::from_le_bytes([bytes[0], bytes[1]])
        } else {
            u16::from_be_bytes([bytes[0], bytes[1]])
        })
    };

    let read_u32 = |offset: usize| -> Option<u32> {
        let bytes = tiff.get(offset..offset + 4)?;
        Some(if little_endian {
            u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]])
        } else {
            u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]])
        })
    };

    let ifd0_offset = read_u32(4)? as usize;
    let num_entries = read_u16(ifd0_offset)? as usize;
    if num_entries > 512 {
        return None;
    }

    let entries_start = ifd0_offset.checked_add(2)?;
    for i in 0..num_entries {
        let entry_offset = entries_start.checked_add(i.checked_mul(12)?)?;
        let tag = read_u16(entry_offset)?;
        if tag == 0x0112 {
            let field_type = read_u16(entry_offset + 2)?;
            let count = read_u32(entry_offset + 4)?;
            // Orientation is SHORT (type 3), count 1
            if field_type == 3 && count == 1 {
                let val = read_u16(entry_offset + 8)?;
                if (1..=8).contains(&val) {
                    return Some(val);
                }
            }
        }
    }

    None
}

/// Scan JPEG markers before SOS (0xFFDA) to extract EXIF Orientation from APP1 (`0xFFE1`).
pub fn extract_jpeg_exif_orientation(jpeg: &[u8]) -> Option<u16> {
    if jpeg.len() < 4 || jpeg[0] != 0xFF || jpeg[1] != 0xD8 {
        return None;
    }

    let mut pos = 2;
    while pos + 4 <= jpeg.len() {
        if jpeg[pos] != 0xFF {
            return None;
        }
        // Skip padding 0xFF bytes
        while pos < jpeg.len() && jpeg[pos] == 0xFF {
            pos += 1;
        }
        if pos >= jpeg.len() {
            return None;
        }
        let marker = jpeg[pos];
        pos += 1;

        // Standalone markers without length
        if marker == 0xD8 || (0xD0..=0xD7).contains(&marker) || marker == 0x01 {
            continue;
        }
        // SOS or EOI: header markers finished
        if marker == 0xDA || marker == 0xD9 {
            break;
        }

        if pos + 2 > jpeg.len() {
            return None;
        }
        let seg_len = u16::from_be_bytes([jpeg[pos], jpeg[pos + 1]]) as usize;
        if seg_len < 2 || pos + seg_len > jpeg.len() {
            return None;
        }
        let payload = &jpeg[pos + 2..pos + seg_len];

        if marker == 0xE1 && payload.starts_with(b"Exif\0\0") {
            if let Some(orient) = parse_exif_orientation_from_tiff_or_exif(payload) {
                return Some(orient);
            }
        }

        pos += seg_len;
    }

    None
}

/// Build a minimal 26-byte little-endian TIFF payload containing only IFD0 `Orientation`.
pub fn build_minimal_tiff_orientation(orientation: u16) -> [u8; 26] {
    let o = orientation.to_le_bytes();
    [
        b'I', b'I', 0x2A, 0x00, // Little-endian TIFF header
        0x08, 0x00, 0x00, 0x00, // Offset to IFD0 = 8
        0x01, 0x00, // Number of directory entries = 1
        0x12, 0x01, // Tag 0x0112 (Orientation)
        0x03, 0x00, // Type 3 (SHORT)
        0x01, 0x00, 0x00, 0x00, // Count = 1
        o[0], o[1], 0x00, 0x00, // Value inline
        0x00, 0x00, 0x00, 0x00, // Next IFD offset = 0
    ]
}

/// Inject a minimal APP1 EXIF segment containing only `Orientation` into a JPEG stream.
/// Inserts right after APP0 (JFIF) if APP0 is the first marker, otherwise right after SOI (`FF D8`).
pub fn inject_jpeg_minimal_orientation(jpeg: &[u8], orientation: u16) -> Vec<u8> {
    if jpeg.len() < 4 || jpeg[0] != 0xFF || jpeg[1] != 0xD8 || !(2..=8).contains(&orientation) {
        return jpeg.to_vec();
    }

    let tiff = build_minimal_tiff_orientation(orientation);
    // APP1 payload = "Exif\0\0" (6) + TIFF (26) = 32 bytes; marker length includes 2-byte length = 34 (0x0022)
    let mut app1 = Vec::with_capacity(36);
    app1.extend_from_slice(&[0xFF, 0xE1, 0x00, 0x22]);
    app1.extend_from_slice(b"Exif\0\0");
    app1.extend_from_slice(&tiff);

    let mut insert_pos = 2;
    if jpeg.len() >= 6 && jpeg[2] == 0xFF && jpeg[3] == 0xE0 {
        let app0_len = u16::from_be_bytes([jpeg[4], jpeg[5]]) as usize;
        if app0_len >= 2 && 4 + app0_len <= jpeg.len() {
            insert_pos = 4 + app0_len;
        }
    }

    let mut out = Vec::with_capacity(jpeg.len() + app1.len());
    out.extend_from_slice(&jpeg[..insert_pos]);
    out.extend_from_slice(&app1);
    out.extend_from_slice(&jpeg[insert_pos..]);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_minimal_tiff_orientation() {
        for orient in 1..=8 {
            let tiff = build_minimal_tiff_orientation(orient);
            assert_eq!(parse_exif_orientation_from_tiff_or_exif(&tiff), Some(orient));
        }
    }
}
