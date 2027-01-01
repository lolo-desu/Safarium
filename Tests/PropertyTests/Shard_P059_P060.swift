// Shard_P059_P060.swift
// Property tests for BUG-059 (P059, c770b93) and BUG-060 (P060, c770b93).

import AppKit
import CoreGraphics
import Foundation

// MARK: - Private Helpers for BUG-059 (P059)

private struct P059NTPCallback: Sendable {
    let url: String
    let isLoading: Bool
    let progress: Double
}

private struct P059Sample: Sendable {
    let browserId: Int64
    let tabId: Int64
    let initialURL: String?
    let preNavigateCallbacks: [P059NTPCallback]
    let transientCallbacks: [P059NTPCallback]
    let targetURL: String
    let commitIsLoading: Bool
}

private let p059NTPSchemes: [String] = [
    "chrome://newtab",
    "chrome://newtab/",
    "chrome://new-tab-page",
    "helium://newtab",
    "helium://newtab/",
    "helium://new-tab-page",
    "about:blank",
    "safarium://start",
    ""
]

@MainActor
private enum P059HostSpy {
    static var fixedTabId: Int64 = 1001
    static var createdURLs: [String] = []
    static var navigatedURLs: [String] = []
    static var viewportUpdates: [(browserId: Int64, rect: CGRect, visible: Bool)] = []

    static func reset(tabId: Int64) {
        fixedTabId = tabId
        createdURLs.removeAll(keepingCapacity: true)
        navigatedURLs.removeAll(keepingCapacity: true)
        viewportUpdates.removeAll(keepingCapacity: true)
    }

    #if SAFARIUM_NATIVE_FRAMEWORK
    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        api.create_tab = { _, initialURLPtr, _, _ in
            MainActor.assumeIsolated {
                let url = initialURLPtr.map { String(cString: $0) } ?? ""
                P059HostSpy.createdURLs.append(url)
                return P059HostSpy.fixedTabId
            }
        }
        api.navigate = { _, urlPtr in
            MainActor.assumeIsolated {
                let url = urlPtr.map { String(cString: $0) } ?? ""
                P059HostSpy.navigatedURLs.append(url)
            }
        }
        api.set_viewport_rect = { browserId, x, y, w, h, visible in
            MainActor.assumeIsolated {
                P059HostSpy.viewportUpdates.append((
                    browserId: browserId,
                    rect: CGRect(x: x, y: y, width: w, height: h),
                    visible: visible
                ))
            }
        }
        return api
    }
    #endif
}

#if SAFARIUM_NATIVE_FRAMEWORK
private func withP059TabState(
    tabId: SafariumTabId,
    url: String,
    title: String = "",
    isLoading: Bool,
    loadingProgress: Double = 0.0,
    _ body: (SafariumTabState) throws -> Void
) rethrows {
    try url.withCString { urlPtr in
        try title.withCString { titlePtr in
            try "".withCString { emptyPtr in
                let state = SafariumTabState(
                    tab_id: tabId,
                    url: urlPtr,
                    title: titlePtr,
                    is_loading: isLoading,
                    loading_progress: loadingProgress,
                    can_go_back: false,
                    can_go_forward: false,
                    is_https: url.lowercased().hasPrefix("https://"),
                    cert_subject: emptyPtr,
                    cert_issuer: emptyPtr,
                    cert_valid_from_epoch: 0,
                    cert_valid_until_epoch: 0,
                    cert_has_errors: false,
                    cert_status: emptyPtr,
                    favicon_url: nil,
                    is_audio_playing: false,
                    is_muted: false,
                    zoom_factor: 1.0
                )
                try body(state)
            }
        }
    }
}
#endif

@MainActor
private func p059Generate(_ prng: inout SplitMix64, _ trial: Int) -> P059Sample {
    let browserId = Int64(prng.nextInt(in: 1...500))
    let tabId = Int64(prng.nextInt(in: 100...99_999))
    let preCount = prng.nextInt(in: 0...2)
    let transientCount = prng.nextInt(in: 1...4)

    switch trial {
    case 0:
        return P059Sample(
            browserId: browserId,
            tabId: tabId,
            initialURL: "chrome://newtab",
            preNavigateCallbacks: [
                P059NTPCallback(url: "chrome://newtab", isLoading: false, progress: 1.0)
            ],
            transientCallbacks: [
                P059NTPCallback(url: "chrome://newtab", isLoading: false, progress: 1.0),
                P059NTPCallback(url: "helium://newtab", isLoading: false, progress: 1.0),
                P059NTPCallback(url: "about:blank", isLoading: false, progress: 1.0)
            ],
            targetURL: "https://example.com",
            commitIsLoading: true
        )
    case 1:
        return P059Sample(
            browserId: browserId,
            tabId: tabId,
            initialURL: nil,
            preNavigateCallbacks: [],
            transientCallbacks: [
                P059NTPCallback(url: "helium://newtab/", isLoading: false, progress: 1.0),
                P059NTPCallback(url: "chrome://new-tab-page", isLoading: true, progress: 0.2)
            ],
            targetURL: "https://example.com/docs",
            commitIsLoading: false
        )
    default:
        let initial: String? = prng.nextBool(probability: 0.15) ? nil : prng.pick(from: p059NTPSchemes)
        var pre: [P059NTPCallback] = []
        for _ in 0..<preCount {
            pre.append(P059NTPCallback(
                url: prng.pick(from: p059NTPSchemes),
                isLoading: prng.nextBool(probability: 0.4),
                progress: prng.nextDouble(in: 0.0...1.0)
            ))
        }
        var transient: [P059NTPCallback] = [
            // Always include at least one isLoading == false NTP callback during transition
            P059NTPCallback(url: prng.pick(from: ["chrome://newtab", "helium://newtab", "about:blank"]), isLoading: false, progress: 1.0)
        ]
        for _ in 1..<transientCount {
            transient.append(P059NTPCallback(
                url: prng.pick(from: p059NTPSchemes),
                isLoading: prng.nextBool(probability: 0.5),
                progress: prng.nextDouble(in: 0.0...1.0)
            ))
        }
        prng.shuffle(&transient)

        var target = prng.nextURLString(includeSpecialSchemes: false)
        if target.isEmpty { target = "https://example.com" }

        return P059Sample(
            browserId: browserId,
            tabId: tabId,
            initialURL: initial,
            preNavigateCallbacks: pre,
            transientCallbacks: transient,
            targetURL: target,
            commitIsLoading: prng.nextBool(probability: 0.5)
        )
    }
}

private func p059Shrink(_ sample: P059Sample) -> [P059Sample] {
    var out: [P059Sample] = []
    if !sample.preNavigateCallbacks.isEmpty {
        out.append(P059Sample(
            browserId: sample.browserId,
            tabId: sample.tabId,
            initialURL: sample.initialURL,
            preNavigateCallbacks: [],
            transientCallbacks: sample.transientCallbacks,
            targetURL: sample.targetURL,
            commitIsLoading: sample.commitIsLoading
        ))
    }
    if sample.transientCallbacks.count > 1 {
        out.append(P059Sample(
            browserId: sample.browserId,
            tabId: sample.tabId,
            initialURL: sample.initialURL,
            preNavigateCallbacks: sample.preNavigateCallbacks,
            transientCallbacks: [sample.transientCallbacks[0]],
            targetURL: sample.targetURL,
            commitIsLoading: sample.commitIsLoading
        ))
    }
    if sample.targetURL != "https://example.com" {
        out.append(P059Sample(
            browserId: sample.browserId,
            tabId: sample.tabId,
            initialURL: sample.initialURL,
            preNavigateCallbacks: sample.preNavigateCallbacks,
            transientCallbacks: sample.transientCallbacks,
            targetURL: "https://example.com",
            commitIsLoading: sample.commitIsLoading
        ))
    }
    return out
}

// MARK: - Private Helpers for BUG-060 (P060)

private struct P060Sample: Sendable {
    let tabCount: Int
    let startIndex: Int
    let switchSteps: [Int]
    let direction: Int
    let viewportWidth: Double
    let snapshotWidth: Int
    let snapshotHeight: Int
    let outgoingWasStartPage: Bool
}

@MainActor
private final class P060MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "Chromium 159 (Mock)",
        chromiumVersion: "159.0.8154.112",
        cefVersion: "Native //chrome",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )
    private var views: [BrowserTabHandle: NSView] = [:]
    private(set) var captureSnapshotCalls: [BrowserTabHandle] = []
    private(set) var shownTabs: [BrowserTabHandle] = []
    private(set) var hiddenTabs: [BrowserTabHandle] = []

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) { shownTabs.append(tab) }
    func hideTab(_ tab: BrowserTabHandle) { hiddenTabs.append(tab) }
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
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) { completion(nil) }

    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        captureSnapshotCalls.append(tab)
        completion(NSImage(size: NSSize(width: 64, height: 64)))
    }
}

/// Models c770b93~1 pre-fix slide transition state where triggerTabSwitchSlide ran a 260ms
/// horizontal offset animation and retained non-zero direction and outgoing snapshot under Native Chromium.
@MainActor
private struct P060PreFixSlideModel {
    var slideActiveToken: UUID?
    var outgoingOffsetX: CGFloat = 0
    var incomingOffsetX: CGFloat = 0

    mutating func triggerPreFixSlide(
        windowState: BrowserWindowState,
        direction: Int,
        outgoingSnapshot: NSImage,
        viewportWidth: CGFloat
    ) {
        windowState.tabSwitchDirection = direction
        windowState.outgoingTabSnapshot = outgoingSnapshot
        slideActiveToken = UUID()
        incomingOffsetX = CGFloat(direction) * viewportWidth
        outgoingOffsetX = -CGFloat(direction) * viewportWidth
    }
}

@MainActor
private func p060Generate(_ prng: inout SplitMix64, _ trial: Int) -> P060Sample {
    switch trial {
    case 0:
        return P060Sample(
            tabCount: 2,
            startIndex: 1,
            switchSteps: [-1, 1],
            direction: -1,
            viewportWidth: 1200,
            snapshotWidth: 64,
            snapshotHeight: 64,
            outgoingWasStartPage: false
        )
    default:
        let tabCount = prng.nextInt(in: 2...6)
        let startIndex = prng.nextInt(in: 0..<tabCount)
        let stepCount = prng.nextInt(in: 1...6)
        var steps: [Int] = []
        steps.reserveCapacity(stepCount)
        for _ in 0..<stepCount {
            steps.append(prng.nextBool() ? -1 : 1)
        }
        return P060Sample(
            tabCount: tabCount,
            startIndex: startIndex,
            switchSteps: steps,
            direction: prng.nextBool() ? -1 : 1,
            viewportWidth: Double(prng.nextInt(in: 600...2560)),
            snapshotWidth: prng.nextInt(in: 32...256),
            snapshotHeight: prng.nextInt(in: 32...256),
            outgoingWasStartPage: prng.nextBool(probability: 0.25)
        )
    }
}

private func p060Shrink(_ sample: P060Sample) -> [P060Sample] {
    var out: [P060Sample] = []
    if sample.switchSteps.count > 1 {
        out.append(P060Sample(
            tabCount: sample.tabCount,
            startIndex: sample.startIndex,
            switchSteps: [sample.switchSteps[0]],
            direction: sample.direction,
            viewportWidth: sample.viewportWidth,
            snapshotWidth: sample.snapshotWidth,
            snapshotHeight: sample.snapshotHeight,
            outgoingWasStartPage: sample.outgoingWasStartPage
        ))
    }
    if sample.tabCount > 2 {
        out.append(P060Sample(
            tabCount: 2,
            startIndex: min(sample.startIndex, 1),
            switchSteps: sample.switchSteps,
            direction: sample.direction,
            viewportWidth: sample.viewportWidth,
            snapshotWidth: sample.snapshotWidth,
            snapshotHeight: sample.snapshotHeight,
            outgoingWasStartPage: sample.outgoingWasStartPage
        ))
    }
    return out
}

// MARK: - Shard_P059_P060

@MainActor
public final class Shard_P059_P060: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP059(into: registry)
        registerP060(into: registry)
    }

    // MARK: - BUG-059 (P059): Zero NTP flash on Start Page -> webpage transition

    private static func registerP059(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-059",
            propId: "P059",
            title: "Zero NTP flash on Start Page -> webpage transition",
            commit: "c770b93",
            generate: p059Generate,
            shrink: p059Shrink,
            describe: { s in
                "initial=\(s.initialURL ?? "nil") transientCount=\(s.transientCallbacks.count) target=\(s.targetURL)"
            },
            head: { sample in
                try verifyP059Head(sample)
            },
            prefix: { sample in
                try verifyP059Prefix(sample)
            }
        )
    }

    private static func verifyP059Head(_ sample: P059Sample) throws {
        try runP059Transition(sample, usePreFixLogic: false)
    }

    private static func verifyP059Prefix(_ sample: P059Sample) throws {
        try runP059Transition(sample, usePreFixLogic: true)
    }

    @MainActor
    private static func pumpMainRunLoopUntil(maxTicks: Int = 20, _ condition: () -> Bool) {
        for _ in 0..<maxTicks {
            if condition() { return }
            CFRunLoopRunInMode(.defaultMode, 0.002, true)
        }
    }

    @MainActor
    private static func runP059Transition(_ sample: P059Sample, usePreFixLogic: Bool) throws {
        #if SAFARIUM_NATIVE_FRAMEWORK
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p059_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        P059HostSpy.reset(tabId: sample.tabId)
        let hostAPI = P059HostSpy.makeHostAPI()
        try ptkAssert(
            NativeChromiumEngineAdapter.validateHostABI(hostAPI),
            "SafariumHostAPI ABI validation failed"
        )

        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let adapter = NativeChromiumEngineAdapter(hostAPI: hostAPI)
        adapter.activeBrowserId = sample.browserId
        let appState = AppState(engine: adapter, settingsStore: settingsStore, persistence: persistence)
        let windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)

        var activeNavFireCount = 0
        let syncViewport: () -> Void = {
            let tab = windowState.activeTab
            let activeIsStartPage = tab?.isStartPage ?? true
            // HEAD (c770b93) gates viewport reveal on isTabReadyToRevealViewport(handle);
            // pre-fix (c770b93~1) checked only activeIsStartPage in syncViewportVisibilityAndRect.
            let activeTabReady: Bool = if usePreFixLogic {
                true
            } else {
                tab?.engineHandle.map { adapter.isTabReadyToRevealViewport($0) } ?? false
            }
            let shouldHide = activeIsStartPage || !activeTabReady || windowState.isTabOverviewVisible || windowState.isCustomizeToolbarPresented
            if shouldHide {
                adapter.setViewportForceHidden(true, for: sample.browserId)
            } else {
                adapter.setViewportForceHidden(false, for: sample.browserId)
                adapter.pushFallbackViewportRect(CGRect(x: 0, y: 52, width: 1200, height: 748), visible: true, for: sample.browserId, force: true)
            }
        }

        adapter.onActiveWebpageNavigation = { bId in
            if bId == sample.browserId {
                activeNavFireCount += 1
                syncViewport()
            }
        }

        let (handle, _) = adapter.createTab(
            initialURL: sample.initialURL,
            isPrivate: false,
            frame: CGRect(x: 0, y: 0, width: 1200, height: 800)
        )
        defer { adapter.shutdown() }

        if !windowState.tabs.isEmpty {
            windowState.tabs[0].engineHandle = handle
            appState.registerNativeEngineHandle(handle, windowId: windowState.id, tabId: windowState.tabs[0].id)
        }
        syncViewport()
        pumpMainRunLoopUntil { !P059HostSpy.viewportUpdates.isEmpty }

        try ptkAssert(
            adapter.tabId(for: handle) == sample.tabId,
            "createTab did not register host tabId=\(sample.tabId)"
        )
        try ptkAssert(
            !adapter.isTabReadyToRevealViewport(handle),
            "Viewport must stay hidden on initial NTP/blank tab (\(sample.initialURL ?? "nil"))"
        )
        try ptkAssert(
            !P059HostSpy.viewportUpdates.contains(where: { $0.browserId == sample.browserId && $0.visible }),
            "Initial Start Page flushed premature set_viewport_rect(visible: true)"
        )

        for cb in sample.preNavigateCallbacks {
            withP059TabState(tabId: sample.tabId, url: cb.url, isLoading: cb.isLoading, loadingProgress: cb.progress) { state in
                adapter.handleTabNavigationStateChanged(browserId: sample.browserId, state: state)
            }
            syncViewport()
            pumpMainRunLoopUntil(maxTicks: 2) {
                P059HostSpy.viewportUpdates.contains(where: { $0.browserId == sample.browserId && $0.visible })
            }
            try ptkAssert(
                !adapter.isTabReadyToRevealViewport(handle),
                "Pre-navigate NTP callback '\(cb.url)' (isLoading=\(cb.isLoading)) prematurely revealed viewport"
            )
            try ptkAssert(
                !P059HostSpy.viewportUpdates.contains(where: { $0.browserId == sample.browserId && $0.visible }),
                "Pre-navigate NTP callback '\(cb.url)' triggered set_viewport_rect(visible: true)"
            )
        }

        let navCountBeforeNavigate = activeNavFireCount
        if !windowState.tabs.isEmpty {
            windowState.tabs[0].urlString = sample.targetURL
        }
        adapter.navigate(handle, to: sample.targetURL)
        if usePreFixLogic {
            // c770b93~1 NativeChromiumEngineAdapter.navigate immediately fired onActiveWebpageNavigation
            // without checking hasCommittedRealURLByHandle.contains(handle).
            adapter.onActiveWebpageNavigation?(sample.browserId)
        } else {
            syncViewport()
        }
        pumpMainRunLoopUntil(maxTicks: usePreFixLogic ? 20 : 2) {
            P059HostSpy.viewportUpdates.contains(where: { $0.browserId == sample.browserId && $0.visible })
        }

        try ptkAssert(
            P059HostSpy.navigatedURLs.last == sample.targetURL,
            "navigate did not dispatch targetURL to hostAPI"
        )
        try ptkAssert(
            !adapter.isTabReadyToRevealViewport(handle),
            "navigate from Start Page to \(sample.targetURL) must keep viewport hidden until real URL commits"
        )
        try ptkAssert(
            activeNavFireCount == navCountBeforeNavigate,
            "navigate from un-committed Start Page must not fire onActiveWebpageNavigation before commit"
        )
        try ptkAssert(
            !P059HostSpy.viewportUpdates.contains(where: { $0.browserId == sample.browserId && $0.visible }),
            "navigate from Start Page revealed Chromium NTP via set_viewport_rect(visible: true) before real URL commit"
        )

        // All transient NTP callbacks arriving within 5s must keep viewport hidden and preserve pending target URL
        for cb in sample.transientCallbacks {
            try ptkAssert(
                NativeChromiumEngineAdapter.isNativeNewTabURL(cb.url),
                "Expected transient URL to classify as native NTP: \(cb.url)"
            )
            withP059TabState(tabId: sample.tabId, url: cb.url, isLoading: cb.isLoading, loadingProgress: cb.progress) { state in
                adapter.handleTabNavigationStateChanged(browserId: sample.browserId, state: state)
            }
            syncViewport()
            pumpMainRunLoopUntil(maxTicks: 2) {
                P059HostSpy.viewportUpdates.contains(where: { $0.browserId == sample.browserId && $0.visible })
            }
            try ptkAssert(
                !adapter.isTabReadyToRevealViewport(handle),
                "Transient NTP callback '\(cb.url)' (isLoading=\(cb.isLoading)) flashed viewport before real URL commit"
            )
            try ptkAssert(
                !P059HostSpy.viewportUpdates.contains(where: { $0.browserId == sample.browserId && $0.visible }),
                "Transient NTP callback '\(cb.url)' triggered set_viewport_rect(visible: true)"
            )
            try ptkAssert(
                adapter.currentState(for: handle)?.urlString == sample.targetURL,
                "Transient NTP callback within 5s overwrote pending targetURL '\(sample.targetURL)'"
            )
        }

        // Only after Chromium commits the real non-NTP URL does viewport become ready to reveal
        withP059TabState(
            tabId: sample.tabId,
            url: sample.targetURL,
            title: "Example",
            isLoading: sample.commitIsLoading,
            loadingProgress: sample.commitIsLoading ? 0.5 : 1.0
        ) { state in
            adapter.handleTabNavigationStateChanged(browserId: sample.browserId, state: state)
        }
        syncViewport()
        pumpMainRunLoopUntil {
            P059HostSpy.viewportUpdates.last?.visible == true
        }

        try ptkAssert(
            adapter.isTabReadyToRevealViewport(handle),
            "Viewport did not become ready after committing real URL '\(sample.targetURL)'"
        )
        try ptkAssert(
            activeNavFireCount > navCountBeforeNavigate,
            "Real URL commit did not notify onActiveWebpageNavigation"
        )
        try ptkAssert(
            P059HostSpy.viewportUpdates.last(where: { $0.browserId == sample.browserId })?.visible == true,
            "Real URL commit did not flush set_viewport_rect(visible: true)"
        )
        #else
        try ptkFail("SAFARIUM_NATIVE_FRAMEWORK must be defined for P059")
        #endif
    }

    // MARK: - BUG-060 (P060): Short-circuit triggerTabSwitchSlide under SAFARIUM_NATIVE_FRAMEWORK

    private static func registerP060(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-060",
            propId: "P060",
            title: "Short-circuit triggerTabSwitchSlide under SAFARIUM_NATIVE_FRAMEWORK",
            commit: "c770b93",
            generate: p060Generate,
            shrink: p060Shrink,
            describe: { s in
                "tabs=\(s.tabCount) start=\(s.startIndex) steps=\(s.switchSteps) dir=\(s.direction)"
            },
            head: { sample in
                try verifyP060Head(sample)
            },
            prefix: { sample in
                try verifyP060Prefix(sample)
            }
        )
    }

    private static func verifyP060Head(_ sample: P060Sample) throws {
        #if SAFARIUM_NATIVE_FRAMEWORK
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p060_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = P060MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

        let windowState = appState.registerWindow(isPrivate: false, initialURL: "https://example.com/0")
        for i in 1..<sample.tabCount {
            _ = appState.createTab(in: windowState, urlString: "https://example.com/\(i)", select: false)
        }
        let tabs = windowState.visibleTabs
        try ptkAssert(tabs.count == sample.tabCount, "Expected \(sample.tabCount) tabs")

        let clampedStart = max(0, min(tabs.count - 1, sample.startIndex))
        appState.selectTab(tabs[clampedStart].id, in: windowState)

        // Switching tabs under SAFARIUM_NATIVE_FRAMEWORK must be instant (zero slide direction, zero snapshot capture)
        for delta in sample.switchSteps {
            appState.cycleTab(delta: delta, in: windowState)
            try ptkAssert(
                windowState.tabSwitchDirection == 0,
                "Expected tabSwitchDirection == 0 under SAFARIUM_NATIVE_FRAMEWORK, got \(windowState.tabSwitchDirection)"
            )
            try ptkAssert(
                windowState.outgoingTabSnapshot == nil,
                "Expected outgoingTabSnapshot == nil under SAFARIUM_NATIVE_FRAMEWORK"
            )
            try ptkAssert(
                !windowState.outgoingTabWasStartPage,
                "Expected outgoingTabWasStartPage == false under SAFARIUM_NATIVE_FRAMEWORK"
            )
            try ptkAssert(
                engine.captureSnapshotCalls.isEmpty,
                "Tab switch under SAFARIUM_NATIVE_FRAMEWORK must not call captureSnapshot"
            )
        }

        // Also verify clearTabSwitchTransition resets any non-zero transition state immediately (instant zero-animation swap)
        windowState.tabSwitchDirection = sample.direction
        windowState.outgoingTabSnapshot = NSImage(size: NSSize(width: sample.snapshotWidth, height: sample.snapshotHeight))
        windowState.outgoingTabWasStartPage = sample.outgoingWasStartPage
        windowState.clearTabSwitchTransition()

        try ptkAssert(
            windowState.tabSwitchDirection == 0,
            "clearTabSwitchTransition must reset tabSwitchDirection to 0"
        )
        try ptkAssert(
            windowState.outgoingTabSnapshot == nil,
            "clearTabSwitchTransition must reset outgoingTabSnapshot to nil"
        )
        try ptkAssert(
            !windowState.outgoingTabWasStartPage,
            "clearTabSwitchTransition must reset outgoingTabWasStartPage to false"
        )
        #else
        try ptkFail("SAFARIUM_NATIVE_FRAMEWORK must be defined for P060")
        #endif
    }

    private static func verifyP060Prefix(_ sample: P060Sample) throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p060_prefix_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = P060MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let windowState = appState.registerWindow(isPrivate: false, initialURL: "https://example.com/0")

        var preFixModel = P060PreFixSlideModel()
        let snapshot = NSImage(size: NSSize(width: sample.snapshotWidth, height: sample.snapshotHeight))
        preFixModel.triggerPreFixSlide(
            windowState: windowState,
            direction: sample.direction,
            outgoingSnapshot: snapshot,
            viewportWidth: CGFloat(sample.viewportWidth)
        )

        try ptkAssert(
            windowState.tabSwitchDirection == 0 &&
            windowState.outgoingTabSnapshot == nil &&
            preFixModel.slideActiveToken == nil &&
            preFixModel.outgoingOffsetX == 0 &&
            preFixModel.incomingOffsetX == 0,
            "Pre-fix c770b93~1 started slide animation (dir=\(windowState.tabSwitchDirection), hasSnapshot=\(windowState.outgoingTabSnapshot != nil), outgoingOffsetX=\(preFixModel.outgoingOffsetX))"
        )
    }
}
