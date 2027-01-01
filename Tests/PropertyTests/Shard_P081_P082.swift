import AppKit
import Foundation

// MARK: - Private Test Doubles & Helpers (Scoped to Shard_P081_P082)

@MainActor
private enum P081HostSpy {
    static var selectTabCalls: [(browserId: Int64, tabId: Int64)] = []
    static var synchronousSelectCount: Int = 0
    static var inShowTabCallStack: Bool = false
    static var inOnTabActivatedCallStack: Bool = false

    static func reset() {
        selectTabCalls.removeAll(keepingCapacity: true)
        synchronousSelectCount = 0
        inShowTabCallStack = false
        inOnTabActivatedCallStack = false
    }

    #if SAFARIUM_NATIVE_FRAMEWORK
    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        api.select_tab = { browserId, tabId in
            MainActor.assumeIsolated {
                P081HostSpy.selectTabCalls.append((browserId: browserId, tabId: tabId))
                if P081HostSpy.inShowTabCallStack || P081HostSpy.inOnTabActivatedCallStack {
                    P081HostSpy.synchronousSelectCount += 1
                }
            }
        }
        return api
    }
    #endif
}

@MainActor
private enum P082HostSpy {
    static var nextTabId: Int64 = 500
    static var createTabCallCount: Int = 0
    static var observedIsCreatingFlags: [Bool] = []
    #if SAFARIUM_NATIVE_FRAMEWORK
    static var uiAPI = SafariumUIAPI()
    static weak var adapter: NativeChromiumEngineAdapter?
    #endif

    static func reset(startingTabId: Int64 = 500) {
        nextTabId = startingTabId
        createTabCallCount = 0
        observedIsCreatingFlags.removeAll(keepingCapacity: true)
        #if SAFARIUM_NATIVE_FRAMEWORK
        uiAPI = SafariumUIAPI()
        adapter = nil
        #endif
    }

    #if SAFARIUM_NATIVE_FRAMEWORK
    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        api.create_tab = { browserId, initialURLPtr, select, insertIndex in
            MainActor.assumeIsolated {
                P082HostSpy.createTabCallCount += 1
                P082HostSpy.observedIsCreatingFlags.append(
                    P082HostSpy.adapter?.isCreatingEngineTabFromSwift ?? false
                )
                let newTabId = P082HostSpy.nextTabId
                P082HostSpy.nextTabId += 1
                let idx: Int32 = insertIndex >= 0 ? insertIndex : 0
                // Synchronously re-enter SafariumNativeUIController.onTabInserted mid-create_tab
                P082HostSpy.uiAPI.on_tab_inserted?(
                    P082HostSpy.uiAPI.user_data,
                    browserId,
                    newTabId,
                    idx,
                    select,
                    false,
                    initialURLPtr
                )
                return newTabId
            }
        }
        return api
    }
    #endif
}

private final class P082PreFixMockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    var onSynchronousCreateTab: ((_ url: String) -> BrowserTabHandle)?
    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let url = initialURL ?? "about:blank"
        if let hook = onSynchronousCreateTab {
            let h = hook(url)
            let v = views[h] ?? NSView(frame: frame)
            views[h] = v
            return (h, v)
        }
        let h = BrowserTabHandle()
        let v = NSView(frame: frame)
        views[h] = v
        return (h, v)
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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) { completion?() }
}

@MainActor
private func flushMainQueue() {
    var flushed = false
    DispatchQueue.main.async {
        flushed = true
    }
    let deadline = Date(timeIntervalSinceNow: 0.25)
    while !flushed && Date() < deadline {
        CFRunLoopRunInMode(.defaultMode, 0.002, true)
    }
}

private struct P081Sample {
    let browserId: Int64
    let tabIdA: Int64
    let tabIdB: Int64
    let tabIdC: Int64
    let extraSwitchCount: Int
    let verifyEntryPoint: Bool
}

private struct P082Sample {
    let browserId: Int64
    let startingTabId: Int64
    let isPrivate: Bool
    let extraStartTabsBefore: Int
    let extraStartTabsAfter: Int
    let targetURL: String
    let secondURL: String
    let alsoTestCreateTab: Bool
}

@MainActor
private func p081Generate(_ prng: inout SplitMix64, _ trial: Int) -> P081Sample {
    let bId = Int64(prng.nextInt(in: 1...500))
    let base = Int64(1000 + trial * 10 + prng.nextInt(in: 0...5))
    return P081Sample(
        browserId: bId,
        tabIdA: base,
        tabIdB: base + 1,
        tabIdC: base + 2,
        extraSwitchCount: prng.nextInt(in: 0...4),
        verifyEntryPoint: trial < 10
    )
}

@MainActor
private func p082Generate(_ prng: inout SplitMix64, _ trial: Int) -> P082Sample {
    let host = prng.nextHostName(includeIPs: false, includeLocal: false)
    let slug = prng.nextASCIIString(minLength: 3, maxLength: 10)
    let slug2 = prng.nextASCIIString(minLength: 3, maxLength: 10)
    return P082Sample(
        browserId: Int64(prng.nextInt(in: 1...400)),
        startingTabId: Int64(500 + trial * 10 + prng.nextInt(in: 0...5)),
        isPrivate: trial % 2 == 1 ? true : prng.nextBool(probability: 0.35),
        extraStartTabsBefore: prng.nextInt(in: 0...2),
        extraStartTabsAfter: prng.nextInt(in: 0...2),
        targetURL: "https://\(host)/\(slug)",
        secondURL: "https://\(host)/\(slug2)",
        alsoTestCreateTab: trial % 2 == 0 || prng.nextBool(probability: 0.5)
    )
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private func extractControllerParts(
    from uiAPI: SafariumUIAPI
) throws -> (appState: AppState, adapter: NativeChromiumEngineAdapter) {
    guard let userData = uiAPI.user_data else {
        try ptkFail("SafariumUIEntryPoint returned nil user_data")
    }
    let ctrlObj = Unmanaged<AnyObject>.fromOpaque(userData).takeUnretainedValue()
    var foundAppState: AppState?
    var foundAdapter: NativeChromiumEngineAdapter?
    for child in Mirror(reflecting: ctrlObj).children {
        if let app = child.value as? AppState {
            foundAppState = app
        } else if let eng = child.value as? NativeChromiumEngineAdapter {
            foundAdapter = eng
        }
    }
    guard let appState = foundAppState, let adapter = foundAdapter else {
        try ptkFail("Failed to resolve AppState/NativeChromiumEngineAdapter from SafariumNativeUIController")
    }
    return (appState, adapter)
}
#endif

@MainActor
private func runP081Head(_ sample: P081Sample) throws {
    #if SAFARIUM_NATIVE_FRAMEWORK
    P081HostSpy.reset()
    let hostAPI = P081HostSpy.makeHostAPI()
    let adapter = NativeChromiumEngineAdapter(hostAPI: hostAPI)
    adapter.activeBrowserId = sample.browserId
    defer { adapter.shutdown() }

    let (handleA, _) = adapter.registerHostTab(browserId: sample.browserId, tabId: sample.tabIdA, initialURL: "https://example.com/a")
    let (handleB, _) = adapter.registerHostTab(browserId: sample.browserId, tabId: sample.tabIdB, initialURL: "https://example.com/b")
    let (handleC, _) = adapter.registerHostTab(browserId: sample.browserId, tabId: sample.tabIdC, initialURL: "https://example.com/c")
    adapter.activeHostTabIdByBrowser[sample.browserId] = sample.tabIdC

    // 1. showTab must issue 0 synchronous select_tab calls, then flush asynchronously.
    P081HostSpy.inShowTabCallStack = true
    adapter.showTab(handleA)
    P081HostSpy.inShowTabCallStack = false
    try ptkAssert(
        P081HostSpy.synchronousSelectCount == 0 && P081HostSpy.selectTabCalls.isEmpty,
        "BUG-081: showTab issued synchronous hostAPI.select_tab inside call stack"
    )
    flushMainQueue()
    try ptkAssert(
        P081HostSpy.selectTabCalls.count == 1
            && P081HostSpy.selectTabCalls[0] == (sample.browserId, sample.tabIdA),
        "BUG-081: expected async select_tab(\(sample.browserId), \(sample.tabIdA)), got \(P081HostSpy.selectTabCalls)"
    )
    try ptkAssert(
        adapter.activeHostTabIdByBrowser[sample.browserId] == sample.tabIdA,
        "BUG-081: activeHostTabIdByBrowser not updated to \(sample.tabIdA)"
    )

    // 2. Redundant showTab when already active must issue 0 select_tab calls.
    P081HostSpy.reset()
    P081HostSpy.inShowTabCallStack = true
    adapter.showTab(handleA)
    P081HostSpy.inShowTabCallStack = false
    flushMainQueue()
    try ptkAssert(
        P081HostSpy.selectTabCalls.isEmpty,
        "BUG-081: redundant showTab on already-active tabId \(sample.tabIdA) issued select_tab"
    )

    // 3. showTab while isSyncingFromHost == true must issue 0 select_tab calls.
    P081HostSpy.reset()
    adapter.isSyncingFromHost = true
    P081HostSpy.inShowTabCallStack = true
    adapter.showTab(handleB)
    adapter.showTab(handleC)
    P081HostSpy.inShowTabCallStack = false
    adapter.isSyncingFromHost = false
    flushMainQueue()
    try ptkAssert(
        P081HostSpy.selectTabCalls.isEmpty,
        "BUG-081: showTab issued select_tab while isSyncingFromHost == true"
    )

    // 4. Consecutive showTab(A); showTab(B) (INV-010): 0 sync calls, superseded A skipped, only final B flushed.
    P081HostSpy.reset()
    adapter.activeHostTabIdByBrowser[sample.browserId] = sample.tabIdC
    P081HostSpy.inShowTabCallStack = true
    for i in 0..<sample.extraSwitchCount {
        adapter.showTab(i % 2 == 0 ? handleA : handleB)
    }
    adapter.showTab(handleA)
    adapter.showTab(handleB)
    P081HostSpy.inShowTabCallStack = false
    try ptkAssert(
        P081HostSpy.synchronousSelectCount == 0 && P081HostSpy.selectTabCalls.isEmpty,
        "BUG-081 (INV-010): consecutive showTab(A); showTab(B) issued synchronous select_tab"
    )
    flushMainQueue()
    try ptkAssert(
        P081HostSpy.selectTabCalls.count == 1
            && P081HostSpy.selectTabCalls[0] == (sample.browserId, sample.tabIdB),
        "BUG-081 (INV-010): expected only final target (\(sample.browserId), \(sample.tabIdB)), got \(P081HostSpy.selectTabCalls)"
    )

    // 5. Unregistering a pending tab before main-queue flush cancels stale select_tab and clears activeHostTabIdByBrowser.
    P081HostSpy.reset()
    adapter.showTab(handleC)
    _ = adapter.unregisterHostTab(tabId: sample.tabIdC)
    flushMainQueue()
    try ptkAssert(
        P081HostSpy.selectTabCalls.isEmpty,
        "BUG-081: stale showTab fired select_tab after unregisterHostTab"
    )
    _ = adapter.unregisterHostTab(tabId: sample.tabIdB)
    try ptkAssert(
        adapter.activeHostTabIdByBrowser[sample.browserId] == nil,
        "BUG-081: unregisterHostTab of active tab must clear activeHostTabIdByBrowser"
    )

    // 6. Drive SafariumUIEntryPoint.on_tab_activated & on_browser_closing to verify zero re-entrancy.
    if sample.verifyEntryPoint {
        _ = NSApplication.shared
        let win = NSWindow(
            contentRect: NSRect(x: -16000, y: -16000, width: 960, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        P081HostSpy.reset()
        var epHostAPI = P081HostSpy.makeHostAPI()
        var epUIAPI = SafariumUIAPI()
        let ok = SafariumUIEntryPoint(&epHostAPI, &epUIAPI)
        try ptkAssert(ok, "SafariumUIEntryPoint returned false")
        let (_, epAdapter) = try extractControllerParts(from: epUIAPI)
        defer {
            epUIAPI.on_browser_closing?(epUIAPI.user_data, sample.browserId)
            epUIAPI.on_shutdown?(epUIAPI.user_data)
            flushMainQueue()
            win.contentView = nil
            win.close()
        }

        epUIAPI.on_browser_created?(
            epUIAPI.user_data,
            sample.browserId,
            Unmanaged.passUnretained(win).toOpaque(),
            false
        )
        "https://example.com/1".withCString { u1 in
            epUIAPI.on_tab_inserted?(epUIAPI.user_data, sample.browserId, sample.tabIdA, 0, true, false, u1)
        }
        "https://example.com/2".withCString { u2 in
            epUIAPI.on_tab_inserted?(epUIAPI.user_data, sample.browserId, sample.tabIdB, 1, false, false, u2)
        }
        P081HostSpy.reset()
        P081HostSpy.inOnTabActivatedCallStack = true
        epUIAPI.on_tab_activated?(epUIAPI.user_data, sample.browserId, sample.tabIdA, sample.tabIdB, 1)
        P081HostSpy.inOnTabActivatedCallStack = false
        flushMainQueue()

        try ptkAssert(
            P081HostSpy.synchronousSelectCount == 0 && P081HostSpy.selectTabCalls.isEmpty,
            "BUG-081: on_tab_activated re-entered hostAPI.select_tab"
        )
        try ptkAssert(
            epAdapter.activeHostTabIdByBrowser[sample.browserId] == sample.tabIdB,
            "BUG-081: on_tab_activated did not update activeHostTabIdByBrowser"
        )
    }
    #else
    _ = sample
    #endif
}

/// Models `3e8fb53~1` pre-fix behavior where `onTabActivated` triggered `showTab`
/// which synchronously invoked `hostAPI.select_tab(bId, tabId)` without async dispatch
/// or `activeHostTabIdByBrowser` deduplication.
@MainActor
private func runP081Prefix(_ sample: P081Sample) throws {
    #if SAFARIUM_NATIVE_FRAMEWORK
    P081HostSpy.reset()
    let hostAPI = P081HostSpy.makeHostAPI()

    let preFixShowTab: (Int64, Int64) -> Void = { bId, tabId in
        P081HostSpy.inShowTabCallStack = true
        hostAPI.select_tab?(bId, tabId)
        P081HostSpy.inShowTabCallStack = false
    }

    let preFixOnTabActivated: (Int64, Int64) -> Void = { bId, newTabId in
        P081HostSpy.inOnTabActivatedCallStack = true
        // Pre-fix 3e8fb53~1: SwiftUI/tab-selection update inside onTabActivated synchronously called hostAPI.select_tab
        preFixShowTab(bId, newTabId)
        P081HostSpy.inOnTabActivatedCallStack = false
    }

    preFixOnTabActivated(sample.browserId, sample.tabIdB)
    try ptkAssert(
        P081HostSpy.synchronousSelectCount == 0,
        "BUG-081 prefix (3e8fb53~1): synchronous hostAPI.select_tab inside onTabActivated causes TabStripModel SIGABRT re-entrancy (count=\(P081HostSpy.synchronousSelectCount))"
    )
    #else
    try ptkFail("BUG-081 prefix (3e8fb53~1): synchronous hostAPI.select_tab inside onTabActivated")
    #endif
}

@MainActor
private func runP082Head(_ sample: P082Sample) throws {
    #if SAFARIUM_NATIVE_FRAMEWORK
    _ = NSApplication.shared
    let win = NSWindow(
        contentRect: NSRect(x: -16000, y: -16000, width: 1000, height: 700),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false

    P082HostSpy.reset(startingTabId: sample.startingTabId)
    var hostAPI = P082HostSpy.makeHostAPI()
    var uiAPI = SafariumUIAPI()

    let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
    try ptkAssert(ok, "SafariumUIEntryPoint returned false")
    P082HostSpy.uiAPI = uiAPI
    let (appState, adapter) = try extractControllerParts(from: uiAPI)
    P082HostSpy.adapter = adapter

    defer {
        uiAPI.on_browser_closing?(uiAPI.user_data, sample.browserId)
        uiAPI.on_shutdown?(uiAPI.user_data)
        flushMainQueue()
        P082HostSpy.reset()
        win.contentView = nil
        win.close()
    }

    uiAPI.on_browser_created?(
        uiAPI.user_data,
        sample.browserId,
        Unmanaged.passUnretained(win).toOpaque(),
        sample.isPrivate
    )
    guard let windowState = appState.activeWindow ?? appState.windows.first else {
        try ptkFail("SafariumUIEntryPoint.on_browser_created did not register a BrowserWindowState")
    }

    for _ in 0..<sample.extraStartTabsBefore {
        _ = appState.createTab(in: windowState, urlString: SafariumURL.startPage, select: false)
    }
    guard let startTab = appState.createTab(in: windowState, urlString: SafariumURL.startPage, select: true) else {
        try ptkFail("Failed to create Start Page tab")
    }
    for _ in 0..<sample.extraStartTabsAfter {
        _ = appState.createTab(in: windowState, urlString: SafariumURL.startPage, select: false)
    }

    try ptkAssert(
        startTab.engineHandle == nil && startTab.isStartPage,
        "Start Page tab must start with engineHandle == nil"
    )
    let countBeforeNavigate = windowState.tabs.count

    // Drive AppState.navigate on the Start Page tab while mock create_tab synchronously invokes on_tab_inserted mid-call.
    appState.navigate(tabId: startTab.id, to: sample.targetURL, in: windowState)

    try ptkAssert(
        P082HostSpy.createTabCallCount == 1,
        "BUG-082: expected exactly 1 create_tab call, got \(P082HostSpy.createTabCallCount)"
    )
    try ptkAssert(
        P082HostSpy.observedIsCreatingFlags == [true],
        "BUG-082: isCreatingEngineTabFromSwift must be true mid-create_tab when onTabInserted fires (observed=\(P082HostSpy.observedIsCreatingFlags))"
    )
    try ptkAssert(
        !adapter.isCreatingEngineTabFromSwift,
        "BUG-082: isCreatingEngineTabFromSwift must reset to false after createTab returns"
    )
    try ptkAssert(
        windowState.tabs.count == countBeforeNavigate,
        "BUG-082: Start Page navigate double-incremented windowState.tabs.count (\(countBeforeNavigate) -> \(windowState.tabs.count))"
    )
    guard let updatedTab = windowState.tabs.first(where: { $0.id == startTab.id }),
          let boundHandle = updatedTab.engineHandle else {
        try ptkFail("BUG-082: Start Page tab did not bind an engineHandle after navigate")
    }
    try ptkAssert(
        adapter.tabId(for: boundHandle) != nil,
        "BUG-082: bound engineHandle missing from NativeChromiumEngineAdapter"
    )
    let matchingHandleCount = windowState.tabs.filter { $0.engineHandle == boundHandle }.count
    try ptkAssert(
        matchingHandleCount == 1,
        "BUG-082: duplicate TabItem shares engineHandle \(boundHandle) (count=\(matchingHandleCount))"
    )

    if sample.alsoTestCreateTab {
        let countBeforeCreate = windowState.tabs.count
        let newTab = appState.createTab(in: windowState, urlString: sample.secondURL, select: true)
        try ptkAssert(
            windowState.tabs.count == countBeforeCreate + 1,
            "BUG-082: AppState.createTab expected +1 tab, got \(windowState.tabs.count - countBeforeCreate)"
        )
        try ptkAssert(
            newTab?.engineHandle != nil && P082HostSpy.observedIsCreatingFlags.last == true,
            "BUG-082: AppState.createTab did not guard synchronous onTabInserted with isCreatingEngineTabFromSwift"
        )
    }
    #else
    _ = sample
    #endif
}

/// Models `3e8fb53~1` pre-fix behavior without the `isCreatingEngineTabFromSwift` guard:
/// `hostAPI.create_tab` synchronously fires `onTabInserted` before returning `newTabId`,
/// causing `onTabInserted` to append a duplicate `TabItem` alongside the Start Page tab.
@MainActor
private func runP082Prefix(_ sample: P082Sample) throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p082_prefix_\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let mockEngine = P082PreFixMockEngine()
    let appState = AppState(engine: mockEngine, settingsStore: settingsStore, persistence: persistence)
    let win = BrowserWindowState(isPrivate: true, appState: appState)
    appState.windows.append(win)
    appState.activeWindowId = win.id
    defer { appState.unregisterWindow(win) }

    guard let startTab = appState.createTab(in: win, urlString: SafariumURL.startPage, select: true) else {
        try ptkFail("Failed to create Start Page tab in prefix harness")
    }
    let countBeforeNavigate = win.tabs.count

    // 3e8fb53~1 pre-fix onTabInserted without `if adapter.isCreatingEngineTabFromSwift { return }`
    mockEngine.onSynchronousCreateTab = { url in
        let handle = BrowserTabHandle()
        if !win.tabs.contains(where: { $0.engineHandle == handle }) {
            let dupTab = TabItem(
                engineHandle: handle,
                urlString: url,
                title: SafariumURL.displayDomain(for: url),
                isPinned: false,
                isPrivate: win.isPrivate,
                groupId: win.selectedTabGroupId
            )
            win.tabs.append(dupTab)
            appState.registerNativeEngineHandle(handle, windowId: win.id, tabId: dupTab.id)
        }
        return handle
    }

    appState.navigate(tabId: startTab.id, to: sample.targetURL, in: win)
    try ptkAssert(
        win.tabs.count == countBeforeNavigate,
        "BUG-082 prefix (3e8fb53~1): synchronous onTabInserted without isCreatingEngineTabFromSwift guard inserted duplicate tab (\(countBeforeNavigate) -> \(win.tabs.count))"
    )
}

// MARK: - Auto-Discovered Shard

@MainActor
public final class Shard_P081_P082: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-081",
            propId: "P081",
            title: "Eliminate TabStripModel SIGABRT re-entrancy on showTab",
            commit: "3e8fb53",
            trials: 50,
            generate: p081Generate,
            describe: { s in
                "browserId=\(s.browserId) tabs=(\(s.tabIdA),\(s.tabIdB),\(s.tabIdC)) extra=\(s.extraSwitchCount)"
            },
            head: runP081Head,
            prefix: runP081Prefix
        )

        registry.registerForAll(
            bugId: "BUG-082",
            propId: "P082",
            title: "Start Page duplicate tab prevention on synchronous onTabInserted",
            commit: "3e8fb53",
            trials: 20,
            generate: p082Generate,
            describe: { s in
                "browserId=\(s.browserId) startTabId=\(s.startingTabId) private=\(s.isPrivate) target=\(s.targetURL)"
            },
            head: runP082Head,
            prefix: runP082Prefix
        )
    }
}
