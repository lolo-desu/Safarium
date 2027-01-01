import AppKit
import ApplicationServices
import Foundation
import SwiftUI

// MARK: - Isolated Mock Engine & Persistence Helpers (File-Scoped)

@MainActor
private final class INV007MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities = BrowserEngineCapabilities(
        engineName: "MockEngine-INV007",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    private(set) var views: [BrowserTabHandle: NSView] = [:]
    private(set) var privateHandles: Set<BrowserTabHandle> = []
    private(set) var navigatedURLs: [(BrowserTabHandle, String)] = []

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {
        views.removeAll()
        privateHandles.removeAll()
        navigatedURLs.removeAll()
    }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        if isPrivate { privateHandles.insert(handle) }
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) { navigatedURLs.append((tab, urlString)) }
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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) { completion?() }
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) { completion(nil) }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) { completion(nil) }
}

private struct INV007IsolatedEnv {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: INV007MockEngine
    let appState: AppState

    @MainActor
    init() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv007_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.tempDir = dir
        self.persistence = PersistenceManager(baseDirectory: dir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.settingsStore.settings = BrowserSettings()
        self.settingsStore.startPageConfig = StartPageConfig()
        self.engine = INV007MockEngine()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        self.appState.bookmarks = []
        self.appState.readingList = []
        self.appState.history = []
        self.appState.recentlyClosedTabs = []
        self.appState.recentSearches = []
        self.appState.privacyStats = PrivacyStats()
        self.persistence.flushSync()
    }

    @MainActor
    func cleanup() {
        for w in Array(appState.windows) {
            appState.unregisterWindow(w)
        }
        engine.shutdown()
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }

    func diskContents(for filename: String) -> String {
        let url = persistence.fileURL(named: filename)
        guard let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}

// MARK: - Hosting & AX Helpers (File-Scoped)

private struct INV007AXButton {
    let element: AXUIElement
    let frame: NSRect
    let textBag: String
}

@MainActor
private final class INV007HostHarness {
    static let shared = INV007HostHarness()
    private var window: NSWindow?
    private var didCallFinishLaunching = false

    func mount<V: View>(_ view: V, size: CGSize, pumpSeconds: TimeInterval = 0.04) -> [AXUIElement] {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        if !didCallFinishLaunching && !NSRunningApplication.current.isFinishedLaunching {
            didCallFinishLaunching = true
            app.finishLaunching()
        }
        let win: NSWindow
        if let existing = window {
            win = existing
            win.setFrame(NSRect(x: 120, y: 120, width: size.width, height: size.height), display: false)
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: 120, y: 120, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            w.alphaValue = 0.0
            window = w
            win = w
        }
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let host = NSHostingView(rootView: AnyView(view.coordinateSpace(name: "SafariWindowRoot")))
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        win.contentView = container
        win.orderBack(nil)
        win.layoutIfNeeded()
        container.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        win.displayIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: pumpSeconds))

        let axApp = AXUIElementCreateApplication(getpid())
        var axWins: CFTypeRef?
        var winList: [AXUIElement] = []
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &axWins) == .success,
           let list = axWins as? [AXUIElement] {
            winList = list
            for axWin in list {
                var axCh: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(axWin, kAXChildrenAttribute as CFString, &axCh)
            }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        win.layoutIfNeeded()
        container.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        return winList
    }

    func unmount() {
        window?.orderOut(nil)
        window?.contentView = nil
    }

    func collectButtons(in axWindows: [AXUIElement]) -> [INV007AXButton] {
        var rawButtons: [INV007AXButton] = []
        var texts: [(frame: NSRect, text: String)] = []
        var visited = Set<CFHashCode>()

        func stringAttr(_ el: AXUIElement, _ key: String) -> String? {
            var val: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, key as CFString, &val) == .success else { return nil }
            if let s = val as? String, !s.isEmpty { return s }
            if let attr = val as? NSAttributedString, !attr.string.isEmpty { return attr.string }
            return nil
        }

        func frameAttr(_ el: AXUIElement) -> NSRect {
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            var pos = CGPoint.zero
            var sz = CGSize.zero
            if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
               let pv = posRef, CFGetTypeID(pv) == AXValueGetTypeID() {
                AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
            }
            if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
               let sv = sizeRef, CFGetTypeID(sv) == AXValueGetTypeID() {
                AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            }
            return NSRect(origin: pos, size: sz)
        }

        func childrenAttr(_ el: AXUIElement) -> [AXUIElement] {
            var chRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
                  let arr = chRef as? [AXUIElement] else { return [] }
            return arr
        }

        func gatherText(_ el: AXUIElement, depth: Int) -> String {
            guard depth < 12 else { return "" }
            var parts: [String] = []
            if let d = stringAttr(el, kAXDescriptionAttribute) { parts.append(d) }
            if let t = stringAttr(el, kAXTitleAttribute) { parts.append(t) }
            if let v = stringAttr(el, kAXValueAttribute) { parts.append(v) }
            for ch in childrenAttr(el) {
                let sub = gatherText(ch, depth: depth + 1)
                if !sub.isEmpty { parts.append(sub) }
            }
            return parts.joined(separator: " ")
        }

        func walk(_ el: AXUIElement, depth: Int) {
            guard depth < 16 else { return }
            let h = CFHash(el)
            guard visited.insert(h).inserted else { return }
            let role = stringAttr(el, kAXRoleAttribute) ?? ""
            let frame = frameAttr(el)
            if role == kAXButtonRole, frame.width > 0, frame.height > 0 {
                rawButtons.append(INV007AXButton(element: el, frame: frame, textBag: gatherText(el, depth: 0)))
            } else if role == kAXStaticTextRole, frame.width > 0, frame.height > 0 {
                let bag = gatherText(el, depth: 0)
                if !bag.isEmpty {
                    texts.append((frame: frame, text: bag))
                }
            }
            for ch in childrenAttr(el) {
                walk(ch, depth: depth + 1)
            }
        }

        for axWin in axWindows {
            walk(axWin, depth: 0)
        }
        return rawButtons.map { btn in
            let expanded = btn.frame.insetBy(dx: -2.0, dy: -2.0)
            let enclosed = texts
                .filter { expanded.contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) }
                .map(\.text)
            let combined = ([btn.textBag] + enclosed).filter { !$0.isEmpty }.joined(separator: " ")
            return INV007AXButton(element: btn.element, frame: btn.frame, textBag: combined)
        }
    }

    func pressButton(_ button: INV007AXButton) -> Bool {
        let err = AXUIElementPerformAction(button.element, kAXPressAction as CFString)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        return err == .success
    }
}

// MARK: - Clause A Verification (Core AppState Private Isolation)

@MainActor
private func verifyClauseACoreIsolationOnHead(prng: inout SplitMix64) throws {
    let env = INV007IsolatedEnv()
    defer { env.cleanup() }
    let appState = env.appState

    // Seed one pre-existing non-private closed-tab record for reopenClosedTab verification.
    let preExistingClosed = ClosedTabRecord(urlString: "https://normal-before.example/page", title: "NormalBefore")
    appState.recentlyClosedTabs = [preExistingClosed]

    let privWin = appState.registerWindow(isPrivate: true, initialURL: SafariumURL.startPage)
    try ptkAssert(privWin.isPrivate, "Private window must have isPrivate == true")

    var visitedPrivateTokens: [String] = []

    for step in 0..<16 {
        let token = "priv\(step)_\(prng.nextASCIIString(minLength: 4, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789"))"
        let host = "\(token).private.example"
        let url = "https://\(host)/path/\(step)"
        let query = "private search \(token)"
        visitedPrivateTokens.append(token)

        guard let tab = appState.createTab(in: privWin, urlString: SafariumURL.startPage, select: true) else {
            try ptkFail("Failed to create tab in private window")
        }
        try ptkAssert(tab.isPrivate, "Tab created inside private window must inherit isPrivate == true")

        // 1. Search navigation via AppState.navigate
        appState.navigate(tabId: tab.id, to: query, in: privWin)
        try ptkAssert(
            appState.recentSearches.isEmpty,
            "AppState.navigate in private window leaked search query '\(query)' into recentSearches"
        )

        // 2. Direct URL navigation + simulated engine navigation callbacks (loading -> finished)
        appState.navigateActiveTab(to: url, in: privWin)
        if let active = privWin.activeTab, let handle = active.engineHandle {
            let loadingState = BrowserNavigationState(urlString: url, title: "", isLoading: true, loadingProgress: 0.4, isHTTPS: true)
            appState.engine(env.engine, didUpdateNavigationState: loadingState, for: handle)
            let loadedState = BrowserNavigationState(urlString: url, title: "Title \(token)", isLoading: false, loadingProgress: 1.0, isHTTPS: true)
            appState.engine(env.engine, didUpdateNavigationState: loadedState, for: handle)

            // 3. Tracker block event on registered private handle (M2b guard)
            appState.engine(
                env.engine,
                didBlockTracker: BrowserTrackerBlockEvent(
                    tabHandle: handle,
                    blockedHost: "tracker.\(token).net",
                    blockedURL: "https://tracker.\(token).net/pixel.js",
                    pageHost: host
                )
            )
        }

        // 4. Unregistered handle when windows == [privWin] (single-private-window fallback in M2b)
        appState.engine(
            env.engine,
            didBlockTracker: BrowserTrackerBlockEvent(
                tabHandle: BrowserTabHandle(),
                blockedHost: "orphan-tracker.\(token).net",
                blockedURL: "https://orphan-tracker.\(token).net/t.js",
                pageHost: host
            )
        )

        // 5. Close tab in private window -> must not record into recentlyClosedTabs
        appState.closeTab(tab.id, in: privWin)
    }

    // 6. Reopen a previously closed normal tab inside the private window -> reopened tab stays private
    appState.reopenClosedTab(preExistingClosed, in: privWin)
    try ptkAssert(appState.recentlyClosedTabs.isEmpty, "reopenClosedTab should pop the closed tab record")
    if let reopened = privWin.activeTab {
        try ptkAssert(reopened.isPrivate, "Tab reopened into private window must have isPrivate == true")
        if let h = reopened.engineHandle {
            appState.engine(
                env.engine,
                didUpdateNavigationState: BrowserNavigationState(
                    urlString: "https://reopened-private.example/secret",
                    title: "ReopenedSecret",
                    isLoading: false,
                    loadingProgress: 1.0,
                    isHTTPS: true
                ),
                for: h
            )
        }
        appState.closeTab(reopened.id, in: privWin)
    }

    env.persistence.flushSync()

    try ptkAssert(appState.history.isEmpty, "Clause A violated: private browsing populated history (\(appState.history.count))")
    try ptkAssert(appState.recentlyClosedTabs.isEmpty, "Clause A violated: private tab closure populated recentlyClosedTabs")
    try ptkAssert(appState.recentSearches.isEmpty, "Clause A violated: AppState.navigate populated recentSearches")
    try ptkAssert(appState.privacyStats.totalTrackersBlocked == 0, "Clause A violated: private tracker events populated privacyStats")

    for filename in [
        AppState.historyFilename,
        AppState.closedTabsFilename,
        AppState.recentSearchesFilename,
        AppState.privacyStatsFilename,
    ] {
        let raw = env.diskContents(for: filename)
        for token in visitedPrivateTokens {
            try ptkAssert(!raw.contains(token), "Clause A disk leak: \(filename) contains private token '\(token)'")
        }
        try ptkAssert(!raw.contains("reopened-private.example"), "Clause A disk leak: \(filename) contains reopened private URL")
    }
}

// MARK: - Clause B & Residual Clause A Counterexample Witnesses on HEAD

@MainActor
private func reproduceHeadCounterexamples() throws -> String {
    var witnesses: [String] = []

    // Witness B1: StartPageReadingListCard vs ReadingListView open-read-state divergence
    do {
        let env = INV007IsolatedEnv()
        defer {
            INV007HostHarness.shared.unmount()
            env.cleanup()
        }
        let appState = env.appState
        let winState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
        let title = "INV007UnreadArticle"
        let url = "https://example.com/inv007-article"
        appState.readingList = [
            ReadingListItem(title: title, urlString: url, summary: "Summary text", isRead: false)
        ]

        // 1) Open via Sidebar ReadingListView -> marks item read (isRead == true)
        let rlHost = INV007HostHarness.shared.mount(ReadingListView(appState: appState, windowState: winState), size: CGSize(width: 260, height: 480))
        let rlButtons = INV007HostHarness.shared.collectButtons(in: rlHost)
        guard let rlRowBtn = rlButtons.first(where: { $0.textBag.contains(title) }) else {
            try ptkFail("Could not locate ReadingListRow button for '\(title)'")
        }
        let rlPressed = INV007HostHarness.shared.pressButton(rlRowBtn)
        try ptkAssert(rlPressed, "ReadingListRow press failed")
        try ptkAssert(winState.activeTab?.urlString == url, "ReadingListView did not navigate to '\(url)'")
        try ptkAssert(appState.readingList[0].isRead == true, "ReadingListView expected to mark opened item read")

        // Reset to unread & Start Page
        appState.readingList[0].isRead = false
        appState.navigateActiveTab(to: SafariumURL.startPage, in: winState)
        appState.settingsStore.startPageConfig = StartPageConfig(
            sectionOrder: [.readingList],
            enabledSections: [.readingList],
            backgroundPreset: .minimalSystem,
            showBackgroundImage: false
        )

        // 2) Open via StartPageView StartPageReadingListCard -> navigates, leaves isRead == false!
        let spHost = INV007HostHarness.shared.mount(StartPageView(appState: appState, windowState: winState), size: CGSize(width: 980, height: 760))
        let spButtons = INV007HostHarness.shared.collectButtons(in: spHost)
        guard let spCardBtn = spButtons.first(where: { $0.textBag.contains(title) && $0.frame.width >= 200 }) else {
            try ptkFail("Could not locate StartPageReadingListCard button for '\(title)'")
        }
        let spPressed = INV007HostHarness.shared.pressButton(spCardBtn)
        try ptkAssert(spPressed, "StartPageReadingListCard press failed")
        try ptkAssert(winState.activeTab?.urlString == url, "StartPageReadingListCard did not navigate to '\(url)'")
        try ptkAssert(
            appState.readingList[0].isRead == false,
            "StartPageReadingListCard unexpectedly marked item read; expected Clause B1 divergence on HEAD"
        )
        witnesses.append("B1[ReadingListView sets isRead=true vs StartPageReadingListCard leaves isRead=false for \(url)]")
    }

    // Witness B2: AppState.addToReadingList exact-string-only deduplication
    do {
        let env = INV007IsolatedEnv()
        defer { env.cleanup() }
        let appState = env.appState
        let variants = [
            "https://example.com/article",
            "https://example.com/article/",
            "https://Example.com/article",
            "https://example.com/article#section",
        ]
        for (i, u) in variants.enumerated() {
            appState.addToReadingList(title: "Variant \(i)", urlString: u)
        }
        try ptkAssert(
            appState.readingList.count == variants.count,
            "Expected exact-string dedup to retain all \(variants.count) canonical duplicates, got \(appState.readingList.count)"
        )
        witnesses.append("B2[addToReadingList inserted \(appState.readingList.count) entries for canonical equivalents]")
    }

    // Witness A1: SafariSearchSuggestionsOverlay records recent search from private window
    do {
        let env = INV007IsolatedEnv()
        defer {
            INV007HostHarness.shared.unmount()
            env.cleanup()
        }
        let appState = env.appState
        appState.settingsStore.settings.enableSmartSearchField = true
        appState.settingsStore.settings.includeSearchEngineSuggestions = true
        let privWin = appState.registerWindow(isPrivate: true, initialURL: SafariumURL.startPage)
        let secretQuery = "inv007PrivateSearchLeak"
        privWin.addressBarAnchorRect = CGRect(x: 200, y: 12, width: 420, height: 32)
        privWin.isAddressBarFocused = true
        privWin.addressBarDraftText = secretQuery

        let sugHost = INV007HostHarness.shared.mount(
            SafariSearchSuggestionsOverlay(appState: appState, windowState: privWin),
            size: CGSize(width: 900, height: 600)
        )
        let sugButtons = INV007HostHarness.shared.collectButtons(in: sugHost)
        guard let searchRow = sugButtons.first(where: { $0.textBag.contains(secretQuery) }) else {
            try ptkFail("Could not locate SafariSearchSuggestionsOverlay button for '\(secretQuery)'")
        }
        let pressed = INV007HostHarness.shared.pressButton(searchRow)
        try ptkAssert(pressed, "SafariSearchSuggestionsOverlay press failed")
        env.persistence.flushSync()
        try ptkAssert(
            appState.recentSearches.contains(where: { $0.query == secretQuery }),
            "Expected SafariSearchSuggestionsOverlay to leak private query into recentSearches on HEAD"
        )
        try ptkAssert(
            env.diskContents(for: AppState.recentSearchesFilename).contains(secretQuery),
            "Expected recent_searches.json to persist '\(secretQuery)'"
        )
        witnesses.append("A1[SafariSearchSuggestionsOverlay persisted private query '\(secretQuery)' to recent_searches.json]")
    }

    // Witness A2: Late didBlockTracker after private window/tab closes alongside a normal window
    do {
        let env = INV007IsolatedEnv()
        defer { env.cleanup() }
        let appState = env.appState
        _ = appState.registerWindow(isPrivate: false, initialURL: "https://normal.example")
        let privWin = appState.registerWindow(isPrivate: true, initialURL: "https://private-late-leak.example")
        guard let privHandle = privWin.tabs.first?.engineHandle else {
            try ptkFail("Private tab missing mock engine handle")
        }

        // While open, M2b guard prevents recording:
        appState.engine(
            env.engine,
            didBlockTracker: BrowserTrackerBlockEvent(
                tabHandle: privHandle,
                blockedHost: "tracker.example",
                blockedURL: "https://tracker.example/p.js",
                pageHost: "private-late-leak.example"
            )
        )
        try ptkAssert(appState.privacyStats.totalTrackersBlocked == 0, "M2b guard should suppress open private tab tracker events")

        // Close private window (removing privHandle from handleToLocation) while normal window remains:
        appState.unregisterWindow(privWin)
        appState.engine(
            env.engine,
            didBlockTracker: BrowserTrackerBlockEvent(
                tabHandle: privHandle,
                blockedHost: "tracker.example",
                blockedURL: "https://tracker.example/p.js",
                pageHost: "private-late-leak.example"
            )
        )
        env.persistence.flushSync()
        try ptkAssert(
            appState.privacyStats.totalTrackersBlocked == 1
                && env.diskContents(for: AppState.privacyStatsFilename).contains("private-late-leak.example"),
            "Expected late didBlockTracker after private window close to leak pageHost into privacy_stats.json on HEAD"
        )
        witnesses.append("A2[late didBlockTracker after unregisterWindow(privWin) leaked pageHost='private-late-leak.example' into privacy_stats.json]")
    }

    return witnesses.joined(separator: "; ")
}

// MARK: - Shard Registration

@MainActor
final class INV_007_Shard: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-007",
            title: "Private Browsing Isolation & Reading List Consistency",
            verify: { prng in
                try verifyClauseACoreIsolationOnHead(prng: &prng)
                return try reproduceHeadCounterexamples()
            }
        )
    }
}
