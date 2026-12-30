//! Safe, strictly lossless SVG XML optimization using `quick-xml`.
//!
//! Cleans editor comments, `<metadata>`, Inkscape/Sodipodi/Sketch/Illustrator private elements and
//! attributes, redundant `<!DOCTYPE>`, and insignificant whitespace while keeping visual rendering
//! and `<text>`/`<style>`/`xml:space="preserve"` content intact.

use std::borrow::Cow;
use std::io::Cursor;

use quick_xml::events::attributes::Attribute;
use quick_xml::events::{BytesEnd, BytesStart, BytesText, Event};
use quick_xml::name::QName;
use quick_xml::{Reader, Writer};

use crate::{OptimizeOptions, PithError, Preset};

const EDITOR_NS_PREFIXES: &[&str] = &[
    "inkscape:",
    "sodipodi:",
    "sketch:",
    "illustrator:",
    "i:",
    "pgf:",
];

const EDITOR_XMLNS_ATTRS: &[&str] = &[
    "xmlns:inkscape",
    "xmlns:sodipodi",
    "xmlns:sketch",
    "xmlns:illustrator",
    "xmlns:i",
    "xmlns:pgf",
];

/// Fast header check to determine whether UTF-8 bytes look like an `<svg>` document.
pub fn is_svg(bytes: &[u8]) -> bool {
    let slice = if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) {
        &bytes[3..]
    } else {
        bytes
    };
    let head_len = slice.len().min(65536);
    let Ok(text) = std::str::from_utf8(&slice[..head_len]) else {
        return false;
    };
    let mut s = text.trim_start();
    loop {
        if let Some(rest) = s.strip_prefix("<?") {
            let Some(end) = rest.find("?>") else {
                return false;
            };
            s = rest[end + 2..].trim_start();
        } else if let Some(rest) = s.strip_prefix("<!--") {
            let Some(end) = rest.find("-->") else {
                return false;
            };
            s = rest[end + 3..].trim_start();
        } else if s.len() >= 9 && s[..9].eq_ignore_ascii_case("<!doctype") {
            let bytes_s = s.as_bytes();
            let mut idx = 9;
            let mut bracket_depth = 0usize;
            while idx < bytes_s.len() {
                match bytes_s[idx] {
                    b'[' => bracket_depth += 1,
                    b']' => bracket_depth = bracket_depth.saturating_sub(1),
                    b'>' if bracket_depth == 0 => {
                        idx += 1;
                        break;
                    }
                    _ => {}
                }
                idx += 1;
            }
            if idx >= bytes_s.len() {
                return false;
            }
            s = s[idx..].trim_start();
        } else {
            break;
        }
    }

    if let Some(after) = s.strip_prefix("<svg") {
        after.is_empty()
            || after.starts_with(|c: char| c.is_ascii_whitespace() || c == '>' || c == '/')
    } else {
        false
    }
}

pub fn optimize_svg(data: &[u8], options: &OptimizeOptions) -> Result<Vec<u8>, PithError> {
    let body = if data.starts_with(&[0xEF, 0xBB, 0xBF]) {
        &data[3..]
    } else {
        data
    };
    let xml_str = std::str::from_utf8(body)
        .map_err(|e| PithError::InvalidFormat(format!("SVG is not valid UTF-8: {e}")))?;

    if !is_svg(data) {
        return Err(PithError::InvalidFormat(
            "XML document root is not <svg>".into(),
        ));
    }

    let mut reader = Reader::from_str(xml_str);
    reader.config_mut().check_end_names = true;

    let mut writer = Writer::new(Cursor::new(Vec::with_capacity(body.len())));

    let strip_meta = !options.keep_metadata;
    let compact_attrs = matches!(options.preset, Preset::Standard | Preset::Max);
    let deep_compact = options.preset == Preset::Max;

    let mut skip_depth: usize = 0;
    let mut preserve_ws_stack: Vec<bool> = Vec::new();
    let mut open_tags_stack: Vec<String> = Vec::new();
    let mut saw_root_svg = false;

    loop {
        let event = reader
            .read_event()
            .map_err(|e| PithError::Codec(format!("Malformed SVG XML: {e}")))?;

        match event {
            Event::Eof => break,

            Event::Decl(decl) => {
                if options.keep_metadata {
                    writer
                        .write_event(Event::Decl(decl))
                        .map_err(|e| PithError::Codec(e.to_string()))?;
                }
            }

            Event::DocType(dt) => {
                // Only preserve DOCTYPE if it declares custom internal entities (`[...]`),
                // otherwise it's redundant bloat on SVG 1.1/2.0.
                if options.keep_metadata || dt.as_ref().contains('[') {
                    writer
                        .write_event(Event::DocType(dt))
                        .map_err(|e| PithError::Codec(e.to_string()))?;
                }
            }

            Event::Comment(c) => {
                if skip_depth == 0 && !strip_meta {
                    writer
                        .write_event(Event::Comment(c))
                        .map_err(|e| PithError::Codec(e.to_string()))?;
                }
            }

            Event::PI(pi) => {
                if skip_depth == 0 && !strip_meta {
                    writer
                        .write_event(Event::PI(pi))
                        .map_err(|e| PithError::Codec(e.to_string()))?;
                }
            }

            Event::Start(elem) => {
                let raw_name = elem.name().as_ref().to_string();
                open_tags_stack.push(raw_name.clone());

                if !saw_root_svg {
                    if raw_name == "svg" || raw_name.ends_with(":svg") {
                        saw_root_svg = true;
                    } else {
                        return Err(PithError::InvalidFormat(
                            "Root XML element is not <svg>".into(),
                        ));
                    }
                }

                if skip_depth > 0 {
                    skip_depth += 1;
                    continue;
                }

                if strip_meta && should_strip_element(&raw_name) {
                    skip_depth = 1;
                    continue;
                }

                let parent_preserve = preserve_ws_stack.last().copied().unwrap_or(false);
                let this_preserve =
                    parent_preserve || element_preserves_whitespace(&raw_name, &elem);
                preserve_ws_stack.push(this_preserve);

                let cleaned = clean_start_tag(&elem, strip_meta, compact_attrs, deep_compact)?;
                writer
                    .write_event(Event::Start(cleaned))
                    .map_err(|e| PithError::Codec(e.to_string()))?;
            }

            Event::Empty(elem) => {
                let raw_name = elem.name().as_ref().to_string();
                if !saw_root_svg {
                    if raw_name == "svg" || raw_name.ends_with(":svg") {
                        saw_root_svg = true;
                    } else {
                        return Err(PithError::InvalidFormat(
                            "Root XML element is not <svg>".into(),
                        ));
                    }
                }

                if skip_depth > 0 || (strip_meta && should_strip_element(&raw_name)) {
                    continue;
                }

                let cleaned = clean_start_tag(&elem, strip_meta, compact_attrs, deep_compact)?;
                writer
                    .write_event(Event::Empty(cleaned))
                    .map_err(|e| PithError::Codec(e.to_string()))?;
            }

            Event::End(end) => {
                let expected = open_tags_stack.pop();
                if expected.as_deref() != Some(end.name().as_ref()) {
                    return Err(PithError::Codec("Mismatched closing tag in SVG".into()));
                }

                if skip_depth > 0 {
                    skip_depth -= 1;
                    continue;
                }

                preserve_ws_stack.pop();
                writer
                    .write_event(Event::End(BytesEnd::new(end.name().as_ref().to_string())))
                    .map_err(|e| PithError::Codec(e.to_string()))?;
            }

            Event::Text(text) => {
                if skip_depth > 0 {
                    continue;
                }
                let preserve_ws = preserve_ws_stack.last().copied().unwrap_or(false);
                if preserve_ws {
                    writer
                        .write_event(Event::Text(text))
                        .map_err(|e| PithError::Codec(e.to_string()))?;
                } else {
                    let s = text.as_ref();
                    if !s.trim().is_empty() {
                        let collapsed = collapse_ascii_ws(s.trim());
                        writer
                            .write_event(Event::Text(BytesText::from_escaped(collapsed)))
                            .map_err(|e| PithError::Codec(e.to_string()))?;
                    }
                }
            }

            Event::CData(cdata) => {
                if skip_depth == 0 {
                    writer
                        .write_event(Event::CData(cdata))
                        .map_err(|e| PithError::Codec(e.to_string()))?;
                }
            }

            Event::GeneralRef(gr) => {
                if skip_depth == 0 {
                    writer
                        .write_event(Event::GeneralRef(gr))
                        .map_err(|e| PithError::Codec(e.to_string()))?;
                }
            }
        }
    }

    if !saw_root_svg || !open_tags_stack.is_empty() {
        return Err(PithError::Codec(
            "Incomplete or truncated SVG XML document".into(),
        ));
    }

    let out = writer.into_inner().into_inner();
    validate_xml(&out)?;
    Ok(out)
}

fn should_strip_element(name: &str) -> bool {
    if name == "metadata" || name.ends_with(":metadata") {
        return true;
    }
    EDITOR_NS_PREFIXES.iter().any(|p| name.starts_with(p))
}

fn element_preserves_whitespace(name: &str, elem: &BytesStart<'_>) -> bool {
    let local = name.rsplit_once(':').map_or(name, |(_, l)| l);
    if matches!(
        local,
        "text"
            | "tspan"
            | "textPath"
            | "style"
            | "script"
            | "pre"
            | "title"
            | "desc"
            | "foreignObject"
    ) {
        return true;
    }
    for attr in elem.attributes().flatten() {
        if attr.key.as_ref() == "xml:space" && attr.value.as_ref() == "preserve" {
            return true;
        }
    }
    false
}

fn clean_start_tag(
    elem: &BytesStart<'_>,
    strip_meta: bool,
    compact_attrs: bool,
    deep_compact: bool,
) -> Result<BytesStart<'static>, PithError> {
    let mut out = BytesStart::new(elem.name().as_ref().to_string());

    for attr_res in elem.attributes() {
        let attr = attr_res.map_err(|e| PithError::Codec(format!("Invalid SVG attribute: {e}")))?;
        let key = attr.key.as_ref();
        let val = attr.value.as_ref();

        if strip_meta {
            if EDITOR_NS_PREFIXES.iter().any(|p| key.starts_with(p)) {
                continue;
            }
            if EDITOR_XMLNS_ATTRS.contains(&key) {
                continue;
            }
            if key == "xml:space" && val == "default" {
                continue;
            }
            if key == "data-name" {
                continue;
            }
        }

        let cleaned_val = if compact_attrs {
            compact_attribute_value(key, val, deep_compact)
        } else {
            val.to_string()
        };

        out.push_attribute(Attribute {
            key: QName(key),
            value: Cow::Borrowed(&cleaned_val),
        });
    }

    Ok(out)
}

fn compact_attribute_value(key: &str, val: &str, deep_compact: bool) -> String {
    match key {
        "viewBox" | "points" | "enable-background" => collapse_ascii_ws(val.trim()),
        "style" => compact_inline_style(val),
        "d" if deep_compact => compact_svg_path_ws(val),
        "d" | "transform" => collapse_ascii_ws(val.trim()),
        _ => val.to_string(),
    }
}

fn collapse_ascii_ws(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut prev_ws = false;
    for ch in s.chars() {
        if ch.is_ascii_whitespace() {
            if !prev_ws {
                out.push(' ');
                prev_ws = true;
            }
        } else {
            out.push(ch);
            prev_ws = false;
        }
    }
    out
}

fn compact_inline_style(s: &str) -> String {
    let parts: Vec<String> = s
        .split(';')
        .filter_map(|decl| {
            let trimmed = decl.trim();
            if trimmed.is_empty() {
                return None;
            }
            if let Some((k, v)) = trimmed.split_once(':') {
                Some(format!("{}:{}", k.trim(), collapse_ascii_ws(v.trim())))
            } else {
                Some(trimmed.to_string())
            }
        })
        .collect();
    parts.join(";")
}

/// Remove spaces around SVG path command letters (`M 10 20 L 30 40` -> `M10 20L30 40`) and commas.
fn compact_svg_path_ws(d: &str) -> String {
    let collapsed = collapse_ascii_ws(d.trim());
    let bytes = collapsed.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
    for i in 0..bytes.len() {
        let b = bytes[i];
        if b == b' ' {
            let prev = out.last().copied();
            let next = bytes.get(i + 1).copied();
            let drop_space = matches!(prev, Some(c) if c.is_ascii_alphabetic() || c == b',')
                || matches!(next, Some(c) if c.is_ascii_alphabetic() || c == b',' || c == b'-');
            if !drop_space {
                out.push(b' ');
            }
        } else {
            out.push(b);
        }
    }
    String::from_utf8(out).unwrap_or(collapsed)
}

fn validate_xml(xml_bytes: &[u8]) -> Result<(), PithError> {
    let xml_str = std::str::from_utf8(xml_bytes)
        .map_err(|e| PithError::Codec(format!("Generated SVG is invalid UTF-8: {e}")))?;
    let mut reader = Reader::from_str(xml_str);
    reader.config_mut().check_end_names = true;
    loop {
        match reader.read_event() {
            Ok(Event::Eof) => return Ok(()),
            Ok(_) => {}
            Err(e) => {
                return Err(PithError::Codec(format!(
                    "Post-optimization SVG XML validation failed: {e}"
                )));
            }
        }
    }
}
