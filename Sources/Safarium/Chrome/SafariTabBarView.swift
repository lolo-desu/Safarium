import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Separate Tab Bar (38 pt below toolbar, 32 pt recessed capsule track)

public struct SafariSeparateTabBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID?
    @State private var hoveredTabId: UUID?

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
            let requiredWidth = CGFloat(pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth
                + CGFloat(regularCount) * minRegularTabWidth
                + dividerTotal
            let needsScroll = availableWidth > 0 && requiredWidth > availableWidth

            if needsScroll {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        separateTabRow(tabs: tabs, fixedRegularWidth: minRegularTabWidth)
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
                        withAnimation(SafariAnimation.tabSwitch) {
                            proxy.scrollTo(activeId, anchor: .center)
                        }
                    }
                }
            } else {
                separateTabRow(tabs: tabs, fixedRegularWidth: nil)
                    .frame(width: availableWidth, height: geo.size.height)
            }
        }
        .padding(2)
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
    }

    @ViewBuilder
    private func separateTabRow(tabs: [TabItem], fixedRegularWidth: CGFloat?) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let isActive = tab.id == windowState.activeTabId
                if index > 0 {
                    let prev = tabs[index - 1]
                    let showDivider = prev.id != windowState.activeTabId
                        && !isActive
                        && prev.id != hoveredTabId
                        && tab.id != hoveredTabId
                    TabSeparatorDivider(height: 14, isVisible: showDivider)
                }

                SafariTabCellView(
                    appState: appState,
                    windowState: windowState,
                    tab: tab,
                    isActive: isActive,
                    isCompactTrack: false,
                    canClose: tabs.count > 1 || !tab.isStartPage,
                    fixedWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : fixedRegularWidth,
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
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID?
    @State private var hoveredTabId: UUID?

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var focusAnimation: Animation {
        .spring(response: 0.24, dampingFraction: 0.88)
    }

    public var body: some View {
        let tabs = windowState.visibleTabs
        let isFocused = windowState.isAddressBarFocused
        if tabs.count <= 1 {
            // Native Safari 26 single-tab compact look: 309pt URL pill expanding smoothly on focus, locked at 36pt height
            let baseWidth: CGFloat = (windowState.activeTab?.isStartPage ?? true) ? 309 : SafariMetrics.Toolbar.addressBarIdealWidth
            let targetWidth: CGFloat = isFocused ? max(baseWidth, 460) : baseWidth
            SafariAddressBarView(
                appState: appState,
                windowState: windowState,
                isCompactMode: false
            )
            .frame(minWidth: 160, idealWidth: targetWidth, maxWidth: targetWidth)
            .frame(height: SafariMetrics.Toolbar.addressBarHeight)
            .animation(focusAnimation, value: isFocused)
        } else {
            GeometryReader { geo in
                let innerWidth = max(0, geo.size.width - 4)
                let innerHeight = max(0, geo.size.height - 4)
                let activeIsPinned = windowState.activeTab?.isPinned == true
                let pinnedCount = tabs.filter(\.isPinned).count
                let inactiveRegularCount = max(0, tabs.count - pinnedCount - (activeIsPinned ? 0 : 1))
                let dividerTotal = CGFloat(max(0, tabs.count - 1))
                let minRegularTabWidth: CGFloat = 84
                let minActiveAddressWidth: CGFloat = min(200, max(140, innerWidth * 0.40))
                let requiredWidth = CGFloat(pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth
                    + minActiveAddressWidth
                    + CGFloat(inactiveRegularCount) * minRegularTabWidth
                    + dividerTotal
                let needsScroll = innerWidth > 0 && requiredWidth > innerWidth

                if needsScroll {
                    let scrolledAddressWidth: CGFloat = isFocused
                        ? min(440, max(260, innerWidth * 0.56))
                        : min(260, max(160, innerWidth * 0.44))
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            compactTabRow(
                                tabs: tabs,
                                innerWidth: innerWidth,
                                innerHeight: innerHeight,
                                pinnedCount: pinnedCount,
                                inactiveRegularCount: inactiveRegularCount,
                                dividerTotal: dividerTotal,
                                fixedRegularWidth: minRegularTabWidth,
                                fixedAddressWidth: scrolledAddressWidth
                            )
                            .padding(.horizontal, 2)
                            .frame(height: geo.size.height)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipShape(Capsule())
                        .onAppear {
                            if let activeId = windowState.activeTabId {
                                proxy.scrollTo(activeId, anchor: .center)
                            }
                        }
                        .onChange(of: windowState.activeTabId) { _, activeId in
                            guard let activeId else { return }
                            withAnimation(SafariAnimation.tabSwitch) {
                                proxy.scrollTo(activeId, anchor: .center)
                            }
                        }
                        .onChange(of: windowState.isAddressBarFocused) { _, focused in
                            guard focused, let activeId = windowState.activeTabId else { return }
                            withAnimation(focusAnimation) {
                                proxy.scrollTo(activeId, anchor: .center)
                            }
                        }
                    }
                } else {
                    compactTabRow(
                        tabs: tabs,
                        innerWidth: innerWidth,
                        innerHeight: innerHeight,
                        pinnedCount: pinnedCount,
                        inactiveRegularCount: inactiveRegularCount,
                        dividerTotal: dividerTotal,
                        fixedRegularWidth: nil,
                        fixedAddressWidth: nil
                    )
                    .frame(width: innerWidth, height: innerHeight)
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(minWidth: 160, maxWidth: .infinity)
            .frame(height: SafariMetrics.TabBar.compactTrackHeight)
            .safariGlass(
                .capsuleTrack,
                in: Capsule(),
                tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil,
                interactive: false
            )
            .animation(focusAnimation, value: isFocused)
        }
    }

    @ViewBuilder
    private func compactTabRow(
        tabs: [TabItem],
        innerWidth: CGFloat,
        innerHeight: CGFloat,
        pinnedCount: Int,
        inactiveRegularCount: Int,
        dividerTotal: CGFloat,
        fixedRegularWidth: CGFloat?,
        fixedAddressWidth: CGFloat?
    ) -> some View {
        let activeIsPinned = windowState.activeTab?.isPinned == true
        let lastPinnedIndex = tabs.lastIndex(where: { $0.isPinned })
        let isFocused = windowState.isAddressBarFocused

        // Smooth horizontal expansion when active Compact tab enters edit mode
        let expandedTarget = min(520, max(340, innerWidth * 0.54))
        let maxSafeExpanded = max(
            220,
            innerWidth
                - CGFloat(pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth
                - CGFloat(inactiveRegularCount) * 72
                - dividerTotal
        )
        let focusedMinWidth = min(expandedTarget, maxSafeExpanded)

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
                    TabSeparatorDivider(height: 16, isVisible: showDivider)
                }

                if isActive && !tab.isPinned {
                    SafariAddressBarView(
                        appState: appState,
                        windowState: windowState,
                        isCompactMode: true,
                        onCloseTab: {
                            appState.closeTab(tab.id, in: windowState)
                        }
                    )
                    .frame(
                        minWidth: fixedAddressWidth ?? (isFocused ? focusedMinWidth : 160),
                        idealWidth: fixedAddressWidth ?? (isFocused ? expandedTarget : 300),
                        maxWidth: fixedAddressWidth ?? (isFocused ? max(expandedTarget, 540) : 480)
                    )
                    .frame(height: innerHeight)
                    .layoutPriority(isFocused ? 2 : 1)
                    .id(tab.id)
                    .contextMenu {
                        tabContextMenu(for: tab)
                    }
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
                } else {
                    SafariTabCellView(
                        appState: appState,
                        windowState: windowState,
                        tab: tab,
                        isActive: isActive,
                        isCompactTrack: true,
                        canClose: true,
                        fixedWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : fixedRegularWidth,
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
                    .frame(
                        minWidth: fixedAddressWidth ?? (isFocused ? focusedMinWidth : 160),
                        idealWidth: fixedAddressWidth ?? (isFocused ? expandedTarget : 280),
                        maxWidth: fixedAddressWidth ?? (isFocused ? max(expandedTarget, 520) : 440)
                    )
                    .frame(height: innerHeight)
                    .layoutPriority(isFocused ? 2 : 1)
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
            .fill(Color.primary.opacity(isVisible ? (isActiveWindow ? 0.14 : 0.08) : 0.0))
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
                withAnimation(SafariAnimation.tabSwitch) {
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
            isPrivate: windowState.isPrivate
        ))
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
            onHoverChanged(hovering)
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
                    .foregroundStyle(Color.accentColor)
                    .offset(x: 9, y: -6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var regularLabelContent: some View {
        // Centered favicon + title matching native Safari 26 (active/04, active/05, active/05b)
        HStack(spacing: 6) {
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
        .padding(.horizontal, 24)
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
                        .foregroundStyle(tab.isMuted ? .secondary : Color.accentColor)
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

/// Pure native macOS 26 Liquid Glass active tab pill (no fake hand-drawn fills/borders/shadows).
private struct TabCellSurfaceModifier: ViewModifier {
    let isActive: Bool
    let isHovering: Bool
    let isPrivate: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isActive {
            content
                .safariGlass(
                    .activeCapsule,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: true
                )
        } else if isHovering {
            content
                .background {
                    Capsule()
                        .fill(SafariColors.capsuleHoverBackground)
                }
        } else {
            content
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
