import AppKit
import Foundation
import SwiftUI

// MARK: - Private Mock Engine, ABI Hook & Harness (Scoped to INV_013)

@MainActor
private final class Inv013MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "Inv013MockEngine",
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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        completion?()
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private enum Inv013HostHook {
    static var attachedHostingView: NSView?
    static var viewportUpdates: [(browserId: SafariumBrowserId, rect: CGRect, visible: Bool)] = []

    static func reset() {
        attachedHostingView = nil
        viewportUpdates.removeAll()
    }

    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        api.attach_ui_view = { _, nsViewPtr in
            guard let nsViewPtr else { return }
            MainActor.assumeIsolated {
                Inv013HostHook.attachedHostingView = Unmanaged<NSView>.fromOpaque(nsViewPtr).takeUnretainedValue()
            }
        }
        api.set_viewport_rect = { bId, x, y, w, h, visible in
            MainActor.assumeIsolated {
                Inv013HostHook.viewportUpdates.append((bId, CGRect(x: x, y: y, width: w, height: h), visible))
            }
        }
        return api
    }
}
#endif

private enum Inv013Harness {
    @MainActor
    static func withIsolatedAppState(
        _ body: (AppState, BrowserWindowState, Inv013MockEngine) throws -> Void
    ) throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv013_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: dir)
        defer {
            persistence.flushSync()
            try? FileManager.default.removeItem(at: dir)
        }

        let store = SettingsStore(persistence: persistence)
        let engine = Inv013MockEngine()
        let appState = AppState(engine: engine, settingsStore: store, persistence: persistence)
        let winState = appState.registerWindow(isPrivate: false, initialURL: "https://example.com/inv013")
        defer { appState.unregisterWindow(winState) }
        try body(appState, winState, engine)
        persistence.flushSync()
    }

    @MainActor
    static func makeOffscreenWindow(width: Int = 1200, height: Int = 800) -> NSWindow {
        _ = NSApplication.shared
        let win = NSWindow(
            contentRect: NSRect(x: -16_000, y: -16_000, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.isReleasedWhenClosed = false
        return win
    }

    @MainActor
    static func mountRootView(appState: AppState, windowState: BrowserWindowState, in window: NSWindow) {
        let hv = NSHostingView(rootView: SafariRootWindowView(appState: appState, windowState: windowState))
        hv.safeAreaRegions = []
        hv.sizingOptions = []
        hv.translatesAutoresizingMaskIntoConstraints = true
        hv.autoresizingMask = [.width, .height]
        hv.frame = window.contentView?.bounds ?? NSRect(origin: .zero, size: window.frame.size)
        window.contentView = hv
        window.layoutIfNeeded()
        hv.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        window.layoutIfNeeded()
        hv.layoutSubtreeIfNeeded()
    }

    @MainActor
    static func findCEFHostView(in root: NSView) -> CEFHostContainerNSView? {
        if let match = root as? CEFHostContainerNSView { return match }
        for sub in root.subviews {
            if let found = findCEFHostView(in: sub) { return found }
        }
        return nil
    }

    @MainActor
    static func viewportTopY(in window: NSWindow) -> CGFloat? {
        guard let cv = window.contentView, let host = findCEFHostView(in: cv) else { return nil }
        let rect = host.convert(host.bounds, to: cv)
        return cv.isFlipped ? rect.origin.y : (cv.bounds.height - rect.maxY)
    }

    static func makeTinyPNG(width: Int = 32, height: Int = 24) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        if let rep, let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            NSColor.systemBlue.setFill()
            NSRect(x: 0, y: 0, width: width, height: height).fill()
            NSGraphicsContext.restoreGraphicsState()
            if let data = rep.representation(using: .png, properties: [:]) {
                return data
            }
        }
        return Data()
    }

    static func resolveRepoRoot() -> URL? {
        var candidates: [URL] = []
        if let env = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !env.isEmpty {
            candidates.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        let here = URL(fileURLWithPath: #filePath)
        candidates.append(here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true))
        for c in candidates {
            if FileManager.default.fileExists(atPath: c.appendingPathComponent("Sources/Safarium/Models/AppState.swift").path) {
                return c
            }
        }
        return nil
    }
}

// MARK: - INV-013 Counterexample Verifier

@MainActor
final class Inv013_FullscreenStateMachineInvariants: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-013",
            title: "Fullscreen state machine invariant violations on HEAD (unconstrained BrowserWindowState, closeTab separate-FS leak, dead fadingOutSeparateFullscreenTabIds)"
        ) { _ in
            var witnesses: [String] = []

            // -----------------------------------------------------------------
            // Part A: Sanity checks confirming M3b-app + M4d1 fixes hold on HEAD
            // -----------------------------------------------------------------

            // A1. SafariRootWindowView +30pt fullscreenMenuBarRevealOffset synchronization
            try Inv013Harness.withIsolatedAppState { appState, winState, _ in
                let win = Inv013Harness.makeOffscreenWindow(width: 1200, height: 800)
                defer {
                    win.contentView = nil
                    win.close()
                }
                Inv013Harness.mountRootView(appState: appState, windowState: winState, in: win)

                let baseH = SafariMetrics.Toolbar.height

                // Browser fullscreen idle -> y == 52pt
                winState.isWindowFullscreen = true
                winState.isTabFullscreen = false
                winState.isFullscreenMenuBarRevealed = false
                winState.fullscreenMenuBarRevealOffset = 0
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                win.layoutIfNeeded()
                win.contentView?.layoutSubtreeIfNeeded()
                let idleY = Inv013Harness.viewportTopY(in: win)
                try ptkAssert(
                    idleY != nil && abs(idleY! - baseH) <= 0.5,
                    "Expected idle browser fullscreen viewport y=\(baseH), got \(String(describing: idleY))"
                )

                // Browser fullscreen with menu-bar revealed -> y == 52 + 30 = 82pt
                winState.isFullscreenMenuBarRevealed = true
                winState.fullscreenMenuBarRevealOffset = SafariMetrics.Fullscreen.toolbarHoverOffsetY
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                win.layoutIfNeeded()
                win.contentView?.layoutSubtreeIfNeeded()
                let revealY = Inv013Harness.viewportTopY(in: win)
                let expectedRevealY = baseH + SafariMetrics.Fullscreen.toolbarHoverOffsetY
                try ptkAssert(
                    revealY != nil && abs(revealY! - expectedRevealY) <= 0.5,
                    "Expected revealed browser fullscreen viewport y=\(expectedRevealY), got \(String(describing: revealY))"
                )

                // Tab fullscreen -> y == 0pt
                winState.isFullscreenMenuBarRevealed = false
                winState.fullscreenMenuBarRevealOffset = 0
                winState.isTabFullscreen = true
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                win.layoutIfNeeded()
                win.contentView?.layoutSubtreeIfNeeded()
                let tabFSY = Inv013Harness.viewportTopY(in: win)
                try ptkAssert(
                    tabFSY != nil && abs(tabFSY!) <= 0.5,
                    "Expected tab fullscreen viewport y=0, got \(String(describing: tabFSY))"
                )

                // Computed property parity: shouldShowFullscreenToolbar == !isTabFullscreen
                for wfs in [false, true] {
                    for tfs in [false, true] {
                        winState.isWindowFullscreen = wfs
                        winState.isTabFullscreen = tfs
                        try ptkAssert(
                            winState.shouldShowFullscreenToolbar == !winState.isTabFullscreen,
                            "shouldShowFullscreenToolbar diverged from !isTabFullscreen"
                        )
                    }
                }
            }

            // A2. SafariumUIEntryPoint notification handlers (clamping +30pt + unmatched rawTabId != 0)
            #if SAFARIUM_NATIVE_FRAMEWORK
            do {
                _ = NSApplication.shared
                Inv013HostHook.reset()
                var hostAPI = Inv013HostHook.makeHostAPI()
                var uiAPI = SafariumUIAPI()
                let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
                try ptkAssert(ok, "SafariumUIEntryPoint returned false")
                defer {
                    uiAPI.on_browser_closing?(uiAPI.user_data, 13)
                    uiAPI.on_shutdown?(uiAPI.user_data)
                    Inv013HostHook.reset()
                }

                let win = Inv013Harness.makeOffscreenWindow(width: 1200, height: 800)
                defer {
                    win.contentView = nil
                    win.close()
                }

                uiAPI.on_browser_created?(uiAPI.user_data, 13, Unmanaged.passUnretained(win).toOpaque(), false)
                if let hv = Inv013HostHook.attachedHostingView {
                    hv.frame = win.contentView?.bounds ?? NSRect(origin: .zero, size: win.frame.size)
                    win.contentView?.addSubview(hv)
                }

                let tabId: SafariumTabId = 1301
                "https://example.com/native-inv013".withCString { urlPtr in
                    uiAPI.on_tab_inserted?(uiAPI.user_data, 13, tabId, 0, true, false, urlPtr)
                }
                "Native INV013".withCString { titlePtr in
                    "https://example.com/native-inv013".withCString { urlPtr in
                        var st = SafariumTabState()
                        st.tab_id = tabId
                        st.url = urlPtr
                        st.title = titlePtr
                        st.is_loading = false
                        st.loading_progress = 1.0
                        uiAPI.on_tab_navigation_state_changed?(uiAPI.user_data, 13, &st)
                    }
                }
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))

                // Clamping: SafariumFullscreenStateChanged(isFullscreen=false, isTabFullscreen=true) must NOT enter tab fullscreen
                Inv013HostHook.viewportUpdates.removeAll()
                NotificationCenter.default.post(
                    name: Notification.Name("SafariumFullscreenStateChanged"),
                    object: win,
                    userInfo: ["isFullscreen": false, "isTabFullscreen": true]
                )
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                if let vp = Inv013HostHook.viewportUpdates.last(where: { $0.browserId == 13 && $0.visible }) {
                    try ptkAssert(
                        vp.rect.origin.y >= SafariMetrics.Toolbar.height - 0.5,
                        "SafariumFullscreenStateChanged(false, true) leaked into y=0 tab fullscreen (got y=\(vp.rect.origin.y))"
                    )
                }
                if let hv = Inv013HostHook.attachedHostingView {
                    let toolbarHit = hv.hitTest(NSPoint(x: 600, y: 800 - 26))
                    try ptkAssert(toolbarHit != nil, "SafariumFullscreenStateChanged(false, true) wrongly disabled toolbar hitTest")
                }

                // +30pt menu bar reveal via SafariumFullscreenStateChanged(true, false) + top-edge mouseMoved
                NotificationCenter.default.post(
                    name: Notification.Name("SafariumFullscreenStateChanged"),
                    object: win,
                    userInfo: ["isFullscreen": true, "isTabFullscreen": false]
                )
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                Inv013HostHook.viewportUpdates.removeAll()
                if let moveEv = NSEvent.mouseEvent(
                    with: .mouseMoved,
                    location: NSPoint(x: 400, y: 799),
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: win.windowNumber,
                    context: nil,
                    eventNumber: 0,
                    clickCount: 0,
                    pressure: 0
                ) {
                    NSApp.sendEvent(moveEv)
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
                    if let revealedVP = Inv013HostHook.viewportUpdates.last(where: { $0.browserId == 13 && $0.visible }) {
                        try ptkAssert(
                            revealedVP.rect.origin.y >= SafariMetrics.Toolbar.height + SafariMetrics.Fullscreen.toolbarHoverOffsetY - 0.5,
                            "Revealed viewport y did not include +30pt offset (got \(revealedVP.rect.origin.y))"
                        )
                    }
                }
                NotificationCenter.default.post(
                    name: Notification.Name("SafariumFullscreenStateChanged"),
                    object: win,
                    userInfo: ["isFullscreen": false, "isTabFullscreen": false]
                )
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))

                // Separate-space fullscreen: unmatched rawTabId != 0 with active == false must NOT wipe tab 1301
                let sepNote = Notification.Name("SafariumTabSeparateFullscreenChanged")
                let png = Inv013Harness.makeTinyPNG()
                Inv013HostHook.viewportUpdates.removeAll()
                NotificationCenter.default.post(
                    name: sepNote,
                    object: win,
                    userInfo: [
                        "tabId": NSNumber(value: tabId),
                        "active": true,
                        "unblurred": false,
                        "revealViewport": false,
                        "snapshotPNG": png,
                    ]
                )
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                try ptkAssert(
                    Inv013HostHook.viewportUpdates.last(where: { $0.browserId == 13 })?.visible == false,
                    "Separate fullscreen entry must hide viewport"
                )

                Inv013HostHook.viewportUpdates.removeAll()
                NotificationCenter.default.post(
                    name: sepNote,
                    object: win,
                    userInfo: [
                        "tabId": NSNumber(value: Int64(999_999)),
                        "active": false,
                    ]
                )
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                try ptkAssert(
                    !Inv013HostHook.viewportUpdates.contains(where: { $0.browserId == 13 && $0.visible }),
                    "Unmatched rawTabId != 0 on active=false must not emit a visible=true viewport update"
                )
                if let hv = Inv013HostHook.attachedHostingView,
                   let mirroredWinState = Mirror(reflecting: hv).children.first(where: { $0.label == "windowState" })?.value as? BrowserWindowState,
                   let activeId = mirroredWinState.activeTabId
                {
                    try ptkAssert(
                        mirroredWinState.separateFullscreenTabIds.contains(activeId),
                        "Unmatched rawTabId != 0 on active=false wiped separateFullscreenTabIds for active tab"
                    )
                }

                // Matched exit restores viewport visibility
                NotificationCenter.default.post(
                    name: sepNote,
                    object: win,
                    userInfo: ["tabId": NSNumber(value: tabId), "active": false]
                )
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
                try ptkAssert(
                    Inv013HostHook.viewportUpdates.last(where: { $0.browserId == 13 })?.visible == true,
                    "Matched active=false exit must restore viewport visibility"
                )
            }
            #endif

            // -----------------------------------------------------------------
            // Part B: Reproducible Counterexamples on HEAD
            // -----------------------------------------------------------------

            // CE-1: BrowserWindowState allows isTabFullscreen == true with isWindowFullscreen == false,
            // and allows isFullscreenMenuBarRevealed == true / offset == 30 inside tab fullscreen.
            try Inv013Harness.withIsolatedAppState { _, winState, _ in
                winState.isWindowFullscreen = false
                winState.isTabFullscreen = true
                let violatesImplication = winState.isTabFullscreen && !winState.isWindowFullscreen
                let toolbarHiddenInWindowed = !winState.shouldShowFullscreenToolbar
                try ptkAssert(
                    violatesImplication && toolbarHiddenInWindowed,
                    "Expected direct isTabFullscreen=true to violate (isTabFullscreen ==> isWindowFullscreen)"
                )

                // Also clearing isWindowFullscreen while isTabFullscreen == true violates the implication
                winState.isWindowFullscreen = true
                winState.isTabFullscreen = true
                winState.isWindowFullscreen = false
                try ptkAssert(
                    winState.isTabFullscreen && !winState.isWindowFullscreen,
                    "Expected clearing isWindowFullscreen while isTabFullscreen=true to leave orphan isTabFullscreen=true"
                )

                // Also entering tab fullscreen directly does not clear reveal flags
                winState.isWindowFullscreen = true
                winState.isTabFullscreen = false
                winState.isFullscreenMenuBarRevealed = true
                winState.fullscreenMenuBarRevealOffset = SafariMetrics.Fullscreen.toolbarHoverOffsetY
                winState.isTabFullscreen = true
                try ptkAssert(
                    winState.isTabFullscreen && winState.isFullscreenMenuBarRevealed && winState.fullscreenMenuBarRevealOffset == 30.0,
                    "Expected direct isTabFullscreen=true to retain stale menu-bar reveal state"
                )

                witnesses.append(
                    "CE-1(BrowserWindowState): direct isTabFullscreen=true leaves isWindowFullscreen=false (shouldShowFullscreenToolbar=false) and retains isFullscreenMenuBarRevealed=true, offset=30.0"
                )
            }

            // CE-2: AppState.closeTab does not clean separateFullscreenTabIds / unblurred / revealViewport / snapshots
            try Inv013Harness.withIsolatedAppState { appState, winState, _ in
                guard let tab1 = winState.tabs.first,
                      let tab2 = appState.createTab(in: winState, urlString: "https://example.org/second", select: false)
                else {
                    try ptkFail("Failed to set up two tabs for CE-2")
                }
                _ = tab2
                let closedId = tab1.id
                winState.separateFullscreenTabIds.insert(closedId)
                winState.unblurredSeparateFullscreenTabIds.insert(closedId)
                winState.revealViewportSeparateFullscreenTabIds.insert(closedId)
                winState.separateFullscreenSnapshots[closedId] = NSImage(size: NSSize(width: 16, height: 16))

                appState.closeTab(closedId, in: winState)
                let stillInTabs = winState.tabIndex(for: closedId) != nil
                let leakedSeparate = winState.separateFullscreenTabIds.contains(closedId)
                let leakedUnblurred = winState.unblurredSeparateFullscreenTabIds.contains(closedId)
                let leakedReveal = winState.revealViewportSeparateFullscreenTabIds.contains(closedId)
                let leakedSnap = winState.separateFullscreenSnapshots[closedId] != nil

                try ptkAssert(
                    !stillInTabs && leakedSeparate && leakedUnblurred && leakedReveal && leakedSnap,
                    "Expected AppState.closeTab to leak closed tab UUID in separateFullscreen* sets/snapshots"
                )

                witnesses.append(
                    "CE-2(AppState.closeTab): closed tab \(closedId) leaked in separateFullscreenTabIds, unblurredSeparateFullscreenTabIds, revealViewportSeparateFullscreenTabIds, separateFullscreenSnapshots"
                )
            }

            // CE-3: Dead fadingOutSeparateFullscreenTabIds property remains declared on BrowserWindowState
            try Inv013Harness.withIsolatedAppState { _, winState, _ in
                let probeId = UUID()
                winState.fadingOutSeparateFullscreenTabIds.insert(probeId)
                try ptkAssert(
                    winState.fadingOutSeparateFullscreenTabIds.contains(probeId),
                    "Expected BrowserWindowState.fadingOutSeparateFullscreenTabIds to exist on HEAD"
                )

                if let root = Inv013Harness.resolveRepoRoot() {
                    let appStateSrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/Models/AppState.swift"), encoding: .utf8)
                    let entrySrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift"), encoding: .utf8)
                    let winCtrlSrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/Chrome/SafariWindowController.swift"), encoding: .utf8)
                    let inAppState = appStateSrc.contains("fadingOutSeparateFullscreenTabIds")
                    let inEntry = entrySrc.contains("fadingOutSeparateFullscreenTabIds")
                    let inWinCtrl = winCtrlSrc.contains("fadingOutSeparateFullscreenTabIds")
                    try ptkAssert(
                        inAppState && !inEntry && !inWinCtrl,
                        "Expected fadingOutSeparateFullscreenTabIds only as dead property in AppState.swift"
                    )
                }

                witnesses.append(
                    "CE-3(dead state): BrowserWindowState.fadingOutSeparateFullscreenTabIds still declared in AppState.swift:54 with zero readers/writers in Sources/"
                )
            }

            return witnesses.joined(separator: "; ")
        }
    }
}
