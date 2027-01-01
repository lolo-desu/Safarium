import SwiftUI

private struct TabOverviewGridMetrics: Equatable {
    let columns: Int, spacing: CGFloat, cardWidth: CGFloat, cardHeight: CGFloat
    let gridStartX: CGFloat, gridOriginY: CGFloat, headerHeight: CGFloat, searchBarBottomPadding: CGFloat, scrollTopPadding: CGFloat

    static func compute(viewportSize: CGSize, totalItems: Int, searchBarBottomY: CGFloat) -> TabOverviewGridMetrics {
        let W = max(320, viewportSize.width), H = max(320, viewportSize.height), scrollTopPadding: CGFloat = 18, aspect = min(1.65, max(1.48, W / max(1, H)))
        let columns: Int, padX: CGFloat, gap: CGFloat, cardW: CGFloat, cardH: CGFloat, headerH: CGFloat
        if totalItems <= 2 {
            columns = max(1, min(2, totalItems == 0 ? 1 : 2)); padX = min(160, max(56, round(W * 0.08))); gap = min(64, max(36, round(W * 0.048)))
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns), maxH = max(220, H - searchBarBottomY - scrollTopPadding - 48) * 0.62, hFromW = rawW / aspect
            (cardW, cardH) = hFromW > maxH ? (round(maxH * aspect), round(maxH)) : (round(rawW), round(hFromW)); headerH = 26
        } else if totalItems == 3 {
            columns = W < 680 ? 2 : 3; padX = min(120, max(44, round(W * 0.06))); gap = min(40, max(24, round(W * 0.025)))
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns), maxH = max(200, H - searchBarBottomY - scrollTopPadding - 48) * 0.50, hFromW = rawW / aspect
            (cardW, cardH) = hFromW > maxH ? (round(maxH * aspect), round(maxH)) : (round(rawW), round(hFromW)); headerH = 25
        } else {
            columns = W < 720 ? 2 : (W < 980 ? 3 : 4); padX = max(SafariMetrics.TabOverview.gridHorizontalPadding, round(W * 0.04)); gap = max(SafariMetrics.TabOverview.gridSpacing, min(30, round(W * 0.015)))
            cardW = max(220, floor((W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns))); cardH = round(cardW / 1.52); headerH = SafariMetrics.TabOverview.cardHeaderHeight
        }
        let searchBarBottomPadding: CGFloat = 14, totalGridW = CGFloat(columns) * cardW + CGFloat(max(0, columns - 1)) * gap
        return TabOverviewGridMetrics(columns: columns, spacing: gap, cardWidth: cardW, cardHeight: cardH, gridStartX: floor((W - totalGridW) / 2.0), gridOriginY: searchBarBottomY + searchBarBottomPadding + scrollTopPadding, headerHeight: headerH, searchBarBottomPadding: searchBarBottomPadding, scrollTopPadding: scrollTopPadding)
    }

    func cardRect(at index: Int) -> CGRect {
        let cols = max(1, columns)
        return CGRect(x: gridStartX + CGFloat(index % cols) * (cardWidth + spacing), y: gridOriginY + CGFloat(index / cols) * (cardHeight + spacing), width: cardWidth, height: cardHeight)
    }
}

public struct TabOverviewView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @Environment(\.colorScheme) private var colorScheme
    @State private var searchText = ""; @State private var isHoveringNewTabCard = false
    @State private var heroPhase: HeroPhase = .enteringExpanded; @State private var heroTab: TabItem? = nil
    @State private var heroCardRect: CGRect = .zero; @State private var heroHeaderHeight: CGFloat = SafariMetrics.TabOverview.cardHeaderHeight
    @State private var capturedCardFrames: [UUID: CGRect] = [:]; @State private var isExiting = false
    @State private var heroOpacity = 1.0; @State private var backdropOpacity = 1.0

    private enum HeroPhase: Equatable { case enteringExpanded, enteringSettling, resting, exitingStart, exitingExpanded }

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    private var filteredTabs: [TabItem] {
        let base = windowState.visibleTabs, trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return base }
        return base.filter { $0.displayTitle.lowercased().contains(trimmed) || $0.urlString.lowercased().contains(trimmed) || $0.displayDomain.lowercased().contains(trimmed) }
    }

    private var searchBarTopPadding: CGFloat { SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset }
    private var searchBarBottomY: CGFloat { searchBarTopPadding + SafariMetrics.TabOverview.searchFieldHeight }
    private var chromeAndSiblingsOpacity: Double { (heroPhase == .enteringExpanded || heroPhase == .exitingExpanded) ? 0.0 : 1.0 }
    private var siblingsScale: CGFloat { (heroPhase == .enteringExpanded || heroPhase == .exitingExpanded) ? 0.94 : 1.0 }
    private var showHeroOverlay: Bool { heroTab != nil && heroPhase != .resting }

    public var body: some View {
        GeometryReader { rootGeo in
            let viewportSize = rootGeo.size, showsNewTabCard = searchText.isEmpty
            let metrics = TabOverviewGridMetrics.compute(viewportSize: viewportSize, totalItems: filteredTabs.count + (showsNewTabCard ? 1 : 0), searchBarBottomY: searchBarBottomY)
            let columns = Array(repeating: GridItem(.fixed(metrics.cardWidth), spacing: metrics.spacing), count: metrics.columns)

            ZStack(alignment: .topLeading) {
                TabOverviewFrostedStartPageBackdrop(appState: appState).ignoresSafeArea().opacity(backdropOpacity)
                    .contentShape(Rectangle()).onTapGesture { dismissWithHero(metrics: metrics) }

                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        CapsuleSearchField("搜索标签页", text: $searchText, height: SafariMetrics.TabOverview.searchFieldHeight, fontSize: 12.5, iconSize: 11.5, useGlass: true, glassTint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil, showsFocusRing: true)
                            .frame(width: SafariMetrics.TabOverview.searchFieldWidth)
                    }
                    .padding(.top, searchBarTopPadding).padding(.trailing, SafariMetrics.TabOverview.searchFieldRightInset).padding(.bottom, metrics.searchBarBottomPadding)
                    .opacity(chromeAndSiblingsOpacity).offset(y: chromeAndSiblingsOpacity > 0.5 ? 0 : -6)

                    if filteredTabs.isEmpty && !searchText.isEmpty {
                        VStack(spacing: 8) {
                            Spacer(minLength: 0)
                            Image(systemName: SafariSymbols.search).font(.system(size: 28, weight: .light)).foregroundStyle(Color.secondary.opacity(0.65))
                            Text("没有匹配的标签页").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.primary.opacity(0.78))
                            Text("尝试使用其他关键词搜索当前窗口的标签页").font(.system(size: 12.5)).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 48).contentShape(Rectangle())
                            .onTapGesture { dismissWithHero(metrics: metrics) }.opacity(chromeAndSiblingsOpacity)
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: metrics.spacing) {
                                ForEach(filteredTabs) { tab in
                                    let hidden = showHeroOverlay && heroTab?.id == tab.id
                                    TabOverviewCard(appState: appState, windowState: windowState, tab: tab, cardWidth: metrics.cardWidth, cardHeight: metrics.cardHeight, headerHeight: metrics.headerHeight, onSelect: { selectTabWithHero(tab, metrics: metrics) }, onClose: { withAnimation(SafariAnimation.tabSwitch) { appState.closeTab(tab.id, in: windowState) } })
                                        .onMiddleClick { withAnimation(SafariAnimation.tabSwitch) { appState.closeTab(tab.id, in: windowState) } }
                                        .background { GeometryReader { cg in Color.clear.preference(key: TabOverviewCardFramesKey.self, value: [tab.id: cg.frame(in: .named("TabOverviewRoot"))]) } }
                                        .opacity(hidden ? 0.0 : chromeAndSiblingsOpacity).scaleEffect(hidden ? 1.0 : siblingsScale)
                                }
                                if showsNewTabCard { newTabCard(metrics: metrics) }
                            }.padding(.top, metrics.scrollTopPadding).padding(.horizontal, max(16, metrics.gridStartX)).padding(.bottom, 40)
                        }.clipped()
                    }
                }

                if showHeroOverlay, let activeHeroTab = heroTab {
                    let isExpanded = heroPhase == .enteringExpanded || heroPhase == .exitingExpanded
                    let targetRect = isExpanded ? expandedViewportRect(for: activeHeroTab, in: viewportSize) : heroCardRect
                    TabOverviewHeroCard(appState: appState, tab: activeHeroTab, headerHeight: heroHeaderHeight, headerProgress: isExpanded ? 0 : 1, cornerRadius: isExpanded ? 0 : SafariMetrics.TabOverview.cardCornerRadius, isExpanded: isExpanded)
                        .frame(width: max(1, targetRect.width), height: max(1, targetRect.height))
                        .position(x: targetRect.midX, y: targetRect.midY).opacity(heroOpacity).allowsHitTesting(false).zIndex(20)
                }
            }
            .coordinateSpace(name: "TabOverviewRoot")
            .onPreferenceChange(TabOverviewCardFramesKey.self) { capturedCardFrames.merge($0) { _, new in new } }
            .onAppear { startHeroEnter(metrics: metrics) }
            .onExitCommand { dismissWithHero(metrics: metrics) }
        }
    }

    private func newTabCard(metrics: TabOverviewGridMetrics) -> some View {
        let plusSize = min(64, max(36, metrics.cardHeight * 0.22)), shape = RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
        return Button {
            guard !isExiting else { return }
            isExiting = true; withAnimation(.easeOut(duration: 0.16)) { heroTab = nil; heroPhase = .exitingExpanded }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { _ = appState.createTab(in: windowState, select: true); windowState.isTabOverviewVisible = false; windowState.isAddressBarFocused = true }
        } label: {
            ZStack { shape.fill(.ultraThinMaterial); shape.fill(colorScheme == .dark ? Color.white.opacity(isHoveringNewTabCard ? 0.16 : 0.10) : Color.black.opacity(isHoveringNewTabCard ? 0.18 : 0.12)); Image(systemName: "plus").font(.system(size: plusSize, weight: .light)).foregroundStyle(Color.primary.opacity(isHoveringNewTabCard ? 0.72 : 0.56)) }
                .frame(width: metrics.cardWidth, height: metrics.cardHeight).clipShape(shape)
                .shadow(color: .black.opacity(isHoveringNewTabCard ? 0.10 : 0.0), radius: isHoveringNewTabCard ? 10 : 0, x: 0, y: isHoveringNewTabCard ? 3 : 0).contentShape(shape)
        }
        .buttonStyle(.plain).help("新建标签页").opacity(chromeAndSiblingsOpacity).scaleEffect(siblingsScale)
        .onHover { guard isHoveringNewTabCard != $0 else { return }; let h = $0; withAnimation(SafariAnimation.hover) { isHoveringNewTabCard = h } }
    }

    private func deterministicCardRect(for tab: TabItem, metrics: TabOverviewGridMetrics) -> CGRect { metrics.cardRect(at: filteredTabs.firstIndex(where: { $0.id == tab.id }) ?? 0) }

    private func expandedViewportRect(for tab: TabItem, in viewportSize: CGSize) -> CGRect {
        if tab.isStartPage { return CGRect(origin: .zero, size: viewportSize) }
        let s = appState.settingsStore.settings, showSep = s.tabBarLayout == .separate && (s.alwaysShowTabBar || windowState.visibleTabs.count > 1)
        let topY = SafariMetrics.Toolbar.height + (showSep ? SafariMetrics.TabBar.separateTotalHeight : 0) + (windowState.isFindBarVisible ? SafariMetrics.Overlays.findBarHeight : 0)
        return CGRect(x: 0, y: topY, width: viewportSize.width, height: max(1, viewportSize.height - topY))
    }

    private func startHeroEnter(metrics: TabOverviewGridMetrics) {
        appState.captureActiveTabThumbnail(in: windowState); isExiting = false; heroOpacity = 1.0; backdropOpacity = 1.0
        let entryTab = windowState.activeTab ?? filteredTabs.first
        heroTab = entryTab; heroHeaderHeight = metrics.headerHeight
        if let entryTab { heroCardRect = deterministicCardRect(for: entryTab, metrics: metrics) }
        heroPhase = .enteringExpanded
        DispatchQueue.main.async {
            guard !isExiting else { return }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) { heroPhase = .enteringSettling }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.31) { guard !isExiting, heroPhase == .enteringSettling else { return }; heroPhase = .resting }
        }
    }

    private func runHeroExit(tab: TabItem, metrics: TabOverviewGridMetrics, springDuration: Double, fadeDelay: Double, closeDelay: Double) {
        heroTab = tab; heroCardRect = capturedCardFrames[tab.id] ?? deterministicCardRect(for: tab, metrics: metrics)
        heroHeaderHeight = metrics.headerHeight; heroOpacity = 1.0; heroPhase = .exitingStart
        DispatchQueue.main.async {
            withAnimation(.spring(response: springDuration, dampingFraction: 0.90)) { heroPhase = .exitingExpanded; backdropOpacity = 0.0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + fadeDelay) { withAnimation(.easeOut(duration: 0.08)) { heroOpacity = 0.0 } }
            DispatchQueue.main.asyncAfter(deadline: .now() + closeDelay) { windowState.isTabOverviewVisible = false }
        }
    }

    private func selectTabWithHero(_ tab: TabItem, metrics: TabOverviewGridMetrics) {
        guard !isExiting else { return }; isExiting = true; appState.selectTab(tab.id, in: windowState)
        runHeroExit(tab: tab, metrics: metrics, springDuration: 0.26, fadeDelay: 0.20, closeDelay: 0.29)
    }

    private func dismissWithHero(metrics: TabOverviewGridMetrics) {
        guard !isExiting else { return }; isExiting = true
        if let active = windowState.activeTab ?? filteredTabs.first { runHeroExit(tab: active, metrics: metrics, springDuration: 0.25, fadeDelay: 0.19, closeDelay: 0.28) }
        else { withAnimation(.easeOut(duration: 0.16)) { heroPhase = .exitingExpanded; backdropOpacity = 0.0 }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { windowState.isTabOverviewVisible = false } }
    }
}

private struct TabOverviewCardFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { _, new in new } }
}

private struct TabOverviewFrostedStartPageBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    var body: some View {
        let config = appState.settingsStore.startPageConfig, favs = Array(appState.favoriteBookmarks.prefix(16))
        ZStack {
            if config.showBackgroundImage && config.backgroundPreset != .minimalSystem { StartPageBackgroundView(config: config) } else { SafariColors.startPageBackground }
            VStack(alignment: .leading, spacing: 36) {
                if !favs.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(SafariMetrics.StartPage.favoriteTileWidth), spacing: 21.714), count: SafariMetrics.StartPage.favoriteMaxColumns), spacing: 26) {
                        ForEach(favs) { fav in
                            let sz = SafariMetrics.StartPage.favoriteIconSize, shape = RoundedRectangle(cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius, style: .continuous)
                            if let img = appState.favicon(for: fav.urlString) {
                                ZStack { shape.fill(Color.white); Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).padding(10) }.frame(width: sz, height: sz).clipShape(shape)
                            } else {
                                shape.fill(StartPageColorHelper.color(fromHex: fav.iconColorHex) ?? StartPageColorHelper.deterministicColor(for: fav.urlString)).frame(width: sz, height: sz)
                            }
                        }
                    }
                }
                RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous).fill(SafariColors.privacyCardBackground).frame(height: 220)
            }.frame(maxWidth: SafariMetrics.StartPage.maxContentWidth).padding(.top, 148).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .drawingGroup(opaque: true).blur(radius: 44, opaque: true)
        .overlay { Rectangle().fill(colorScheme == .dark ? Color.black.opacity(0.32) : Color.white.opacity(0.28)).allowsHitTesting(false) }
    }
}

private struct TabOverviewHeroCard: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    let tab: TabItem, headerHeight: CGFloat, headerProgress: CGFloat, cornerRadius: CGFloat, isExpanded: Bool
    var body: some View {
        let activeWin = controlActiveState != .inactive, shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        VStack(spacing: 0) {
            if headerProgress > 0.01 {
                TabOverviewCardHeaderLabel(appState: appState, tab: tab, fontSize: 12.5, activeWin: activeWin, colorScheme: colorScheme)
                    .frame(maxWidth: .infinity).frame(height: headerHeight * headerProgress).opacity(Double(headerProgress)).background(Color(nsColor: .textBackgroundColor)).clipped()
            }
            TabOverviewCardPreviewBody(appState: appState, tab: tab, fixedSize: nil).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(shape).overlay { if !isExpanded { shape.strokeBorder(SafariColors.capsuleBorder.opacity(0.55), lineWidth: 0.5) } }
        .shadow(color: .black.opacity(isExpanded ? 0.0 : 0.12), radius: isExpanded ? 0 : 12, x: 0, y: isExpanded ? 0 : 4)
    }
}

private struct TabOverviewCard: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem, cardWidth: CGFloat, cardHeight: CGFloat, headerHeight: CGFloat, onSelect: () -> Void, onClose: () -> Void
    @State private var isHovering = false; @State private var isHoveringClose = false

    var body: some View {
        let activeWin = controlActiveState != .inactive, shape = RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
        VStack(spacing: 0) {
            ZStack {
                TabOverviewCardHeaderLabel(appState: appState, tab: tab, fontSize: headerHeight > 24 ? 12.5 : 12, activeWin: activeWin, colorScheme: colorScheme)
                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(activeWin ? Color.primary.opacity(isHoveringClose ? 0.88 : 0.56) : Color.primary.opacity(0.35))
                            .frame(width: SafariMetrics.TabOverview.closeButtonSize, height: SafariMetrics.TabOverview.closeButtonSize).contentShape(Rectangle())
                    }.buttonStyle(.plain).padding(.leading, 4).opacity(isHovering ? 1.0 : 0.0).allowsHitTesting(isHovering).onHover { if isHoveringClose != $0 { isHoveringClose = $0 } }
                    Spacer()
                }
            }.frame(height: headerHeight).background(Color(nsColor: .textBackgroundColor))
            TabOverviewCardPreviewBody(appState: appState, tab: tab, fixedSize: CGSize(width: cardWidth, height: max(1, cardHeight - headerHeight))).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: cardWidth, height: cardHeight).clipShape(shape)
        .overlay { shape.strokeBorder(isHovering ? SafariColors.controlAccent.opacity(0.60) : SafariColors.capsuleBorder.opacity(0.55), lineWidth: isHovering ? 1.5 : 0.5) }
        .shadow(color: .black.opacity(isHovering ? 0.14 : 0.06), radius: isHovering ? 12 : 4, x: 0, y: isHovering ? 4 : 1.5).contentShape(shape)
        .onHover { h in guard isHovering != h else { return }; withAnimation(SafariAnimation.hover) { isHovering = h }; if !h { isHoveringClose = false } }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("复制标签页") { appState.duplicateTab(tab.id, in: windowState) }; Divider(); Button("关闭标签页") { onClose() }
            Button("关闭其他标签页") { appState.closeOtherTabs(except: tab.id, in: windowState) }.disabled(windowState.visibleTabs.count <= 1)
        }
    }
}

private struct TabOverviewCardPreviewBody: View {
    @ObservedObject var appState: AppState
    let tab: TabItem, fixedSize: CGSize?
    var body: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)
            if tab.isStartPage {
                TabOverviewStartPageMiniPreview(appState: appState)
            } else if let thumb = appState.thumbnail(for: tab.id) {
                if let fixedSize {
                    Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill).frame(width: fixedSize.width, height: fixedSize.height, alignment: .topLeading).clipped()
                } else {
                    GeometryReader { geo in Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill).frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading).clipped() }
                }
            } else {
                VStack(spacing: 8) {
                    if let img = appState.favicon(for: tab.urlString) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else { Image(systemName: SafariSymbols.globe).font(.system(size: 24, weight: .light)).foregroundStyle(.tertiary) }
                    Text(tab.displayDomain).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

private struct TabOverviewStartPageMiniPreview: View {
    @ObservedObject var appState: AppState
    var body: some View {
        let favs = Array(appState.favoriteBookmarks.prefix(16))
        GeometryReader { geo in
            let scale = max(0.9, min(1.85, geo.size.width / 273.0)), tileSize = round(15 * scale), tileGap = round(5 * scale)
            ZStack {
                SafariColors.startPageBackground
                VStack(alignment: .leading, spacing: round(8 * scale)) {
                    if !favs.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tileSize), spacing: tileGap), count: 8), spacing: round(6 * scale)) {
                            ForEach(favs) { fav in
                                let r = max(3, round(tileSize * 0.23)), shape = RoundedRectangle(cornerRadius: r, style: .continuous)
                                if let img = appState.favicon(for: fav.urlString) {
                                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: tileSize, height: tileSize).background(Color.white).clipShape(shape)
                                } else {
                                    ZStack {
                                        shape.fill(StartPageColorHelper.color(fromHex: fav.iconColorHex) ?? StartPageColorHelper.deterministicColor(for: fav.urlString))
                                        Text(String(fav.title.prefix(1)).uppercased()).font(.system(size: max(7, round(tileSize * 0.48)), weight: .semibold, design: .rounded)).foregroundStyle(.white)
                                    }.frame(width: tileSize, height: tileSize)
                                }
                            }
                        }
                    }
                    RoundedRectangle(cornerRadius: round(4 * scale), style: .continuous).fill(SafariColors.privacyCardBackground).frame(height: round(36 * scale))
                        .overlay(alignment: .leading) { Image(systemName: SafariSymbols.privacyShield).font(.system(size: round(10 * scale))).foregroundStyle(SafariColors.privacyShieldGreen).padding(.leading, round(8 * scale)) }
                }.frame(width: tileSize * 8 + tileGap * 7).padding(.top, round(12 * scale)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

private struct TabOverviewCardHeaderLabel: View {
    @ObservedObject var appState: AppState
    let tab: TabItem, fontSize: CGFloat, activeWin: Bool, colorScheme: ColorScheme
    var body: some View {
        HStack(spacing: 5) {
            if tab.isStartPage { Image(systemName: SafariSymbols.favorites).font(.system(size: 11.5, weight: .regular)).foregroundStyle(Color.primary.opacity(activeWin ? 0.68 : 0.40)) }
            else if let img = appState.favicon(for: tab.urlString) {
                let appearance = StartPageColorHelper.faviconAppearance(for: img), shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
                if colorScheme == .dark && !appearance.isFullBleed && !appearance.needsDarkBacking {
                    ZStack { shape.fill(Color.white); Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).padding(1) }.frame(width: 14, height: 14).clipShape(shape).opacity(activeWin ? 1.0 : 0.55)
                } else { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: 14, height: 14).clipShape(shape).opacity(activeWin ? 1.0 : 0.55) }
            }
            Text(tab.displayTitle).font(.system(size: fontSize, weight: .semibold)).foregroundStyle(Color.primary.opacity(activeWin ? 0.88 : 0.52)).lineLimit(1)
        }.padding(.horizontal, 28)
    }
}
