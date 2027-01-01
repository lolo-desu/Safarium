import AppKit
import Foundation
import SwiftUI

// MARK: - Lightweight Mock BrowserEngineProtocol (Zero Chromium Dependency)

@MainActor
private final class ShardP017P018MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    private let sharedView = NSView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768))

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), sharedView)
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { sharedView }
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

// MARK: - Pre-Fix (<commit>~1 = b31e2a2~1) Models for Regression Verification

/// Pre-fix (`b31e2a2~1`) toolbar-embedded `ZStack(alignment: .top)` where
/// `suggestionsDropdown` lived inside `SafariAddressBarView`'s toolbar `ZStack`,
/// expanding the layout height vertically whenever suggestions appeared.
private struct PreFixEmbeddedSuggestionsAddressBar: View {
    let pillHeight: CGFloat
    let suggestionCount: Int
    let isFocused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(Color.secondary.opacity(0.12))
                .frame(width: 512, height: pillHeight)
                .zIndex(2)

            if isFocused && suggestionCount > 0 {
                VStack(alignment: .leading, spacing: 0) {
                    Text("建议")
                        .font(.system(size: 12))
                        .frame(height: 24)
                    ForEach(0..<suggestionCount, id: \.self) { idx in
                        Text("Suggestion \(idx)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: SafariMetrics.Suggestions.rowHeightSingle)
                    }
                }
                .padding(.vertical, 8)
                .frame(width: 652)
                .offset(y: pillHeight + 6)
                .zIndex(10)
            }
        }
    }
}

/// Pre-fix (`b31e2a2~1`) `SafariTabCellView` nesting `closeButton` and `muteButton`
/// directly inside the outer tab selection `Button` label without `Color.primary.opacity(0.0001)`.
private struct PreFixNestedButtonTabCell: View {
    let title: String
    let isHovering: Bool
    let canClose: Bool
    let isAudioPlaying: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    let onToggleMute: () -> Void

    var body: some View {
        Button(action: onSelect) {
            ZStack {
                HStack(spacing: 5) {
                    Text(title).lineLimit(1)
                }
                .padding(.horizontal, 24)

                HStack {
                    if isHovering && canClose {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .frame(width: SafariMetrics.TabBar.closeButtonSize, height: SafariMetrics.TabBar.closeButtonSize)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    if isAudioPlaying {
                        Button(action: onToggleMute) {
                            Image(systemName: SafariSymbols.audioPlaying)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
        .buttonStyle(.plain)
        .frame(width: 180, height: SafariMetrics.TabBar.compactActiveHeight)
        .contentShape(Capsule())
    }
}

// MARK: - Helpers

@MainActor
private enum ShardP017P018Harness {
    private static var sharedTempDir: URL?
    private static var sharedAppState: AppState?
    private static var sharedWindow: NSWindow?

    static func makeIsolatedAppState() -> AppState {
        _ = NSApplication.shared
        if let existing = sharedAppState {
            return existing
        }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p017_p018_\(ProcessInfo.processInfo.processIdentifier)_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        sharedTempDir = dir
        let persistence = PersistenceManager(baseDirectory: dir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = ShardP017P018MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        sharedAppState = appState
        return appState
    }

    static func seedSuggestions(count: Int, in appState: AppState, windowState: BrowserWindowState, prng: inout SplitMix64) {
        windowState.liveSearchSuggestions = []
        appState.recentSearches = []
        windowState.addressBarDraftText = count > 0 ? "swift" : ""
        guard count > 0 else { return }

        let eng = appState.settingsStore.settings.searchEngine
        var live: [AddressBarSuggestion] = []
        // First item in groupedSuggestions is the query itself ("swift"); seed up to 9 extra live search items,
        // plus recent searches / bookmarks / history so total suggestions span up to 20 items.
        let liveCount = min(9, max(0, count - 1))
        for i in 0..<liveCount {
            let term = "swift query \(i) \(prng.nextASCIIString(minLength: 2, maxLength: 6))"
            live.append(AddressBarSuggestion(
                kind: .search,
                title: term,
                subtitle: "",
                urlString: eng.searchURL(for: term),
                systemImage: "magnifyingglass",
                sectionTitle: eng.suggestionsSectionTitle
            ))
        }
        windowState.liveSearchSuggestions = live

        let remaining = max(0, count - (1 + liveCount))
        if remaining > 0 {
            var bmList: [BookmarkItem] = []
            var histList: [HistoryEntry] = []
            let bmNeed = min(3, remaining)
            let histNeed = max(0, remaining - bmNeed)
            for i in 0..<bmNeed {
                bmList.append(BookmarkItem(
                    title: "Swift Bookmark \(i)",
                    urlString: "https://swift.org/bm/\(i)"
                ))
            }
            for i in 0..<histNeed {
                histList.append(HistoryEntry(
                    title: "Swift History \(i)",
                    urlString: "https://docs.swift.org/hist/\(i)"
                ))
            }
            appState.bookmarks = bmList
            appState.history = histList
        } else {
            appState.bookmarks = []
            appState.history = []
        }
    }

    static func layoutHosting<V: View>(_ view: V, size: CGSize) -> (window: NSWindow, container: NSView, host: NSHostingView<V>) {
        _ = NSApplication.shared
        let win: NSWindow
        if let existing = sharedWindow {
            win = existing
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: -16000, y: -16000, width: max(100, size.width), height: max(100, size.height)),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            w.ignoresMouseEvents = true
            sharedWindow = w
            win = w
        }
        win.setContentSize(size)
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        win.contentView = container
        win.orderBack(nil)
        pumpLayout(window: win, host: host)
        return (win, container, host)
    }

    static func pumpLayout<V: View>(window: NSWindow, host: NSHostingView<V>) {
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
    }

    static func containsNestedButton(in value: Any, insideButton: Bool = false, depth: Int = 0) -> Bool {
        guard depth < 24 else { return false }
        let typeName = String(describing: type(of: value))
        let isButton = typeName.hasPrefix("Button<")
        if isButton && insideButton {
            return true
        }
        let nextInside = insideButton || isButton
        let mirror = Mirror(reflecting: value)
        for child in mirror.children {
            if containsNestedButton(in: child.value, insideButton: nextInside, depth: depth + 1) {
                return true
            }
        }
        return false
    }

    static func hasNestedAXButton(in element: AnyObject, insideButton: Bool = false, depth: Int = 0) -> Bool {
        guard depth < 24 else { return false }
        var isButton = false
        let children: [Any]?
        if let view = element as? NSView {
            isButton = (view.accessibilityRole() == .button)
            children = view.accessibilityChildren()
        } else if let uiEl = element as? NSAccessibilityProtocol {
            let role = uiEl.accessibilityRole()
            isButton = (role == .button)
            children = uiEl.accessibilityChildren()
        } else {
            children = nil
        }
        if isButton && insideButton {
            return true
        }
        let nextInside = insideButton || isButton
        if let children {
            for child in children {
                if hasNestedAXButton(in: child as AnyObject, insideButton: nextInside, depth: depth + 1) {
                    return true
                }
            }
        }
        return false
    }
}

// MARK: - Property Test Shard (BUG-017, BUG-018)

@MainActor
final class Shard_P017_P018: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        // P017 (BUG-017): Zero-drift Search Suggestions Overlay
        registry.register(
            bugId: "BUG-017",
            propId: "P017",
            title: "Zero-drift Search Suggestions Overlay",
            commit: "b31e2a2",
            head: { prng, _ in
                let appState = ShardP017P018Harness.makeIsolatedAppState()
                let isCompact = prng.nextBool()
                let tabCount = prng.nextInt(in: 1...5)
                let suggestionCount = prng.nextInt(in: 0...20)
                let windowWidth = CGFloat(prng.nextInt(in: 760...1600))
                let windowHeight = CGFloat(prng.nextInt(in: 520...1000))

                appState.settingsStore.settings.tabBarLayout = isCompact ? .compact : .separate
                appState.settingsStore.settings.enableSmartSearchField = true
                appState.settingsStore.settings.includeSearchEngineSuggestions = true

                let windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                defer { appState.unregisterWindow(windowState) }

                for i in 1..<tabCount {
                    _ = appState.createTab(
                        in: windowState,
                        urlString: "https://example.com/p/\(i)",
                        select: i == tabCount - 1
                    )
                }

                // Baseline: unfocused, 0 suggestions
                windowState.isAddressBarFocused = false
                ShardP017P018Harness.seedSuggestions(count: 0, in: appState, windowState: windowState, prng: &prng)

                let toolbarView = SafariToolbarView(appState: appState, windowState: windowState)
                let addressBarView = SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: isCompact)

                let (_, _, baselineToolbarHost) = ShardP017P018Harness.layoutHosting(
                    toolbarView,
                    size: CGSize(width: windowWidth, height: SafariMetrics.Toolbar.height)
                )
                let baselineToolbarHeight = baselineToolbarHost.fittingSize.height
                try ptkAssert(
                    abs(baselineToolbarHeight - SafariMetrics.Toolbar.height) < 0.01,
                    "Baseline toolbar height expected 52.0pt, got \(baselineToolbarHeight)"
                )

                let (_, _, baselineAddrHost) = ShardP017P018Harness.layoutHosting(
                    addressBarView,
                    size: CGSize(width: 512, height: SafariMetrics.Toolbar.addressBarHeight)
                )
                let expectedPillHeight = isCompact ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight
                let baselinePillHeight = baselineAddrHost.fittingSize.height
                try ptkAssert(
                    abs(baselinePillHeight - expectedPillHeight) < 0.01,
                    "Baseline pill height expected \(expectedPillHeight), got \(baselinePillHeight)"
                )

                // Focused with 0...20 suggestions
                let (rootWin, _, rootHost) = ShardP017P018Harness.layoutHosting(
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            SafariToolbarView(appState: appState, windowState: windowState)
                            Spacer(minLength: 0)
                        }
                        SafariSearchSuggestionsOverlay(appState: appState, windowState: windowState)
                            .zIndex(12)
                    }
                    .coordinateSpace(name: "SafariWindowRoot"),
                    size: CGSize(width: windowWidth, height: windowHeight)
                )
                let unfocusedAnchor = windowState.addressBarAnchorRect

                windowState.isAddressBarFocused = true
                ShardP017P018Harness.seedSuggestions(count: suggestionCount, in: appState, windowState: windowState, prng: &prng)
                ShardP017P018Harness.pumpLayout(window: rootWin, host: rootHost)
                let focusedAnchor = windowState.addressBarAnchorRect

                try ptkAssert(rootHost.frame.height >= windowHeight - 0.5, "Root overlay host collapsed unexpectedly")
                try ptkAssert(
                    abs(focusedAnchor.minY - unfocusedAnchor.minY) < 0.01
                        && abs(focusedAnchor.height - unfocusedAnchor.height) < 0.01,
                    "Address bar anchor drifted vertically when suggestions overlay was attached (before=\(unfocusedAnchor), after=\(focusedAnchor))"
                )

                let (_, _, activeToolbarHost) = ShardP017P018Harness.layoutHosting(
                    SafariToolbarView(appState: appState, windowState: windowState),
                    size: CGSize(width: windowWidth, height: SafariMetrics.Toolbar.height)
                )
                let activeToolbarHeight = activeToolbarHost.fittingSize.height
                try ptkAssert(
                    abs(activeToolbarHeight - SafariMetrics.Toolbar.height) < 0.01,
                    "Toolbar height drifted to \(activeToolbarHeight) with suggestionCount=\(suggestionCount)"
                )

                let (_, _, activeAddrHost) = ShardP017P018Harness.layoutHosting(
                    SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: isCompact),
                    size: CGSize(width: 512, height: expectedPillHeight)
                )
                let activePillHeight = activeAddrHost.fittingSize.height
                try ptkAssert(
                    abs(activePillHeight - baselinePillHeight) < 0.01,
                    "Address bar pill drifted from \(baselinePillHeight) to \(activePillHeight) with suggestionCount=\(suggestionCount)"
                )
            },
            prefix: { prng, _ in
                let isCompact = prng.nextBool()
                let pillHeight = isCompact ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight
                // Pre-fix `b31e2a2~1` embedded suggestionsDropdown directly inside SafariAddressBarView's toolbar ZStack
                let suggestionCount = prng.nextInt(in: 1...20)
                let preFixToolbar = HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
                    Spacer()
                    PreFixEmbeddedSuggestionsAddressBar(
                        pillHeight: pillHeight,
                        suggestionCount: suggestionCount,
                        isFocused: true
                    )
                    Spacer()
                }
                .frame(minHeight: SafariMetrics.Toolbar.height)

                let (_, _, preFixHost) = ShardP017P018Harness.layoutHosting(
                    preFixToolbar,
                    size: CGSize(width: 1280, height: 600)
                )
                let measuredHeight = preFixHost.fittingSize.height
                try ptkAssert(
                    abs(measuredHeight - SafariMetrics.Toolbar.height) < 0.01,
                    "Pre-fix embedded suggestions shifted toolbar height to \(measuredHeight)pt (expected 52.0pt)"
                )
            }
        )

        // P018 (BUG-018): Full-capsule tab click without nested Button-in-Button
        registry.register(
            bugId: "BUG-018",
            propId: "P018",
            title: "Full-capsule tab click without nested Button-in-Button",
            commit: "b31e2a2",
            head: { prng, _ in
                let appState = ShardP017P018Harness.makeIsolatedAppState()
                let tabCount = prng.nextInt(in: 2...8)
                let windowWidth = CGFloat(prng.nextInt(in: 720...1600))
                let isPrivate = prng.nextBool()

                let windowState = appState.registerWindow(isPrivate: isPrivate, initialURL: "https://example.com/0")
                defer { appState.unregisterWindow(windowState) }

                for i in 1..<tabCount {
                    let tab = appState.createTab(
                        in: windowState,
                        urlString: "https://example.com/\(i)",
                        select: false
                    )
                    if let tab, let idx = windowState.tabIndex(for: tab.id) {
                        windowState.tabs[idx].isPinned = (i == 1 && prng.nextBool(probability: 0.25))
                        windowState.tabs[idx].isAudioPlaying = prng.nextBool(probability: 0.35)
                        windowState.tabs[idx].isMuted = !windowState.tabs[idx].isAudioPlaying && prng.nextBool(probability: 0.2)
                        windowState.tabs[idx].isLoading = prng.nextBool(probability: 0.25)
                        windowState.tabs[idx].title = "Tab \(i) \(prng.nextASCIIString(minLength: 3, maxLength: 10))"
                    }
                }

                let activeIdx = prng.nextInt(in: 0..<windowState.visibleTabs.count)
                appState.selectTab(windowState.visibleTabs[activeIdx].id, in: windowState)

                // 1. Verify SafariCompactTabStripView in NSHostingView
                appState.settingsStore.settings.tabBarLayout = .compact
                let compactStrip = SafariCompactTabStripView(appState: appState, windowState: windowState)
                let compactSize = CGSize(width: max(320, windowWidth - 280), height: SafariMetrics.TabBar.compactTrackHeight)
                let (_, compactContainer, compactHost) = ShardP017P018Harness.layoutHosting(compactStrip, size: compactSize)
                try ptkAssert(
                    abs(compactHost.fittingSize.height - SafariMetrics.TabBar.compactTrackHeight) < 0.01,
                    "SafariCompactTabStripView height expected \(SafariMetrics.TabBar.compactTrackHeight), got \(compactHost.fittingSize.height)"
                )
                try ptkAssert(
                    !ShardP017P018Harness.hasNestedAXButton(in: compactHost),
                    "Detected nested AXButton inside SafariCompactTabStripView"
                )
                for _ in 0..<8 {
                    let rx = CGFloat(prng.nextDouble(in: 6.0...Double(max(12, compactSize.width - 6))))
                    let ry = CGFloat(prng.nextDouble(in: 4.0...Double(compactSize.height - 4)))
                    try ptkAssert(
                        compactContainer.hitTest(NSPoint(x: rx, y: ry)) != nil,
                        "Compact tab strip hitTest returned nil at (\(rx), \(ry))"
                    )
                }

                // 2. Verify SafariSeparateTabBarView in NSHostingView
                appState.settingsStore.settings.tabBarLayout = .separate
                let separateBar = SafariSeparateTabBarView(appState: appState, windowState: windowState)
                let separateSize = CGSize(width: windowWidth, height: SafariMetrics.TabBar.separateTotalHeight)
                let (_, separateContainer, separateHost) = ShardP017P018Harness.layoutHosting(separateBar, size: separateSize)
                try ptkAssert(
                    abs(separateHost.fittingSize.height - SafariMetrics.TabBar.separateTotalHeight) < 0.01,
                    "SafariSeparateTabBarView height expected \(SafariMetrics.TabBar.separateTotalHeight), got \(separateHost.fittingSize.height)"
                )
                try ptkAssert(
                    !ShardP017P018Harness.hasNestedAXButton(in: separateHost),
                    "Detected nested AXButton inside SafariSeparateTabBarView"
                )
                for _ in 0..<8 {
                    let rx = CGFloat(prng.nextDouble(in: Double(SafariMetrics.TabBar.separateHorizontalInset + 8)...Double(max(32, separateSize.width - SafariMetrics.TabBar.separateHorizontalInset - 8))))
                    let ry = CGFloat(prng.nextDouble(in: Double(SafariMetrics.TabBar.separateBottomPadding + 4)...Double(separateSize.height - 4)))
                    try ptkAssert(
                        separateContainer.hitTest(NSPoint(x: rx, y: ry)) != nil,
                        "Separate tab bar hitTest returned nil at (\(rx), \(ry))"
                    )
                }

                // 3. Verify sibling accessory actions (mute/close) remain decoupled from tab selection
                if let inactiveTab = windowState.visibleTabs.first(where: { $0.id != windowState.activeTabId }) {
                    let prevActive = windowState.activeTabId
                    let wasMuted = inactiveTab.isMuted
                    appState.toggleMuteTab(inactiveTab.id, in: windowState)
                    try ptkAssert(windowState.activeTabId == prevActive, "Sibling mute toggle unexpectedly switched active tab")
                    let updatedMuted = windowState.visibleTabs.first(where: { $0.id == inactiveTab.id })?.isMuted
                    try ptkAssert(updatedMuted == !wasMuted, "Sibling mute toggle failed to flip tab.isMuted")

                    appState.selectTab(inactiveTab.id, in: windowState)
                    try ptkAssert(windowState.activeTabId == inactiveTab.id, "Capsule tab selection failed to switch activeTabId")
                }
            },
            prefix: { prng, _ in
                let title = "Tab \(prng.nextASCIIString(minLength: 3, maxLength: 10))"
                let preFixCell = PreFixNestedButtonTabCell(
                    title: title,
                    isHovering: true,
                    canClose: true,
                    isAudioPlaying: true,
                    onSelect: {},
                    onClose: {},
                    onToggleMute: {}
                )
                let (_, _, preFixHost) = ShardP017P018Harness.layoutHosting(
                    preFixCell,
                    size: CGSize(width: 180, height: SafariMetrics.TabBar.compactActiveHeight)
                )
                let hasNestedButton = ShardP017P018Harness.containsNestedButton(in: preFixCell.body)
                    || ShardP017P018Harness.hasNestedAXButton(in: preFixHost)
                try ptkAssert(
                    !hasNestedButton,
                    "Pre-fix SafariTabCellView nests close/mute Button inside outer selection Button"
                )
            }
        )
    }
}
