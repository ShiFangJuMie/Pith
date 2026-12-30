<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>Minimalist, 100% offline, Display P3 color-safe native batch image optimizer for macOS</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>
</div>

**Pith** is a minimalist, 100% offline, color-safe native batch image optimizer for macOS. Built with a **SwiftUI + AppKit Liquid Glass interface** paired with a **single statically linked Rust compression engine**, the entire `.app` bundle weighs only **`~3.7 MB`** with zero external dynamic library dependencies, zero network access, and zero telemetry.

---

## Screenshots

<p align="center">
  <img src="docs/assets/screenshot-grid-en.png" width="100%" alt="Pith Retina Grid Workspace" />
  <br />
  <sub><strong>Hardware-Accelerated Retina Grid View</strong> — Batch optimization across PNG, JPEG, WebP, and SVG with instant savings badges</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare-en.png" width="100%" alt="Pith Split-Slider Before/After Quality Inspector" />
  <br />
  <sub><strong>Full-Canvas Before / After Split-Slider Inspector</strong> — 1× / 2× / 4× pixel zoom &amp; drag-to-pan with Display P3 color preservation</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate-en.png" width="100%" alt="Sub-2ms Pre-Compression Size Estimation" />
      <br />
      <sub><strong>&lt; 2 ms Pre-Compression Size Estimation</strong> &amp; transparent save modes</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace-en.png" width="100%" alt="Compact Batch Queue List View" />
      <br />
      <sub><strong>Compact Queue List View</strong> — Drag rows directly out to Finder, Lark, or Figma</sub>
    </td>
  </tr>
</table>

---

## Key Features

- **Dual-Mode Compression Engine (Smart Perceptual + Bit-Exact Lossless)**
  - **Smart Perceptual (`smart`)**: Offline perceptual compression matching and surpassing TinyPNG — PNG uses `libimgquant` v3 OKLab palette quantization + `oxipng` / `Zopfli` two-stage encoding (`65%–85%` size reduction on typical screenshots and posters); JPEG uses progressive perceptual encoding; WebP uses Sharp-YUV high-fidelity chroma encoding.
  - **Bit-Exact Lossless (`lossless`)**: 100% pixel-identical output — PNG preserves exact decoded RGBA SHA-256 hashes (and guards Display P3 truecolor assets against lossy palette indexing); JPEG uses `libjpeg-turbo` v3 `tj3Transform` for pure lossless Huffman / Progressive entropy optimization and lossless DCT orientation transforms without ever decoding or requantizing pixels; lossless WebP recompresses with `VP8L exact=1`; SVG safely strips comments, editor metadata, and redundant whitespace without altering rendering semantics.
  - **Display P3 Wide-Gamut Safety**: Embedded ICC color profiles are preserved across all formats by default — zero color shift on Mac Retina screenshots and design assets.
- **Sub-2ms Pre-Compression Size Estimation**
  - The drop confirmation sheet inspects file headers without decoding full pixel buffers (PNG `IHDR`/`PLTE` + `84×84` edge-complexity micro-sampling, JPEG `64`-byte `DQT` quantization table quality inference, WebP RIFF chunk headers, and SVG redundant byte scanning), predicting output size ranges and savings in `< 2 ms` and recalculating instantly when switching presets.
- **Full-Canvas Split-Slider Before / After Inspector**
  - Double-click any task/history item or click **Compare** to open a Pixelcut-style interactive split-slider view with `1× / 2× / 4×` pixel-level zoom and drag-to-pan inspection. Even in **Overwrite Original** mode, Pith retains an ephemeral session snapshot for side-by-side comparison and cleans it up automatically on exit.
- **True macOS-Native Workflow**
  - Drag and drop onto the window, **drop files or folders directly onto the Dock icon**, press `⌘V` to paste and optimize clipboard screenshots, press `⌘C` to copy optimized results, or **drag rows and thumbnail cards directly out to Finder, Lark/Feishu, or Figma**.
  - Switch effortlessly between **List View** and in-process `ImageIO` hardware-accelerated **Retina Grid View**, complete with history search and missing-file cleanup.
  - **8-Language Native Localization**: Built-in support for **English, 简体中文, 繁體中文, 日本語, 한국어, Deutsch, Français, and Español** — automatically follows your macOS system language with instant, zero-restart language switching in **Settings → General**.
- **Atomic File Safety & Zero Hidden Disk Black Holes**
  - Three transparent saving modes: **Sibling `_min` Copy**, **Save to Folder**, and **Overwrite Original**.
  - Every write follows a strict atomic pipeline: same-directory temporary file → `fsync` → verify `new_size < original_size` (otherwise discard and mark `skipped` untouched) → atomic `rename`.
  - **No hidden storage bloat**: Pith never silently dumps hidden backups into `~/Library/Application Support`. Overwrite mode moves originals to the **macOS System Trash** by default (supporting `⌘Z` undo/restore) or to an explicit user-chosen visible backup directory with one-click cleanup.

---

## Supported Formats & Strategy

Formats are detected via magic bytes and container structure rather than trusting file extensions alone:

| Format | Smart Mode (`smart`) | Lossless Mode (`lossless`) | Color & Metadata Safety |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | `libimgquant` v3 OKLab palette quantization + `oxipng` / `Zopfli` | `oxipng` filter search, lossless bit-depth/palette reduction, `libdeflater` / `Zopfli` (preserves APNG animation frames) | Preserves `iCCP`, `sRGB`, `gAMA`, `cHRM`, `cICP`, `pHYs` by default; strips redundant `eXIf` / text chunks |
| **JPEG** | Progressive perceptual re-encoding with optimized chroma/Huffman tables | `libjpeg-turbo` `tj3Transform` pure lossless DCT & Baseline/Progressive Huffman competition (zero pixel requantization) | Preserves `APP2 ICC_PROFILE`; applies lossless orthogonal EXIF Orientation transforms before stripping EXIF |
| **WebP** | Sharp-YUV perceptual encoding / optimized container recompression | `libwebp` `VP8L exact=1` lossless recompression (preserves transparent RGB values); metadata-only strip on lossy `VP8` streams | Preserves `ICCP` chunk; retains non-1 EXIF Orientation when stream cannot be losslessly rotated |
| **SVG** | Structural XML & path number compaction | Lossless XML AST/stream cleanup of comments, `<metadata>`, and Inkscape/Illustrator/Sketch private attributes | Preserves `<style>`, referenced `id`s, `viewBox`, and exact rendering semantics |

---

## Build & Run from Source

### Prerequisites

- **macOS 26+** (Apple Silicon, Xcode / Swift 6.2 toolchain)
- **Rust toolchain** (Rust 2024 edition / `cargo`)
- Static C codecs used **at compile time only** (statically linked into `pith` so the built `.app` has zero runtime Homebrew dependencies):
  ```bash
  brew install jpeg-turbo webp
  ```

### Build & Install

```bash
# Incremental Apple Silicon (arm64) Release build + auto-install to /Applications/Pith.app
make build

# Run full bit-exact lossless & NDJSON worker integration tests (uses external DerivedData cache)
make test

# Build into ./dist/Pith.app without modifying /Applications
make build-only

# Optional cold-archive cleanup of external Xcode DerivedData caches (not needed during active dev)
make clean-derived
```

---

## Standalone CLI (`pith`)

`Pith.app/Contents/Helpers/pith` (or `target/release/pith`) works as a standalone, multi-threaded command-line optimizer:

```bash
# Smart perceptual mode (TinyPNG-grade compression), saving sibling `_min` copies
pith --smart --suffix _min ./screenshots ./poster.png

# Strictly lossless mode (default), replacing in place while moving originals to macOS Trash
pith --mode lossless --trash ./assets

# Dry run to calculate exact potential byte savings without modifying any files
pith --smart --dry-run ./assets

# Maximum compression effort (enables Zopfli) to a target directory with structured JSON output
pith --preset max --output ./dist-assets --json ./assets
```

### CLI Options

| Flag | Description |
| :--- | :--- |
| `-m, --mode <MODE>` | Quality mode: `lossless` (default, bit-exact) or `smart` (perceptual) |
| `--smart` | Shorthand for `--mode smart` |
| `-p, --preset <PRESET>` | Compression effort: `fast`, `standard` (default), or `max` (enables Zopfli) |
| `-o, --output <DIR>` | Write optimized files to `<DIR>` preserving relative directory structure |
| `--suffix <SUFFIX>` | Write sibling copies with filename suffix (e.g. `--suffix _min` → `photo_min.png`) |
| `--trash` | Move original files to macOS Trash before atomic in-place replacement |
| `--backup-dir <DIR>` | Back up original files to `<DIR>` before atomic in-place replacement |
| `--keep-metadata` | Keep all EXIF, XMP, IPTC, and editor comment metadata |
| `--strip-icc` | Strip embedded ICC color profiles (off by default to protect Display P3) |
| `-n, --dry-run` | Simulate optimization and report savings without touching disk files |
| `-j, --jobs <N>` | Number of parallel worker threads (default: logical CPUs − 1) |
| `--json` | Print final summary and per-file outcomes as structured JSON |

---

## Project Layout & Architecture

```text
Pith/
├── Makefile           # Unified build, test, and DerivedData cache management entrypoints
├── crates/
│   ├── pith-core/     # Format sniffing, lossless/perceptual codecs, ICC/EXIF safety, atomic I/O, Rayon pool
│   └── pith-cli/      # Standalone `pith` CLI & persistent `--worker-json` NDJSON streaming engine
├── macos/
│   └── PithApp/       # Native SwiftUI + AppKit macOS client
├── scripts/
│   └── build-app.sh   # End-to-end static build, icon generation, ad-hoc signing & dynamic library audit
├── SPEC.md            # Technical architecture & NDJSON IPC specification
└── docs/              # UX research, format edge-case notes & README visual assets
```

For full technical details and the NDJSON IPC protocol, see [SPEC.md](SPEC.md) and [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md).

## License

Released under the [MIT License](LICENSE).
