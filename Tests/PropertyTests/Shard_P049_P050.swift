// Shard_P049_P050.swift
// Property tests for BUG-049 (P049, 1963f64) and BUG-050 (P050, 1963f64).

import AppKit
import Foundation
import SwiftUI

// MARK: - Isolated Test Doubles & Hosting Harness (Private)

@MainActor
private final class MockBrowserEngine_P049_P050: BrowserEngineProtocol {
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
        let v = NSView(frame: frame)
        views[handle] = v
        return (handle, v)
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
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        completion(nil)
    }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        completion(nil)
    }
}

@MainActor
private final class HostFixture_P049_P050 {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: MockBrowserEngine_P049_P050
    let appState: AppState
    let windowState: BrowserWindowState
    let window: NSWindow

    init(isPrivate: Bool = false, initialURL: String = SafariumURL.startPage) {
        self.tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p049_p050_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        self.persistence = PersistenceManager(baseDirectory: tempDir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.settingsStore.settings.includeSearchEngineSuggestions = false
        self.engine = MockBrowserEngine_P049_P050()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        self.windowState = appState.registerWindow(isPrivate: isPrivate, initialURL: initialURL)
        self.window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 1280, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        self.window.isReleasedWhenClosed = false
        self.window.alphaValue = 0.0
    }

    func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSHostingView<V> {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        window.setContentSize(NSSize(width: width, height: height))
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    func pumpTicks(_ count: Int = 2, stepSeconds: TimeInterval = 0.005) {
        for _ in 0..<count {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(stepSeconds))
        }
    }

    func pump(until predicate: () -> Bool, timeout: TimeInterval = 0.25) {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
    }

    func cleanup() {
        window.contentView = nil
        window.close()
        appState.unregisterWindow(windowState)
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

// MARK: - AppKit / AX Introspection Helpers (Private)

@MainActor
private func findSubview_P049_P050<V: NSView>(in root: NSView, as type: V.Type) -> V? {
    if let match = root as? V { return match }
    for sub in root.subviews {
        if let found = findSubview_P049_P050(in: sub, as: type) { return found }
    }
    return nil
}

@MainActor
private func axRole_P049_P050(of element: AnyObject) -> NSAccessibility.Role? {
    if let proto = element as? NSAccessibilityProtocol, let role = proto.accessibilityRole() {
        return role
    }
    if let obj = element as? NSObject {
        return obj.accessibilityAttributeValue(.role) as? NSAccessibility.Role
    }
    return nil
}

@MainActor
private func axText_P049_P050(of element: AnyObject) -> String? {
    if let proto = element as? NSAccessibilityProtocol {
        if let val = proto.accessibilityValue() as? String, !val.isEmpty { return val }
        if let label = proto.accessibilityLabel(), !label.isEmpty { return label }
        if let title = proto.accessibilityTitle(), !title.isEmpty { return title }
    }
    if let obj = element as? NSObject {
        if let val = obj.accessibilityAttributeValue(.value) as? String, !val.isEmpty { return val }
        if let desc = obj.accessibilityAttributeValue(.description) as? String, !desc.isEmpty { return desc }
        if let title = obj.accessibilityAttributeValue(.title) as? String, !title.isEmpty { return title }
    }
    return nil
}

@MainActor
private func axFrame_P049_P050(of element: AnyObject) -> CGRect {
    if let proto = element as? NSAccessibilityProtocol {
        return proto.accessibilityFrame()
    }
    return .zero
}

@MainActor
private func axChildren_P049_P050(of element: AnyObject) -> [AnyObject] {
    if let proto = element as? NSAccessibilityProtocol, let children = proto.accessibilityChildren() {
        return children.map { $0 as AnyObject }
    }
    if let obj = element as? NSObject, let children = obj.accessibilityAttributeValue(.children) as? [Any] {
        return children.map { $0 as AnyObject }
    }
    return []
}

@MainActor
private func collectAXElements_P049_P050(root: AnyObject, maxDepth: Int = 14) -> [AnyObject] {
    var collected: [AnyObject] = []
    var visited = Set<ObjectIdentifier>()
    func walk(_ node: AnyObject, depth: Int) {
        guard depth <= maxDepth else { return }
        let oid = ObjectIdentifier(node)
        guard visited.insert(oid).inserted else { return }
        collected.append(node)
        for child in axChildren_P049_P050(of: node) {
            walk(child, depth: depth + 1)
        }
    }
    walk(root, depth: 0)
    return collected
}

// MARK: - P049 Helpers (Inline Search Hint Measurement & Pre-Fix 1963f64~1 Model)

private func measuredWidth13pt(_ text: String) -> CGFloat {
    ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13.0, weight: .regular)]).width)
}

private func buildSearchQuery(prng: inout SplitMix64, trial: Int) -> (query: String, engine: SearchEngineKind, pillWidth: CGFloat, isCompact: Bool) {
    let engines = SearchEngineKind.allCases
    if trial == 0 {
        return (
            "如何在三百零九像素极窄地址栏胶囊中避免搜索提示重叠溢出",
            .duckDuckGo,
            309.0,
            true
        )
    }
    if trial == 1 {
        return (
            "safarium swiftui inline search hint collision test in narrow pill",
            .perplexity,
            309.0,
            false
        )
    }
    if trial == 2 {
        // Boundary probe in narrow 309pt pill where remaining width is between 76pt and measured hintW + 12
        return (
            "swiftui address bar hint ",
            .duckDuckGo,
            309.0,
            true
        )
    }
    if trial == 3 {
        return ("ai", .duckDuckGo, 309.0, false)
    }

    let engine = prng.pick(from: engines)
    let isCompact = prng.nextBool()
    let pillWidths: [CGFloat] = [309.0, 220.0, 280.0, 309.0, 360.0, 440.0, 520.0]
    let pillWidth = prng.nextBool(probability: 0.45)
        ? prng.pick(from: pillWidths)
        : CGFloat(prng.nextInt(in: 190...540))

    let mode = prng.nextInt(in: 0...3)
    let query: String
    switch mode {
    case 0:
        query = prng.nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789")
    case 1:
        query = prng.nextASCIIString(minLength: 16, maxLength: 56, alphabet: "abcdefghijklmnopqrstuvwxyz ")
            .trimmingCharacters(in: .whitespaces)
    case 2:
        let cjk = Array("搜索测试地址栏宽度提示重叠防碰撞文字超长场景验证")
        let len = prng.nextInt(in: 2...28)
        query = String((0..<len).map { _ in prng.pick(from: cjk) })
    default:
        let mixed = Array("swift测试搜索关键词abc123中文")
        let len = prng.nextInt(in: 4...32)
        query = String((0..<len).map { _ in prng.pick(from: mixed) })
    }
    let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "search" : query
    return (normalizedQuery, engine, pillWidth, isCompact)
}

private func verifyAddressBarSourceUsesMeasuredHint() throws {
    let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let url = repoRoot.appendingPathComponent("Sources/Safarium/Chrome/SafariAddressBarView.swift")
    let source = try String(contentsOf: url, encoding: .utf8)

    try ptkAssert(
        source.contains("hintW = ceil((hint as NSString).size(withAttributes: [.font: SafariURLTextField.font]).width)")
            && source.contains("typedW + 4 + hintW + 12 < geo.size.width"),
        "SafariAddressBarView must measure hint width with SafariURLTextField.font and gate on typedW + 4 + hintW + 12 < geo.size.width"
    )
    try ptkAssert(
        !source.contains("+ 76 <"),
        "Legacy hardcoded + 76 unmeasured hint check must not remain in SafariAddressBarView.swift"
    )
}

/// Models `<commit>~1` (`1963f64~1`) unmeasured inline hint check: `suffixOffset + 76 < fieldWidth`.
private struct PreFixInlineHintOverlay_P049 {
    static func shouldShowHint(typedWidth: CGFloat, fieldWidth: CGFloat) -> Bool {
        let suffixOffset = typedWidth + 4
        return suffixOffset + 76 < fieldWidth
    }
}

// MARK: - P050 Helpers (Tab Strip Compression, Edge Fade & Pre-Fix 1963f64~1 Model)

private func makeGeneratedTabs_P050(
    tabCount: Int,
    pinnedCount: Int,
    activeIndex: Int,
    prng: inout SplitMix64
) -> (tabs: [TabItem], activeId: UUID) {
    var tabs: [TabItem] = []
    tabs.reserveCapacity(tabCount)
    let effPinned = max(0, min(pinnedCount, tabCount))
    for i in 0..<tabCount {
        let isPinned = i < effPinned
        let title = "TabTitle_\(i)_\(prng.nextASCIIString(minLength: 4, maxLength: 10))"
        let tab = TabItem(
            urlString: "https://tab\(i).example.com/page",
            title: title,
            isPinned: isPinned
        )
        tabs.append(tab)
    }
    let safeActiveIdx = max(0, min(activeIndex, tabs.count - 1))
    return (tabs, tabs[safeActiveIdx].id)
}

private func verifyTabBarSourceHasIconCompressionAndEdgeFade() throws {
    let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let tabBarURL = repoRoot.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift")
    let source = try String(contentsOf: tabBarURL, encoding: .utf8)

    try ptkAssert(
        source.contains("private struct HorizontalEdgeFadeMask: View")
            && source.contains(".mask(HorizontalEdgeFadeMask(fadeWidth: 14))"),
        "TabStripScrollContainer must mask horizontal scroll view with HorizontalEdgeFadeMask(fadeWidth: 14)"
    )
    try ptkAssert(
        source.contains("minReg: CGFloat = 52") && source.contains("isIconOnly: (eqW ?? 100) < 64"),
        "SafariSeparateTabBarView must compress regular tabs to minReg = 52 and switch to icon-only below 64pt"
    )
}

/// Models `<commit>~1` (`1963f64~1`) tab strip layout: legacy `minRegularTabWidth = 84pt`,
/// no `isIconOnly` compression, and hard-clipped scroll container without `HorizontalEdgeFadeMask`.
private struct PreFixTabStripLayout_P050 {
    let needsScroll: Bool
    let regularWidth: CGFloat
    let isInactiveIconOnly: Bool
    let hasHorizontalEdgeFadeMask: Bool

    static func computeLegacy(availableSpan: CGFloat, tabCount: Int, pinnedCount: Int) -> PreFixTabStripLayout_P050 {
        let minRegularTabWidth: CGFloat = SafariMetrics.TabBar.tabMinWidth // 84pt in <commit>~1
        let pinned = max(0, min(pinnedCount, tabCount))
        let regCount = max(0, tabCount - pinned)
        let pinnedTotal = CGFloat(pinned) * SafariMetrics.TabBar.pinnedTabWidth
        let divTotal = CGFloat(max(0, tabCount - 1))
        let edgePad = SafariMetrics.TabBar.compactTrackEdgeInset
        let innerWidth = max(0, availableSpan - edgePad * 2)
        let requiredAtLegacyMin = pinnedTotal + CGFloat(regCount) * minRegularTabWidth + divTotal
        let needsScroll = innerWidth > 0 && requiredAtLegacyMin > innerWidth
        let eqW: CGFloat = regCount > 0
            ? max(minRegularTabWidth, (innerWidth - pinnedTotal - divTotal) / CGFloat(regCount))
            : 0
        return PreFixTabStripLayout_P050(
            needsScroll: needsScroll,
            regularWidth: needsScroll ? minRegularTabWidth : eqW,
            isInactiveIconOnly: false,
            hasHorizontalEdgeFadeMask: false
        )
    }
}

// MARK: - Shard_P049_P050

@MainActor
public final class Shard_P049_P050: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP049(into: registry)
        registerP050(into: registry)
    }

    // BUG-049 / P049 (1963f64): Measured inline search hint collision avoidance
    private static func registerP049(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-049",
            propId: "P049",
            title: "Measured inline search hint collision avoidance",
            commit: "1963f64",
            trials: 40,
            head: { prng, trial in
                if trial == 0 {
                    try verifyAddressBarSourceUsesMeasuredHint()
                }

                let sample = buildSearchQuery(prng: &prng, trial: trial)
                let hint = sample.engine.inlineSearchHint
                let typedW = measuredWidth13pt(sample.query)
                let hintW = measuredWidth13pt(hint)

                // Verify long search engine suffixes (e.g. DuckDuckGo/Perplexity) genuinely exceed legacy 76pt estimate
                if sample.engine == .duckDuckGo || sample.engine == .perplexity {
                    try ptkAssert(
                        hintW > 76.0,
                        "Expected \(sample.engine.rawValue) inlineSearchHint width > 76pt, got \(hintW)"
                    )
                }

                let fixture = HostFixture_P049_P050(isPrivate: prng.nextBool(probability: 0.25))
                defer { fixture.cleanup() }

                let pillHeight = sample.isCompact
                    ? SafariMetrics.TabBar.compactActiveHeight
                    : SafariMetrics.Toolbar.addressBarHeight

                // Focus first and set draft text before mounting so .onChange(of: isAddressBarFocused)
                // does not reset addressBarDraftText.
                fixture.appState.settingsStore.settings.searchEngine = sample.engine
                fixture.windowState.isAddressBarFocused = true
                fixture.windowState.addressBarDraftText = sample.query

                let view = SafariAddressBarView(
                    appState: fixture.appState,
                    windowState: fixture.windowState,
                    isCompactMode: sample.isCompact
                )
                .frame(width: sample.pillWidth, height: pillHeight)

                let hosting = fixture.mount(view, width: sample.pillWidth, height: pillHeight)
                var mountedField: FocusAwareURLTextField?
                fixture.pump {
                    hosting.layoutSubtreeIfNeeded()
                    mountedField = findSubview_P049_P050(in: hosting, as: FocusAwareURLTextField.self)
                    return mountedField != nil && (mountedField?.frame.width ?? 0) > 10
                }
                fixture.pumpTicks(2)
                hosting.layoutSubtreeIfNeeded()

                guard let field = mountedField else {
                    try ptkFail("FocusAwareURLTextField did not mount in SafariAddressBarView (pillWidth=\(sample.pillWidth))")
                }

                let fit = hosting.fittingSize
                try ptkAssert(
                    fit.width <= sample.pillWidth + 0.5,
                    "SafariAddressBarView fitting width \(fit.width) overflowed pillWidth \(sample.pillWidth)"
                )
                try ptkAssert(
                    fit.height <= pillHeight + 0.5,
                    "SafariAddressBarView fitting height \(fit.height) overflowed pillHeight \(pillHeight)"
                )

                let expectedLeading: CGFloat = 11.0
                let expectedTrailing: CGFloat = 9.0 // 11pt capsule trailing padding minus 2pt NSTextField alignment inset
                let fieldRectInHosting = field.convert(field.bounds, to: hosting)
                try ptkAssert(
                    fieldRectInHosting.minX >= expectedLeading - 0.5 && fieldRectInHosting.maxX <= sample.pillWidth - expectedTrailing + 0.5,
                    "Text field rect \(fieldRectInHosting) breached pill horizontal insets (pillWidth=\(sample.pillWidth))"
                )

                let fieldW = field.bounds.width
                let suffixOffset = typedW + 4.0
                let shouldShowHint = suffixOffset + hintW + 12.0 < fieldW
                let isSearch = SafariumURL.isSearchQuery(sample.query.trimmingCharacters(in: .whitespacesAndNewlines))

                // Inspect rendered AXStaticText elements for the inline search hint overlay
                let axElements = collectAXElements_P049_P050(root: hosting)
                let hintElements = axElements.filter { elem in
                    axRole_P049_P050(of: elem) == .staticText && axText_P049_P050(of: elem) == hint
                }

                if !shouldShowHint || !isSearch {
                    try ptkAssert(
                        hintElements.isEmpty,
                        "Inline hint '\(hint)' should be suppressed when suffixOffset(\(suffixOffset)) + hintW(\(hintW)) + 12 >= fieldW(\(fieldW)) (query='\(sample.query)', pillWidth=\(sample.pillWidth))"
                    )
                } else {
                    // When the hint fits, verify strict non-collision and containment within field & pill
                    try ptkAssert(
                        suffixOffset + hintW + 12.0 < fieldW,
                        "Inline hint invariant violated: \(suffixOffset) + \(hintW) + 12 >= \(fieldW)"
                    )
                    if let hintElem = hintElements.first {
                        let hintFrame = axFrame_P049_P050(of: hintElem)
                        let fieldScreenFrame = fixture.window.convertToScreen(
                            field.convert(field.bounds, to: nil)
                        )
                        if hintFrame.width > 0 && fieldScreenFrame.width > 0 {
                            try ptkAssert(
                                hintFrame.minX >= fieldScreenFrame.minX + typedW + 3.0,
                                "Rendered hint \(hintFrame) overlapped typed text end (\(fieldScreenFrame.minX + typedW))"
                            )
                            try ptkAssert(
                                hintFrame.maxX <= fieldScreenFrame.maxX + 1.0,
                                "Rendered hint \(hintFrame) overflowed field trailing edge \(fieldScreenFrame.maxX)"
                            )
                        }
                    }
                }

                // Also verify unfocused state with trailing audio/reload buttons in narrow 309pt pill
                if trial < 10 {
                    fixture.windowState.tabs[0].urlString = "https://webkit.org/blog/2026/safarium-long-path-segment"
                    fixture.windowState.tabs[0].isAudioPlaying = true
                    fixture.windowState.isAddressBarFocused = false
                    fixture.pumpTicks(2)
                    hosting.layoutSubtreeIfNeeded()
                    let unfocusedFit = hosting.fittingSize
                    try ptkAssert(
                        unfocusedFit.width <= sample.pillWidth + 0.5,
                        "Unfocused pill with trailing icons overflowed \(sample.pillWidth): \(unfocusedFit.width)"
                    )
                }
            },
            prefix: { prng, trial in
                // Pre-fix <commit>~1: hardcoded + 76 check in narrow pill fails when measured hintW > 76pt
                let engine: SearchEngineKind = (trial == 0 || prng.nextBool()) ? .duckDuckGo : .perplexity
                let pillWidth: CGFloat = 309.0
                let fieldW = pillWidth - 43.0 // 11pt leading + ~15pt search glyph + 6pt spacing + 11pt trailing
                let hint = engine.inlineSearchHint
                let hintW = measuredWidth13pt(hint)

                // Pick a query whose typedW puts remaining space in (76, hintW + 12)
                var query = "swiftui address bar hint "
                var typedW = measuredWidth13pt(query)
                if !(typedW + 4.0 + 76.0 < fieldW && typedW + 4.0 + hintW + 12.0 >= fieldW) {
                    let targetOffset = fieldW - 85.0
                    query = ""
                    while measuredWidth13pt(query + "a") + 4.0 < targetOffset {
                        query.append("a")
                    }
                    typedW = measuredWidth13pt(query)
                }

                let preFixRendersHint = PreFixInlineHintOverlay_P049.shouldShowHint(
                    typedWidth: typedW,
                    fieldWidth: fieldW
                )
                let suffixOffset = typedW + 4.0

                if preFixRendersHint {
                    try ptkAssert(
                        suffixOffset + hintW + 12.0 < fieldW,
                        "Pre-fix <commit>~1 unmeasured +76 overlay collided/overflowed: suffixOffset=\(suffixOffset) + hintW=\(hintW) + 12 >= fieldW=\(fieldW) for '\(hint)' in \(pillWidth)pt pill"
                    )
                }
            }
        )
    }

    // BUG-050 / P050 (1963f64): minRegularTabWidth icon-only compression & HorizontalEdgeFadeMask
    private static func registerP050(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-050",
            propId: "P050",
            title: "minRegularTabWidth icon-only compression & HorizontalEdgeFadeMask",
            commit: "1963f64",
            trials: 40,
            head: { prng, trial in
                if trial == 0 {
                    try verifyTabBarSourceHasIconCompressionAndEdgeFade()
                }

                let tabCount: Int
                let pinnedCount: Int
                let avail: CGFloat
                let activeIsPinned: Bool
                let isFocused: Bool

                switch trial {
                case 0:
                    // 10 tabs at standard 1250pt window span: must compress below 84pt without scroll
                    tabCount = 10; pinnedCount = 0; avail = 900.0; activeIsPinned = false; isFocused = false
                case 1:
                    // Narrow span triggering icon-only mode without scrolling (inactiveW in 44..<60)
                    tabCount = 12; pinnedCount = 0; avail = 820.0; activeIsPinned = false; isFocused = false
                case 2:
                    // Heavy overflow (30 tabs in narrow span): must activate needsScroll + HorizontalEdgeFadeMask
                    tabCount = 30; pinnedCount = 2; avail = 540.0; activeIsPinned = false; isFocused = false
                case 3:
                    // Very narrow span with 2 tabs: verifies edge compression behavior
                    tabCount = 2; pinnedCount = 0; avail = 260.0; activeIsPinned = false; isFocused = true
                default:
                    tabCount = prng.nextInt(in: 2...30)
                    pinnedCount = prng.nextInt(in: 0...min(4, tabCount))
                    avail = CGFloat(prng.nextInt(in: 280...1320))
                    activeIsPinned = pinnedCount > 0 ? prng.nextBool(probability: 0.3) : false
                    isFocused = false
                }

                let estWinW = max(avail + 300.0, 1250.0)
                let layout = CompactTabWidthMath.compute(
                    availableSpan: avail,
                    estimatedWindowWidth: estWinW,
                    tabCount: tabCount,
                    pinnedCount: pinnedCount,
                    activeIsPinned: activeIsPinned,
                    isFocused: isFocused
                )

                try ptkAssert(
                    layout.trackWidth <= avail + 0.001,
                    "Compact trackWidth \(layout.trackWidth) exceeded availableSpan \(avail)"
                )

                let effPinned = max(0, min(pinnedCount, tabCount))
                let unpinned = tabCount - effPinned
                let effActivePinned = activeIsPinned && effPinned > 0
                let inactiveCount = max(0, unpinned - (effActivePinned ? 0 : 1))
                let pinnedTotal = CGFloat(effPinned) * SafariMetrics.TabBar.pinnedTabWidth
                let usable = max(0, layout.innerWidth - pinnedTotal - CGFloat(layout.dividerCount))

                // 1. Verify compression below legacy 84pt minRegularTabWidth down to 44pt before scrolling
                let minRequiredAt44 = pinnedTotal + min(220, max(160, usable * 0.28)) + CGFloat(inactiveCount) * 44.0 + CGFloat(layout.dividerCount)
                if layout.innerWidth > 0 && minRequiredAt44 <= layout.innerWidth {
                    try ptkAssert(
                        !layout.needsScroll,
                        "Compact strip triggered scroll prematurely when 44pt compressed tabs fit (tabs=\(tabCount), avail=\(avail), innerW=\(layout.innerWidth))"
                    )
                }

                // 2. Verify icon-only threshold activation (< 60pt, strictly below legacy 84pt) and overflow scroll
                if layout.needsScroll {
                    try ptkAssert(
                        layout.isInactiveIconOnly,
                        "Overflowing tab strip (needsScroll == true) must enable isInactiveIconOnly"
                    )
                    try ptkAssert(
                        layout.inactiveRegularWidth < SafariMetrics.TabBar.tabMinWidth,
                        "Overflowing inactiveRegularWidth \(layout.inactiveRegularWidth) should be < legacy 84pt"
                    )
                } else if inactiveCount > 0 && layout.innerWidth > 0 && usable > 0 {
                    if layout.inactiveRegularWidth < 60.0 {
                        try ptkAssert(
                            layout.isInactiveIconOnly,
                            "Expected isInactiveIconOnly == true when inactiveRegularWidth (\(layout.inactiveRegularWidth)) < 60pt (< 84pt)"
                        )
                    } else {
                        try ptkAssert(
                            !layout.isInactiveIconOnly,
                            "Expected isInactiveIconOnly == false when inactiveRegularWidth (\(layout.inactiveRegularWidth)) >= 60pt"
                        )
                    }
                }

                // 3. Exercise real SafariCompactTabStripView and SafariSeparateTabBarView in NSHostingView
                if trial < 14 || trial % 4 == 0 {
                    let fixture = HostFixture_P049_P050()
                    defer { fixture.cleanup() }

                    let activeIdx = activeIsPinned && effPinned > 0 ? 0 : effPinned
                    let (tabs, activeId) = makeGeneratedTabs_P050(
                        tabCount: tabCount,
                        pinnedCount: effPinned,
                        activeIndex: activeIdx,
                        prng: &prng
                    )
                    fixture.windowState.tabs = tabs
                    fixture.windowState.activeTabId = activeId
                    fixture.windowState.selectedTabGroupId = nil
                    fixture.windowState.isAddressBarFocused = isFocused

                    // 3a. Compact tab strip
                    let compactStrip = SafariCompactTabStripView(
                        appState: fixture.appState,
                        windowState: fixture.windowState
                    )
                    .frame(width: avail)

                    let compactHost = fixture.mount(
                        compactStrip,
                        width: avail,
                        height: SafariMetrics.TabBar.compactTrackHeight
                    )
                    fixture.pumpTicks(2)
                    compactHost.layoutSubtreeIfNeeded()

                    let compactScroll = findSubview_P049_P050(in: compactHost, as: NSScrollView.self)
                    if !isFocused {
                        try ptkAssert(
                            (compactScroll != nil) == layout.needsScroll,
                            "Compact TabStripScrollContainer (NSScrollView) active=\(compactScroll != nil) mismatched layout.needsScroll=\(layout.needsScroll) (tabs=\(tabCount), avail=\(avail))"
                        )
                    }

                    // When icon-only mode is active, inactive unpinned tab titles must not be rendered as static text
                    if layout.isInactiveIconOnly && inactiveCount > 0 {
                        let axTexts = Set(
                            collectAXElements_P049_P050(root: compactHost)
                                .filter { axRole_P049_P050(of: $0) == .staticText }
                                .compactMap { axText_P049_P050(of: $0) }
                        )
                        for tab in tabs where !tab.isPinned && tab.id != activeId {
                            try ptkAssert(
                                !axTexts.contains(tab.displayTitle),
                                "Icon-only compact tab rendered full title '\(tab.displayTitle)' at inactiveRegularWidth=\(layout.inactiveRegularWidth)"
                            )
                        }
                    }

                    // 3b. Separate tab bar
                    let regCount = tabCount - effPinned
                    let divTotal = CGFloat(max(0, tabCount - 1))
                    let innerAvail = max(0, avail - 2 * SafariMetrics.TabBar.separateHorizontalInset - 2 * SafariMetrics.TabBar.separateTrackEdgeInset)
                    let innerSeparateNeedsScroll = innerAvail > 0 && (pinnedTotal + CGFloat(regCount) * 52.0 + divTotal) > innerAvail
                    let separateEqW: CGFloat? = (!innerSeparateNeedsScroll && regCount > 0 && innerAvail > 0)
                        ? max(0, (innerAvail - pinnedTotal - divTotal) / CGFloat(regCount))
                        : nil
                    let separateIconOnly = innerSeparateNeedsScroll || ((separateEqW ?? 100.0) < 64.0)

                    let separateBar = SafariSeparateTabBarView(
                        appState: fixture.appState,
                        windowState: fixture.windowState
                    )
                    .frame(width: avail)

                    let separateHost = fixture.mount(
                        separateBar,
                        width: avail,
                        height: SafariMetrics.TabBar.separateTotalHeight
                    )
                    fixture.pumpTicks(2)
                    separateHost.layoutSubtreeIfNeeded()

                    let separateScroll = findSubview_P049_P050(in: separateHost, as: NSScrollView.self)
                    try ptkAssert(
                        (separateScroll != nil) == innerSeparateNeedsScroll,
                        "Separate TabStripScrollContainer (NSScrollView) active=\(separateScroll != nil) mismatched expected \(innerSeparateNeedsScroll) (tabs=\(tabCount), innerAvail=\(innerAvail))"
                    )

                    if separateIconOnly && regCount > 0 {
                        let sepTexts = Set(
                            collectAXElements_P049_P050(root: separateHost)
                                .filter { axRole_P049_P050(of: $0) == .staticText }
                                .compactMap { axText_P049_P050(of: $0) }
                        )
                        for tab in tabs where !tab.isPinned {
                            try ptkAssert(
                                !sepTexts.contains(tab.displayTitle),
                                "Icon-only separate tab rendered full title '\(tab.displayTitle)' when separateIconOnly=true"
                            )
                        }
                    }
                }
            },
            prefix: { prng, trial in
                // Pre-fix <commit>~1: minRegularTabWidth = 84pt triggered early scrolling without
                // icon-only compression or HorizontalEdgeFadeMask.
                let tabCount = trial == 0 ? 10 : prng.nextInt(in: 8...30)
                let pinnedCount = trial == 0 ? 0 : prng.nextInt(in: 0...min(2, tabCount))
                let avail = CGFloat(trial == 0 ? 900 : prng.nextInt(in: 480...1100))

                let legacy = PreFixTabStripLayout_P050.computeLegacy(
                    availableSpan: avail,
                    tabCount: tabCount,
                    pinnedCount: pinnedCount
                )
                let headLayout = CompactTabWidthMath.compute(
                    availableSpan: avail,
                    estimatedWindowWidth: max(avail + 300.0, 1250.0),
                    tabCount: tabCount,
                    pinnedCount: pinnedCount,
                    activeIsPinned: false,
                    isFocused: false
                )

                // Pre-fix either prematurely scrolled when HEAD fits via icon-only compression,
                // or overflowed without HorizontalEdgeFadeMask / icon-only mode.
                if !headLayout.needsScroll {
                    try ptkAssert(
                        !legacy.needsScroll,
                        "Pre-fix <commit>~1 triggered premature overflow scroll at 84pt minRegularTabWidth for \(tabCount) tabs in \(avail)pt (HEAD fits via icon-only compression)"
                    )
                }
                if legacy.needsScroll {
                    try ptkAssert(
                        legacy.isInactiveIconOnly && legacy.hasHorizontalEdgeFadeMask,
                        "Pre-fix <commit>~1 overflowed with clipped text (isIconOnly=\(legacy.isInactiveIconOnly)) and no HorizontalEdgeFadeMask (hasFade=\(legacy.hasHorizontalEdgeFadeMask))"
                    )
                }
            }
        )
    }
}
