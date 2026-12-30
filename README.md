# Pith (v1.0.0)

**Pith** 是一款面向 macOS 的极简、纯离线、色彩安全的原生批量图片压缩工具，采用 **SwiftUI + AppKit 原生 Liquid Glass 界面 + 单一静态链接 Rust 高性能压缩引擎** 构建（完整 `.app` 包体仅 `~3.7 MB`，零外部动态库依赖、零联网、零遥测）。

## 核心特性

- **双模压缩引擎（智能视觉无损 + 像素级严格无损）**
  - **视觉无损 (`smart`)**：对标并超越 TinyPNG 的纯离线感知压缩——PNG 采用 `libimgquant` v3 OKLab 调色板量化 + `oxipng` / `Zopfli` 双阶段编码（常见截图/设计海报体积缩减 `65%~85%`）；JPEG 采用渐进式感知编码；WebP 采用 Sharp-YUV 高保真色彩编码。
  - **严格无损 (`lossless`)**：100% 像素级不变——PNG 保持解码 RGBA 像素哈希 100% 一致（并针对 Display P3 真彩图防止索引化丢色）；JPEG 基于 `libjpeg-turbo` v3 `tj3Transform` 仅做纯无损 Huffman / Progressive 与无损 DCT 方向旋转，绝不重解码量化；无损 WebP 以 `VP8L exact=1` 重压；SVG 安全清理冗余注释、编辑器元数据与空白。
  - **Display P3 广色域安全**：默认完整保留所有格式内嵌的 ICC 色彩配置文件，Mac 截图与设计稿零偏色。
- **毫秒级压缩前体积预估**
  - 拖入确认面板通过跳过像素主体的文件头结构解析（PNG `IHDR`/`PLTE` + `84×84` 边缘复杂度微缩采样、JPEG `64` 字节 `DQT` 量化表质量反推、WebP RIFF 块头与 SVG 冗余字节扫描），在 `< 2 ms` 内实时预测输出体积区间与节省比例，切换档位即时重算。
- **全画幅「压缩前 / 压缩后」拖动分割线画质对比**
  - 双击任意任务/历史项或点击「对比」，即可进入类 Pixelcut 全画幅左右分割线实时对比视图，支持 `1× / 2× / 4×` 像素级放大与拖拽平移检查细节；即使在「覆盖原图」模式下，也会在当前会话临时区自动保留对比快照（退出即清理）。
- **真·macOS 原生交互工作流**
  - 支持窗口拖放、**Dock 图标直接拖入压缩**、`⌘V` 直接粘贴剪贴板截图压缩、`⌘C` 复制结果图片、以及直接将列表行或缩略图卡片**拖出到访达 / 飞书 / Figma**。
  - 支持 **列表视图** 与进程内 `ImageIO` 硬件加速的 **高清 Retina 缩略图网格视图** 一键切换，内置历史记录检索与失效文件检测清理。
- **绝不损坏原图 & 拒绝隐藏磁盘黑洞**
  - 支持「同目录生成 `_min` 副本」、「另存到指定文件夹」与「覆盖原图」三种保存模式；
  - 所有写入遵循同目录临时文件 + `fsync` + 严格校验 `new_size < original_size` + 原子 `rename`；
  - **零隐藏目录吞空间**：绝不向 `~/Library/Application Support` 偷偷写入备份文件；覆盖原图时默认移入系统废纸篓（支持 `⌘Z` 撤销还原），或由用户显式指定可见备份目录并支持一键清理。

## 构建与运行

```bash
# 运行全量像素无损断言与 CLI / Worker 集成测试（--release 复用正式版编译缓存，速度更快且免去双份依赖占用）
cargo test --release --workspace

# 一键构建 Rust 静态引擎、SwiftUI 原生客户端，签名并自动安装至 /Applications/Pith.app（若仅需构建到 dist/ 可加 --no-install）
./scripts/build-app.sh

# 启动 Pith.app
open /Applications/Pith.app
```

## CLI 用法 (`pith`)

`Pith.app/Contents/Helpers/pith`（或 `target/release/pith`）可作为独立高性能命令行工具使用：

```bash
# 智能视觉无损模式（TinyPNG 级高压缩率）生成 _min 副本
pith --smart --suffix _min ./screenshots ./poster.png

# 严格无损模式（默认）原地压缩，原图移入系统废纸篓
pith --mode lossless --trash ./assets

# 仅空跑测算精确可节省字节数（不修改任何文件）
pith --smart --dry-run ./assets

# 极限档（启用 Zopfli）并输出到指定目录 + JSON 报告
pith --preset max --output ./dist-assets --json ./assets
```

详细架构与通信协议见 [SPEC.md](SPEC.md)，竞品交互与格式研究见 [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md)。

## License

[MIT](LICENSE)
