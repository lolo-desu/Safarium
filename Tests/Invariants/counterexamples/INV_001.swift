import AppKit
import Foundation
import SwiftUI

// MARK: - Private Isolated Helpers (Scoped to Shard_INV_001)

private enum Inv001Persistence {
    static func makeIsolated() -> PersistenceManager {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "safarium_inv001_\(ProcessInfo.processInfo.processIdentifier)_\(UUID().uuidString)",
                isDirectory: true
            )
        return PersistenceManager(baseDirectory: dir)
    }
}

@MainActor
private final class Inv001MockEngine: NSObject, BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    private(set) var isInitialized: Bool = false
    private(set) var capabilities = BrowserEngineCapabilities(engineName: "MockINV001")
    private var views: [BrowserTabHandle: NSView] = [:]
    private var states: [BrowserTabHandle: BrowserNavigationState] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {
        isInitialized = true
    }

    func shutdown() {
        views.removeAll()
        states.removeAll()
        isInitialized = false
    }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let v = NSView(frame: frame)
        views[handle] = v
        states[handle] = BrowserNavigationState(urlString: initialURL ?? SafariumURL.startPage)
        return (handle, v)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        views.removeValue(forKey: tab)
        states.removeValue(forKey: tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        states[tab]?.urlString = urlString
    }
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { states[tab] }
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
private func inv001CheckClauses(_ appState: AppState) -> [String] {
    var violations: [String] = []
    var seenTabIDs = Set<UUID>()

    for (wIdx, w) in appState.windows.enumerated() {
        // Clause 4: Unique tab IDs within each window and disjoint across windows
        var localIDs = Set<UUID>()
        for t in w.tabs {
            if !localIDs.insert(t.id).inserted {
                violations.append("Clause4(duplicate tab.id \(t.id) in window[\(wIdx)])")
            }
            if !seenTabIDs.insert(t.id).inserted {
                violations.append("Clause4(tab.id \(t.id) shared across windows)")
            }
        }

        // Clause 1: Non-empty active selection & no dangling activeTabId
        if w.tabs.isEmpty {
            if let aid = w.activeTabId {
                violations.append("Clause1(window[\(wIdx)] tabs.isEmpty but activeTabId=\(aid))")
            }
        } else {
            guard let aid = w.activeTabId else {
                violations.append("Clause1(window[\(wIdx)] tabs.count=\(w.tabs.count) but activeTabId==nil)")
                continue
            }
            guard let active = w.tabs.first(where: { $0.id == aid }) else {
                violations.append("Clause1(window[\(wIdx)] activeTabId=\(aid) not found in tabs)")
                continue
            }

            // Clause 2: Group coherence (activeTab.groupId == selectedTabGroupId)
            if active.groupId != w.selectedTabGroupId {
                violations.append(
                    "Clause2(window[\(wIdx)] activeTab.groupId=\(String(describing: active.groupId)) != selectedTabGroupId=\(String(describing: w.selectedTabGroupId)))"
                )
            }
        }

        // Clause 3: Pinned prefix partition (no unpinned tab precedes a pinned tab)
        var sawUnpinned = false
        for (i, t) in w.tabs.enumerated() {
            if !t.isPinned {
                sawUnpinned = true
            } else if sawUnpinned {
                violations.append("Clause3(window[\(wIdx)] pinned tab at index \(i) after unpinned tab)")
                break
            }
        }
    }

    return violations
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private func inv001MakeHostAPI() -> SafariumHostAPI {
    var api = SafariumHostAPI()
    api.abi_version = SAFARIUM_ABI_VERSION
    api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
    return api
}

@MainActor
private func inv001ExtractControllerParts(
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

// MARK: - Counterexample Verification

@MainActor
private func inv001VerifyCounterexamples(_ prng: inout SplitMix64) throws -> String {
    var witnesses: [String] = []

    // -------------------------------------------------------------------------
    // Witness 1 (Pure AppState): windows.count > 1 && onWindowShouldClose == nil
    //   1. Register 2 windows with onWindowShouldClose == nil.
    //   2. Close sole tab in window 2 -> w2.tabs == [] && w2.activeTabId == nil
    //      (closeTab leaves w2 stranded in appState.windows with 0 tabs).
    //   3. Create a background tab in w2 (select: false) -> w2.tabs.count == 1
    //      while w2.activeTabId == nil, violating Clause 1!
    // -------------------------------------------------------------------------
    do {
        let persistence = Inv001Persistence.makeIsolated()
        let engine = Inv001MockEngine()
        let store = SettingsStore(persistence: persistence)
        store.settings = BrowserSettings()
        let appState = AppState(engine: engine, settingsStore: store, persistence: persistence)
        appState.onWindowShouldClose = nil

        let w1 = appState.registerWindow(isPrivate: false, initialURL: "https://example.com/1")
        let w2 = appState.registerWindow(isPrivate: false, initialURL: "https://example.com/2")
        defer {
            appState.unregisterWindow(w2)
            appState.unregisterWindow(w1)
            engine.shutdown()
        }

        try ptkAssert(appState.windows.count == 2, "Expected 2 windows")
        try ptkAssert(inv001CheckClauses(appState).isEmpty, "Initial 2-window state must satisfy INV-001")

        // Verify fixed AppState paths first: createTab(afterTabId:), togglePinTab, reorderTab
        if let firstTab = w1.tabs.first {
            appState.togglePinTab(firstTab.id, in: w1)
            let t2 = appState.createTab(in: w1, urlString: "https://example.com/pinned2", select: false)
            if let t2 {
                appState.togglePinTab(t2.id, in: w1)
            }
            // Insert after first pinned tab when another pinned tab follows
            _ = appState.createTab(
                in: w1,
                urlString: "https://example.com/after-pinned",
                select: true,
                afterTabId: firstTab.id
            )
            if let last = w1.tabs.last, let first = w1.tabs.first {
                appState.reorderTab(last.id, before: first.id, in: w1)
            }
            try ptkAssert(
                inv001CheckClauses(appState).isEmpty,
                "AppState fixed pinned-partition paths should preserve INV-001"
            )
        }

        // Now close the sole tab in w2 with windows.count > 1 and onWindowShouldClose == nil
        guard let w2Tab = w2.tabs.first else {
            try ptkFail("w2 had no initial tab")
        }
        appState.closeTab(w2Tab.id, in: w2)
        try ptkAssert(w2.tabs.isEmpty && w2.activeTabId == nil, "closeTab on w2 leaves empty window with activeTabId == nil")
        try ptkAssert(appState.windows.contains(where: { $0.id == w2.id }), "w2 remains in appState.windows when onWindowShouldClose == nil")

        // Background tab creation into stranded empty window w2 violates Clause 1
        _ = appState.createTab(in: w2, urlString: "https://example.com/bg", select: false)
        let v1 = inv001CheckClauses(appState)
        try ptkAssert(
            w2.tabs.count == 1 && w2.activeTabId == nil && !v1.isEmpty,
            "Expected Clause 1 violation on empty stranded window + createTab(select: false), got: \(v1)"
        )
        witnesses.append("AppState[windows>1,onWindowShouldClose=nil -> closeTab -> createTab(select:false)]: \(v1.joined(separator: "; "))")
    }

    // -------------------------------------------------------------------------
    // Witness 2..4 (SafariumUIEntryPoint / SafariumNativeUIController):
    //   2. on_tab_moved moves pinned tab after unpinned tab -> Clause 3 violated
    //   3. on_tab_pinned_changed flips isPinned in-place without moving -> Clause 3 violated
    //   4. on_tab_inserted inserts unpinned tab at index 0 before pinned tab -> Clause 3 violated
    // -------------------------------------------------------------------------
    #if SAFARIUM_NATIVE_FRAMEWORK
    do {
        _ = NSApplication.shared
        let win = NSWindow(
            contentRect: NSRect(x: -16000, y: -16000, width: 900, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false

        var hostAPI = inv001MakeHostAPI()
        var uiAPI = SafariumUIAPI()
        let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
        try ptkAssert(ok, "SafariumUIEntryPoint returned false")
        let (appState, _) = try inv001ExtractControllerParts(from: uiAPI)

        let browserId: SafariumBrowserId = Int64(prng.nextInt(in: 100...900))
        let tabBase: SafariumTabId = Int64(prng.nextInt(in: 1000...5000))
        defer {
            uiAPI.on_browser_closing?(uiAPI.user_data, browserId)
            uiAPI.on_shutdown?(uiAPI.user_data)
            win.contentView = nil
            win.close()
        }

        uiAPI.on_browser_created?(uiAPI.user_data, browserId, Unmanaged.passUnretained(win).toOpaque(), false)
        guard let winState = appState.activeWindow ?? appState.windows.first else {
            try ptkFail("on_browser_created did not register BrowserWindowState")
        }

        // Insert pinned tab at 0 and unpinned tab at 1
        "https://pinned.example.com".withCString { urlPtr in
            uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabBase, 0, true, true, urlPtr)
        }
        "https://regular.example.com".withCString { urlPtr in
            uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabBase + 1, 1, false, false, urlPtr)
        }
        try ptkAssert(
            winState.tabs.count == 2 && winState.tabs[0].isPinned && !winState.tabs[1].isPinned,
            "Expected [pinned, unpinned] before on_tab_moved"
        )
        try ptkAssert(inv001CheckClauses(appState).isEmpty, "Expected valid INV-001 before on_tab_moved")

        // Witness 2: on_tab_moved(0 -> 1) breaks pinned prefix partition
        uiAPI.on_tab_moved?(uiAPI.user_data, browserId, tabBase, 0, 1)
        let v2 = inv001CheckClauses(appState)
        try ptkAssert(
            winState.tabs.count == 2 && !winState.tabs[0].isPinned && winState.tabs[1].isPinned && !v2.isEmpty,
            "Expected on_tab_moved(0 -> 1) to violate Clause 3, got: \(v2)"
        )
        witnesses.append("SafariumUIEntryPoint.on_tab_moved(0->1): \(v2.joined(separator: "; "))")

        // Restore valid order via on_tab_moved(1 -> 0)
        uiAPI.on_tab_moved?(uiAPI.user_data, browserId, tabBase, 1, 0)
        try ptkAssert(inv001CheckClauses(appState).isEmpty, "Expected valid INV-001 after restoring order")

        // Witness 3: on_tab_pinned_changed(tabBase, isPinned: false) mutates index 0 to unpinned while index 0 is before index 1,
        // wait: if index 1 is unpinned that's valid; instead pin index 1 while index 0 is unpinned!
        uiAPI.on_tab_pinned_changed?(uiAPI.user_data, browserId, tabBase, false)
        // Now both tabs are unpinned: [tabBase(unpinned), tabBase+1(unpinned)]
        try ptkAssert(inv001CheckClauses(appState).isEmpty, "Expected valid INV-001 when both unpinned")
        uiAPI.on_tab_pinned_changed?(uiAPI.user_data, browserId, tabBase + 1, true)
        let v3 = inv001CheckClauses(appState)
        try ptkAssert(
            winState.tabs.count == 2 && !winState.tabs[0].isPinned && winState.tabs[1].isPinned && !v3.isEmpty,
            "Expected on_tab_pinned_changed(idx1 -> pinned) to violate Clause 3, got: \(v3)"
        )
        witnesses.append("SafariumUIEntryPoint.on_tab_pinned_changed(idx1,true): \(v3.joined(separator: "; "))")

        // Witness 4: on_tab_inserted(index: 0, isPinned: false) when index 0 is pinned
        // First normalize: remove tabBase, so winState.tabs == [tabBase+1(pinned)]
        uiAPI.on_tab_removed?(uiAPI.user_data, browserId, tabBase, 0)
        try ptkAssert(
            winState.tabs.count == 1 && winState.tabs[0].isPinned,
            "Expected single pinned tab before on_tab_inserted witness"
        )
        "https://inserted-before-pinned.example.com".withCString { urlPtr in
            uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabBase + 2, 0, false, false, urlPtr)
        }
        let v4 = inv001CheckClauses(appState)
        try ptkAssert(
            winState.tabs.count == 2 && !winState.tabs[0].isPinned && winState.tabs[1].isPinned && !v4.isEmpty,
            "Expected on_tab_inserted(unpinned at 0) to violate Clause 3, got: \(v4)"
        )
        witnesses.append("SafariumUIEntryPoint.on_tab_inserted(unpinned@0): \(v4.joined(separator: "; "))")
    }
    #endif

    return witnesses.joined(separator: " | ")
}

// MARK: - Shard Registration

@MainActor
final class Shard_INV_001: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-001",
            title: "Window Tab Array, Active Tab Identity, Group Membership & Pinned Partitioning",
            verify: inv001VerifyCounterexamples
        )
    }
}
