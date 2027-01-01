import AppKit
import SwiftUI

// MARK: - Separate Tab Bar (38 pt below toolbar, 32 pt recessed capsule track)

public struct SafariSeparateTabBarView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID? = nil; @State private var dragTranslationX: CGFloat = 0
    @State private var dragBaselineOffsetX: CGFloat = 0; @State private var hoveredTabId: UUID?
    @Namespace private var separateTabNamespace

    private var effectiveTabBarColorScheme: ColorScheme {
        if (windowState.activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible,
           let adaptive = appState.settingsStore.adaptiveBackgroundColorScheme { return adaptive }
        return colorScheme
    }

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    public var body: some View {
        let tabs = windowState.visibleTabs
        GeometryReader { geo in
            let avail = max(0, geo.size.width), pinnedCount = tabs.filter(\.isPinned).count, regCount = tabs.count - pinnedCount
            let divTotal = CGFloat(max(0, tabs.count - 1)), minReg: CGFloat = 52, pinnedTotal = CGFloat(pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth
            if avail > 0 && (pinnedTotal + CGFloat(regCount) * minReg + divTotal) > avail {
                TabStripScrollContainer(width: avail, height: geo.size.height, activeTabId: windowState.activeTabId, isFocused: false, scrollOnFocus: false) {
                    separateTabRow(tabs: tabs, regularTabWidth: minReg, isIconOnly: true).frame(height: geo.size.height)
                }
            } else {
                let eqW: CGFloat? = regCount > 0 && avail > 0 ? max(0, (avail - pinnedTotal - divTotal) / CGFloat(regCount)) : nil
                separateTabRow(tabs: tabs, regularTabWidth: eqW, isIconOnly: (eqW ?? 100) < 64).frame(width: avail, height: geo.size.height)
            }
        }
        .padding(SafariMetrics.TabBar.separateTrackEdgeInset).frame(minWidth: 0, maxWidth: .infinity).frame(height: SafariMetrics.TabBar.separateTrackHeight)
        .safariGlass(.capsuleTrack, in: Capsule(), tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil, interactive: false)
        .padding(.horizontal, SafariMetrics.TabBar.separateHorizontalInset).padding(.bottom, SafariMetrics.TabBar.separateBottomPadding)
        .frame(height: SafariMetrics.TabBar.separateTotalHeight).environment(\.colorScheme, effectiveTabBarColorScheme)
        .animation(.spring(response: 0.20, dampingFraction: 0.94), value: windowState.activeTabId)
        .onChange(of: windowState.activeTabId) { _, _ in if hoveredTabId != nil { hoveredTabId = nil } }
    }

    @ViewBuilder
    private func separateTabRow(tabs: [TabItem], regularTabWidth: CGFloat?, isIconOnly: Bool) -> some View {
        let widthForTab: (TabItem) -> CGFloat = { $0.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : (regularTabWidth ?? 120) }
        let canDrag = !windowState.isAddressBarFocused && !windowState.isCustomizeToolbarPresented && tabs.count > 1
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let isActive = tab.id == windowState.activeTabId, isDragged = draggedTabId == tab.id
                if index > 0 { TabSeparatorDivider(height: SafariMetrics.TabBar.compactDividerHeight, isVisible: shouldShowTabDivider(prev: tabs[index - 1], current: tab, activeTabId: windowState.activeTabId, hoveredTabId: hoveredTabId, draggedTabId: draggedTabId)) }
                let dragOffset = isDragged ? tabStripClampedDragOffset(for: tab, in: tabs, rawOffset: dragTranslationX - dragBaselineOffsetX, widthFor: widthForTab) : 0
                SafariTabCellView(appState: appState, windowState: windowState, tab: tab, isActive: isActive, isIconOnly: isIconOnly, canClose: tabs.count > 1 || !tab.isStartPage, fixedWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : regularTabWidth, activeSlideNamespace: separateTabNamespace, activeSlideID: "separateActiveTabPill") { h in
                    if h { if hoveredTabId != tab.id { hoveredTabId = tab.id } } else if hoveredTabId == tab.id { hoveredTabId = nil }
                }
                .id(tab.id).modifier(TabDragLiftModifier(isActive: isActive, isDragged: isDragged, dragOffset: dragOffset))
                .simultaneousGesture(canDrag ? tabStripDragGesture(for: tab, widthFor: widthForTab, draggedTabId: $draggedTabId, dragTranslationX: $dragTranslationX, dragBaselineOffsetX: $dragBaselineOffsetX, appState: appState, windowState: windowState) : nil)
            }
        }.coordinateSpace(name: "TabStripDragSpace")
    }
}

// MARK: - Compact Tab Strip (36 pt inline track inside 52 pt toolbar; active tab = Address Bar)

public struct SafariCompactTabStripView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID? = nil; @State private var dragTranslationX: CGFloat = 0
    @State private var dragBaselineOffsetX: CGFloat = 0; @State private var hoveredTabId: UUID?
    @Namespace private var compactTabNamespace

    private struct CompactStripAnimationKey: Equatable { let isFocused: Bool; let activeTabId: UUID?; let tabCount: Int }

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    private var compactTrackBackground: some View {
        Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.085) : Color.black.opacity(0.058))
            .overlay { if windowState.isPrivate { Capsule().fill(SafariColors.privateModeChromeTint.opacity(0.22)) } }
    }

    public var body: some View {
        let tabs = windowState.visibleTabs, isFocused = windowState.isAddressBarFocused
        if tabs.count <= 1 {
            SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: true)
                .frame(height: SafariMetrics.TabBar.compactActiveHeight).padding(SafariMetrics.TabBar.compactTrackEdgeInset)
                .frame(minWidth: 160, idealWidth: SafariMetrics.Toolbar.addressBarIdealWidth, maxWidth: SafariMetrics.Toolbar.addressBarIdealWidth)
                .frame(height: SafariMetrics.TabBar.compactTrackHeight).background { compactTrackBackground }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 6, x: 0, y: 1.5)
        } else {
            GeometryReader { geo in
                let avail = max(0, geo.size.width), edgePad = SafariMetrics.TabBar.compactTrackEdgeInset, innerH = SafariMetrics.TabBar.compactActiveHeight
                let activeIsPinned = windowState.activeTab?.isPinned == true, pinnedCount = tabs.filter(\.isPinned).count
                let estWinW = max(avail + 300, geo.frame(in: .named("SafariWindowRoot")).maxX + 131)
                let layout = CompactTabWidthMath.compute(availableSpan: avail, estimatedWindowWidth: estWinW, tabCount: tabs.count, pinnedCount: pinnedCount, activeIsPinned: activeIsPinned, isFocused: isFocused)

                Group {
                    if layout.needsScroll {
                        TabStripScrollContainer(width: layout.trackWidth, height: SafariMetrics.TabBar.compactTrackHeight, activeTabId: windowState.activeTabId, isFocused: isFocused, scrollOnFocus: true) {
                            compactTabRow(tabs: tabs, innerHeight: innerH, inactiveRegularWidth: layout.inactiveRegularWidth, activeAddressWidth: layout.activeAddressWidth, isInactiveIconOnly: layout.isInactiveIconOnly)
                                .padding(.horizontal, edgePad).frame(height: SafariMetrics.TabBar.compactTrackHeight)
                        }
                    } else {
                        compactTabRow(tabs: tabs, innerHeight: innerH, inactiveRegularWidth: layout.inactiveRegularWidth, activeAddressWidth: layout.activeAddressWidth, isInactiveIconOnly: layout.isInactiveIconOnly)
                            .frame(width: layout.innerWidth, height: innerH).frame(width: layout.trackWidth, height: SafariMetrics.TabBar.compactTrackHeight)
                    }
                }
                .background { compactTrackBackground }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 6, x: 0, y: 1.5)
                .frame(width: avail, height: SafariMetrics.TabBar.compactTrackHeight, alignment: .center)
            }
            .frame(minWidth: 160, maxWidth: .infinity).frame(height: SafariMetrics.TabBar.compactTrackHeight)
            .animation(.spring(response: 0.20, dampingFraction: 0.94), value: CompactStripAnimationKey(isFocused: isFocused, activeTabId: windowState.activeTabId, tabCount: tabs.count))
            .onChange(of: windowState.activeTabId) { _, _ in if hoveredTabId != nil { hoveredTabId = nil } }
        }
    }

    @ViewBuilder
    private func compactTabRow(tabs: [TabItem], innerHeight: CGFloat, inactiveRegularWidth: CGFloat, activeAddressWidth: CGFloat, isInactiveIconOnly: Bool) -> some View {
        let activeIsPinned = windowState.activeTab?.isPinned == true, lastPinnedIdx = tabs.lastIndex(where: { $0.isPinned })
        let resolvedActiveW = activeAddressWidth > 0 ? max(140, activeAddressWidth) : 0
        let widthForTab: (TabItem) -> CGFloat = { $0.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : ($0.id == windowState.activeTabId ? resolvedActiveW : inactiveRegularWidth) }
        let canDrag = !windowState.isAddressBarFocused && !windowState.isCustomizeToolbarPresented && tabs.count > 1

        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let isActive = tab.id == windowState.activeTabId, isDragged = draggedTabId == tab.id
                let insertedAddressBefore = activeIsPinned && lastPinnedIdx == index - 1
                if index > 0 && !insertedAddressBefore {
                    TabSeparatorDivider(height: SafariMetrics.TabBar.compactDividerHeight, isVisible: shouldShowTabDivider(prev: tabs[index - 1], current: tab, activeTabId: windowState.activeTabId, hoveredTabId: hoveredTabId, draggedTabId: draggedTabId))
                }
                let dragOffset = isDragged ? tabStripClampedDragOffset(for: tab, in: tabs, rawOffset: dragTranslationX - dragBaselineOffsetX, widthFor: widthForTab) : 0
                let dragGesture = canDrag ? tabStripDragGesture(for: tab, widthFor: widthForTab, draggedTabId: $draggedTabId, dragTranslationX: $dragTranslationX, dragBaselineOffsetX: $dragBaselineOffsetX, appState: appState, windowState: windowState) : nil

                if isActive && !tab.isPinned {
                    SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: true, onCloseTab: { appState.closeTab(tab.id, in: windowState) })
                        .frame(width: resolvedActiveW, height: innerHeight).matchedGeometryEffect(id: "compactActiveTabPill", in: compactTabNamespace)
                        .modifier(TabDragLiftModifier(isActive: true, isDragged: isDragged, dragOffset: dragOffset)).id(tab.id)
                        .onMiddleClick(enabled: !windowState.isCustomizeToolbarPresented) { appState.closeTab(tab.id, in: windowState) }
                        .contextMenu { TabContextMenuItems(appState: appState, windowState: windowState, tab: tab) }.simultaneousGesture(dragGesture)
                } else {
                    SafariTabCellView(appState: appState, windowState: windowState, tab: tab, isActive: isActive, isIconOnly: isInactiveIconOnly && !isActive, canClose: true, fixedWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : inactiveRegularWidth, activeSlideNamespace: compactTabNamespace, activeSlideID: "compactActiveTabPill") { h in
                        if h { if hoveredTabId != tab.id { hoveredTabId = tab.id } } else if hoveredTabId == tab.id { hoveredTabId = nil }
                    }
                    .frame(height: innerHeight).modifier(TabDragLiftModifier(isActive: isActive, isDragged: isDragged, dragOffset: dragOffset)).id(tab.id).simultaneousGesture(dragGesture)
                }

                if activeIsPinned && index == lastPinnedIdx {
                    SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: true).frame(width: resolvedActiveW, height: innerHeight)
                }
            }
        }.coordinateSpace(name: "TabStripDragSpace")
    }
}

// MARK: - Shared Tab Bar Subviews & Helpers

private struct TabStripScrollContainer<Content: View>: View {
    let width: CGFloat, height: CGFloat, activeTabId: UUID?, isFocused: Bool, scrollOnFocus: Bool
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) { content() }
                .frame(width: width, height: height).mask(HorizontalEdgeFadeMask(fadeWidth: 14)).clipShape(Capsule())
                .onAppear { if let id = activeTabId { proxy.scrollTo(id, anchor: .center) } }
                .onChange(of: activeTabId) { _, id in guard let id else { return }; withAnimation(.spring(response: 0.20, dampingFraction: 0.94)) { proxy.scrollTo(id, anchor: .center) } }
                .onChange(of: isFocused) { _, f in guard scrollOnFocus, f, let id = activeTabId else { return }; withAnimation(.spring(response: 0.20, dampingFraction: 0.94)) { proxy.scrollTo(id, anchor: .center) } }
        }
    }
}

private func shouldShowTabDivider(prev: TabItem, current: TabItem, activeTabId: UUID?, hoveredTabId: UUID?, draggedTabId: UUID?) -> Bool {
    prev.id != activeTabId && current.id != activeTabId && prev.id != hoveredTabId && current.id != hoveredTabId && prev.id != draggedTabId && current.id != draggedTabId
}

private struct TabDragLiftModifier: ViewModifier {
    let isActive: Bool, isDragged: Bool, dragOffset: CGFloat
    func body(content: Content) -> some View {
        content.offset(x: dragOffset).zIndex(isDragged ? 10 : (isActive ? 2 : 0))
            .shadow(color: Color.black.opacity(isDragged ? 0.16 : 0.0), radius: isDragged ? 8 : 0, x: 0, y: isDragged ? 2 : 0)
    }
}

private struct HorizontalEdgeFadeMask: View {
    let fadeWidth: CGFloat
    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: fadeWidth)
            Rectangle().fill(.black)
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: fadeWidth)
        }
    }
}

private struct TabSeparatorDivider: View {
    @Environment(\.controlActiveState) private var controlActiveState
    let height: CGFloat, isVisible: Bool
    var body: some View {
        Rectangle().fill(Color.primary.opacity(isVisible ? (controlActiveState != .inactive ? SafariMetrics.TabBar.compactDividerOpacity : 0.07) : 0.0))
            .frame(width: 1, height: height).allowsHitTesting(false)
    }
}

// MARK: - Single Tab Cell

private struct SafariTabCellView: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem, isActive: Bool
    var isIconOnly: Bool = false
    let canClose: Bool
    var fixedWidth: CGFloat? = nil
    var activeSlideNamespace: Namespace.ID? = nil
    var activeSlideID: String = "activeTabPill"
    var onHoverChanged: (Bool) -> Void = { _ in }

    @State private var isHovering = false; @State private var isHoveringClose = false
    private var isActiveWindow: Bool { controlActiveState != .inactive }
    private var hasWideCloseInset: Bool { (fixedWidth ?? 160) >= 108 }

    var body: some View {
        ZStack {
            Button {
                if windowState.isAddressBarFocused { appState.dismissAddressBarFocus(in: windowState) }
                appState.selectTab(tab.id, in: windowState)
            } label: {
                ZStack {
                    Color.primary.opacity(0.0001)
                    if tab.isPinned {
                        ZStack {
                            tabFavicon
                            if tab.isAudioPlaying || tab.isMuted {
                                Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying)
                                    .font(.system(size: 8)).foregroundStyle(SafariColors.controlAccent).offset(x: 9, y: -6)
                            }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if isIconOnly {
                        tabFavicon.opacity((isHovering && canClose) ? 0.0 : (isActiveWindow ? 1.0 : 0.55)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else { regularLabelContent }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Capsule())
            }.buttonStyle(.plain)

            if !tab.isPinned { if isIconOnly { if isHovering && canClose { closeButton(hoverAlpha: 0.14) } } else { regularAccessoryOverlay } }
        }
        .frame(minWidth: fixedWidth ?? (tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : 0), maxWidth: fixedWidth ?? (tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : .infinity))
        .frame(maxHeight: .infinity)
        .background {
            ZStack {
                Capsule().fill(SafariColors.capsuleHoverBackground).padding(.horizontal, 2).opacity(!isActive && isHovering ? 1.0 : 0.0)
                if isActive {
                    let pill = Color.clear.safariGlass(.activeCapsule, in: Capsule(), tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil, interactive: true)
                    if let ns = activeSlideNamespace { pill.matchedGeometryEffect(id: activeSlideID, in: ns) } else { pill }
                }
            }.allowsHitTesting(false)
        }
        .contentShape(Capsule())
        .onHover { h in guard isHovering != h else { return }; withAnimation(SafariAnimation.hover) { isHovering = h }; if !h && isHoveringClose { isHoveringClose = false }; onHoverChanged(h) }
        .onChange(of: windowState.activeTabId) { _, _ in isHovering = false; isHoveringClose = false }
        .onDisappear { isHovering = false; isHoveringClose = false }
        .onMiddleClick(enabled: canClose && !windowState.isCustomizeToolbarPresented) { withAnimation(SafariAnimation.tabSwitch) { appState.closeTab(tab.id, in: windowState) } }
        .contextMenu { TabContextMenuItems(appState: appState, windowState: windowState, tab: tab) }
    }

    private func closeButton(hoverAlpha: Double) -> some View {
        Button { withAnimation(SafariAnimation.tabSwitch) { appState.closeTab(tab.id, in: windowState) } } label: {
            Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(isActiveWindow ? Color.primary.opacity(isHoveringClose ? 0.88 : 0.62) : Color.primary.opacity(0.42))
                .frame(width: SafariMetrics.TabBar.closeButtonSize, height: SafariMetrics.TabBar.closeButtonSize)
                .background(Circle().fill(isHoveringClose ? Color.primary.opacity(hoverAlpha) : SafariColors.capsuleHoverBackground)).contentShape(Circle())
        }.buttonStyle(.plain).help("关闭标签页").onHover { if isHoveringClose != $0 { isHoveringClose = $0 } }
    }

    private var regularLabelContent: some View {
        let lead: CGFloat = hasWideCloseInset ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding
        let trail: CGFloat = hasWideCloseInset ? 24 : ((tab.isAudioPlaying || tab.isMuted || tab.isLoading) ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding)
        let favOpacity: Double = (!hasWideCloseInset && isHovering && canClose) ? 0.0 : (isActiveWindow ? 1.0 : 0.55)
        return HStack(spacing: 5) {
            if appState.settingsStore.settings.showWebsiteIconsInTabs { tabFavicon.opacity(favOpacity) }
            Text(tab.displayTitle).font(isActive ? SafariTypography.tabTitleActive : SafariTypography.tabTitle)
                .foregroundStyle(Color.primary.opacity(isActiveWindow ? (isActive ? 0.90 : 0.76) : (isActive ? 0.56 : 0.45))).lineLimit(1).truncationMode(.tail)
        }.padding(.leading, lead).padding(.trailing, trail)
    }

    private var regularAccessoryOverlay: some View {
        HStack(spacing: 0) {
            if isHovering && canClose { closeButton(hoverAlpha: 0.16) }
            Spacer(minLength: 0).allowsHitTesting(false)
            if tab.isAudioPlaying || tab.isMuted {
                Button { appState.toggleMuteTab(tab.id, in: windowState) } label: {
                    Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying)
                        .font(.system(size: 10.5)).foregroundStyle(tab.isMuted ? .secondary : SafariColors.controlAccent).frame(width: 18, height: 18).contentShape(Circle())
                }.buttonStyle(.plain).help(tab.isMuted ? "取消静音" : "将标签页静音")
            } else if tab.isLoading { ProgressView().controlSize(.mini).scaleEffect(0.7).allowsHitTesting(false) }
        }.padding(.horizontal, hasWideCloseInset ? 6 : 8)
    }

    @ViewBuilder
    private var tabFavicon: some View {
        let size = SafariMetrics.TabBar.faviconSize, radius = SafariMetrics.TabBar.faviconCornerRadius, shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if tab.isStartPage {
            Image(systemName: SafariSymbols.favorites).font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(isActiveWindow ? Color.primary.opacity(isActive ? 0.80 : 0.70) : Color.primary.opacity(0.42)).frame(width: size, height: size)
        } else if let img = appState.favicon(for: tab.urlString) {
            let appearance = StartPageColorHelper.faviconAppearance(for: img)
            if colorScheme == .dark && !appearance.isFullBleed && !appearance.needsDarkBacking {
                ZStack { shape.fill(Color.white); Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).padding(1.5) }.frame(width: size, height: size).clipShape(shape)
            } else { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size).clipShape(shape) }
        } else {
            ZStack {
                shape.fill(Color(nsColor: NSColor(srgbRed: 0.44, green: 0.44, blue: 0.46, alpha: 1.0)))
                Text(String(tab.displayDomain.prefix(1)).uppercased()).font(.system(size: 9.5, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }.frame(width: size, height: size)
        }
    }
}

// MARK: - Shared Tab Context Menu & In-Place Drag-to-Reorder

private struct TabContextMenuItems: View {
    @ObservedObject var appState: AppState; @ObservedObject var windowState: BrowserWindowState; let tab: TabItem
    var body: some View {
        Button(tab.isPinned ? "取消固定标签页" : "固定标签页") { appState.togglePinTab(tab.id, in: windowState) }
        Button("复制标签页") { appState.duplicateTab(tab.id, in: windowState) }
        if !tab.isStartPage {
            Button(tab.isMuted ? "取消静音标签页" : "将标签页静音") { appState.toggleMuteTab(tab.id, in: windowState) }
            Button("重新加载标签页") { if let handle = tab.engineHandle { appState.engine.reload(handle, ignoreCache: false) } }
        }
        Divider()
        Menu("移至标签页组") {
            Button("默认标签页") { appState.moveTab(tab.id, toGroup: nil, in: windowState) }
            if !appState.tabGroups.isEmpty { Divider(); ForEach(appState.tabGroups) { g in Button(g.name) { appState.moveTab(tab.id, toGroup: g.id, in: windowState) } } }
        }
        Divider()
        Button("关闭标签页") { appState.closeTab(tab.id, in: windowState) }
        Button("关闭其他标签页") { appState.closeOtherTabs(except: tab.id, in: windowState) }.disabled(windowState.visibleTabs.count <= 1)
    }
}

private func tabStripClampedDragOffset(for tab: TabItem, in tabs: [TabItem], rawOffset: CGFloat, widthFor: (TabItem) -> CGFloat) -> CGFloat {
    guard let idx = tabs.firstIndex(where: { $0.id == tab.id }) else { return 0 }
    var maxLeft: CGFloat = 6, maxRight: CGFloat = 6
    if idx > 0 { for i in stride(from: idx - 1, through: 0, by: -1) where tabs[i].isPinned == tab.isPinned { maxLeft += widthFor(tabs[i]) + 1 } }
    if idx + 1 < tabs.count { for i in (idx + 1)..<tabs.count where tabs[i].isPinned == tab.isPinned { maxRight += widthFor(tabs[i]) + 1 } }
    return min(maxRight, max(-maxLeft, rawOffset))
}

@MainActor
private func tabStripDragGesture(
    for tab: TabItem, widthFor: @escaping (TabItem) -> CGFloat,
    draggedTabId: Binding<UUID?>, dragTranslationX: Binding<CGFloat>, dragBaselineOffsetX: Binding<CGFloat>,
    appState: AppState, windowState: BrowserWindowState
) -> some Gesture {
    DragGesture(minimumDistance: 5, coordinateSpace: .named("TabStripDragSpace"))
        .onChanged { value in
            guard !windowState.isAddressBarFocused, !windowState.isCustomizeToolbarPresented else { return }
            if draggedTabId.wrappedValue == nil { draggedTabId.wrappedValue = tab.id; dragBaselineOffsetX.wrappedValue = 0 }
            guard draggedTabId.wrappedValue == tab.id else { return }
            dragTranslationX.wrappedValue = value.translation.width
            for _ in 0..<16 {
                let current = windowState.visibleTabs
                guard let idx = current.firstIndex(where: { $0.id == tab.id }) else { break }
                let delta = dragTranslationX.wrappedValue - dragBaselineOffsetX.wrappedValue
                if delta > 0, idx + 1 < current.count, current[idx + 1].isPinned == tab.isPinned {
                    let step = widthFor(current[idx + 1]) + 1
                    if delta > step * 0.5 { dragBaselineOffsetX.wrappedValue += step; withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) { appState.reorderTab(current[idx + 1].id, before: tab.id, in: windowState) }; continue }
                } else if delta < 0, idx > 0, current[idx - 1].isPinned == tab.isPinned {
                    let step = widthFor(current[idx - 1]) + 1
                    if delta < -(step * 0.5) { dragBaselineOffsetX.wrappedValue -= step; withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) { appState.reorderTab(tab.id, before: current[idx - 1].id, in: windowState) }; continue }
                }
                break
            }
        }
        .onEnded { _ in
            guard draggedTabId.wrappedValue == tab.id else { return }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) { draggedTabId.wrappedValue = nil; dragTranslationX.wrappedValue = 0; dragBaselineOffsetX.wrappedValue = 0 }
        }
}

// MARK: - Zero-Interference Middle-Click (Mouse Button 2) Modifier

private final class MiddleClickMonitorNSView: NSView {
    var isEnabled = true; var onMiddleClick: () -> Void = {}; nonisolated(unsafe) private var monitor: Any?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window != nil { installMonitorIfNeeded() } else { removeMonitor() } }
    func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseUp) { [weak self] event in
            guard let self, self.isEnabled, event.buttonNumber == 2, let win = self.window, event.window === win, !self.isHiddenOrHasHiddenAncestor else { return event }
            let pt = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.contains(pt), self.visibleRect.contains(pt) else { return event }
            let action = self.onMiddleClick; DispatchQueue.main.async { action() }; return nil
        }
    }
    func removeMonitor() { if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil } }
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

private struct MiddleClickMonitorRepresentable: NSViewRepresentable {
    let isEnabled: Bool, action: () -> Void
    func makeNSView(context: Context) -> MiddleClickMonitorNSView { let v = MiddleClickMonitorNSView(frame: .zero); v.isEnabled = isEnabled; v.onMiddleClick = action; return v }
    func updateNSView(_ nsView: MiddleClickMonitorNSView, context: Context) { nsView.isEnabled = isEnabled; nsView.onMiddleClick = action; if nsView.window != nil { nsView.installMonitorIfNeeded() } }
    static func dismantleNSView(_ nsView: MiddleClickMonitorNSView, coordinator: ()) { nsView.removeMonitor() }
}

public extension View {
    func onMiddleClick(enabled: Bool = true, perform action: @escaping () -> Void) -> some View {
        background(MiddleClickMonitorRepresentable(isEnabled: enabled, action: action).allowsHitTesting(false))
    }
}
