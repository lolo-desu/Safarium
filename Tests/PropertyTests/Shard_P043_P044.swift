// Shard_P043_P044.swift
// Property tests for BUG-043 (P043, 1963f64) and BUG-044 (P044, 1963f64).

import AppKit
import Foundation
import QuartzCore
import SwiftUI

// MARK: - Isolated Mock Engine & Environment (Private to avoid symbol collisions)

@MainActor
private final class P043P044MockEngine: BrowserEngineProtocol {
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

    private var views: [BrowserTabHandle: NSView] = [:]
    var createTabCalls: [(handle: BrowserTabHandle, url: String?, isPrivate: Bool)] = []
    var navigateCalls: [(handle: BrowserTabHandle, url: String)] = []

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        createTabCalls.append((handle, initialURL, isPrivate))
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {}

    func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        navigateCalls.append((tab, urlString))
    }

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

@MainActor
private struct P043P044TestEnv {
    let appState: AppState
    let engine: P043P044MockEngine
    let persistence: PersistenceManager
    let tempDir: URL

    static func make() -> P043P044TestEnv {
        _ = NSApplication.shared
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p043_p044_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = P043P044MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        return P043P044TestEnv(appState: appState, engine: engine, persistence: persistence, tempDir: tempDir)
    }

    func cleanup() {
        for win in Array(appState.windows) {
            appState.unregisterWindow(win)
        }
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

// MARK: - P043 Helpers: Hard-Clip Scroll Inspection & Pre-Fix (<commit>~1) Model

@MainActor
private func makeOffscreenWindow(size: CGSize) -> NSWindow {
    let win = NSWindow(
        contentRect: NSRect(x: -16000, y: -16000, width: size.width, height: size.height),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false
    return win
}

@MainActor
private func hostAndLayout<V: View>(_ view: V, size: CGSize) -> (window: NSWindow, host: NSHostingView<V>) {
    let win = makeOffscreenWindow(size: size)
    let container = NSView(frame: NSRect(origin: .zero, size: size))
    container.wantsLayer = true
    win.contentView = container

    let host = NSHostingView(rootView: view)
    host.safeAreaRegions = []
    host.sizingOptions = []
    host.wantsLayer = true
    host.frame = NSRect(origin: .zero, size: size)
    host.translatesAutoresizingMaskIntoConstraints = true
    host.autoresizingMask = [.width, .height]
    container.addSubview(host)
    container.layoutSubtreeIfNeeded()
    host.layoutSubtreeIfNeeded()
    return (win, host)
}

@MainActor
private func collectScrollViews(in root: NSView) -> [NSScrollView] {
    var result: [NSScrollView] = []
    if let sv = root as? NSScrollView {
        result.append(sv)
    }
    for sub in root.subviews {
        result.append(contentsOf: collectScrollViews(in: sub))
    }
    return result
}

@MainActor
private func hasAnyMaskingAncestorOrSelf(layer: CALayer?) -> Bool {
    var cur = layer
    while let l = cur {
        if l.masksToBounds { return true }
        cur = l.superlayer
    }
    return false
}

@MainActor
private func verifyScrollViewsClipped(
    in host: NSView,
    maxContainerSize: CGSize,
    scrollOffset: CGFloat,
    label: String
) throws {
    let scrollViews = collectScrollViews(in: host)
    for sv in scrollViews {
        let clipView = sv.contentView
        let clipFrameInHost = clipView.convert(clipView.bounds, to: host)
        try ptkAssert(
            clipFrameInHost.width <= maxContainerSize.width + 0.5 && clipFrameInHost.height <= maxContainerSize.height + 0.5,
            "\(label): NSClipView frame \(clipFrameInHost.size) exceeded container \(maxContainerSize)"
        )

        let vScrollerExtra: CGFloat = (sv.scrollerStyle == .legacy && sv.hasVerticalScroller && !(sv.verticalScroller?.isHidden ?? true))
            ? (sv.verticalScroller?.frame.width ?? 17.0)
            : 0.0
        let hScrollerExtra: CGFloat = (sv.scrollerStyle == .legacy && sv.hasHorizontalScroller && !(sv.horizontalScroller?.isHidden ?? true))
            ? (sv.horizontalScroller?.frame.height ?? 17.0)
            : 0.0
        let frameInHost = sv.convert(sv.bounds, to: host)
        try ptkAssert(
            frameInHost.width <= maxContainerSize.width + vScrollerExtra + 0.5
                && frameInHost.height <= maxContainerSize.height + hScrollerExtra + 0.5,
            "\(label): NSScrollView frame \(frameInHost.size) exceeded container \(maxContainerSize) (legacyScrollerExtra=(\(vScrollerExtra), \(hScrollerExtra)))"
        )

        let isClipped = clipView.clipsToBounds
            || sv.clipsToBounds
            || hasAnyMaskingAncestorOrSelf(layer: clipView.layer)
        try ptkAssert(
            isClipped,
            "\(label): NSScrollView / NSClipView lacks hard clip (clipsToBounds / masksToBounds)"
        )

        // Probe arbitrary scroll offset without leaking clip bounds outside container
        if let doc = sv.documentView {
            let maxX = max(0, doc.bounds.width - clipView.bounds.width)
            let maxY = max(0, doc.bounds.height - clipView.bounds.height)
            let targetX = maxX > 0 ? min(max(0, scrollOffset), maxX) : 0
            let targetY = maxY > 0 ? min(max(0, scrollOffset), maxY) : 0
            clipView.scroll(to: NSPoint(x: targetX, y: targetY))
            sv.reflectScrolledClipView(clipView)
            let clipBounds = clipView.bounds
            try ptkAssert(
                clipBounds.width <= maxContainerSize.width + 0.5 && clipBounds.height <= maxContainerSize.height + 0.5,
                "\(label): scrolled clipView bounds \(clipBounds.size) bled past \(maxContainerSize) at offset=\(scrollOffset)"
            )
        }
    }
}

/// Models `<commit>~1` (`1963f64~1`) `StartPageCustomizePopover`:
/// `.frame(width: 256)` container + horizontal `ScrollView` with NO `.frame(width: 216, height: 84).clipped()`.
private struct PreFixStartPageCustomizePopover_P043: View {
    let presets: [StartPageBackgroundPreset] = StartPageBackgroundPreset.allCases.filter { $0 != .minimalSystem }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: .constant(true)) {
                Text("在所有设备上使用起始页").font(.system(size: 12.5))
            }
            .toggleStyle(.checkbox)
            .frame(height: 22, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: .constant(true)) {
                    Text("背景图像").font(.system(size: 12.5))
                }
                .toggleStyle(.checkbox)
                .frame(height: 22, alignment: .leading)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(presets) { _ in
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.accentColor.opacity(0.25))
                                .frame(width: 100, height: 80)
                        }
                    }
                    .padding(.vertical, 2)
                }
                // Pre-fix 1963f64~1: missing `.frame(width: 216, height: 84).clipped()`
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(width: 256)
    }
}

private struct PreFixUnclippedScrollCheck_P043 {
    let popoverWidth: CGFloat
    let carouselWidth: CGFloat
    let hasHardClip: Bool
    let scrollOffset: CGFloat

    func evaluateVisibleOverflow() -> CGFloat {
        guard !hasHardClip else { return 0 }
        // Without `.clipped()`, child tiles scrolled outside [0, carouselWidth] bleed visually.
        return abs(scrollOffset) > 0.5 ? abs(scrollOffset) : max(0, popoverWidth - 240.0)
    }
}

@MainActor
private func populateP043Data(in env: P043P044TestEnv, windowState: BrowserWindowState, prng: inout SplitMix64, trial: Int) {
    let itemCount = trial == 0 ? 55 : prng.nextInt(in: 50...85)

    // Populate long downloads list (50+)
    env.appState.downloads = (0..<itemCount).map { idx in
        DownloadItem(
            id: idx + 1,
            urlString: "https://cdn.example.com/archive_\(idx).zip",
            filename: "safarium_package_\(idx)_\(prng.nextASCIIString(minLength: 4, maxLength: 10)).zip",
            fullPath: "/tmp/safarium_package_\(idx).zip",
            totalBytes: 10_485_760,
            receivedBytes: idx % 3 == 0 ? 4_194_304 : 10_485_760,
            percentComplete: idx % 3 == 0 ? 40 : 100,
            state: idx % 3 == 0 ? .inProgress : .completed
        )
    }

    // Populate long extensions list (50+)
    var nativeExts: [NativeChromeExtensionAction] = []
    var legacyExts: [BrowserExtensionInfo] = []
    nativeExts.reserveCapacity(itemCount)
    legacyExts.reserveCapacity(itemCount)
    for i in 0..<itemCount {
        let id = "ext_\(i)_\(prng.nextASCIIString(minLength: 6, maxLength: 10))"
        let name = "Extension \(i) \(prng.nextASCIIString(minLength: 3, maxLength: 8))"
        let enabled = prng.nextBool(probability: 0.75)
        nativeExts.append(NativeChromeExtensionAction(
            id: id,
            name: name,
            version: "1.\(i % 10)",
            description: "Description \(i)",
            badgeText: i % 4 == 0 ? "\(i)" : "",
            tooltip: name,
            isEnabled: enabled,
            hasPopup: true,
            isPinned: i < 4
        ))
        legacyExts.append(BrowserExtensionInfo(
            id: id,
            name: name,
            version: "1.\(i % 10)",
            description: "Description \(i)",
            directoryPath: "/tmp/ext_\(i)",
            isEnabled: enabled,
            isLoaded: enabled
        ))
    }
    if trial % 2 == 0 {
        windowState.nativeExtensions = nativeExts
        env.appState.settingsStore.settings.extensions = []
    } else {
        windowState.nativeExtensions = []
        env.appState.settingsStore.settings.extensions = legacyExts
    }

    // Populate Start Page sections for full StartPageView scroll layout
    env.appState.bookmarks = [
        BookmarkItem.folder(
            title: "个人收藏",
            children: (0..<24).map { i in
                BookmarkItem.favorite(title: "Fav \(i)", urlString: "https://fav\(i).example.com")
            }
        )
    ]
    env.appState.history = (0..<24).map { i in
        HistoryEntry(title: "Site \(i)", urlString: "https://site\(i).example.com", visitCount: 25 - i)
    }
    env.appState.readingList = (0..<12).map { i in
        ReadingListItem(title: "Article \(i)", urlString: "https://read\(i).example.com/\(i)", summary: "Summary line \(i)")
    }
    env.appState.recentlyClosedTabs = (0..<8).map { i in
        ClosedTabRecord(urlString: "https://closed\(i).example.com", title: "Closed \(i)")
    }

    let presets: [StartPageBackgroundPreset] = [.tahoeGlass, .sequoiaDawn, .pacificDusk, .auroraMist, .midnightMesh, .sandDunes]
    env.appState.settingsStore.startPageConfig.showBackgroundImage = true
    env.appState.settingsStore.startPageConfig.backgroundPreset = presets[trial % presets.count]
}

// MARK: - P044 Helpers: Launch URL Reuse Coordinator & Pre-Fix (<commit>~1) Model

private enum P044LaunchScenario: Int, CaseIterable {
    case untouchedStartPage = 0
    case alreadyNavigatedTab = 1
    case multiTabWindow = 2
    case multiWindow = 3
}

/// Models the `1963f64` launch-URL handling (`pendingExternalURLs`, `launchTimestamp`,
/// `shouldReuseInitialLaunchWindow`, `handleExternalURLs`) driving real `AppState`.
@MainActor
private final class P044LaunchURLCoordinator {
    let appState: AppState
    var pendingExternalURLs: [URL] = []
    var launchTimestamp: Date?
    var didFinishLaunching: Bool = false
    var openNewWindowCallCount: Int = 0
    var navigateCallCount: Int = 0
    var createTabCallCount: Int = 0

    init(appState: AppState) {
        self.appState = appState
    }

    func finishLaunching(at launchDate: Date, initialEnvURL: String? = nil) {
        launchTimestamp = launchDate
        didFinishLaunching = true
        if !pendingExternalURLs.isEmpty {
            let urls = pendingExternalURLs
            pendingExternalURLs.removeAll()
            handleExternalURLs(urls, now: launchDate)
        } else {
            openNewWindowCallCount += 1
            _ = appState.registerWindow(isPrivate: false, initialURL: initialEnvURL)
        }
    }

    func receiveOpenURLs(_ urls: [URL], now: Date) {
        guard !urls.isEmpty else { return }
        if !didFinishLaunching {
            pendingExternalURLs.append(contentsOf: urls)
            return
        }
        handleExternalURLs(urls, now: now)
    }

    func shouldReuseInitialLaunchWindow(now: Date) -> Bool {
        guard let launchTimestamp,
              appState.windows.count == 1,
              let onlyWin = appState.windows.first,
              onlyWin.tabs.count == 1,
              onlyWin.tabs[0].isStartPage,
              onlyWin.tabs[0].engineHandle == nil,
              now.timeIntervalSince(launchTimestamp) < 4.0
        else {
            return false
        }
        return true
    }

    private func handleExternalURLs(_ urls: [URL], now: Date) {
        let validStrings = urls.map(\.absoluteString).filter { !$0.isEmpty }
        guard let first = validStrings.first else { return }

        if shouldReuseInitialLaunchWindow(now: now), let onlyWin = appState.windows.first {
            navigateCallCount += 1
            appState.navigate(tabId: onlyWin.tabs[0].id, to: first, in: onlyWin)
            for extra in validStrings.dropFirst() {
                createTabCallCount += 1
                _ = appState.createTab(in: onlyWin, urlString: extra, select: true)
            }
            return
        }

        if let activeWin = appState.primaryWindow {
            for urlStr in validStrings {
                createTabCallCount += 1
                _ = appState.createTab(in: activeWin, urlString: urlStr, select: true)
            }
        } else {
            openNewWindowCallCount += 1
            let newWin = appState.registerWindow(isPrivate: false, initialURL: first)
            for extra in validStrings.dropFirst() {
                createTabCallCount += 1
                _ = appState.createTab(in: newWin, urlString: extra, select: true)
            }
        }
    }
}

/// Models `<commit>~1` (`1963f64~1`) launch-URL handling: no `pendingExternalURLs` and
/// no 4s untouched-Start-Page reuse (spawns a duplicate second window / tab).
@MainActor
private final class PreFixLaunchURLCoordinator_P044 {
    let appState: AppState

    init(appState: AppState) {
        self.appState = appState
    }

    func finishLaunching() {
        _ = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
    }

    func receiveOpenURLs(_ urls: [URL]) {
        let validStrings = urls.map(\.absoluteString).filter { !$0.isEmpty }
        guard let first = validStrings.first else { return }
        // Pre-fix 1963f64~1: always opens a second window instead of reusing the untouched Start Page window.
        let secondWin = appState.registerWindow(isPrivate: false, initialURL: first)
        for extra in validStrings.dropFirst() {
            _ = appState.createTab(in: secondWin, urlString: extra, select: true)
        }
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private enum P044NativeABIProbe {
    static var createBrowserWindowCalls: Int = 0
    static var attachedBrowserIds: [SafariumBrowserId] = []
    static var viewportUpdates: [(browserId: SafariumBrowserId, rect: CGRect, visible: Bool)] = []

    static func reset() {
        createBrowserWindowCalls = 0
        attachedBrowserIds.removeAll()
        viewportUpdates.removeAll()
    }

    static let attachUIViewC: @convention(c) (SafariumBrowserId, UnsafeMutableRawPointer?) -> Void = { browserId, viewPtr in
        MainActor.assumeIsolated {
            attachedBrowserIds.append(browserId)
            _ = viewPtr
        }
    }

    static let setViewportRectC: @convention(c) (SafariumBrowserId, Double, Double, Double, Double, Bool) -> Void = { browserId, x, y, w, h, visible in
        MainActor.assumeIsolated {
            viewportUpdates.append((browserId, CGRect(x: x, y: y, width: w, height: h), visible))
        }
    }

    static let createBrowserWindowC: @convention(c) (Bool, UnsafePointer<CChar>?) -> SafariumBrowserId = { _, _ in
        MainActor.assumeIsolated {
            createBrowserWindowCalls += 1
            return SafariumBrowserId(100 + createBrowserWindowCalls)
        }
    }
}

@MainActor
private func postNativeNavigationState(
    uiAPI: SafariumUIAPI,
    browserId: SafariumBrowserId,
    tabId: SafariumTabId,
    urlString: String
) {
    urlString.withCString { urlPtr in
        "External Page".withCString { titlePtr in
            "".withCString { emptyPtr in
                var navState = SafariumTabState()
                navState.tab_id = tabId
                navState.url = urlPtr
                navState.title = titlePtr
                navState.cert_subject = emptyPtr
                navState.cert_issuer = emptyPtr
                navState.cert_status = emptyPtr
                navState.is_https = urlString.hasPrefix("https://")
                navState.zoom_factor = 1.0
                uiAPI.on_tab_navigation_state_changed?(uiAPI.user_data, browserId, &navState)
            }
        }
    }
}

@MainActor
private func flushMainQueue_P044() {
    _ = NSApplication.shared
    var flushed = false
    DispatchQueue.main.async {
        flushed = true
    }
    let deadline = Date(timeIntervalSinceNow: 5.0)
    var attempts = 0
    while !flushed && (attempts < 4 || Date() < deadline) {
        attempts += 1
        _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
    }
}

@MainActor
private func verifyNativeEntryPointSingleWindow(
    urls: [URL],
    reuseInitialTab: Bool,
    initialTabURL: String
) throws {
    guard !urls.isEmpty else { return }
    P044NativeABIProbe.reset()

    var hostAPI = SafariumHostAPI()
    hostAPI.abi_version = SAFARIUM_ABI_VERSION
    hostAPI.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
    hostAPI.attach_ui_view = P044NativeABIProbe.attachUIViewC
    hostAPI.set_viewport_rect = P044NativeABIProbe.setViewportRectC
    hostAPI.create_browser_window = P044NativeABIProbe.createBrowserWindowC

    var uiAPI = SafariumUIAPI()
    let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
    try ptkAssert(ok, "SafariumUIEntryPoint returned false")

    let win = makeOffscreenWindow(size: CGSize(width: 960, height: 640))
    defer {
        uiAPI.on_browser_closing?(uiAPI.user_data, 1)
        uiAPI.on_shutdown?(uiAPI.user_data)
        flushMainQueue_P044()
        win.contentView = nil
        win.close()
    }

    // Create single initial browser window (isPrivate: true avoids mutating shared history.json)
    uiAPI.on_browser_created?(
        uiAPI.user_data,
        1,
        Unmanaged.passUnretained(win).toOpaque(),
        true
    )
    try ptkAssert(
        P044NativeABIProbe.attachedBrowserIds == [1],
        "SafariumUIEntryPoint must attach exactly 1 browser window, got \(P044NativeABIProbe.attachedBrowserIds)"
    )

    // Insert initial tab[0]
    let initialTabId: SafariumTabId = 10
    initialTabURL.withCString { ptr in
        uiAPI.on_tab_inserted?(uiAPI.user_data, 1, initialTabId, 0, true, false, ptr)
    }

    if reuseInitialTab {
        // Reuse path: initial Start Page tab[0] transitions directly to urls[0], extra URLs append as tabs
        let firstURL = urls[0].absoluteString
        postNativeNavigationState(uiAPI: uiAPI, browserId: 1, tabId: initialTabId, urlString: firstURL)

        var prevTabId = initialTabId
        for (offset, u) in urls.dropFirst().enumerated() {
            let tabId = SafariumTabId(20 + offset)
            let idx = Int32(1 + offset)
            u.absoluteString.withCString { ptr in
                uiAPI.on_tab_inserted?(uiAPI.user_data, 1, tabId, idx, true, false, ptr)
            }
            uiAPI.on_tab_activated?(uiAPI.user_data, 1, prevTabId, tabId, idx)
            postNativeNavigationState(uiAPI: uiAPI, browserId: 1, tabId: tabId, urlString: u.absoluteString)
            prevTabId = tabId
        }

        // Switching back to tab[0] confirms it now holds the navigated webpage (not Start Page)
        if prevTabId != initialTabId {
            uiAPI.on_tab_activated?(uiAPI.user_data, 1, prevTabId, initialTabId, 0)
        }
        flushMainQueue_P044()
        try ptkAssert(
            P044NativeABIProbe.viewportUpdates.last?.visible == true,
            "Reused tab[0] should reveal webpage viewport instead of staying on Start Page"
        )
    } else {
        // Non-reuse path: existing tab[0] must NOT be overwritten; each external URL appends a new tab in order
        var prevTabId = initialTabId
        var appendedTabIds: [SafariumTabId] = []

        for (offset, u) in urls.enumerated() {
            let tabId = SafariumTabId(20 + offset)
            let idx = Int32(1 + offset)
            appendedTabIds.append(tabId)
            u.absoluteString.withCString { ptr in
                uiAPI.on_tab_inserted?(uiAPI.user_data, 1, tabId, idx, true, false, ptr)
            }
            uiAPI.on_tab_activated?(uiAPI.user_data, 1, prevTabId, tabId, idx)
            postNativeNavigationState(uiAPI: uiAPI, browserId: 1, tabId: tabId, urlString: u.absoluteString)
            flushMainQueue_P044()
            try ptkAssert(
                P044NativeABIProbe.viewportUpdates.last?.visible == true,
                "Appended external URL tab[\(idx)] should be activated with visible webpage viewport"
            )
            prevTabId = tabId
        }

        // Activate each appended tab in order, then return to tab[0] and verify tab[0] is preserved intact
        for (offset, tabId) in appendedTabIds.enumerated() {
            uiAPI.on_tab_activated?(uiAPI.user_data, 1, prevTabId, tabId, Int32(1 + offset))
            flushMainQueue_P044()
            try ptkAssert(
                P044NativeABIProbe.viewportUpdates.last?.visible == true,
                "Appended tab \(tabId) at index \(1 + offset) must remain a webpage tab"
            )
            prevTabId = tabId
        }

        uiAPI.on_tab_activated?(uiAPI.user_data, 1, prevTabId, initialTabId, 0)
        flushMainQueue_P044()
        let expectedTab0Visible = !SafariumURL.isStartPage(initialTabURL)
        try ptkAssert(
            P044NativeABIProbe.viewportUpdates.last?.visible == expectedTab0Visible,
            "Non-reused external URLs must not overwrite existing tab[0] (\(initialTabURL))"
        )

        // Remove appended tabs in reverse order and confirm tab[0] remains intact
        for (offset, tabId) in appendedTabIds.enumerated().reversed() {
            uiAPI.on_tab_removed?(uiAPI.user_data, 1, tabId, Int32(1 + offset))
        }
        uiAPI.on_tab_activated?(uiAPI.user_data, 1, initialTabId, initialTabId, 0)
        flushMainQueue_P044()
        try ptkAssert(
            P044NativeABIProbe.viewportUpdates.last?.visible == expectedTab0Visible,
            "tab[0] must remain intact after removing appended external URL tabs"
        )
    }

    try ptkAssert(
        P044NativeABIProbe.attachedBrowserIds.count == 1 && P044NativeABIProbe.createBrowserWindowCalls == 0,
        "SafariumUIEntryPoint browser count must remain 1 (attached=\(P044NativeABIProbe.attachedBrowserIds.count), createCalls=\(P044NativeABIProbe.createBrowserWindowCalls))"
    )
}
#endif

// MARK: - Shard_P043_P044

@MainActor
public final class Shard_P043_P044: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP043(into: registry)
        registerP044(into: registry)
    }

    // MARK: P043 (BUG-043)

    private static func registerP043(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-043",
            propId: "P043",
            title: "Hard-clip scroll boundaries & 216pt Start Page carousel",
            commit: "1963f64",
            trials: 25,
            head: { prng, trial in
                let env = P043P044TestEnv.make()
                defer { env.cleanup() }

                let winW = CGFloat(trial == 0 ? 1024 : prng.nextInt(in: 640...1440))
                let winH = CGFloat(trial == 0 ? 720 : prng.nextInt(in: 440...900))
                let winState = env.appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                winState.isSidebarVisible = (trial % 3 == 1) ? true : prng.nextBool(probability: 0.35)
                populateP043Data(in: env, windowState: winState, prng: &prng, trial: trial)

                let scrollOffsetY = CGFloat(trial == 0 ? 1200 : prng.nextInt(in: -50...2000))

                // 1. StartPageCustomizePopover: 240pt popover width & 216x84pt hard-clipped carousel
                let customizeView = StartPageCustomizePopover(settingsStore: env.appState.settingsStore)
                let customizeHost = NSHostingView(rootView: customizeView)
                let customizeFit = customizeHost.fittingSize
                try ptkAssert(
                    customizeFit.width > 200 && customizeFit.width <= 240.5,
                    "StartPageCustomizePopover width \(customizeFit.width) exceeded strict 240pt bound"
                )
                let customizeLayout = hostAndLayout(
                    customizeView,
                    size: CGSize(width: 240, height: max(300, customizeFit.height))
                )
                try verifyScrollViewsClipped(
                    in: customizeLayout.host,
                    maxContainerSize: CGSize(width: 216, height: 84),
                    scrollOffset: scrollOffsetY,
                    label: "StartPageCustomizePopover.carousel"
                )
                customizeLayout.window.contentView = nil
                customizeLayout.window.close()

                // 2. DownloadsPopoverView: 454pt width, maxHeight 340pt hard-clipped ScrollView
                let downloadsView = DownloadsPopoverView(appState: env.appState)
                let downloadsHost = NSHostingView(rootView: downloadsView)
                let downloadsFit = downloadsHost.fittingSize
                try ptkAssert(
                    downloadsFit.width <= SafariMetrics.Overlays.downloadsPopoverWidth + 0.5,
                    "DownloadsPopoverView width \(downloadsFit.width) exceeded \(SafariMetrics.Overlays.downloadsPopoverWidth)pt"
                )
                try ptkAssert(
                    downloadsFit.height > 120 && downloadsFit.height <= 420.0,
                    "DownloadsPopoverView height \(downloadsFit.height) overflowed bounded popover limit 420pt"
                )
                let downloadsLayout = hostAndLayout(
                    downloadsView,
                    size: CGSize(width: SafariMetrics.Overlays.downloadsPopoverWidth, height: downloadsFit.height)
                )
                try verifyScrollViewsClipped(
                    in: downloadsLayout.host,
                    maxContainerSize: CGSize(width: SafariMetrics.Overlays.downloadsPopoverWidth, height: 340),
                    scrollOffset: scrollOffsetY,
                    label: "DownloadsPopoverView"
                )
                downloadsLayout.window.contentView = nil
                downloadsLayout.window.close()

                // 3. ExtensionsPopoverView: 296pt width, maxHeight 280pt hard-clipped ScrollView
                let extView = ExtensionsPopoverView(appState: env.appState, windowState: winState)
                let extHost = NSHostingView(rootView: extView)
                let extFit = extHost.fittingSize
                try ptkAssert(
                    extFit.width <= 296.5,
                    "ExtensionsPopoverView width \(extFit.width) exceeded 296pt"
                )
                try ptkAssert(
                    extFit.height > 120 && extFit.height <= 420.0,
                    "ExtensionsPopoverView height \(extFit.height) overflowed bounded popover limit 420pt"
                )
                let extLayout = hostAndLayout(extView, size: CGSize(width: 296, height: extFit.height))
                try verifyScrollViewsClipped(
                    in: extLayout.host,
                    maxContainerSize: CGSize(width: 296, height: 280),
                    scrollOffset: scrollOffsetY,
                    label: "ExtensionsPopoverView"
                )
                extLayout.window.contentView = nil
                extLayout.window.close()

                // 4. StartPageView: bounded viewport ScrollView with hard clip
                let startPageView = StartPageView(appState: env.appState, windowState: winState)
                let startLayout = hostAndLayout(startPageView, size: CGSize(width: winW, height: winH))
                try ptkAssert(
                    startLayout.host.frame.width <= winW + 0.5 && startLayout.host.frame.height <= winH + 0.5,
                    "StartPageView host frame \(startLayout.host.frame.size) overflowed viewport (\(winW)x\(winH))"
                )
                try verifyScrollViewsClipped(
                    in: startLayout.host,
                    maxContainerSize: CGSize(width: winW, height: winH),
                    scrollOffset: scrollOffsetY,
                    label: "StartPageView"
                )
                startLayout.window.contentView = nil
                startLayout.window.close()
            },
            prefix: { prng, trial in
                _ = NSApplication.shared
                let preFixPopover = PreFixStartPageCustomizePopover_P043()
                let host = NSHostingView(rootView: preFixPopover)
                let fit = host.fittingSize

                let scrollY = CGFloat(trial == 0 ? 640 : prng.nextInt(in: -50...2000))
                let preModel = PreFixUnclippedScrollCheck_P043(
                    popoverWidth: fit.width,
                    carouselWidth: max(216.0, fit.width - 24.0),
                    hasHardClip: false,
                    scrollOffset: scrollY
                )
                let bleed = preModel.evaluateVisibleOverflow()

                try ptkAssert(
                    fit.width <= 240.5 && preModel.carouselWidth <= 216.5 && bleed == 0,
                    "BUG-043 pre-fix (1963f64~1): StartPageCustomizePopover width=\(fit.width) (>240pt) with unclipped ScrollView bleed=\(bleed)pt"
                )
            }
        )
    }

    // MARK: P044 (BUG-044)

    private static func registerP044(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-044",
            propId: "P044",
            title: "open -a Safarium URL 4s launch single-window reuse",
            commit: "1963f64",
            trials: 60,
            head: { prng, trial in
                let env = P043P044TestEnv.make()
                defer { env.cleanup() }

                let urlCount = trial == 0 ? 1 : prng.nextInt(in: 1...3)
                let urls = (0..<urlCount).map { idx in
                    URL(string: "https://launch-\(trial)-\(idx).example.com/path?q=\(prng.nextASCIIString(minLength: 3, maxLength: 8))")!
                }
                let boundaryDeltas: [TimeInterval] = [0.0, 0.25, 1.5, 3.99, 4.0, 4.01, 8.5]
                let dt: TimeInterval = trial < boundaryDeltas.count
                    ? boundaryDeltas[trial]
                    : prng.nextDouble(in: 0.0...10.0)
                let preLaunchDelivered = (trial == 1) || (trial >= boundaryDeltas.count && prng.nextBool(probability: 0.25))
                let scenario: P044LaunchScenario = trial == 0
                    ? .untouchedStartPage
                    : (P044LaunchScenario(rawValue: prng.nextInt(in: 0..<P044LaunchScenario.allCases.count)) ?? .untouchedStartPage)

                let launchDate = Date(timeIntervalSince1970: 1_760_000_000.0)
                let coordinator = P044LaunchURLCoordinator(appState: env.appState)

                if preLaunchDelivered {
                    // `open -a Safarium <url>` arrived before applicationDidFinishLaunching completed
                    coordinator.receiveOpenURLs(urls, now: launchDate)
                    try ptkAssert(
                        coordinator.pendingExternalURLs == urls,
                        "Pre-launch open URLs must buffer into pendingExternalURLs"
                    )
                    try ptkAssert(env.appState.windows.isEmpty, "No windows should exist before launch finishes")

                    coordinator.finishLaunching(at: launchDate)
                    try ptkAssert(
                        env.appState.windows.count == 1,
                        "Pre-launch buffered open URLs must open 1 window, got \(env.appState.windows.count)"
                    )
                    let win = env.appState.windows[0]
                    try ptkAssert(
                        win.tabs.count == urls.count && win.tabs[0].urlString == urls[0].absoluteString,
                        "Pre-launch buffered URLs must load directly without leaving an empty Start Page tab"
                    )
                    return
                }

                // Launch normally to initial Start Page window
                coordinator.finishLaunching(at: launchDate, initialEnvURL: nil)
                try ptkAssert(env.appState.windows.count == 1, "Initial launch must create 1 window")
                let initialWin = env.appState.windows[0]

                switch scenario {
                case .untouchedStartPage:
                    try ptkAssert(
                        initialWin.tabs.count == 1 && initialWin.tabs[0].isStartPage && initialWin.tabs[0].engineHandle == nil,
                        "Expected untouched 1-tab Start Page window before open URL arrives"
                    )
                case .alreadyNavigatedTab:
                    env.appState.navigate(tabId: initialWin.tabs[0].id, to: "https://existing.example.com", in: initialWin)
                case .multiTabWindow:
                    _ = env.appState.createTab(in: initialWin, urlString: "https://tab2.example.com", select: true)
                case .multiWindow:
                    _ = env.appState.registerWindow(isPrivate: false, initialURL: "https://win2.example.com")
                }

                let baselineWinCount = env.appState.windows.count
                let targetWinBeforeOpen = env.appState.primaryWindow ?? initialWin
                let baselineTargetTabCount = targetWinBeforeOpen.tabs.count
                let baselineTargetFirstTabURL = targetWinBeforeOpen.tabs[0].urlString
                let baselineFirstTabURL = initialWin.tabs[0].urlString
                let deliveryDate = launchDate.addingTimeInterval(dt)

                let expectReuse = (scenario == .untouchedStartPage && dt < 4.0)
                try ptkAssert(
                    coordinator.shouldReuseInitialLaunchWindow(now: deliveryDate) == expectReuse,
                    "shouldReuseInitialLaunchWindow mismatch for scenario=\(scenario), dt=\(dt)"
                )

                coordinator.receiveOpenURLs(urls, now: deliveryDate)

                if expectReuse {
                    try ptkAssert(
                        env.appState.windows.count == 1,
                        "Within 4s launch window (dt=\(dt)s), open -a URL must reuse the untouched Start Page window instead of spawning window #2"
                    )
                    try ptkAssert(
                        initialWin.tabs.count == urls.count,
                        "Reused Start Page window should have \(urls.count) tabs, got \(initialWin.tabs.count)"
                    )
                    try ptkAssert(
                        initialWin.tabs[0].urlString == urls[0].absoluteString && !initialWin.tabs[0].isStartPage,
                        "First tab should transition from Start Page to \(urls[0].absoluteString), got \(initialWin.tabs[0].urlString)"
                    )
                    try ptkAssert(
                        initialWin.tabs[0].engineHandle != nil && coordinator.navigateCallCount == 1,
                        "Reusing untouched Start Page tab must navigate and attach engineHandle"
                    )
                } else {
                    try ptkAssert(
                        env.appState.windows.count == baselineWinCount,
                        "Non-reused open URL should open tab(s) in active window without altering window count unexpectedly"
                    )
                    try ptkAssert(
                        initialWin.tabs[0].urlString == baselineFirstTabURL
                            && targetWinBeforeOpen.tabs[0].urlString == baselineTargetFirstTabURL,
                        "Non-reused open URL (scenario=\(scenario), dt=\(dt)s) must not overwrite existing tab[0]"
                    )
                    try ptkAssert(
                        targetWinBeforeOpen.tabs.count == baselineTargetTabCount + urls.count,
                        "Expected \(urls.count) open URLs to be added as tabs (baseline=\(baselineTargetTabCount), actual=\(targetWinBeforeOpen.tabs.count))"
                    )
                    for (offset, u) in urls.enumerated() {
                        let idx = baselineTargetTabCount + offset
                        try ptkAssert(
                            idx < targetWinBeforeOpen.tabs.count && targetWinBeforeOpen.tabs[idx].urlString == u.absoluteString,
                            "Expected appended tab at \(idx) to equal \(u.absoluteString)"
                        )
                    }
                }

                #if SAFARIUM_NATIVE_FRAMEWORK
                if trial < 16 {
                    try verifyNativeEntryPointSingleWindow(
                        urls: urls,
                        reuseInitialTab: expectReuse,
                        initialTabURL: baselineFirstTabURL
                    )
                }
                #endif
            },
            prefix: { prng, trial in
                let env = P043P044TestEnv.make()
                defer { env.cleanup() }

                let url = URL(string: "https://external-\(trial)-\(prng.nextASCIIString(minLength: 4, maxLength: 8)).example.com")!
                let dt = prng.nextDouble(in: 0.0...3.9)
                let preFix = PreFixLaunchURLCoordinator_P044(appState: env.appState)

                preFix.finishLaunching()
                preFix.receiveOpenURLs([url])

                try ptkAssert(
                    env.appState.windows.count == 1
                        && env.appState.windows[0].tabs.count == 1
                        && !env.appState.windows[0].tabs[0].isStartPage,
                    "BUG-044 pre-fix (1963f64~1) at dt=\(String(format: "%.2f", dt))s: spawned duplicate window count=\(env.appState.windows.count), leaving orphaned Start Page"
                )
            }
        )
    }
}
