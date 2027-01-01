// INV_010.swift
// Formal verification & counterexample probe for INV-010:
// Re-Entrancy Guards (`isSyncingFromHost`, `isCreatingEngineTabFromSwift`,
// `activeHostTabIdByBrowser`, `pendingHostTabIdByBrowser`, `suppress_tab_strip_sync_`).

import AppKit
import Foundation

// MARK: - Private Test Doubles & Helpers (Scoped to INV_010)

@MainActor
private enum INV010HostSpy {
    static var nextTabId: SafariumTabId = 100
    static var createTabCalls: [(browserId: SafariumBrowserId, url: String, select: Bool, insertIndex: Int32)] = []
    static var selectTabCalls: [(browserId: SafariumBrowserId, tabId: SafariumTabId)] = []
    static var closeTabCalls: [(browserId: SafariumBrowserId, tabId: SafariumTabId)] = []

    static var inShowTabCallStack: Bool = false
    static var inOnTabInsertedCallStack: Bool = false
    static var inOnTabActivatedCallStack: Bool = false
    static var synchronousSelectTabCount: Int = 0

    static var observedIsCreatingFlags: [Bool] = []
    static var observedIsSyncingDuringOnTabActivated: [Bool] = []
    static var onTabActivatedPreAppendMisses: Int = 0
    static var navStateDroppedInCreateTab: Int = 0

    // Simulated host-side TabStripModel ordering + active index per browser
    static var hostTabsByBrowser: [SafariumBrowserId: [SafariumTabId]] = [:]
    static var hostActiveTabByBrowser: [SafariumBrowserId: SafariumTabId] = [:]

    #if SAFARIUM_NATIVE_FRAMEWORK
    static var uiAPI = SafariumUIAPI()
    static weak var adapter: NativeChromiumEngineAdapter?
    static weak var appState: AppState?
    static var emitNavStateDuringCreateTab: Bool = false
    #endif

    static func reset(startingTabId: SafariumTabId = 100) {
        nextTabId = startingTabId
        createTabCalls.removeAll(keepingCapacity: true)
        selectTabCalls.removeAll(keepingCapacity: true)
        closeTabCalls.removeAll(keepingCapacity: true)
        inShowTabCallStack = false
        inOnTabInsertedCallStack = false
        inOnTabActivatedCallStack = false
        synchronousSelectTabCount = 0
        observedIsCreatingFlags.removeAll(keepingCapacity: true)
        observedIsSyncingDuringOnTabActivated.removeAll(keepingCapacity: true)
        onTabActivatedPreAppendMisses = 0
        navStateDroppedInCreateTab = 0
        hostTabsByBrowser.removeAll(keepingCapacity: true)
        hostActiveTabByBrowser.removeAll(keepingCapacity: true)
        #if SAFARIUM_NATIVE_FRAMEWORK
        uiAPI = SafariumUIAPI()
        adapter = nil
        appState = nil
        emitNavStateDuringCreateTab = false
        #endif
    }

    #if SAFARIUM_NATIVE_FRAMEWORK
    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)

        api.create_tab = { browserId, urlPtr, select, insertIndex in
            MainActor.assumeIsolated {
                let url = urlPtr.map { String(cString: $0) } ?? "about:blank"
                INV010HostSpy.createTabCalls.append((browserId, url, select, insertIndex))
                INV010HostSpy.observedIsCreatingFlags.append(
                    INV010HostSpy.adapter?.isCreatingEngineTabFromSwift ?? false
                )

                let newTabId = INV010HostSpy.nextTabId
                INV010HostSpy.nextTabId += 1

                var tabs = INV010HostSpy.hostTabsByBrowser[browserId] ?? []
                let clampedIdx: Int
                if insertIndex >= 0 && Int(insertIndex) <= tabs.count {
                    clampedIdx = Int(insertIndex)
                } else {
                    clampedIdx = tabs.count
                }
                tabs.insert(newTabId, at: clampedIdx)
                INV010HostSpy.hostTabsByBrowser[browserId] = tabs

                let oldActive = INV010HostSpy.hostActiveTabByBrowser[browserId] ?? 0
                if select || oldActive == 0 {
                    INV010HostSpy.hostActiveTabByBrowser[browserId] = newTabId
                }

                // Match chromium/patches/safarium/safarium-chrome-bridge-sources.patch OnTabStripModelChanged:
                // 1) on_tab_inserted
                INV010HostSpy.inOnTabInsertedCallStack = true
                url.withCString { cURL in
                    INV010HostSpy.uiAPI.on_tab_inserted?(
                        INV010HostSpy.uiAPI.user_data,
                        browserId,
                        newTabId,
                        Int32(clampedIdx),
                        INV010HostSpy.hostActiveTabByBrowser[browserId] == newTabId,
                        false,
                        cURL
                    )
                }
                INV010HostSpy.inOnTabInsertedCallStack = false

                // 2) EmitTabState synchronously on kInserted
                if INV010HostSpy.emitNavStateDuringCreateTab {
                    let prevNavCount = INV010HostSpy.appState?.activeWindow?.tabs.filter { $0.engineHandle != nil }.count ?? 0
                    url.withCString { cURL in
                        "Loaded".withCString { cTitle in
                            var st = SafariumTabState()
                            st.tab_id = newTabId
                            st.url = cURL
                            st.title = cTitle
                            st.is_loading = false
                            st.loading_progress = 1.0
                            INV010HostSpy.uiAPI.on_tab_navigation_state_changed?(
                                INV010HostSpy.uiAPI.user_data,
                                browserId,
                                &st
                            )
                        }
                    }
                    // If handle wasn't bound in AppState.handleToLocation yet, didUpdateNavigationState dropped it.
                    if let h = INV010HostSpy.adapter?.handle(forTabId: newTabId),
                       let win = INV010HostSpy.appState?.windows.first,
                       !win.tabs.contains(where: { $0.engineHandle == h }) {
                        _ = prevNavCount
                        INV010HostSpy.navStateDroppedInCreateTab += 1
                    } else if let win = INV010HostSpy.appState?.windows.first,
                              !win.tabs.contains(where: { $0.title == "Loaded" }) {
                        INV010HostSpy.navStateDroppedInCreateTab += 1
                    }
                }

                // 3) Synchronous on_tab_activated when active_tab_changed() (select == true)
                if select && oldActive != newTabId {
                    let activeBefore = INV010HostSpy.appState?.windows.first?.activeTabId
                    INV010HostSpy.inOnTabActivatedCallStack = true
                    INV010HostSpy.uiAPI.on_tab_activated?(
                        INV010HostSpy.uiAPI.user_data,
                        browserId,
                        oldActive,
                        newTabId,
                        Int32(clampedIdx)
                    )
                    INV010HostSpy.inOnTabActivatedCallStack = false
                    let activeAfter = INV010HostSpy.appState?.windows.first?.activeTabId
                    if let h = INV010HostSpy.adapter?.handle(forTabId: newTabId),
                       let win = INV010HostSpy.appState?.windows.first,
                       !win.tabs.contains(where: { $0.engineHandle == h }),
                       activeBefore == activeAfter {
                        INV010HostSpy.onTabActivatedPreAppendMisses += 1
                    }
                }

                return newTabId
            }
        }

        api.select_tab = { browserId, tabId in
            MainActor.assumeIsolated {
                INV010HostSpy.selectTabCalls.append((browserId, tabId))
                if INV010HostSpy.inShowTabCallStack
                    || INV010HostSpy.inOnTabInsertedCallStack
                    || INV010HostSpy.inOnTabActivatedCallStack {
                    INV010HostSpy.synchronousSelectTabCount += 1
                }
                if INV010HostSpy.hostTabsByBrowser[browserId]?.contains(tabId) == true {
                    INV010HostSpy.hostActiveTabByBrowser[browserId] = tabId
                }
            }
        }

        api.close_tab = { browserId, tabId in
            MainActor.assumeIsolated {
                INV010HostSpy.closeTabCalls.append((browserId, tabId))
                var tabs = INV010HostSpy.hostTabsByBrowser[browserId] ?? []
                guard let idx = tabs.firstIndex(of: tabId) else { return }
                let wasActive = (INV010HostSpy.hostActiveTabByBrowser[browserId] == tabId)
                tabs.remove(at: idx)
                INV010HostSpy.hostTabsByBrowser[browserId] = tabs

                INV010HostSpy.uiAPI.on_tab_removed?(
                    INV010HostSpy.uiAPI.user_data,
                    browserId,
                    tabId,
                    Int32(idx)
                )

                if wasActive {
                    if let nextIdx = tabs.isEmpty ? nil : min(idx, tabs.count - 1) {
                        let nextTabId = tabs[nextIdx]
                        INV010HostSpy.hostActiveTabByBrowser[browserId] = nextTabId
                        INV010HostSpy.inOnTabActivatedCallStack = true
                        INV010HostSpy.uiAPI.on_tab_activated?(
                            INV010HostSpy.uiAPI.user_data,
                            browserId,
                            tabId,
                            nextTabId,
                            Int32(nextIdx)
                        )
                        INV010HostSpy.inOnTabActivatedCallStack = false
                    } else {
                        INV010HostSpy.hostActiveTabByBrowser.removeValue(forKey: browserId)
                    }
                }
            }
        }

        return api
    }
    #endif
}

@MainActor
private func inv010FlushMainQueue() {
    var flushed = false
    DispatchQueue.main.async {
        flushed = true
    }
    let deadline = Date(timeIntervalSinceNow: 0.25)
    while !flushed && Date() < deadline {
        CFRunLoopRunInMode(.defaultMode, 0.002, true)
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private func inv010ExtractController(
    from uiAPI: SafariumUIAPI
) throws -> (appState: AppState, adapter: NativeChromiumEngineAdapter) {
    guard let userData = uiAPI.user_data else {
        try ptkFail("SafariumUIEntryPoint returned nil user_data")
    }
    let ctrlObj = Unmanaged<AnyObject>.fromOpaque(userData).takeUnretainedValue()
    var foundApp: AppState?
    var foundAdapter: NativeChromiumEngineAdapter?
    for child in Mirror(reflecting: ctrlObj).children {
        if let app = child.value as? AppState {
            foundApp = app
        } else if let eng = child.value as? NativeChromiumEngineAdapter {
            foundAdapter = eng
        }
    }
    guard let appState = foundApp, let adapter = foundAdapter else {
        try ptkFail("Could not extract AppState/NativeChromiumEngineAdapter from SafariumNativeUIController")
    }
    return (appState, adapter)
}
#endif

@MainActor
private func inv010MakeTestWindow() -> NSWindow {
    _ = NSApplication.shared
    let win = NSWindow(
        contentRect: NSRect(x: -16000, y: -16000, width: 1024, height: 700),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false
    return win
}

// MARK: - Sub-Checks: M3a Fixes That HOLD + Remaining Re-Entrancy Counterexamples

@MainActor
private func inv010VerifyM3aHoldingProperties() throws {
    #if SAFARIUM_NATIVE_FRAMEWORK
    INV010HostSpy.reset(startingTabId: 100)
    let hostAPI = INV010HostSpy.makeHostAPI()
    let adapter = NativeChromiumEngineAdapter(hostAPI: hostAPI)
    let bId: SafariumBrowserId = 10
    adapter.activeBrowserId = bId
    defer { adapter.shutdown() }

    let (hA, _) = adapter.registerHostTab(browserId: bId, tabId: 101, initialURL: "https://example.com/a")
    let (hB, _) = adapter.registerHostTab(browserId: bId, tabId: 102, initialURL: "https://example.com/b")
    let (hC, _) = adapter.registerHostTab(browserId: bId, tabId: 103, initialURL: "https://example.com/c")
    INV010HostSpy.hostTabsByBrowser[bId] = [101, 102, 103]
    INV010HostSpy.hostActiveTabByBrowser[bId] = 103
    adapter.activeHostTabIdByBrowser[bId] = 103

    // 1. Consecutive showTab(A); showTab(B) in the same runloop turn (pendingHostTabIdByBrowser M3a fix)
    INV010HostSpy.inShowTabCallStack = true
    adapter.showTab(hA)
    adapter.showTab(hB)
    INV010HostSpy.inShowTabCallStack = false

    try ptkAssert(
        INV010HostSpy.synchronousSelectTabCount == 0 && INV010HostSpy.selectTabCalls.isEmpty,
        "showTab(A); showTab(B) unexpectedly issued synchronous select_tab"
    )
    try ptkAssert(
        adapter.pendingHostTabIdByBrowser[bId] == 102,
        "pendingHostTabIdByBrowser should track final showTab target 102"
    )
    inv010FlushMainQueue()
    try ptkAssert(
        INV010HostSpy.selectTabCalls.count == 1 && INV010HostSpy.selectTabCalls[0] == (bId, 102),
        "M3a pendingHostTabIdByBrowser regression: expected 1 select_tab(10, 102), got \(INV010HostSpy.selectTabCalls)"
    )

    // 2. Round-trip showTab(A); showTab(B) back to already-active B must emit 0 select_tab calls
    INV010HostSpy.selectTabCalls.removeAll()
    adapter.showTab(hA)
    adapter.showTab(hB)
    inv010FlushMainQueue()
    try ptkAssert(
        INV010HostSpy.selectTabCalls.isEmpty,
        "Round-trip showTab(A); showTab(B) when B was already active emitted redundant select_tab: \(INV010HostSpy.selectTabCalls)"
    )

    // 3. showTab while isSyncingFromHost == true never calls select_tab
    adapter.isSyncingFromHost = true
    adapter.showTab(hC)
    adapter.isSyncingFromHost = false
    inv010FlushMainQueue()
    try ptkAssert(
        INV010HostSpy.selectTabCalls.isEmpty,
        "showTab while isSyncingFromHost == true leaked select_tab"
    )
    #endif
}

@MainActor
private func inv010ProbeCreateAndNavigatePreAppendCounterexample() throws -> String? {
    #if SAFARIUM_NATIVE_FRAMEWORK
    INV010HostSpy.reset(startingTabId: 200)
    let win = inv010MakeTestWindow()
    var hostAPI = INV010HostSpy.makeHostAPI()
    var uiAPI = SafariumUIAPI()
    guard SafariumUIEntryPoint(&hostAPI, &uiAPI) else {
        win.close()
        try ptkFail("SafariumUIEntryPoint returned false")
    }
    INV010HostSpy.uiAPI = uiAPI
    let (appState, adapter) = try inv010ExtractController(from: uiAPI)
    INV010HostSpy.adapter = adapter
    INV010HostSpy.appState = appState
    INV010HostSpy.emitNavStateDuringCreateTab = true

    let bId: SafariumBrowserId = 20
    defer {
        uiAPI.on_browser_closing?(uiAPI.user_data, bId)
        uiAPI.on_shutdown?(uiAPI.user_data)
        inv010FlushMainQueue()
        INV010HostSpy.reset()
        win.contentView = nil
        win.close()
    }

    uiAPI.on_browser_created?(uiAPI.user_data, bId, Unmanaged.passUnretained(win).toOpaque(), true)
    guard let winState = appState.activeWindow ?? appState.windows.first else {
        try ptkFail("Missing BrowserWindowState after on_browser_created")
    }

    // Foreground tab1: verify M3a holds for select: true (no duplicate TabItem, no redundant select_tab)
    guard let tab1 = appState.createTab(in: winState, urlString: "https://example.com/1", select: true) else {
        try ptkFail("Failed to create tab1")
    }
    inv010FlushMainQueue()
    try ptkAssert(winState.tabs.count == 1, "Expected 1 tab after foreground createTab, got \(winState.tabs.count)")
    try ptkAssert(
        INV010HostSpy.selectTabCalls.isEmpty,
        "Expected 0 redundant select_tab after foreground createTab, got \(INV010HostSpy.selectTabCalls)"
    )

    let missesAfterTab1 = INV010HostSpy.onTabActivatedPreAppendMisses
    let droppedNavAfterTab1 = INV010HostSpy.navStateDroppedInCreateTab

    // Background tab2 via AppState.createTab(..., select: false) / .newBackgroundTab:
    // NativeChromiumEngineAdapter.createTab hardcodes select: true -> Chromium activates tab2 (201)
    // and fires on_tab_activated synchronously BEFORE winState.tabs.append(tab2).
    guard let tab2 = appState.createTab(in: winState, urlString: "https://example.com/bg", select: false),
          let tab2Handle = tab2.engineHandle,
          let tab2HostId = adapter.tabId(for: tab2Handle) else {
        try ptkFail("Failed to create background tab2")
    }
    inv010FlushMainQueue()

    let swiftActiveAfterBg = winState.activeTabId
    let hostActiveAfterBg = adapter.activeHostTabIdByBrowser[bId]
    let chromiumActiveAfterBg = INV010HostSpy.hostActiveTabByBrowser[bId]

    // Also probe AppState.navigate on a background Start Page tab (engineHandle == nil)
    guard let bgStartTab = appState.createTab(in: winState, urlString: SafariumURL.startPage, select: false) else {
        try ptkFail("Failed to create bgStartTab")
    }
    appState.selectTab(tab1.id, in: winState)
    inv010FlushMainQueue()
    INV010HostSpy.navStateDroppedInCreateTab = 0
    appState.navigate(tabId: bgStartTab.id, to: "https://example.com/late", in: winState)
    inv010FlushMainQueue()

    let swiftActiveAfterBgNav = winState.activeTabId
    let hostActiveAfterBgNav = adapter.activeHostTabIdByBrowser[bId]
    let navDroppedInBgNav = INV010HostSpy.navStateDroppedInCreateTab

    if swiftActiveAfterBg != tab2.id,
       hostActiveAfterBg == tab2HostId,
       chromiumActiveAfterBg == tab2HostId,
       missesAfterTab1 >= 1 {
        return "CE1_pre_append_onTabActivated_and_bg_desync(missesDuringTab1=\(missesAfterTab1), droppedNavTab1=\(droppedNavAfterTab1), bgCreate_swiftActive=\(swiftActiveAfterBg?.uuidString ?? "nil")!=tab2(\(tab2.id.uuidString))_while_hostActive=\(hostActiveAfterBg ?? 0)==tab2HostId(\(tab2HostId)), bgStartNavigate_swiftActive=\(swiftActiveAfterBgNav?.uuidString ?? "nil")_while_hostActive=\(hostActiveAfterBgNav ?? 0)_droppedNav=\(navDroppedInBgNav))"
    }
    return nil
    #else
    return "SAFARIUM_NATIVE_FRAMEWORK disabled"
    #endif
}

@MainActor
private func inv010ProbeShowThenDestroyPendingWipeCounterexample() throws -> String? {
    #if SAFARIUM_NATIVE_FRAMEWORK
    INV010HostSpy.reset(startingTabId: 300)
    let hostAPI = INV010HostSpy.makeHostAPI()
    let adapter = NativeChromiumEngineAdapter(hostAPI: hostAPI)
    let bId: SafariumBrowserId = 30
    adapter.activeBrowserId = bId
    defer { adapter.shutdown() }

    let (hA, _) = adapter.registerHostTab(browserId: bId, tabId: 301, initialURL: "https://example.com/a")
    let (_, _) = adapter.registerHostTab(browserId: bId, tabId: 302, initialURL: "https://example.com/c")
    let (hB, _) = adapter.registerHostTab(browserId: bId, tabId: 303, initialURL: "https://example.com/b")
    INV010HostSpy.hostTabsByBrowser[bId] = [301, 302, 303]
    INV010HostSpy.hostActiveTabByBrowser[bId] = 301
    adapter.activeHostTabIdByBrowser[bId] = 301

    // Same runloop turn: select tab B (303), then destroy currently-active tab A (301).
    adapter.showTab(hB)
    let pendingBeforeDestroy = adapter.pendingHostTabIdByBrowser[bId]
    adapter.destroyTab(hA)
    let pendingAfterDestroy = adapter.pendingHostTabIdByBrowser[bId]
    inv010FlushMainQueue()

    if pendingBeforeDestroy == 303 && pendingAfterDestroy == nil && INV010HostSpy.selectTabCalls.isEmpty {
        return "CE2_showTab_then_destroyTab_wipes_pending(pendingBeforeDestroy=303, pendingAfterDestroy=nil, selectTabCallsAfterFlush=0, hostActiveTab=\(INV010HostSpy.hostActiveTabByBrowser[bId] ?? 0))"
    }
    return nil
    #else
    return "SAFARIUM_NATIVE_FRAMEWORK disabled"
    #endif
}

@MainActor
private func inv010ProbeCloseTabSyncOnTabActivatedGroupStealCounterexample() throws -> String? {
    #if SAFARIUM_NATIVE_FRAMEWORK
    INV010HostSpy.reset(startingTabId: 400)
    let win = inv010MakeTestWindow()
    var hostAPI = INV010HostSpy.makeHostAPI()
    var uiAPI = SafariumUIAPI()
    guard SafariumUIEntryPoint(&hostAPI, &uiAPI) else {
        win.close()
        try ptkFail("SafariumUIEntryPoint returned false")
    }
    INV010HostSpy.uiAPI = uiAPI
    let (appState, adapter) = try inv010ExtractController(from: uiAPI)
    INV010HostSpy.adapter = adapter
    INV010HostSpy.appState = appState

    let bId: SafariumBrowserId = 40
    defer {
        uiAPI.on_browser_closing?(uiAPI.user_data, bId)
        uiAPI.on_shutdown?(uiAPI.user_data)
        inv010FlushMainQueue()
        INV010HostSpy.reset()
        win.contentView = nil
        win.close()
    }

    uiAPI.on_browser_created?(uiAPI.user_data, bId, Unmanaged.passUnretained(win).toOpaque(), true)
    guard let winState = appState.activeWindow ?? appState.windows.first else {
        try ptkFail("Missing BrowserWindowState")
    }

    let g1 = appState.createTabGroup(name: "G1")
    let g2 = appState.createTabGroup(name: "G2")

    // Group G1 has a Start Page tab (engineHandle == nil) AND webTab1 (host tab 400)
    winState.selectedTabGroupId = g1.id
    guard let startTabInG1 = appState.createTab(in: winState, urlString: SafariumURL.startPage, groupId: g1.id, select: false),
          let webTab1 = appState.createTab(in: winState, urlString: "https://example.com/g1", groupId: g1.id, select: true) else {
        try ptkFail("Failed to create G1 tabs")
    }
    // Group G2 has webTab2 (host tab 401)
    guard let webTab2 = appState.createTab(in: winState, urlString: "https://example.com/g2", groupId: g2.id, select: false) else {
        try ptkFail("Failed to create G2 tab")
    }
    // Restore active selection to webTab1 in G1
    appState.selectTab(webTab1.id, in: winState)
    inv010FlushMainQueue()

    // Close webTab1: destroyTab(webTab1) calls hostAPI.close_tab BEFORE winState.tabs.remove,
    // causing Chromium's synchronous on_tab_activated(401) to flip winState.selectedTabGroupId to G2
    // and winState.activeTabId to webTab2.id, bypassing startTabInG1 in G1!
    appState.closeTab(webTab1.id, in: winState)
    inv010FlushMainQueue()

    if winState.selectedTabGroupId == g2.id && winState.activeTabId == webTab2.id && winState.tabs.contains(where: { $0.id == startTabInG1.id }) {
        return "CE3_closeTab_sync_onTabActivated_steals_group(expectedGroup=G1(\(g1.id.uuidString))_startTab=\(startTabInG1.id.uuidString), actualGroup=G2(\(winState.selectedTabGroupId?.uuidString ?? "nil"))_activeTab=\(winState.activeTabId?.uuidString ?? "nil"))"
    }
    return nil
    #else
    return "SAFARIUM_NATIVE_FRAMEWORK disabled"
    #endif
}

// MARK: - Auto-Discovered Invariant Shard

@MainActor
public final class Invariant_INV_010: InvariantShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-010",
            title: "Re-entrancy guards: M3a pendingHostTabIdByBrowser holds for showTab(A);showTab(B) while synchronous onTabActivated & destroyTab interleavings still violate invariants"
        ) { _ in
            try inv010VerifyM3aHoldingProperties()

            var witnesses: [String] = []
            if let w1 = try inv010ProbeCreateAndNavigatePreAppendCounterexample() {
                witnesses.append(w1)
            }
            if let w2 = try inv010ProbeShowThenDestroyPendingWipeCounterexample() {
                witnesses.append(w2)
            }
            if let w3 = try inv010ProbeCloseTabSyncOnTabActivatedGroupStealCounterexample() {
                witnesses.append(w3)
            }
            return witnesses.joined(separator: " | ")
        }
    }
}
