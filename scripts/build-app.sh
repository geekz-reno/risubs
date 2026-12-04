#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Risubs"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"
INSTALL_FLAG="${1:-}"

cd "${ROOT_DIR}"

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

echo "Building release binary..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/RisubsApp"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/RisubsApp"
chmod +x "${APP_BUNDLE}/Contents/MacOS/RisubsApp"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "${TMP_ROOT}"' EXIT
ICONSET_DIR="${TMP_ROOT}/AppIcon.iconset"

swift "${ROOT_DIR}/scripts/generate-icon.swift" "${ICONSET_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

echo "Applying ad-hoc signature..."
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "Built ${APP_BUNDLE}"

if [[ "${INSTALL_FLAG}" == "--install" ]]; then
    TARGET="/Applications/${APP_NAME}.app"
    echo "Installing to ${TARGET}..."
    rm -rf "${TARGET}"
    cp -R "${APP_BUNDLE}" "${TARGET}"
    echo "Installed ${TARGET}"
fi
