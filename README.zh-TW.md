<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>極簡、純離線、Display P3 色彩安全的 macOS 原生批次圖片壓縮工具</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <strong>繁體中文</strong> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>
</div>

**Pith** 是一款專為 macOS 打造的極簡、純離線、色彩安全的原生批次圖片壓縮工具，採用 **SwiftUI + AppKit 原生 Liquid Glass 介面 + 單一靜態連結 Rust 高效能壓縮引擎** 構建。完整 `.app` 應用程式套件僅 **`~3.7 MB`**，執行期零外部動態函式庫相依、零連網、零遙測。

---

## 介面預覽

<p align="center">
  <img src="docs/assets/screenshot-grid.png" width="100%" alt="Pith 高解析度縮圖網格工作台" />
  <br />
  <sub><strong>硬體加速 Retina 縮圖檢視</strong> — PNG · JPEG · WebP · SVG 批次壓縮與即時節省比例徽章</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare.png" width="100%" alt="Pith 全畫幅分割線畫質對比檢視" />
  <br />
  <sub><strong>全畫幅「壓縮前 / 壓縮後」分割線畫質對比</strong> — 支援 1× / 2× / 4× 像素級放大平移與 Display P3 廣色域無色偏檢驗</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate.png" width="100%" alt="毫秒級壓縮前體積預估面板" />
      <br />
      <sub><strong>&lt; 2 ms 壓縮前體積區間預估</strong>與透明儲存策略選擇</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace.png" width="100%" alt="精簡佇列列表檢視" />
      <br />
      <sub><strong>精簡佇列列表檢視</strong> — 支援直接將結果列拖出至 Finder / Lark / Figma</sub>
    </td>
  </tr>
</table>

---

## 核心特性

- **雙模壓縮引擎（智慧視覺無損 + 像素級嚴格無損）**
  - **視覺無損 (`smart`)**：對標並超越 TinyPNG 的純離線感知壓縮——PNG 採用 `libimgquant` v3 OKLab 調色盤量化 + `oxipng` / `Zopfli` 雙階段編碼（常見螢幕截圖與設計海報體積縮減 `65%~85%`）；JPEG 採用漸進式感知編碼；WebP 採用 Sharp-YUV 高保真色彩編碼。
  - **嚴格無損 (`lossless`)**：100% 像素級不變——PNG 保持解碼 RGBA 像素 SHA-256 雜湊 100% 一致（並針對 Display P3 全彩圖防止有損索引化失真）；JPEG 基於 `libjpeg-turbo` v3 `tj3Transform` 僅執行純無損 Huffman / Progressive 熵最佳化與無損 DCT 方向旋轉，絕不重新解碼或二次量化；無損 WebP 以 `VP8L exact=1` 重壓；SVG 安全清理冗餘註解、編輯器中繼資料與空白且不改變算繪語意。
  - **Display P3 廣色域安全**：預設完整保留所有格式內嵌的 ICC 色彩描述檔，Mac Retina 截圖與設計稿零色偏。
- **毫秒級壓縮前體積預估**
  - 拖入確認面板透過跳過完整像素解碼的檔案標頭結構解析（PNG `IHDR`/`PLTE` + `84×84` 邊緣複雜度微縮取樣、JPEG `64` 位元組 `DQT` 量化表品質反推、WebP RIFF 區塊標頭與 SVG 冗餘位元組掃描），在 `< 2 ms` 內即時預測輸出體積區間與節省比例，切換強度即時重算。
- **全畫幅「壓縮前 / 壓縮後」拖動分割線畫質對比**
  - 雙擊任意任務/歷史項目或點擊「對比」，即可進入類 Pixelcut 全畫幅左右分割線即時對比檢視，支援 `1× / 2× / 4×` 像素級放大與拖曳平移檢查細節；即使在「覆蓋原圖」模式下，也會於目前工作階段暫存區自動保留對比快照（結束即自動清理）。
- **真·macOS 原生互動工作流**
  - 支援視窗拖放、**直接將圖片或檔案夾拖放到 Dock 圖示壓縮**、`⌘V` 直接貼上剪貼簿截圖壓縮、`⌘C` 拷貝結果圖片、以及直接將列表列或縮圖卡片**拖出至 Finder / 飛書 / Figma**。
  - 支援 **列表檢視** 與行程內 `ImageIO` 硬體加速的 **高解析度 Retina 縮圖檢視** 一鍵切換，內建歷史記錄檢索與失效檔案偵測清理。
  - **全球 8 語種原生本地化**：內建 **简体中文、繁體中文、English、日本語、한국어、Deutsch、Français、Español** 完整支援——預設自動跟隨 macOS 系統語言，同時支援在「設定 → 一般」中免重啟即時切換介面與位元組單位格式。
- **絕不損壞原圖 & 拒絕隱藏磁碟黑洞**
  - 支援「在相同檔案夾產生 `_min` 副本」、「另存到指定檔案夾」與「覆蓋原圖」三種透明儲存模式；
  - 所有寫入嚴格遵循：同目錄暫存檔 → `fsync` → 校驗 `new_size < original_size`（無正收益則捨棄暫存檔並標記 `skipped`，原圖分毫不改）→ 原子 `rename`；
  - **零隱藏目錄吞空間**：絕不向 `~/Library/Application Support` 偷偷寫入隱藏備份；覆蓋原圖時預設移到 macOS 系統垃圾桶（支援 `⌘Z` 還原），或由使用者明確指定可見備份檔案夾並支援一鍵清理。

---

## 支援格式與最佳化策略

透過檔案魔數（Magic Bytes）與容器結構嗅探真實格式，不盲信副檔名：

| 格式 | 智慧視覺無損 (`smart`) | 像素級嚴格無損 (`lossless`) | 色彩與中繼資料安全 |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | `libimgquant` v3 OKLab 調色盤量化 + `oxipng` / `Zopfli` 雙階段編碼 | `oxipng` 濾波器搜尋、無損位元深度/調色盤縮減、`libdeflater` / `Zopfli`（自動保留 APNG 動畫影格） | 預設保留 `iCCP`、`sRGB`、`gAMA`、`cHRM`、`cICP`、`pHYs`；剝離冗餘 `eXIf` 與文字區塊 |
| **JPEG** | 漸進式感知編碼與最佳化色度/Huffman 表 | `libjpeg-turbo` `tj3Transform` 純無損 DCT 與 Baseline/Progressive 擇優（絕不重解碼量化像素） | 完整保留 `APP2 ICC_PROFILE`；剝離 EXIF 前優先執行無損區塊級 EXIF Orientation 正交旋轉 |
| **WebP** | Sharp-YUV 高保真色彩感知編碼與容器重壓 | `libwebp` `VP8L exact=1` 無損重壓（連全透明像素 RGB 值也 100% 一致）；有損 `VP8` 僅做無損中繼資料剝離 | 預設保留 `ICCP` 區塊；無法無損旋轉有損串流時安全保留非 1 的 EXIF Orientation |
| **SVG** | XML 結構與路徑數值緊湊化 | 無損清理 XML 註解、`<metadata>` 及 Inkscape/Illustrator/Sketch 編輯器私有屬性 | 完整保護有效 `<style>`、被參照 `id`、`viewBox` 與算繪樹語意 |

---

## 從原始碼構建與執行

### 環境需求

- **macOS 26+**（Apple Silicon，Xcode / Swift 6.2 工具鏈）
- **Rust 工具鏈**（Rust 2024 Edition / `cargo`）
- **編譯期靜態連結函式庫**（僅在編譯構建時靜態封裝進 `pith` 二進位檔，最終產物 `.app` 執行期零 Homebrew 動態函式庫相依）：
  ```bash
  brew install jpeg-turbo webp
  ```

### 一鍵構建與安裝

```bash
# 日常增量編譯（Apple Silicon arm64）並自動部署至 /Applications/Pith.app
make build

# 執行全量像素級無損斷言與 CLI / Worker 整合測試（複用系統 DerivedData 快取，原始碼目錄零污染）
make test

# 僅構建至 ./dist/Pith.app 而不寫入 /Applications
make build-only

# 長期封版歸檔時按需一鍵回收系統 DerivedData 快取（日常開發無需執行）
make clean-derived
```

---

## 命令列工具 (`pith`)

`Pith.app/Contents/Helpers/pith`（或編譯產物 `target/release/pith`）可作為獨立的多執行緒高效能 CLI 使用：

```bash
# 智慧視覺無損模式（TinyPNG 級高壓縮率），在同目錄產生 _min 副本
pith --smart --suffix _min ./screenshots ./poster.png

# 像素級嚴格無損模式（預設）原地壓縮，並將原圖安全移到系統垃圾桶
pith --mode lossless --trash ./assets

# 僅模擬執行以計算精確可節省位元組數（不修改任何磁碟檔案）
pith --smart --dry-run ./assets

# 極限檔（啟用 Zopfli）輸出至指定目錄並列印結構化 JSON 報告
pith --preset max --output ./dist-assets --json ./assets
```

### CLI 參數一覽

| 參數 | 說明 |
| :--- | :--- |
| `-m, --mode <MODE>` | 品質模式：`lossless`（預設，像素級嚴格無損）或 `smart`（智慧視覺無損） |
| `--smart` | `--mode smart` 的快捷開關 |
| `-p, --preset <PRESET>` | 壓縮強度檔位：`fast`、`standard`（預設）或 `max`（啟用 Zopfli 極限壓縮） |
| `-o, --output <DIR>` | 另存輸出至指定目錄（保持相對目錄層級，不修改原檔案） |
| `--suffix <SUFFIX>` | 在原檔案同目錄產生帶後綴的副本（如 `--suffix _min` → `photo_min.png`） |
| `--trash` | 原地原子替換前將原檔案移到 macOS 系統垃圾桶 |
| `--backup-dir <DIR>` | 原地原子替換前將原檔案備份至指定目錄 |
| `--keep-metadata` | 保留全部 EXIF、XMP、IPTC 與編輯器註解中繼資料 |
| `--strip-icc` | 剝離內嵌 ICC 色彩描述檔（預設關閉，以保護 Display P3 色彩） |
| `-n, --dry-run` | 僅模擬壓縮並報告可節省空間，不修改任何磁碟檔案 |
| `-j, --jobs <N>` | 平行工作執行緒數（預設：`邏輯 CPU 核心數 - 1`） |
| `--json` | 以結構化 JSON 輸出彙總統計與逐檔案處理結果 |

---

## 儲存庫目錄與架構文件

```text
Pith/
├── Makefile           # 統一構建、測試與系統 DerivedData 快取管理入口
├── crates/
│   ├── pith-core/     # 格式魔數嗅探、雙模編解碼、ICC/EXIF 安全處理、原子替換、Rayon 平行池
│   └── pith-cli/      # 獨立 `pith` CLI 與客戶端常駐 `--worker-json` NDJSON 串流引擎
├── macos/
│   └── PithApp/       # SwiftUI + AppKit 原生 macOS 客戶端（含 8 語種 .lproj 本地化資源）
├── scripts/
│   └── build-app.sh   # 一鍵靜態編譯、產生圖示、ad-hoc 簽章與動態函式庫零外部相依稽核
├── SPEC.md            # 技術架構與 NDJSON 行程間通訊協定規格書
└── docs/              # 競品互動研究、格式邊界筆記與 README 截圖素材
```

詳細技術架構與行程間通訊協定請參閱 [SPEC.md](SPEC.md)，競品互動與影像格式邊界研究請參閱 [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md)。

## 開源授權

本專案採用 [MIT License](LICENSE) 開源授權。
