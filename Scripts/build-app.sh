#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="SysInfoWiFi"
BUILD_CONFIG="${1:-release}"
UNIVERSAL=false
if [[ "${2:-}" == "--universal" || "${1:-}" == "--universal" ]]; then
    UNIVERSAL=true
    if [[ "${1:-}" == "--universal" ]]; then
        BUILD_CONFIG="release"
    fi
fi

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

EXTRA_FLAGS=()
if [[ -n "${SWIFT_BUILD_FLAGS:-}" ]]; then
    set -f
    read -ra EXTRA_FLAGS <<< "${SWIFT_BUILD_FLAGS}"
    set +f
fi

cd "${ROOT_DIR}"

# Generate AppIcon.icns if not already present
ICON_PATH="${ROOT_DIR}/Resources/AppIcon.icns"
if [[ ! -f "${ICON_PATH}" && -f "${ROOT_DIR}/Scripts/generate-icon.swift" ]]; then
    echo "Generating AppIcon.icns..."
    swift "${ROOT_DIR}/Scripts/generate-icon.swift" "${ROOT_DIR}"
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

if [[ "${UNIVERSAL}" == "true" ]]; then
    echo "Building ${APP_NAME} (${BUILD_CONFIG}, universal arm64 + x86_64)..."
    swift build -c "${BUILD_CONFIG}" --arch arm64 --arch x86_64 ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} --product "${APP_NAME}"
    BIN_DIR="$(swift build -c "${BUILD_CONFIG}" --arch arm64 --arch x86_64 ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} --show-bin-path)"
    BIN_PATH="${BIN_DIR}/${APP_NAME}"
else
    echo "Building ${APP_NAME} (${BUILD_CONFIG})..."
    swift build -c "${BUILD_CONFIG}" ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} --product "${APP_NAME}"
    BIN_DIR="$(swift build -c "${BUILD_CONFIG}" ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} --show-bin-path)"
    BIN_PATH="${BIN_DIR}/${APP_NAME}"
fi

if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "Assembling ${APP_BUNDLE}..."
cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
if [[ -f "${ICON_PATH}" ]]; then
    cp "${ICON_PATH}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi
printf "APPL????" > "${APP_BUNDLE}/Contents/PkgInfo"

echo "Signing ${APP_BUNDLE} (Hardened Runtime, identity: ${SIGN_IDENTITY})..."
codesign --force --options runtime --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"

echo "Built: ${APP_BUNDLE}"
echo "Run with: open \"${APP_BUNDLE}\""
