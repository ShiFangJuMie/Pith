# Pith 竞品交互（HCI / UI / UX）深度调研与产品盲区分析报告

> **调研范围**：覆盖 macOS 与跨平台主流开源及商业图像压缩工具（ImageOptim / ImageAlpha、Clop、Zipic、CompressX、Squash 3、Optimage、Caesium、Curtail、Google Squoosh）  
> **目的**：从真实用户工作流出发，审视 Pith 当前的人机交互模型、格式生态盲区、压缩率心理预期落差以及 macOS 系统级深水区细节，指导下一步迭代。

---

## 一、 先行说明：刚完成的 Pith v0.1.1 体验紧急修复已就绪

在展开竞品研究前，`dist/Pith.app`（体积 `2.5 MB`）已完成编译并通过常驻流式测试：
1. **修复了实时反馈断流 Bug**：改用 POSIX `Darwin.read` 直接读取引擎管道，消除 Foundation `read(upToCount: 65536)` 缓冲阻塞，毫秒级推送排队、进度与完成结果。
2. **修复了 Dock 拖放多开空窗问题**：由 `WindowGroup` 改为单实例 `Window("Pith", id: "main")`。
3. **新增保存方式选择与安全默认**：支持**「保留原图生成 `_min` 副本（默认安全推荐）」**、**「另存到指定文件夹」**、**「覆盖原图（自动备份）」**三种模式，拖入时明确确认（可勾选记住选择）。
4. **新增顶部「处理完成」结果卡片 + 行内显式操作 + 跨重启持久化历史记录**（保存在 `~/Library/Application Support/Pith/history.json`，随时显示原体积 → 新体积、节省字节/百分比，以及一键「恢复原图 / 在访达中查看」）。

---

## 二、 标杆软件人机交互（HCI）与 UI/UX 范式拆解

纵观过去十年图片压缩工具的演进，可以把主流软件分为**四代交互范式**：

| 代表软件 | 属性 | 核心交互模型 | 值得借鉴的亮点 | 暴露的痛点 / 教训 |
| :--- | :--- | :--- | :--- | :--- |
| **ImageOptim** + **ImageAlpha** | 开源 (macOS) | 拖入列表 → 静默原地覆盖（原图进废纸篓） | 零配置心智负担；多编码器竞速择优 | **① 黑盒焦虑**：无预览对比、无持久历史；**② 职责割裂**：严格无损与视觉无损拆成两个 App，用户拖已压过的 JPG 只省 3% 会误以为工具失效 |
| **Clop** (`FuzzyIdeas/Clop`) | 开源+商业 (macOS) | **「Copy large, paste small」**：剪贴板拦截 + 悬浮缩略图 + 拖放区 | **① 剪贴板闭环**（截图后直接粘贴即瘦身）；**② 直接拖出（Drag-Out）**到聊天/网页；**③ 修饰键分流**（按住 `Cmd` 拖入触发强力压缩） | 功能膨胀（视频/PDF/裁剪/自动化管线堆叠后设置项极度复杂，新手门槛升高） |
| **Zipic** / **CompressX** | 商业原生 (macOS SwiftUI) | 极简主列表 + **点击行弹出 Before/After 分屏滑块预览** + 菜单栏/Finder/Raycast 多入口 | **① 眼见为实的信任感**：放大 200% 滑块对比原图与压缩图；**② 目标体积模式**（如指定压到 `< 500 KB`）；**③ 内联档位切换**不打断操作 | 免费版受限或绑定商业授权；默认偏有损策略若不提示容易改写设计源稿 |
| **Squash 3** / **Caesium** vs **Curtail** / **Squoosh** | 商业 / 开源跨平台 | 重工作台（Caesium/Squash 侧边栏参数矩阵） vs 双模极简开关（Curtail / Squoosh） | **Squoosh 的同步缩放平移分屏对比**是画质验证黄金标准；**Curtail 的「无损 ↔ 有损」单一顶层开关**最符合直觉 | Caesium 式的多滑块参数面板会导致普通用户陷入「参数选择瘫痪（Paralysis by Analysis）」 |

### 核心 HCI 洞察：用户真正需要的不是「文件处理器」，而是「安心感 + 最短流转路径」

1. **前馈确定性（Feed-forward Certainty）优于事后补救**：
   - 用户在把图片松手拖进窗口的**前一秒**，界面就必须清晰传达：**「松手后原图会不会被改掉？新文件去哪？」**
   - 相比每次弹窗打断（拖 10 次点 10 次确认），更符合 macOS 直觉的做法是：**顶部常驻醒目的三段式「输出目的地切换栏」（`[生成 _min 副本]` / `[另存目录]` / `[覆盖原图]`），默认停在最安全的「生成 `_min` 副本」实现拖入即刻起跑；仅当用户首次切换到「覆盖原图」时做一次安全告知**。
2. **「拖入 → 压完 → 直接拖出/复制」的流转闭环（The Last-Mile Loop）**：
   - 绝大多数用户压缩图片的**下一秒动作**不是「去 Finder 里欣赏文件大小」，而是**「发到飞书/微信/Slack、传到网页表单、贴进 Markdown/Notion/GitHub PR」**。
   - 如果压完还要点「在访达中显示」→ 切到 Finder 窗口 → 再拖进浏览器，链路就断了。**支持 `Cmd+V` 直接粘贴剪贴板图片进 Pith，压完后直接按 `Cmd+C` 复制或按住列表行直接往外拖（Drag-Out）进目标软件**，体验会从 60 分跃升到 95 分。
3. **眼见为实的「信任锚点」（Visual Proof）**：
   - 即使我们承诺「100% 严格无损 + Display P3 不偏色」，用户在心理上依然会有顾虑（被微信或劣质网页工具压糊、压偏色过太多次）。
   - 在列表选中任意一行按 **空格键（`Space` 原生 QuickLook）** 或点击打开**「原图 vs 压缩后」1:1 / 200% 像素滑块对比视图**，让用户亲眼看到边缘锐度与 P3 广色域色彩分毫不差，是最强的心智锚点。

---

## 三、 当前 Pith 存在的五大盲区深度盘点

### 盲区 1：格式生态盲区（macOS 用户的真实日常远不止 PNG/JPG/WebP/SVG）

| 缺失格式 | 在 macOS 上的真实高频场景 | 纯无损 / 安全处理可行性与策略建议 | 优先级 |
| :--- | :--- | :--- | :--- |
| **HEIC / HEIF** (`.heic`) | **最高频盲区**：iPhone AirDrop 到 Mac 的照片、手机实况静态帧几乎全是 HEIC。现在拖进包含手机照片的文件夹会被静默忽略！ | ① **隐私无损瘦身**：调用原生 `ImageIO` 或容器层剥离 EXIF GPS/设备序列号而不重编 HEVC 帧；② **兼容性导出（刚需）**：提供显式可选「导出为高画质 JPEG / WebP 副本」（解决大量网站后台拒收 `.heic` 的痛点）。 | **P0** |
| **GIF（含动图）** (`.gif`) | GitHub PR 录屏动图、产品文档演示、IM 表情包，动辄 5–30 MB。 | **严格像素无损优化**：通过帧间差异边界裁剪（Frame Bounding-Box Cropping）+ 跨帧透明去重 + LZW 重编码（类似 `gifsicle -O3`），100% 不改画面即可缩减 15%–45%；可选调色板优化可缩减 60%+。 | **P0** |
| **TIFF** (`.tif`, `.tiff`) | macOS `NSImage` 剪贴板底层格式、扫描件、摄影/印刷/设计交付稿，常以未压缩或 PackBits 存储，单张 30–100 MB。 | **纯无损压缩金矿**：将未压缩 / PackBits TIFF 重新无损封装为 **Deflate (ZIP) + 水平差分预测器**（保留 8/16-bit 色深与全部 ICC Profile），**100% 数学无损即可暴降 40%–80% 体积**！ | **P1** |
| **AVIF** (`.avif`) | 新一代前端与电商静态资源标准。 | 支持输入识别、元数据安全清理，并作为可选「现代 Web 导出格式」（将 PNG/JPEG 另存为无损/视觉无损 AVIF 或 WebP 副本）。 | **P1** |
| **PDF / ICNS / ICO** | 扫描版 PDF / PPT 导出 PDF 体积爆炸（macOS 预览自带「减少文件大小」会把图片暴力压糊）；开发者应用图标资源。 | PDF 可仅提取内嵌 PNG/JPEG 位图流执行无损优化后写回对象流，不动矢量文字与排版（对标 Clop / Zipic 高阶痛点）。 | **P2** |

---

### 盲区 2：「严格无损」与用户「体积骤降预期」之间的心理落差盲区（最危险的产品盲区！）

- **客观技术规律**：
  - 未优化的 PNG 截图、TIFF、设计导出 SVG，**严格数学无损**往往能取得 **30%–85%** 的惊人降幅；
  - **但对于已经过相机机身、Figma、社交软件或网页编码过的 JPEG / 有损 WebP**，像素早已完成有损量化，严格无损（仅重排 Huffman 表 / 转 Progressive / 剥离 EXIF）在信息论极限上通常只能减少 **2%–12%**（甚至 `0%` 已达极限）。
- **用户体感风险**：
  - 当用户拖入一张 `2.4 MB` 的照片，看到 Pith 显示 `已优化：2.40 MB → 2.28 MB (-5.0%)`，而他以前用 TinyPNG / Zipic 看到的是 `2.40 MB → 480 KB (-80.0%)`，**如果不做任何解释与引导，用户会直接判定「Pith 算法不行」并卸载**。
- **既守住无损底线、又解决痛点的双轨方案**：
  1. **坚守「默认 100% 严格无损」绝不动摇**（这是 Pith 区别于所有暗中降画质工具的核心护城河）。
  2. **引入显式开关的「智能视觉无损（Perceptually Lossless）」第二档模式**：
     - PNG：接入 `imagequant`（`libimagequant`，即 `pngquant` 核心纯 Rust 库）高质量感知量化；
     - JPEG：接入感知质量重编码（如 Q82–Q88 + 色度保持 + Display P3 完整保留）或**「目标体积模式（如压缩至 `< 500 KB`）」**。
  3. **智能情境建议（Contextual Nudge）**：
     - 当一张图片在「严格无损」模式下缩减率 `< 5%` 时，不在后台偷偷降画质，而是在该行右侧给出一个温和的可点击提示：**`无损已达极限 (-3.1%) · [试试智能视觉无损 → 预计可省 ~70%]`**，点击后弹出 Before/After 分屏预览，用户亲眼确认画质满意后再保存副本！

---

### 盲区 3：macOS 文件系统级「原地覆盖」的隐藏元数据丢失盲区

在审查当前 `atomic.rs` 的 `rename(tmp, target)` 原子替换逻辑时，还存在一个深水区盲区：
- **现状**：新建临时文件 `.pith-tmp-*` 后 `rename` 覆盖原路径，只复制了 POSIX `mode` 权限位，产生了全新的 inode。
- **副作用**：
  1. 用户在 Finder 中给原图打的**颜色标签 / 自定义标签**（存储在扩展属性 `com.apple.metadata:_kMDItemUserTags` 与 `com.apple.FinderInfo` 中）会在覆盖后**全部消失**！
  2. 原图的**文件创建时间（Creation Date / `birthtime`）**会变成今天，导致在 Finder 或照片流按「创建时间」排序时顺序全乱！
- **修复路径**：在 macOS 原子替换前，通过 `copyfile(..., COPYFILE_XATTR | COPYFILE_ACL)`（或 `listxattr`/`getxattr`/`setxattr` 排除损坏校验类属性）迁移 Finder 标签与 ACL，并用 `setattrlist` 继承原文件的 `ATTR_CMN_CRTIME` 创建时间戳。

---

### 盲区 4：批量与高频桌面工作流的交互细节盲区

1. **剪贴板输入与输出缺失**：不支持 `Cmd+V` 直接把刚截的屏幕图片贴进来压缩，也不支持在压缩结果行一键「复制图片到剪贴板」直接去聊天框粘贴。
2. **结果行不支持直接向外拖拽（Drag-Out）**：目前只支持拖入（`onDrop`），不支持从完成列表直接把瘦身后的新文件拖出（`onDrag`）到浏览器上传框或飞书/微信窗口。
3. **缺少空格键预览与分屏对比**：不支持选中行按 `Space` 唤起预览或查看原图 vs 压缩后 100% 像素级对比。
4. **缺少菜单栏常驻小图标（Menu Bar Drop Icon）与 Finder 右键「快速操作」**：用户不想每次都先打开主窗口，很多时候只想把图往顶部菜单栏图标上一丢，或者在 Finder 里选中 10 张图右键点「用 Pith 无损压缩」。

---

## 四、 建议的演进路线优先级（供决策）

1. **立即可做的体验闭环升级（Phase 1.5 — 零架构负担，体验质变）**
   - **剪贴板 `Cmd+V` 粘贴压缩 + 行内一键「复制图片」+ 直接拖出（Drag-Out）到其他软件**；
   - **应用内原图 vs 压缩后分屏滑块对比预览（支持放大看像素与色彩）+ 空格键快速预览**；
   - **macOS 原地替换完整保留 Finder 颜色标签（`xattr`）与原始创建时间（`birthtime`）**；
   - **新增 GIF（含动图无损瘦身）与 TIFF（纯无损 Deflate 重封装）+ HEIC 隐私元数据无损清理/可选转码**。
2. **解决压缩率预期落差与系统集成（Phase 2）**
   - **显式可选的「智能视觉无损」模式（纯 Rust `imagequant` + 高画质感知 JPEG）与「指定目标大小（如 `< 500 KB`）」**，配合严格无损 `< 5%` 时的温和对比建议；
   - **顶部菜单栏（Menu Bar）拖放图标 + Finder 右键快捷服务（Services / Quick Action）**。

---

## 参考来源与项目索引
- **ImageOptim & ImageAlpha**：Kornel Lesiński, *ImageOptim Documentation — Lossless vs Lossy & Color Profiles* (`imageoptim.com`, `github.com/ImageOptim/ImageOptim`)
- **Clop**：The low-tech guys (`FuzzyIdeas/Clop`), *Clipboard & Floating Drop Zone Workflow ("Copy large, paste small, send fast")* (`lowtechguys.com/clop`, `github.com/FuzzyIdeas/Clop`)
- **Zipic**：*Native macOS Image Compression Workflow, Split Preview & Target Size Mode* (`zipic.app`)
- **CompressX**：*Offline Apple Silicon Media Optimization & Split-Slider QA* (`compressx.io`)
- **Squash 3 & Optimage**：Realmac Software (`realmacsoftware.com/squash`) & Optimage (`optimage.app`)
- **Caesium & Curtail**：Matteo Paonessa (`github.com/Lymphatus/caesium-image-compressor`) & Hugo Posnic (`github.com/Huluti/Curtail`)
- **Google Squoosh**：Google Chrome Labs, *Synchronized Zoom/Pan Split-Comparison UX* (`github.com/GoogleChromeLabs/squoosh`)
