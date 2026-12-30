<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>ミニマル・完全オフライン・Display P3 色域保護対応の macOS ネイティブ一括画像圧縮ツール</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <strong>日本語</strong> · <a href="README.ko.md">한국어</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>
</div>

**Pith** は、macOS 向けに設計されたミニマルかつ完全オフライン、色域安全なネイティブ一括画像圧縮アプリケーションです。**SwiftUI + AppKit のネイティブ Liquid Glass インターフェース**と**単一の静的リンク Rust 高速圧縮エンジン**で構成され、`.app` バンドル全体でわずか **`~3.7 MB`**。外部動的ライブラリ依存ゼロ、ネットワーク通信ゼロ、テレメトリゼロで動作します。

---

## スクリーンショット

<p align="center">
  <img src="docs/assets/screenshot-grid-en.png" width="100%" alt="Pith Retina グリッド表示ワークスペース" />
  <br />
  <sub><strong>ハードウェアアクセラレーション対応 Retina グリッド表示</strong> — PNG・JPEG・WebP・SVG の一括最適化と削減率バッジ</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare-en.png" width="100%" alt="Pith 分割スライダー画質比較ビュー" />
  <br />
  <sub><strong>フルキャンバス「圧縮前 / 圧縮後」分割スライダー比較</strong> — 1× / 2× / 4× ピクセル拡大・パン操作と Display P3 色域保持</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate-en.png" width="100%" alt="2ms 未満の圧縮前サイズ予測シート" />
      <br />
      <sub><strong>&lt; 2 ms の圧縮前サイズ予測</strong>と透明性の高い保存オプション</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace-en.png" width="100%" alt="コンパクトなキューリスト表示" />
      <br />
      <sub><strong>コンパクトなリスト表示</strong> — Finder・Lark・Figma への直接ドラッグ出力に対応</sub>
    </td>
  </tr>
</table>

---

## 主な特徴

- **デュアルモード圧縮エンジン（スマート視覚ロスレス + ピクセル完全ロスレス）**
  - **スマート視覚ロスレス (`smart`)**：TinyPNG に匹敵・凌駕する完全オフライン知覚圧縮。PNG は `libimgquant` v3 OKLab パレット量子化 + `oxipng` / `Zopfli` の 2 段階エンコード（スクリーンショットやデザイン画像で `65%〜85%` 削減）、JPEG はプログレッシブ知覚エンコード、WebP は Sharp-YUV 高精細クロマエンコードを採用。
  - **ピクセル完全ロスレス (`lossless`)**：100% ビット単位でピクセルを保持。PNG はデコード後 RGBA の SHA-256 ハッシュが 100% 一致（Display P3 フルカラー画像の減色劣化も防止）。JPEG は `libjpeg-turbo` v3 `tj3Transform` によりピクセルの再デコード・再量子化を一切行わず純粋なロスレス Huffman / Progressive 最適化と DCT 回転を実行。ロスレス WebP は `VP8L exact=1` で再圧縮し、SVG は描画意味を変えずにコメントやエディタ固有メタデータを安全に除去。
  - **Display P3 広色域セーフティ**：すべての形式で埋め込み ICC カラープロファイルをデフォルトで保持し、Mac の Retina スクリーンショットやデザインデータの色味変化を完全に防ぎます。
- **2 ミリ秒未満の圧縮前サイズ予測**
  - ドロップ時の確認シートはピクセル本体のフルデコードを省略し、ファイルヘッダ構造（PNG `IHDR`/`PLTE` + `84×84` エッジ複雑度マイクロサンプリング、JPEG `64` バイト `DQT` 量子化テーブルからの品質逆算、WebP RIFF チャンクヘッダ、SVG 冗長バイト走査）のみを解析。`< 2 ms` で出力サイズ範囲と削減率を予測し、プリセット変更にも即座に追従します。
- **フルキャンバス「圧縮前 / 圧縮後」分割スライダー画質比較**
  - 任意の項目をダブルクリックまたは「Compare」をクリックすると、Pixelcut 風の分割スライダー比較画面が開き、`1× / 2× / 4×` ズームとドラッグ移動で細部を確認できます。「上書き」モードでもセッション中の一時スナップショットを自動保持し、アプリ終了時に自動削除します。
- **真の macOS ネイティブワークフロー**
  - ウィンドウへのドラッグ＆ドロップ、**Dock アイコンへの直接ドロップ圧縮**、`⌘V` でのクリップボード画像貼り付け圧縮、`⌘C` での最適化画像コピー、さらにリスト行やサムネイルカードから **Finder / Lark / Figma への直接ドラッグ書き出し**に対応。
  - **リスト表示**とインプロセス `ImageIO` ハードウェアデコードによる **Retina グリッド表示**をワンクリックで切り替え可能。履歴検索やリンク切れ項目の整理機能も内蔵。
  - **8 言語ネイティブ対応**：**English・简体中文・繁體中文・日本語・한국어・Deutsch・Français・Español** を標準搭載。macOS のシステム言語に自動追従するほか、「設定 → 一般」からアプリ再起動なしで即座に表示言語を切り替えられます。
- **元ファイルを絶対に壊さないアトミック置換 & 隠しストレージ肥大化ゼロ**
  - 「同じフォルダに `_min` コピー作成」「指定フォルダに保存」「元の画像を上書き」の 3 モードを提供。
  - すべての書き込みは「同一ディレクトリ内の一時ファイル → `fsync` → `new_size < original_size` の厳密検証（削減効果がない場合は破棄して `skipped` 扱い）→ アトミック `rename`」を徹底。
  - **隠しフォルダへの無断バックアップなし**：`~/Library/Application Support` に巨大なバックアップを密かに溜め込みません。上書き時はデフォルトで **macOS のゴミ箱**へ移動（`⌘Z` で復元可能）するか、ユーザーが明示したフォルダへ保存してワンクリックで整理できます。

---

## 対応フォーマットと最適化戦略

拡張子だけに頼らず、マジックバイトとコンテナ構造から実際のフォーマットを判定します。

| 形式 | スマートモード (`smart`) | ロスレスモード (`lossless`) | カラー & メタデータ保護 |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | `libimgquant` v3 OKLab パレット量子化 + `oxipng` / `Zopfli` | `oxipng` フィルタ探索、ロスレス色深度/パレット削減、`libdeflater` / `Zopfli`（APNG アニメーション保持） | `iCCP`, `sRGB`, `gAMA`, `cHRM`, `cICP`, `pHYs` をデフォルト保持。冗長な `eXIf` / テキストチャンクを除去 |
| **JPEG** | プログレッシブ知覚再エンコード + 最適クロマ/Huffman テーブル | `libjpeg-turbo` `tj3Transform` 純粋ロスレス DCT & Baseline/Progressive 比較（再量子化ゼロ） | `APP2 ICC_PROFILE` を保持。EXIF 削除前にロスレス直交 EXIF Orientation 回転を適用 |
| **WebP** | Sharp-YUV 知覚エンコード / コンテナ最適化 | `libwebp` `VP8L exact=1` ロスレス再圧縮（透明ピクセルの RGB 値も保持）。非可逆 `VP8` はメタデータのみ除去 | `ICCP` チャンクを保持。ロスレス回転不可の非 1 Orientation は安全に保持 |
| **SVG** | XML 構造およびパス数値のコンパクト化 | コメント、`<metadata>`、Inkscape/Illustrator/Sketch 固有属性のロスレス XML クリーニング | `<style>`、参照される `id`、`viewBox`、描画セマンティクスを完全維持 |

---

## ソースからのビルドと実行

### 必要環境

- **macOS 26+**（Apple Silicon、Xcode / Swift 6.2 ツールチェーン）
- **Rust ツールチェーン**（Rust 2024 Edition / `cargo`）
- **ビルド時のみ使用する静的 C ライブラリ**（`pith` に静的リンクされるため、生成された `.app` は実行時に Homebrew 動的ライブラリへ一切依存しません）：
  ```bash
  brew install jpeg-turbo webp
  ```

### ビルド & インストール

```bash
# Apple Silicon (arm64) Release 差分ビルド + /Applications/Pith.app への自動インストール
make build

# ピクセル完全一致テストおよび CLI / NDJSON ワーカー統合テストの実行（外部 DerivedData キャッシュ利用）
make test

# /Applications を変更せず ./dist/Pith.app のみビルド
make build-only

# 長期アーカイブ時などに外部 DerivedData キャッシュを解放（通常の開発時は不要）
make clean-derived
```

---

## スタンドアロン CLI (`pith`)

`Pith.app/Contents/Helpers/pith`（または `target/release/pith`）は単体のマルチスレッド CLI ツールとしても利用できます。

```bash
# スマート視覚ロスレスモード（TinyPNG 級圧縮）で `_min` コピーを生成
pith --smart --suffix _min ./screenshots ./poster.png

# ピクセル完全ロスレスモード（デフォルト）で上書きし、元ファイルをゴミ箱へ移動
pith --mode lossless --trash ./assets

# ファイルを変更せず削減可能なバイト数をドライラン計測
pith --smart --dry-run ./assets

# 最高強度（Zopfli 有効）で指定ディレクトリへ出力し、構造化 JSON レポートを表示
pith --preset max --output ./dist-assets --json ./assets
```

### CLI オプション一覧

| オプション | 説明 |
| :--- | :--- |
| `-m, --mode <MODE>` | 画質モード：`lossless`（デフォルト、ビット完全一致）または `smart`（知覚圧縮） |
| `--smart` | `--mode smart` のショートハンド |
| `-p, --preset <PRESET>` | 圧縮強度：`fast`、`standard`（デフォルト）、`max`（Zopfli 有効） |
| `-o, --output <DIR>` | 相対ディレクトリ構造を保ったまま `<DIR>` に出力 |
| `--suffix <SUFFIX>` | 同じフォルダに接尾辞付きコピーを作成（例：`--suffix _min` → `photo_min.png`） |
| `--trash` | アトミック上書き前に元ファイルを macOS のゴミ箱へ移動 |
| `--backup-dir <DIR>` | アトミック上書き前に元ファイルを `<DIR>` にバックアップ |
| `--keep-metadata` | EXIF・XMP・IPTC・エディタコメントをすべて保持 |
| `--strip-icc` | 埋め込み ICC カラープロファイルを削除（Display P3 保護のためデフォルト無効） |
| `-n, --dry-run` | ディスク上のファイルを変更せず削減量をシミュレーション |
| `-j, --jobs <N>` | 並列ワーカースレッド数（デフォルト：論理 CPU コア数 − 1） |
| `--json` | 最終サマリーとファイル別の結果を JSON で出力 |

---

## ディレクトリ構成

```text
Pith/
├── Makefile           # ビルド・テスト・外部 DerivedData キャッシュ管理の統一エントリ
├── crates/
│   ├── pith-core/     # フォーマット判定、ロスレス/知覚コーデック、ICC/EXIF 保護、アトミック I/O、Rayon 並列処理
│   └── pith-cli/      # 単体 `pith` CLI & 常駐 `--worker-json` NDJSON ストリーミングエンジン
├── macos/
│   └── PithApp/       # ネイティブ SwiftUI + AppKit クライアント（8 言語 .lproj ローカライズ同梱）
├── scripts/
│   └── build-app.sh   # 静的ビルド、アイコン生成、ad-hoc 署名、動的ライブラリ依存監査
├── SPEC.md            # 技術アーキテクチャおよび NDJSON IPC プロトコル仕様書
└── docs/              # UX リサーチ、画像フォーマット境界ケースの知見、README 画像アセット
```

アーキテクチャと NDJSON IPC プロトコルの詳細は [SPEC.md](SPEC.md) および [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md) を参照してください。

## ライセンス

[MIT License](LICENSE) のもとで公開されています。
