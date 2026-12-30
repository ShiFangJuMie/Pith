<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>Optimizador nativo de imágenes por lotes para macOS: minimalista, 100 % sin conexión y seguro para colores Display P3</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.de.md">Deutsch</a> · <a href="README.fr.md">Français</a> · <strong>Español</strong></p>
</div>

**Pith** es un optimizador nativo de imágenes por lotes para macOS, minimalista, 100 % sin conexión y respetuoso con el color. Construido con una **interfaz nativa SwiftUI + AppKit Liquid Glass** junto con un **único motor de compresión en Rust enlazado estáticamente**, todo el paquete `.app` ocupa apenas **`~3,7 MB`** sin dependencias dinámicas externas, sin acceso a la red y sin telemetría.

---

## Capturas de pantalla

<p align="center">
  <img src="docs/assets/screenshot-grid-en.png" width="100%" alt="Pith Vista de cuadrícula Retina" />
  <br />
  <sub><strong>Vista de cuadrícula Retina acelerada por hardware</strong> — Optimización por lotes para PNG, JPEG, WebP y SVG con insignias de ahorro al instante</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare-en.png" width="100%" alt="Pith Comparador deslizante Antes/Después" />
  <br />
  <sub><strong>Inspector comparativo Antes / Después a pantalla completa</strong> — Zoom de píxeles 1× / 2× / 4×, desplazamiento y conservación de color Display P3</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate-en.png" width="100%" alt="Estimación de tamaño en menos de 2 ms" />
      <br />
      <sub><strong>Estimación previa en &lt; 2 ms</strong> y modos de guardado transparentes</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace-en.png" width="100%" alt="Vista compacta de cola en lista" />
      <br />
      <sub><strong>Vista de lista compacta</strong> — Arrastra resultados directamente hacia Finder, Lark o Figma</sub>
    </td>
  </tr>
</table>

---

## Características principales

- **Motor de compresión de doble modo (Perceptual inteligente + Sin pérdida exacta)**
  - **Perceptual inteligente (`smart`)**: Compresión perceptual sin conexión al nivel de TinyPNG o superior — PNG utiliza cuantización de paleta OKLab con `libimgquant` v3 + codificación en dos etapas `oxipng` / `Zopfli` (`65 %–85 %` de reducción en capturas y diseños habituales); JPEG emplea codificación progresiva perceptual; WebP utiliza Sharp-YUV de alta fidelidad cromática.
  - **Sin pérdida exacta (`lossless`)**: Salida 100 % idéntica píxel a píxel — PNG conserva intacto el hash SHA-256 RGBA decodificado (evitando la indexación con pérdida en imágenes Display P3 de color real); JPEG emplea `libjpeg-turbo` v3 `tj3Transform` para optimización puramente sin pérdida de tablas Huffman / Progresivas y rotación DCT sin volver a decodificar ni recuantizar píxeles; WebP sin pérdida recomprime con `VP8L exact=1`; SVG limpia comentarios, metadatos de editores y espacios redundantes sin alterar el renderizado.
  - **Seguridad de amplia gama Display P3**: Conserva de forma predeterminada los perfiles ICC incrustados en todos los formatos, evitando cualquier desviación de color en capturas Retina de Mac y recursos de diseño.
- **Estimación previa de tamaño en menos de 2 ms**
  - El panel de confirmación inspecciona las cabeceras sin decodificar los búferes completos de píxeles (PNG `IHDR`/`PLTE` + micromuestreo de bordes `84×84`, inferencia de calidad JPEG mediante tabla `DQT` de `64` bytes, cabeceras RIFF de WebP y escaneo de bytes redundantes en SVG), prediciendo el rango de tamaño final en `< 2 ms` y recalculando al instante al cambiar el nivel.
- **Inspector Antes / Después con divisor deslizante a lienzo completo**
  - Haz doble clic en cualquier tarea o pulsa **Compare** para abrir una vista interactiva al estilo Pixelcut con zoom `1× / 2× / 4×` a nivel de píxel y desplazamiento libre. Incluso en el modo **Sobrescribir original**, Pith conserva una instantánea temporal durante la sesión que se limpia automáticamente al salir.
- **Flujo de trabajo verdaderamente nativo de macOS**
  - Arrastrar y soltar en la ventana, **soltar archivos o carpetas directamente sobre el icono del Dock**, `⌘V` para pegar y optimizar capturas del portapapeles, `⌘C` para copiar la imagen optimizada o **arrastrar filas y tarjetas directamente a Finder, Lark o Figma**.
  - Cambio inmediato entre **Vista de lista** y **Vista de cuadrícula Retina** acelerada mediante `ImageIO`, con búsqueda en el historial y limpieza de archivos ausentes.
  - **Localización nativa en 8 idiomas**: Soporte integrado para **English, 简体中文, 繁體中文, 日本語, 한국어, Deutsch, Français y Español** — sigue automáticamente el idioma del sistema macOS y permite cambiar de idioma al instante sin reiniciar en **Ajustes → General**.
- **Seguridad atómica de archivos y cero agujeros negros de disco**
  - Tres modos de guardado transparentes: **Copia `_min` en la misma carpeta**, **Guardar en carpeta personalizada** y **Sobrescribir original**.
  - Cada escritura sigue una secuencia atómica estricta: archivo temporal en el mismo directorio → `fsync` → verificación `new_size < original_size` (de lo contrario se descarta y se marca `skipped` sin tocar el original) → `rename` atómico.
  - **Sin copias ocultas que consuman disco**: Pith nunca guarda respaldos ocultos en `~/Library/Application Support`. Al sobrescribir, mueve por defecto los originales a la **Papelera de macOS** (compatible con `⌘Z` para restaurar) o a una carpeta visible elegida explícitamente por el usuario.

---

## Formatos compatibles y estrategia

Los formatos se detectan mediante bytes mágicos (Magic Bytes) y estructura de contenedor en lugar de confiar únicamente en la extensión:

| Formato | Modo inteligente (`smart`) | Modo sin pérdida (`lossless`) | Seguridad de color y metadatos |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | Cuantización OKLab `libimgquant` v3 + `oxipng` / `Zopfli` | Búsqueda de filtros `oxipng`, reducción sin pérdida de profundidad/paleta, `libdeflater` / `Zopfli` (conserva animaciones APNG) | Conserva `iCCP`, `sRGB`, `gAMA`, `cHRM`, `cICP`, `pHYs`; elimina bloques `eXIf` y texto redundantes |
| **JPEG** | Recodificación progresiva perceptual con tablas croma/Huffman optimizadas | `libjpeg-turbo` `tj3Transform` DCT puramente sin pérdida y selección Baseline/Progressive (cero recuantización) | Conserva `APP2 ICC_PROFILE`; aplica rotación ortogonal EXIF sin pérdida antes de limpiar EXIF |
| **WebP** | Codificación perceptual Sharp-YUV / optimización de contenedor | Recompresión `libwebp` `VP8L exact=1` (conserva valores RGB transparentes); solo limpieza de metadatos en `VP8` | Conserva el bloque `ICCP`; mantiene la orientación EXIF si el flujo no puede rotarse sin pérdida |
| **SVG** | Compactación estructural XML y numérica de trazados | Limpieza XML sin pérdida de comentarios, `<metadata>` y atributos privados de Inkscape/Illustrator/Sketch | Protege `<style>`, `id`s referenciados, `viewBox` y la semántica exacta de renderizado |

---

## Compilar y ejecutar desde el código fuente

### Requisitos previos

- **macOS 26+** (Apple Silicon, cadena de herramientas Xcode / Swift 6.2)
- **Cadena de herramientas Rust** (Rust 2024 Edition / `cargo`)
- Códecs C estáticos utilizados **únicamente en tiempo de compilación** (enlazados estáticamente dentro de `pith`, por lo que la `.app` generada no tiene ninguna dependencia de Homebrew en tiempo de ejecución):
  ```bash
  brew install jpeg-turbo webp
  ```

### Compilación e instalación

```bash
# Compilación incremental Release (Apple Silicon arm64) + instalación automática en /Applications/Pith.app
make build

# Ejecutar la suite completa de pruebas sin pérdida y de integración CLI / worker NDJSON
make test

# Compilar únicamente en ./dist/Pith.app sin modificar /Applications
make build-only

# Limpieza opcional de cachés externas Xcode DerivedData al archivar el proyecto
make clean-derived
```

---

## CLI independiente (`pith`)

`Pith.app/Contents/Helpers/pith` (o `target/release/pith`) también funciona como herramienta independiente multihilo de línea de comandos:

```bash
# Modo perceptual inteligente (nivel TinyPNG), guardando copias con sufijo `_min`
pith --smart --suffix _min ./screenshots ./poster.png

# Modo estrictamente sin pérdida (predeterminado), reemplazando in situ y enviando originales a la Papelera
pith --mode lossless --trash ./assets

# Simulación en seco para calcular el ahorro exacto de bytes sin modificar ningún archivo
pith --smart --dry-run ./assets

# Esfuerzo máximo (activa Zopfli) hacia un directorio de salida con informe JSON estructurado
pith --preset max --output ./dist-assets --json ./assets
```

### Opciones de CLI

| Opción | Descripción |
| :--- | :--- |
| `-m, --mode <MODE>` | Modo de calidad: `lossless` (predeterminado, exacto a nivel de bit) o `smart` (perceptual) |
| `--smart` | Atajo para `--mode smart` |
| `-p, --preset <PRESET>` | Nivel de esfuerzo: `fast`, `standard` (predeterminado) o `max` (activa Zopfli) |
| `-o, --output <DIR>` | Guardar archivos optimizados en `<DIR>` conservando la estructura relativa de carpetas |
| `--suffix <SUFFIX>` | Guardar copias en la misma carpeta con sufijo (p. ej., `--suffix _min` → `photo_min.png`) |
| `--trash` | Mover los originales a la Papelera de macOS antes del reemplazo atómico |
| `--backup-dir <DIR>` | Respaldar los originales en `<DIR>` antes del reemplazo atómico |
| `--keep-metadata` | Conservar todos los metadatos EXIF, XMP, IPTC y comentarios del editor |
| `--strip-icc` | Eliminar perfiles de color ICC incrustados (desactivado por defecto para proteger Display P3) |
| `-n, --dry-run` | Simular la optimización y mostrar ahorros sin tocar archivos en disco |
| `-j, --jobs <N>` | Número de hilos paralelos (predeterminado: núcleos lógicos − 1) |
| `--json` | Imprimir resumen final y resultados por archivo en formato JSON estructurado |

---

## Estructura del proyecto

```text
Pith/
├── Makefile           # Comandos unificados para compilación, pruebas y gestión de caché DerivedData
├── crates/
│   ├── pith-core/     # Detección de formatos, códecs sin pérdida/perceptuales, seguridad ICC/EXIF, E/S atómica, pool Rayon
│   └── pith-cli/      # CLI independiente `pith` y motor persistente de streaming NDJSON `--worker-json`
├── macos/
│   └── PithApp/       # Cliente nativo macOS SwiftUI + AppKit (con recursos .lproj en 8 idiomas)
├── scripts/
│   └── build-app.sh   # Compilación estática, generación de iconos, firma ad-hoc y auditoría dylib
├── SPEC.md            # Especificación técnica de arquitectura e IPC NDJSON
└── docs/              # Investigación UX, notas sobre casos límite de formatos y recursos visuales del README
```

Para consultar todos los detalles técnicos y el protocolo IPC NDJSON, revisa [SPEC.md](SPEC.md) y [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md).

## Licencia

Publicado bajo la [Licencia MIT](LICENSE).
