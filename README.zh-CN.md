<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>极简、纯离线、Display P3 色彩安全的 macOS 原生批量图片压缩工具</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">English</a> · <strong>简体中文</strong> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>
</div>

**Pith** 是一款面向 macOS 的极简、纯离线、色彩安全的原生批量图片压缩工具，采用 **SwiftUI + AppKit 原生 Liquid Glass 界面 + 单一静态链接 Rust 高性能压缩引擎** 构建。完整 `.app` 包体仅 **`~3.7 MB`**，运行时零外部动态库依赖、零联网、零遥测。

---

## 界面预览

<p align="center">
  <img src="docs/assets/screenshot-grid.png" width="100%" alt="Pith 高清缩略图网格工作台" />
  <br />
  <sub><strong>硬件加速 Retina 缩略图网格视图</strong> — PNG · JPEG · WebP · SVG 批量压缩与实时节省比例徽章</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare.png" width="100%" alt="Pith 全画幅分割线画质对比视图" />
  <br />
  <sub><strong>全画幅「压缩前 / 压缩后」分割线画质对比</strong> — 支持 1× / 2× / 4× 像素级放大平移与 Display P3 广色域无偏色校验</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate.png" width="100%" alt="毫秒级压缩前体积预估面板" />
      <br />
      <sub><strong>&lt; 2 ms 压缩前体积区间预估</strong>与透明保存策略选择</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace.png" width="100%" alt="紧凑队列列表视图" />
      <br />
      <sub><strong>紧凑队列列表视图</strong> — 支持直接将结果行拖出至访达 / 飞书 / Figma</sub>
    </td>
  </tr>
</table>

---

## 核心特性

- **双模压缩引擎（智能视觉无损 + 像素级严格无损）**
  - **视觉无损 (`smart`)**：对标并超越 TinyPNG 的纯离线感知压缩——PNG 采用 `libimgquant` v3 OKLab 调色板量化 + `oxipng` / `Zopfli` 双阶段编码（常见截图与设计海报体积缩减 `65%~85%`）；JPEG 采用渐进式感知编码；WebP 采用 Sharp-YUV 高保真色彩编码。
  - **严格无损 (`lossless`)**：100% 像素级不变——PNG 保持解码 RGBA 像素 SHA-256 哈希 100% 一致（并针对 Display P3 真彩图防止有损索引化丢色）；JPEG 基于 `libjpeg-turbo` v3 `tj3Transform` 仅做纯无损 Huffman / Progressive 熵优化与无损 DCT 方向旋转，绝不重解码或二次量化；无损 WebP 以 `VP8L exact=1` 重压；SVG 安全清理冗余注释、编辑器元数据与空白且不改变渲染语义。
  - **Display P3 广色域安全**：默认完整保留所有格式内嵌的 ICC 色彩配置文件，Mac 高分屏截图与设计稿零偏色。
- **毫秒级压缩前体积预估**
  - 拖入确认面板通过跳过完整像素解码的文件头结构解析（PNG `IHDR`/`PLTE` + `84×84` 边缘复杂度微缩采样、JPEG `64` 字节 `DQT` 量化表质量反推、WebP RIFF 块头与 SVG 冗余字节扫描），在 `< 2 ms` 内实时预测输出体积区间与节省比例，切换档位即时重算。
- **全画幅「压缩前 / 压缩后」拖动分割线画质对比**
  - 双击任意任务/历史项或点击「对比」，即可进入类 Pixelcut 全画幅左右分割线实时对比视图，支持 `1× / 2× / 4×` 像素级放大与拖拽平移检查细节；即使在「覆盖原图」模式下，也会在当前会话临时区自动保留对比快照（退出即清理）。
- **真·macOS 原生交互工作流**
  - 支持窗口拖放、**直接将图片或文件夹拖放到 Dock 栏图标压缩**、`⌘V` 直接粘贴剪贴板截图压缩、`⌘C` 复制结果图片、以及直接将列表行或缩略图卡片**拖出到访达 / 飞书 / Figma**。
  - 支持 **列表视图** 与进程内 `ImageIO` 硬件加速的 **高清 Retina 缩略图网格视图** 一键切换，内置历史记录检索与失效文件检测清理。
  - **全球 8 语种原生本地化**：内置 **简体中文、繁體中文、English、日本語、한국어、Deutsch、Français、Español** 完整支持——默认自动跟随 macOS 系统语言，同时支持在「设置 → 通用」中免重启即时切换界面与字节单位格式。
- **绝不损坏原图 & 拒绝隐藏磁盘黑洞**
  - 支持「同目录生成 `_min` 副本」、「另存到指定文件夹」与「覆盖原图」三种透明保存模式；
  - 所有写入严格遵循：同目录临时文件 → `fsync` → 校验 `new_size < original_size`（无正收益则丢弃临时文件并标记 `skipped`，原图分毫不改）→ 原子 `rename`；
  - **零隐藏目录吞空间**：绝不向 `~/Library/Application Support` 偷偷写入隐藏备份；覆盖原图时默认移入 macOS 系统废纸篓（支持 `⌘Z` 撤销还原），或由用户显式指定可见备份目录并支持一键清理。

---

## 支持格式与优化策略

通过文件魔数（Magic Bytes）与容器结构嗅探真实格式，不盲信文件扩展名：

| 格式 | 智能视觉无损 (`smart`) | 像素级严格无损 (`lossless`) | 色彩与元数据安全 |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | `libimgquant` v3 OKLab 调色板量化 + `oxipng` / `Zopfli` 双阶段编码 | `oxipng` 滤波器搜索、无损位深/调色板缩减、`libdeflater` / `Zopfli`（自动保留 APNG 动画帧） | 默认保留 `iCCP`、`sRGB`、`gAMA`、`cHRM`、`cICP`、`pHYs`；剥离冗余 `eXIf` 与文本块 |
| **JPEG** | 渐进式感知编码与优化色度/Huffman 表 | `libjpeg-turbo` `tj3Transform` 纯无损 DCT 与 Baseline/Progressive 择优（绝不重解码量化像素） | 完整保留 `APP2 ICC_PROFILE`；剥离 EXIF 前优先执行无损块级 EXIF Orientation 正交旋转 |
| **WebP** | Sharp-YUV 高保真色彩感知编码与容器重压 | `libwebp` `VP8L exact=1` 无损重压（连全透明像素 RGB 值也 100% 一致）；有损 `VP8` 仅做无损元数据剥离 | 默认保留 `ICCP` 块；无法无损旋转有损流时安全保留非 1 的 EXIF Orientation |
| **SVG** | XML 结构与路径数值紧凑化 | 无损清理 XML 注释、`<metadata>` 及 Inkscape/Illustrator/Sketch 编辑器私有属性 | 完整保护有效 `<style>`、被引用 `id`、`viewBox` 与渲染树语义 |

---

## 从源码构建与运行

### 环境依赖

- **macOS 26+**（Apple Silicon，Xcode / Swift 6.2 工具链）
- **Rust 工具链**（Rust 2024 Edition / `cargo`）
- **编译期静态链接库**（仅在编译构建时静态打包进 `pith` 二进制，最终产物 `.app` 运行时零 Homebrew 动态库依赖）：
  ```bash
  brew install jpeg-turbo webp
  ```

### 一键构建与安装

```bash
# 日常增量编译（Apple Silicon arm64）并自动部署至 /Applications/Pith.app
make build

# 运行全量像素级无损断言与 CLI / Worker 集成测试（复用系统 DerivedData 缓存，源码目录零污染）
make test

# 仅构建到 ./dist/Pith.app 而不写入 /Applications
make build-only

# 长期封版停工时按需一键回收系统 DerivedData 缓存（日常开发无需执行）
make clean-derived
```

---

## 命令行工具 (`pith`)

`Pith.app/Contents/Helpers/pith`（或编译产物 `target/release/pith`）可作为独立的多线程高性能 CLI 使用：

```bash
# 智能视觉无损模式（TinyPNG 级高压缩率），在同目录生成 _min 副本
pith --smart --suffix _min ./screenshots ./poster.png

# 像素级严格无损模式（默认）原地压缩，并将原图安全移入系统废纸篓
pith --mode lossless --trash ./assets

# 仅空跑测算精确可节省字节数（不修改任何磁盘文件）
pith --smart --dry-run ./assets

# 极限档（启用 Zopfli）输出到指定目录并打印结构化 JSON 报告
pith --preset max --output ./dist-assets --json ./assets
```

### CLI 参数一览

| 参数 | 说明 |
| :--- | :--- |
| `-m, --mode <MODE>` | 质量模式：`lossless`（默认，像素级严格无损）或 `smart`（智能视觉无损） |
| `--smart` | `--mode smart` 的快捷开关 |
| `-p, --preset <PRESET>` | 压缩强度档位：`fast`、`standard`（默认）或 `max`（启用 Zopfli 极限压缩） |
| `-o, --output <DIR>` | 另存输出到指定目录（保持相对目录层级，不修改原文件） |
| `--suffix <SUFFIX>` | 在原文件同目录生成带后缀的副本（如 `--suffix _min` → `photo_min.png`） |
| `--trash` | 原地原子替换前将原文件移入 macOS 系统废纸篓 |
| `--backup-dir <DIR>` | 原地原子替换前将原文件备份到指定目录 |
| `--keep-metadata` | 保留全部 EXIF、XMP、IPTC 与编辑器注释元数据 |
| `--strip-icc` | 剥离内嵌 ICC 色彩配置文件（默认关闭，以保护 Display P3 色彩） |
| `-n, --dry-run` | 仅模拟压缩并报告可节省空间，不修改任何磁盘文件 |
| `-j, --jobs <N>` | 并行工作线程数（默认：`逻辑 CPU 核心数 - 1`） |
| `--json` | 以结构化 JSON 输出汇总统计与逐文件处理结果 |

---

## 仓库目录与架构文档

```text
Pith/
├── Makefile           # 统一构建、测试与系统 DerivedData 缓存管理入口
├── crates/
│   ├── pith-core/     # 格式魔数嗅探、双模编解码、ICC/EXIF 安全处理、原子替换、Rayon 并行池
│   └── pith-cli/      # 独立 `pith` CLI 与客户端常驻 `--worker-json` NDJSON 流式引擎
├── macos/
│   └── PithApp/       # SwiftUI + AppKit 原生 macOS 客户端
├── scripts/
│   └── build-app.sh   # 一键静态编译、生成图标、ad-hoc 签名与动态库零外部依赖审计
├── SPEC.md            # 技术架构与 NDJSON 进程间通信协议规格书
└── docs/              # 竞品交互研究、格式边界笔记与 README 截图素材
```

详细技术架构与进程间通信协议请参阅 [SPEC.md](SPEC.md)，竞品交互与图像格式边界研究请参阅 [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md)。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
