<div align="center">
  <img src="docs/assets/logo.png" width="112" height="112" alt="Pith App Icon" />
  <h1>Pith</h1>
  <p><strong>Optimiseur d’images par lots natif macOS, minimaliste, 100 % hors ligne et fidèle aux couleurs Display P3</strong></p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-000000?style=flat-square&logo=apple" alt="Platform: macOS 26+" />
    <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI + AppKit" />
    <img src="https://img.shields.io/badge/engine-Rust%20(Static)-DEA584?style=flat-square&logo=rust&logoColor=black" alt="Rust Static Engine" />
    <img src="https://img.shields.io/badge/bundle-~3.7%20MB-34C759?style=flat-square" alt="Bundle Size ~3.7 MB" />
    <img src="https://img.shields.io/badge/i18n-8%20Languages-FF9F0A?style=flat-square" alt="8 Languages" />
    <img src="https://img.shields.io/badge/privacy-100%25%20Offline-5E5CE6?style=flat-square" alt="100% Offline" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License" /></a>
  </p>
  <p><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.de.md">Deutsch</a> · <strong>Français</strong> · <a href="README.es.md">Español</a></p>
</div>

**Pith** est un optimiseur d’images par lots natif pour macOS, minimaliste, 100 % hors ligne et respectueux de la colorimétrie. Conçu autour d’une **interface native SwiftUI + AppKit Liquid Glass** couplée à un **moteur de compression Rust unique lié statiquement**, l’ensemble du paquet `.app` ne pèse que **`~3,7 Mo`** sans aucune dépendance dynamique externe, aucun accès réseau et aucune télémétrie.

---

## Captures d’écran

<p align="center">
  <img src="docs/assets/screenshot-grid-en.png" width="100%" alt="Pith Présentation par grille Retina" />
  <br />
  <sub><strong>Présentation par grille Retina accélérée matériellement</strong> — Optimisation par lots PNG, JPEG, WebP et SVG avec badges de gain instantanés</sub>
</p>

<p align="center">
  <img src="docs/assets/screenshot-compare-en.png" width="100%" alt="Pith Inspecteur comparatif Avant/Après" />
  <br />
  <sub><strong>Comparateur plein écran Avant / Après à curseur</strong> — Zoom pixel 1× / 2× / 4×, déplacement panoramique et préservation Display P3</sub>
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-estimate-en.png" width="100%" alt="Estimation de taille en moins de 2 ms" />
      <br />
      <sub><strong>Estimation de taille en &lt; 2 ms</strong> &amp; modes d’enregistrement transparents</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/screenshot-workspace-en.png" width="100%" alt="Présentation compacte de la file par liste" />
      <br />
      <sub><strong>Vue en liste compacte</strong> — Glissez directement les fichiers vers le Finder, Lark ou Figma</sub>
    </td>
  </tr>
</table>

---

## Fonctionnalités clés

- **Moteur de compression double mode (Perceptuel intelligent + Sans perte au bit près)**
  - **Perceptuel intelligent (`smart`)** : Compression perceptuelle hors ligne équivalente ou supérieure à TinyPNG — PNG combine la quantification de palette OKLab `libimgquant` v3 et l’encodage en deux passes `oxipng` / `Zopfli` (`65 % à 85 %` de réduction sur les captures d’écran et visuels courants) ; JPEG applique un encodage progressif perceptuel ; WebP utilise l’encodage chromatique haute fidélité Sharp-YUV.
  - **Sans perte exact (`lossless`)** : Sortie 100 % identique au pixel près — PNG garantit une empreinte SHA-256 RGBA strictement identique (et protège les images Display P3 vraies couleurs contre toute indexation destructive) ; JPEG s’appuie sur `libjpeg-turbo` v3 `tj3Transform` pour optimiser les tables Huffman / Progressives et pivoter les blocs DCT sans jamais décoder ni requantifier les pixels ; WebP sans perte recompresse via `VP8L exact=1` ; SVG nettoie commentaires, métadonnées d’éditeurs et espaces superflus sans altérer le rendu.
  - **Fidélité grand gamut Display P3** : Les profils ICC intégrés sont conservés par défaut dans tous les formats — aucune dérive colorimétrique sur les captures Retina Mac ni sur les maquettes.
- **Estimation de taille avant compression en moins de 2 ms**
  - La feuille de confirmation analyse la structure des en-têtes sans décoder l’intégralité des pixels (PNG `IHDR`/`PLTE` + micro-échantillonnage de complexité `84×84`, inférence de qualité JPEG via la table `DQT` de `64` octets, en-têtes RIFF WebP et analyse d’octets redondants SVG), prédisant la plage de taille finale en `< 2 ms` avec recalcul instantané au changement de profil.
- **Inspecteur Avant / Après plein écran à rideau glissant**
  - Double-cliquez sur un élément ou cliquez sur **Compare** pour ouvrir une vue comparative interactive façon Pixelcut avec zoom au pixel `1× / 2× / 4×` et panoramique. Même en mode **Remplacer l’original**, Pith conserve un instantané temporaire durant la session (automatiquement nettoyé à la fermeture).
- **Flux de travail 100 % natif macOS**
  - Glisser-déposer dans la fenêtre, **dépôt direct de fichiers ou dossiers sur l’icône du Dock**, `⌘V` pour coller et compresser une capture du presse-papiers, `⌘C` pour copier l’image optimisée, ou **glisser directement une ligne ou vignette vers le Finder, Lark ou Figma**.
  - Bascule instantanée entre **Présentation par liste** et **Présentation par grille Retina** accélérée via `ImageIO`, avec recherche dans l’historique et nettoyage des entrées introuvables.
  - **Localisation native en 8 langues** : Prise en charge intégrée de **English, 简体中文, 繁體中文, 日本語, 한국어, Deutsch, Français et Español** — suit automatiquement la langue système de macOS avec changement instantané sans redémarrage dans **Réglages → Général**.
- **Remplacement atomique sûr & zéro trou noir de stockage caché**
  - Trois modes transparents : **Copie `_min` dans le même dossier**, **Enregistrer dans un dossier choisi** et **Remplacer l’original**.
  - Chaque écriture respecte un pipeline atomique strict : fichier temporaire dans le même répertoire → `fsync` → vérification `new_size < original_size` (sinon abandon et marquage `skipped` sans toucher à l’original) → `rename` atomique.
  - **Aucun gonflement caché du disque** : Pith n’écrit jamais de sauvegardes cachées dans `~/Library/Application Support`. En mode remplacement, les originaux sont placés par défaut dans la **Corbeille macOS** (avec annulation `⌘Z`) ou dans un dossier de sauvegarde visible choisi par l’utilisateur.

---

## Formats pris en charge & stratégie

Les formats sont identifiés par leurs octets magiques (Magic Bytes) et leur structure de conteneur plutôt que par la seule extension du fichier :

| Format | Mode intelligent (`smart`) | Mode sans perte (`lossless`) | Sécurité couleurs & métadonnées |
| :--- | :--- | :--- | :--- |
| **PNG / APNG** | Quantification OKLab `libimgquant` v3 + `oxipng` / `Zopfli` | Recherche de filtres `oxipng`, réduction sans perte, `libdeflater` / `Zopfli` (préserve les animations APNG) | Conserve `iCCP`, `sRGB`, `gAMA`, `cHRM`, `cICP`, `pHYs` ; supprime `eXIf` et blocs texte redondants |
| **JPEG** | Ré-encodage progressif perceptuel avec tables chroma/Huffman optimisées | `libjpeg-turbo` `tj3Transform` DCT purement sans perte & compétition Baseline/Progressive (zéro requantification) | Conserve `APP2 ICC_PROFILE` ; applique la rotation orthogonale EXIF sans perte avant nettoyage EXIF |
| **WebP** | Encodage perceptuel Sharp-YUV / optimisation du conteneur | Recompression `libwebp` `VP8L exact=1` (préserve le RVB transparent) ; nettoyage métadonnées seul sur `VP8` | Conserve le bloc `ICCP` ; préserve l’orientation EXIF si le flux ne peut être pivoté sans perte |
| **SVG** | Compactage structurel XML et numérique des tracés | Nettoyage XML sans perte des commentaires, `<metadata>` et attributs privés Inkscape/Illustrator/Sketch | Préserve `<style>`, les `id` référencés, `viewBox` et la sémantique exacte du rendu |

---

## Compilation depuis les sources

### Prérequis

- **macOS 26+** (Apple Silicon, chaîne d’outils Xcode / Swift 6.2)
- **Chaîne d’outils Rust** (Rust 2024 Edition / `cargo`)
- Bibliothèques C statiques utilisées **uniquement à la compilation** (liées statiquement dans `pith`, de sorte que l’application `.app` finale n’a aucune dépendance Homebrew à l’exécution) :
  ```bash
  brew install jpeg-turbo webp
  ```

### Compilation & installation

```bash
# Compilation Release incrémentale (Apple Silicon arm64) + déploiement automatique dans /Applications/Pith.app
make build

# Exécuter la suite complète de tests sans perte et d’intégration CLI / worker NDJSON
make test

# Compiler uniquement dans ./dist/Pith.app sans modifier /Applications
make build-only

# Nettoyage optionnel des caches externes Xcode DerivedData lors d’un archivage à froid
make clean-derived
```

---

## Outil en ligne de commande (`pith`)

`Pith.app/Contents/Helpers/pith` (ou `target/release/pith`) fonctionne également comme un optimiseur CLI autonome multithread :

```bash
# Mode perceptuel intelligent (niveau TinyPNG), création de copies avec suffixe `_min`
pith --smart --suffix _min ./screenshots ./poster.png

# Mode strictement sans perte (par défaut), remplacement sur place avec envoi des originaux dans la Corbeille
pith --mode lossless --trash ./assets

# Simulation à blanc pour mesurer les octets économisables sans modifier aucun fichier
pith --smart --dry-run ./assets

# Effort maximal (active Zopfli) vers un dossier cible avec rapport JSON structuré
pith --preset max --output ./dist-assets --json ./assets
```

### Options CLI

| Option | Description |
| :--- | :--- |
| `-m, --mode <MODE>` | Mode de qualité : `lossless` (défaut, exact au bit près) ou `smart` (perceptuel) |
| `--smart` | Raccourci pour `--mode smart` |
| `-p, --preset <PRESET>` | Niveau d’effort : `fast`, `standard` (défaut) ou `max` (active Zopfli) |
| `-o, --output <DIR>` | Écrire les fichiers optimisés dans `<DIR>` en conservant l’arborescence relative |
| `--suffix <SUFFIX>` | Créer des copies voisines avec suffixe (ex. `--suffix _min` → `photo_min.png`) |
| `--trash` | Déplacer les originaux dans la Corbeille macOS avant le remplacement atomique |
| `--backup-dir <DIR>` | Sauvegarder les originaux dans `<DIR>` avant le remplacement atomique |
| `--keep-metadata` | Conserver toutes les métadonnées EXIF, XMP, IPTC et commentaires |
| `--strip-icc` | Supprimer les profils ICC intégrés (désactivé par défaut pour protéger Display P3) |
| `-n, --dry-run` | Simuler l’optimisation et afficher les gains sans modifier le disque |
| `-j, --jobs <N>` | Nombre de threads parallèles (défaut : cœurs logiques − 1) |
| `--json` | Afficher le résumé final et le détail par fichier en JSON structuré |

---

## Structure du projet

```text
Pith/
├── Makefile           # Points d’entrée unifiés pour build, tests et gestion du cache DerivedData
├── crates/
│   ├── pith-core/     # Détection de format, codecs sans perte/perceptuels, sécurité ICC/EXIF, E/S atomiques, pool Rayon
│   └── pith-cli/      # CLI `pith` autonome & moteur de flux NDJSON persistant `--worker-json`
├── macos/
│   └── PithApp/       # Client macOS natif SwiftUI + AppKit (avec ressources .lproj en 8 langues)
├── scripts/
│   └── build-app.sh   # Compilation statique, génération d’icône, signature ad-hoc & audit dylib
├── SPEC.md            # Architecture technique & spécification IPC NDJSON
└── docs/              # Recherche UX, cas limites des formats d’image & ressources visuelles README
```

Pour plus de détails techniques sur l’architecture et le protocole IPC NDJSON, consultez [SPEC.md](SPEC.md) et [docs/UX_RESEARCH_AND_BLINDSPOTS.md](docs/UX_RESEARCH_AND_BLINDSPOTS.md).

## Licence

Distribué sous [licence MIT](LICENSE).
