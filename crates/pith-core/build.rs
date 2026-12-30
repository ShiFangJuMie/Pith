use std::env;
use std::path::PathBuf;
use std::process::Command;

fn find_prefix(env_var: &str, brew_formula: &str, required_archive: &str) -> PathBuf {
    if let Ok(dir) = env::var(env_var) {
        let p = PathBuf::from(dir);
        if p.join("lib").join(required_archive).exists() {
            return p;
        }
        if p.join(required_archive).exists()
            && let Some(parent) = p.parent()
        {
            return parent.to_path_buf();
        }
    }

    let candidates = [
        format!("/opt/homebrew/opt/{brew_formula}"),
        format!("/usr/local/opt/{brew_formula}"),
    ];
    for c in &candidates {
        let p = PathBuf::from(c);
        if p.join("lib").join(required_archive).exists() {
            return p;
        }
    }

    if let Ok(output) = Command::new("brew").args(["--prefix", brew_formula]).output()
        && output.status.success()
    {
        let prefix = String::from_utf8_lossy(&output.stdout).trim().to_string();
        let p = PathBuf::from(prefix);
        if p.join("lib").join(required_archive).exists() {
            return p;
        }
    }

    panic!(
        "Could not locate static library `{required_archive}` for `{brew_formula}`. \
         Install `{brew_formula}` via Homebrew or set `{env_var}`."
    );
}

fn main() {
    println!("cargo:rerun-if-env-changed=JPEG_TURBO_DIR");
    println!("cargo:rerun-if-env-changed=WEBP_DIR");
    println!("cargo:rerun-if-changed=csrc/macos_trash.m");
    println!("cargo:rerun-if-changed=csrc/webp_bridge.c");

    let jpeg_prefix = find_prefix("JPEG_TURBO_DIR", "jpeg-turbo", "libturbojpeg.a");
    let webp_prefix = find_prefix("WEBP_DIR", "webp", "libwebp.a");

    let jpeg_lib_dir = jpeg_prefix.join("lib");
    let webp_lib_dir = webp_prefix.join("lib");
    let webp_inc_dir = webp_prefix.join("include");

    cc::Build::new()
        .file("csrc/webp_bridge.c")
        .include(&webp_inc_dir)
        .opt_level(3)
        .compile("pith_webp_bridge");

    println!("cargo:rustc-link-search=native={}", jpeg_lib_dir.display());
    println!("cargo:rustc-link-lib=static=turbojpeg");

    println!("cargo:rustc-link-search=native={}", webp_lib_dir.display());
    println!("cargo:rustc-link-lib=static=webpmux");
    println!("cargo:rustc-link-lib=static=webpdemux");
    println!("cargo:rustc-link-lib=static=webp");
    if webp_lib_dir.join("libsharpyuv.a").exists() {
        println!("cargo:rustc-link-lib=static=sharpyuv");
    }

    let target_os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os == "macos" {
        cc::Build::new()
            .file("csrc/macos_trash.m")
            .flag("-fobjc-arc")
            .compile("pith_macos_trash");
        println!("cargo:rustc-link-lib=framework=Foundation");
    }
}
