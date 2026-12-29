import SwiftUI

/// Pixel-accurate macOS 26 Tahoe Tab Overview Grid (`Shift+Cmd+\`) matching `07-tab-overview.png`:
/// Clean Start Page backdrop, top-right 182x26pt "搜索标签页" pill, 273x180pt rounded cards
/// with 24pt header (`×` left + centered bold title), flat `+` New Tab card, and true native
/// Hero Card shrink-into-grid / expand-to-viewport spring geometry animations.
public struct TabOverviewView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var searchText: String = ""
    @State private var isHoveringNewTabCard: Bool = false
    @State private var heroPhase: HeroPhase = .enteringExpanded
    @State private var heroTab: TabItem? = nil
    @State private var heroCardRect: CGRect = .zero
    @State private var capturedCardFrames: [UUID: CGRect] = [:]
    @State private var isExiting: Bool = false
    @FocusState private var isSearchFocused: Bool

    private enum HeroPhase: Equatable {
        case enteringExpanded
        case enteringSettling
        case resting
        case exitingStart
        case exitingExpanded
    }

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var filteredTabs: [TabItem] {
        let base = windowState.visibleTabs
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return base }
        return base.filter { tab in
            tab.displayTitle.lowercased().contains(trimmed)
                || tab.urlString.lowercased().contains(trimmed)
                || tab.displayDomain.lowercased().contains(trimmed)
        }
    }

    private let gridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: SafariMetrics.TabOverview.cardWidth, maximum: SafariMetrics.TabOverview.cardWidth), spacing: SafariMetrics.TabOverview.gridSpacing)
    ]

    private var gridOriginY: CGFloat {
        (SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset - 2.5)
            + SafariMetrics.TabOverview.searchFieldHeight
            + 33.5
    }

    private var backdropOpacity: Double {
        switch heroPhase {
        case .enteringExpanded, .exitingExpanded: return 0.0
        case .enteringSettling, .resting, .exitingStart: return 1.0
        }
    }

    private var chromeAndSiblingsOpacity: Double {
        switch heroPhase {
        case .enteringExpanded, .exitingExpanded: return 0.0
        case .enteringSettling, .resting, .exitingStart: return 1.0
        }
    }

    private var siblingsScale: CGFloat {
        switch heroPhase {
        case .enteringExpanded, .exitingExpanded: return 0.94
        case .enteringSettling, .resting, .exitingStart: return 1.0
        }
    }

    private var showHeroOverlay: Bool {
        heroTab != nil && heroPhase != .resting
    }

    public var body: some View {
        GeometryReader { rootGeo in
            let viewportSize = rootGeo.size
            ZStack(alignment: .topLeading) {
                // Overview backdrop fades smoothly behind the shrinking/expanding hero card
                SafariColors.startPageBackground
                    .ignoresSafeArea()
                    .opacity(backdropOpacity)
                    .onTapGesture {
                        dismissWithHero(in: viewportSize)
                    }

                VStack(spacing: 0) {
                    // Top-right Search Tabs pill (matching exact native Safari 182x26pt)
                    HStack {
                        Spacer()

                        HStack(spacing: 3.5) {
                            Image(systemName: SafariSymbols.search)
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: controlActiveState != .inactive))
                            TextField("搜索标签页", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5))
                                .focused($isSearchFocused)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.leading, 6)
                        .padding(.trailing, 8)
                        .frame(
                            width: SafariMetrics.TabOverview.searchFieldWidth,
                            height: SafariMetrics.TabOverview.searchFieldHeight
                        )
                        .safariGlass(
                            .activeCapsule,
                            in: Capsule(),
                            tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil,
                            interactive: !isSearchFocused
                        )
                        .overlay {
                            if isSearchFocused && controlActiveState != .inactive {
                                Capsule()
                                    .stroke(SafariColors.focusRing, lineWidth: SafariMetrics.Toolbar.focusRingWidth)
                                    .padding(-SafariMetrics.Toolbar.focusRingWidth / 2)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                    .padding(.top, SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset - 2.5)
                    .padding(.trailing, SafariMetrics.TabOverview.searchFieldRightInset + 4)
                    .padding(.bottom, 33.5)
                    .opacity(chromeAndSiblingsOpacity)
                    .offset(y: chromeAndSiblingsOpacity > 0.5 ? 0 : -6)

                    // Tab Grid
                    ScrollView {
                        LazyVGrid(columns: gridColumns, spacing: SafariMetrics.TabOverview.gridSpacing) {
                            ForEach(filteredTabs) { tab in
                                let isHiddenUnderHero = showHeroOverlay && heroTab?.id == tab.id
                                TabOverviewCard(
                                    appState: appState,
                                    windowState: windowState,
                                    tab: tab,
                                    onSelect: {
                                        selectTabWithHero(tab, in: viewportSize)
                                    },
                                    onClose: {
                                        withAnimation(SafariAnimation.tabSwitch) {
                                            appState.closeTab(tab.id, in: windowState)
                                        }
                                    }
                                )
                                .background {
                                    GeometryReader { cardGeo in
                                        Color.clear.preference(
                                            key: TabOverviewCardFramesKey.self,
                                            value: [tab.id: cardGeo.frame(in: .named("TabOverviewRoot"))]
                                        )
                                    }
                                }
                                .opacity(isHiddenUnderHero ? 0.0 : chromeAndSiblingsOpacity)
                                .scaleEffect(isHiddenUnderHero ? 1.0 : siblingsScale)
                            }

                            // New Tab `+` Card (matching 07-tab-overview.png muted rounded rectangle)
                            if searchText.isEmpty {
                                Button {
                                    guard !isExiting else { return }
                                    isExiting = true
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        heroTab = nil
                                        heroPhase = .exitingExpanded
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                                        _ = appState.createTab(in: windowState, select: true)
                                        windowState.isTabOverviewVisible = false
                                    }
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
                                            .fill(Color.primary.opacity(isHoveringNewTabCard ? 0.19 : 0.14))
                                        Image(systemName: "plus")
                                            .font(.system(size: 36, weight: .light))
                                            .foregroundStyle(Color.primary.opacity(0.58))
                                    }
                                    .frame(
                                        width: SafariMetrics.TabOverview.cardWidth,
                                        height: SafariMetrics.TabOverview.cardHeight
                                    )
                                    .scaleEffect(isHoveringNewTabCard ? 1.018 : 1.0)
                                    .offset(y: isHoveringNewTabCard ? -2 : 0)
                                }
                                .buttonStyle(.plain)
                                .help("新建标签页")
                                .opacity(chromeAndSiblingsOpacity)
                                .scaleEffect(siblingsScale)
                                .onHover { hovering in
                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                        isHoveringNewTabCard = hovering
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, SafariMetrics.TabOverview.gridHorizontalPadding)
                        .padding(.bottom, 40)
                    }
                }

                // True Native Safari Hero Card Layer: shrinks from full viewport -> exact card slot on enter,
                // and expands from clicked card slot -> full viewport on exit!
                if showHeroOverlay, let activeHeroTab = heroTab {
                    let isExpanded = (heroPhase == .enteringExpanded || heroPhase == .exitingExpanded)
                    let targetRect = isExpanded
                        ? expandedViewportRect(for: activeHeroTab, in: viewportSize)
                        : heroCardRect
                    let cornerRadius: CGFloat = isExpanded ? 0 : SafariMetrics.TabOverview.cardCornerRadius
                    let headerProgress: CGFloat = isExpanded ? 0 : 1

                    TabOverviewHeroCard(
                        appState: appState,
                        tab: activeHeroTab,
                        headerProgress: headerProgress,
                        cornerRadius: cornerRadius,
                        isExpanded: isExpanded
                    )
                    .frame(width: max(1, targetRect.width), height: max(1, targetRect.height))
                    .position(x: targetRect.midX, y: targetRect.midY)
                    .allowsHitTesting(false)
                    .zIndex(20)
                }
            }
            .coordinateSpace(name: "TabOverviewRoot")
            .onPreferenceChange(TabOverviewCardFramesKey.self) { frames in
                capturedCardFrames.merge(frames) { _, new in new }
            }
            .onAppear {
                startHeroEnter(in: viewportSize)
            }
            .onExitCommand {
                dismissWithHero(in: viewportSize)
            }
        }
    }

    // MARK: - Deterministic Card Geometry & Hero Transitions

    private func deterministicCardRect(for tab: TabItem, in viewportSize: CGSize) -> CGRect {
        let tabs = filteredTabs
        let index = tabs.firstIndex(where: { $0.id == tab.id }) ?? 0
        let padX = SafariMetrics.TabOverview.gridHorizontalPadding
        let cardW = SafariMetrics.TabOverview.cardWidth
        let cardH = SafariMetrics.TabOverview.cardHeight
        let gap = SafariMetrics.TabOverview.gridSpacing
        let usableW = max(cardW, viewportSize.width - padX * 2)
        let cols = max(1, Int(floor((usableW + gap) / (cardW + gap))))
        let totalGridW = CGFloat(cols) * cardW + CGFloat(cols - 1) * gap
        let gridStartX = padX + floor((usableW - totalGridW) / 2.0)

        let row = index / cols
        let col = index % cols
        let x = gridStartX + CGFloat(col) * (cardW + gap)
        let y = gridOriginY + CGFloat(row) * (cardH + gap)
        return CGRect(x: x, y: y, width: cardW, height: cardH)
    }

    private func expandedViewportRect(for tab: TabItem, in viewportSize: CGSize) -> CGRect {
        if tab.isStartPage {
            return CGRect(x: 0, y: 0, width: viewportSize.width, height: viewportSize.height)
        }
        let settings = appState.settingsStore.settings
        let showSeparate = settings.tabBarLayout == .separate
            && (settings.alwaysShowTabBar || windowState.visibleTabs.count > 1)
        let topY = SafariMetrics.Toolbar.height
            + (showSeparate ? SafariMetrics.TabBar.separateTotalHeight : 0)
            + (windowState.isFindBarVisible ? SafariMetrics.Overlays.findBarHeight : 0)
        return CGRect(
            x: 0,
            y: topY,
            width: viewportSize.width,
            height: max(1, viewportSize.height - topY)
        )
    }

    private func startHeroEnter(in viewportSize: CGSize) {
        appState.captureActiveTabThumbnail(in: windowState)
        isExiting = false
        let entryTab = windowState.activeTab ?? filteredTabs.first
        heroTab = entryTab
        if let entryTab {
            heroCardRect = deterministicCardRect(for: entryTab, in: viewportSize)
        }
        heroPhase = .enteringExpanded

        DispatchQueue.main.async {
            guard !isExiting else { return }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                heroPhase = .enteringSettling
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.31) {
                guard !isExiting, heroPhase == .enteringSettling else { return }
                heroPhase = .resting
            }
        }
    }

    private func selectTabWithHero(_ tab: TabItem, in viewportSize: CGSize) {
        guard !isExiting else { return }
        isExiting = true
        let startRect = capturedCardFrames[tab.id] ?? deterministicCardRect(for: tab, in: viewportSize)
        heroTab = tab
        heroCardRect = startRect
        heroPhase = .exitingStart

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                heroPhase = .exitingExpanded
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                appState.selectTab(tab.id, in: windowState)
                windowState.isTabOverviewVisible = false
            }
        }
    }

    private func dismissWithHero(in viewportSize: CGSize) {
        guard !isExiting else { return }
        isExiting = true
        if let active = windowState.activeTab ?? filteredTabs.first {
            let startRect = capturedCardFrames[active.id] ?? deterministicCardRect(for: active, in: viewportSize)
            heroTab = active
            heroCardRect = startRect
            heroPhase = .exitingStart

            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
                    heroPhase = .exitingExpanded
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.23) {
                    windowState.isTabOverviewVisible = false
                }
            }
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                heroPhase = .exitingExpanded
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                windowState.isTabOverviewVisible = false
            }
        }
    }
}

private struct TabOverviewCardFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct TabOverviewHeroCard: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    let tab: TabItem
    let headerProgress: CGFloat
    let cornerRadius: CGFloat
    let isExpanded: Bool

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    var body: some View {
        VStack(spacing: 0) {
            // Card 24pt header smoothly collapses to 0pt when expanded full-viewport
            if headerProgress > 0.01 {
                ZStack {
                    HStack(spacing: 5) {
                        TabOverviewCardHeaderIcon(
                            appState: appState,
                            tab: tab,
                            isActiveWindow: isActiveWindow,
                            colorScheme: colorScheme
                        )
                        Text(tab.displayTitle)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.88 : 0.52))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 28)

                    HStack {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.56 : 0.35))
                            .frame(
                                width: SafariMetrics.TabOverview.closeButtonSize,
                                height: SafariMetrics.TabOverview.closeButtonSize
                            )
                            .padding(.leading, 4)
                        Spacer()
                    }
                }
                .frame(height: SafariMetrics.TabOverview.cardHeaderHeight * headerProgress)
                .opacity(Double(headerProgress))
                .background(Color(nsColor: .textBackgroundColor))
                .clipped()
            }

            // Full-bleed preview surface that smoothly scales between viewport and card bounds
            ZStack {
                Color(nsColor: .textBackgroundColor)

                if tab.isStartPage {
                    TabOverviewStartPageMiniPreview(appState: appState)
                } else if let thumbnail = appState.thumbnail(for: tab.id) {
                    GeometryReader { geo in
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                            .clipped()
                    }
                } else {
                    VStack(spacing: 8) {
                        if let img = appState.favicon(for: tab.urlString) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 28, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            Image(systemName: SafariSymbols.globe)
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(.tertiary)
                        }
                        Text(tab.displayDomain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            if !isExpanded {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(SafariColors.capsuleBorder.opacity(0.6), lineWidth: 0.5)
            }
        }
        .shadow(
            color: .black.opacity(isExpanded ? 0.0 : 0.14),
            radius: isExpanded ? 0 : 12,
            x: 0,
            y: isExpanded ? 0 : 4
        )
    }
}

private struct TabOverviewCard: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering: Bool = false
    @State private var isHoveringClose: Bool = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    var body: some View {
        VStack(spacing: 0) {
            // 24pt clean header: `×` on far left, centered favicon/star + bold 12pt title (matching active/07-tab-overview.png)
            ZStack {
                HStack(spacing: 5) {
                    TabOverviewCardHeaderIcon(
                        appState: appState,
                        tab: tab,
                        isActiveWindow: isActiveWindow,
                        colorScheme: colorScheme
                    )
                    Text(tab.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.88 : 0.52))
                        .lineLimit(1)
                }
                .padding(.horizontal, 28)

                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(
                                isActiveWindow
                                    ? Color.primary.opacity(isHoveringClose ? 0.88 : 0.56)
                                    : Color.primary.opacity(0.35)
                            )
                            .frame(
                                width: SafariMetrics.TabOverview.closeButtonSize,
                                height: SafariMetrics.TabOverview.closeButtonSize
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 4)
                    .onHover { hovering in
                        isHoveringClose = hovering
                    }

                    Spacer()
                }
            }
            .frame(height: SafariMetrics.TabOverview.cardHeaderHeight)
            .background(Color(nsColor: .textBackgroundColor))

            // Preview body: live captured webpage thumbnail, miniature Start Page preview, or clean domain fallback
            ZStack {
                Color(nsColor: .textBackgroundColor)

                if tab.isStartPage {
                    TabOverviewStartPageMiniPreview(appState: appState)
                } else if let thumbnail = appState.thumbnail(for: tab.id) {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(
                            width: SafariMetrics.TabOverview.cardWidth,
                            height: SafariMetrics.TabOverview.cardHeight - SafariMetrics.TabOverview.cardHeaderHeight,
                            alignment: .top
                        )
                        .clipped()
                } else {
                    VStack(spacing: 8) {
                        if let img = appState.favicon(for: tab.urlString) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 28, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            Image(systemName: SafariSymbols.globe)
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(.tertiary)
                        }

                        Text(tab.displayDomain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(
            width: SafariMetrics.TabOverview.cardWidth,
            height: SafariMetrics.TabOverview.cardHeight
        )
        .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
                .strokeBorder(
                    isHovering ? Color.accentColor.opacity(0.65) : SafariColors.capsuleBorder.opacity(0.6),
                    lineWidth: isHovering ? 1.5 : 0.5
                )
        }
        .shadow(
            color: .black.opacity(isHovering ? 0.14 : 0.05),
            radius: isHovering ? 12 : 3,
            x: 0,
            y: isHovering ? 5 : 1.5
        )
        .scaleEffect(isHovering ? 1.022 : 1.0)
        .offset(y: isHovering ? -2 : 0)
        .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
        .onHover { hovering in
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                isHovering = hovering
            }
        }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("复制标签页") {
                appState.duplicateTab(tab.id, in: windowState)
            }
            Divider()
            Button("关闭标签页") {
                onClose()
            }
            Button("关闭其他标签页") {
                appState.closeOtherTabs(except: tab.id, in: windowState)
            }
            .disabled(windowState.visibleTabs.count <= 1)
        }
    }
}

/// Shared crisp scaled miniature Start Page preview matching `active/07-tab-overview.png` Card 1.
private struct TabOverviewStartPageMiniPreview: View {
    @ObservedObject var appState: AppState

    var body: some View {
        let favs = Array(appState.favoriteBookmarks.prefix(16))
        ZStack {
            SafariColors.startPageBackground

            VStack(alignment: .leading, spacing: 8) {
                if !favs.isEmpty {
                    let cols = Array(repeating: GridItem(.fixed(15), spacing: 5), count: 8)
                    LazyVGrid(columns: cols, spacing: 6) {
                        ForEach(favs) { fav in
                            miniFavoriteTile(for: fav)
                        }
                    }
                }

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(SafariColors.privacyCardBackground)
                    .frame(height: 36)
                    .overlay(alignment: .leading) {
                        Image(systemName: SafariSymbols.privacyShield)
                            .font(.system(size: 10))
                            .foregroundStyle(SafariColors.privacyShieldGreen)
                            .padding(.leading, 8)
                    }
            }
            .frame(width: 155)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private func miniFavoriteTile(for fav: BookmarkItem) -> some View {
        if let img = appState.favicon(for: fav.urlString) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 15, height: 15)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(StartPageColorHelper.color(fromHex: fav.iconColorHex) ?? StartPageColorHelper.deterministicColor(for: fav.urlString))
                Text(String(fav.title.prefix(1)).uppercased())
                    .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: 15, height: 15)
        }
    }
}

private struct TabOverviewCardHeaderIcon: View {
    @ObservedObject var appState: AppState
    let tab: TabItem
    let isActiveWindow: Bool
    let colorScheme: ColorScheme

    var body: some View {
        if tab.isStartPage {
            Image(systemName: SafariSymbols.favorites)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.68 : 0.40))
        } else if let img = appState.favicon(for: tab.urlString) {
            let appearance = StartPageColorHelper.faviconAppearance(for: img)
            let needsLightChip = colorScheme == .dark && !appearance.isFullBleed && !appearance.needsDarkBacking
            if needsLightChip {
                ZStack {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.white)
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(1)
                }
                .frame(width: 14, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .opacity(isActiveWindow ? 1.0 : 0.55)
            } else {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 14, height: 14)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .opacity(isActiveWindow ? 1.0 : 0.55)
            }
        }
    }
}
