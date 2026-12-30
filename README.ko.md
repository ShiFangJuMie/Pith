<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>미니멀하고 100% 오프라인으로 동작하는 Display P3 색상 안전 macOS 네이티브 일괄 이미지 압축 도구</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>
</div>

**Pith**는 macOS를 위해 설계된 미니멀하고 색상이 안전한 100% 오프라인 네이티브 일괄 이미지 최적화 앱입니다. **SwiftUI + AppKit Liquid Glass 네이티브 인터페이스**와 **단일 정적 링크 Rust 압축 엔진**으로 구축되어 전체 `.app` 번들 크기가 **`~3.7 MB`**에 불과하며, 외부 동적 라이브러리 의존성 제로, 네트워크 연결 제로, 텔레메트리 제로로 동작합니다.

---

## 스크린샷

<p align="center">
  <img src="docs/assets/screenshot-grid-en.png" width="100%" alt="Pith Retina 격자 작업 공간" />
  <br />
  <sub><strong>하드웨어 가속 Retina 격자 보기</strong> — PNG, JPEG, WebP, SVG 일괄 최적화 및 실시간 용량 절감 배지</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare-en.png" width="100%" alt="Pith 분할 슬라이더 전/후 화질 비교" />
  <br />
  <sub><strong>전체 캔버스 압축 전 / 후 분할 슬라이더 비교</strong> — 1× / 2× / 4× 픽셀 확대·이동 및 Display P3 색역 보존</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate-en.png" width="100%" alt="2ms 미만의 사전 용량 예측 시트" />
      <br />
      <sub><strong>&lt; 2 ms 압축 전 예상 용량 분석</strong> 및 투명한 저장 방식 선택</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace-en.png" width="100%" alt="컴팩트 대기열 목록 보기" />
      <br />
      <sub><strong>컴팩트 대기열 목록 보기</strong> — 항목을 Finder, Lark, Figma로 바로 드래그 내보내기</sub>
    </td>
  </tr>
</table>

---

## 핵심 기능

- **듀얼 모드 압축 엔진 (스마트 시각적 무손실 + 비트 단위 완전 무손실)**
  - **스마트 시각적 무손실 (`smart`)**: TinyPNG 수준을 뛰어넘는 오프라인 지각 압축 — PNG는 `libimgquant` v3 OKLab 팔레트 양자화 + `oxipng` / `Zopfli` 2단계 인코딩(일반적인 스크린샷 및 디자인 에셋에서 `65%~85%` 용량 절감), JPEG는 프로그레시브 지각 인코딩, WebP는 Sharp-YUV 고충실도 크로마 인코딩을 사용합니다.
  - **완전 무손실 (`lossless`)**: 100% 픽셀 단위 일치 — PNG는 디코딩된 RGBA 픽셀의 SHA-256 해시를 100% 동일하게 유지하며(Display P3 트루컬러 에셋의 손실 인덱스화 방지), JPEG는 `libjpeg-turbo` v3 `tj3Transform`으로 픽셀 재양자화 없이 순수 무손실 Huffman / Progressive 엔트로피 최적화 및 무손실 DCT 방향 회전만 수행합니다. 무손실 WebP는 `VP8L exact=1`로 재압축하고, SVG는 렌더링 의미를 바꾸지 않고 주석과 편집기 메타데이터만 안전하게 정리합니다.
  - **Display P3 광색역 안전성**: 모든 포맷에서 내장 ICC 색상 프로필을 기본 보존하여 Mac Retina 스크린샷과 디자인 시안의 색 틀어짐을 원천 방지합니다.
- **2ms 미만의 압축 전 용량 예측**
  - 파일 드롭 확인 시트는 전체 픽셀 디코딩 없이 파일 헤더 구조(PNG `IHDR`/`PLTE` + `84×84` 엣지 복잡도 마이크로 샘플링, JPEG `64`바이트 `DQT` 양자화 테이블 품질 역추산, WebP RIFF 청크 헤더, SVG 중복 바이트 스캔)만 분석하여 `< 2 ms` 안에 예상 출력 용량 범위와 절감률을 계산하며 프리셋 변경 시 즉시 갱신합니다.
- **전체 캔버스 분할 슬라이더 전 / 후 화질 비교**
  - 작업 또는 기록 항목을 더블 클릭하거나 **Compare**를 클릭하면 Pixelcut 스타일의 인터랙티브 분할 슬라이더 비교 화면이 열리며 `1× / 2× / 4×` 픽셀 줌과 드래그 패닝을 지원합니다. **원본 덮어쓰기** 모드에서도 현재 세션 동안 임시 비교 스냅샷을 유지하고 앱 종료 시 자동 정리합니다.
- **진정한 macOS 네이티브 워크플로**
  - 윈도우 드래그 앤 드롭, **Dock 아이콘에 파일/폴더 직접 드롭 압축**, `⌘V` 클립보드 스크린샷 즉시 붙여넣기 압축, `⌘C` 결과 이미지 복사, 목록 행이나 썸네일 카드를 **Finder / Lark / Figma로 직접 드래그 내보내기**를 지원합니다.
  - **목록 보기**와 인프로세스 `ImageIO` 하드웨어 가속 **Retina 격자 보기**를 원클릭으로 전환할 수 있으며, 기록 검색 및 누락 파일 정리 기능을 내장하고 있습니다.
  - **8개 언어 네이티브 현지화**: **English, 简体中文, 繁體中文, 日本語, 한국어, Deutsch, Français, Español**을 기본 내장하여 macOS 시스템 언어를 자동으로 따르며, **설정 → 일반**에서 앱 재시작 없이 즉시 언어를 전환할 수 있습니다.
- **원본 훼손 방지 원자적 교체 & 숨겨진 디스크 블랙홀 제로**
  - **같은 폴더에 `_min` 사본 생성**, **지정한 폴더에 저장**, **원본 덮어쓰기**의 세 가지 투명한 저장 모드를 제공합니다.
  - 모든 파일 쓰기는 동일 디렉터리 임시 파일 → `fsync` → `new_size < original_size` 엄격 검증(절감 이득이 없으면 즉시 폐기 후 원본 변경 없이 `skipped` 처리) → 원자적 `rename` 파이프라인을 따릅니다.
  - **숨김 폴더 용량 잠식 제로**: `~/Library/Application Support` 같은 숨김 경로에 몰래 백업을 쌓아두지 않습니다. 덮어쓰기 시 기본적으로 **macOS 휴지통**으로 원본을 이동(`⌘Z` 실행 취소/복원 지원)하거나 사용자가 직접 지정한 폴더에 백업하고 원클릭으로 비울 수 있습니다.

---

## 지원 포맷 및 최적화 전략

파일 확장자에만 의존하지 않고 매직 바이트(Magic Bytes)와 컨테이너 구조를 검사하여 실제 포맷을 판별합니다.

| 포맷 | 스마트 모드 (`smart`) | 무손실 모드 (`lossless`) | 색상 및 메타데이터 안전 |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | `libimgquant` v3 OKLab 팔레트 양자화 + `oxipng` / `Zopfli` | `oxipng` 필터 탐색, 무손실 비트 심도/팔레트 축소, `libdeflater` / `Zopfli` (APNG 애니메이션 프레임 보존) | `iCCP`, `sRGB`, `gAMA`, `cHRM`, `cICP`, `pHYs` 기본 보존; 불필요한 `eXIf` 및 텍스트 청크 제거 |
| **JPEG** | 최적화된 크로마/Huffman 테이블 기반 프로그레시브 지각 인코딩 | `libjpeg-turbo` `tj3Transform` 순수 무손실 DCT 및 Baseline/Progressive 경쟁 선택 (픽셀 재양자화 제로) | `APP2 ICC_PROFILE` 보존; EXIF 제거 전 무손실 직교 EXIF Orientation 회전 적용 |
| **WebP** | Sharp-YUV 지각 인코딩 / 컨테이너 최적화 | `libwebp` `VP8L exact=1` 무손실 재압축 (투명 영역 RGB 값까지 보존); 손실 `VP8` 스트림은 메타데이터만 제거 | `ICCP` 청크 보존; 무손실 회전이 불가능한 스트림의 EXIF Orientation 안전 유지 |
| **SVG** | 구조적 XML 및 경로 수치 컴팩트화 | 주석, `<metadata>`, Inkscape/Illustrator/Sketch 전용 속성의 무손실 XML 정리 | `<style>`, 참조된 `id`, `viewBox` 및 렌더링 시맨틱 완전 보존 |

---

## 소스에서 빌드 및 실행

### 사전 요구 사항

- **macOS 26+** (Apple Silicon, Xcode / Swift 6.2 툴체인)
- **Rust 툴체인** (Rust 2024 Edition / `cargo`)
- **컴파일 시점에만 사용되는 정적 C 코덱** (`pith` 바이너리에 정적으로 링크되므로 빌드된 `.app`은 런타임 Homebrew 의존성이 전혀 없습니다):
  ```bash
  brew install jpeg-turbo webp
  ```

### 빌드 및 설치

```bash
# Apple Silicon (arm64) Release 증분 빌드 및 /Applications/Pith.app 자동 배포
make build

# 비트 단위 무손실 검증 및 CLI / NDJSON 워커 통합 테스트 실행 (외부 DerivedData 캐시 활용)
make test

# /Applications를 변경하지 않고 ./dist/Pith.app만 빌드
make build-only

# 장기 보관 시 외부 Xcode DerivedData 빌드 캐시 정리 (일상 개발 시 불필요)
make clean-derived
```

---

## 독립 실행형 CLI (`pith`)

`Pith.app/Contents/Helpers/pith` (또는 `target/release/pith`)는 독립적인 멀티스레드 커맨드라인 최적화 도구로 사용할 수 있습니다.

```bash
# 스마트 지각 압축 모드 (TinyPNG급 압축률), 같은 폴더에 `_min` 사본 저장
pith --smart --suffix _min ./screenshots ./poster.png

# 완전 무손실 모드 (기본값), 원본을 macOS 휴지통으로 이동하며 제자리 교체
pith --mode lossless --trash ./assets

# 파일을 수정하지 않고 절약 가능한 정확한 바이트 수만 시뮬레이션
pith --smart --dry-run ./assets

# 최대 압축 강도 (Zopfli 활성화)로 지정 폴더에 출력하고 구조화된 JSON 리포트 출력
pith --preset max --output ./dist-assets --json ./assets
```

### CLI 옵션

| 옵션 | 설명 |
| :--- | :--- |
| `-m, --mode <MODE>` | 화질 모드: `lossless` (기본값, 비트 완전 일치) 또는 `smart` (시각적 무손실) |
| `--smart` | `--mode smart` 단축 플래그 |
| `-p, --preset <PRESET>` | 압축 강도: `fast`, `standard` (기본값), `max` (Zopfli 활성화) |
| `-o, --output <DIR>` | 상대 디렉터리 구조를 유지하며 `<DIR>`에 결과 저장 |
| `--suffix <SUFFIX>` | 파일명 접미사를 붙인 사본 생성 (예: `--suffix _min` → `photo_min.png`) |
| `--trash` | 제자리 원자적 교체 전 원본 파일을 macOS 휴지통으로 이동 |
| `--backup-dir <DIR>` | 제자리 원자적 교체 전 원본 파일을 `<DIR>`에 백업 |
| `--keep-metadata` | 모든 EXIF, XMP, IPTC 및 편집기 주석 메타데이터 보존 |
| `--strip-icc` | 내장 ICC 색상 프로필 제거 (Display P3 보호를 위해 기본 비활성) |
| `-n, --dry-run` | 디스크 파일을 변경하지 않고 압축 시뮬레이션 및 절감량 리포트 |
| `-j, --jobs <N>` | 병렬 워커 스레드 수 (기본값: 논리 CPU 코어 수 − 1) |
| `--json` | 최종 요약 및 파일별 결과를 구조화된 JSON으로 출력 |

---

## 프로젝트 구조

```text
Pith/
├── Makefile           # 통합 빌드, 테스트 및 외부 DerivedData 캐시 관리 엔트리포인트
├── crates/
│   ├── pith-core/     # 포맷 매직 바이트 판별, 무손실/지각 코덱, ICC/EXIF 보호, 원자적 I/O, Rayon 병렬 풀
│   └── pith-cli/      # 독립형 `pith` CLI 및 상주형 `--worker-json` NDJSON 스트리밍 엔진
├── macos/
│   └── PithApp/       # 네이티브 SwiftUI + AppKit 클라이언트 (8개 언어 .lproj 현지화 리소스 포함)
├── scripts/
│   └── build-app.sh   # 정적 빌드, 아이콘 생성, ad-hoc 코드 서명 및 동적 라이브러리 의존성 감사
├── SPEC.md            # 기술 아키텍처 및 NDJSON IPC 프로토콜 명세서
└── docs/              # UX 리서치, 이미지 포맷 엣지 케이스 노트 및 README 시각 자료
```

자세한 기술 아키텍처와 NDJSON IPC 프로토콜은 [SPEC.md](SPEC.md) 및 [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md)에서 확인할 수 있습니다.

## 라이선스

[MIT License](LICENSE)에 따라 배포됩니다.
