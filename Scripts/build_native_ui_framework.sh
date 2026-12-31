#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Volumes/XcodeDev/Applications/Xcode-26.6.0.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="/Volumes/XcodeDev/Applications/Xcode-26.6.0.app/Contents/Developer"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ARCH="${SAFARIUM_ARCH:-$(uname -m)}"
ABI_HEADER="${PROJECT_ROOT}/Sources/NativeChromiumABI/SafariumChromeABI.h"
BUILD_DIR="${PROJECT_ROOT}/build"
FRAMEWORK_OUT="${1:-${BUILD_DIR}/SafariumUI.framework}"

SDK_PATH="$(xcrun --show-sdk-path)"
SWIFTC="$(xcrun --find swiftc)"

echo "==> [SafariumUI.framework Build] SDK: ${SDK_PATH}"
echo "==> [SafariumUI.framework Build] Output: ${FRAMEWORK_OUT}"

if [[ ! -f "${ABI_HEADER}" ]]; then
  echo "ERROR: SafariumChromeABI.h not found at ${ABI_HEADER}" >&2
  exit 1
fi

# Collect all SwiftUI/Model/Theme/Chrome/Sidebar/StartPage/Settings/Engine sources,
# excluding CEF-specific entry point & adapter (replaced by NativeChromiumEngineAdapter + SafariumUIEntryPoint).
SWIFT_FILES=()
while IFS= read -r f; do
  case "$f" in
    */Sources/Safarium/App/SafariumApp.swift|*/Sources/Safarium/Engine/CEFEngineAdapter.swift)
      continue
      ;;
  esac
  SWIFT_FILES+=("$f")
done < <(find "${PROJECT_ROOT}/Sources/Safarium" -name '*.swift' -type f | sort)

if [[ ${#SWIFT_FILES[@]} -eq 0 ]]; then
  echo "ERROR: No Swift source files found under ${PROJECT_ROOT}/Sources/Safarium" >&2
  exit 1
fi

mkdir -p "${BUILD_DIR}"
rm -rf "${FRAMEWORK_OUT}"
mkdir -p "${FRAMEWORK_OUT}/Versions/A/Resources"

DYLIB_PATH="${FRAMEWORK_OUT}/Versions/A/SafariumUI"

echo "==> Compiling ${#SWIFT_FILES[@]} Swift files into SafariumUI.framework (${ARCH} macOS 26.0)..."
"${SWIFTC}" \
  -target "${ARCH}-apple-macosx26.0" \
  -sdk "${SDK_PATH}" \
  -O \
  -whole-module-optimization \
  -num-threads 6 \
  -parse-as-library \
  -emit-library \
  -DSAFARIUM_NATIVE_FRAMEWORK \
  -module-name SafariumUI \
  -import-objc-header "${ABI_HEADER}" \
  -Xcc -I"${PROJECT_ROOT}/Sources/NativeChromiumABI" \
  "${SWIFT_FILES[@]}" \
  -Xlinker -install_name -Xlinker "@rpath/SafariumUI.framework/Versions/A/SafariumUI" \
  -framework AppKit \
  -framework Cocoa \
  -framework Foundation \
  -framework SwiftUI \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework UniformTypeIdentifiers \
  -framework Security \
  -framework Combine \
  -o "${DYLIB_PATH}"

cat > "${FRAMEWORK_OUT}/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>SafariumUI</string>
    <key>CFBundleIdentifier</key>
    <string>com.milo.SafariumUI</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SafariumUI</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>26.0</string>
    <key>CFBundleVersion</key>
    <string>2600</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
</dict>
</plist>
PLIST

ln -sfn A "${FRAMEWORK_OUT}/Versions/Current"
ln -sfn Versions/Current/SafariumUI "${FRAMEWORK_OUT}/SafariumUI"
ln -sfn Versions/Current/Resources "${FRAMEWORK_OUT}/Resources"

echo "==> Ad-hoc signing ${FRAMEWORK_OUT}..."
codesign --force --sign - "${FRAMEWORK_OUT}"
codesign --verify --strict "${FRAMEWORK_OUT}"

echo "==> Verifying exported C ABI symbol (SafariumUIEntryPoint)..."
nm -gU "${DYLIB_PATH}" | grep -E "SafariumUIEntryPoint"

echo "==> BUILD SUCCEEDED: ${FRAMEWORK_OUT}"
