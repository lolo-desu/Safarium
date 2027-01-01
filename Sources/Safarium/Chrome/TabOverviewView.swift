import AppKit
import QuartzCore
import SwiftUI

private struct TabOverviewGridMetrics: Equatable {
    let columns: Int, colSpacing: CGFloat, rowSpacing: CGFloat
    let cardWidth: CGFloat, cardHeight: CGFloat
    let gridStartX: CGFloat, gridOriginY: CGFloat, headerHeight: CGFloat
    let searchBarBottomPadding: CGFloat, scrollTopPadding: CGFloat

    /// Ground-truth macOS 26 Safari Tab Overview geometry (measured at 1440×900 2× Retina):
    /// - Search bar: x = W - 10 - 180, y = 59 (toolbar 52 + topInset 7), h = 24 -> bottomY = 83
    /// - Grid originY = 115.0pt (searchBarBottomY 83 + 14 + 18 = 115)
    /// - 2 tiles (1 tab + '+'): 2 cols, wide centered cards (~1.537 aspect)
    /// - 3 tiles (2 tabs + '+'): 3 cols, padX=66, colGap=36, cardW=412, cardH=268 (aspect 1.537), hdrH=25
    /// - 4+ tiles (4 tabs + '+'): 4 cols, padX=50, colGap=20, rowGap=44, cardW=320, cardH=214 (aspect 1.495), hdrH=25
    static func compute(viewportSize: CGSize, totalItems: Int, searchBarBottomY: CGFloat) -> TabOverviewGridMetrics {
        let W = max(320, viewportSize.width), H = max(320, viewportSize.height)
        let searchBarBottomPadding: CGFloat = 14, scrollTopPadding: CGFloat = 18
        let headerH: CGFloat = SafariMetrics.TabOverview.cardHeaderHeight
        let columns: Int, padX: CGFloat, colGap: CGFloat, rowGap: CGFloat, cardW: CGFloat, cardH: CGFloat

        if totalItems <= 2 {
            columns = max(1, min(2, totalItems == 0 ? 1 : 2))
            padX = min(160, max(56, round(W * 0.08)))
            colGap = min(64, max(36, round(W * 0.048)))
            rowGap = 44
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * colGap) / CGFloat(columns)
            let maxH = max(220, H - searchBarBottomY - searchBarBottomPadding - scrollTopPadding - 48) * 0.62
            let hFromW = rawW / 1.537
            (cardW, cardH) = hFromW > maxH ? (round(maxH * 1.537), round(maxH)) : (round(rawW), round(hFromW))
        } else if totalItems == 3 {
            columns = W < 680 ? 2 : 3
            padX = min(96, max(44, round(W * (66.0 / 1440.0))))
            colGap = min(40, max(24, round(W * 0.025)))
            rowGap = 44
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * colGap) / CGFloat(columns)
            let maxH = max(200, H - searchBarBottomY - searchBarBottomPadding - scrollTopPadding - 48) * 0.56
            let hFromW = rawW / 1.537
            (cardW, cardH) = hFromW > maxH ? (round(maxH * 1.537), round(maxH)) : (round(rawW), round(hFromW))
        } else {
            columns = W < 720 ? 2 : (W < 980 ? 3 : 4)
            padX = W >= 980 ? SafariMetrics.TabOverview.gridHorizontalPadding : max(28, round(W * 0.04))
            colGap = SafariMetrics.TabOverview.gridSpacing
            rowGap = SafariMetrics.TabOverview.gridRowSpacing
            cardW = max(220, floor((W - padX * 2 - CGFloat(columns - 1) * colGap) / CGFloat(columns)))
            cardH = round(cardW / 1.495)
        }

        let totalGridW = CGFloat(columns) * cardW + CGFloat(max(0, columns - 1)) * colGap
        return TabOverviewGridMetrics(
            columns: columns, colSpacing: colGap, rowSpacing: rowGap,
            cardWidth: cardW, cardHeight: cardH,
            gridStartX: floor((W - totalGridW) / 2.0),
            gridOriginY: searchBarBottomY + searchBarBottomPadding + scrollTopPadding,
            headerHeight: headerH,
            searchBarBottomPadding: searchBarBottomPadding,
            scrollTopPadding: scrollTopPadding
        )
    }

    func cardRect(at index: Int) -> CGRect {
        let cols = max(1, columns)
        return CGRect(
            x: gridStartX + CGFloat(index % cols) * (cardWidth + colSpacing),
            y: gridOriginY + CGFloat(index / cols) * (cardHeight + rowSpacing),
            width: cardWidth, height: cardHeight
        )
    }
}

/// Pure 200Hz CoreAnimation GPU hero layer animator (zero SwiftUI main-thread layout per frame!).
/// Interpolates `CATransform3D` + `cornerRadius` + header reveal directly in WindowServer at up to 200Hz.
private struct TabOverviewHeroCAOverlay: NSViewRepresentable {
    let image: NSImage?
    let title: String
    let favicon: NSImage?
    let isStartPage: Bool
    let isDark: Bool
    let fromRect: CGRect
    let toRect: CGRect
    let headerHeight: CGFloat
    let isEntering: Bool
    let duration: Double
    let triggerId: Int

    func makeNSView(context: Context) -> HeroHostNSView {
        let v = HeroHostNSView()
        v.wantsLayer = true
        v.layer?.masksToBounds = false
        return v
    }

    func updateNSView(_ nsView: HeroHostNSView, context: Context) {
        guard fromRect.width > 1, toRect.width > 1 else { return }
        if triggerId == 0 {
            if nsView.lastTriggerId == -1 {
                nsView.lastTriggerId = 0
                nsView.setStaticExpanded(image: image, isDark: isDark, rect: fromRect)
            }
            return
        }
        guard nsView.lastTriggerId != triggerId else { return }
        nsView.lastTriggerId = triggerId
        nsView.runAnimation(
            image: image, title: title, favicon: favicon, isStartPage: isStartPage, isDark: isDark,
            fromRect: fromRect, toRect: toRect, headerHeight: headerHeight,
            isEntering: isEntering, duration: duration
        )
    }

    final class HeroHostNSView: NSView {
        var lastTriggerId: Int = -1
        private let cardLayer = CALayer()
        private let imageLayer = CALayer()
        private let headerLayer = CALayer()

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            cardLayer.masksToBounds = true
            cardLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            imageLayer.contentsGravity = .resizeAspectFill
            imageLayer.masksToBounds = true
            headerLayer.masksToBounds = true
            cardLayer.addSublayer(imageLayer)
            cardLayer.addSublayer(headerLayer)
            layer?.addSublayer(cardLayer)
        }
        required init?(coder: NSCoder) { fatalError() }

        func setStaticExpanded(image: NSImage?, isDark: Bool, rect: CGRect) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cardLayer.removeAllAnimations()
            cardLayer.bounds = CGRect(origin: .zero, size: rect.size)
            cardLayer.position = CGPoint(x: rect.midX, y: rect.midY)
            cardLayer.transform = CATransform3DIdentity
            cardLayer.cornerRadius = 0
            cardLayer.backgroundColor = isDark
                ? CGColor(srgbRed: 0.149, green: 0.145, blue: 0.149, alpha: 1.0)
                : CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            imageLayer.frame = CGRect(origin: .zero, size: rect.size)
            if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                imageLayer.contents = cg
                imageLayer.contentsScale = window?.backingScaleFactor ?? 2.0
            }
            headerLayer.opacity = 0
            CATransaction.commit()
        }

        func runAnimation(
            image: NSImage?, title: String, favicon: NSImage?, isStartPage: Bool, isDark: Bool,
            fromRect: CGRect, toRect: CGRect, headerHeight: CGFloat,
            isEntering: Bool, duration: Double
        ) {
            let expandedRect = isEntering ? fromRect : toRect
            let cardRect = isEntering ? toRect : fromRect
            let scaleX = max(0.05, cardRect.width / max(1, expandedRect.width))
            let scaleY = max(0.05, cardRect.height / max(1, expandedRect.height))
            let scaleMin = max(0.05, min(scaleX, scaleY))

            let timing = CAMediaTimingFunction(controlPoints: 0.22, 0.90, 0.30, 1.0)
            let fpsRange = CAFrameRateRange(minimum: 120, maximum: 200, preferred: 200)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cardLayer.removeAllAnimations()
            imageLayer.removeAllAnimations()
            headerLayer.removeAllAnimations()

            // Base geometry is the full expanded viewport size so image pixels never resample!
            cardLayer.bounds = CGRect(origin: .zero, size: expandedRect.size)
            cardLayer.backgroundColor = isDark
                ? CGColor(srgbRed: 0.149, green: 0.145, blue: 0.149, alpha: 1.0)
                : CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)

            imageLayer.frame = CGRect(origin: .zero, size: expandedRect.size)
            if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                imageLayer.contents = cg
                imageLayer.contentsScale = window?.backingScaleFactor ?? 2.0
            } else {
                imageLayer.contents = nil
            }

            // Crisp header rendered at card-equivalent height in expanded coordinates
            let scaledHeaderH = headerHeight / scaleY
            headerLayer.frame = CGRect(x: 0, y: 0, width: expandedRect.width, height: scaledHeaderH)
            headerLayer.contents = renderHeaderImage(
                width: cardRect.width, height: headerHeight, title: title, favicon: favicon,
                isStartPage: isStartPage, isDark: isDark, scale: window?.backingScaleFactor ?? 2.0
            )
            headerLayer.contentsGravity = .resize

            let expandedPos = CGPoint(x: expandedRect.midX, y: expandedRect.midY)
            let cardPos = CGPoint(x: cardRect.midX, y: cardRect.midY)
            let expandedTransform = CATransform3DIdentity
            let cardTransform = CATransform3DMakeScale(scaleX, scaleY, 1.0)
            let cardCorner = SafariMetrics.TabOverview.cardCornerRadius / scaleMin

            let startPos = isEntering ? expandedPos : cardPos
            let endPos = isEntering ? cardPos : expandedPos
            let startTx = isEntering ? expandedTransform : cardTransform
            let endTx = isEntering ? cardTransform : expandedTransform
            let startCorner: CGFloat = isEntering ? 0.0 : cardCorner
            let endCorner: CGFloat = isEntering ? cardCorner : 0.0
            let startHdrOp: Float = isEntering ? 0.0 : 1.0
            let endHdrOp: Float = isEntering ? 1.0 : 0.0

            cardLayer.position = endPos
            cardLayer.transform = endTx
            cardLayer.cornerRadius = endCorner
            headerLayer.opacity = endHdrOp
            CATransaction.commit()

            func makeAnim(_ keyPath: String, from: Any, to: Any) -> CABasicAnimation {
                let a = CABasicAnimation(keyPath: keyPath)
                a.fromValue = from
                a.toValue = to
                a.duration = duration
                a.timingFunction = timing
                a.preferredFrameRateRange = fpsRange
                a.fillMode = .forwards
                a.isRemovedOnCompletion = false
                return a
            }

            CATransaction.begin()
            cardLayer.add(makeAnim("position", from: NSValue(point: startPos), to: NSValue(point: endPos)), forKey: "pos")
            cardLayer.add(makeAnim("transform", from: NSValue(caTransform3D: startTx), to: NSValue(caTransform3D: endTx)), forKey: "tx")
            cardLayer.add(makeAnim("cornerRadius", from: startCorner, to: endCorner), forKey: "cr")
            headerLayer.add(makeAnim("opacity", from: startHdrOp, to: endHdrOp), forKey: "hop")
            CATransaction.commit()
        }

        private func renderHeaderImage(
            width: CGFloat, height: CGFloat, title: String, favicon: NSImage?,
            isStartPage: Bool, isDark: Bool, scale: CGFloat
        ) -> CGImage? {
            let pw = max(2, Int(ceil(width * scale))), ph = max(2, Int(ceil(height * scale)))
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { return nil }
            rep.size = NSSize(width: width, height: height)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let bg = isDark ? NSColor(srgbRed: 38.0/255.0, green: 37.0/255.0, blue: 38.0/255.0, alpha: 1.0) : NSColor.textBackgroundColor
            bg.setFill()
            NSRect(x: 0, y: 0, width: width, height: height).fill()

            let fg = isDark ? NSColor.white.withAlphaComponent(0.90) : NSColor.labelColor.withAlphaComponent(0.90)
            let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
            let attrTitle = NSAttributedString(string: title, attributes: attrs)
            let maxTextW = max(20, width - 68)
            let textSize = attrTitle.size()
            let drawW = min(maxTextW, textSize.width)
            let iconW: CGFloat = (favicon != nil || isStartPage) ? 14 : 0
            let gap: CGFloat = iconW > 0 ? 5 : 0
            let totalW = iconW + gap + drawW
            let startX = (width - totalW) / 2.0
            if let fav = favicon, !isStartPage {
                fav.draw(in: NSRect(x: startX, y: (height - 14) / 2.0, width: 14, height: 14))
            }
            attrTitle.draw(with: NSRect(x: startX + iconW + gap, y: (height - textSize.height) / 2.0, width: drawW, height: textSize.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            NSGraphicsContext.restoreGraphicsState()
            return rep.cgImage
        }
    }
}

public struct TabOverviewView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @Environment(\.colorScheme) private var colorScheme
    @State private var searchText = ""
    @State private var isHoveringNewTabCard = false
    @State private var heroPhase: HeroPhase = .enteringExpanded
    @State private var heroTab: TabItem? = nil
    @State private var heroCardRect: CGRect = .zero
    @State private var heroHeaderHeight: CGFloat = SafariMetrics.TabOverview.cardHeaderHeight
    @State private var capturedCardFrames: [UUID: CGRect] = [:]
    @State private var isExiting = false
    @State private var backdropOpacity = 1.0
    @State private var heroGeneration = 0
    @State private var heroCATrigger = 0
    @State private var heroCAFromRect: CGRect = .zero
    @State private var heroCAToRect: CGRect = .zero
    @State private var heroCAIsEntering = true

    private enum HeroPhase: Equatable { case enteringExpanded, enteringSettling, resting, exitingStart, exitingExpanded }

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
        _heroTab = State(initialValue: windowState.activeTab ?? windowState.visibleTabs.first)
    }

    private var filteredTabs: [TabItem] {
        let base = windowState.visibleTabs, trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return base }
        return base.filter { $0.displayTitle.lowercased().contains(trimmed) || $0.urlString.lowercased().contains(trimmed) || $0.displayDomain.lowercased().contains(trimmed) }
    }

    private var searchBarTopPadding: CGFloat { SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset }
    private var searchBarBottomY: CGFloat { searchBarTopPadding + SafariMetrics.TabOverview.searchFieldHeight }
    private var chromeAndSiblingsOpacity: Double { (heroPhase == .enteringExpanded || heroPhase == .exitingExpanded) ? 0.0 : 1.0 }
    private var siblingsScale: CGFloat { (heroPhase == .enteringExpanded || heroPhase == .exitingExpanded) ? 0.95 : 1.0 }
    private var showHeroOverlay: Bool { heroTab != nil && heroPhase != .resting }

    public var body: some View {
        GeometryReader { rootGeo in
            let viewportSize = rootGeo.size, showsNewTabCard = searchText.isEmpty
            let metrics = TabOverviewGridMetrics.compute(viewportSize: viewportSize, totalItems: filteredTabs.count + (showsNewTabCard ? 1 : 0), searchBarBottomY: searchBarBottomY)
            let columns = Array(repeating: GridItem(.fixed(metrics.cardWidth), spacing: metrics.colSpacing), count: metrics.columns)

            ZStack(alignment: .topLeading) {
                TabOverviewFrostedStartPageBackdrop(appState: appState)
                    .ignoresSafeArea()
                    .opacity(backdropOpacity)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissWithHero(metrics: metrics, viewportSize: viewportSize) }

                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        CapsuleSearchField("搜索标签页", text: $searchText, height: SafariMetrics.TabOverview.searchFieldHeight, fontSize: 12.5, iconSize: 11.5, useGlass: true, glassTint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil, showsFocusRing: true)
                            .frame(width: SafariMetrics.TabOverview.searchFieldWidth)
                    }
                    .padding(.top, searchBarTopPadding)
                    .padding(.trailing, SafariMetrics.TabOverview.searchFieldRightInset)
                    .padding(.bottom, metrics.searchBarBottomPadding)
                    .opacity(chromeAndSiblingsOpacity)
                    .offset(y: chromeAndSiblingsOpacity > 0.5 ? 0 : -6)

                    if filteredTabs.isEmpty && !searchText.isEmpty {
                        VStack(spacing: 8) {
                            Spacer(minLength: 0)
                            Image(systemName: SafariSymbols.search).font(.system(size: 28, weight: .light)).foregroundStyle(Color.secondary.opacity(0.65))
                            Text("没有匹配的标签页").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.primary.opacity(0.78))
                            Text("尝试使用其他关键词搜索当前窗口的标签页").font(.system(size: 12.5)).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 48).contentShape(Rectangle())
                        .onTapGesture { dismissWithHero(metrics: metrics, viewportSize: viewportSize) }
                        .opacity(chromeAndSiblingsOpacity)
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: metrics.rowSpacing) {
                                ForEach(filteredTabs) { tab in
                                    let hidden = showHeroOverlay && heroTab?.id == tab.id
                                    TabOverviewCard(
                                        appState: appState, windowState: windowState, tab: tab,
                                        cardWidth: metrics.cardWidth, cardHeight: metrics.cardHeight, headerHeight: metrics.headerHeight,
                                        onSelect: { selectTabWithHero(tab, metrics: metrics, viewportSize: viewportSize) },
                                        onClose: { withAnimation(SafariAnimation.tabSwitch) { appState.closeTab(tab.id, in: windowState) } }
                                    )
                                    .onMiddleClick { withAnimation(SafariAnimation.tabSwitch) { appState.closeTab(tab.id, in: windowState) } }
                                    .background { GeometryReader { cg in Color.clear.preference(key: TabOverviewCardFramesKey.self, value: [tab.id: cg.frame(in: .named("TabOverviewRoot"))]) } }
                                    .opacity(hidden ? 0.0 : chromeAndSiblingsOpacity)
                                    .scaleEffect(hidden ? 1.0 : siblingsScale)
                                }
                                if showsNewTabCard { newTabCard(metrics: metrics) }
                            }
                            .padding(.top, metrics.scrollTopPadding)
                            .padding(.horizontal, max(16, metrics.gridStartX))
                            .padding(.bottom, 40)
                        }
                        .clipped()
                    }
                }

                if showHeroOverlay, let activeHeroTab = heroTab {
                    let expR = heroCAFromRect.width > 1 ? heroCAFromRect : expandedViewportRect(for: activeHeroTab, in: viewportSize)
                    let cardR = heroCAToRect.width > 1 ? heroCAToRect : deterministicCardRect(for: activeHeroTab, metrics: metrics)
                    TabOverviewHeroCAOverlay(
                        image: activeHeroTab.isStartPage ? nil : appState.thumbnail(for: activeHeroTab.id),
                        title: activeHeroTab.displayTitle,
                        favicon: appState.favicon(for: activeHeroTab.urlString),
                        isStartPage: activeHeroTab.isStartPage,
                        isDark: colorScheme == .dark,
                        fromRect: heroCATrigger > 0 ? heroCAFromRect : expR,
                        toRect: heroCATrigger > 0 ? heroCAToRect : cardR,
                        headerHeight: heroHeaderHeight,
                        isEntering: heroCAIsEntering,
                        duration: heroCAIsEntering ? 0.22 : 0.21,
                        triggerId: heroCATrigger
                    )
                    .frame(width: viewportSize.width, height: viewportSize.height)
                    .allowsHitTesting(false)
                    .zIndex(20)
                }
            }
            .coordinateSpace(name: "TabOverviewRoot")
            .onPreferenceChange(TabOverviewCardFramesKey.self) { capturedCardFrames.merge($0) { _, new in new } }
            .onAppear { startHeroEnter(metrics: metrics, viewportSize: viewportSize) }
            .onChange(of: windowState.tabOverviewDismissRequestID) { _, newId in
                if newId != nil { dismissWithHero(metrics: metrics, viewportSize: viewportSize) }
            }
            .onExitCommand { dismissWithHero(metrics: metrics, viewportSize: viewportSize) }
        }
    }

    private func newTabCard(metrics: TabOverviewGridMetrics) -> some View {
        let plusSize = min(56, max(34, metrics.cardHeight * 0.22))
        let shape = RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
        return Button {
            guard !isExiting else { return }
            isExiting = true
            heroGeneration += 1
            let gen = heroGeneration
            withAnimation(.easeOut(duration: 0.16)) { heroTab = nil; heroPhase = .exitingExpanded; backdropOpacity = 0.0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                guard heroGeneration == gen else { return }
                _ = appState.createTab(in: windowState, select: true)
                windowState.revealViewportForTabOverview = false
                windowState.isTabOverviewVisible = false
                windowState.isAddressBarFocused = true
            }
        } label: {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(colorScheme == .dark ? Color.white.opacity(isHoveringNewTabCard ? 0.16 : 0.11) : Color.black.opacity(isHoveringNewTabCard ? 0.16 : 0.10))
                Image(systemName: "plus")
                    .font(.system(size: plusSize, weight: .light))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(isHoveringNewTabCard ? 0.78 : 0.62) : Color.black.opacity(isHoveringNewTabCard ? 0.68 : 0.52))
            }
            .frame(width: metrics.cardWidth, height: metrics.cardHeight)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help("新建标签页")
        .opacity(chromeAndSiblingsOpacity)
        .scaleEffect(siblingsScale)
        .onHover { guard isHoveringNewTabCard != $0 else { return }; let h = $0; withAnimation(SafariAnimation.hover) { isHoveringNewTabCard = h } }
    }

    private func deterministicCardRect(for tab: TabItem, metrics: TabOverviewGridMetrics) -> CGRect {
        metrics.cardRect(at: filteredTabs.firstIndex(where: { $0.id == tab.id }) ?? 0)
    }

    private func expandedViewportRect(for tab: TabItem, in viewportSize: CGSize) -> CGRect {
        if tab.isStartPage { return CGRect(origin: .zero, size: viewportSize) }
        let s = appState.settingsStore.settings, showSep = s.tabBarLayout == .separate && (s.alwaysShowTabBar || windowState.visibleTabs.count > 1)
        let topY = SafariMetrics.Toolbar.height + (showSep ? SafariMetrics.TabBar.separateTotalHeight : 0) + (windowState.isFindBarVisible ? SafariMetrics.Overlays.findBarHeight : 0)
        let leadX: CGFloat = windowState.isSidebarVisible ? 8 : 0
        return CGRect(x: leadX, y: topY, width: max(1, viewportSize.width - leadX), height: max(1, viewportSize.height - topY))
    }

    private func startHeroEnter(metrics: TabOverviewGridMetrics, viewportSize: CGSize) {
        isExiting = false
        heroGeneration += 1
        let gen = heroGeneration
        backdropOpacity = 1.0
        windowState.revealViewportForTabOverview = false
        let entryTab = windowState.activeTab ?? filteredTabs.first
        heroTab = entryTab
        heroHeaderHeight = metrics.headerHeight
        if let entryTab {
            let cardR = deterministicCardRect(for: entryTab, metrics: metrics)
            let expR = expandedViewportRect(for: entryTab, in: viewportSize)
            heroCardRect = cardR
            heroCAFromRect = expR
            heroCAToRect = cardR
            heroCAIsEntering = true
            heroCATrigger += 1
        }
        heroPhase = .enteringExpanded
        DispatchQueue.main.async {
            guard !isExiting, heroGeneration == gen else { return }
            withAnimation(.timingCurve(0.22, 0.90, 0.30, 1.0, duration: 0.22)) {
                heroPhase = .enteringSettling
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.23) {
                guard !isExiting, heroGeneration == gen, heroPhase == .enteringSettling else { return }
                heroPhase = .resting
            }
        }
    }

    /// Video-Fullscreen-grade 200Hz CoreAnimation zero-flash exit handoff:
    /// 1. Select target tab (`dismissTabOverview: false`) and set `revealViewportForTabOverview = true`
    ///    so Chromium composites underneath while the 200Hz GPU CALayer expands smoothly to `expandedRect`.
    /// 2. At `t = 220ms`, perform an instant 0ms direct swap with ZERO dark/white flash!
    private func runHeroExit(tab: TabItem, metrics: TabOverviewGridMetrics, viewportSize: CGSize) {
        heroGeneration += 1
        let gen = heroGeneration
        heroTab = tab
        let cardR = capturedCardFrames[tab.id] ?? deterministicCardRect(for: tab, metrics: metrics)
        let expR = expandedViewportRect(for: tab, in: viewportSize)
        heroCardRect = cardR
        heroHeaderHeight = metrics.headerHeight
        heroCAFromRect = cardR
        heroCAToRect = expR
        heroCAIsEntering = false
        heroCATrigger += 1
        heroPhase = .exitingStart
        if !tab.isStartPage {
            windowState.revealViewportForTabOverview = true
        }
        DispatchQueue.main.async {
            guard heroGeneration == gen else { return }
            withAnimation(.timingCurve(0.22, 0.90, 0.30, 1.0, duration: 0.21)) {
                heroPhase = .exitingExpanded
                backdropOpacity = 0.0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                guard heroGeneration == gen else { return }
                var tx = Transaction(); tx.disablesAnimations = true
                withTransaction(tx) {
                    windowState.isTabOverviewVisible = false
                    windowState.tabOverviewDismissRequestID = nil
                }
                DispatchQueue.main.async {
                    if !windowState.isTabOverviewVisible { windowState.revealViewportForTabOverview = false }
                }
            }
        }
    }

    private func selectTabWithHero(_ tab: TabItem, metrics: TabOverviewGridMetrics, viewportSize: CGSize) {
        guard !isExiting else { return }
        isExiting = true
        appState.selectTab(tab.id, in: windowState, dismissTabOverview: false)
        runHeroExit(tab: tab, metrics: metrics, viewportSize: viewportSize)
    }

    private func dismissWithHero(metrics: TabOverviewGridMetrics, viewportSize: CGSize) {
        guard !isExiting else { return }
        isExiting = true
        if let active = windowState.activeTab ?? filteredTabs.first {
            runHeroExit(tab: active, metrics: metrics, viewportSize: viewportSize)
        } else {
            withAnimation(.easeOut(duration: 0.16)) { heroPhase = .exitingExpanded; backdropOpacity = 0.0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                windowState.isTabOverviewVisible = false
                windowState.revealViewportForTabOverview = false
                windowState.tabOverviewDismissRequestID = nil
            }
        }
    }
}

private struct TabOverviewCardFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { _, new in new } }
}

/// Pre-rasterized frosted Start Page backdrop: `.drawingGroup(opaque: true)` is placed AFTER `.blur`
/// so CoreAnimation caches a single static GPU texture and NEVER re-blurs at 200Hz during animations!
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
        .drawingGroup(opaque: true)
        .blur(radius: 44, opaque: true)
        .overlay { Rectangle().fill(colorScheme == .dark ? Color.black.opacity(0.32) : Color.white.opacity(0.28)).allowsHitTesting(false) }
        .clipped()
        .drawingGroup()
    }
}

private struct TabOverviewCard: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem, cardWidth: CGFloat, cardHeight: CGFloat, headerHeight: CGFloat, onSelect: () -> Void, onClose: () -> Void
    @State private var isHovering = false
    @State private var isHoveringClose = false

    private var headerBg: Color {
        colorScheme == .dark ? Color(red: 38.0/255.0, green: 37.0/255.0, blue: 38.0/255.0) : Color(nsColor: .textBackgroundColor)
    }

    var body: some View {
        let activeWin = controlActiveState != .inactive
        let shape = RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
        VStack(spacing: 0) {
            ZStack {
                TabOverviewCardHeaderLabel(appState: appState, tab: tab, fontSize: 12.5, activeWin: activeWin, colorScheme: colorScheme)
                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(activeWin ? Color.primary.opacity(isHoveringClose ? 0.92 : (isHovering ? 0.68 : 0.45)) : Color.primary.opacity(0.30))
                            .frame(width: SafariMetrics.TabOverview.closeButtonSize, height: SafariMetrics.TabOverview.closeButtonSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 4)
                    .onHover { if isHoveringClose != $0 { isHoveringClose = $0 } }
                    Spacer()
                }
            }
            .frame(height: headerHeight)
            .background(headerBg)

            TabOverviewCardPreviewBody(appState: appState, tab: tab, fixedSize: CGSize(width: cardWidth, height: max(1, cardHeight - headerHeight)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(shape)
        .overlay {
            if isHovering {
                shape.strokeBorder(SafariColors.controlAccent.opacity(0.60), lineWidth: 1.5)
            } else {
                shape.strokeBorder(SafariColors.capsuleBorder.opacity(0.45), lineWidth: 0.5)
            }
        }
        .shadow(color: .black.opacity(isHovering ? 0.18 : 0.08), radius: isHovering ? 12 : 5, x: 0, y: isHovering ? 4 : 2)
        .contentShape(shape)
        .onHover { h in guard isHovering != h else { return }; withAnimation(SafariAnimation.hover) { isHovering = h }; if !h { isHoveringClose = false } }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("复制标签页") { appState.duplicateTab(tab.id, in: windowState) }
            Divider()
            Button("关闭标签页") { onClose() }
            Button("关闭其他标签页") { appState.closeOtherTabs(except: tab.id, in: windowState) }.disabled(windowState.visibleTabs.count <= 1)
        }
    }
}

private struct TabOverviewCardPreviewBody: View {
    @ObservedObject var appState: AppState
    let tab: TabItem, fixedSize: CGSize
    var body: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)
            if tab.isStartPage {
                TabOverviewStartPageMiniPreview(appState: appState)
            } else if let thumb = appState.thumbnail(for: tab.id) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: max(1, fixedSize.width), height: max(1, fixedSize.height), alignment: .topLeading)
                    .clipped()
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
            Text(tab.displayTitle).font(.system(size: fontSize, weight: .semibold)).foregroundStyle(Color.primary.opacity(activeWin ? 0.90 : 0.52)).lineLimit(1)
        }.padding(.horizontal, 28)
    }
}
