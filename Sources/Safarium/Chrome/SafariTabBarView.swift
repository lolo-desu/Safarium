import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Separate Tab Bar (38 pt below toolbar, 32 pt recessed capsule track)

public struct SafariSeparateTabBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID?
    @State private var hoveredTabId: UUID?
    @Namespace private var separateTabNamespace

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    public var body: some View {
        let tabs = windowState.visibleTabs
        GeometryReader { geo in
            let availableWidth = max(0, geo.size.width)
            let pinnedCount = tabs.filter(\.isPinned).count
            let regularCount = tabs.count - pinnedCount
            let dividerTotal = CGFloat(max(0, tabs.count - 1))
            let minRegularTabWidth: CGFloat = 100
            let pinnedTotal = CGFloat(pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth
            let requiredWidth = pinnedTotal + CGFloat(regularCount) * minRegularTabWidth + dividerTotal
            let needsScroll = availableWidth > 0 && requiredWidth > availableWidth

            if needsScroll {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        separateTabRow(tabs: tabs, regularTabWidth: minRegularTabWidth)
                            .frame(height: geo.size.height)
                    }
                    .frame(width: availableWidth, height: geo.size.height)
                    .clipShape(Capsule())
                    .onAppear {
                        if let activeId = windowState.activeTabId {
                            proxy.scrollTo(activeId, anchor: .center)
                        }
                    }
                    .onChange(of: windowState.activeTabId) { _, activeId in
                        guard let activeId else { return }
                        withAnimation(SafariAnimation.tabSlide) {
                            proxy.scrollTo(activeId, anchor: .center)
                        }
                    }
                }
            } else {
                let equalRegularWidth: CGFloat? = regularCount > 0 && availableWidth > 0
                    ? max(0, (availableWidth - pinnedTotal - dividerTotal) / CGFloat(regularCount))
                    : nil
                separateTabRow(tabs: tabs, regularTabWidth: equalRegularWidth)
                    .frame(width: availableWidth, height: geo.size.height)
            }
        }
        .padding(SafariMetrics.TabBar.separateTrackEdgeInset)
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: SafariMetrics.TabBar.separateTrackHeight)
        .safariGlass(
            .capsuleTrack,
            in: Capsule(),
            tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil,
            interactive: false
        )
        .padding(.horizontal, SafariMetrics.TabBar.separateHorizontalInset)
        .padding(.bottom, SafariMetrics.TabBar.separateBottomPadding)
        .frame(height: SafariMetrics.TabBar.separateTotalHeight)
        .animation(SafariAnimation.tabSlide, value: windowState.activeTabId)
        .onChange(of: windowState.activeTabId) { _, _ in
            hoveredTabId = nil
        }
    }

    @ViewBuilder
    private func separateTabRow(tabs: [TabItem], regularTabWidth: CGFloat?) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let isActive = tab.id == windowState.activeTabId
                if index > 0 {
                    let prev = tabs[index - 1]
                    let showDivider = prev.id != windowState.activeTabId
                        && !isActive
                        && prev.id != hoveredTabId
                        && tab.id != hoveredTabId
                    TabSeparatorDivider(height: SafariMetrics.TabBar.compactDividerHeight, isVisible: showDivider)
                }

                SafariTabCellView(
                    appState: appState,
                    windowState: windowState,
                    tab: tab,
                    isActive: isActive,
                    isCompactTrack: false,
                    canClose: tabs.count > 1 || !tab.isStartPage,
                    fixedWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : regularTabWidth,
                    activeSlideNamespace: separateTabNamespace,
                    activeSlideID: "separateActiveTabPill",
                    onHoverChanged: { hovering in
                        if hovering {
                            hoveredTabId = tab.id
                        } else if hoveredTabId == tab.id {
                            hoveredTabId = nil
                        }
                    }
                )
                .id(tab.id)
                .onDrag {
                    draggedTabId = tab.id
                    return NSItemProvider(object: tab.id.uuidString as NSString)
                }
                .onDrop(of: [UTType.text], delegate: TabReorderDropDelegate(
                    targetTabId: tab.id,
                    draggedTabId: $draggedTabId,
                    appState: appState,
                    windowState: windowState
                ))
            }
        }
    }
}

// MARK: - Compact Tab Strip (36 pt inline track inside 52 pt toolbar; active tab = Address Bar)

public struct SafariCompactTabStripView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID?
    @State private var hoveredTabId: UUID?
    @Namespace private var compactTabNamespace

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    public var body: some View {
        let tabs = windowState.visibleTabs
        let isFocused = windowState.isAddressBarFocused
        if tabs.count <= 1 {
            // Photo A: Single-tab Compact wraps the 30pt (r=15pt) active URL pill inside the 512x36pt (r=18pt, 3pt concentric inset)
            // adaptive soft outer track so unfocused shows Photo A's 3pt outer border and focusing fills it with zero outer frame jump!
            let targetWidth: CGFloat = SafariMetrics.Toolbar.addressBarIdealWidth
            SafariAddressBarView(
                appState: appState,
                windowState: windowState,
                isCompactMode: true
            )
            .frame(height: SafariMetrics.TabBar.compactActiveHeight)
            .padding(SafariMetrics.TabBar.compactTrackEdgeInset)
            .frame(minWidth: 160, idealWidth: targetWidth, maxWidth: targetWidth)
            .frame(height: SafariMetrics.TabBar.compactTrackHeight)
            .background {
                Capsule()
                    .fill(
                        colorScheme == .dark
                            ? Color.white.opacity(0.085)
                            : Color.black.opacity(0.058)
                    )
                    .overlay {
                        if windowState.isPrivate {
                            Capsule()
                                .fill(SafariColors.privateModeChromeTint.opacity(0.22))
                        }
                    }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.04),
                radius: 6,
                x: 0,
                y: 1.5
            )
        } else {
            GeometryReader { geo in
                let availableSpan = max(0, geo.size.width)
                // Graceful centered max track width on wide displays (Photo 4: 2 tabs ~740pt centered, expanding smoothly for 3+)
                let maxTrackWidth: CGFloat = {
                    switch tabs.count {
                    case 2: return SafariMetrics.TabBar.compactTwoTabMaxTrackWidth
                    case 3: return SafariMetrics.TabBar.compactThreeTabMaxTrackWidth
                    default: return availableSpan
                    }
                }()
                let trackWidth = min(availableSpan, maxTrackWidth)

                // Concentric 3.0pt gap all around inside the 36pt (r=18pt) Compact track (`30pt` active pill, `r=15pt`),
                // matching `active/04-webpage-compact-tabs.png` and giving the 3.5pt outer focus ring room to expand concentrically (Photo 4)!
                let edgePad: CGFloat = SafariMetrics.TabBar.compactTrackEdgeInset
                let innerWidth = max(0, trackWidth - edgePad * 2)
                let innerHeight = SafariMetrics.TabBar.compactActiveHeight

                let activeIsPinned = windowState.activeTab?.isPinned == true
                let pinnedCount = tabs.filter(\.isPinned).count
                let inactiveRegularCount = max(0, tabs.count - pinnedCount - (activeIsPinned ? 0 : 1))
                let dividerTotal = CGFloat(max(0, tabs.count - 1))
                let pinnedTotal = CGFloat(pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth
                let usableWidth = max(0, innerWidth - pinnedTotal - dividerTotal)
                let minRegularTabWidth: CGFloat = 84
                let minActiveScrollThreshold: CGFloat = min(240, max(160, usableWidth * 0.31))
                let requiredWidth = pinnedTotal
                    + minActiveScrollThreshold
                    + CGFloat(inactiveRegularCount) * minRegularTabWidth
                    + dividerTotal
                let needsScroll = innerWidth > 0 && requiredWidth > innerWidth

                Group {
                    if needsScroll {
                        let scrolledAddressWidth: CGFloat = isFocused
                            ? min(440, max(260, innerWidth * 0.50))
                            : min(278, max(180, innerWidth * 0.34))
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                compactTabRow(
                                    tabs: tabs,
                                    innerHeight: innerHeight,
                                    inactiveRegularWidth: minRegularTabWidth,
                                    activeAddressWidth: scrolledAddressWidth
                                )
                                .padding(.horizontal, edgePad)
                                .frame(height: SafariMetrics.TabBar.compactTrackHeight)
                            }
                            .frame(width: trackWidth, height: SafariMetrics.TabBar.compactTrackHeight)
                            .clipShape(Capsule())
                            .onAppear {
                                if let activeId = windowState.activeTabId {
                                    proxy.scrollTo(activeId, anchor: .center)
                                }
                            }
                            .onChange(of: windowState.activeTabId) { _, activeId in
                                guard let activeId else { return }
                                withAnimation(SafariAnimation.tabSlide) {
                                    proxy.scrollTo(activeId, anchor: .center)
                                }
                            }
                            .onChange(of: windowState.isAddressBarFocused) { _, focused in
                                guard focused, let activeId = windowState.activeTabId else { return }
                                withAnimation(SafariAnimation.focusExpand) {
                                    proxy.scrollTo(activeId, anchor: .center)
                                }
                            }
                        }
                    } else {
                        // Exact native macOS 26 Safari Compact width distribution:
                        // - Unfocused: equal split when equalShare >= ~280pt (2-tab 50/50, 3-tab 33/33/33);
                        //   for 4+ tabs, active URL pill holds ~278.5pt (31% of track) and inactive tabs split remainder equally (~206.5pt x 3)!
                        // - Focused: 2-tab matches Photo 4 (~384pt focused + ~354pt inactive); 3+ tabs expand gently so inactive titles stay readable.
                        let activeWidth: CGFloat = {
                            guard inactiveRegularCount > 0 else { return usableWidth }
                            if isFocused {
                                if tabs.count == 2 {
                                    return min(404, max(320, usableWidth * 0.52))
                                }
                                let expandedTarget = min(460, max(320, usableWidth * 0.46))
                                let maxSafeExpanded = max(220, usableWidth - CGFloat(inactiveRegularCount) * 84)
                                return min(expandedTarget, maxSafeExpanded)
                            } else {
                                let equalShare = usableWidth / CGFloat(inactiveRegularCount + 1)
                                let minActivePreferred = min(
                                    SafariMetrics.TabBar.compactActiveUnfocusedMinWidth,
                                    max(180, usableWidth * 0.31)
                                )
                                return max(equalShare, minActivePreferred)
                            }
                        }()
                        let inactiveWidth: CGFloat = inactiveRegularCount > 0
                            ? max(0, (usableWidth - activeWidth) / CGFloat(inactiveRegularCount))
                            : 0

                        compactTabRow(
                            tabs: tabs,
                            innerHeight: innerHeight,
                            inactiveRegularWidth: inactiveWidth,
                            activeAddressWidth: activeWidth
                        )
                        .frame(width: innerWidth, height: innerHeight)
                        .frame(width: trackWidth, height: SafariMetrics.TabBar.compactTrackHeight)
                    }
                }
                .background {
                    Capsule()
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.085)
                                : Color.black.opacity(0.058)
                        )
                        .overlay {
                            if windowState.isPrivate {
                                Capsule()
                                    .fill(SafariColors.privateModeChromeTint.opacity(0.22))
                            }
                        }
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.04),
                    radius: 6,
                    x: 0,
                    y: 1.5
                )
                .frame(width: availableSpan, height: SafariMetrics.TabBar.compactTrackHeight, alignment: .center)
            }
            .frame(minWidth: 160, maxWidth: .infinity)
            .frame(height: SafariMetrics.TabBar.compactTrackHeight)
            .animation(SafariAnimation.focusExpand, value: isFocused)
            .animation(SafariAnimation.tabSlide, value: windowState.activeTabId)
            .animation(SafariAnimation.tabSlide, value: tabs.count)
            .onChange(of: windowState.activeTabId) { _, _ in
                hoveredTabId = nil
            }
        }
    }

    @ViewBuilder
    private func compactTabRow(
        tabs: [TabItem],
        innerHeight: CGFloat,
        inactiveRegularWidth: CGFloat,
        activeAddressWidth: CGFloat
    ) -> some View {
        let activeIsPinned = windowState.activeTab?.isPinned == true
        let lastPinnedIndex = tabs.lastIndex(where: { $0.isPinned })

        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let isActive = tab.id == windowState.activeTabId
                let prev = index > 0 ? tabs[index - 1] : nil
                let insertedAddressBefore = activeIsPinned && lastPinnedIndex == index - 1

                if index > 0 && !insertedAddressBefore {
                    let showDivider = prev?.id != windowState.activeTabId
                        && !isActive
                        && prev?.id != hoveredTabId
                        && tab.id != hoveredTabId
                    TabSeparatorDivider(height: SafariMetrics.TabBar.compactDividerHeight, isVisible: showDivider)
                }

                if isActive && !tab.isPinned {
                    // Do NOT wrap active SafariAddressBarView in `.onDrag` so single-click focus & URL text drag-selection are never intercepted
                    SafariAddressBarView(
                        appState: appState,
                        windowState: windowState,
                        isCompactMode: true,
                        onCloseTab: {
                            appState.closeTab(tab.id, in: windowState)
                        }
                    )
                    .frame(width: max(140, activeAddressWidth), height: innerHeight)
                    .matchedGeometryEffect(id: "compactActiveTabPill", in: compactTabNamespace)
                    .zIndex(2)
                    .id(tab.id)
                    .contextMenu {
                        tabContextMenu(for: tab)
                    }
                    .onDrop(of: [UTType.text], delegate: TabReorderDropDelegate(
                        targetTabId: tab.id,
                        draggedTabId: $draggedTabId,
                        appState: appState,
                        windowState: windowState
                    ))
                } else {
                    SafariTabCellView(
                        appState: appState,
                        windowState: windowState,
                        tab: tab,
                        isActive: isActive,
                        isCompactTrack: true,
                        canClose: true,
                        fixedWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : inactiveRegularWidth,
                        activeSlideNamespace: compactTabNamespace,
                        activeSlideID: "compactActiveTabPill",
                        onHoverChanged: { hovering in
                            if hovering {
                                hoveredTabId = tab.id
                            } else if hoveredTabId == tab.id {
                                hoveredTabId = nil
                            }
                        }
                    )
                    .frame(height: innerHeight)
                    .id(tab.id)
                    .onDrag {
                        draggedTabId = tab.id
                        return NSItemProvider(object: tab.id.uuidString as NSString)
                    }
                    .onDrop(of: [UTType.text], delegate: TabReorderDropDelegate(
                        targetTabId: tab.id,
                        draggedTabId: $draggedTabId,
                        appState: appState,
                        windowState: windowState
                    ))
                }

                // If a pinned tab is active in Compact mode, show inline URL pill right after pinned tabs
                if activeIsPinned && index == lastPinnedIndex {
                    SafariAddressBarView(
                        appState: appState,
                        windowState: windowState,
                        isCompactMode: true
                    )
                    .frame(width: max(140, activeAddressWidth), height: innerHeight)
                    .padding(.horizontal, 1)
                }
            }
        }
    }

    @ViewBuilder
    private func tabContextMenu(for tab: TabItem) -> some View {
        TabContextMenuItems(appState: appState, windowState: windowState, tab: tab)
    }
}

// MARK: - Subtle Divider Between Adjacent Inactive Tabs

private struct TabSeparatorDivider: View {
    @Environment(\.controlActiveState) private var controlActiveState
    let height: CGFloat
    let isVisible: Bool

    var body: some View {
        let isActiveWindow = controlActiveState != .inactive
        Rectangle()
            .fill(Color.primary.opacity(isVisible ? (isActiveWindow ? SafariMetrics.TabBar.compactDividerOpacity : 0.07) : 0.0))
            .frame(width: 1, height: height)
            .allowsHitTesting(false)
    }
}

// MARK: - Single Tab Cell

private struct SafariTabCellView: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem
    let isActive: Bool
    let isCompactTrack: Bool
    let canClose: Bool
    var fixedWidth: CGFloat? = nil
    var activeSlideNamespace: Namespace.ID? = nil
    var activeSlideID: String = "activeTabPill"
    var onHoverChanged: (Bool) -> Void = { _ in }

    @State private var isHovering: Bool = false
    @State private var isHoveringClose: Bool = false

    var body: some View {
        ZStack {
            // Full-capsule click hit area (every pixel inside the capsule switches tabs cleanly)
            Button {
                if windowState.isAddressBarFocused {
                    appState.dismissAddressBarFocus(in: windowState)
                }
                withAnimation(SafariAnimation.tabSlide) {
                    appState.selectTab(tab.id, in: windowState)
                }
            } label: {
                ZStack {
                    // Sub-visible fill + Capsule contentShape guarantees 100% full-capsule hit-testing over window drag backdrop
                    Color.primary.opacity(0.0001)
                    if tab.isPinned {
                        pinnedContent
                    } else {
                        regularLabelContent
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            // Non-nested overlay controls (close button & audio mute) so they never block full-capsule tab clicks
            if !tab.isPinned {
                regularAccessoryOverlay
            }
        }
        .frame(
            minWidth: fixedWidth ?? (tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : 0),
            maxWidth: fixedWidth ?? (tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : .infinity)
        )
        .frame(maxHeight: .infinity)
        .modifier(TabCellSurfaceModifier(
            isActive: isActive,
            isHovering: isHovering,
            isPrivate: windowState.isPrivate,
            activeSlideNamespace: activeSlideNamespace,
            activeSlideID: activeSlideID
        ))
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
            if !hovering {
                isHoveringClose = false
            }
            onHoverChanged(hovering)
        }
        .onChange(of: windowState.activeTabId) { _, _ in
            isHovering = false
            isHoveringClose = false
        }
        .onDisappear {
            isHovering = false
            isHoveringClose = false
        }
        .contextMenu {
            TabContextMenuItems(appState: appState, windowState: windowState, tab: tab)
        }
    }

    private var pinnedContent: some View {
        ZStack {
            tabFavicon
            if tab.isAudioPlaying || tab.isMuted {
                Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying)
                    .font(.system(size: 8))
                    .foregroundStyle(SafariColors.controlAccent)
                    .offset(x: 9, y: -6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var regularLabelContent: some View {
        // Tight resting padding (8pt) prevents 1-char truncation (`哔...`) when 4-5 tabs are open (Photo 3 vs Photo 4)
        let leadingPad: CGFloat = (isHovering && canClose)
            ? 24
            : SafariMetrics.TabBar.compactTabHorizontalPadding
        let trailingPad: CGFloat = (tab.isAudioPlaying || tab.isMuted || tab.isLoading)
            ? 22
            : SafariMetrics.TabBar.compactTabHorizontalPadding
        return HStack(spacing: 5) {
            if appState.settingsStore.settings.showWebsiteIconsInTabs {
                tabFavicon
                    .opacity(isActiveWindow ? 1.0 : 0.55)
            }
            Text(tab.displayTitle)
                .font(isActive ? SafariTypography.tabTitleActive : SafariTypography.tabTitle)
                .foregroundStyle(tabTitleInk)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.leading, leadingPad)
        .padding(.trailing, trailingPad)
    }

    private var tabTitleInk: Color {
        if isActiveWindow {
            return Color.primary.opacity(isActive ? 0.90 : 0.76)
        }
        return Color.primary.opacity(isActive ? 0.56 : 0.45)
    }

    private var regularAccessoryOverlay: some View {
        // Leading close button on hover & trailing audio / loading indicator
        HStack(spacing: 0) {
            if isHovering && canClose {
                Button {
                    withAnimation(SafariAnimation.tabSwitch) {
                        appState.closeTab(tab.id, in: windowState)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(
                            isActiveWindow
                                ? Color.primary.opacity(isHoveringClose ? 0.88 : 0.62)
                                : Color.primary.opacity(0.42)
                        )
                        .frame(
                            width: SafariMetrics.TabBar.closeButtonSize,
                            height: SafariMetrics.TabBar.closeButtonSize
                        )
                        .background(
                            Circle()
                                .fill(isHoveringClose ? Color.primary.opacity(0.14) : SafariColors.capsuleHoverBackground)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("关闭标签页")
                .onHover { hovering in
                    isHoveringClose = hovering
                }
            }

            Spacer(minLength: 0)
                .allowsHitTesting(false)

            if tab.isAudioPlaying || tab.isMuted {
                Button {
                    appState.toggleMuteTab(tab.id, in: windowState)
                } label: {
                    Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying)
                        .font(.system(size: 10.5))
                        .foregroundStyle(tab.isMuted ? .secondary : SafariColors.controlAccent)
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(tab.isMuted ? "取消静音" : "将标签页静音")
            } else if tab.isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private var tabFavicon: some View {
        if tab.isStartPage {
            // Native macOS 26 Safari Start Page tab uses outline `star` (active/04, active/05, active/05b)
            Image(systemName: SafariSymbols.favorites)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(
                    isActiveWindow
                        ? Color.primary.opacity(isActive ? 0.80 : 0.70)
                        : Color.primary.opacity(0.42)
                )
                .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
        } else if let img = appState.favicon(for: tab.urlString) {
            let appearance = StartPageColorHelper.faviconAppearance(for: img)
            let needsLightChip = colorScheme == .dark && !appearance.isFullBleed && !appearance.needsDarkBacking
            if needsLightChip {
                ZStack {
                    RoundedRectangle(cornerRadius: SafariMetrics.TabBar.faviconCornerRadius, style: .continuous)
                        .fill(Color.white)
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(1.5)
                }
                .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
                .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.TabBar.faviconCornerRadius, style: .continuous))
            } else {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
                    .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.TabBar.faviconCornerRadius, style: .continuous))
            }
        } else {
            // Native Safari 26 mid-gray (#6E6E73) monogram badge with crisp white letter (active/04, active/05b)
            ZStack {
                RoundedRectangle(cornerRadius: SafariMetrics.TabBar.faviconCornerRadius, style: .continuous)
                    .fill(Color(nsColor: NSColor(srgbRed: 0.44, green: 0.44, blue: 0.46, alpha: 1.0)))
                Text(String(tab.displayDomain.prefix(1)).uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
        }
    }
}

/// Pure native macOS 26 Liquid Glass active tab pill with optional `matchedGeometryEffect` slide animation.
private struct TabCellSurfaceModifier: ViewModifier {
    let isActive: Bool
    let isHovering: Bool
    let isPrivate: Bool
    var activeSlideNamespace: Namespace.ID? = nil
    var activeSlideID: String = "activeTabPill"

    @ViewBuilder
    func body(content: Content) -> some View {
        if isActive {
            content
                .background {
                    activeGlassPill
                }
        } else if isHovering {
            content
                .background {
                    Capsule()
                        .fill(SafariColors.capsuleHoverBackground)
                        .padding(.horizontal, 2)
                }
        } else {
            content
        }
    }

    @ViewBuilder
    private var activeGlassPill: some View {
        if let ns = activeSlideNamespace {
            Color.clear
                .safariGlass(
                    .activeCapsule,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: true
                )
                .matchedGeometryEffect(id: activeSlideID, in: ns)
        } else {
            Color.clear
                .safariGlass(
                    .activeCapsule,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: true
                )
        }
    }
}

// MARK: - Shared Tab Context Menu

private struct TabContextMenuItems: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem

    var body: some View {
        Button(tab.isPinned ? "取消固定标签页" : "固定标签页") {
            appState.togglePinTab(tab.id, in: windowState)
        }

        Button("复制标签页") {
            appState.duplicateTab(tab.id, in: windowState)
        }

        if !tab.isStartPage {
            Button(tab.isMuted ? "取消静音标签页" : "将标签页静音") {
                appState.toggleMuteTab(tab.id, in: windowState)
            }

            Button("重新加载标签页") {
                if let handle = tab.engineHandle {
                    appState.engine.reload(handle, ignoreCache: false)
                }
            }
        }

        Divider()

        Menu("移至标签页组") {
            Button("默认标签页") {
                appState.moveTab(tab.id, toGroup: nil, in: windowState)
            }
            if !appState.tabGroups.isEmpty {
                Divider()
                ForEach(appState.tabGroups) { group in
                    Button(group.name) {
                        appState.moveTab(tab.id, toGroup: group.id, in: windowState)
                    }
                }
            }
        }

        Divider()

        Button("关闭标签页") {
            appState.closeTab(tab.id, in: windowState)
        }

        Button("关闭其他标签页") {
            appState.closeOtherTabs(except: tab.id, in: windowState)
        }
        .disabled(windowState.visibleTabs.count <= 1)
    }
}

// MARK: - Drag-to-Reorder Delegate

private struct TabReorderDropDelegate: DropDelegate {
    let targetTabId: UUID
    @Binding var draggedTabId: UUID?
    let appState: AppState
    let windowState: BrowserWindowState

    func dropEntered(info: DropInfo) {
        guard let draggedTabId, draggedTabId != targetTabId else { return }
        withAnimation(SafariAnimation.tabSwitch) {
            appState.reorderTab(draggedTabId, before: targetTabId, in: windowState)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedTabId = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
