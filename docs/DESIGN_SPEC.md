# Safarium — macOS 26 (Tahoe) Safari Pixel Design Specification

> **Reference System**: Native macOS 26.7.5 (Tahoe, x86_64), Display `2048×1152` HiDPI (`2560×1440` physical @2x), Xcode 26.6 SDK (`MacOSX26.5.sdk`).
> **Reference Captures**: `/Volumes/XcodeDev/Projects/Safarium/docs/safari-ref/` (18 live full-window 2x PNG captures + exact Accessibility Tree geometry dumps).

---

## 1. Reference Screenshot Inventory

| File | Description |
|---|---|
| `01-startpage-light.png` | Start Page (Light Mode, 1280×840pt @2x) — Favorites grid, Privacy Report, Edit pill, overlay scrollbar |
| `02-startpage-dark.png` | Start Page (Dark Mode, 1280×840pt @2x) — Dark charcoal backdrop, specular Liquid Glass capsules |
| `03-startpage-customize-popover.png` | Start Page with Customization Popover |
| `04-webpage-compact-tabs.png` | Normal webpage (`apple.com`) with 3 tabs in **Compact Tab Bar** mode + overlay scrollbar |
| `04b-loading-bar-compact.png` | Active Compact URL capsule showing inline blue loading progress bar curving along bottom edge |
| `05-webpage-separate-tabs.png` | Normal webpage (`apple.com`) with 3 tabs in **Separate Tab Bar** mode + Back/Forward/Extensions pills + Find bar |
| `06-sidebar-clean.png` | Collapsible **Floating Liquid Glass Sidebar** (inset 7pt all edges, 242pt wide) |
| `06-sidebar-tabgroups.png` | Floating Liquid Glass Sidebar + Start Page Customization Popover + Focused blue URL ring |
| `07-tab-overview.png` | **Tab Overview** 4-column grid (`273×180pt` cards) + Search Tabs pill + New Tab `+` tile |
| `08-find-in-page.png` | **Find-in-Page** bar (36pt strip below toolbar, match dropdown, pill search field, prev/next, Done) |
| `09-downloads-popover.png` | **Downloads Popover** (`454pt` wide glass popover with header, Clear pill, 64pt rows) |
| `10-customize-toolbar-sheet.png` | **Customize Toolbar** sheet (`1198×472pt` glass sheet with circular/pill item grid & default set tray) |
| `11-settings-general.png` | Settings — 通用 (General) |
| `12-settings-tabs.png` | Settings — 标签页 (Tabs) with `78×56pt` visual layout cards (`单独` / `紧凑` / `垂直`) & active floating toolbar card |
| `13-settings-search.png` | Settings — 搜索 (Search) |
| `14-settings-privacy.png` | Settings — 隐私 (Privacy) |
| `15-settings-extensions.png` | Settings — 扩展 (Extensions) split list + detail view |
| `16-settings-advanced.png` | Settings — 高级 (Advanced) |

---

## 2. Xcode 26.6 SDK Liquid Glass API Availability

Verified directly against `/Volumes/XcodeDev/Applications/Xcode-26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk`:

### SwiftUI (`SwiftUI` / `SwiftUICore`, `@available(macOS 26.0, *)`)
- **`View.glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View`**
- **`public struct Glass: Equatable, Sendable`**:
  - `Glass.regular` (standard frosted Liquid Glass with specular rim)
  - `Glass.clear` (high-clarity transparent glass for floating overlays over media/webpages)
  - `Glass.identity` (no-op glass for conditional transitions)
  - `.tint(_ color: Color?) -> Glass`
  - `.interactive(_ isEnabled: Bool = true) -> Glass` (hover/press luminance & fluid bounce)
- **`GlassEffectContainer(spacing: CGFloat? = nil) { ... }`**: merges adjacent glass pills cleanly and batches compositing passes.
- **`View.glassEffectID(_:in:)`**, **`View.glassEffectUnion(id:namespace:)`**, **`View.glassEffectTransition(_:)`**
- **Button Styles**: `.buttonStyle(.glass)` (`GlassButtonStyle`) and `.buttonStyle(.glassProminent)` (`GlassProminentButtonStyle`).

### AppKit (`<AppKit/NSGlassEffectView.h>`, `@available(macOS 26.0, *)`)
- **`NSGlassEffectView: NSView`**:
  - `contentView: NSView?` (always set subviews inside `contentView` for guaranteed z-order)
  - `cornerRadius: CGFloat`
  - `tintColor: NSColor?`
  - `style: NSGlassEffectView.Style` (`.regular` | `.clear`)
- **`NSGlassEffectContainerView: NSView`**: `contentView: NSView?`, `spacing: CGFloat`.
- **`NSButton.BezelStyle.glass`** (`NSBezelStyleGlass = 16`).
- **`NSToolbarItem.style`** & **`NSToolbarItem.backgroundTintColor`**.
- **`NSVisualEffectView`** remains available for fallback/under-window materials (`.sidebar`, `.popover`, `.titlebar`, `.headerView`, `.underWindowBackground`).

> **CEF Compositing & Native Glass Rule**: Because Chromium renders into a hardware-backed `NSView` (`CALayer` / `IOSurface`), place SwiftUI `.glassEffect(_:in:)` / `GlassEffectContainer` or AppKit `NSGlassEffectView` (`SafariNSGlassHost`) **above** the CEF view hierarchy with **ZERO** opaque `.background` fills, hand-drawn borders, fake shadows, or custom user translucency sliders — Liquid Glass rendering is 100% delegated to macOS 26's native compositor!

---

## 3. Exact Measured Geometry (in macOS Points)

All values below were measured directly from live Safari 26 Accessibility frames (`frame`) and 2x PNG pixel scans.

### 3.1 Window & Traffic Lights
| Metric | Value | Notes |
|---|---|---|
| Window corner radius | **`23.0 pt`** | Native macOS 26 Tahoe standard window corner curvature |
| Default window size | `1280 × 840 pt` | Min size: `640 × 440 pt` |
| Close button (`AXCloseButton`) | `x = 18.0, y = 18.0, 16.0 × 16.0 pt` | Center `cy = 26.0 pt` — **exact toolbar vertical center** |
| Minimize button (`AXMinimizeButton`) | `x = 41.0, y = 18.0, 16.0 × 16.0 pt` | Center-to-center spacing = **`23.0 pt`** |
| Zoom/FullScreen button | `x = 64.0, y = 18.0, 16.0 × 16.0 pt` | Right edge = `80.0 pt` |
| Reserved traffic-light leading zone | **`92.0 pt`** | Toolbar items start at `x = 92.0 pt` |

> **Critical Alignment Rule**: In `SafariWindowController`, position the three standard window buttons (`standardWindowButton(.closeButton/.miniaturizeButton/.zoomButton)`) so their vertical center is **`26.0 pt` from the top edge** (`y = 18.0` for `16×16` frames, or `19.0` for `14×14` AppKit standard button frames) and starting at `x = 18.0` with `23.0 pt` step!

### 3.2 Top Toolbar (52 pt Unified Liquid Glass Bar)
| Metric | Value | Notes |
|---|---|---|
| Toolbar total height | **`52.0 pt`** | `cy = 26.0 pt`, no hard bottom separator line (blends seamlessly into page/Start Page) |
| Floating Glass Capsule height | **`36.0 pt`** | Centered vertically (`y = 8.0 pt`, `8.0 pt` top/bottom inset) |
| Floating Glass Capsule corner radius | **`18.0 pt`** | Full `Capsule()` |
| Left Sidebar + TabGroup capsule | `w = 75.0 pt` (`Sidebar 41.5 + Picker 20.0 + padding`) | `x = 92.0 pt` when sidebar closed |
| Back / Forward pill capsule | `w = 73.0 pt` (`36 + 1 + 36`), `h = 36.0 pt` | Internal 1pt vertical separator; hidden on Start Page if unused, shown in Separate Tab Bar |
| Extension circular/grouped capsule | `36 × 36 pt` single, or `37–41 pt` per icon when grouped | All active toolbar extensions merge inside one glass capsule |
| Right Action capsule | `w ≈ 158 pt` (`Downloads 41 + Share 37 + NewTab 37 + Overview 43`) | Single unified floating glass capsule, `8 pt` right margin |
| Capsule-to-capsule spacing | **`8.0 pt`** | Wrapped in `GlassEffectContainer(spacing: 8)` |

### 3.3 Unified Address / Search Pill & Loading Bar
| Mode | Geometry | Notes |
|---|---|---|
| **Separate Tab Bar** | `w = 460–540 pt` (measured `513.0 pt` @1250w), `h = 36.0 pt`, `r = 18.0 pt` | Centered between left controls and right capsule. Left: Page Settings/Site Info (`28 pt`). Center: domain (`apple.com`). Right: Reload/Stop (`28 pt`). |
| **Compact Tab Bar (1 tab)** | `w = 280–320 pt` (measured `309.0 pt` @1280w), `h = 36.0 pt`, `r = 18.0 pt` | Centered floating capsule. Left: `magnifyingglass` (Start Page) or favicon (webpage). |
| **Compact Tab Bar (N tabs)** | Active tab acts as URL capsule (`h = 36.0 pt`, `r = 18.0 pt`) inside shared track | Elevated bright white/glass pill inside the shared `h = 36.0 pt` recessed track |
| **Focus Ring** | Single flat, zero-blur **`3.5 pt`** outer ring using genuine macOS 26 `Color(nsColor: .keyboardFocusIndicatorColor)` (`#0067F4 @ 50%` Light / `#1AA9FF @ 50%` Dark) drawn strictly **OUTSIDE** `.glassEffect` (`padding(-1.75)`) — ZERO inner stroke, ZERO fuzzy outer halo, ZERO cyan specular streak | Expands outward cleanly into the `3.0 pt` concentric gap around the `30 pt` (`r = 15 pt`) Compact active pill (and around the `36 pt` single-tab pill) with **0.0 pt vertical shift** (`cy = 26.0 pt` locked!) |
| **Inline Search Suffix (Focused)** | `— 搜索“<Engine>”` in `13–14 pt Regular` `secondaryLabelColor` immediately after insertion cursor | Appears while typing a non-URL search query inside focused URL capsule |
| **Suggestions Floating Glass Card** | Anchored **`6–8 pt`** directly below URL capsule in window-level overlay (never inside toolbar `VStack`); centered on URL capsule, wider than capsule (`~560–640 pt`, expanding `~60–75 pt` left/right); **`r = 20 pt`** pure native `.glassEffect(.regular)` card | Section header `12 pt Semibold` secondary (`谷歌建议` / `书签和历史记录` / `最佳匹配`). Row height `40 pt` (single-line) / `46 pt` (two-line with subtitle), horizontal inset `10 pt`, `r = 10 pt` `#007AFF` selected highlight with white text + `white@78%` subtitle. Leading `26×26 pt` (`r = 6 pt`) icon badge (`clock` / `magnifyingglass` / favicon; `black@6%` unselected, `white@18%` selected). Typed prefix `14 pt Medium` primary, autocompleted suffix `14 pt Regular` secondary. |
| **Inline Loading Progress Bar** | `height = 2.5 pt`, `#007AFF` | Clipped to bottom inner edge of active URL capsule (`Capsule()` clip mask), animates `0.0 → 1.0` smoothly then fades out |

### 3.4 Tab Bars — Separate vs. Compact
| Metric | Separate Tab Bar (`单独`) | Compact Tab Bar (`紧凑`) |
|---|---|---|
| Added header height below 52pt toolbar | **`+38.0 pt`** (total chrome = **`90.0 pt`**) | **`0.0 pt`** (total chrome = **`52.0 pt`**) |
| Track capsule height | **`32.0 pt`** (`r = 16.0 pt`), `8.0 pt` L/R inset, `6.0 pt` bottom padding | **`36.0 pt`** (`r = 18.0 pt`) inline between left & right toolbar pills |
| Tab-to-tab gap | **`1.0 pt`** | **`1.0 pt`** |
| Active tab surface | Elevated bright Liquid Glass capsule (`#FFFFFF` / `.regular` glass + soft shadow) | Elevated bright Liquid Glass capsule containing domain + Page Menu/Reload |
| Inactive tab surface | Transparent over subtle recessed track (`#EDEDEE` light / `white@8%` dark) | Same recessed track, centered favicon (`16×16, r=4`) + secondary title |
| Pinned tab width | `38.0 pt` (favicon centered) | `38.0 pt` (favicon centered) |
| Hover close button | `16 × 16 pt` circular button on leading edge (replaces favicon on hover in narrow tabs, or left-pinned) | Same |

### 3.5 Floating Liquid Glass Sidebar (macOS 26 Tahoe Signature!)
| Metric | Value | Notes |
|---|---|---|
| Layout style | **Floating Rounded Glass Card** | **NOT** an edge-to-edge legacy split pane! Inset **`7.0 pt`** from Left, Top, and Bottom edges! |
| Width | **`242.0 pt`** (default; resizable `200–340 pt`) | `x = 7.0`, `y = 7.0`, `h = windowHeight - 14.0` |
| Corner radius | **`18.0 pt`** | Smooth continuous corners with `.regular` Liquid Glass + subtle 0.5pt border + ambient shadow |
| Sidebar header (`y = 0..52`) | Traffic lights on left (`x = 18, 41, 64`) + `NewTabGroupButton` (`plus.square.on.square`, `34×30`) & `SidebarButton` (`sidebar.left`, `35.5×30`) on right (`x = 177.5, 209.5`, `y = 11`) | When sidebar opens, `SidebarButton` moves inside sidebar's top-right! |
| List row height | **`28.0 pt`** (tightened to Photo 2 density) | Width `240 pt`, inner pill corner radius `8.0 pt`, horizontal padding `8 pt`, `13 pt Regular` label, `14 pt` icon; header count without space (`4个标签页`); active child tab uses clean regular text + hover-only lightweight `×` |
| Section header height | **`18.0 pt`** | Top spacing `10.0 pt`, `11 pt Semibold` secondary label |
| Selected row style | Translucent highlight pill + `Color.accentColor` icon & text | |

### 3.6 Start Page & Customization Popover
| Metric | Value | Notes |
|---|---|---|
| Content container max width | **`728.0 pt`** | Centered horizontally in viewport |
| Top padding below toolbar | **`64.0 pt`** | Section-to-section spacing: `36.0 pt` |
| Section header | `20 pt Bold`, height `28.0 pt`, bottom spacing `14.0 pt` | Optional trailing `"全部显示"` toggle (`13 pt Regular`) |
| **Favorites Grid** | Up to **8 columns** (`728 = 8×72 + 7×21.7`) | Responsive `GridItem(.adaptive(minimum: 72, maximum: 72), spacing: 21.5)` |
| Favorite tile icon | **`72 × 72 pt`**, continuous corner radius **`16.0 pt`** | Brand/monogram fill or crisp favicon + subtle elevation shadow |
| Favorite tile total height | **`119.0 pt`** (`72` icon + `8` gap + up to 2 lines `11 pt` centered caption) | Row vertical spacing `12.0 pt` |
| **Privacy Report Card** | Full section width (`728 pt`), corner radius **`18.0 pt`**, padding `20 pt` | Left column: green-white `shield.lefthalf.filled` (`40×46 pt`) + summary + blue `"更多内容"` link. Right column: `"过去 30 天"` caption + 2 side-by-side metric sub-cards (`r = 12 pt`) + 1 full-width top-tracker sub-card (`r = 12 pt`). |
| Bottom-right `"编辑"` pill | **`56 × 24 pt`** (`r = 12 pt`), inset **`19.0 pt`** from bottom and right | Floating Liquid Glass capsule button |
| **Customize Start Page Popover** | **`256 × 358 pt`** (`r = 18 pt`) | Anchored above `"编辑"`, Liquid Glass popover with reorderable toggle rows + Background Image picker |

### 3.7 Tab Overview Grid (`Shift+Cmd+\`)
| Metric | Value | Notes |
|---|---|---|
| Search Tabs pill (`搜索标签页`) | **`182 × 26 pt`**, `r = 13 pt`, `x = width - 191`, `y = 58 pt` | Top-right below toolbar |
| Grid padding & spacing | Left/Right **`50.0 pt`**, Top **`63.0 pt`** below toolbar, Card gap **`19.0 pt`** | 4 columns @ `1250 pt` width |
| Tab preview card | **`273 × 180 pt`**, corner radius **`12.0 pt`** | `24 pt` top header strip (`×` close button `20×19` on left + centered `12 pt Semibold` title) + webpage snapshot below |
| New Tab `+` card | Same **`273 × 180 pt`** (`r = 12 pt`) | Translucent muted surface with `32 pt Light` `+` centered |

### 3.8 Overlays & Popovers
- **Find-in-Page Bar (`Cmd+F`)**: `height = 36.0 pt` full-width bar directly below toolbar (or Separate Tab Bar), centered controls: Match Mode dropdown (`74×22 pt`), Capsule Search Field (`420–502 × 22–24 pt`, magnifying glass left, match count + clear `×` right), Segmented Prev/Next `< | >` (`39×24 pt`), Done pill (`48×26 pt`).
- **Downloads Popover**: Width **`454.0 pt`**, `r = 20 pt` glass popover anchored below Downloads button. Header: centered `"下载"` (`13 pt Semibold`) + right `"清除"` capsule (`46×24 pt`). Rows: `64 pt` height, `32×32` file icon, filename (`13 pt Medium`), progress/size subtitle (`11 pt` secondary), circular Reveal (`magnifyingglass.circle.fill`) & Retry/Cancel buttons.
- **Customize Toolbar Sheet**: Width up to **`1198 pt`** (inset `26 pt` from window edges), max height **`472 pt`**, `r = 22 pt` glass sheet anchored at `y = 52 pt`. Header `"将喜爱的项目拖入工具栏…"`, 3-row palette of circular/pill item previews, recessed default-set preview tray (`r = 14 pt`), bottom-right `"完成"` pill button.
- **Hover Status Pill**: Bottom-left floating glass pill (`height = 22 pt`, `r = 6 pt`, `8 pt` inset, `11 pt` single-line truncated URL).

### 3.9 Settings Window (`Cmd+,`)
| Metric | Value | Notes |
|---|---|---|
| Window width | `720–836 pt` (native Safari `836 pt` with 13 panes; Safarium 7 panes fits cleanly at **`680–740 pt`**) | Dynamic height per pane (`380–580 pt`) |
| Titlebar + Toolbar | `32 pt` titlebar (window title centered, traffic lights at `x = 8, 31, 54, y = 8`) + **`56 pt`** icon tab bar | Selected tab sits in a **floating elevated rounded card** (`62 × 54 pt`, `r = 12 pt`, blue icon + blue label, subtle shadow) |
| Tabs Layout Visual Cards | **`78 × 56 pt`**, `r = 8 pt`, `14 pt` spacing | Miniature Safari window artwork (`单独` / `紧凑`), `2.5 pt` `#007AFF` ring when selected |
| Form layout | Right-aligned label column (`210 pt`) + `12 pt` gap + left-aligned controls (`13 pt`) | Footnotes in `11 pt` secondary text below controls |

---

## 4. Exact Color & Icon Contrast Tokens (Sampled from Active & Inactive Native macOS 26 Safari)

### 4.1 Active vs Inactive Icon Ink & Glyph Sizes (`docs/safari-ref/active/`)
> **CRITICAL**: Never apply inactive-state dimmed gray (`0.32`–`0.60`) to active windows! Gate dimming strictly on `@Environment(\.controlActiveState) == .inactive` using `SafariColors.toolbarIcon(isActiveWindow:isEnabled:colorScheme:)`.

| Icon / Control | SF Symbol | Measured Glyph (pt) | SF Point Size / Weight | Active Light Ink | Active Dark Ink | Inactive Ink |
|---|---|---|---|---|---|---|
| Sidebar toggle | `sidebar.left` | `19.5 × 15.5` | `16.5 pt .regular` | `#343434` (`0.86`) | `#EDEEEE` (`0.92`) | `#B8B8B8` (`0.32`) |
| TabGroup chevron | `chevron.down` | `9.0 × 5.5` | `10.5 pt .semibold` | `#343434` (`0.86`) | `#E5E5E6` (`0.90`) | `#B8B8B8` (`0.32`) |
| Back / Forward | `chevron.left` / `.right` | `8.0 × 14.0` | `15.0 pt .regular` | `#343434` (`0.86`) / dis `0.28` | `#EDEEEE` (`0.92`) / dis `0.32` | `#B8B8B8` (`0.32`) |
| Share / Overview / Downloads | `square.and.arrow.up` / `square.on.square` | `14.5–17.5` | `16.0 pt .regular` | `#343434` (`0.86`) | `#EDEEEE` (`0.92`) | `#C4C4C4` (`0.32`) |
| New Tab | `plus` | `13.5 × 13.5` | `16.5 pt .regular` | `#343434` (`0.86`) | `#EDEEEE` (`0.92`) | `#B8B8B8` (`0.32`) |
| URL Inline (PageMenu / Reload / Search) | `rectangle.topthird.inset.filled` | `11.5 × 13.5` | `13.5 pt .regular` | `#6E6E73` (`0.58`) | `#A0A4A8` (`0.58`) | `0.32` |
| Sidebar header (`NewTabGroup`/`Hide`) | `plus.square.on.square` / `sidebar.left` | `17.5–19.5` | `16.0 pt .regular` | `#343434` (`0.85`) | `#EDEDED` (`0.92`) | `0.38` |
| Sidebar rows (`Bookmarks`, etc.) | `book` / `eyeglasses` | `18.0 × 14.5` | `15.5 pt .regular` | `#1E2124` (`0.85`) | `#EDEDED` (`0.90`) | `0.38` |

- **Exact Icon Center Pitches (`04-webpage-compact-tabs.png` @ 1250w)**:
  - Left `[Sidebar | v]` capsule: `Sidebar cx = 115.5 pt`, `chevron cx = 144.2 pt` (**pitch `28.7 pt`**); standalone Back `<` pill `cx = 187.8 pt`.
  - Right `[Share | + | Overview]` capsule: `cx = 1148.5 / 1184.0 / 1220.5 pt` (**uniform pitch `36.0 pt`**).

### 4.2 Surface & Glass Hierarchy Ladder

| Token | Light Mode (Active) | Dark Mode (Active) | Usage |
|---|---|---|---|
| `startPageBackground` | `#EEEEEE` | `#2E2E30` | Default Start Page / empty backdrop |
| `toolbarTint` | `#FFFFFF` / `#FBFBFD` | `#242C31` / `#2C2C2E` | Seamless top chrome glass tint |
| `capsuleTrackBackground` | `#F1F1F1` (`black @ 5.5%`) | `#393F44` (`white @ 8.5%`) | Recessed tab bar track (lighter than Dark toolbar!) |
| `activeCapsuleBackground` | `#FBFBFB` (`.glassEffect` + `white @ 65%`) | `#5B6063` (`.glassEffect` + `white @ 18%`) | Elevated active tab / URL pill |
| `sidebarBackground` | `#F4F5F7` (`.glassEffect(.regular)`) | `#323538` (`.glassEffect` + `white @ 6%`) | Floating 7pt-inset sidebar card |
| `sidebarSelectedRow` | `#EDEEEE` (`#007AFF` active text) | `#414245` (`#0A84FF` active text) | Selected sidebar item pill |
| `privacyCardBackground` | `#FFFFFF` @ 74% | `#FFFFFF` @ 12% | Start Page Privacy Report outer card |
| `privacySubCardBackground` | `#F5F5F5` @ 92% | `#000000` @ 72% | Inner metric boxes inside Privacy Report |
| `loadingBarBlue` | `#007AFF` | `#0A84FF` | Inline URL loading bar & focus ring |
| `privateModeTint` | `#2C2A35` | `#1E1C28` | Private browsing subtle dark-violet tint |

---

## 5. SF Symbols Mapping Table

| Control | SF Symbol |
|---|---|
| Sidebar toggle | `sidebar.left` |
| Tab Groups chevron / new group | `chevron.down` / `plus.square.on.square` |
| Back / Forward | `chevron.left` / `chevron.right` |
| Site Info / Page Settings | `slider.horizontal.3` or `rectangle.topthird.inset.filled` |
| Secure HTTPS Lock | `lock.fill` |
| Search / Magnifying Glass | `magnifyingglass` |
| Reload / Stop | `arrow.clockwise` / `xmark` |
| Downloads | `arrow.down.circle` |
| Share | `square.and.arrow.up` |
| New Tab | `plus` |
| Tab Overview | `square.on.square` |
| Extensions | `puzzlepiece.extension` |
| Audio Playing / Muted | `speaker.wave.2.fill` / `speaker.slash.fill` |
| Privacy Shield | `shield.lefthalf.filled` |
| Bookmarks / Favorites | `book` / `star` |
| Reading List | `eyeglasses` |
| History | `clock` |
| Home / Start Page | `house` / `square.grid.3x3` |
| Settings — General / Tabs / Search | `gearshape` / `square.on.square` / `magnifyingglass` |
| Settings — Privacy / Appearance | `hand.raised` / `paintbrush` |
| Settings — Extensions / Advanced | `puzzlepiece.extension` / `gearshape.2` |

---

## 6. macOS 26 Overlay Scrollbar Spec (for CEF Injection)

Native macOS 26 Safari renders floating capsule overlay scrollbars (`11 pt` track, `7 pt` resting thumb expanding to `9 pt` on hover, `3 pt` edge inset, `#8D8D8D` @ 65% Light / `#FFFFFF` @ 35% Dark, full pill radius). `SafariMetrics.Scrollbar.injectedCSS` provides the drop-in Chromium `::-webkit-scrollbar` stylesheet matching this exact appearance.
