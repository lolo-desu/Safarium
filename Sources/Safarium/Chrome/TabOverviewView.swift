import SwiftUI

/// Shared dynamic grid geometry helper matching native macOS 26 Tahoe Safari Tab Overview:
/// - `<= 2` items: 2 huge centered columns (~82% width, matching user's `p1` reference)
/// - `3` items: 3 spacious centered columns (~86% width)
/// - `4+` items: dynamic 2..4 columns scaling across available width (`273×180pt` @ `1250×760pt` matching `07-tab-overview.png`)
private struct TabOverviewGridMetrics: Equatable {
    let columns: Int
    let spacing: CGFloat
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let gridStartX: CGFloat
    let gridOriginY: CGFloat
    let headerHeight: CGFloat
    let searchBarBottomPadding: CGFloat
    let scrollTopPadding: CGFloat

    static func compute(
        viewportSize: CGSize,
        totalItems: Int,
        searchBarBottomY: CGFloat
    ) -> TabOverviewGridMetrics {
        let W = max(320, viewportSize.width)
        let H = max(320, viewportSize.height)
        let scrollTopPadding: CGFloat = 18
        let aspect: CGFloat = min(1.65, max(1.48, W / max(1, H)))

        let columns: Int
        let padX: CGFloat
        let gap: CGFloat
        let cardW: CGFloat
        let cardH: CGFloat
        let headerH: CGFloat
        let searchBarBottomPadding: CGFloat

        if totalItems <= 2 {
            // Native p1: 2 spacious centered columns (~82% width, generous margins & gap)
            columns = max(1, min(2, totalItems == 0 ? 1 : 2))
            padX = min(160, max(56, round(W * 0.08)))
            gap = min(64, max(36, round(W * 0.048)))
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let availH = max(220, H - searchBarBottomY - scrollTopPadding - 48)
            let maxH = availH * 0.62
            let hFromW = rawW / aspect
            if hFromW > maxH {
                cardH = round(maxH)
                cardW = round(cardH * aspect)
            } else {
                cardW = round(rawW)
                cardH = round(hFromW)
            }
            headerH = 26
            searchBarBottomPadding = 14
        } else if totalItems == 3 {
            // 3 spacious centered columns (~86% width, zero awkward void on wide displays)
            columns = W < 680 ? 2 : 3
            padX = min(120, max(44, round(W * 0.06)))
            gap = min(40, max(24, round(W * 0.025)))
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let availH = max(200, H - searchBarBottomY - scrollTopPadding - 48)
            let maxH = availH * 0.50
            let hFromW = rawW / aspect
            if hFromW > maxH {
                cardH = round(maxH)
                cardW = round(cardH * aspect)
            } else {
                cardW = round(rawW)
                cardH = round(hFromW)
            }
            headerH = 25
            searchBarBottomPadding = 14
        } else {
            // 4+ items: dynamic 2..4 columns scaling smoothly (`273×180pt` @ 1250w, spacious on wide displays)
            if W < 720 {
                columns = 2
            } else if W < 980 {
                columns = 3
            } else {
                columns = 4
            }
            padX = max(SafariMetrics.TabOverview.gridHorizontalPadding, round(W * 0.04))
            gap = max(SafariMetrics.TabOverview.gridSpacing, min(30, round(W * 0.015)))
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns)
            cardW = max(220, floor(rawW))
            cardH = round(cardW / 1.52)
            headerH = SafariMetrics.TabOverview.cardHeaderHeight
            searchBarBottomPadding = 14.0
        }

        let totalGridW = CGFloat(columns) * cardW + CGFloat(max(0, columns - 1)) * gap
        let gridStartX = floor((W - totalGridW) / 2.0)
        let gridOriginY = searchBarBottomY + searchBarBottomPadding + scrollTopPadding

        return TabOverviewGridMetrics(
            columns: columns,
            spacing: gap,
            cardWidth: cardW,
            cardHeight: cardH,
            gridStartX: gridStartX,
            gridOriginY: gridOriginY,
            headerHeight: headerH,
            searchBarBottomPadding: searchBarBottomPadding,
            scrollTopPadding: scrollTopPadding
        )
    }

    func cardRect(at index: Int) -> CGRect {
        let row = index / max(1, columns)
        let col = index % max(1, columns)
        let x = gridStartX + CGFloat(col) * (cardWidth + spacing)
        let y = gridOriginY + CGFloat(row) * (cardHeight + spacing)
        return CGRect(x: x, y: y, width: cardWidth, height: cardHeight)
    }
}

/// Pixel-accurate macOS 26 Tahoe Tab Overview Grid (`Shift+Cmd+\`):
/// Airy frosted Tahoe backdrop, top-right 182x26pt "搜索标签页" pill, dynamic responsive cards
/// with hover-only `×` close button, flat `+` New Tab card, and true native Hero Card shrink/expand animations.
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
    @State private var heroHeaderHeight: CGFloat = SafariMetrics.TabOverview.cardHeaderHeight
    @State private var capturedCardFrames: [UUID: CGRect] = [:]
    @State private var isExiting: Bool = false
    @State private var heroOpacity: Double = 1.0
    @State private var backdropOpacity: Double = 1.0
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

    private var searchBarTopPadding: CGFloat {
        SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset
    }

    private var searchBarBottomY: CGFloat {
        searchBarTopPadding + SafariMetrics.TabOverview.searchFieldHeight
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
            let showsNewTabCard = searchText.isEmpty
            let totalItems = filteredTabs.count + (showsNewTabCard ? 1 : 0)
            let metrics = TabOverviewGridMetrics.compute(
                viewportSize: viewportSize,
                totalItems: totalItems,
                searchBarBottomY: searchBarBottomY
            )
            let columns = Array(
                repeating: GridItem(.fixed(metrics.cardWidth), spacing: metrics.spacing),
                count: metrics.columns
            )

            ZStack(alignment: .topLeading) {
                // Opaque heavily Gaussian-blurred Start Page + airy frosted veil (matches native p1 `media_1798524980615_d50e0d50.jpg`!):
                // 100% opaque to CEF underneath (zero Hero double-exposure) while letting real Start Page colors glow softly through.
                TabOverviewFrostedStartPageBackdrop(appState: appState)
                    .ignoresSafeArea()
                    .opacity(backdropOpacity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissWithHero(in: viewportSize, metrics: metrics)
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
                        .padding(.leading, 11)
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
                    .padding(.top, searchBarTopPadding)
                    .padding(.trailing, SafariMetrics.TabOverview.searchFieldRightInset)
                    .padding(.bottom, metrics.searchBarBottomPadding)
                    .opacity(chromeAndSiblingsOpacity)
                    .offset(y: chromeAndSiblingsOpacity > 0.5 ? 0 : -6)

                    // Dynamic Responsive Tab Grid (generous 18pt top padding inside ScrollView prevents shadow/corner clipping!)
                    if filteredTabs.isEmpty && !searchText.isEmpty {
                        VStack(spacing: 8) {
                            Spacer(minLength: 0)
                            Image(systemName: SafariSymbols.search)
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(Color.secondary.opacity(0.65))
                            Text("没有匹配的标签页")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color.primary.opacity(0.78))
                            Text("尝试使用其他关键词搜索当前窗口的标签页")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.bottom, 48)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            dismissWithHero(in: viewportSize, metrics: metrics)
                        }
                        .opacity(chromeAndSiblingsOpacity)
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: metrics.spacing) {
                                ForEach(filteredTabs) { tab in
                                    let isHiddenUnderHero = showHeroOverlay && heroTab?.id == tab.id
                                    TabOverviewCard(
                                        appState: appState,
                                        windowState: windowState,
                                        tab: tab,
                                        cardWidth: metrics.cardWidth,
                                        cardHeight: metrics.cardHeight,
                                        headerHeight: metrics.headerHeight,
                                        onSelect: {
                                            selectTabWithHero(tab, in: viewportSize, metrics: metrics)
                                        },
                                        onClose: {
                                            withAnimation(SafariAnimation.tabSwitch) {
                                                appState.closeTab(tab.id, in: windowState)
                                            }
                                        }
                                    )
                                    .onMiddleClick {
                                        withAnimation(SafariAnimation.tabSwitch) {
                                            appState.closeTab(tab.id, in: windowState)
                                        }
                                    }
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

                                // New Tab `+` Card (no scale/offset jump so top corners are NEVER clipped by ScrollView!)
                                if showsNewTabCard {
                                    let plusSize = min(64, max(36, metrics.cardHeight * 0.22))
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
                                            windowState.isAddressBarFocused = true
                                        }
                                    } label: {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
                                                .fill(.ultraThinMaterial)
                                            RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
                                                .fill(
                                                    colorScheme == .dark
                                                        ? Color.white.opacity(isHoveringNewTabCard ? 0.16 : 0.10)
                                                        : Color.black.opacity(isHoveringNewTabCard ? 0.18 : 0.12)
                                                )
                                            Image(systemName: "plus")
                                                .font(.system(size: plusSize, weight: .light))
                                                .foregroundStyle(Color.primary.opacity(isHoveringNewTabCard ? 0.72 : 0.56))
                                        }
                                        .frame(width: metrics.cardWidth, height: metrics.cardHeight)
                                        .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
                                        .shadow(
                                            color: .black.opacity(isHoveringNewTabCard ? 0.10 : 0.0),
                                            radius: isHoveringNewTabCard ? 10 : 0,
                                            x: 0,
                                            y: isHoveringNewTabCard ? 3 : 0
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .help("新建标签页")
                                    .opacity(chromeAndSiblingsOpacity)
                                    .scaleEffect(siblingsScale)
                                    .onHover { hovering in
                                        guard isHoveringNewTabCard != hovering else { return }
                                        withAnimation(SafariAnimation.hover) {
                                            isHoveringNewTabCard = hovering
                                        }
                                    }
                                }
                            }
                            .padding(.top, metrics.scrollTopPadding)
                            .padding(.horizontal, max(16, metrics.gridStartX))
                            .padding(.bottom, 40)
                        }
                        .clipped()
                    }
                }

                // True Native Safari Hero Card Layer: shrinks from full viewport -> exact dynamic card slot on enter,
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
                        headerHeight: heroHeaderHeight,
                        headerProgress: headerProgress,
                        cornerRadius: cornerRadius,
                        isExpanded: isExpanded
                    )
                    .frame(width: max(1, targetRect.width), height: max(1, targetRect.height))
                    .position(x: targetRect.midX, y: targetRect.midY)
                    .opacity(heroOpacity)
                    .allowsHitTesting(false)
                    .zIndex(20)
                }
            }
            .coordinateSpace(name: "TabOverviewRoot")
            .onPreferenceChange(TabOverviewCardFramesKey.self) { frames in
                capturedCardFrames.merge(frames) { _, new in new }
            }
            .onAppear {
                startHeroEnter(in: viewportSize, metrics: metrics)
            }
            .onExitCommand {
                dismissWithHero(in: viewportSize, metrics: metrics)
            }
        }
    }

    // MARK: - Deterministic Card Geometry & Hero Transitions

    private func deterministicCardRect(for tab: TabItem, metrics: TabOverviewGridMetrics) -> CGRect {
        let index = filteredTabs.firstIndex(where: { $0.id == tab.id }) ?? 0
        return metrics.cardRect(at: index)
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

    private func startHeroEnter(in viewportSize: CGSize, metrics: TabOverviewGridMetrics) {
        appState.captureActiveTabThumbnail(in: windowState)
        isExiting = false
        heroOpacity = 1.0
        backdropOpacity = 1.0
        let entryTab = windowState.activeTab ?? filteredTabs.first
        heroTab = entryTab
        heroHeaderHeight = metrics.headerHeight
        if let entryTab {
            heroCardRect = deterministicCardRect(for: entryTab, metrics: metrics)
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

    private func selectTabWithHero(_ tab: TabItem, in viewportSize: CGSize, metrics: TabOverviewGridMetrics) {
        guard !isExiting else { return }
        isExiting = true
        let startRect = capturedCardFrames[tab.id] ?? deterministicCardRect(for: tab, metrics: metrics)
        heroTab = tab
        heroCardRect = startRect
        heroHeaderHeight = metrics.headerHeight
        heroOpacity = 1.0
        heroPhase = .exitingStart

        // Switch active tab immediately so Chromium reveals the live WebContents behind the Hero card
        appState.selectTab(tab.id, in: windowState)

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.90)) {
                heroPhase = .exitingExpanded
                backdropOpacity = 0.0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                withAnimation(.easeOut(duration: 0.08)) {
                    heroOpacity = 0.0
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.29) {
                windowState.isTabOverviewVisible = false
            }
        }
    }

    private func dismissWithHero(in viewportSize: CGSize, metrics: TabOverviewGridMetrics) {
        guard !isExiting else { return }
        isExiting = true
        if let active = windowState.activeTab ?? filteredTabs.first {
            let startRect = capturedCardFrames[active.id] ?? deterministicCardRect(for: active, metrics: metrics)
            heroTab = active
            heroCardRect = startRect
            heroHeaderHeight = metrics.headerHeight
            heroOpacity = 1.0
            heroPhase = .exitingStart

            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.90)) {
                    heroPhase = .exitingExpanded
                    backdropOpacity = 0.0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) {
                    withAnimation(.easeOut(duration: 0.08)) {
                        heroOpacity = 0.0
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                    windowState.isTabOverviewVisible = false
                }
            }
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                heroPhase = .exitingExpanded
                backdropOpacity = 0.0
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

/// Opaque heavily Gaussian-blurred Start Page canvas behind frosted glass matching native Safari `p1`
/// (`media_1798524980615_d50e0d50.jpg`): renders real Favorites squircles + active wallpaper in a single
/// GPU `.drawingGroup(opaque: true)` pass so blurred colors shine softly through both backdrop & `+` tile
/// while staying 100% opaque to live CEF webviews underneath.
private struct TabOverviewFrostedStartPageBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState

    var body: some View {
        let config = appState.settingsStore.startPageConfig
        let favs = Array(appState.favoriteBookmarks.prefix(16))

        ZStack {
            if config.showBackgroundImage && config.backgroundPreset != .minimalSystem {
                StartPageBackgroundView(config: config)
            } else {
                SafariColors.startPageBackground
            }

            VStack(alignment: .leading, spacing: 36) {
                if !favs.isEmpty {
                    let cols = Array(
                        repeating: GridItem(.fixed(SafariMetrics.StartPage.favoriteTileWidth), spacing: 21.714),
                        count: SafariMetrics.StartPage.favoriteMaxColumns
                    )
                    LazyVGrid(columns: cols, spacing: 26) {
                        ForEach(favs) { fav in
                            blurredFavoriteSwatch(for: fav)
                        }
                    }
                }

                RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous)
                    .fill(SafariColors.privacyCardBackground)
                    .frame(height: 220)
            }
            .frame(maxWidth: SafariMetrics.StartPage.maxContentWidth)
            .padding(.top, 148)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .drawingGroup(opaque: true)
        .blur(radius: 44, opaque: true)
        .overlay {
            Rectangle()
                .fill(colorScheme == .dark ? Color.black.opacity(0.32) : Color.white.opacity(0.28))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func blurredFavoriteSwatch(for fav: BookmarkItem) -> some View {
        if let img = appState.favicon(for: fav.urlString) {
            ZStack {
                RoundedRectangle(cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius, style: .continuous)
                    .fill(Color.white)
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(10)
            }
            .frame(
                width: SafariMetrics.StartPage.favoriteIconSize,
                height: SafariMetrics.StartPage.favoriteIconSize
            )
            .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius, style: .continuous)
                .fill(StartPageColorHelper.color(fromHex: fav.iconColorHex) ?? StartPageColorHelper.deterministicColor(for: fav.urlString))
                .frame(
                    width: SafariMetrics.StartPage.favoriteIconSize,
                    height: SafariMetrics.StartPage.favoriteIconSize
                )
        }
    }
}

private struct TabOverviewHeroCard: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    let tab: TabItem
    let headerHeight: CGFloat
    let headerProgress: CGFloat
    let cornerRadius: CGFloat
    let isExpanded: Bool

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    var body: some View {
        VStack(spacing: 0) {
            // Card header smoothly collapses to 0pt when expanded full-viewport (no static `×`, matching p1)
            if headerProgress > 0.01 {
                HStack(spacing: 5) {
                    TabOverviewCardHeaderIcon(
                        appState: appState,
                        tab: tab,
                        isActiveWindow: isActiveWindow,
                        colorScheme: colorScheme
                    )
                    Text(tab.displayTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.88 : 0.52))
                        .lineLimit(1)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity)
                .frame(height: headerHeight * headerProgress)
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
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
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
                    .strokeBorder(SafariColors.capsuleBorder.opacity(0.55), lineWidth: 0.5)
            }
        }
        .shadow(
            color: .black.opacity(isExpanded ? 0.0 : 0.12),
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
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let headerHeight: CGFloat
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering: Bool = false
    @State private var isHoveringClose: Bool = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    var body: some View {
        VStack(spacing: 0) {
            // Clean header: centered favicon/star + bold title at rest; top-left `×` appears ONLY on hover (p1 match!)
            ZStack {
                HStack(spacing: 5) {
                    TabOverviewCardHeaderIcon(
                        appState: appState,
                        tab: tab,
                        isActiveWindow: isActiveWindow,
                        colorScheme: colorScheme
                    )
                    Text(tab.displayTitle)
                        .font(.system(size: headerHeight > 24 ? 12.5 : 12, weight: .semibold))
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
                    .opacity(isHovering ? 1.0 : 0.0)
                    .allowsHitTesting(isHovering)
                    .onHover { hovering in
                        if isHoveringClose != hovering { isHoveringClose = hovering }
                    }

                    Spacer()
                }
            }
            .frame(height: headerHeight)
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
                            width: cardWidth,
                            height: max(1, cardHeight - headerHeight),
                            alignment: .topLeading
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
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
                .strokeBorder(
                    isHovering ? SafariColors.controlAccent.opacity(0.60) : SafariColors.capsuleBorder.opacity(0.55),
                    lineWidth: isHovering ? 1.5 : 0.5
                )
        }
        .shadow(
            color: .black.opacity(isHovering ? 0.14 : 0.06),
            radius: isHovering ? 12 : 4,
            x: 0,
            y: isHovering ? 4 : 1.5
        )
        .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
        .onHover { hovering in
            guard isHovering != hovering else { return }
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
            if !hovering && isHoveringClose {
                isHoveringClose = false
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

/// Shared crisp scaled miniature Start Page preview scaling smoothly across 2-col, 3-col, and 4-col card sizes.
private struct TabOverviewStartPageMiniPreview: View {
    @ObservedObject var appState: AppState

    var body: some View {
        let favs = Array(appState.favoriteBookmarks.prefix(16))
        GeometryReader { geo in
            let scale = max(0.9, min(1.85, geo.size.width / 273.0))
            let tileSize = round(15 * scale)
            let tileGap = round(5 * scale)
            let gridW = tileSize * 8 + tileGap * 7

            ZStack {
                SafariColors.startPageBackground

                VStack(alignment: .leading, spacing: round(8 * scale)) {
                    if !favs.isEmpty {
                        let cols = Array(repeating: GridItem(.fixed(tileSize), spacing: tileGap), count: 8)
                        LazyVGrid(columns: cols, spacing: round(6 * scale)) {
                            ForEach(favs) { fav in
                                miniFavoriteTile(for: fav, size: tileSize)
                            }
                        }
                    }

                    RoundedRectangle(cornerRadius: round(4 * scale), style: .continuous)
                        .fill(SafariColors.privacyCardBackground)
                        .frame(height: round(36 * scale))
                        .overlay(alignment: .leading) {
                            Image(systemName: SafariSymbols.privacyShield)
                                .font(.system(size: round(10 * scale)))
                                .foregroundStyle(SafariColors.privacyShieldGreen)
                                .padding(.leading, round(8 * scale))
                        }
                }
                .frame(width: gridW)
                .padding(.top, round(12 * scale))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }

    @ViewBuilder
    private func miniFavoriteTile(for fav: BookmarkItem, size: CGFloat) -> some View {
        let radius = max(3, round(size * 0.23))
        if let img = appState.favicon(for: fav.urlString) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(StartPageColorHelper.color(fromHex: fav.iconColorHex) ?? StartPageColorHelper.deterministicColor(for: fav.urlString))
                Text(String(fav.title.prefix(1)).uppercased())
                    .font(.system(size: max(7, round(size * 0.48)), weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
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
