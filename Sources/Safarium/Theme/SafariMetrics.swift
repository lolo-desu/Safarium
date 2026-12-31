import AppKit
import SwiftUI

// MARK: - SafariMetrics (macOS 26 Tahoe Pixel-Exact Geometry)

/// Shared layout geometry constants measured directly from native macOS 26.7.5 (Tahoe) Safari.
public enum SafariMetrics {

    // MARK: Window & Traffic Lights
    public enum Window {
        public static let defaultWidth: CGFloat = 1280
        public static let defaultHeight: CGFloat = 840
        public static let minWidth: CGFloat = 640
        public static let minHeight: CGFloat = 440
        public static let cornerRadius: CGFloat = 23

        /// Native macOS 26 Safari traffic light positions (measured from top-left of window).
        public static let trafficLightOriginX: CGFloat = 18
        public static let trafficLightOriginY: CGFloat = 18
        public static let trafficLightHitSize: CGFloat = 16
        public static let trafficLightSpacing: CGFloat = 23
        public static let trafficLightCenterY: CGFloat = 26
        /// Total leading width reserved for traffic lights before first toolbar capsule.
        public static let trafficLightReservedWidth: CGFloat = 92
    }

    // MARK: Top Toolbar (52 pt Liquid Glass)
    public enum Toolbar {
        public static let height: CGFloat = 52
        public static let centerY: CGFloat = 26

        /// Floating Liquid Glass capsules inside the 52 pt toolbar.
        public static let capsuleHeight: CGFloat = 36
        public static let capsuleCornerRadius: CGFloat = 18
        public static let capsuleVerticalInset: CGFloat = 8
        public static let horizontalEdgePadding: CGFloat = 8
        public static let groupSpacing: CGFloat = 8
        public static let itemSpacing: CGFloat = 2

        public static let iconButtonWidth: CGFloat = 36
        public static let iconButtonHeight: CGFloat = 36
        public static let compactActionItemWidth: CGFloat = 37
        public static let navPillWidth: CGFloat = 73 // 36 + 1 divider + 36
        public static let sidebarGroupWidth: CGFloat = 68

        /// Unified Address / Search Pill
        public static let addressBarMinWidth: CGFloat = 280
        public static let addressBarIdealWidth: CGFloat = 512
        public static let addressBarMaxWidth: CGFloat = 620
        public static let addressBarHeight: CGFloat = 36
        public static let addressBarCornerRadius: CGFloat = 18
        public static let addressBarHorizontalPadding: CGFloat = 10
        public static let addressBarInlineButtonWidth: CGFloat = 26
        public static let loadingBarHeight: CGFloat = 2.5
        public static let focusRingWidth: CGFloat = 3.5
    }

    // MARK: Verified Active Toolbar & Sidebar Icon Sizes (Round-15 Connected-Component Metrology)
    public enum ToolbarIcons {
        /// `sidebar.left` (`19.5 × 15.5 pt` measured glyph)
        public static let sidebarSize: CGFloat = 17.0
        /// `chevron.down` inside left Sidebar/TabGroup pill (`9.0 × 5.5 pt` measured glyph)
        public static let tabGroupChevronSize: CGFloat = 10.5
        /// `chevron.left` / `chevron.right` (`8.0 × 14.5 pt` measured glyph; upgraded from 15.0 -> 16.5 pt)
        public static let navChevronSize: CGFloat = 16.5
        /// `square.and.arrow.up`, `square.on.square`, `arrow.down.circle` (`15.0–18.5 pt` measured glyphs)
        public static let actionSize: CGFloat = 16.5
        /// `plus` (`13.5 × 13.5 pt` measured glyph)
        public static let newTabPlusSize: CGFloat = 16.5
        /// Inline icons inside URL pill (`magnifyingglass`, `PageMenu`, `arrow.clockwise`, `11.5 × 13.5 pt`)
        public static let urlInlineSize: CGFloat = 13.5
        /// Floating sidebar header buttons (`plus.square.on.square` 17.5×17.5pt, `sidebar.left` 19.5×15.5pt; upgraded 15.5 -> 17.0pt)
        public static let sidebarHeaderSize: CGFloat = 17.0
        /// Floating sidebar list icons (`book` 18.0×14.5pt, `shared.with.you` 18.0×13.5pt)
        public static let sidebarRowSize: CGFloat = 15.0
        /// `eyeglasses` glyph is naturally wider (`20.0×8.0pt`), sized 1pt leaner than `book`.
        public static let sidebarEyeglassesSize: CGFloat = 14.0

        /// Exact center-to-center icon pitches & inter-capsule gaps measured from `active/04` & `active/01`.
        public static let leftCapsuleIconPitch: CGFloat = 28.7
        public static let rightCapsuleSlotPitch: CGFloat = 36.0
        public static let leftToNavCapsuleGap: CGFloat = 10.5
    }

    // MARK: Search Suggestions Floating Glass Popover (Round-15 Exact Pixel Metrology vs Native)
    public enum Suggestions {
        /// Exact vertical gap below the focused capsule's outer blue focus ring (native 4.1 pt).
        public static let verticalOffset: CGFloat = 4.5
        public static let cornerRadius: CGFloat = 22
        /// Extends +80 pt left and +80 pt right beyond the URL pill (native 652 pt vs 492 pt pill).
        public static let extraHorizontalWidth: CGFloat = 160
        public static let minWidth: CGFloat = 652
        public static let maxHeight: CGFloat = 460
        /// Uniform single-line row pitch (native 40.5 pt).
        public static let rowHeightSingle: CGFloat = 40.5
        public static let rowHeightDouble: CGFloat = 48
        public static let rowCornerRadius: CGFloat = 10
        public static let rowHorizontalInset: CGFloat = 10.5
        /// Leading icon slot (`28 × 28 pt`, positioned `6.0 pt` inside selected blue bar = `16.5 pt` from popover left).
        public static let badgeSize: CGFloat = 28
        public static let badgeCornerRadius: CGFloat = 6.5
        public static let iconFromSelectedLeft: CGFloat = 6.0
        public static let sectionHeaderTopPadding: CGFloat = 12
        /// Aligned cleanly with leading edge of icon badge (`16.5 pt` from popover left).
        public static let sectionHeaderLeading: CGFloat = 16.5
    }

    // MARK: Tab Bar (Separate & Compact)
    public enum TabBar {
        /// Separate Tab Bar adds 38 pt below the 52 pt toolbar (total chrome = 90 pt).
        public static let separateTotalHeight: CGFloat = 38
        public static let separateTrackHeight: CGFloat = 32
        public static let separateTrackCornerRadius: CGFloat = 16
        public static let separateHorizontalInset: CGFloat = 8
        public static let separateBottomPadding: CGFloat = 6
        /// Concentric 3.0 pt gap between the 32 pt Separate track and the active tab pill inside it.
        public static let separateTrackEdgeInset: CGFloat = 3.0

        /// Compact Tab Bar shares the 52 pt toolbar (outer track height = 36 pt, r = 18 pt).
        public static let compactTrackHeight: CGFloat = 36
        public static let compactTrackCornerRadius: CGFloat = 18
        /// Concentric 3.0 pt gap all around inside the 36 pt Compact track (measured from `active/04` y=22..81 inside y=16..87).
        public static let compactTrackEdgeInset: CGFloat = 3.0
        /// Active white pill inside the 36 pt Compact track (`30 pt`, `r = 15 pt`, leaving exact 3.0 pt gap all around).
        public static let compactActiveHeight: CGFloat = 30
        public static let compactActiveCornerRadius: CGFloat = 15
        /// Graceful centered max track widths measured from `ref_07_compact_tabs_2.png` (605.0 pt @ 1250w, 50/50 split)
        /// and expanding smoothly to full width (948 pt @ 1250w in `ref_08_compact_tabs_5.png`) for 4+ tabs.
        public static let compactTwoTabMaxTrackWidth: CGFloat = 605
        public static let compactThreeTabMaxTrackWidth: CGFloat = 860
        /// Compact tab cell horizontal padding & subtle native vertical divider (prevents 1-char truncation at 4+ tabs).
        public static let compactTabHorizontalPadding: CGFloat = 8
        public static let compactDividerHeight: CGFloat = 14
        public static let compactDividerOpacity: Double = 0.12
        /// Measured from `active/04-webpage-compact-tabs.png` (904pt track: 3×207pt inactive + 280pt active).
        public static let compactActiveUnfocusedMinWidth: CGFloat = 280

        public static let tabGap: CGFloat = 1
        public static let tabMinWidth: CGFloat = 84
        public static let tabMaxWidth: CGFloat = 420
        public static let pinnedTabWidth: CGFloat = 38
        public static let faviconSize: CGFloat = 16
        public static let faviconCornerRadius: CGFloat = 4
        public static let closeButtonSize: CGFloat = 16
    }

    // MARK: Floating Liquid Glass Sidebar
    public enum Sidebar {
        public static let defaultWidth: CGFloat = 242
        public static let minWidth: CGFloat = 200
        public static let maxWidth: CGFloat = 340
        /// macOS 26 Tahoe sidebar floats inside the window with 7 pt inset on left/top/bottom.
        public static let outerInset: CGFloat = 7
        /// Full horizontal occupation of floating sidebar (`7pt left + 242pt card + 7pt gap = 256pt`).
        /// Start Page centers inside the remaining `(windowWidth - 256pt)` space (`cx = 753.0pt` @ 1250w).
        public static let totalLeadingOccupation: CGFloat = 256
        public static let cornerRadius: CGFloat = 18
        public static let headerHeight: CGFloat = 52
        /// Tightened to native macOS 26 Safari sidebar density (Photo 2: 28 pt rows, 14 pt icons, 10 pt section gap).
        public static let rowHeight: CGFloat = 28
        public static let rowCornerRadius: CGFloat = 8
        public static let rowHorizontalPadding: CGFloat = 8
        public static let sectionHeaderHeight: CGFloat = 18
        public static let sectionTopSpacing: CGFloat = 10
        public static let iconSize: CGFloat = 14
    }

    // MARK: Start Page
    public enum StartPage {
        public static let maxContentWidth: CGFloat = 728
        public static let horizontalPadding: CGFloat = 36
        public static let topPadding: CGFloat = 64
        public static let bottomPadding: CGFloat = 72
        public static let sectionSpacing: CGFloat = 36
        public static let sectionHeaderHeight: CGFloat = 28
        public static let sectionHeaderBottomSpacing: CGFloat = 14

        /// Favorites 8-column squircle tile grid
        public static let favoriteTileWidth: CGFloat = 72
        public static let favoriteIconSize: CGFloat = 72
        public static let favoriteTileTotalHeight: CGFloat = 119
        public static let favoriteIconCornerRadius: CGFloat = 16
        public static let favoriteColumnSpacing: CGFloat = 21.5
        public static let favoriteRowSpacing: CGFloat = 12
        public static let favoriteMaxColumns: Int = 8

        /// Privacy Report Card
        public static let privacyCardCornerRadius: CGFloat = 18
        public static let privacyCardPadding: CGFloat = 20
        public static let privacySubCardCornerRadius: CGFloat = 12
        public static let privacySubCardPadding: CGFloat = 14

        /// Edit pill & Customize popover
        public static let editButtonWidth: CGFloat = 56
        public static let editButtonHeight: CGFloat = 24
        public static let editButtonCornerRadius: CGFloat = 12
        public static let editButtonInset: CGFloat = 19
        public static let customizePopoverWidth: CGFloat = 268
        public static let customizePopoverMinHeight: CGFloat = 358
        public static let customizePopoverCornerRadius: CGFloat = 18
    }

    // MARK: Tab Overview Grid
    public enum TabOverview {
        /// Measured directly from `active/07-tab-overview.png` (`x=1060..1239.5, y=59..82.5 -> 180×24pt, rightInset=10.5, topInset=7.0`).
        public static let searchFieldWidth: CGFloat = 180
        public static let searchFieldHeight: CGFloat = 24
        public static let searchFieldCornerRadius: CGFloat = 12
        public static let searchFieldTopInset: CGFloat = 7
        public static let searchFieldRightInset: CGFloat = 10.5

        public static let gridHorizontalPadding: CGFloat = 50
        public static let gridTopPadding: CGFloat = 54
        public static let cardWidth: CGFloat = 273
        public static let cardHeight: CGFloat = 180
        public static let cardHeaderHeight: CGFloat = 24
        public static let cardCornerRadius: CGFloat = 12
        public static let gridSpacing: CGFloat = 19
        public static let closeButtonSize: CGFloat = 20
    }

    // MARK: Overlays, Popovers & Sheets
    public enum Overlays {
        public static let findBarHeight: CGFloat = 36
        public static let findFieldWidth: CGFloat = 420
        public static let findFieldHeight: CGFloat = 24
        public static let findFieldCornerRadius: CGFloat = 12

        public static let downloadsPopoverWidth: CGFloat = 454
        public static let downloadsPopoverCornerRadius: CGFloat = 20
        public static let downloadsRowHeight: CGFloat = 64

        public static let siteInfoPopoverWidth: CGFloat = 320
        public static let siteInfoPopoverCornerRadius: CGFloat = 18

        public static let statusPillHeight: CGFloat = 22
        public static let statusPillCornerRadius: CGFloat = 6
        public static let statusPillInset: CGFloat = 8

        public static let customizeSheetMaxWidth: CGFloat = 960
        public static let customizeSheetHeight: CGFloat = 472
        public static let customizeSheetCornerRadius: CGFloat = 22
    }

    // MARK: Settings Window
    public enum Settings {
        public static let windowWidth: CGFloat = 836
        public static let nativeWindowWidth: CGFloat = 836
        public static let generalHeight: CGFloat = 509
        public static let tabsHeight: CGFloat = 465
        public static let searchHeight: CGFloat = 354
        public static let privacyHeight: CGFloat = 340
        public static let extensionsHeight: CGFloat = 600
        public static let advancedHeight: CGFloat = 538
        public static let minHeight: CGFloat = 340
        public static let titlebarHeight: CGFloat = 32
        public static let toolbarHeight: CGFloat = 58
        public static let tabButtonWidth: CGFloat = 66
        public static let tabButtonHeight: CGFloat = 52
        public static let tabButtonCornerRadius: CGFloat = 12

        /// Tabs pane visual preview cards (Separate vs Compact)
        public static let tabLayoutCardWidth: CGFloat = 78
        public static let tabLayoutCardHeight: CGFloat = 56
        public static let tabLayoutCardCornerRadius: CGFloat = 8
        public static let tabLayoutCardSpacing: CGFloat = 14

        public static let formLabelWidth: CGFloat = 196
        public static let formRowSpacing: CGFloat = 12
        public static let contentPadding: CGFloat = 24
    }

    // MARK: macOS 26 Browser Window Fullscreen & Separate-Space Video Fullscreen
    /// Measured directly from `docs/safari-ref/fullscreen_polish/ref_03_browser_fs_idle.png` and `ref_04_browser_fs_top_hover.png` (1920×1080pt).
    public enum Fullscreen {
        /// Exact macOS 26 menu bar height when sliding down on top-edge hover (`y = 0..30.0 pt`).
        public static let menuBarHeight: CGFloat = 30.0
        /// Toolbar vertical shift when menu bar reveals (`cy: 26.0 -> 56.0 pt`).
        public static let toolbarHoverOffsetY: CGFloat = 30.0
        /// Leading padding before `[Sidebar | v]` when traffic lights are hidden in Fullscreen Idle (`sidebar.left cx = 29.8 pt`).
        public static let idleLeadingPadding: CGFloat = 6.0
        /// Leading reservation when traffic lights slide in during Fullscreen top-edge hover (`cx = 25.8 / 48.8 / 71.8 pt`).
        public static let hoverLeadingPadding: CGFloat = 92.0
        /// Traffic light vertical center during Fullscreen top-edge hover (`30.0 + 25.8 = 55.8 pt`).
        public static let trafficLightHoverCenterY: CGFloat = 55.8

        /// Native macOS 26 Safari Desktop-1 separate-space fullscreen placeholder tokens
        /// (measured directly from `docs/safari-ref/fs_24fps/ref_fs_placeholder.png` 2500×1520 & user Bilibili screenshot):
        /// - Full-bleed Gaussian-blurred webpage snapshot (`blurRadius = 38`, `opaque: true`) + light/dark frosted veil
        /// - ONE centered muted label `"点按以退出全屏"` (`26 pt .regular`, `203×24pt` measured, `Color.primary.opacity(0.32)` / vibrant secondary)
        /// - ZERO icon, ZERO card, ZERO button — click ANYWHERE on the blurred viewport to exit fullscreen!
        public static let placeholderTitle: String = "点按以退出全屏幕"
        public static let placeholderFontSize: CGFloat = 26.0
        public static let placeholderBlurRadius: CGFloat = 38.0
        public static let placeholderVeilLightOpacity: Double = 0.56
        public static let placeholderVeilDarkOpacity: Double = 0.52
        public static let placeholderTextLightOpacity: Double = 0.34
        public static let placeholderTextDarkOpacity: Double = 0.42
        /// Measured 25.4fps native macOS 26 Safari Separate-Space custom animation durations (seconds).
        public static let videoEnterDuration: TimeInterval = 0.45
        public static let videoExitDuration: TimeInterval = 0.52
        // Legacy aliases kept for source compatibility if referenced elsewhere.
        public static let placeholderIconName: String = "play.tv"
        public static let placeholderIconSize: CGFloat = 44.0
        public static let placeholderButtonTitle: String = "退出全屏"
        public static let placeholderBackground = Color(red: 0.110, green: 0.110, blue: 0.118)
    }

    // MARK: macOS 26 Overlay Scrollbar
    /// Measured directly from `docs/safari-ref/fullscreen_polish/ref_05_scrollbar_idle.png` (`6.0 pt` thumb, `3.0 pt` right inset, `#929292`).
    public enum Scrollbar {
        public static let trackWidth: CGFloat = 12
        public static let thumbWidth: CGFloat = 6
        public static let thumbHoverWidth: CGFloat = 9
        public static let rightInset: CGFloat = 3
        public static let cornerRadius: CGFloat = 3.0

        /// Native macOS 26 Tahoe overlay scrollbar stylesheet (`6px` thumb, `3px` right inset, `#929292` = `rgba(0,0,0,0.43)`).
        public static let injectedCSS: String = """
        ::-webkit-scrollbar {
            width: 12px;
            height: 12px;
            background: transparent;
        }
        ::-webkit-scrollbar-track {
            background: transparent;
        }
        ::-webkit-scrollbar-track:hover {
            background: rgba(0, 0, 0, 0.03);
            border-left: 0.5px solid rgba(0, 0, 0, 0.08);
        }
        ::-webkit-scrollbar-thumb {
            background-color: rgba(0, 0, 0, 0.43);
            border-radius: 999px;
            border: 3px solid transparent;
            background-clip: content-box;
            min-height: 36px;
        }
        ::-webkit-scrollbar-thumb:hover {
            background-color: rgba(0, 0, 0, 0.58);
            border: 1.5px solid transparent;
            background-clip: content-box;
        }
        ::-webkit-scrollbar-corner {
            background: transparent;
        }
        @media (prefers-color-scheme: dark) {
            ::-webkit-scrollbar-track:hover {
                background: rgba(255, 255, 255, 0.05);
                border-left: 0.5px solid rgba(255, 255, 255, 0.10);
            }
            ::-webkit-scrollbar-thumb {
                background-color: rgba(255, 255, 255, 0.43);
            }
            ::-webkit-scrollbar-thumb:hover {
                background-color: rgba(255, 255, 255, 0.60);
            }
        }
        """
    }
}

// MARK: - SafariColors (Adaptive Light / Dark Palette)

public enum SafariColors {

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }

    public static let startPageBackground = dynamic(
        light: NSColor(srgbRed: 0.933, green: 0.933, blue: 0.933, alpha: 1.0), // #EEEEEE
        dark: NSColor(srgbRed: 0.180, green: 0.180, blue: 0.188, alpha: 1.0)   // #2E2E30
    )

    public static let toolbarTint = dynamic(
        light: NSColor(srgbRed: 0.984, green: 0.984, blue: 0.992, alpha: 0.78),
        dark: NSColor(srgbRed: 0.173, green: 0.173, blue: 0.180, alpha: 0.78)
    )

    public static let capsuleTrackBackground = dynamic(
        light: NSColor(srgbRed: 0.910, green: 0.910, blue: 0.918, alpha: 0.86),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.10)
    )

    public static let activeCapsuleBackground = dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.94),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.17)
    )

    public static let capsuleHoverBackground = dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.05),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
    )

    public static let capsuleRimHighlight = dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.85),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.22)
    )

    public static let capsuleBorder = dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.08),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.14)
    )

    public static let sidebarBackground = dynamic(
        light: NSColor(srgbRed: 0.953, green: 0.953, blue: 0.957, alpha: 0.84),
        dark: NSColor(srgbRed: 0.165, green: 0.165, blue: 0.173, alpha: 0.84)
    )

    public static let sidebarSelectedRow = dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 0.12),
        dark: NSColor(srgbRed: 0.039, green: 0.518, blue: 1.0, alpha: 0.22)
    )

    public static let privacyCardBackground = dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.74),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.12)
    )

    public static let privacySubCardBackground = dynamic(
        light: NSColor(srgbRed: 0.961, green: 0.961, blue: 0.965, alpha: 0.92),
        dark: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.72)
    )

    public static let settingsSelectedTabBackground = dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.96),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.14)
    )

    /// True macOS 26 control accent blue (`#007AFF`, avoiding SwiftUI `Color.accentColor`'s `#0291FD` cyan shift).
    public static let controlAccent = Color(nsColor: .controlAccentColor)
    /// True macOS 26 link accent blue (`#0068DA` Light / `#419CFF` Dark).
    public static let linkAccent = Color(nsColor: .linkColor)

    /// Soft translucent suggestion-row selection fill matching native Safari 26 (`#5F9DEB` over Light Liquid Glass).
    public static func suggestionSelectionFill(colorScheme: ColorScheme) -> Color {
        Color(nsColor: .selectedContentBackgroundColor).opacity(colorScheme == .dark ? 0.72 : 0.62)
    }

    /// Translucent menu / popover row selection fill using native AppKit `.selectedContentBackgroundColor`.
    public static func menuSelectionFill(colorScheme: ColorScheme) -> Color {
        Color(nsColor: .selectedContentBackgroundColor).opacity(colorScheme == .dark ? 0.74 : 0.68)
    }

    public static let loadingBarBlue = Color(nsColor: .controlAccentColor)
    /// Genuine macOS 26 system keyboard focus indicator color (`#0067F4 @ 50%` Light -> `#72A6EC`, `#1AA9FF @ 50%` Dark -> `#387FB0`).
    /// Drawn as a single flat 3.5 pt outer ring strictly OUTSIDE `.glassEffect` (zero inner stroke, zero fuzzy halo).
    public static let focusRing = Color(nsColor: .keyboardFocusIndicatorColor)
    /// Crisp bright Tahoe insertion cursor / active highlight accent (`#0091FF`).
    public static let focusCursorBlue = Color(red: 0.0, green: 0.569, blue: 1.0)
    /// Clean cool-neutral Compact/Separate tab track fill (Photo 4 `#DBDADB`, prevents warm webpage bleed).
    public static let coolNeutralTrackLight = Color(red: 0.855, green: 0.855, blue: 0.870)
    public static let coolNeutralTrackDark = Color(red: 0.235, green: 0.245, blue: 0.260)
    public static let privacyShieldGreen = Color(red: 0.20, green: 0.78, blue: 0.35)
    public static let privateModeChromeTint = dynamic(
        light: NSColor(srgbRed: 0.24, green: 0.22, blue: 0.30, alpha: 0.18),
        dark: NSColor(srgbRed: 0.14, green: 0.12, blue: 0.22, alpha: 0.42)
    )

    public static let primaryText = Color.primary
    public static let secondaryText = Color.secondary
    public static let tertiaryText = Color(nsColor: .tertiaryLabelColor)
    public static let divider = Color(nsColor: .separatorColor)

    // MARK: Dual-State (Active vs Inactive) Icon & Label Contrast Tokens

    /// Primary toolbar icon ink measured directly from `docs/safari-ref/active/` vs `inactive`:
    /// - Active Light: `#343434` (`0.86`), Active Dark: `#EDEEEE` (`0.92`)
    /// - Inactive: fades cleanly to `#B8B8B8` (`0.32`) ONLY when `controlActiveState == .inactive`.
    public static func toolbarIcon(
        isActiveWindow: Bool,
        isEnabled: Bool = true,
        colorScheme: ColorScheme = .light
    ) -> Color {
        if !isEnabled {
            return Color.primary.opacity(isActiveWindow ? (colorScheme == .dark ? 0.32 : 0.28) : 0.20)
        }
        if isActiveWindow {
            return Color.primary.opacity(colorScheme == .dark ? 0.92 : 0.85)
        }
        return Color.primary.opacity(0.42)
    }

    /// Secondary inline icons inside the URL / Search pill (`magnifyingglass`, `PageMenu`, `Reload`).
    public static func toolbarInlineIcon(isActiveWindow: Bool) -> Color {
        Color.primary.opacity(isActiveWindow ? 0.58 : 0.32)
    }

    /// Floating sidebar header & row icons matching active `06-sidebar-clean.png` / `06b-sidebar-dark.png`.
    public static func sidebarIcon(
        isActiveWindow: Bool,
        isSelected: Bool = false,
        colorScheme: ColorScheme = .light
    ) -> Color {
        if isSelected {
            return isActiveWindow ? SafariColors.controlAccent : Color.primary.opacity(0.55)
        }
        if isActiveWindow {
            return Color.primary.opacity(colorScheme == .dark ? 0.90 : 0.85)
        }
        return Color.primary.opacity(0.38)
    }

    /// Tab bar title contrast across Active/Inactive window states and Active/Inactive tabs.
    public static func tabTitleColor(isActiveWindow: Bool, isActiveTab: Bool) -> Color {
        if isActiveWindow {
            return Color.primary.opacity(isActiveTab ? 0.90 : 0.68)
        }
        return Color.primary.opacity(isActiveTab ? 0.55 : 0.42)
    }
}

// MARK: - SafariTypography

public enum SafariTypography {
    public static let urlBar = Font.system(size: 13, weight: .regular)
    public static let urlBarEditing = Font.system(size: 13, weight: .regular)
    public static let tabTitle = Font.system(size: 12, weight: .regular)
    public static let tabTitleActive = Font.system(size: 12, weight: .medium)

    public static let startPageSectionTitle = Font.system(size: 20, weight: .bold)
    public static let startPageAction = Font.system(size: 13, weight: .regular)
    public static let favoriteLabel = Font.system(size: 11, weight: .regular)
    public static let favoriteMonogram = Font.system(size: 32, weight: .medium, design: .rounded)

    public static let privacyBody = Font.system(size: 14, weight: .regular)
    public static let privacyMetricCaption = Font.system(size: 11, weight: .regular)
    public static let privacyMetricValue = Font.system(size: 22, weight: .semibold, design: .rounded)
    public static let privacyHighlight = Font.system(size: 15, weight: .semibold)

    public static let sidebarSectionHeader = Font.system(size: 11, weight: .semibold)
    public static let sidebarRow = Font.system(size: 13, weight: .regular)
    public static let sidebarRowSelected = Font.system(size: 13, weight: .medium)

    public static let settingsWindowTitle = Font.system(size: 13, weight: .semibold)
    public static let settingsTabLabel = Font.system(size: 11, weight: .regular)
    public static let settingsLabel = Font.system(size: 13, weight: .regular)
    public static let settingsFootnote = Font.system(size: 11, weight: .regular)

    public static let popoverTitle = Font.system(size: 13, weight: .semibold)
    public static let popoverBody = Font.system(size: 12, weight: .regular)
    public static let statusPill = Font.system(size: 11, weight: .regular)
    public static let badge = Font.system(size: 10, weight: .semibold)
}

// MARK: - SafariSymbols (Verified SF Symbol Names)

public enum SafariSymbols {
    // Toolbar
    public static let sidebar = "sidebar.left"
    public static let tabGroupChevron = "chevron.down"
    public static let newTabGroup = "plus.square.on.square"
    public static let back = "chevron.left"
    public static let forward = "chevron.right"
    public static let pageSettings = "slider.horizontal.3"
    public static let pageMenu = "rectangle.topthird.inset.filled"
    public static let secureLock = "lock.fill"
    public static let insecureWarning = "exclamationmark.triangle.fill"
    public static let search = "magnifyingglass"
    public static let reload = "arrow.clockwise"
    public static let stop = "xmark"
    public static let downloads = "arrow.down.circle"
    public static let share = "square.and.arrow.up"
    public static let newTab = "plus"
    public static let tabOverview = "square.on.square"
    public static let extensions = "puzzlepiece.extension"
    public static let home = "house"
    public static let startPage = "square.grid.3x3"
    public static let print = "printer"
    public static let devTools = "wrench.and.screwdriver"
    public static let audioPlaying = "speaker.wave.2.fill"
    public static let audioMuted = "speaker.slash.fill"
    public static let pinned = "pin.fill"

    // Sidebar & Start Page
    public static let favorites = "star"
    public static let bookmarks = "book"
    public static let bookmarkFolder = "folder"
    public static let readingList = "eyeglasses"
    public static let history = "clock"
    public static let privacyShield = "shield.lefthalf.filled"
    public static let recentlyClosed = "square.on.square"
    public static let backgroundImage = "photo"
    public static let globe = "globe"

    // Settings Panes
    public static let settingsGeneral = "gearshape"
    public static let settingsTabs = "square.on.square"
    public static let settingsSearch = "magnifyingglass"
    public static let settingsPrivacy = "hand.raised"
    public static let settingsAppearance = "paintbrush"
    public static let settingsExtensions = "puzzlepiece.extension"
    public static let settingsAdvanced = "gearshape.2"
}

// MARK: - SafariAnimation

public enum SafariAnimation {
    public static let sidebarToggle = Animation.spring(response: 0.28, dampingFraction: 0.88)
    public static let tabSwitch = Animation.spring(response: 0.24, dampingFraction: 0.88)
    public static let tabSlide = Animation.spring(response: 0.26, dampingFraction: 0.86)
    public static let focusExpand = Animation.spring(response: 0.24, dampingFraction: 0.86)
    public static let focusRing = Animation.easeOut(duration: 0.18)
    public static let tabOverview = Animation.spring(response: 0.32, dampingFraction: 0.86)
    public static let hover = Animation.easeOut(duration: 0.12)
    public static let loadingBar = Animation.easeOut(duration: 0.20)
    public static let popover = Animation.spring(response: 0.24, dampingFraction: 0.85)
}

// MARK: - Native macOS 26 Liquid Glass Helpers

/// Semantic Liquid Glass surface roles matching native macOS 26 Tahoe Safari.
public enum SafariGlassSurfaceStyle: Sendable {
    /// Standard floating toolbar button capsule or pill.
    case regular
    /// High-clarity translucent glass over rich content or wallpapers.
    case clear
    /// Recessed shared tab bar track capsule.
    case capsuleTrack
    /// Elevated active tab / active URL bar capsule.
    case activeCapsule
    /// Floating rounded Liquid Glass sidebar card.
    case sidebar
    /// Floating popover / Start Page card surface.
    case popover
}

public struct SafariGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    let style: SafariGlassSurfaceStyle
    let shape: S
    let tint: Color?
    let interactive: Bool

    /// `intensity` is retained as a no-op parameter for source compatibility while call sites drop custom opacity sliders.
    /// Liquid Glass translucency is strictly controlled by native macOS 26 `.glassEffect(_:in:)`.
    public init(
        style: SafariGlassSurfaceStyle = .regular,
        shape: S,
        tint: Color? = nil,
        interactive: Bool = false,
        intensity: Double = 1.0
    ) {
        self.style = style
        self.shape = shape
        self.tint = tint
        self.interactive = interactive
        _ = intensity
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        let isDark = (colorScheme == .dark)
        let isInactive = (controlActiveState == .inactive)

        if #available(macOS 26.0, *) {
            // Single unconditional modifier tree around `content` (zero `_ConditionalContent` branching)
            // so toggling `controlActiveState`, `colorScheme`, or `style` never tears down child NSViews
            // (such as FocusAwareURLTextField).
            content
                .background {
                    shape
                        .fill(backgroundFillColor(isDark: isDark, isInactive: isInactive))
                        .allowsHitTesting(false)
                }
                .overlay {
                    ZStack {
                        shape.fill(trackTintOverlayColor)
                        shape.strokeBorder(
                            inactiveBorderColor(isDark: isDark, isInactive: isInactive),
                            lineWidth: 0.5
                        )
                    }
                    .allowsHitTesting(false)
                }
                .glassEffect(resolvedGlass(isDark: isDark, isInactive: isInactive), in: shape)
        } else {
            content
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            shape.fill((tint ?? .clear).opacity(tint == nil ? 0 : 0.18))
                        }
                }
        }
    }

    private func backgroundFillColor(isDark: Bool, isInactive: Bool) -> Color {
        switch style {
        case .capsuleTrack:
            return isDark
                ? SafariColors.coolNeutralTrackDark.opacity(0.68)
                : SafariColors.coolNeutralTrackLight.opacity(0.76)
        case .activeCapsule where isInactive:
            return isDark ? Color.white.opacity(0.15) : Color.white.opacity(0.86)
        default:
            return .clear
        }
    }

    private var trackTintOverlayColor: Color {
        guard style == .capsuleTrack, let tint else { return .clear }
        return tint.opacity(0.24)
    }

    private func inactiveBorderColor(isDark: Bool, isInactive: Bool) -> Color {
        guard style == .activeCapsule, isInactive else { return .clear }
        return isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
    }

    @available(macOS 26.0, *)
    private func resolvedGlass(isDark: Bool, isInactive: Bool) -> Glass {
        switch style {
        case .capsuleTrack:
            return .identity
        case .activeCapsule where isInactive:
            return .identity
        default:
            break
        }

        var base: Glass = switch style {
        case .clear:
            .clear
        case .regular, .capsuleTrack, .activeCapsule, .sidebar, .popover:
            .regular
        }

        if let tint {
            base = base.tint(tint)
        } else {
            switch style {
            case .regular:
                if isDark && !isInactive {
                    // Elevates active Dark floating capsules (#393E41 vs #252525) while keeping inactive Dark muted.
                    base = base.tint(Color.white.opacity(0.08))
                }
            case .activeCapsule:
                base = base.tint(Color.white.opacity(isDark ? 0.18 : 0.65))
            case .capsuleTrack:
                base = base.tint(isDark ? Color.white.opacity(0.085) : Color.black.opacity(0.035))
            case .sidebar:
                if isDark {
                    base = base.tint(Color.white.opacity(0.06))
                }
            case .clear, .popover:
                break
            }
        }

        if interactive {
            base = base.interactive(true)
        }
        return base
    }
}

public extension View {
    /// Applies 100% pure native macOS 26 Tahoe Liquid Glass (`.glassEffect(_:in:)`) with no hand-drawn fills, borders, or fake shadows.
    func safariGlass<S: InsettableShape>(
        _ style: SafariGlassSurfaceStyle = .regular,
        in shape: S = Capsule(),
        tint: Color? = nil,
        interactive: Bool = false,
        intensity: Double = 1.0
    ) -> some View {
        modifier(SafariGlassModifier(
            style: style,
            shape: shape,
            tint: tint,
            interactive: interactive,
            intensity: intensity
        ))
    }

    /// Convenience for native macOS 26 rounded-rectangle Liquid Glass surfaces (Sidebar, Popovers, Cards).
    func safariGlassCard(
        cornerRadius: CGFloat = SafariMetrics.Sidebar.cornerRadius,
        style: SafariGlassSurfaceStyle = .popover,
        tint: Color? = nil,
        intensity: Double = 1.0
    ) -> some View {
        safariGlass(
            style,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tint: tint,
            interactive: false,
            intensity: intensity
        )
    }
}

/// Wrapper over macOS 26 `GlassEffectContainer` so adjacent toolbar capsules batch & merge natively.
public struct SafariGlassContainer<Content: View>: View {
    private let spacing: CGFloat
    private let content: () -> Content

    public init(spacing: CGFloat = SafariMetrics.Toolbar.groupSpacing, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

// MARK: - AppKit NSGlassEffectView & NSVisualEffectView Bridges

/// AppKit `NSGlassEffectView` bridge for layering real Tahoe Liquid Glass over hardware-backed CEF NSViews.
@available(macOS 26.0, *)
public struct SafariNSGlassBackdrop: NSViewRepresentable {
    public var style: NSGlassEffectView.Style
    public var cornerRadius: CGFloat
    public var tintColor: NSColor?

    public init(
        style: NSGlassEffectView.Style = .regular,
        cornerRadius: CGFloat = SafariMetrics.Toolbar.capsuleCornerRadius,
        tintColor: NSColor? = nil
    ) {
        self.style = style
        self.cornerRadius = cornerRadius
        self.tintColor = tintColor
    }

    public func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = style
        view.cornerRadius = cornerRadius
        view.tintColor = tintColor
        return view
    }

    public func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        if nsView.style != style { nsView.style = style }
        if nsView.cornerRadius != cornerRadius { nsView.cornerRadius = cornerRadius }
        if nsView.tintColor != tintColor { nsView.tintColor = tintColor }
    }
}

/// AppKit `NSGlassEffectView` container hosting SwiftUI content directly inside `contentView`
/// (guarantees native z-order and refraction even when layered directly over hardware-backed CEF `NSView`s).
@available(macOS 26.0, *)
public struct SafariNSGlassHost<Content: View>: NSViewRepresentable {
    public var style: NSGlassEffectView.Style
    public var cornerRadius: CGFloat
    public var tintColor: NSColor?
    private let content: Content

    public init(
        style: NSGlassEffectView.Style = .regular,
        cornerRadius: CGFloat = SafariMetrics.Toolbar.capsuleCornerRadius,
        tintColor: NSColor? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.style = style
        self.cornerRadius = cornerRadius
        self.tintColor = tintColor
        self.content = content()
    }

    public func makeNSView(context: Context) -> NSGlassEffectView {
        let glassView = NSGlassEffectView()
        glassView.style = style
        glassView.cornerRadius = cornerRadius
        glassView.tintColor = tintColor
        let host = NSHostingView(rootView: content)
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        glassView.contentView = host
        return glassView
    }

    public func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        if nsView.style != style { nsView.style = style }
        if nsView.cornerRadius != cornerRadius { nsView.cornerRadius = cornerRadius }
        if nsView.tintColor != tintColor { nsView.tintColor = tintColor }
        if let host = nsView.contentView as? NSHostingView<Content> {
            host.rootView = content
        } else {
            let host = NSHostingView(rootView: content)
            host.translatesAutoresizingMaskIntoConstraints = true
            host.autoresizingMask = [.width, .height]
            nsView.contentView = host
        }
    }
}

/// AppKit `NSVisualEffectView` bridge for traditional vibrancy surfaces (under-window, titlebar, sheets).
public struct SafariVisualEffectBackdrop: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var state: NSVisualEffectView.State

    public init(
        material: NSVisualEffectView.Material = .underWindowBackground,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .followsWindowActiveState
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        if nsView.blendingMode != blendingMode { nsView.blendingMode = blendingMode }
        if nsView.state != state { nsView.state = state }
    }
}
