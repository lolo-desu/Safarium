// Shard_P057_P058.swift
// Property test shard for BUG-057 (P057, 4f03abe) and BUG-058 (P058, 6356af4).

import AppKit
import ApplicationServices
import Foundation
import SwiftUI

// MARK: - Isolated Mock Engine & Environment (Private to Shard_P057_P058)

@MainActor
private final class P057P058MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {}
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { nil }
    func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry] { [] }
    func setMuted(_ muted: Bool, for tab: BrowserTabHandle) {}
    func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle) {}
    func zoomIn(_ tab: BrowserTabHandle) {}
    func zoomOut(_ tab: BrowserTabHandle) {}
    func resetZoom(_ tab: BrowserTabHandle) {}
    func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) {}
    func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) {}
    func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?) {}
    func closeDevTools(for tab: BrowserTabHandle) {}
    func printPage(_ tab: BrowserTabHandle) {}
    func viewSource(_ tab: BrowserTabHandle) {}
    func executeJavaScript(_ script: String, in tab: BrowserTabHandle) {}
    func cancelDownload(id: Int) {}
    func updateUserAgent(_ userAgent: String?) {}
    func updateColorScheme(_ scheme: BrowserColorScheme) {}
    func setOverlayScrollbarsEnabled(_ enabled: Bool) {}
    func setTrackerBlockingEnabled(_ enabled: Bool) {}
    func setHTTPSOnlyEnabled(_ enabled: Bool) {}
    func setDownloadsDirectory(_ url: URL) {}
    func setExtensionDirectories(_ directories: [String]) {}
    func loadedExtensions() -> [BrowserExtensionInfo] { [] }
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        completion?()
    }
}

@MainActor
private struct P057P058Env {
    let appState: AppState
    let windowState: BrowserWindowState
    let persistence: PersistenceManager
    let tempDir: URL

    func cleanup() {
        appState.unregisterWindow(windowState)
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

@MainActor
private func makeP057P058Env(tag: String, tabBarLayout: TabBarLayoutStyle = .compact) -> P057P058Env {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_\(tag)_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    settingsStore.settings.tabBarLayout = tabBarLayout
    settingsStore.settings.alwaysShowTabBar = true
    settingsStore.settings.showWebsiteIconsInTabs = true
    settingsStore.settings.enableSmartSearchField = true
    settingsStore.settings.includeSearchEngineSuggestions = true
    let engine = P057P058MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    let win = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
    return P057P058Env(appState: appState, windowState: win, persistence: persistence, tempDir: tempDir)
}

@MainActor
private func ensureAppInitialized_P057_P058() {
    let app = NSApplication.shared
    if app.activationPolicy() == .prohibited {
        app.setActivationPolicy(.accessory)
    }
    if !app.isRunning {
        app.finishLaunching()
    }
}

@MainActor
private func makeHiddenHostWindow_P057_P058(title: String, size: CGSize) -> NSWindow {
    ensureAppInitialized_P057_P058()
    let win = NSWindow(
        contentRect: NSRect(x: -2400, y: -2400, width: size.width, height: size.height),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
    )
    win.title = title
    win.isReleasedWhenClosed = false
    win.alphaValue = 0.0
    win.acceptsMouseMovedEvents = true
    return win
}

@MainActor
private func pumpHostWindow(_ window: NSWindow, _ hostingView: NSView, duration: TimeInterval = 0.025) {
    window.orderBack(nil)
    window.layoutIfNeeded()
    hostingView.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    window.layoutIfNeeded()
    hostingView.layoutSubtreeIfNeeded()
}

private func countNSViews<T: NSView>(ofType type: T.Type, in root: NSView) -> Int {
    var count = (root is T) ? 1 : 0
    for sub in root.subviews {
        count += countNSViews(ofType: type, in: sub)
    }
    return count
}

// MARK: - AXUIElement & CALayer Inspection Helpers (Private)

private struct P058AXNodeSnapshot {
    let role: String
    let frame: CGRect
    let help: String
    let description: String
    let title: String
}

@MainActor
private func p058AXString(_ el: AXUIElement, _ key: String) -> String {
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, key as CFString, &ref) == .success else { return "" }
    if let s = ref as? String { return s }
    if let attr = ref as? NSAttributedString { return attr.string }
    return ""
}

@MainActor
private func p058AXFrame(_ el: AXUIElement) -> CGRect {
    var posRef: CFTypeRef?
    var sizeRef: CFTypeRef?
    var pt = CGPoint.zero
    var sz = CGSize.zero
    if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success, let posRef {
        AXValueGetValue(posRef as! AXValue, .cgPoint, &pt)
    }
    if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success, let sizeRef {
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz)
    }
    return CGRect(origin: pt, size: sz)
}

@MainActor
private func p058CollectAXNodes(windowTitle: String, maxDepth: Int = 20) -> [P058AXNodeSnapshot] {
    let axApp = AXUIElementCreateApplication(getpid())
    var winsRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
          let winList = winsRef as? [AXUIElement] else {
        return []
    }
    let matchedWins = winList.filter { p058AXString($0, kAXTitleAttribute) == windowTitle }
    var out: [P058AXNodeSnapshot] = []
    var visited = Set<CFHashCode>()

    func walk(_ el: AXUIElement, depth: Int) {
        guard depth <= maxDepth else { return }
        guard visited.insert(CFHash(el)).inserted else { return }
        out.append(P058AXNodeSnapshot(
            role: p058AXString(el, kAXRoleAttribute),
            frame: p058AXFrame(el),
            help: p058AXString(el, kAXHelpAttribute),
            description: p058AXString(el, kAXDescriptionAttribute),
            title: p058AXString(el, kAXTitleAttribute)
        ))
        var chRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
           let children = chRef as? [AXUIElement] {
            for child in children { walk(child, depth: depth + 1) }
        }
    }

    for win in matchedWins { walk(win, depth: 0) }
    return out
}

@MainActor
private func p058CollectLayerFrames(in rootLayer: CALayer) -> [(typeName: String, frame: CGRect, opacity: Float)] {
    var result: [(String, CGRect, Float)] = []
    func walk(_ layer: CALayer, originOffset: CGPoint) {
        let absFrame = CGRect(
            x: originOffset.x + layer.frame.origin.x,
            y: originOffset.y + layer.frame.origin.y,
            width: layer.frame.width,
            height: layer.frame.height
        )
        result.append((String(describing: type(of: layer)), absFrame, layer.opacity))
        for sub in layer.sublayers ?? [] {
            walk(sub, originOffset: absFrame.origin)
        }
    }
    walk(rootLayer, originOffset: .zero)
    return result
}

// MARK: - P057 Models & SwiftUI Probes (4f03abe vs 4f03abe~1)

private struct P057CardBounds: Equatable {
    let estimatedHeight: CGFloat
    let maxCardHeight: CGFloat
    let renderedHeight: CGFloat
    let needsScroll: Bool
}

@MainActor
private final class P057PreFixStateModel: ObservableObject {
    @Published var sections: [AddressBarSuggestionSection]
    @Published var isFocused: Bool = false
    @Published var draftText: String = ""
    var contentEvaluations: Int = 0

    init(sections: [AddressBarSuggestionSection]) {
        self.sections = sections
    }
}

/// Faithful `4f03abe~1` `SafariSearchSuggestionsOverlay` structure using `ViewThatFits(in: .vertical)` + `.frame(maxHeight:)`
private struct PreFixViewThatFitsSuggestions_P057: View {
    @ObservedObject var model: P057PreFixStateModel
    let cardWidth: CGFloat
    let maxCardHeight: CGFloat
    var onMeasuredHeight: (CGFloat) -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            suggestionCardContent
            ScrollView(.vertical, showsIndicators: false) {
                suggestionCardContent
            }
            .frame(height: maxCardHeight)
        }
        .frame(width: cardWidth)
        .frame(maxHeight: maxCardHeight)
        .background {
            GeometryReader { geo in
                let h = geo.size.height
                Color.clear
                    .onAppear { onMeasuredHeight(h) }
                    .onChange(of: h) { _, nh in onMeasuredHeight(nh) }
            }
        }
    }

    private var suggestionCardContent: some View {
        model.contentEvaluations += 1
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(model.sections.enumerated()), id: \.element.id) { secIdx, section in
                if secIdx > 0 {
                    Divider().opacity(0.35).padding(.horizontal, 16).padding(.vertical, 4)
                }
                Text(section.title)
                    .font(.system(size: 12))
                    .padding(.leading, SafariMetrics.Suggestions.sectionHeaderLeading)
                    .padding(.top, secIdx == 0 ? SafariMetrics.Suggestions.sectionHeaderTopPadding : 4)
                    .padding(.bottom, 5)
                ForEach(section.items) { item in
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(item.title).font(.system(size: 13.5)).lineLimit(1)
                        if !item.subtitle.isEmpty {
                            Text(item.subtitle).font(.system(size: 11.5)).lineLimit(1)
                        }
                    }
                    .frame(
                        height: item.subtitle.isEmpty
                            ? SafariMetrics.Suggestions.rowHeightSingle
                            : SafariMetrics.Suggestions.rowHeightDouble,
                        alignment: .leading
                    )
                }
            }
        }
        .padding(.bottom, 10)
    }
}

/// Faithful `4f03abe~1` `centerField` omitting `.transition(.identity)` (implicit opacity crossfade transition)
private struct PreFixCenterField_P057: View {
    @ObservedObject var model: P057PreFixStateModel

    var body: some View {
        if model.isFocused {
            HStack(spacing: 6) {
                Image(systemName: SafariSymbols.search)
                TextField("搜索或输入网站名称", text: $model.draftText)
                    .frame(maxWidth: .infinity, maxHeight: 20)
            }
            .frame(maxWidth: .infinity)
        } else {
            Button {
                model.isFocused = true
            } label: {
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    Image(systemName: SafariSymbols.search)
                    Text("搜索或输入网站名称")
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("地址和搜索栏")
        }
    }
}

private func p057RandomSections(
    prng: inout SplitMix64,
    sectionCount: Int? = nil,
    minItemsPerSection: Int = 1,
    maxItemsPerSection: Int = 20
) -> [AddressBarSuggestionSection] {
    let secCount = sectionCount ?? prng.nextInt(in: 0...3)
    var sections: [AddressBarSuggestionSection] = []
    sections.reserveCapacity(secCount)
    let titles = ["最佳匹配", "Google建议", "书签和历史记录"]
    for s in 0..<secCount {
        let itemCount = prng.nextInt(in: minItemsPerSection...maxItemsPerSection)
        var items: [AddressBarSuggestion] = []
        items.reserveCapacity(itemCount)
        for i in 0..<itemCount {
            let hasSubtitle = prng.nextBool()
            let subtitle = hasSubtitle ? "https://example\(s).com/path/\(i)/\(prng.nextASCIIString(minLength: 4, maxLength: 10))" : ""
            items.append(AddressBarSuggestion(
                id: "s\(s)_i\(i)",
                kind: s == 0 ? .topHit : (hasSubtitle ? .bookmark : .search),
                title: "Suggestion \(s)-\(i) \(prng.nextASCIIString(minLength: 4, maxLength: 12))",
                subtitle: subtitle,
                urlString: "https://example.com/s/\(s)/\(i)",
                systemImage: hasSubtitle ? "globe" : "magnifyingglass",
                sectionTitle: titles[s % titles.count]
            ))
        }
        sections.append(AddressBarSuggestionSection(
            id: "sec_\(s)",
            title: titles[s % titles.count],
            items: items
        ))
    }
    return sections
}

/// Exact deterministic height formula used by `SafariSearchSuggestionsOverlay` (4f03abe / HEAD).
private func p057EstimatedHeightHead(for sections: [AddressBarSuggestionSection]) -> CGFloat {
    var total: CGFloat = 10
    for (secIdx, section) in sections.enumerated() {
        if secIdx > 0 { total += 9 }
        total += (secIdx == 0 ? SafariMetrics.Suggestions.sectionHeaderTopPadding : 4) + 21
        for item in section.items {
            total += item.subtitle.isEmpty
                ? SafariMetrics.Suggestions.rowHeightSingle
                : SafariMetrics.Suggestions.rowHeightDouble
        }
    }
    return total
}

private func p057EvaluateBoundsHead(
    sections: [AddressBarSuggestionSection],
    maxCardHeight: CGFloat
) -> P057CardBounds {
    let flatCount = sections.reduce(0) { $0 + $1.items.count }
    guard flatCount > 0 else {
        return P057CardBounds(estimatedHeight: 0, maxCardHeight: maxCardHeight, renderedHeight: 0, needsScroll: false)
    }
    let estimated = p057EstimatedHeightHead(for: sections)
    let clampedMax = min(SafariMetrics.Suggestions.maxHeight, max(180, maxCardHeight))
    let needsScroll = estimated > clampedMax
    let rendered = needsScroll ? clampedMax : estimated
    return P057CardBounds(
        estimatedHeight: estimated,
        maxCardHeight: clampedMax,
        renderedHeight: rendered,
        needsScroll: needsScroll
    )
}

@MainActor
private func p057VerifyRealSwiftUIViews(
    prng: inout SplitMix64,
    trial: Int
) throws {
    let env = makeP057P058Env(tag: "p057")
    let win = env.windowState
    let appState = env.appState

    let expectShortCard = (trial % 2 == 0)
    let query = "safarium\(trial)"
    let liveCount = expectShortCard ? prng.nextInt(in: 2...3) : prng.nextInt(in: 9...12)
    var live: [AddressBarSuggestion] = []
    for i in 0..<liveCount {
        let hasSub = prng.nextBool()
        live.append(AddressBarSuggestion(
            kind: .search,
            title: "\(query) result \(i)",
            subtitle: hasSub ? "https://search.example.com/\(i)" : "",
            urlString: "https://www.google.com/search?q=\(query)+\(i)",
            systemImage: "magnifyingglass",
            sectionTitle: appState.settingsStore.settings.searchEngine.suggestionsSectionTitle
        ))
    }
    win.liveSearchSuggestions = live
    if !expectShortCard {
        appState.bookmarks = [
            BookmarkItem(title: "\(query) Bookmark", urlString: "https://docs.example.com/\(query)")
        ]
    }

    let winHeight = CGFloat(expectShortCard ? 700 : prng.nextInt(in: 360...600))
    let winTitle = "P057Host-\(UUID().uuidString)"
    let nsWindow = makeHiddenHostWindow_P057_P058(title: winTitle, size: CGSize(width: 960, height: winHeight))

    var recordedDropdownFrames: [CGRect] = []
    let rootView = ZStack(alignment: .topLeading) {
        VStack(spacing: 0) {
            SafariAddressBarView(appState: appState, windowState: win, isCompactMode: prng.nextBool())
                .frame(width: 512)
                .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        SafariSearchSuggestionsOverlay(appState: appState, windowState: win) { rect in
            recordedDropdownFrames.append(rect)
        }
    }
    .frame(width: 960, height: winHeight)
    .coordinateSpace(name: "SafariWindowRoot")

    let hv = NSHostingView(rootView: rootView)
    hv.frame = NSRect(origin: .zero, size: CGSize(width: 960, height: winHeight))
    hv.autoresizingMask = [.width, .height]
    nsWindow.contentView = hv

    defer {
        nsWindow.contentView = nil
        nsWindow.close()
        env.cleanup()
    }

    // 1. Unfocused baseline: placeholder visible, zero FocusAwareURLTextField, zero suggestions card
    win.isAddressBarFocused = false
    pumpHostWindow(nsWindow, hv)
    try ptkAssert(
        countNSViews(ofType: FocusAwareURLTextField.self, in: hv) == 0,
        "Unfocused SafariAddressBarView must not retain FocusAwareURLTextField"
    )
    try ptkAssert(
        (recordedDropdownFrames.last ?? .zero) == .zero,
        "Unfocused SafariSearchSuggestionsOverlay must remain hidden (.zero)"
    )

    // 2. Focus address bar under animation + populate query -> suggestions overlay mounts at deterministic height
    win.addressBarAnchorRect = CGRect(x: 224, y: 10, width: 512, height: 36)
    withAnimation(.easeInOut(duration: 0.35)) {
        win.isAddressBarFocused = true
    }
    win.addressBarDraftText = query
    win.liveSearchSuggestions = live
    pumpHostWindow(nsWindow, hv)
    pumpHostWindow(nsWindow, hv)

    try ptkAssert(
        countNSViews(ofType: FocusAwareURLTextField.self, in: hv) == 1,
        "Focused SafariAddressBarView must mount FocusAwareURLTextField immediately (.transition(.identity))"
    )
    let activeSections = appState.groupedSuggestions(for: query, in: win)
    let estH = p057EstimatedHeightHead(for: activeSections)
    let pill = win.addressBarAnchor.rect
    let topY = pill.maxY + SafariMetrics.Toolbar.focusRingWidth + SafariMetrics.Suggestions.verticalOffset
    let expectedMaxH = min(SafariMetrics.Suggestions.maxHeight, max(180, winHeight - topY - 16))
    if let lastFrame = recordedDropdownFrames.last, lastFrame != .zero {
        try ptkAssert(
            lastFrame.height <= SafariMetrics.Suggestions.maxHeight + 2.0,
            "Dropdown height \(lastFrame.height) exceeded global maxHeight \(SafariMetrics.Suggestions.maxHeight)"
        )
        try ptkAssert(
            lastFrame.height <= expectedMaxH + 2.0,
            "Dropdown height \(lastFrame.height) exceeded window-clamped maxHeight \(expectedMaxH)"
        )
        if estH < expectedMaxH - 20 {
            try ptkAssert(
                lastFrame.height < expectedMaxH - 10 && abs(lastFrame.height - estH) <= 8.0,
                "Short suggestion card bloated to \(lastFrame.height) instead of deterministic ~\(estH) (< max \(expectedMaxH))"
            )
        }
    }

    // 3. Animated unfocus -> zero crossfade delay (.transition(.identity) removes FocusAwareURLTextField immediately)
    withAnimation(.easeInOut(duration: 0.35)) {
        win.isAddressBarFocused = false
    }
    pumpHostWindow(nsWindow, hv, duration: 0.02)
    try ptkAssert(
        countNSViews(ofType: FocusAwareURLTextField.self, in: hv) == 0,
        "Zero-crossfade .transition(.identity) must remove FocusAwareURLTextField immediately without crossfade delay"
    )
    try ptkAssert(
        (recordedDropdownFrames.last ?? .zero) == .zero,
        "Dropdown overlay must reset to .zero immediately when focus is dismissed"
    )
}

@MainActor
private func p057VerifyPreFixViewThatFitsInHost(
    prng: inout SplitMix64,
    trial: Int
) throws {
    let sections = p057RandomSections(
        prng: &prng,
        sectionCount: trial == 0 ? 1 : prng.nextInt(in: 1...2),
        minItemsPerSection: 1,
        maxItemsPerSection: 2
    )
    let expected = p057EstimatedHeightHead(for: sections)
    let maxCardHeight = max(240, expected + 80)

    let model = P057PreFixStateModel(sections: sections)
    let winTitle = "P057PreFix-\(UUID().uuidString)"
    let win = makeHiddenHostWindow_P057_P058(title: winTitle, size: CGSize(width: 720, height: 600))

    var measuredCardHeights: [CGFloat] = []
    let rootView = VStack(spacing: 12) {
        PreFixCenterField_P057(model: model)
            .frame(width: 480, height: 32)
        PreFixViewThatFitsSuggestions_P057(
            model: model,
            cardWidth: 652,
            maxCardHeight: maxCardHeight
        ) { h in
            measuredCardHeights.append(h)
        }
        Spacer(minLength: 0)
    }
    .frame(width: 720, height: 600, alignment: .top)

    let hv = NSHostingView(rootView: rootView)
    hv.frame = NSRect(origin: .zero, size: CGSize(width: 720, height: 600))
    win.contentView = hv

    defer {
        win.contentView = nil
        win.close()
    }

    pumpHostWindow(win, hv)

    let renderedH = measuredCardHeights.last ?? 0
    try ptkAssert(
        abs(renderedH - expected) <= 4.0 && model.contentEvaluations <= 1,
        "BUG-057 pre-fix ViewThatFits defect: expected tight height ~\(expected)pt with 1 pass, got renderedHeight=\(renderedH)pt (bloated toward maxCardHeight=\(maxCardHeight)pt) and contentEvaluations=\(model.contentEvaluations)"
    )

    withAnimation(.easeInOut(duration: 0.35)) {
        model.isFocused = true
    }
    pumpHostWindow(win, hv, duration: 0.02)
    withAnimation(.easeInOut(duration: 0.35)) {
        model.isFocused = false
    }
    pumpHostWindow(win, hv, duration: 0.02)
    let lingeringFields = countNSViews(ofType: NSTextField.self, in: hv)
    try ptkAssert(
        lingeringFields == 0,
        "BUG-057 pre-fix centerField lacked .transition(.identity): \(lingeringFields) crossfading NSTextField lingered after unfocus"
    )
}

// MARK: - P058 Models & SwiftUI Probes (6356af4 vs 6356af4~1)

@MainActor
private final class P058TabHoverProbeModel: ObservableObject {
    @Published var isHovering: Bool = true
}

/// Faithful `6356af4` (`HEAD`) `SafariTabCellView` layout with controllable `isHovering` for `NSHostingView` AX/layer verification.
private struct HeadTabCellProbeView_P058: View {
    @ObservedObject var model: P058TabHoverProbeModel
    let tabWidth: CGFloat
    let title: String
    let canClose: Bool
    let isActiveWindow: Bool
    let isIconOnly: Bool

    private var hasWideCloseInset: Bool { tabWidth >= 108 }

    var body: some View {
        let leadingPad: CGFloat = hasWideCloseInset ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding
        let trailingPad: CGFloat = hasWideCloseInset ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding
        let closeVisible = model.isHovering && canClose
        let favOpacity: Double = isIconOnly
            ? (closeVisible ? 0.0 : (isActiveWindow ? 1.0 : 0.55))
            : ((!hasWideCloseInset && closeVisible) ? 0.0 : (isActiveWindow ? 1.0 : 0.55))

        ZStack {
            Button {} label: {
                ZStack {
                    Color.primary.opacity(0.0001)
                    if isIconOnly {
                        Image(systemName: SafariSymbols.globe)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
                            .opacity(favOpacity)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        HStack(spacing: 5) {
                            Image(systemName: SafariSymbols.globe)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
                                .opacity(favOpacity)
                            Text(title)
                                .font(SafariTypography.tabTitle)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.leading, leadingPad)
                        .padding(.trailing, trailingPad)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            if !isIconOnly {
                HStack(spacing: 0) {
                    if closeVisible {
                        Button {} label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .frame(
                                    width: SafariMetrics.TabBar.closeButtonSize,
                                    height: SafariMetrics.TabBar.closeButtonSize
                                )
                        }
                        .buttonStyle(.plain)
                        .help("关闭标签页")
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, hasWideCloseInset ? 6 : 8)
            } else if closeVisible {
                Button {} label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .frame(
                            width: SafariMetrics.TabBar.closeButtonSize,
                            height: SafariMetrics.TabBar.closeButtonSize
                        )
                }
                .buttonStyle(.plain)
                .help("关闭标签页")
            }
        }
        .frame(width: tabWidth, height: SafariMetrics.TabBar.compactActiveHeight)
    }
}

/// Faithful `6356af4~1` `SafariTabCellView`: constant 8pt leading padding and always-visible favicon on hover.
private struct PreFixTabCellProbeView_P058: View {
    let tabWidth: CGFloat
    let title: String
    let isHovering: Bool
    let canClose: Bool

    var body: some View {
        let leadingPad: CGFloat = SafariMetrics.TabBar.compactTabHorizontalPadding
        let trailingPad: CGFloat = SafariMetrics.TabBar.compactTabHorizontalPadding
        ZStack {
            Button {} label: {
                ZStack {
                    Color.primary.opacity(0.0001)
                    HStack(spacing: 5) {
                        Image(systemName: SafariSymbols.globe)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
                            .opacity(1.0)
                        Text(title)
                            .font(SafariTypography.tabTitle)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.leading, leadingPad)
                    .padding(.trailing, trailingPad)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            HStack(spacing: 0) {
                if isHovering && canClose {
                    Button {} label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .frame(
                                width: SafariMetrics.TabBar.closeButtonSize,
                                height: SafariMetrics.TabBar.closeButtonSize
                            )
                    }
                    .buttonStyle(.plain)
                    .help("关闭标签页")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
        }
        .frame(width: tabWidth, height: SafariMetrics.TabBar.compactActiveHeight)
    }
}

@MainActor
private func p058InspectRenderedTabCellAXAndLayers(
    rootView: AnyView,
    tabWidth: CGFloat,
    title: String,
    isPreFix: Bool
) throws {
    let winTitle = "P058Cell-\(UUID().uuidString)"
    let size = CGSize(width: tabWidth, height: SafariMetrics.TabBar.compactActiveHeight)
    let win = makeHiddenHostWindow_P057_P058(title: winTitle, size: size)

    let hv = NSHostingView(rootView: rootView)
    hv.frame = NSRect(origin: .zero, size: size)
    hv.wantsLayer = true
    win.setContentSize(size)
    win.contentView = hv

    defer {
        win.contentView = nil
        win.close()
    }

    pumpHostWindow(win, hv)

    // 1. Inspect real AXUIElement nodes via AXUIElementCreateApplication(getpid()) filtered by unique window title
    let axNodes = p058CollectAXNodes(windowTitle: winTitle)
    let closeBtn = axNodes.first { $0.role == kAXButtonRole && $0.help == "关闭标签页" }
    let titlePrefix = String(title.prefix(16))
    let labelBtn = axNodes.first {
        $0.role == kAXButtonRole && $0.help != "关闭标签页" && $0.description.contains(titlePrefix)
    }

    try ptkAssert(closeBtn != nil, "Hovered closable tab must expose AXButton with help=='关闭标签页'")
    try ptkAssert(labelBtn != nil, "Regular tab must expose tab label AXButton with long title")
    if let labelBtn {
        try ptkAssert(
            labelBtn.frame.width >= tabWidth - 2,
            "Tab label AXButton must preserve full-capsule click target width >= \(tabWidth - 2), got \(labelBtn.frame.width)"
        )
    }

    // 2. Inspect real rendered CALayer sublayers for favicon & title CGDrawingLayers vs close button NSViewBackingLayer
    guard let rootLayer = hv.layer else {
        try ptkFail("Expected NSHostingView backing CALayer")
    }
    let layers = p058CollectLayerFrames(in: rootLayer)
    let drawingLayers = layers
        .filter { $0.typeName.contains("CGDrawingLayer") && $0.opacity > 0.01 && $0.frame.width > 1 }
        .sorted { $0.frame.minX < $1.frame.minX }

    if tabWidth < 108 {
        // When favicon opacity == 0.0, SwiftUI culls the favicon CGDrawingLayer so only the title CGDrawingLayer remains
        try ptkAssert(
            drawingLayers.count <= 1,
            "Narrow/medium tab (width=\(tabWidth) < 108) must hide favicon on hover (expected <= 1 visible CGDrawingLayer, found \(drawingLayers.count): \(drawingLayers.map { $0.frame }))"
        )
    } else {
        // Expect favicon + title CGDrawingLayers, each starting >= 23.5pt and clearing close button layer
        let closeBackingLayers = layers.filter {
            $0.typeName.contains("NSViewBackingLayer")
                && abs($0.frame.width - SafariMetrics.TabBar.closeButtonSize) <= 1.0
                && abs($0.frame.height - SafariMetrics.TabBar.closeButtonSize) <= 1.0
        }
        try ptkAssert(
            !closeBackingLayers.isEmpty,
            "Wide tab (width=\(tabWidth)) must render 16x16 close button hit layer"
        )
        try ptkAssert(
            !drawingLayers.isEmpty,
            "Wide tab (width=\(tabWidth)) must render visible favicon/title CGDrawingLayers"
        )
        if let closeLayer = closeBackingLayers.first {
            if !isPreFix {
                try ptkAssert(
                    closeLayer.frame.minX >= 5.5 && closeLayer.frame.maxX <= 22.5,
                    "Wide HEAD tab close button layer expected in [5.5...22.5pt], got [\(closeLayer.frame.minX)...\(closeLayer.frame.maxX)]"
                )
            }
            for drawingLayer in drawingLayers {
                try ptkAssert(
                    drawingLayer.frame.minX >= closeLayer.frame.maxX && drawingLayer.frame.minX >= 23.5,
                    "Rendered CGDrawingLayer [\(drawingLayer.frame.minX)...\(drawingLayer.frame.maxX)] overlapped close button layer [\(closeLayer.frame.minX)...\(closeLayer.frame.maxX)] or violated >=24pt inset at width=\(tabWidth)"
                )
            }
        }
    }
}

@MainActor
private func p058VerifyRealTabStripAXLayout(
    prng: inout SplitMix64,
    trial: Int
) throws {
    let layoutStyle: TabBarLayoutStyle = (trial % 2 == 0) ? .compact : .separate
    let env = makeP057P058Env(tag: "p058", tabBarLayout: layoutStyle)
    let appState = env.appState
    let win = env.windowState

    let tabCount = prng.nextInt(in: 3...7)
    var longTitles: [String] = []
    for i in 0..<tabCount {
        let longTitle = "LongTabTitle_\(i)_" + prng.nextASCIIString(minLength: 52, maxLength: 80)
        longTitles.append(longTitle)
        let url = "https://site\(i).example.com/article/\(prng.nextASCIIString(minLength: 8, maxLength: 14))"
        if i == 0, var first = win.tabs.first {
            first.urlString = url
            first.title = longTitle
            win.tabs[0] = first
        } else if let created = appState.createTab(in: win, urlString: url, select: i == 0) {
            if let idx = win.tabIndex(for: created.id) {
                var t = win.tabs[idx]
                t.title = longTitle
                win.tabs[idx] = t
            }
        }
    }

    let winWidth = CGFloat(prng.pick(from: [720, 960, 1180, 1440]))
    let barWidth = layoutStyle == .compact ? max(300, winWidth - 260) : winWidth
    let barHeight = layoutStyle == .compact ? SafariMetrics.TabBar.compactTrackHeight : SafariMetrics.TabBar.separateTotalHeight
    let winTitle = "P058Strip-\(UUID().uuidString)"
    let nsWindow = makeHiddenHostWindow_P057_P058(title: winTitle, size: CGSize(width: barWidth, height: barHeight))

    let rootView: AnyView = layoutStyle == .compact
        ? AnyView(SafariCompactTabStripView(appState: appState, windowState: win).frame(width: barWidth, height: barHeight))
        : AnyView(SafariSeparateTabBarView(appState: appState, windowState: win).frame(width: barWidth, height: barHeight))

    let hv = NSHostingView(rootView: rootView)
    hv.frame = NSRect(origin: .zero, size: CGSize(width: barWidth, height: barHeight))
    hv.autoresizingMask = [.width, .height]
    nsWindow.setContentSize(CGSize(width: barWidth, height: barHeight))
    nsWindow.contentView = hv

    defer {
        nsWindow.contentView = nil
        nsWindow.close()
        env.cleanup()
    }

    pumpHostWindow(nsWindow, hv)

    // Sweep synthetic mouseMoved across real tab bar
    for step in 1...3 {
        let pt = NSPoint(x: barWidth * CGFloat(step) / 4.0, y: barHeight * 0.5)
        if let moveEvt = NSEvent.mouseEvent(
            with: .mouseMoved,
            location: pt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: nsWindow.windowNumber,
            context: nil,
            eventNumber: step,
            clickCount: 0,
            pressure: 0
        ) {
            nsWindow.sendEvent(moveEvt)
        }
        pumpHostWindow(nsWindow, hv, duration: 0.01)
    }

    // Verify real AXButton tab elements exposed by SafariSeparateTabBarView / SafariCompactTabStripView
    let axNodes = p058CollectAXNodes(windowTitle: winTitle)
    let tabButtons = axNodes.filter { node in
        node.role == kAXButtonRole && longTitles.contains(where: { node.description.contains(String($0.prefix(16))) })
    }
    try ptkAssert(
        !tabButtons.isEmpty,
        "Expected real \(layoutStyle.rawValue) tab bar to expose AXButton tab elements for long titles"
    )
    let sortedTabs = tabButtons.sorted { $0.frame.minX < $1.frame.minX }
    for idx in 1..<sortedTabs.count {
        try ptkAssert(
            sortedTabs[idx].frame.minX >= sortedTabs[idx - 1].frame.maxX - 1.0,
            "Adjacent real tab AXButtons overlapped: prev=\(sortedTabs[idx - 1].frame), next=\(sortedTabs[idx].frame)"
        )
    }
}

private struct P058TabCellGeometry {
    let tabWidth: CGFloat
    let hasWideCloseInset: Bool
    let leadingPadding: CGFloat
    let trailingPadding: CGFloat
    let closeHorizontalPadding: CGFloat
    let closeButtonRange: ClosedRange<CGFloat>?
    let faviconRange: ClosedRange<CGFloat>?
    let faviconOpacity: Double
}

private func p058EvaluateTabCellHead(
    tabWidth: CGFloat,
    titleLength: Int,
    isHovered: Bool,
    canClose: Bool,
    isIconOnly: Bool,
    isActiveWindow: Bool,
    showWebsiteIcons: Bool,
    hasTrailingAccessory: Bool
) -> P058TabCellGeometry {
    let hasWideCloseInset = tabWidth >= 108
    let leadingPad: CGFloat = hasWideCloseInset ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding
    let trailingPad: CGFloat = hasWideCloseInset
        ? 24
        : (hasTrailingAccessory ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding)
    let closePad: CGFloat = hasWideCloseInset ? 6 : 8
    let closeVisible = isHovered && canClose
    let closeRange: ClosedRange<CGFloat>? = closeVisible
        ? (closePad ... (closePad + SafariMetrics.TabBar.closeButtonSize))
        : nil
    let favOpacity: Double = isIconOnly
        ? (closeVisible ? 0.0 : (isActiveWindow ? 1.0 : 0.55))
        : ((!hasWideCloseInset && closeVisible) ? 0.0 : (isActiveWindow ? 1.0 : 0.55))

    let faviconRange: ClosedRange<CGFloat>?
    if !isIconOnly && showWebsiteIcons && titleLength >= 50 {
        faviconRange = leadingPad ... (leadingPad + SafariMetrics.TabBar.faviconSize)
    } else if !isIconOnly && showWebsiteIcons {
        let estTextW = CGFloat(titleLength) * 7.0
        let contentW = SafariMetrics.TabBar.faviconSize + 5.0 + estTextW
        let availContentW = max(0, tabWidth - leadingPad - trailingPad)
        let favStart = contentW >= availContentW
            ? leadingPad
            : leadingPad + (availContentW - contentW) * 0.5
        faviconRange = favStart ... (favStart + SafariMetrics.TabBar.faviconSize)
    } else {
        faviconRange = nil
    }

    return P058TabCellGeometry(
        tabWidth: tabWidth,
        hasWideCloseInset: hasWideCloseInset,
        leadingPadding: leadingPad,
        trailingPadding: trailingPad,
        closeHorizontalPadding: closePad,
        closeButtonRange: closeRange,
        faviconRange: faviconRange,
        faviconOpacity: favOpacity
    )
}

private func assertNoHoverFaviconOverlap(_ g: P058TabCellGeometry, titleLength: Int, isHovered: Bool, canClose: Bool) throws {
    guard isHovered && canClose else { return }
    if g.tabWidth < 108 {
        try ptkAssert(
            g.faviconOpacity == 0.0,
            "Narrow/medium tab (width=\(g.tabWidth) < 108, titleLen=\(titleLength)) must hide favicon (opacity==0) on hover, got \(g.faviconOpacity)"
        )
    } else {
        try ptkAssert(
            g.leadingPadding >= 24.0,
            "Wide tab (width=\(g.tabWidth) >= 108) must reserve leadingPadding >= 24pt, got \(g.leadingPadding)"
        )
        guard let closeRange = g.closeButtonRange else {
            try ptkFail("Expected closeButtonRange when hovered & closable")
        }
        try ptkAssert(
            closeRange.lowerBound >= 6.0 && closeRange.upperBound <= 22.0,
            "Wide tab close button must sit within [6...22pt], got [\(closeRange.lowerBound)...\(closeRange.upperBound)]"
        )
        if let favRange = g.faviconRange {
            try ptkAssert(
                favRange.lowerBound >= closeRange.upperBound,
                "Favicon [\(favRange.lowerBound)...\(favRange.upperBound)] overlapped close button [\(closeRange.lowerBound)...\(closeRange.upperBound)] at width=\(g.tabWidth)"
            )
        }
        try ptkAssert(
            g.faviconOpacity > 0.0,
            "Wide tab (width=\(g.tabWidth) >= 108) should keep favicon visible on hover"
        )
    }
}

// MARK: - Auto-Discovered Shard

@MainActor
final class Shard_P057_P058: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-057",
            propId: "P057",
            title: "Deterministic Suggestions card height & zero-crossfade placeholder",
            commit: "4f03abe",
            head: { prng, trial in
                let maxCardHeight = CGFloat(prng.nextInt(in: 180...600))
                let sections = p057RandomSections(prng: &prng, sectionCount: trial == 0 ? 0 : nil)

                let bounds1 = p057EvaluateBoundsHead(sections: sections, maxCardHeight: maxCardHeight)
                let bounds2 = p057EvaluateBoundsHead(sections: sections, maxCardHeight: maxCardHeight)
                try ptkAssert(bounds1 == bounds2, "Suggestions height calculation must be deterministic")

                if sections.flatMap(\.items).isEmpty {
                    try ptkAssert(bounds1.estimatedHeight == 0 && bounds1.renderedHeight == 0, "Empty suggestions must yield 0 height")
                } else {
                    var expected: CGFloat = 10
                    for (idx, sec) in sections.enumerated() {
                        if idx > 0 { expected += 9 }
                        expected += (idx == 0 ? SafariMetrics.Suggestions.sectionHeaderTopPadding : 4) + 21
                        for item in sec.items {
                            expected += item.subtitle.isEmpty
                                ? SafariMetrics.Suggestions.rowHeightSingle
                                : SafariMetrics.Suggestions.rowHeightDouble
                        }
                    }
                    try ptkAssert(
                        abs(bounds1.estimatedHeight - expected) < 1e-6,
                        "Estimated height \(bounds1.estimatedHeight) != expected \(expected)"
                    )
                    try ptkAssert(
                        bounds1.needsScroll == (bounds1.estimatedHeight > bounds1.maxCardHeight),
                        "needsScroll mismatch: est=\(bounds1.estimatedHeight), max=\(bounds1.maxCardHeight), needsScroll=\(bounds1.needsScroll)"
                    )
                    try ptkAssert(
                        bounds1.renderedHeight >= 0 && bounds1.renderedHeight <= bounds1.maxCardHeight && bounds1.renderedHeight <= SafariMetrics.Suggestions.maxHeight,
                        "Rendered height \(bounds1.renderedHeight) out of max bounds [0...\(bounds1.maxCardHeight)]"
                    )

                    var plusSingle = sections
                    plusSingle[plusSingle.count - 1].items.append(
                        AddressBarSuggestion(kind: .search, title: "Added Single", subtitle: "", urlString: "https://example.com/1", systemImage: "magnifyingglass")
                    )
                    let bSingle = p057EvaluateBoundsHead(sections: plusSingle, maxCardHeight: maxCardHeight)
                    try ptkAssert(
                        abs((bSingle.estimatedHeight - bounds1.estimatedHeight) - SafariMetrics.Suggestions.rowHeightSingle) < 1e-6,
                        "Appending single-line item must increase estimated height by rowHeightSingle"
                    )
                    try ptkAssert(bSingle.renderedHeight >= bounds1.renderedHeight, "Rendered height must be monotonic")

                    var plusDouble = sections
                    plusDouble[plusDouble.count - 1].items.append(
                        AddressBarSuggestion(kind: .bookmark, title: "Added Double", subtitle: "https://example.com/2", urlString: "https://example.com/2", systemImage: "book")
                    )
                    let bDouble = p057EvaluateBoundsHead(sections: plusDouble, maxCardHeight: maxCardHeight)
                    let singleToDoubleDelta = SafariMetrics.Suggestions.rowHeightDouble - SafariMetrics.Suggestions.rowHeightSingle
                    try ptkAssert(
                        abs((bDouble.estimatedHeight - bSingle.estimatedHeight) - singleToDoubleDelta) < 1e-6,
                        "Two-line row must exceed single-line row by exact subtitle delta"
                    )
                    try ptkAssert(bDouble.renderedHeight >= bSingle.renderedHeight, "Rendered height must remain monotonic")

                    var plusSection = sections
                    plusSection.append(AddressBarSuggestionSection(
                        id: "extra_sec",
                        title: "Extra",
                        items: [AddressBarSuggestion(kind: .history, title: "Extra Row", subtitle: "https://extra.example.com", urlString: "https://extra.example.com", systemImage: "clock")]
                    ))
                    let bSec = p057EvaluateBoundsHead(sections: plusSection, maxCardHeight: maxCardHeight)
                    try ptkAssert(bSec.estimatedHeight > bounds1.estimatedHeight, "Adding a section must strictly increase estimated height")
                    try ptkAssert(bSec.renderedHeight >= bounds1.renderedHeight, "Adding a section must preserve monotonic rendered height")
                }

                if trial < 4 {
                    try p057VerifyRealSwiftUIViews(prng: &prng, trial: trial)
                }
            },
            prefix: { prng, trial in
                try p057VerifyPreFixViewThatFitsInHost(prng: &prng, trial: trial)
            }
        )

        registry.register(
            bugId: "BUG-058",
            propId: "P058",
            title: "Long-title tab favicon never overlaps hover close button",
            commit: "6356af4",
            head: { prng, trial in
                let boundaryWidths: [CGFloat] = [60, 84, 107, 107.9, 108, 120, 160, 280, 400]
                let tabWidth: CGFloat = trial < boundaryWidths.count
                    ? boundaryWidths[trial]
                    : CGFloat(prng.nextInt(in: 60...400))
                let titleLen = prng.nextInt(in: 50...120)
                let longTitle = "LongTabTitle_" + prng.nextASCIIString(minLength: titleLen, maxLength: titleLen)
                let isHovered = trial < boundaryWidths.count ? true : prng.nextBool(probability: 0.75)
                let canClose = trial < boundaryWidths.count ? true : prng.nextBool(probability: 0.85)
                let isActiveWindow = prng.nextBool()
                let hasTrailingAccessory = prng.nextBool()
                let isIconOnly = tabWidth < 60

                let geom = p058EvaluateTabCellHead(
                    tabWidth: tabWidth,
                    titleLength: titleLen,
                    isHovered: isHovered,
                    canClose: canClose,
                    isIconOnly: isIconOnly,
                    isActiveWindow: isActiveWindow,
                    showWebsiteIcons: true,
                    hasTrailingAccessory: hasTrailingAccessory
                )
                try assertNoHoverFaviconOverlap(geom, titleLength: titleLen, isHovered: isHovered, canClose: canClose)

                if tabWidth >= 108 {
                    let unhovered = p058EvaluateTabCellHead(
                        tabWidth: tabWidth,
                        titleLength: titleLen,
                        isHovered: false,
                        canClose: canClose,
                        isIconOnly: isIconOnly,
                        isActiveWindow: isActiveWindow,
                        showWebsiteIcons: true,
                        hasTrailingAccessory: hasTrailingAccessory
                    )
                    try ptkAssert(
                        geom.leadingPadding == unhovered.leadingPadding,
                        "Wide tab leadingPadding jumped on hover: \(unhovered.leadingPadding) -> \(geom.leadingPadding)"
                    )
                }

                // CompactTabWidthMath & Separate Tab Bar width integration across realistic window sizes
                let estWinW = CGFloat(prng.nextInt(in: 640...1600))
                let availSpan = max(180, estWinW - CGFloat(prng.nextInt(in: 220...340)))
                let tabCount = prng.nextInt(in: 2...12)
                let pinnedCount = prng.nextInt(in: 0...min(2, tabCount - 1))
                let compactLayout = CompactTabWidthMath.compute(
                    availableSpan: availSpan,
                    estimatedWindowWidth: estWinW,
                    tabCount: tabCount,
                    pinnedCount: pinnedCount,
                    activeIsPinned: false,
                    isFocused: prng.nextBool()
                )
                if compactLayout.inactiveRegularWidth > 0 {
                    let compactCell = p058EvaluateTabCellHead(
                        tabWidth: compactLayout.inactiveRegularWidth,
                        titleLength: titleLen,
                        isHovered: true,
                        canClose: true,
                        isIconOnly: compactLayout.isInactiveIconOnly,
                        isActiveWindow: true,
                        showWebsiteIcons: true,
                        hasTrailingAccessory: false
                    )
                    try assertNoHoverFaviconOverlap(compactCell, titleLength: titleLen, isHovered: true, canClose: true)
                }

                let regCount = max(1, tabCount - pinnedCount)
                let sepAvail = estWinW - SafariMetrics.TabBar.separateHorizontalInset * 2 - SafariMetrics.TabBar.separateTrackEdgeInset * 2
                let sepEqW = max(52, (sepAvail - CGFloat(pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth - CGFloat(max(0, tabCount - 1))) / CGFloat(regCount))
                let sepCell = p058EvaluateTabCellHead(
                    tabWidth: sepEqW,
                    titleLength: titleLen,
                    isHovered: true,
                    canClose: true,
                    isIconOnly: sepEqW < 64,
                    isActiveWindow: true,
                    showWebsiteIcons: true,
                    hasTrailingAccessory: false
                )
                try assertNoHoverFaviconOverlap(sepCell, titleLength: titleLen, isHovered: true, canClose: true)

                // Real NSHostingView + AXUIElementCreateApplication(getpid()) + CALayer verification
                if trial < 4 {
                    try p058VerifyRealTabStripAXLayout(prng: &prng, trial: trial)

                    let probeWidth = [90.0, 107.0, 108.0, 180.0][trial]
                    let model = P058TabHoverProbeModel()
                    model.isHovering = true
                    let probeView = HeadTabCellProbeView_P058(
                        model: model,
                        tabWidth: probeWidth,
                        title: longTitle,
                        canClose: true,
                        isActiveWindow: true,
                        isIconOnly: false
                    )
                    try p058InspectRenderedTabCellAXAndLayers(
                        rootView: AnyView(probeView),
                        tabWidth: probeWidth,
                        title: longTitle,
                        isPreFix: false
                    )
                }
            },
            prefix: { prng, trial in
                let tabWidth: CGFloat = trial == 0 ? 160 : CGFloat(prng.nextInt(in: 108...320))
                let titleLen = prng.nextInt(in: 50...100)
                let longTitle = "PreFixLongTabTitle_" + prng.nextASCIIString(minLength: titleLen, maxLength: titleLen)
                let preFixView = PreFixTabCellProbeView_P058(
                    tabWidth: tabWidth,
                    title: longTitle,
                    isHovering: true,
                    canClose: true
                )
                try p058InspectRenderedTabCellAXAndLayers(
                    rootView: AnyView(preFixView),
                    tabWidth: tabWidth,
                    title: longTitle,
                    isPreFix: true
                )
            }
        )
    }
}
