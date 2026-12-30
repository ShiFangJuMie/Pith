//! End-to-end integration tests for `pith` CLI flags (`--dry-run`, `--output`, `--json`)
//! and persistent `--worker-json` streaming IPC protocol (`enqueue`, `restore`, `cancel`, `shutdown`).

use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::process::{Command, Stdio};

fn pith_bin() -> String {
    std::env::var("CARGO_BIN_EXE_pith").unwrap_or_else(|_| env!("CARGO_BIN_EXE_pith").to_string())
}

fn sample_bloated_svg() -> Vec<u8> {
    let mut s = String::from(
        r#"<?xml version="1.0" encoding="UTF-8"?>
<!-- Heavy comment header -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="  0   0   100   100  ">
  <metadata>"#,
    );
    s.push_str(&"X".repeat(4096));
    s.push_str(
        r##"</metadata>
  <rect x="10" y="10" width="80" height="80" fill="#007aff"/>
</svg>"##,
    );
    s.into_bytes()
}

#[test]
fn cli_dry_run_output_dir_and_json_report() {
    let tmp = tempfile::tempdir().unwrap();
    let src_dir = tmp.path().join("src");
    let out_dir = tmp.path().join("out");
    fs::create_dir_all(src_dir.join("icons")).unwrap();

    let svg_path = src_dir.join("icons").join("logo.svg");
    let orig_bytes = sample_bloated_svg();
    fs::write(&svg_path, &orig_bytes).unwrap();

    // 1. `--dry-run --json` does not modify source file
    let dry = Command::new(pith_bin())
        .args(["--dry-run", "--json", src_dir.to_str().unwrap()])
        .output()
        .expect("run pith --dry-run");
    assert!(dry.status.success());
    assert_eq!(fs::read(&svg_path).unwrap(), orig_bytes);

    let dry_json: serde_json::Value = serde_json::from_slice(&dry.stdout).unwrap();
    assert_eq!(dry_json["dry_run"], true);
    assert_eq!(dry_json["optimized_files"], 1);
    assert!(dry_json["total_saved_bytes"].as_u64().unwrap() > 4000);

    // 2. `--output <out_dir> --json` preserves relative path `icons/logo.svg` without touching `src_dir`
    let saved = Command::new(pith_bin())
        .args([
            "--output",
            out_dir.to_str().unwrap(),
            "--json",
            src_dir.to_str().unwrap(),
        ])
        .output()
        .expect("run pith --output");
    assert!(saved.status.success());
    assert_eq!(fs::read(&svg_path).unwrap(), orig_bytes);

    let exported = out_dir.join("icons").join("logo.svg");
    assert!(exported.exists());
    assert!(fs::metadata(&exported).unwrap().len() < orig_bytes.len() as u64);

    // 3. `--suffix _min` creates sibling `logo_min.svg` while keeping `logo.svg` 100% untouched
    let suffixed = Command::new(pith_bin())
        .args(["--suffix", "_min", "--json", svg_path.to_str().unwrap()])
        .output()
        .expect("run pith --suffix _min");
    assert!(suffixed.status.success());
    assert_eq!(fs::read(&svg_path).unwrap(), orig_bytes);

    let min_copy = src_dir.join("icons").join("logo_min.svg");
    assert!(min_copy.exists());
    assert!(fs::metadata(&min_copy).unwrap().len() < orig_bytes.len() as u64);
}

#[test]
fn worker_json_streaming_enqueue_restore_and_shutdown() {
    let tmp = tempfile::tempdir().unwrap();
    let backup_dir = tmp.path().join("backups");
    let svg_path = tmp.path().join("banner.svg");
    let orig_bytes = sample_bloated_svg();
    fs::write(&svg_path, &orig_bytes).unwrap();

    let mut child = Command::new(pith_bin())
        .arg("--worker-json")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .expect("spawn pith --worker-json");

    let mut stdin = child.stdin.take().unwrap();
    let mut reader = BufReader::new(child.stdout.take().unwrap());

    // First line must be `ready`
    let mut line = String::new();
    reader.read_line(&mut line).unwrap();
    let ready: serde_json::Value = serde_json::from_str(&line).unwrap();
    assert_eq!(ready["event"], "ready");

    // Send `enqueue` with `backup_dir`
    let enqueue = serde_json::json!({
        "cmd": "enqueue",
        "batch_id": "b-1",
        "paths": [svg_path],
        "options": {
            "preset": "standard",
            "keep_metadata": false,
            "strip_icc": false,
            "backup_mode": "backup_dir",
            "backup_dir": backup_dir,
        }
    });
    writeln!(stdin, "{enqueue}").unwrap();
    stdin.flush().unwrap();

    let mut saw_queued = false;
    let mut saw_started = false;
    let mut backup_path_str = None;
    let mut item_id = None;

    loop {
        line.clear();
        assert!(reader.read_line(&mut line).unwrap() > 0);
        let ev: serde_json::Value = serde_json::from_str(&line).unwrap();
        match ev["event"].as_str().unwrap() {
            "queued" => {
                saw_queued = true;
                item_id = ev["id"].as_str().map(str::to_owned);
            }
            "started" => saw_started = true,
            "progress" => {}
            "completed" => {
                assert_eq!(ev["status"], "optimized");
                backup_path_str = ev["backup_path"].as_str().map(str::to_owned);
            }
            "batch_completed" => {
                assert_eq!(ev["batch_id"], "b-1");
                assert_eq!(ev["optimized"], 1);
                break;
            }
            other => panic!("Unexpected worker event: {other} ({ev})"),
        }
    }

    assert!(saw_queued && saw_started);
    assert!(fs::metadata(&svg_path).unwrap().len() < orig_bytes.len() as u64);

    // Send `restore` command to undo back to original bytes
    let restore_cmd = serde_json::json!({
        "cmd": "restore",
        "id": item_id.unwrap(),
        "backup_path": backup_path_str.unwrap(),
        "target_path": svg_path,
    });
    writeln!(stdin, "{restore_cmd}").unwrap();
    stdin.flush().unwrap();

    line.clear();
    reader.read_line(&mut line).unwrap();
    let restored: serde_json::Value = serde_json::from_str(&line).unwrap();
    assert_eq!(restored["event"], "restored");
    assert_eq!(restored["ok"], true);
    assert_eq!(fs::read(&svg_path).unwrap(), orig_bytes);

    // Send `shutdown`
    writeln!(stdin, r#"{{"cmd":"shutdown"}}"#).unwrap();
    stdin.flush().unwrap();

    let status = child.wait().unwrap();
    assert!(status.success());
}
