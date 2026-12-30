# Pith — macOS 离线无损图片批量压缩工具技术规格书 (SPEC)

> **版本**：v1.0.0  
> **目标平台**：macOS 26+ (Apple Silicon 原生，SwiftUI + AppKit Liquid Glass + Rust 静态链接引擎)  
> **核心定位**：开源、极简、纯离线、兼顾「智能视觉无损（TinyPNG 级高压缩）」与「像素级严格无损」且 Display P3 色彩安全的原生图片瘦身工具。

---

## 1. 项目定位与核心原则

1. **真·macOS 原生质感 + Rust 高性能引擎**
   - 拒绝 Electron / Tauri WebView，采用 **SwiftUI + AppKit 原生壳** 搭配 **单一 Rust 压缩引擎二进制 (`pith`)**。
   - 目标安装包体积 `< 15 MB`，秒开、低内存占用、支持窗口拖放与 Dock 图标直接拖入压缩。
2. **默认严格无损 + Display P3 色彩安全**
   - 默认绝不降低像素画质、绝不丢失透明通道、绝不偏色。
   - 默认必须保留 **ICC 色彩配置文件**（如 macOS 截图与设计图常用的 Display P3）。
   - 若剥离 EXIF，必须先**无损应用 EXIF Orientation 旋转**（或在无法无损变换时保留 Orientation），杜绝竖拍照片横置。
3. **绝不损坏原图 & 绝不制造隐藏磁盘杀手（原子安全替换与空间透明红线）**
   - 默认提供安全透明的保存方式选择（同目录生成 `_min` 副本 / 另存到指定文件夹 / 覆盖原图）。
   - 覆盖模式下始终先写入同目录临时文件 → 校验输出有效性及文件体积 → **仅当 `new_size < original_size` 时才执行替换**（否则删除临时文件并标记 `skipped`）。
   - **空间透明红线**：**严禁默认向 `~/Library/Application Support` 等用户不可见的隐藏系统目录偷偷写入原图备份**。覆盖前默认将原文件移入 macOS 系统废纸篓（透明可见且记录路径支持 `Cmd+Z` 恢复），或由用户**显式指定可见备份文件夹**（以 `pith-backup-` 前缀命名，可随时查看占用并仅清理备份文件），或显式选择不保留备份。
4. **纯离线、零联网**
   - 无遥测、无账号、无任何网络请求；同时提供功能完备的独立 `pith` CLI。

---

## 2. 仓库与架构设计

```text
Pith/
├── SPEC.md
├── Cargo.toml                # Rust Workspace 根配置
├── crates/
│   ├── pith-core/            # 核心无损压缩引擎、格式嗅探、元数据安全处理、原子替换、并行调度
│   └── pith-cli/             # 独立 CLI 二进制 & App 内置 `--worker-json` 常驻流式引擎
├── macos/
│   └── PithApp/              # SwiftUI + AppKit 原生客户端（SwiftPM / Xcode 工程）
└── scripts/
    └── build-app.sh          # 一键编译 Rust release 二进制、构建原生 App、嵌入 Helpers/pith 并 ad-hoc 签名
```

### 2.1 `pith --worker-json` 进程间通信协议 (NDJSON)

`PithApp` 启动内置的 `Contents/Helpers/pith --worker-json` 子进程，通过 `stdin` / `stdout` 按行传输 UTF-8 JSON（NDJSON）：

#### 输入指令 (`stdin`)

1. **`enqueue`**：提交待压缩的文件或目录路径列表及当前压缩配置
   ```json
   {
     "cmd": "enqueue",
     "batch_id": "batch-1",
     "paths": ["/path/to/a.png", "/path/to/folder"],
     "options": {
       "quality_mode": "smart",
       "preset": "standard",
       "keep_metadata": false,
       "strip_icc": false,
       "backup_mode": "trash",
       "backup_dir": null,
       "output_dir": null,
       "output_suffix": "_min"
     }
   }
   ```
   - `quality_mode`: `"smart"`（智能视觉无损） | `"lossless"`（像素级严格无损）
   - `preset`: `"fast"` | `"standard"` | `"max"`
   - `backup_mode`: `"none"` | `"trash"` | `"backup_dir"`（`backup_dir` 仅在用户显式指定可见文件夹时传入；选 `"trash"` 时移入系统废纸篓并返回废纸篓路径）

2. **`cancel`**：取消指定任务、批次或当前全部待处理任务
   ```json
   { "cmd": "cancel", "id": "item-42" }
   ```
   ```json
   { "cmd": "cancel" }
   ```

3. **`shutdown`**：优雅退出常驻进程
   ```json
   { "cmd": "shutdown" }
   ```

#### 输出事件 (`stdout`)

- **`queued`**：扫描发现有效图片文件并入队
  ```json
  {
    "event": "queued",
    "id": "item-1",
    "batch_id": "batch-1",
    "path": "/path/to/a.png",
    "format": "png",
    "original_size": 245760
  }
  ```
- **`started`**：工作线程开始处理该文件
  ```json
  {
    "event": "started",
    "id": "item-1",
    "path": "/path/to/a.png"
  }
  ```
- **`progress`**：阶段性进度（适用于大文件或多步优化）
  ```json
  {
    "event": "progress",
    "id": "item-1",
    "path": "/path/to/a.png",
    "progress": 0.5
  }
  ```
- **`completed`**：单文件处理完成
  ```json
  {
    "event": "completed",
    "id": "item-1",
    "path": "/path/to/a.png",
    "output_path": "/path/to/a.png",
    "format": "png",
    "status": "optimized",
    "original_size": 245760,
    "new_size": 168420,
    "saved_bytes": 77340,
    "saved_percent": 31.47,
    "duration_ms": 84,
    "backup_path": "/Users/.../Backups/item-1_a.png"
  }
  ```
  - `status`: `"optimized"` | `"skipped"` | `"cancelled"`
- **`failed`**：处理失败（原图保证完好无损）
  ```json
  {
    "event": "failed",
    "id": "item-1",
    "path": "/path/to/corrupt.png",
    "error": "Invalid PNG signature or corrupted IDAT stream"
  }
  ```
- **`batch_completed`**：批次内所有文件处理结束
  ```json
  {
    "event": "batch_completed",
    "batch_id": "batch-1"
  }
  ```

---

## 3. 格式支持与严格无损优化策略（Phase 1 MVP）

通过文件魔数（Magic Bytes）与结构嗅探识别真实格式（不盲信扩展名，同时扫描目录时先按常见图片扩展名快速过滤再校验魔数）：

| 格式 | 严格无损优化策略 | 元数据与色彩安全处理 |
| :--- | :--- | :--- |
| **PNG / APNG** | 基于 `oxipng`：无损滤波器搜索、位深/颜色类型/调色板无损缩减、`libdeflater` 高速压缩（`max` 档启用 `zopfli` 极限迭代）；对 APNG 自动保留动画帧控制块 | 默认剥离 `eXIf`、`tEXt`、`zTXt`、`iTXt`、`tIME` 等冗余块；**默认保留 `iCCP`、`sRGB`、`gAMA`、`cHRM`、`cICP`、`pHYs`**（若存在有效 `eXIf` Orientation != 1，先或保留方向一致性） |
| **JPEG** | 基于 `libjpeg-turbo` (`turbojpeg`) **纯无损 DCT 变换 (`tjTransform`)**：**绝不解码/重量化像素**；重排优化 Huffman 熵编码表，`standard`/`max` 对比 Baseline 与 Progressive 熵编码取体积更小者 | 若剥离 EXIF 且原图含 EXIF Orientation (2~8)：优先执行无损块级正交旋转/翻转（当尺寸满足 MCU 对齐或可完美无损变换时）并清除 EXIF，若尺寸非 MCU 倍数导致边缘无法完美无损翻转则安全保留最小 Orientation EXIF 标签；**完整提取并写回 ` APP2 ICC_PROFILE` 分片** |
| **WebP** | 解析 RIFF/WEBP 容器（VP8L / VP8 / VP8X / ANIM）：对**无损 WebP (`VP8L` / 含无损帧)** 使用 `libwebp` 无损编码器按档位 (`fast`/`standard`/`max` 对应 method & quality=100, lossless=1, exact=1) 重新无损压缩（`exact=1` 保证全透明区域 RGB 像素也 100% 一致）；对**有损 WebP (`VP8`)** 绝不重编码图像帧，仅在默认剥离元数据时无损移除 `EXIF`/`XMP` RIFF chunk | **默认保留 `ICCP` chunk**；若包含非 1 的 EXIF Orientation 且无法无损旋转有损流，安全保留 Orientation；`exact=1` 确保 RGBA 逐字节哈希一致 |
| **SVG** | 严格无损 XML AST/流式清理：移除 XML 注释、DOCTYPE/编辑器处理指令、编辑器命名空间元数据（`<metadata>`、Inkscape/Sodipodi/Illustrator/Sketch 私有属性与元素）、多余空白与数值冗余尾零，**绝不删改有效 `<style>`、`id`（被引用时）、`viewBox` 或改变渲染树语义** | 保持 UTF-8 有效 XML/SVG 输出，渲染视觉一致 |

### 压缩档位 (`Preset`)

| 档位 | PNG (`oxipng`) | JPEG (`libjpeg-turbo`) | WebP (`libwebp` lossless) | SVG |
| :--- | :--- | :--- | :--- | :--- |
| `fast` | Level 1 + 常用滤波 | 优化 Huffman (Baseline) | `lossless=1, method=2, q=75, exact=1` | 标准安全清理 |
| `standard`（默认） | Level 3 + 全面滤波 | 对比 Optimized Baseline 与 Progressive 取最小 | `lossless=1, method=4, q=90, exact=1` | 标准安全清理 |
| `max` | Level 6 + Zopfli | 对比 Optimized Baseline 与 Progressive 取最小 | `lossless=1, method=6, q=100, exact=1` | 深度空白与路径数值无损紧凑化 |

---

## 4. 文件安全与原子替换规范

1. **只读与权限预检**：若原地替换模式下目标文件不可写（如 `0444` 只读），直接拒绝覆盖并返回明确的只读权限错误，不破坏原文件。
2. **同目录临时文件**：在目标文件所在目录创建唯一临时文件 `.pith-tmp-<pid>-<rand>` 写入结果，确保位于同一文件系统挂载点以支持原子 `rename`。
3. **严格体积收益门槛**：
   - 若 `new_size >= original_size`：立即清理临时文件，返回 `status: "skipped"`，原文件 `mtime`/inode/内容保持 100% 不变。
4. **备份与原子替换**（当 `new_size < original_size` 且非 `--dry-run`）：
   - 复制原文件 POSIX 权限（`mode`）到临时文件；
   - 若启用备份（GUI 默认开启）：
     - `backup_dir` 模式：先将原文件硬链接或复制到备份目录，校验成功后 `rename(tmp, target)` 原子覆盖目标路径；
     - `trash` 模式：先将原文件克隆/备份至废纸篓（macOS `NSFileManager.trashItem` / `trash`），同时确保在替换完成前目标路径不会出现空窗丢失，或先硬链接/复制原文件再移入废纸篓并原子 `rename(tmp, target)`。
   - **另存模式 (`--output <dir>`)**：计算相对路径写入输出目录，原目录文件不作任何修改（即便 `new_size >= original_size` 也可直接复制原文件或跳过覆盖，并在报告中标记 `skipped`）。

---

## 5. CLI 接口规范 (`pith`)

```text
Usage: pith [OPTIONS] [PATHS]...

Arguments:
  [PATHS]...  待压缩的图片文件或文件夹路径（支持递归扫描）

Options:
  -p, --preset <PRESET>      压缩强度档位: fast | standard | max [default: standard]
      --keep-metadata        保留全部 EXIF / XMP / IPTC / 注释元数据
      --strip-icc            剥离 ICC 色彩配置文件（默认 false，即默认保留 ICC）
  -n, --dry-run              仅模拟压缩与计算可节省体积，不修改任何磁盘文件
  -o, --output <DIR>         另存输出到指定目录（保持相对目录结构，不修改原文件）
  -j, --jobs <N>             并行线程数（默认 max(1, CPU核心数 - 1)）
      --trash                原地替换前将原文件移入系统废纸篓
      --json                 以结构化 JSON 输出最终汇总与单文件结果
      --worker-json          启动 App 专用 NDJSON 常驻流式工作进程模式
  -h, --help                 显示帮助信息
  -V, --version              显示版本信息
```

### 目录扫描规则
- 默认跳过隐藏目录与隐藏文件（名称以 `.` 开头，除非用户在命令行显式传入该路径本身）。
- 追踪已访问的真实目录 `(dev, ino)` 防止符号链接循环死锁。
- 自动忽略非图片文件，不因目录中混有 `.DS_Store`、`.md`、`.txt` 而报错。

---

## 6. macOS 原生客户端规范 (`PithApp`)

1. **主窗口交互**
   - **空态大拖放区**：居中简洁视觉引导，支持拖入单张/多张图片与文件夹，或点击选择文件（`Cmd+O`）。
   - **文件任务列表**：展示文件缩略图、文件名与格式标签、原体积 → 新体积、节省百分比高亮徽章、实时状态（排队中 / 压缩中进度指示 / 已优化 `-XX.X%` / 已是最优 / 已恢复 / 失败原因）。
   - **底部汇总工具栏**：显示「已处理 X/Y 个文件 · 共节省 XX MB (XX.X%)」，提供「停止」（运行中）、「重新压缩」、「清空列表」与快速档位指示。
2. **系统级入口**
   - 支持将图片/文件夹**直接拖放到 Dock 上的 Pith 图标**（`application(_:open:)`），自动唤醒窗口并立即入队压缩。
   - 完整原生菜单栏：`Cmd+O` 打开、`Cmd+Z` 撤销最近一次批次/文件压缩（恢复原图）、`Cmd+,` 打开设置、`Cmd+Backspace` 清空已完成列表。
3. **单条右键菜单（Context Menu）**
   - 「在访达中显示」(Reveal in Finder)
   - 「恢复原文件」(Restore Original，当该条目已被优化且存在备份时可用)
   - 「重新压缩」(Recompress)
   - 「从列表中移除」(Remove from List)
4. **原生设置面板 (`Cmd+,`)**
   - 压缩强度：快速 (`Fast`) / 标准 (`Standard`，默认) / 极限 (`Max`)
   - 元数据与色彩：
     - 剥离 EXIF、GPS 与编辑器元数据（默认开启）
     - 保留 ICC 色彩配置文件（Display P3 安全，默认开启）
   - 文件安全：
     - 覆盖前保留撤销备份 / 同时移入废纸篓开关

---

## 7. 自动化测试与验收标准（Phase 1）

1. **测试集覆盖 (`fixtures`)**：
   - 含透明通道的 RGBA PNG（含全透明背景下的非零 RGB 像素）
   - 含 Display P3 ICC Profile 的 PNG 与 JPEG
   - 含 EXIF Orientation（如 Orientation = 6 顺时针 90°）及冗余 EXIF 隐私字段的 JPEG
   - 无损 WebP（VP8L，含透明通道）与有损 WebP（VP8 + EXIF + ICCP）
   - 含编辑器注释、`<metadata>` 与冗余空白的 SVG
   - 已压缩至极限的小图（验证 `new_size >= original_size` 时严格 `skipped` 且文件未改动）
   - 损坏图片文件（验证优雅返回 `failed` 且不崩溃、不残留临时文件）
   - 只读权限文件（`0444`，验证安全拒绝覆盖且原文件完好）
2. **无损与色彩断言**：
   - PNG 与无损 WebP 压缩前后解码出的 RGBA 像素缓冲区 SHA-256 **100% 一致**。
   - Display P3 ICC Profile 压缩后依然完整存在且字节一致。
   - JPEG 确认通过无损 DCT/Huffman 路径优化，像素解码 PSNR / 块变换符合无损特性，且未发生二次有损量化。
3. **打包与体积验收**：
   - `scripts/build-app.sh` 一键构建 `dist/Pith.app`（含 `Contents/MacOS/PithApp` 与 `Contents/Helpers/pith` 并完成 ad-hoc `codesign`）。
   - `Pith.app` 总磁盘体积 `< 15 MB`，`otool -L` 检查无外部 Homebrew 动态库硬依赖（或已全静态链接），可双击直接启动并通过 `--worker-json` 端到端实测。
