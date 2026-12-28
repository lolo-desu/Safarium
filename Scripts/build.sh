#!/usr/bin/env bash
set -euo pipefail

export DEVELOPER_DIR="/Volumes/XcodeDev/Applications/Xcode-26.6.0.app/Contents/Developer"

PROJECT_ROOT="/Volumes/XcodeDev/Projects/Safarium"
if [[ -d "${PROJECT_ROOT}/ThirdParty/cef-proprietary/current/Release/Chromium Embedded Framework.framework" ]]; then
  CEF_ROOT="${PROJECT_ROOT}/ThirdParty/cef-proprietary/current"
  WRAPPER_DIR="${PROJECT_ROOT}/ThirdParty/cef-proprietary/build_wrapper"
else
  CEF_ROOT="${PROJECT_ROOT}/ThirdParty/cef/current"
  WRAPPER_DIR="${PROJECT_ROOT}/ThirdParty/cef/build_wrapper"
fi
WRAPPER_LIB="${WRAPPER_DIR}/libcef_dll_wrapper.a"
BUILD_DIR="${PROJECT_ROOT}/build"
OBJ_DIR="${BUILD_DIR}/obj"
APP_BUNDLE="${1:-/Applications/Safarium.app}"

SDK_PATH="$(xcrun --show-sdk-path)"
CLANGXX="$(xcrun --find clang++)"
SWIFTC="$(xcrun --find swiftc)"

echo "==> [Safarium Build] SDK: ${SDK_PATH}"
echo "==> [Safarium Build] Target: ${APP_BUNDLE}"

if [[ ! -d "${CEF_ROOT}/Release/Chromium Embedded Framework.framework" ]]; then
  echo "ERROR: CEF framework not found at ${CEF_ROOT}/Release/Chromium Embedded Framework.framework" >&2
  exit 1
fi

if [[ ! -f "${WRAPPER_LIB}" ]]; then
  echo "ERROR: libcef_dll_wrapper.a not found at ${WRAPPER_LIB}" >&2
  exit 1
fi

mkdir -p "${OBJ_DIR}" "${BUILD_DIR}"

# 1. Generate Safarium.icns if needed
ICNS_PATH="${PROJECT_ROOT}/Resources/Safarium.icns"
if [[ ! -f "${ICNS_PATH}" || "${PROJECT_ROOT}/Resources/generate_icon.swift" -nt "${ICNS_PATH}" ]]; then
  echo "==> Generating Safarium.icns..."
  swift "${PROJECT_ROOT}/Resources/generate_icon.swift" "${ICNS_PATH}"
fi

# 2. Compile Objective-C++ CEFBridge objects
COMMON_CXX_FLAGS=(
  -arch x86_64
  -mmacosx-version-min=14.0
  -isysroot "${SDK_PATH}"
  -I"${CEF_ROOT}"
  -I"${CEF_ROOT}/include"
  -I"${PROJECT_ROOT}/Sources/CEFBridge"
  -DNDEBUG
  -O2
  -std=c++20
  -fobjc-arc
  -fobjc-call-cxx-cdtors
  -fno-strict-aliasing
  -fno-exceptions
  -fno-rtti
  -Wno-deprecated-declarations
  -Wno-unused-parameter
)

echo "==> Compiling Sources/CEFBridge/TrackerBlocker.mm..."
"${CLANGXX}" "${COMMON_CXX_FLAGS[@]}" -x objective-c++ \
  -c "${PROJECT_ROOT}/Sources/CEFBridge/TrackerBlocker.mm" \
  -o "${OBJ_DIR}/TrackerBlocker.o"

echo "==> Compiling Sources/CEFBridge/CEFBridgeEngine.mm..."
"${CLANGXX}" "${COMMON_CXX_FLAGS[@]}" -x objective-c++ \
  -c "${PROJECT_ROOT}/Sources/CEFBridge/CEFBridgeEngine.mm" \
  -o "${OBJ_DIR}/CEFBridgeEngine.o"

# 3. Compile & link CEF Helper executable
echo "==> Building Safarium Helper binary..."
HELPER_BIN="${BUILD_DIR}/SafariumHelper"
"${CLANGXX}" "${COMMON_CXX_FLAGS[@]}" -x objective-c++ \
  -c "${PROJECT_ROOT}/Sources/CEFBridge/SafariumHelperMain.mm" \
  -o "${OBJ_DIR}/SafariumHelperMain.o"

"${CLANGXX}" \
  -arch x86_64 \
  -mmacosx-version-min=14.0 \
  -isysroot "${SDK_PATH}" \
  "${OBJ_DIR}/SafariumHelperMain.o" \
  "${WRAPPER_LIB}" \
  -framework AppKit \
  -framework Cocoa \
  -framework Foundation \
  -framework CoreFoundation \
  -framework CoreGraphics \
  -framework Security \
  -lpthread \
  -Wl,-rpath,@executable_path/../../../../Frameworks \
  -o "${HELPER_BIN}"

# 4. Discover & compile all Swift sources in Sources/Safarium/
SWIFT_FILES=()
while IFS= read -r f; do
  SWIFT_FILES+=("$f")
done < <(find "${PROJECT_ROOT}/Sources/Safarium" -name '*.swift' -type f | sort)

if [[ ${#SWIFT_FILES[@]} -eq 0 ]]; then
  echo "ERROR: No Swift source files found under ${PROJECT_ROOT}/Sources/Safarium" >&2
  exit 1
fi

echo "==> Compiling ${#SWIFT_FILES[@]} Swift source files + linking Safarium..."
MAIN_BIN="${BUILD_DIR}/Safarium"

"${SWIFTC}" \
  -target x86_64-apple-macosx26.0 \
  -sdk "${SDK_PATH}" \
  -O \
  -parse-as-library \
  -module-name Safarium \
  -import-objc-header "${PROJECT_ROOT}/Sources/CEFBridge/CEFBridge.h" \
  -Xcc -I"${PROJECT_ROOT}/Sources/CEFBridge" \
  "${SWIFT_FILES[@]}" \
  "${OBJ_DIR}/TrackerBlocker.o" \
  "${OBJ_DIR}/CEFBridgeEngine.o" \
  "${WRAPPER_LIB}" \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -Xlinker -ObjC \
  -framework AppKit \
  -framework Cocoa \
  -framework Foundation \
  -framework SwiftUI \
  -framework QuartzCore \
  -framework CoreGraphics \
  -framework UniformTypeIdentifiers \
  -framework Security \
  -framework Combine \
  -lc++ \
  -lpthread \
  -o "${MAIN_BIN}"

# 5. Assemble .app bundle
echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" \
         "${APP_BUNDLE}/Contents/Resources" \
         "${APP_BUNDLE}/Contents/Frameworks"

cp "${MAIN_BIN}" "${APP_BUNDLE}/Contents/MacOS/Safarium"
cp "${PROJECT_ROOT}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
cp "${ICNS_PATH}" "${APP_BUNDLE}/Contents/Resources/Safarium.icns"

echo "==> Embedding Chromium Embedded Framework.framework..."
ditto "${CEF_ROOT}/Release/Chromium Embedded Framework.framework" \
      "${APP_BUNDLE}/Contents/Frameworks/Chromium Embedded Framework.framework"

# 6. Create all 5 required macOS CEF Helper apps
create_helper() {
  local suffix="$1"
  local id_suffix="$2"
  local helper_name="Safarium Helper${suffix}"
  local helper_app="${APP_BUNDLE}/Contents/Frameworks/${helper_name}.app"
  local bundle_id="com.milo.Safarium.helper${id_suffix}"

  mkdir -p "${helper_app}/Contents/MacOS"
  cp "${HELPER_BIN}" "${helper_app}/Contents/MacOS/${helper_name}"
  sed -e "s|__HELPER_NAME__|${helper_name}|g" \
      -e "s|__HELPER_BUNDLE_ID__|${bundle_id}|g" \
      "${PROJECT_ROOT}/Resources/Helper-Info.plist" \
      > "${helper_app}/Contents/Info.plist"
}

echo "==> Creating 5 CEF Helper bundles..."
create_helper "" ""
create_helper " (GPU)" ".gpu"
create_helper " (Renderer)" ".renderer"
create_helper " (Plugin)" ".plugin"
create_helper " (Alerts)" ".alerts"

# 7. Ad-hoc sign inside-out (nested frameworks & helpers first, outer app last)
echo "==> Ad-hoc code signing ${APP_BUNDLE}..."
CEF_FW="${APP_BUNDLE}/Contents/Frameworks/Chromium Embedded Framework.framework"
if [[ -d "${CEF_FW}/Versions/A/Libraries" ]]; then
  find "${CEF_FW}/Versions/A/Libraries" -type f -name '*.dylib' -exec codesign --force --sign - {} \;
elif [[ -d "${CEF_FW}/Libraries" ]]; then
  find -L "${CEF_FW}/Libraries" -type f -name '*.dylib' -exec codesign --force --sign - {} \;
fi
codesign --force --sign - "${CEF_FW}"

for suffix in "" " (GPU)" " (Renderer)" " (Plugin)" " (Alerts)"; do
  codesign --force --sign - "${APP_BUNDLE}/Contents/Frameworks/Safarium Helper${suffix}.app"
done

codesign --force --deep --sign - "${APP_BUNDLE}"

echo "==> Verifying code signature..."
codesign --verify --deep --strict "${APP_BUNDLE}" || echo "WARNING: codesign strict verify returned non-zero (expected for some ad-hoc CEF bundles)"

echo "==> BUILD SUCCEEDED: ${APP_BUNDLE}"
