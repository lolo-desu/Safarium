# Safarium

A pixel-accurate **macOS 26 (Tahoe) Safari** experience powered by **native Chromium `159.0.8154.112`** (based on Helium) and **100% native macOS 26 SwiftUI Liquid Glass (`SafariumUI.framework`)**.

## Architecture

- **Native Chromium Engine (`chromium/`)**: Full `//chrome` build with `proprietary_codecs=true`, `ffmpeg_branding="Chrome"`, `enable_widevine=true`, native Chrome Web Store extensions & `chrome.action` popups, macOS 26 overlay scrollbars, Safari-styled DevTools, and native Safari-style Separate-Space HTML5 video fullscreen with 200Hz CoreAnimation zoom and frosted blurred Desktop 1 placeholder (`点按以退出全屏幕`).
- **Native SwiftUI Chrome (`Sources/Safarium/`)**: Pure macOS 26 `.glassEffect()` / `GlassEffectContainer` / AppKit `NSGlassEffectView` UI compiled into `SafariumUI.framework` and loaded via the C99 ABI (`Sources/NativeChromiumABI/SafariumChromeABI.h`, `_SafariumUIEntryPoint`).

## Repository Layout

```text
Safarium/
├── Sources/
│   ├── NativeChromiumABI/    # C99 ABI header & modulemap
│   └── Safarium/             # SwiftUI Liquid Glass UI (Toolbar, Tabs, Sidebar, StartPage, Settings, Overlays)
├── Resources/                # App icon (Safarium.icns) & resources
├── Scripts/
│   └── build_native_ui_framework.sh  # Portable arm64 / x86_64 SafariumUI.framework build script
├── chromium/                 # Chromium 159 + Helium + Safarium bridge patches & build scripts
└── docs/                     # Native macOS 26 Safari metrology & reference captures
```

## Build on Any Mac (Apple Silicon `arm64` or Intel `x86_64`)

### Prerequisites
- macOS 26 SDK / Xcode 26 (`xcode-select` pointing to full Xcode.app)
- Python 3.11+ (`requests`, `Pillow`), `zstd`, `quilt`, `greadlink` (via Homebrew `brew install zstd quilt coreutils` or local binaries)
- ~80 GB free disk space, 16+ GB RAM

### 1. Build `SafariumUI.framework` (~45 seconds)
Automatically builds for your host architecture (`arm64` on Apple Silicon, `x86_64` on Intel; override with `SAFARIUM_ARCH=arm64` or `SAFARIUM_ARCH=x86_64`):

```zsh
./Scripts/build_native_ui_framework.sh
```

Output: `build/SafariumUI.framework`

### 2. Build Native Chromium 159 (`chromium/`)
```zsh
cd chromium
python3 -m venv .venv && .venv/bin/pip install requests Pillow
# Follow chromium/build.py to fetch Chromium 159 tarballs, apply Helium + Safarium patches, and build //chrome
# Recommended local GN flags (fast, low RAM/disk):
#   is_debug=false is_official_build=false is_component_build=false
#   dcheck_always_on=false symbol_level=0 blink_symbol_level=0 v8_symbol_level=0
#   proprietary_codecs=true ffmpeg_branding="Chrome" enable_widevine=true
#   target_cpu="arm64"   # or "x64"
```

### 3. Inject `SafariumUI.framework` & Sign `Safarium.app`
```zsh
cp -R chromium/build/src/out/Default/Helium.app build/Safarium.app
rm -rf build/Safarium.app/Contents/Frameworks/SafariumUI.framework
cp -R build/SafariumUI.framework build/Safarium.app/Contents/Frameworks/
codesign --force --deep --sign - build/Safarium.app
codesign --verify --deep --strict build/Safarium.app
```

> **Runtime Flags**:
> - Default: automatically loads `Contents/Frameworks/SafariumUI.framework/SafariumUI`
> - `SAFARIUM_NATIVE_UI=0`: fallback to vanilla Helium/Chromium UI
> - `SAFARIUM_UI_FRAMEWORK_PATH=/path/to/SafariumUI`: override framework path
