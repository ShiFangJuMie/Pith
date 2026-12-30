<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>Minimalistischer, 100 % lokaler und Display-P3-farbsicherer nativer Stapel-Bildoptimierer für macOS</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <strong>Deutsch</strong> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>
</div>

**Pith** ist ein minimalistischer, zu 100 % lokal arbeitender und farbsicherer nativer Bildoptimierer für macOS. Entwickelt mit einer **nativen SwiftUI- + AppKit-Oberfläche im Liquid-Glass-Design** und einer **einzigen statisch verlinkten Rust-Komprimierungs-Engine**, ist das gesamte `.app`-Paket nur **`~3,7 MB`** groß – ganz ohne externe dynamische Bibliotheken, ohne Netzwerkzugriff und ohne Telemetrie.

---

## Screenshots

<p align="center">
  <img src="docs/assets/screenshot-grid-en.png" width="100%" alt="Pith Retina-Rasteransicht" />
  <br />
  <sub><strong>Hardwarebeschleunigte Retina-Rasteransicht</strong> — Stapeloptimierung für PNG, JPEG, WebP und SVG mit Echtzeit-Ersparnisanzeige</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare-en.png" width="100%" alt="Pith Vorher/Nachher-Trennlinienvergleich" />
  <br />
  <sub><strong>Vollflächiger Vorher/Nachher-Trennlinienvergleich</strong> — 1× / 2× / 4× Pixel-Zoom &amp; Verschieben bei vollständigem Display-P3-Farberhalt</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate-en.png" width="100%" alt="Größenschätzung unter 2 ms vor der Komprimierung" />
      <br />
      <sub><strong>&lt; 2 ms Größenschätzung vorab</strong> &amp; transparente Speichermodi</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace-en.png" width="100%" alt="Kompakte Warteschlangen-Listenansicht" />
      <br />
      <sub><strong>Kompakte Listenansicht</strong> — Ergebnisse direkt per Drag-and-Drop in Finder, Lark oder Figma ziehen</sub>
    </td>
  </tr>
</table>

---

## Hauptmerkmale

- **Dual-Mode-Komprimierungs-Engine (Visuell verlustfrei + Bitgenau verlustfrei)**
  - **Visuell verlustfrei (`smart`)**: Lokale perzeptuelle Komprimierung auf und über TinyPNG-Niveau — PNG nutzt `libimgquant` v3 OKLab-Palettenquantisierung + zweistufige `oxipng`- / `Zopfli`-Kodierung (`65 %–85 %` Größenreduktion bei typischen Screenshots und Postern); JPEG verwendet progressive perzeptuelle Kodierung; WebP nutzt Sharp-YUV für präzise Farbkanten.
  - **Bitgenau verlustfrei (`lossless`)**: 100 % pixelidentische Ausgabe — PNG bewahrt exakte RGBA-SHA-256-Prüfsummen (und schützt Display-P3-Echtfarbgrafiken vor verlustbehafteter Indizierung); JPEG führt über `libjpeg-turbo` v3 `tj3Transform` ausschließlich verlustfreie Huffman-/Progressive-Entropieoptimierungen und verlustfreie DCT-Drehungen ohne Neudekodierung oder Neuquantisierung durch; verlustfreies WebP nutzt `VP8L exact=1`; SVG entfernt Kommentare, Editor-Metadaten und überflüssige Leerzeichen ohne Änderung der Rendering-Semantik.
  - **Display-P3-Farbraumsicherheit**: Eingebettete ICC-Farbprofile bleiben standardmäßig in allen Formaten erhalten – null Farbverschiebung bei Mac-Retina-Screenshots und Design-Assets.
- **Größenschätzung in unter 2 ms vor dem Start**
  - Der Bestätigungsdialog analysiert Datei-Header ohne vollständige Pixeldekodierung (PNG `IHDR`/`PLTE` + `84×84`-Kantenkomplexitäts-Sampling, JPEG `64`-Byte-`DQT`-Qualitätsanalyse, WebP-RIFF-Header und SVG-Redundanzscan), prognostiziert Zielgröße und Ersparnis in `< 2 ms` und aktualisiert die Werte sofort beim Wechsel der Stufe.
- **Vollflächiger Vorher/Nachher-Qualitätsvergleich**
  - Per Doppelklick oder Klick auf **Compare** öffnet sich ein interaktiver Split-Slider im Pixelcut-Stil mit `1× / 2× / 4×` Pixel-Zoom und Schwenkfunktion. Selbst im Modus **Originaldatei ersetzen** behält Pith für die laufende Sitzung einen temporären Vergleichs-Snapshot, der beim Beenden automatisch gelöscht wird.
- **Echter nativer macOS-Workflow**
  - Drag-and-Drop ins Fenster, **Dateien oder Ordner direkt auf das Dock-Symbol ziehen**, `⌘V` zum direkten Einfügen und Optimieren von Zwischenablage-Screenshots, `⌘C` zum Kopieren des Ergebnisses sowie **direktes Herausziehen von Zeilen oder Karten in Finder, Lark oder Figma**.
  - Nahtloser Wechsel zwischen **Listenansicht** und hardwarebeschleunigter `ImageIO`-**Retina-Rasteransicht**, inklusive Verlaufssuche und Bereinigung fehlender Dateien.
  - **Native Lokalisierung in 8 Sprachen**: Integrierte Unterstützung für **English, 简体中文, 繁體中文, 日本語, 한국어, Deutsch, Français und Español** – folgt automatisch der macOS-Systemsprache und erlaubt den sofortigen Sprachwechsel ohne Neustart unter **Einstellungen → Allgemein**.
- **Atomare Dateisicherheit & keine versteckten Speicherfresser**
  - Drei transparente Speichermodi: **`_min`-Kopie im selben Ordner**, **In ausgewähltem Ordner speichern** und **Originaldatei ersetzen**.
  - Jeder Schreibvorgang läuft streng atomar ab: temporäre Datei im selben Verzeichnis → `fsync` → Prüfung `new_size < original_size` (andernfalls Verwerfen und unverändert als `skipped` markieren) → atomares `rename`.
  - **Keine versteckten Backups**: Pith legt niemals heimlich Backups unter `~/Library/Application Support` ab. Beim Ersetzen wandern Originale standardmäßig in den **macOS-Papierkorb** (inklusive `⌘Z`-Wiederherstellung) oder in einen explizit gewählten, sichtbaren Backup-Ordner.

---

## Unterstützte Formate & Strategie

Formate werden anhand von Magic Bytes und Containerstrukturen erkannt – nicht allein anhand der Dateiendung:

| Format | Smart-Modus (`smart`) | Verlustfreier Modus (`lossless`) | Farb- & Metadatensicherheit |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | `libimgquant` v3 OKLab-Palettenquantisierung + `oxipng` / `Zopfli` | `oxipng`-Filteranalyse, verlustfreie Bittiefen-/Palettenreduktion, `libdeflater` / `Zopfli` (erhält APNG-Animationen) | Bewahrt `iCCP`, `sRGB`, `gAMA`, `cHRM`, `cICP`, `pHYs`; entfernt redundante `eXIf`- / Text-Chunks |
| **JPEG** | Progressive perzeptuelle Neukodierung mit optimierten Chroma-/Huffman-Tabellen | `libjpeg-turbo` `tj3Transform` rein verlustfreie DCT & Baseline/Progressive-Auswahl (null Neuquantisierung) | Bewahrt `APP2 ICC_PROFILE`; wendet verlustfreie orthogonale EXIF-Orientation vor dem Entfernen von EXIF an |
| **WebP** | Sharp-YUV-Kodierung / Container-Neuverdichtung | `libwebp` `VP8L exact=1` verlustfreie Neukomprimierung (erhält transparente RGB-Werte); bei `VP8` nur Metadaten-Bereinigung | Bewahrt `ICCP`-Chunk; behält EXIF-Orientation, falls verlustfreie Drehung nicht möglich ist |
| **SVG** | Strukturelle XML- & Pfad-Kompaktierung | Verlustfreie XML-Bereinigung von Kommentaren, `<metadata>` sowie Inkscape-/Illustrator-/Sketch-Attributen | Schützt `<style>`, referenzierte `id`s, `viewBox` und exakte Rendering-Semantik |

---

## Aus dem Quellcode bauen

### Voraussetzungen

- **macOS 26+** (Apple Silicon, Xcode / Swift 6.2 Toolchain)
- **Rust Toolchain** (Rust 2024 Edition / `cargo`)
- Statische C-Codecs **nur zur Kompilierzeit** (werden statisch in `pith` eingebunden, sodass die fertige `.app` zur Laufzeit keinerlei Homebrew-Abhängigkeiten besitzt):
  ```bash
  brew install jpeg-turbo webp
  ```

### Build & Installation

```bash
# Inkrementeller Apple-Silicon-(arm64)-Release-Build + automatische Installation nach /Applications/Pith.app
make build

# Vollständige pixelgenaue Verlustfrei-Tests & CLI-/NDJSON-Worker-Integrationstests ausführen
make test

# Nur nach ./dist/Pith.app bauen, ohne /Applications zu verändern
make build-only

# Optional: externe Xcode-DerivedData-Caches bei längerer Archivierung freigeben
make clean-derived
```

---

## Eigenständiges CLI (`pith`)

`Pith.app/Contents/Helpers/pith` (bzw. `target/release/pith`) lässt sich als eigenständiges Multi-Thread-Kommandozeilenwerkzeug nutzen:

```bash
# Visuell verlustfreier Smart-Modus (TinyPNG-Klasse), erzeugt Kopien mit Suffix `_min`
pith --smart --suffix _min ./screenshots ./poster.png

# Strikt verlustfreier Modus (Standard), ersetzt vor Ort und verschiebt Originale in den Papierkorb
pith --mode lossless --trash ./assets

# Trockenlauf zur exakten Berechnung der möglichen Ersparnis ohne Dateizugriff
pith --smart --dry-run ./assets

# Maximale Stufe (aktiviert Zopfli) mit Ausgabeordner und strukturiertem JSON-Bericht
pith --preset max --output ./dist-assets --json ./assets
```

### CLI-Optionen

| Option | Beschreibung |
| :--- | :--- |
| `-m, --mode <MODE>` | Qualitätsmodus: `lossless` (Standard, bitgenau) oder `smart` (perzeptuell) |
| `--smart` | Kurzform für `--mode smart` |
| `-p, --preset <PRESET>` | Komprimierungsstufe: `fast`, `standard` (Standard) oder `max` (aktiviert Zopfli) |
| `-o, --output <DIR>` | Optimierte Dateien unter Beibehaltung der Ordnerstruktur nach `<DIR>` schreiben |
| `--suffix <SUFFIX>` | Kopien im selben Ordner mit Suffix speichern (z. B. `--suffix _min` → `photo_min.png`) |
| `--trash` | Originaldateien vor dem atomaren Ersetzen in den macOS-Papierkorb legen |
| `--backup-dir <DIR>` | Originaldateien vor dem atomaren Ersetzen in `<DIR>` sichern |
| `--keep-metadata` | Alle EXIF-, XMP-, IPTC- und Editor-Kommentar-Metadaten behalten |
| `--strip-icc` | Eingebettete ICC-Farbprofile entfernen (standardmäßig deaktiviert zum Schutz von Display P3) |
| `-n, --dry-run` | Optimierung simulieren und Ersparnis melden, ohne Dateien zu verändern |
| `-j, --jobs <N>` | Anzahl paralleler Worker-Threads (Standard: logische CPUs − 1) |
| `--json` | Zusammenfassung und Einzelergebnisse als strukturiertes JSON ausgeben |

---

## Projektstruktur

```text
Pith/
├── Makefile           # Einheitliche Befehle für Build, Tests und DerivedData-Cache-Verwaltung
├── crates/
│   ├── pith-core/     # Format-Erkennung, Verlustfrei-/Smart-Codecs, ICC/EXIF-Schutz, atomares I/O, Rayon-Pool
│   └── pith-cli/      # Eigenständiges `pith`-CLI & persistenter `--worker-json` NDJSON-Streaming-Prozess
├── macos/
│   └── PithApp/       # Nativer SwiftUI- + AppKit-Client (inkl. .lproj-Lokalisierung für 8 Sprachen)
├── scripts/
│   └── build-app.sh   # Statischer Build, Icon-Generierung, Ad-hoc-Signierung & dylib-Prüfung
├── SPEC.md            # Technische Architektur & NDJSON-IPC-Spezifikation
└── docs/              # UX-Recherche, Format-Randfälle & visuelle README-Assets
```

Technische Details und die Spezifikation des NDJSON-IPC-Protokolls finden sich in [SPEC.md](SPEC.md) sowie [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md).

## Lizenz

Veröffentlicht unter der [MIT-Lizenz](LICENSE).
