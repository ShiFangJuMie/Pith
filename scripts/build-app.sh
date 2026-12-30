#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
FINAL_APP_BUNDLE="${DIST_DIR}/Pith.app"
INSTALL_APP_BUNDLE="/Applications/Pith.app"
INSTALL_TO_APPLICATIONS=1

for arg in "$@"; do
    case "$arg" in
        --no-install)
            INSTALL_TO_APPLICATIONS=0
            ;;
        *)
            echo "Unknown option: $arg (supported: --no-install)" >&2
            exit 2
            ;;
    esac
done
if [[ "${PITH_NO_INSTALL:-0}" == "1" ]]; then
    INSTALL_TO_APPLICATIONS=0
fi

# Keep heavy compiler caches (~300 MB of Rust rlibs & macOS SDK .pcm modules) in ~/Library/Caches
# (just like Xcode DerivedData), keeping the project repo directory under ~5 MB with fast incremental builds.
BUILD_CACHE_ROOT="${PITH_BUILD_CACHE_DIR:-${HOME}/Library/Caches/Pith-Build}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-${BUILD_CACHE_ROOT}/cargo-target}"
SWIFT_SCRATCH_DIR="${PITH_SWIFT_SCRATCH_DIR:-${BUILD_CACHE_ROOT}/swift-build}"
mkdir -p "${CARGO_TARGET_DIR}" "${SWIFT_SCRATCH_DIR}"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pith-stage.XXXXXX")"
APP_BUNDLE="${STAGE_DIR}/Pith.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
HELPERS_DIR="${CONTENTS_DIR}/Helpers"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

cleanup() {
    rm -rf "${STAGE_DIR}" "${TMP_ICON_ROOT:-}" "${APPS_STAGE:-}"
}
trap cleanup EXIT

echo "==> [1/6] Building Rust release engine (pith)..."
cargo build --release --manifest-path "${ROOT_DIR}/Cargo.toml" -p pith-cli

echo "==> [2/6] Building native macOS SwiftUI/AppKit client (PithApp)..."
swift build -c release --package-path "${ROOT_DIR}/macos/PithApp" --scratch-path "${SWIFT_SCRATCH_DIR}"
SWIFT_BIN_DIR="$(swift build -c release --package-path "${ROOT_DIR}/macos/PithApp" --scratch-path "${SWIFT_SCRATCH_DIR}" --show-bin-path)"

# Shield compiler cache directories from macOS Spotlight indexing and Time Machine backup I/O churn
for cache_dir in "${BUILD_CACHE_ROOT}" "${CARGO_TARGET_DIR}" "${SWIFT_SCRATCH_DIR}" "${DIST_DIR}"; do
    if [[ -d "${cache_dir}" ]]; then
        touch "${cache_dir}/.metadata_never_index" 2>/dev/null || true
        if [[ ! -f "${cache_dir}/CACHEDIR.TAG" ]]; then
            printf "Signature: 8a477f597d28d172789f06886806bc55\n" > "${cache_dir}/CACHEDIR.TAG" 2>/dev/null || true
        fi
        if command -v tmutil >/dev/null 2>&1; then
            tmutil addexclusion "${cache_dir}" >/dev/null 2>&1 || true
        fi
    fi
done

echo "==> [3/6] Assembling Pith.app bundle..."
mkdir -p "${DIST_DIR}" "${MACOS_DIR}" "${HELPERS_DIR}" "${RESOURCES_DIR}"

cp "${ROOT_DIR}/macos/PithApp/Info.plist" "${CONTENTS_DIR}/Info.plist"
printf "APPL????" > "${CONTENTS_DIR}/PkgInfo"

cp "${SWIFT_BIN_DIR}/PithApp" "${MACOS_DIR}/PithApp"
cp "${CARGO_TARGET_DIR}/release/pith" "${HELPERS_DIR}/pith"

chmod 755 "${MACOS_DIR}/PithApp" "${HELPERS_DIR}/pith"
strip -x "${MACOS_DIR}/PithApp" 2>/dev/null || true

echo "==> [4/6] Generating native AppIcon.icns..."
TMP_ICON_ROOT="$(mktemp -d)"
ICONSET_DIR="${TMP_ICON_ROOT}/AppIcon.iconset"
swift "${ROOT_DIR}/scripts/generate-icon.swift" "${ICONSET_DIR}"
if command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"
fi

echo "==> [5/6] Ad-hoc signing and verifying Pith.app..."
codesign --force --sign - "${HELPERS_DIR}/pith"
codesign --force --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

OLD_APP_TRASH="${DIST_DIR}/.Pith.app.old.$$"
if [[ -d "${FINAL_APP_BUNDLE}" ]]; then
    mv "${FINAL_APP_BUNDLE}" "${OLD_APP_TRASH}"
fi
mv "${APP_BUNDLE}" "${FINAL_APP_BUNDLE}"
rm -rf "${OLD_APP_TRASH}"
APP_BUNDLE="${FINAL_APP_BUNDLE}"
HELPERS_DIR="${APP_BUNDLE}/Contents/Helpers"
MACOS_DIR="${APP_BUNDLE}/Contents/MacOS"

echo ""
echo "--- Dynamic Library Audit (otool -L) ---"
echo "[Helpers/pith]"
otool -L "${HELPERS_DIR}/pith"
if otool -L "${HELPERS_DIR}/pith" | grep -E '/opt/homebrew|/usr/local'; then
    echo "ERROR: Helpers/pith contains non-portable Homebrew dynamic library links!" >&2
    exit 1
fi

echo "[MacOS/PithApp]"
otool -L "${MACOS_DIR}/PithApp"

APP_KB="$(du -sk "${APP_BUNDLE}" | awk '{print $1}')"
APP_HUMAN="$(du -sh "${APP_BUNDLE}" | awk '{print $1}')"
MAX_KB=$((15 * 1024))

if (( APP_KB >= MAX_KB )); then
    echo "ERROR: Bundle size (${APP_KB} KB) exceeds 15 MB target!" >&2
    exit 1
fi

INSTALLED_NOTE="(skipped via --no-install)"
if (( INSTALL_TO_APPLICATIONS == 1 )); then
    echo ""
    echo "==> [6/6] Installing Pith.app to /Applications..."
    if [[ -w "/Applications" ]]; then
        APPS_STAGE="/Applications/.Pith.app.staging.$$"
        APPS_OLD="/Applications/.Pith.app.old.$$"
        rm -rf "${APPS_STAGE}" "${APPS_OLD}"
        ditto "${APP_BUNDLE}" "${APPS_STAGE}"
        codesign --verify --deep --strict "${APPS_STAGE}"
        if [[ -d "${INSTALL_APP_BUNDLE}" ]]; then
            mv "${INSTALL_APP_BUNDLE}" "${APPS_OLD}"
        fi
        mv "${APPS_STAGE}" "${INSTALL_APP_BUNDLE}"
        rm -rf "${APPS_OLD}"
        APPS_STAGE=""

        LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        if [[ -x "${LSREGISTER}" ]]; then
            "${LSREGISTER}" -f "${INSTALL_APP_BUNDLE}" >/dev/null 2>&1 || true
        fi
        INSTALLED_NOTE="${INSTALL_APP_BUNDLE}"
    else
        echo "WARNING: /Applications is not writable by current user; kept build at ${APP_BUNDLE}" >&2
        INSTALLED_NOTE="not writable (see ${APP_BUNDLE})"
    fi
fi

echo ""
echo "=========================================="
echo "Built:     ${APP_BUNDLE}"
echo "Installed: ${INSTALLED_NOTE}"
echo "Size:      ${APP_HUMAN} (${APP_KB} KB)"
echo "=========================================="
