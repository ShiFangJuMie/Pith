#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
FINAL_APP_BUNDLE="${DIST_DIR}/Pith.app"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pith-stage.XXXXXX")"
APP_BUNDLE="${STAGE_DIR}/Pith.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
HELPERS_DIR="${CONTENTS_DIR}/Helpers"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

cleanup() {
    rm -rf "${STAGE_DIR}" "${TMP_ICON_ROOT:-}"
}
trap cleanup EXIT

echo "==> [1/5] Building Rust release engine (pith)..."
cargo build --release --manifest-path "${ROOT_DIR}/Cargo.toml" -p pith-cli

echo "==> [2/5] Building native macOS SwiftUI/AppKit client (PithApp)..."
swift build -c release --package-path "${ROOT_DIR}/macos/PithApp"
SWIFT_BIN_DIR="$(swift build -c release --package-path "${ROOT_DIR}/macos/PithApp" --show-bin-path)"

echo "==> [3/5] Assembling Pith.app bundle..."
mkdir -p "${DIST_DIR}" "${MACOS_DIR}" "${HELPERS_DIR}" "${RESOURCES_DIR}"

cp "${ROOT_DIR}/macos/PithApp/Info.plist" "${CONTENTS_DIR}/Info.plist"
printf "APPL????" > "${CONTENTS_DIR}/PkgInfo"

cp "${SWIFT_BIN_DIR}/PithApp" "${MACOS_DIR}/PithApp"
cp "${ROOT_DIR}/target/release/pith" "${HELPERS_DIR}/pith"

chmod 755 "${MACOS_DIR}/PithApp" "${HELPERS_DIR}/pith"
strip -x "${MACOS_DIR}/PithApp" 2>/dev/null || true

echo "==> [4/5] Generating native AppIcon.icns..."
TMP_ICON_ROOT="$(mktemp -d)"
ICONSET_DIR="${TMP_ICON_ROOT}/AppIcon.iconset"
swift "${ROOT_DIR}/scripts/generate-icon.swift" "${ICONSET_DIR}"
if command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"
fi

echo "==> [5/5] Ad-hoc signing and verifying Pith.app..."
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

echo ""
echo "=========================================="
echo "Built: ${APP_BUNDLE}"
echo "Total Bundle Size: ${APP_HUMAN} (${APP_KB} KB)"
echo "=========================================="

if (( APP_KB >= MAX_KB )); then
    echo "ERROR: Bundle size (${APP_KB} KB) exceeds 15 MB target!" >&2
    exit 1
fi
