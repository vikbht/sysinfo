#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="SysInfoWiFi"
BUILD_CONFIG="${1:-release}"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
EXTRA_FLAGS=()
if [[ -n "${SWIFT_BUILD_FLAGS:-}" ]]; then
    set -f
    read -ra EXTRA_FLAGS <<< "${SWIFT_BUILD_FLAGS}"
    set +f
fi

echo "Building ${APP_NAME} (${BUILD_CONFIG})..."
cd "${ROOT_DIR}"
swift build -c "${BUILD_CONFIG}" "${EXTRA_FLAGS[@]}" --product "${APP_NAME}"

BIN_DIR="$(swift build -c "${BUILD_CONFIG}" "${EXTRA_FLAGS[@]}" --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_NAME}"

if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
printf "APPL????" > "${APP_BUNDLE}/Contents/PkgInfo"

echo "Ad-hoc signing ${APP_BUNDLE} with Hardened Runtime..."
codesign --force --options runtime --sign - "${APP_BUNDLE}"

echo "Built: ${APP_BUNDLE}"
echo "Run with: open \"${APP_BUNDLE}\""
