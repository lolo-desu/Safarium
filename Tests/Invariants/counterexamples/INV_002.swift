import AppKit
import Foundation

// MARK: - Private Stateful Mock Chromium Host (Models TabStripModel per SafariumBrowserId)

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private final class INV002MockChromiumHost {
    struct CreateTabCall {
        let browserId: SafariumBrowserId
        let url: String
        let select: Bool
        let insertIndex: Int32
        let assignedTabId: SafariumTabId
    }

    var nextTabId: SafariumTabId = 100
    var tabStripByBrowser: [SafariumBrowserId: [SafariumTabId]] = [:]
    var createTabCalls: [CreateTabCall] = []
    var moveTabCalls: [(browserId: SafariumBrowserId, tabId: SafariumTabId, toIndex: Int32)] = []
    var setTabPinnedCalls: [(browserId: SafariumBrowserId, tabId: SafariumTabId, pinned: Bool)] = []
    var attachedViewsByBrowser: [SafariumBrowserId: NSView] = [:]
    var uiAPI: SafariumUIAPI?

    static weak var activeInstance: INV002MockChromiumHost?

    func makeHostAPI() -> SafariumHostAPI {
        Self.activeInstance = self
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)

        api.attach_ui_view = { browserId, nsViewPtr in
            MainActor.assumeIsolated {
                guard let host = INV002MockChromiumHost.activeInstance, let nsViewPtr else { return }
                let view = Unmanaged<NSView>.fromOpaque(nsViewPtr).takeUnretainedValue()
                host.attachedViewsByBrowser[browserId] = view
            }
        }

        api.create_tab = { browserId, urlPtr, select, insertIndex in
            MainActor.assumeIsolated {
                guard let host = INV002MockChromiumHost.activeInstance else { return 0 }
                let url = urlPtr.map { String(cString: $0) } ?? ""
                host.nextTabId += 1
                let tabId = host.nextTabId
                var list = host.tabStripByBrowser[browserId] ?? []
                let actualIndex: Int
                if insertIndex >= 0 && Int(insertIndex) < list.count {
                    actualIndex = Int(insertIndex)
                    list.insert(tabId, at: actualIndex)
                } else {
                    actualIndex = list.count
                    list.append(tabId)
                }
                host.tabStripByBrowser[browserId] = list
                host.createTabCalls.append(
                    CreateTabCall(
                        browserId: browserId,
                        url: url,
                        select: select,
                        insertIndex: insertIndex,
                        assignedTabId: tabId
                    )
                )
                if let ui = host.uiAPI, let onInserted = ui.on_tab_inserted {
                    url.withCString { cURL in
                        onInserted(ui.user_data, browserId, tabId, Int32(actualIndex), select, false, cURL)
                    }
                }
                return tabId
            }
        }

        api.select_tab = { _, _ in }

        api.close_tab = { browserId, tabId in
            MainActor.assumeIsolated {
                guard let host = INV002MockChromiumHost.activeInstance else { return }
                host.tabStripByBrowser[browserId]?.removeAll { $0 == tabId }
            }
        }

        api.move_tab = { browserId, tabId, toIndex in
            MainActor.assumeIsolated {
                guard let host = INV002MockChromiumHost.activeInstance else { return }
                host.moveTabCalls.append((browserId, tabId, toIndex))
                guard var list = host.tabStripByBrowser[browserId],
                      let fromIdx = list.firstIndex(of: tabId) else { return }
                list.remove(at: fromIdx)
                let clamped = max(0, min(Int(toIndex), list.count))
                list.insert(tabId, at: clamped)
                host.tabStripByBrowser[browserId] = list
            }
        }

        api.set_tab_pinned = { browserId, tabId, pinned in
            MainActor.assumeIsolated {
                guard let host = INV002MockChromiumHost.activeInstance else { return }
                host.setTabPinnedCalls.append((browserId, tabId, pinned))
            }
        }

        api.navigate = { _, _ in }
        return api
    }
}

@MainActor
private func inv002MakeIsolatedAppEnv(
    host: INV002MockChromiumHost
) -> (appState: AppState, adapter: NativeChromiumEngineAdapter, persistence: PersistenceManager, tempDir: URL) {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_inv002_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    settingsStore.settings = BrowserSettings()
    settingsStore.settings.newWindowOpensWith = .startPage
    settingsStore.settings.newTabOpensWith = .startPage
    let adapter = NativeChromiumEngineAdapter(hostAPI: host.makeHostAPI())
    let appState = AppState(engine: adapter, settingsStore: settingsStore, persistence: persistence)
    return (appState, adapter, persistence, tempDir)
}

@MainActor
private func inv002ExtractHostStates(from hostView: NSView) -> (appState: AppState?, windowState: BrowserWindowState?) {
    var appState: AppState?
    var windowState: BrowserWindowState?
    for child in Mirror(reflecting: hostView).children {
        if child.label == "appState", let a = child.value as? AppState {
            appState = a
        } else if child.label == "windowState", let w = child.value as? BrowserWindowState {
            windowState = w
        }
    }
    return (appState, windowState)
}

@MainActor
private func inv002MakeOffscreenWindow() -> NSWindow {
    _ = NSApplication.shared
    let win = NSWindow(
        contentRect: NSRect(x: -16000, y: -16000, width: 960, height: 640),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false
    return win
}

@MainActor
private func inv002ProbeHandleToLocation(
    appState: AppState,
    adapter: NativeChromiumEngineAdapter,
    handle: BrowserTabHandle,
    probeTitle: String
) {
    let nav = BrowserNavigationState(
        urlString: "https://probe.invalid/",
        title: probeTitle,
        isLoading: false,
        loadingProgress: 1.0,
        isHTTPS: true
    )
    appState.engine(adapter, didUpdateNavigationState: nav, for: handle)
}

// MARK: - Counterexample Witnesses

@MainActor
private func inv002Witness1LazyStartPageNavigate() throws -> String {
    let host = INV002MockChromiumHost()
    let env = inv002MakeIsolatedAppEnv(host: host)
    defer {
        env.adapter.shutdown()
        env.persistence.flushSync()
        try? FileManager.default.removeItem(at: env.tempDir)
        INV002MockChromiumHost.activeInstance = nil
    }

    let browserId: SafariumBrowserId = 1
    env.adapter.activeBrowserId = browserId
    host.tabStripByBrowser[browserId] = []

    // 1. Window opens with lazy Start Page tab at index 0 (engineHandle == nil).
    let win = env.appState.registerWindow(isPrivate: true, initialURL: SafariumURL.startPage)
    guard let tab0 = win.tabs.first else {
        try ptkFail("registerWindow failed to create initial Start Page tab")
    }
    try ptkAssert(tab0.engineHandle == nil, "Expected lazy Start Page tab to have nil engineHandle")

    // 2. Second tab navigates immediately to a real URL, becoming Chromium TabStripModel[0].
    guard let tab1 = env.appState.createTab(in: win, urlString: "https://second.example", select: false),
          let h1 = tab1.engineHandle,
          let id1 = env.adapter.tabId(for: h1) else {
        try ptkFail("Failed to create second real tab")
    }

    // 3. Navigate the lazy Start Page tab at win.tabs[0]: AppState lazily creates Chromium tab with insert_index: -1.
    env.appState.navigate(tabId: tab0.id, to: "https://first.example", in: win)
    guard let h0 = win.tabs[0].engineHandle, let id0 = env.adapter.tabId(for: h0) else {
        try ptkFail("Expected navigate on lazy Start Page tab to allocate an engineHandle")
    }
    guard let lastCall = host.createTabCalls.last else {
        try ptkFail("Expected hostAPI.create_tab to be called")
    }

    let swiftTabOrder = win.tabs.compactMap { $0.engineHandle.flatMap { env.adapter.tabId(for: $0) } }
    let chromiumTabOrder = host.tabStripByBrowser[browserId] ?? []

    try ptkAssert(
        lastCall.insertIndex == -1,
        "Expected NativeChromiumEngineAdapter.createTab to pass insert_index=-1, got \(lastCall.insertIndex)"
    )
    try ptkAssert(
        swiftTabOrder != chromiumTabOrder,
        "Expected Swift order \(swiftTabOrder) to diverge from Chromium TabStripModel \(chromiumTabOrder)"
    )
    return "CE1(lazyStartPageNavigate): insert_index=\(lastCall.insertIndex), swiftOrder=\(swiftTabOrder), chromiumTabStrip=\(chromiumTabOrder) (tab0=\(id0), tab1=\(id1))"
}

@MainActor
private func inv002Witness2CreateTabAfterTabId() throws -> String {
    let host = INV002MockChromiumHost()
    let env = inv002MakeIsolatedAppEnv(host: host)
    defer {
        env.adapter.shutdown()
        env.persistence.flushSync()
        try? FileManager.default.removeItem(at: env.tempDir)
        INV002MockChromiumHost.activeInstance = nil
    }

    let browserId: SafariumBrowserId = 1
    env.adapter.activeBrowserId = browserId
    host.tabStripByBrowser[browserId] = []

    let win = env.appState.registerWindow(isPrivate: true, initialURL: "https://alpha.example")
    guard let tabA = win.tabs.first,
          let tabB = env.appState.createTab(in: win, urlString: "https://beta.example", select: false) else {
        try ptkFail("Failed to create initial tabs")
    }

    // Insert mid-array after tabA in Swift while NativeChromiumEngineAdapter hardcodes insert_index: -1.
    guard let tabMid = env.appState.createTab(
        in: win,
        urlString: "https://middle.example",
        select: true,
        afterTabId: tabA.id
    ) else {
        try ptkFail("createTab(afterTabId:) returned nil")
    }
    guard let lastCall = host.createTabCalls.last else {
        try ptkFail("Missing create_tab call")
    }

    let swiftIds = win.tabs.compactMap { $0.engineHandle.flatMap { env.adapter.tabId(for: $0) } }
    let chromiumIds = host.tabStripByBrowser[browserId] ?? []

    try ptkAssert(win.tabs.map(\.id) == [tabA.id, tabMid.id, tabB.id], "Expected Swift to insert tabMid at index 1")
    try ptkAssert(lastCall.insertIndex == -1, "Expected create_tab insert_index == -1, got \(lastCall.insertIndex)")
    try ptkAssert(
        swiftIds != chromiumIds,
        "Expected Swift order \(swiftIds) != Chromium TabStripModel \(chromiumIds)"
    )
    return "CE2(createTabAfterTabId): insert_index=\(lastCall.insertIndex), swiftOrder=\(swiftIds), chromiumTabStrip=\(chromiumIds)"
}

@MainActor
private func inv002Witness3NonActiveWindowUsesActiveBrowserId() throws -> String {
    let host = INV002MockChromiumHost()
    let env = inv002MakeIsolatedAppEnv(host: host)
    defer {
        env.adapter.shutdown()
        env.persistence.flushSync()
        try? FileManager.default.removeItem(at: env.tempDir)
        INV002MockChromiumHost.activeInstance = nil
    }

    let browser1: SafariumBrowserId = 1
    let browser2: SafariumBrowserId = 2
    host.tabStripByBrowser[browser1] = []
    host.tabStripByBrowser[browser2] = []

    env.adapter.activeBrowserId = browser1
    let win1 = env.appState.registerWindow(isPrivate: true, initialURL: "https://win1.example")

    env.adapter.activeBrowserId = browser2
    let win2 = env.appState.registerWindow(isPrivate: true, initialURL: "https://win2.example")
    try ptkAssert(env.appState.activeWindowId == win2.id, "Expected win2 to be activeWindow")

    // Create a tab explicitly in non-active win1 while adapter.activeBrowserId == 2.
    guard let leakedTab = env.appState.createTab(in: win1, urlString: "https://leaked-to-b2.example", select: true),
          let leakedHandle = leakedTab.engineHandle,
          let leakedTabId = env.adapter.tabId(for: leakedHandle),
          let ownerBrowserId = env.adapter.browserId(forTabId: leakedTabId) else {
        try ptkFail("Failed to create tab in non-active window")
    }

    // Prove AppState.handleToLocation binds leakedHandle to win1 while Chromium created it in browser2.
    inv002ProbeHandleToLocation(appState: env.appState, adapter: env.adapter, handle: leakedHandle, probeTitle: "ProbeWin1")
    let updatedTitle = win1.tabs.first(where: { $0.id == leakedTab.id })?.title

    try ptkAssert(ownerBrowserId == browser2, "Expected adapter to bind tabId \(leakedTabId) to activeBrowserId=\(browser2), got \(ownerBrowserId)")
    try ptkAssert(updatedTitle == "ProbeWin1", "Expected AppState.handleToLocation to route handle to win1")
    try ptkAssert((host.tabStripByBrowser[browser2] ?? []).contains(leakedTabId), "Expected leakedTabId in browser2 TabStripModel")
    try ptkAssert(!(host.tabStripByBrowser[browser1] ?? []).contains(leakedTabId), "Expected leakedTabId absent from browser1 TabStripModel")

    return "CE3(nonActiveWindowCreateTab): tab in win1 bound to handle=\(leakedHandle.id) -> hostTabId=\(leakedTabId) in activeBrowserId=\(ownerBrowserId) (b1=\(host.tabStripByBrowser[browser1] ?? []), b2=\(host.tabStripByBrowser[browser2] ?? []))"
}

@MainActor
private func inv002Witness4OnTabRemovedBreaksHandleToLocationBijection() throws -> String {
    _ = NSApplication.shared
    let savedMainMenu = NSApp.mainMenu
    let savedAppearance = NSApp.appearance
    defer {
        NSApp.mainMenu = savedMainMenu
        NSApp.appearance = savedAppearance
    }

    let host = INV002MockChromiumHost()
    var hostAPI = host.makeHostAPI()
    var uiAPI = SafariumUIAPI()
    let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
    try ptkAssert(ok, "SafariumUIEntryPoint returned false")
    host.uiAPI = uiAPI

    let nsWin1 = inv002MakeOffscreenWindow()
    let nsWin2 = inv002MakeOffscreenWindow()
    let b1: SafariumBrowserId = 1
    let b2: SafariumBrowserId = 2
    host.tabStripByBrowser[b1] = []
    host.tabStripByBrowser[b2] = []

    var closedBrowsers = false
    defer {
        if !closedBrowsers {
            uiAPI.on_browser_closing?(uiAPI.user_data, b2)
            uiAPI.on_browser_closing?(uiAPI.user_data, b1)
            uiAPI.on_shutdown?(uiAPI.user_data)
        }
        INV002MockChromiumHost.activeInstance = nil
    }

    // Use isPrivate: true so navigation state probes never touch disk history.json.
    uiAPI.on_browser_created?(uiAPI.user_data, b1, Unmanaged.passUnretained(nsWin1).toOpaque(), true)
    host.nextTabId += 1
    let b1InitTab = host.nextTabId
    host.tabStripByBrowser[b1] = [b1InitTab]
    "https://win1.example".withCString { cURL in
        uiAPI.on_tab_inserted?(uiAPI.user_data, b1, b1InitTab, 0, true, false, cURL)
    }

    uiAPI.on_browser_created?(uiAPI.user_data, b2, Unmanaged.passUnretained(nsWin2).toOpaque(), true)
    host.nextTabId += 1
    let b2InitTab = host.nextTabId
    host.tabStripByBrowser[b2] = [b2InitTab]
    "https://win2.example".withCString { cURL in
        uiAPI.on_tab_inserted?(uiAPI.user_data, b2, b2InitTab, 0, true, false, cURL)
    }

    guard let view1 = host.attachedViewsByBrowser[b1],
          let view2 = host.attachedViewsByBrowser[b2] else {
        try ptkFail("Missing attached hosting views from SafariumUIEntryPoint")
    }
    let ext1 = inv002ExtractHostStates(from: view1)
    let ext2 = inv002ExtractHostStates(from: view2)
    guard let appState = ext1.appState,
          let win1 = ext1.windowState,
          let win2 = ext2.windowState,
          let adapter = appState.engine as? NativeChromiumEngineAdapter else {
        try ptkFail("Failed to extract AppState/BrowserWindowState/NativeChromiumEngineAdapter from hosting views")
    }

    // Create a tab in non-active win1 while activeBrowserId == b2:
    // adapter creates hostTabId in b2, while AppState places TabItem in win1.tabs and binds handleToLocation[handle] = (win1.id, tab.id).
    guard let leakedTab = appState.createTab(in: win1, urlString: "https://orphan-probe.example", select: true),
          let leakedHandle = leakedTab.engineHandle,
          let leakedHostTabId = adapter.tabId(for: leakedHandle) else {
        try ptkFail("Failed to create cross-window tab in win1")
    }

    // Verify handleToLocation currently resolves leakedHandle -> win1.
    inv002ProbeHandleToLocation(appState: appState, adapter: adapter, handle: leakedHandle, probeTitle: "BeforeRemove")
    try ptkAssert(
        win1.tabs.first(where: { $0.id == leakedTab.id })?.title == "BeforeRemove",
        "Pre-condition failed: handleToLocation did not route leakedHandle to win1 before onTabRemoved"
    )

    // Chromium closes leakedHostTabId in browser b2 -> SafariumNativeUIController.onTabRemoved(b2, leakedHostTabId, 1):
    // 1. unregisterHostTab removes leakedHostTabId from adapter.
    // 2. unregisterNativeEngineHandle removes leakedHandle from appState.handleToLocation.
    // 3. win2.tabs does NOT contain leakedHandle, so win1.tabs retains leakedTab with dangling engineHandle!
    host.tabStripByBrowser[b2]?.removeAll { $0 == leakedHostTabId }
    uiAPI.on_tab_removed?(uiAPI.user_data, b2, leakedHostTabId, 1)

    let stillInWin1 = win1.tabs.contains(where: { $0.id == leakedTab.id && $0.engineHandle == leakedHandle })
    let absentFromWin2 = !win2.tabs.contains(where: { $0.engineHandle == leakedHandle })
    let adapterTabIdAfter = adapter.tabId(for: leakedHandle)

    // Probe handleToLocation again: if handleToLocation[leakedHandle] was deleted, title stays "BeforeRemove".
    inv002ProbeHandleToLocation(appState: appState, adapter: adapter, handle: leakedHandle, probeTitle: "AfterRemove")
    let titleAfter = win1.tabs.first(where: { $0.id == leakedTab.id })?.title

    uiAPI.on_browser_closing?(uiAPI.user_data, b2)
    uiAPI.on_browser_closing?(uiAPI.user_data, b1)
    uiAPI.on_shutdown?(uiAPI.user_data)
    closedBrowsers = true

    try ptkAssert(stillInWin1 && absentFromWin2, "Expected leakedTab with engineHandle=\(leakedHandle.id) to remain in win1.tabs")
    try ptkAssert(adapterTabIdAfter == nil, "Expected adapter.unregisterHostTab to remove hostTabId \(leakedHostTabId)")
    try ptkAssert(
        titleAfter == "BeforeRemove",
        "Expected appState.handleToLocation to have lost \(leakedHandle.id) while win1.tabs still holds it (got title=\(String(describing: titleAfter)))"
    )

    return "CE4(onTabRemovedBijection): win1.tabs still holds tab=\(leakedTab.id) with engineHandle=\(leakedHandle.id), yet onTabRemoved(b2, tabId=\(leakedHostTabId)) erased handleToLocation[\(leakedHandle.id)] (probeTitle stayed '\(titleAfter ?? "nil")')"
}
#endif

// MARK: - Shard_INV_002

@MainActor
final class Shard_INV_002: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-002",
            title: "AppState.handleToLocation bijection & tab-order isomorphism with Chromium TabStripModel",
            verify: { _ in
                #if SAFARIUM_NATIVE_FRAMEWORK
                let w1 = try inv002Witness1LazyStartPageNavigate()
                let w2 = try inv002Witness2CreateTabAfterTabId()
                let w3 = try inv002Witness3NonActiveWindowUsesActiveBrowserId()
                let w4 = try inv002Witness4OnTabRemovedBreaksHandleToLocationBijection()
                return [w1, w2, w3, w4].joined(separator: " | ")
                #else
                try ptkFail("SAFARIUM_NATIVE_FRAMEWORK must be defined to verify INV-002 against NativeChromiumEngineAdapter")
                #endif
            }
        )
    }
}
