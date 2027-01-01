import AppKit
import SwiftUI

// MARK: - SafariMetrics (macOS 26 Tahoe Pixel-Exact Geometry)

public enum SafariMetrics {
    public enum Window {
        public static let defaultWidth: CGFloat = 1280, defaultHeight: CGFloat = 840, minWidth: CGFloat = 640, minHeight: CGFloat = 440, cornerRadius: CGFloat = 23, trafficLightOriginX: CGFloat = 18, trafficLightOriginY: CGFloat = 18, trafficLightHitSize: CGFloat = 16, trafficLightSpacing: CGFloat = 23, trafficLightCenterY: CGFloat = 26, trafficLightReservedWidth: CGFloat = 92
    }
    public enum TrafficLights {
        public static let closeX: CGFloat = Window.trafficLightOriginX, stepX: CGFloat = Window.trafficLightSpacing, centerY: CGFloat = Window.trafficLightCenterY, hitSize: CGFloat = Window.trafficLightHitSize
    }
    public enum Toolbar {
        public static let height: CGFloat = 52, centerY: CGFloat = 26, capsuleHeight: CGFloat = 36, capsuleCornerRadius: CGFloat = 18, capsuleVerticalInset: CGFloat = 8, horizontalEdgePadding: CGFloat = 8, groupSpacing: CGFloat = 8, itemSpacing: CGFloat = 2, iconButtonWidth: CGFloat = 36, iconButtonHeight: CGFloat = 36, compactActionItemWidth: CGFloat = 37, navPillWidth: CGFloat = 73, sidebarGroupWidth: CGFloat = 68, addressBarMinWidth: CGFloat = 280, addressBarIdealWidth: CGFloat = 512, addressBarMaxWidth: CGFloat = 620, addressBarHeight: CGFloat = 36, addressBarCornerRadius: CGFloat = 18, addressBarHorizontalPadding: CGFloat = 10, addressBarInlineButtonWidth: CGFloat = 26, loadingBarHeight: CGFloat = 2.5, focusRingWidth: CGFloat = 3.5
    }
    public enum ToolbarIcons {
        public static let sidebarSize: CGFloat = 17.0, tabGroupChevronSize: CGFloat = 10.5, navChevronSize: CGFloat = 16.5, actionSize: CGFloat = 16.5, newTabPlusSize: CGFloat = 16.5, urlInlineSize: CGFloat = 13.5, sidebarHeaderSize: CGFloat = 17.0, sidebarRowSize: CGFloat = 15.0, sidebarEyeglassesSize: CGFloat = 14.0, leftCapsuleIconPitch: CGFloat = 28.7, rightCapsuleSlotPitch: CGFloat = 36.0, leftToNavCapsuleGap: CGFloat = 10.5
    }
    public enum Suggestions {
        public static let verticalOffset: CGFloat = 4.5, cornerRadius: CGFloat = 22, extraHorizontalWidth: CGFloat = 160, minWidth: CGFloat = 652, maxHeight: CGFloat = 460, rowHeightSingle: CGFloat = 40.5, rowHeightDouble: CGFloat = 48, rowCornerRadius: CGFloat = 10, rowHorizontalInset: CGFloat = 10.5, badgeSize: CGFloat = 28, badgeCornerRadius: CGFloat = 6.5, iconFromSelectedLeft: CGFloat = 6.0, sectionHeaderTopPadding: CGFloat = 12, sectionHeaderLeading: CGFloat = 16.5
    }
    public enum TabBar {
        public static let separateTotalHeight: CGFloat = 38, separateTrackHeight: CGFloat = 32, separateTrackCornerRadius: CGFloat = 16, separateHorizontalInset: CGFloat = 8, separateBottomPadding: CGFloat = 6, separateTrackEdgeInset: CGFloat = 3.0, compactTrackHeight: CGFloat = 36, compactTrackCornerRadius: CGFloat = 18, compactTrackEdgeInset: CGFloat = 3.0, compactActiveHeight: CGFloat = 30, compactActiveCornerRadius: CGFloat = 15, compactTwoTabMaxTrackWidth: CGFloat = 605, compactThreeTabMaxTrackWidth: CGFloat = 860, compactTabHorizontalPadding: CGFloat = 8, compactDividerHeight: CGFloat = 14, compactDividerOpacity: Double = 0.12, compactActiveUnfocusedMinWidth: CGFloat = 280, tabGap: CGFloat = 1, tabMinWidth: CGFloat = 84, tabMaxWidth: CGFloat = 420, pinnedTabWidth: CGFloat = 38, faviconSize: CGFloat = 16, faviconCornerRadius: CGFloat = 4, closeButtonSize: CGFloat = 16
    }
    public enum Sidebar {
        public static let defaultWidth: CGFloat = 242, minWidth: CGFloat = 200, maxWidth: CGFloat = 340, outerInset: CGFloat = 7, totalLeadingOccupation: CGFloat = 256, cornerRadius: CGFloat = 18, headerHeight: CGFloat = 52, rowHeight: CGFloat = 28, rowCornerRadius: CGFloat = 8, rowHorizontalPadding: CGFloat = 8, sectionHeaderHeight: CGFloat = 18, sectionTopSpacing: CGFloat = 10, iconSize: CGFloat = 14
    }
    public enum StartPage {
        public static let maxContentWidth: CGFloat = 728, horizontalPadding: CGFloat = 36, topPadding: CGFloat = 64, bottomPadding: CGFloat = 72, sectionSpacing: CGFloat = 36, sectionHeaderHeight: CGFloat = 28, sectionHeaderBottomSpacing: CGFloat = 14, favoriteTileWidth: CGFloat = 72, favoriteIconSize: CGFloat = 72, favoriteTileTotalHeight: CGFloat = 119, favoriteIconCornerRadius: CGFloat = 16, favoriteColumnSpacing: CGFloat = 21.5, favoriteRowSpacing: CGFloat = 12, favoriteMaxColumns: Int = 8, privacyCardCornerRadius: CGFloat = 18, privacyCardPadding: CGFloat = 20, privacySubCardCornerRadius: CGFloat = 12, privacySubCardPadding: CGFloat = 14, editButtonWidth: CGFloat = 56, editButtonHeight: CGFloat = 24, editButtonCornerRadius: CGFloat = 12, editButtonInset: CGFloat = 19, customizePopoverWidth: CGFloat = 268, customizePopoverMinHeight: CGFloat = 358, customizePopoverCornerRadius: CGFloat = 18
    }
    public enum TabOverview {
        public static let searchFieldWidth: CGFloat = 180, searchFieldHeight: CGFloat = 24, searchFieldCornerRadius: CGFloat = 12, searchFieldTopInset: CGFloat = 7, searchFieldRightInset: CGFloat = 10, gridHorizontalPadding: CGFloat = 50, gridTopPadding: CGFloat = 32, cardWidth: CGFloat = 320, cardHeight: CGFloat = 214, cardHeaderHeight: CGFloat = 25, cardCornerRadius: CGFloat = 12, gridSpacing: CGFloat = 20, gridRowSpacing: CGFloat = 44, closeButtonSize: CGFloat = 20
    }
    public enum Overlays {
        public static let findBarHeight: CGFloat = 36, findFieldWidth: CGFloat = 420, findFieldHeight: CGFloat = 24, findFieldCornerRadius: CGFloat = 12, downloadsPopoverWidth: CGFloat = 454, downloadsPopoverCornerRadius: CGFloat = 20, downloadsRowHeight: CGFloat = 64, siteInfoPopoverWidth: CGFloat = 320, siteInfoPopoverCornerRadius: CGFloat = 18, statusPillHeight: CGFloat = 22, statusPillCornerRadius: CGFloat = 6, statusPillInset: CGFloat = 8, customizeSheetMaxWidth: CGFloat = 960, customizeSheetHeight: CGFloat = 472, customizeSheetCornerRadius: CGFloat = 22
    }
    public enum Settings {
        public static let windowWidth: CGFloat = 836, nativeWindowWidth: CGFloat = 836, generalHeight: CGFloat = 509, tabsHeight: CGFloat = 465, searchHeight: CGFloat = 354, privacyHeight: CGFloat = 340, extensionsHeight: CGFloat = 600, advancedHeight: CGFloat = 538, minHeight: CGFloat = 340, titlebarHeight: CGFloat = 32, toolbarHeight: CGFloat = 58, tabButtonWidth: CGFloat = 66, tabButtonHeight: CGFloat = 52, tabButtonCornerRadius: CGFloat = 12, tabLayoutCardWidth: CGFloat = 78, tabLayoutCardHeight: CGFloat = 56, tabLayoutCardCornerRadius: CGFloat = 8, tabLayoutCardSpacing: CGFloat = 14, formLabelWidth: CGFloat = 196, formRowSpacing: CGFloat = 12, contentPadding: CGFloat = 24
    }
    public enum Fullscreen {
        public static let menuBarHeight: CGFloat = 30.0, toolbarHoverOffsetY: CGFloat = 30.0, idleLeadingPadding: CGFloat = 6.0, hoverLeadingPadding: CGFloat = 92.0, trafficLightHoverCenterY: CGFloat = 55.8, placeholderTitle = "点按以退出全屏幕", placeholderFontSize: CGFloat = 26.0, placeholderBlurRadius: CGFloat = 38.0, placeholderVeilLightOpacity: Double = 0.56, placeholderVeilDarkOpacity: Double = 0.52, placeholderTextLightOpacity: Double = 0.34, placeholderTextDarkOpacity: Double = 0.42, videoEnterDuration: TimeInterval = 0.45, videoExitDuration: TimeInterval = 0.52, placeholderIconName = "play.tv", placeholderIconSize: CGFloat = 44.0, placeholderButtonTitle = "退出全屏", placeholderBackground = Color(red: 0.110, green: 0.110, blue: 0.118)
    }
    public enum Scrollbar {
        public static let trackWidth: CGFloat = 12, thumbWidth: CGFloat = 6, thumbHoverWidth: CGFloat = 9, rightInset: CGFloat = 3, cornerRadius: CGFloat = 3.0
        public static let injectedCSS = "::-webkit-scrollbar{width:12px;height:12px;background:transparent;}::-webkit-scrollbar-track,::-webkit-scrollbar-corner{background:transparent;}::-webkit-scrollbar-track:hover{background:rgba(0,0,0,0.03);border-left:0.5px solid rgba(0,0,0,0.08);}::-webkit-scrollbar-thumb{background-color:rgba(0,0,0,0.43);border-radius:999px;border:3px solid transparent;background-clip:content-box;min-height:36px;}::-webkit-scrollbar-thumb:hover{background-color:rgba(0,0,0,0.58);border:1.5px solid transparent;background-clip:content-box;}@media(prefers-color-scheme:dark){::-webkit-scrollbar-track:hover{background:rgba(255,255,255,0.05);border-left:0.5px solid rgba(255,255,255,0.10);}::-webkit-scrollbar-thumb{background-color:rgba(255,255,255,0.43);}::-webkit-scrollbar-thumb:hover{background-color:rgba(255,255,255,0.60);}}"
    }
}

// MARK: - SafariColors

public enum SafariColors {
    private static func nsRGB(_ hex: UInt32, _ alpha: CGFloat) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
    public static func dyn(_ lightHex: UInt32, _ darkHex: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        let l = nsRGB(lightHex, lightAlpha), d = nsRGB(darkHex, darkAlpha)
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l })
    }
    public static let startPageBackground = dyn(0xEEEEEE, 0x2E2E30), toolbarTint = dyn(0xFBFBFD, 0x2C2C2E, lightAlpha: 0.78, darkAlpha: 0.78), capsuleTrackBackground = dyn(0xE8E8EA, 0xFFFFFF, lightAlpha: 0.86, darkAlpha: 0.10), activeCapsuleBackground = dyn(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.94, darkAlpha: 0.17)
    public static let capsuleHoverBackground = dyn(0x000000, 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.08), capsuleRimHighlight = dyn(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.85, darkAlpha: 0.22), capsuleBorder = dyn(0x000000, 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.14), sidebarBackground = dyn(0xF3F3F4, 0x2A2A2C, lightAlpha: 0.84, darkAlpha: 0.84)
    public static let sidebarSelectedRow = dyn(0x007AFF, 0x0A84FF, lightAlpha: 0.12, darkAlpha: 0.22), privacyCardBackground = dyn(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.74, darkAlpha: 0.12), privacySubCardBackground = dyn(0xF5F5F6, 0x000000, lightAlpha: 0.92, darkAlpha: 0.72), settingsSelectedTabBackground = dyn(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.96, darkAlpha: 0.14)
    public static let privateModeChromeTint = dyn(0x3D384D, 0x241F38, lightAlpha: 0.18, darkAlpha: 0.42), controlAccent = Color(nsColor: .controlAccentColor), linkAccent = Color(nsColor: .linkColor), loadingBarBlue = Color(nsColor: .controlAccentColor)
    public static let focusRing = Color(nsColor: .keyboardFocusIndicatorColor), focusCursorBlue = Color(red: 0.0, green: 0.569, blue: 1.0), coolNeutralTrackLight = Color(red: 0.855, green: 0.855, blue: 0.870), coolNeutralTrackDark = Color(red: 0.235, green: 0.245, blue: 0.260)
    public static let privacyShieldGreen = Color(red: 0.20, green: 0.78, blue: 0.35), primaryText = Color.primary, secondaryText = Color.secondary, tertiaryText = Color(nsColor: .tertiaryLabelColor), divider = Color(nsColor: .separatorColor)
    public static func suggestionSelectionFill(colorScheme: ColorScheme) -> Color { Color(nsColor: .selectedContentBackgroundColor).opacity(colorScheme == .dark ? 0.72 : 0.62) }
    public static func menuSelectionFill(colorScheme: ColorScheme) -> Color { Color(nsColor: .selectedContentBackgroundColor).opacity(colorScheme == .dark ? 0.74 : 0.68) }
    public static func toolbarIcon(isActiveWindow: Bool, isEnabled: Bool = true, colorScheme: ColorScheme = .light) -> Color {
        Color.primary.opacity(!isEnabled ? (isActiveWindow ? (colorScheme == .dark ? 0.32 : 0.28) : 0.20) : (isActiveWindow ? (colorScheme == .dark ? 0.92 : 0.85) : 0.42))
    }
    public static func toolbarInlineIcon(isActiveWindow: Bool) -> Color { Color.primary.opacity(isActiveWindow ? 0.58 : 0.32) }
    public static func sidebarIcon(isActiveWindow: Bool, isSelected: Bool = false, colorScheme: ColorScheme = .light) -> Color {
        isSelected ? (isActiveWindow ? controlAccent : Color.primary.opacity(0.55)) : Color.primary.opacity(isActiveWindow ? (colorScheme == .dark ? 0.90 : 0.85) : 0.38)
    }
    public static func tabTitleColor(isActiveWindow: Bool, isActiveTab: Bool) -> Color {
        Color.primary.opacity(isActiveWindow ? (isActiveTab ? 0.90 : 0.68) : (isActiveTab ? 0.55 : 0.42))
    }
}

// MARK: - SafariTypography & SafariSymbols & SafariAnimation

public enum SafariTypography {
    public static let urlBar = Font.system(size: 13, weight: .regular), urlBarEditing = Font.system(size: 13, weight: .regular), tabTitle = Font.system(size: 12, weight: .regular), tabTitleActive = Font.system(size: 12, weight: .medium)
    public static let startPageSectionTitle = Font.system(size: 20, weight: .bold), startPageAction = Font.system(size: 13, weight: .regular), favoriteLabel = Font.system(size: 11, weight: .regular), favoriteMonogram = Font.system(size: 32, weight: .medium, design: .rounded)
    public static let privacyBody = Font.system(size: 14, weight: .regular), privacyMetricCaption = Font.system(size: 11, weight: .regular), privacyMetricValue = Font.system(size: 22, weight: .semibold, design: .rounded), privacyHighlight = Font.system(size: 15, weight: .semibold)
    public static let sidebarSectionHeader = Font.system(size: 11, weight: .semibold), sidebarRow = Font.system(size: 13, weight: .regular), sidebarRowSelected = Font.system(size: 13, weight: .medium)
    public static let settingsWindowTitle = Font.system(size: 13, weight: .semibold), settingsTabLabel = Font.system(size: 11, weight: .regular), settingsLabel = Font.system(size: 13, weight: .regular), settingsFootnote = Font.system(size: 11, weight: .regular)
    public static let popoverTitle = Font.system(size: 13, weight: .semibold), popoverBody = Font.system(size: 12, weight: .regular), statusPill = Font.system(size: 11, weight: .regular), badge = Font.system(size: 10, weight: .semibold)
}

public enum SafariSymbols {
    public static let sidebar = "sidebar.left", tabGroupChevron = "chevron.down", newTabGroup = "plus.square.on.square", back = "chevron.left", forward = "chevron.right", pageSettings = "slider.horizontal.3", pageMenu = "rectangle.topthird.inset.filled", secureLock = "lock.fill", insecureWarning = "exclamationmark.triangle.fill"
    public static let search = "magnifyingglass", reload = "arrow.clockwise", stop = "xmark", downloads = "arrow.down.circle", share = "square.and.arrow.up", newTab = "plus", tabOverview = "square.on.square", extensions = "puzzlepiece.extension", home = "house", startPage = "square.grid.3x3", print = "printer", devTools = "wrench.and.screwdriver"
    public static let audioPlaying = "speaker.wave.2.fill", audioMuted = "speaker.slash.fill", pinned = "pin.fill", favorites = "star", bookmarks = "book", bookmarkFolder = "folder", readingList = "eyeglasses", history = "clock", privacyShield = "shield.lefthalf.filled", recentlyClosed = "square.on.square", backgroundImage = "photo", globe = "globe"
    public static let settingsGeneral = "gearshape", settingsTabs = "square.on.square", settingsSearch = "magnifyingglass", settingsPrivacy = "hand.raised", settingsAppearance = "paintbrush", settingsExtensions = "puzzlepiece.extension", settingsAdvanced = "gearshape.2"
}

public enum SafariAnimation {
    public static let sidebarToggle = Animation.spring(response: 0.28, dampingFraction: 0.88), tabSwitch = Animation.spring(response: 0.24, dampingFraction: 0.88), tabSlide = Animation.spring(response: 0.26, dampingFraction: 0.86), focusExpand = Animation.spring(response: 0.24, dampingFraction: 0.86)
    public static let focusRing = Animation.easeOut(duration: 0.18), tabOverview = Animation.spring(response: 0.32, dampingFraction: 0.86), hover = Animation.easeOut(duration: 0.12), loadingBar = Animation.easeOut(duration: 0.20), popover = Animation.spring(response: 0.24, dampingFraction: 0.85)
}

// MARK: - Native macOS 26 Liquid Glass Helpers

public enum SafariGlassSurfaceStyle: Sendable { case regular, clear, capsuleTrack, activeCapsule, sidebar, popover }

public struct SafariGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    let style: SafariGlassSurfaceStyle, shape: S, tint: Color?, interactive: Bool
    public init(style: SafariGlassSurfaceStyle = .regular, shape: S, tint: Color? = nil, interactive: Bool = false, intensity: Double = 1.0) {
        self.style = style; self.shape = shape; self.tint = tint; self.interactive = interactive; _ = intensity
    }
    @ViewBuilder public func body(content: Content) -> some View {
        let dark = colorScheme == .dark, inactive = controlActiveState == .inactive
        if #available(macOS 26.0, *) {
            let bg: Color = style == .capsuleTrack ? (dark ? SafariColors.coolNeutralTrackDark.opacity(0.68) : SafariColors.coolNeutralTrackLight.opacity(0.76)) : (style == .activeCapsule && inactive ? Color.white.opacity(dark ? 0.15 : 0.86) : .clear)
            let border: Color = (style == .activeCapsule && inactive) ? (dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)) : .clear
            content
                .background { shape.fill(bg).allowsHitTesting(false) }
                .overlay { ZStack { shape.fill((style == .capsuleTrack ? tint?.opacity(0.24) : nil) ?? .clear); shape.strokeBorder(border, lineWidth: 0.5) }.allowsHitTesting(false) }
                .glassEffect(resolvedGlass(dark: dark, inactive: inactive), in: shape)
        } else {
            content.background { shape.fill(.ultraThinMaterial).overlay { shape.fill((tint ?? .clear).opacity(tint == nil ? 0 : 0.18)) } }
        }
    }
    @available(macOS 26.0, *)
    private func resolvedGlass(dark: Bool, inactive: Bool) -> Glass {
        if style == .capsuleTrack || (style == .activeCapsule && inactive) { return .identity }
        var base: Glass = style == .clear ? .clear : .regular
        if let tint { base = base.tint(tint) }
        else if style == .regular && dark && !inactive { base = base.tint(Color.white.opacity(0.08)) }
        else if style == .activeCapsule { base = base.tint(Color.white.opacity(dark ? 0.18 : 0.65)) }
        else if style == .sidebar && dark { base = base.tint(Color.white.opacity(0.06)) }
        return interactive ? base.interactive(true) : base
    }
}

public extension View {
    func safariGlass<S: InsettableShape>(_ style: SafariGlassSurfaceStyle = .regular, in shape: S = Capsule(), tint: Color? = nil, interactive: Bool = false, intensity: Double = 1.0) -> some View {
        modifier(SafariGlassModifier(style: style, shape: shape, tint: tint, interactive: interactive, intensity: intensity))
    }
    func safariGlassCard(cornerRadius: CGFloat = SafariMetrics.Sidebar.cornerRadius, style: SafariGlassSurfaceStyle = .popover, tint: Color? = nil, intensity: Double = 1.0) -> some View {
        safariGlass(style, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: tint, interactive: false, intensity: intensity)
    }
}

public struct SafariGlassContainer<Content: View>: View {
    private let spacing: CGFloat, content: () -> Content
    public init(spacing: CGFloat = SafariMetrics.Toolbar.groupSpacing, @ViewBuilder content: @escaping () -> Content) { self.spacing = spacing; self.content = content }
    public var body: some View { if #available(macOS 26.0, *) { GlassEffectContainer(spacing: spacing) { content() } } else { content() } }
}

@available(macOS 26.0, *)
public struct SafariNSGlassBackdrop: NSViewRepresentable {
    public var style: NSGlassEffectView.Style, cornerRadius: CGFloat, tintColor: NSColor?
    public init(style: NSGlassEffectView.Style = .regular, cornerRadius: CGFloat = SafariMetrics.Toolbar.capsuleCornerRadius, tintColor: NSColor? = nil) { self.style = style; self.cornerRadius = cornerRadius; self.tintColor = tintColor }
    public func makeNSView(context: Context) -> NSGlassEffectView { let v = NSGlassEffectView(); updateNSView(v, context: context); return v }
    public func updateNSView(_ v: NSGlassEffectView, context: Context) {
        if v.style != style { v.style = style }; if v.cornerRadius != cornerRadius { v.cornerRadius = cornerRadius }; if v.tintColor != tintColor { v.tintColor = tintColor }
    }
}

@available(macOS 26.0, *)
public struct SafariNSGlassHost<Content: View>: NSViewRepresentable {
    public var style: NSGlassEffectView.Style, cornerRadius: CGFloat, tintColor: NSColor?
    private let content: Content
    public init(style: NSGlassEffectView.Style = .regular, cornerRadius: CGFloat = SafariMetrics.Toolbar.capsuleCornerRadius, tintColor: NSColor? = nil, @ViewBuilder content: () -> Content) { self.style = style; self.cornerRadius = cornerRadius; self.tintColor = tintColor; self.content = content() }
    private func makeHost() -> NSHostingView<Content> {
        let h = NSHostingView(rootView: content); h.safeAreaRegions = []; h.sizingOptions = []; h.translatesAutoresizingMaskIntoConstraints = true; h.autoresizingMask = [.width, .height]; return h
    }
    public func makeNSView(context: Context) -> NSGlassEffectView { let v = NSGlassEffectView(); v.contentView = makeHost(); updateNSView(v, context: context); return v }
    public func updateNSView(_ v: NSGlassEffectView, context: Context) {
        if v.style != style { v.style = style }; if v.cornerRadius != cornerRadius { v.cornerRadius = cornerRadius }; if v.tintColor != tintColor { v.tintColor = tintColor }
        if let h = v.contentView as? NSHostingView<Content> { h.rootView = content } else { v.contentView = makeHost() }
    }
}

public struct SafariVisualEffectBackdrop: NSViewRepresentable {
    public var material: NSVisualEffectView.Material, blendingMode: NSVisualEffectView.BlendingMode, state: NSVisualEffectView.State
    public init(material: NSVisualEffectView.Material = .underWindowBackground, blendingMode: NSVisualEffectView.BlendingMode = .behindWindow, state: NSVisualEffectView.State = .followsWindowActiveState) { self.material = material; self.blendingMode = blendingMode; self.state = state }
    public func makeNSView(context: Context) -> NSVisualEffectView { let v = NSVisualEffectView(); updateNSView(v, context: context); return v }
    public func updateNSView(_ v: NSVisualEffectView, context: Context) {
        if v.material != material { v.material = material }; if v.blendingMode != blendingMode { v.blendingMode = blendingMode }; if v.state != state { v.state = state }
    }
}
