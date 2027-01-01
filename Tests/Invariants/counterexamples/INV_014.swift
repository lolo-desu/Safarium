import AppKit
import Foundation

// MARK: - Private Mock Engine & Helpers (Scoped to Shard_INV_014)

@MainActor
private final class Inv014MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: false
    )

    private var views: [BrowserTabHandle: NSView] = [:]
    var pendingSnapshots: [(tab: BrowserTabHandle, completion: @MainActor @Sendable (NSImage?) -> Void)] = []
    var destroyedHandles: [BrowserTabHandle] = []

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {
        pendingSnapshots.removeAll()
        views.removeAll()
    }
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let h = BrowserTabHandle()
        let v = NSView(frame: frame)
        views[h] = v
        return (h, v)
    }
    func destroyTab(_ tab: BrowserTabHandle) {
        destroyedHandles.append(tab)
        views.removeValue(forKey: tab)
    }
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
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        pendingSnapshots.append((tab: tab, completion: completion))
    }
}

private enum Inv014Harness {
    static func makeSolidImage(width: Int = 128, height: Int = 96) -> NSImage {
        let size = NSSize(width: width, height: height)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(origin: .zero, size: size).fill()
        img.unlockFocus()
        return img
    }

    @MainActor
    static func extractThumbnailCaptureTasks(from appState: AppState) throws -> [UUID: Task<Void, Never>] {
        for child in Mirror(reflecting: appState).children {
            if child.label == "thumbnailCaptureTasks",
               let map = child.value as? [UUID: Task<Void, Never>] {
                return map
            }
        }
        try ptkFail("Unable to inspect private AppState.thumbnailCaptureTasks via Mirror")
    }

    @MainActor
    static func withIsolatedAppState(
        _ body: (AppState, Inv014MockEngine) throws -> Void
    ) throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv014_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: dir)
        defer {
            persistence.flushSync()
            try? FileManager.default.removeItem(at: dir)
        }
        let store = SettingsStore(persistence: persistence)
        let engine = Inv014MockEngine()
        let appState = AppState(engine: engine, settingsStore: store, persistence: persistence)
        try body(appState, engine)
        for win in Array(appState.windows) {
            appState.unregisterWindow(win)
        }
        persistence.flushSync()
    }

    @MainActor
    static func assertThumbnailsSubsetOfOpenTabs(_ appState: AppState, context: String) throws {
        let liveTabIDs = Set(appState.windows.flatMap { $0.tabs.map(\.id) })
        let orphanKeys = Set(appState.tabThumbnails.keys).subtracting(liveTabIDs)
        try ptkAssert(
            orphanKeys.isEmpty,
            "\(context): AppState.tabThumbnails contains orphan tab IDs not in any open window: \(orphanKeys)"
        )
    }

    @MainActor
    static func flushMainQueue() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private func inv014ExtractControllerAppState(from uiAPI: SafariumUIAPI) throws -> AppState {
    guard let userData = uiAPI.user_data else {
        try ptkFail("SafariumUIEntryPoint returned nil user_data")
    }
    let ctrlObj = Unmanaged<AnyObject>.fromOpaque(userData).takeUnretainedValue()
    for child in Mirror(reflecting: ctrlObj).children {
        if let appState = child.value as? AppState {
            return appState
        }
    }
    try ptkFail("Failed to resolve AppState from SafariumNativeUIController")
}

@MainActor
private func inv014SendNavigationState(
    uiAPI: SafariumUIAPI,
    browserId: SafariumBrowserId,
    tabId: SafariumTabId,
    url: String,
    title: String,
    isLoading: Bool
) {
    url.withCString { uPtr in
        title.withCString { tPtr in
            "".withCString { emptyPtr in
                var st = SafariumTabState()
                st.tab_id = tabId
                st.url = uPtr
                st.title = tPtr
                st.is_loading = isLoading
                st.loading_progress = isLoading ? 0.4 : 1.0
                st.can_go_back = false
                st.can_go_forward = false
                st.is_https = url.hasPrefix("https://")
                st.cert_subject = emptyPtr
                st.cert_issuer = emptyPtr
                st.cert_valid_from_epoch = 0
                st.cert_valid_until_epoch = 0
                st.cert_has_errors = false
                st.cert_status = emptyPtr
                st.favicon_url = nil
                st.is_audio_playing = false
                st.is_muted = false
                st.zoom_factor = 1.0
                uiAPI.on_tab_navigation_state_changed?(uiAPI.user_data, browserId, &st)
            }
        }
    }
}
#endif

// MARK: - INV-014 Counterexample Verifier

@MainActor
final class Shard_INV_014: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-014",
            title: "Snapshot Lifecycle & Thumbnail Memory/Cancellation Safety (onTabRemoved task leak & closeTab separateFullscreenSnapshots leak)"
        ) { prng in
            var witnesses: [String] = []

            // 1. Positive verification of fixed AppState guards on HEAD:
            //    Across registerWindow, createTab, scheduleThumbnailCapture, async captureThumbnail
            //    completions (before and after closeTab / unregisterWindow), closeTab, and unregisterWindow,
            //    AppState.tabThumbnails.keys ⊆ ⋃ w.tabs.map(\.id) and AppState.thumbnailCaptureTasks
            //    for Swift-closed tabs/windows are cancelled and removed.
            try Inv014Harness.withIsolatedAppState { appState, engine in
                let sampleImg = Inv014Harness.makeSolidImage()
                for step in 0..<180 {
                    let action = prng.nextInt(in: 0...5)
                    switch action {
                    case 0:
                        if appState.windows.count < 3 {
                            _ = appState.registerWindow(isPrivate: prng.nextBool(), initialURL: "https://site-\(step).example.com")
                        }
                    case 1:
                        if let w = appState.windows.first {
                            let url = prng.nextBool(probability: 0.2) ? SafariumURL.startPage : "https://tab-\(step).example.com"
                            _ = appState.createTab(in: w, urlString: url, select: prng.nextBool())
                        }
                    case 2:
                        if !appState.windows.isEmpty {
                            let w = prng.pick(from: appState.windows)
                            if let t = w.tabs.first(where: { !$0.isStartPage }) {
                                appState.scheduleThumbnailCapture(for: t.id, in: w, delayMs: 500, alsoRefreshLate: true)
                                appState.captureThumbnail(for: t.id, in: w)
                            }
                        }
                    case 3:
                        if !engine.pendingSnapshots.isEmpty {
                            let idx = prng.nextInt(in: 0..<engine.pendingSnapshots.count)
                            let req = engine.pendingSnapshots.remove(at: idx)
                            req.completion(prng.nextBool(probability: 0.85) ? sampleImg : nil)
                        }
                    case 4:
                        if !appState.windows.isEmpty {
                            let w = prng.pick(from: appState.windows)
                            if let t = w.tabs.last {
                                let closedId = t.id
                                appState.closeTab(closedId, in: w)
                                let tasks = try Inv014Harness.extractThumbnailCaptureTasks(from: appState)
                                try ptkAssert(
                                    tasks[closedId] == nil && appState.tabThumbnails[closedId] == nil,
                                    "AppState.closeTab left thumbnail/task for \(closedId)"
                                )
                            }
                        }
                    default:
                        if appState.windows.count > 1, let w = appState.windows.last {
                            let tabIds = w.tabs.map(\.id)
                            appState.unregisterWindow(w)
                            let tasks = try Inv014Harness.extractThumbnailCaptureTasks(from: appState)
                            for tid in tabIds {
                                try ptkAssert(
                                    tasks[tid] == nil && appState.tabThumbnails[tid] == nil,
                                    "AppState.unregisterWindow leaked thumbnail/task for \(tid)"
                                )
                            }
                        }
                    }
                    try Inv014Harness.assertThumbnailsSubsetOfOpenTabs(appState, context: "step \(step)")
                }

                // Drain remaining pending snapshot callbacks after closing all windows
                for w in Array(appState.windows) {
                    appState.unregisterWindow(w)
                }
                while !engine.pendingSnapshots.isEmpty {
                    let req = engine.pendingSnapshots.removeFirst()
                    req.completion(sampleImg)
                    try Inv014Harness.assertThumbnailsSubsetOfOpenTabs(appState, context: "post-unregister completion")
                }
            }

            // 2. CE-1: SafariumNativeUIController.onTabRemoved does NOT cancel or remove
            //    AppState.thumbnailCaptureTasks[removedId].
            #if SAFARIUM_NATIVE_FRAMEWORK
            do {
                _ = NSApplication.shared
                let nsWin = NSWindow(
                    contentRect: NSRect(x: -16000, y: -16000, width: 900, height: 600),
                    styleMask: [.titled, .closable, .resizable],
                    backing: .buffered,
                    defer: false
                )
                nsWin.isReleasedWhenClosed = false

                var hostAPI = SafariumHostAPI()
                hostAPI.abi_version = SAFARIUM_ABI_VERSION
                hostAPI.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
                var uiAPI = SafariumUIAPI()
                let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
                try ptkAssert(ok, "SafariumUIEntryPoint returned false")

                let browserId: SafariumBrowserId = 9001
                let tabId1: SafariumTabId = 9101
                let tabId2: SafariumTabId = 9102
                let appState = try inv014ExtractControllerAppState(from: uiAPI)

                defer {
                    uiAPI.on_browser_closing?(uiAPI.user_data, browserId)
                    uiAPI.on_shutdown?(uiAPI.user_data)
                    Inv014Harness.flushMainQueue()
                    nsWin.contentView = nil
                    nsWin.close()
                }

                // Use isPrivate: true so PersistenceManager.shared history is never touched.
                uiAPI.on_browser_created?(uiAPI.user_data, browserId, Unmanaged.passUnretained(nsWin).toOpaque(), true)
                "https://example.com/one".withCString { u1 in
                    uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabId1, 0, true, false, u1)
                }
                "https://example.com/two".withCString { u2 in
                    uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabId2, 1, false, false, u2)
                }

                guard let winState = appState.windows.first(where: { $0.tabs.count == 2 }) else {
                    try ptkFail("on_tab_inserted did not populate 2 tabs in BrowserWindowState")
                }
                let removedTabUUID = winState.tabs[0].id

                // Transition tabId1 from loading -> finished so AppState schedules thumbnailCaptureTasks[removedTabUUID].
                inv014SendNavigationState(uiAPI: uiAPI, browserId: browserId, tabId: tabId1, url: "https://example.com/one", title: "One", isLoading: true)
                inv014SendNavigationState(uiAPI: uiAPI, browserId: browserId, tabId: tabId1, url: "https://example.com/one", title: "One", isLoading: false)

                let tasksBeforeRemove = try Inv014Harness.extractThumbnailCaptureTasks(from: appState)
                guard let scheduledTask = tasksBeforeRemove[removedTabUUID] else {
                    try ptkFail("Expected scheduleThumbnailCapture to populate thumbnailCaptureTasks[\(removedTabUUID)]")
                }
                try ptkAssert(!scheduledTask.isCancelled, "Precondition failed: scheduled thumbnail task already cancelled")

                // Host closes tabId1 via on_tab_removed.
                uiAPI.on_tab_removed?(uiAPI.user_data, browserId, tabId1, 0)
                try Inv014Harness.assertThumbnailsSubsetOfOpenTabs(appState, context: "after on_tab_removed")

                let tasksAfterRemove = try Inv014Harness.extractThumbnailCaptureTasks(from: appState)
                guard let leakedTask = tasksAfterRemove[removedTabUUID] else {
                    try ptkFail("Expected onTabRemoved to leave thumbnailCaptureTasks[\(removedTabUUID)] uncleaned on HEAD, but it was removed")
                }
                try ptkAssert(
                    !leakedTask.isCancelled,
                    "Expected onTabRemoved to leave thumbnailCaptureTasks[\(removedTabUUID)] uncancelled on HEAD"
                )

                // Even after on_browser_closing -> unregisterWindow, the already-removed tab's task remains orphaned.
                uiAPI.on_browser_closing?(uiAPI.user_data, browserId)
                let tasksAfterWindowClose = try Inv014Harness.extractThumbnailCaptureTasks(from: appState)
                try ptkAssert(
                    tasksAfterWindowClose[removedTabUUID] != nil,
                    "Expected orphaned thumbnailCaptureTasks[\(removedTabUUID)] to survive unregisterWindow"
                )
                leakedTask.cancel()

                witnesses.append(
                    "CE-1(onTabRemoved task leak): removed tab \(removedTabUUID) via on_tab_removed kept thumbnailCaptureTasks[\(removedTabUUID)] present (isCancelled=false) and orphaned past on_browser_closing"
                )
            }
            #endif

            // 3. CE-2: AppState.closeTab leaves BrowserWindowState.separateFullscreenSnapshots[tabId]
            //    (and separateFullscreenTabIds) retained after tab closure.
            try Inv014Harness.withIsolatedAppState { appState, _ in
                let win = appState.registerWindow(isPrivate: false, initialURL: "https://video.example.com")
                _ = appState.createTab(in: win, urlString: "https://other.example.com", select: false)
                let targetId = win.tabs[0].id
                win.separateFullscreenTabIds.insert(targetId)
                win.separateFullscreenSnapshots[targetId] = Inv014Harness.makeSolidImage(width: 240, height: 160)

                appState.closeTab(targetId, in: win)
                try Inv014Harness.assertThumbnailsSubsetOfOpenTabs(appState, context: "after closeTab with separateFullscreenSnapshot")

                try ptkAssert(
                    win.separateFullscreenSnapshots[targetId] != nil && win.separateFullscreenTabIds.contains(targetId),
                    "Expected AppState.closeTab to leave separateFullscreenSnapshots/separateFullscreenTabIds stale on HEAD"
                )
                witnesses.append(
                    "CE-2(closeTab separateFullscreenSnapshots leak): closeTab(\(targetId)) cleared tabThumbnails but retained separateFullscreenSnapshots[\(targetId)] and separateFullscreenTabIds"
                )
            }

            return witnesses.joined(separator: "; ")
        }
    }
}
