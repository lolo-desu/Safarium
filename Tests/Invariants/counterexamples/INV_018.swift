// INV_018.swift
// Counterexample verifier for INV-018: Sidebar Inset / Width Bounds & Viewport Gutter Consistency.

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Mock Engine & Layout Harness

@MainActor
private final class INV018MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities = BrowserEngineCapabilities(
        engineName: "MockNativeChromium",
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
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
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
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) { completion(nil) }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) { completion(nil) }
}

@MainActor
private final class INV018Harness {
    static let shared = INV018Harness()
    private var window: NSWindow?

    static func makeIsolatedEnv() -> (appState: AppState, engine: INV018MockEngine, tempDir: URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv018_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = INV018MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        return (appState, engine, tempDir)
    }

    func mount<V: View>(
        _ view: V,
        size: CGSize,
        pumpSeconds: TimeInterval = 0.04
    ) -> (window: NSWindow, container: NSView, host: NSHostingView<V>) {
        _ = NSApplication.shared
        let win: NSWindow
        if let existing = window {
            win = existing
            win.setContentSize(size)
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: 120, y: 120, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            window = w
            win = w
        }
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        win.contentView = container
        win.orderBack(nil)
        win.layoutIfNeeded()
        container.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        if pumpSeconds > 0 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: pumpSeconds))
            win.layoutIfNeeded()
            container.layoutSubtreeIfNeeded()
            host.layoutSubtreeIfNeeded()
        }
        return (win, container, host)
    }

    func unmount() {
        window?.contentView = nil
    }

    static func findSubview<T: NSView>(ofType type: T.Type, in root: NSView) -> T? {
        if let match = root as? T { return match }
        for sub in root.subviews {
            if let found = findSubview(ofType: type, in: sub) { return found }
        }
        return nil
    }

    static func collectSubviews(in root: NSView, matching predicate: (NSView) -> Bool) -> [NSView] {
        var result: [NSView] = []
        func walk(_ v: NSView) {
            if predicate(v) { result.append(v) }
            for sub in v.subviews { walk(sub) }
        }
        walk(root)
        return result
    }

    static func resolveRepoRoot() -> URL? {
        var candidates: [URL] = []
        if let root = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !root.isEmpty {
            candidates.append(URL(fileURLWithPath: root, isDirectory: true))
        }
        let thisFile = URL(fileURLWithPath: #filePath)
        candidates.append(
            thisFile
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
        )
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true))
        return candidates.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("Sources/Safarium/Theme/SafariMetrics.swift").path)
        }
    }
}

// MARK: - Invariant Shard Registration

@MainActor
final class INV_018: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-018",
            title: "Sidebar Inset / Width Bounds & Viewport Gutter Consistency"
        ) { _ in
            let env = INV018Harness.makeIsolatedEnv()
            defer {
                INV018Harness.shared.unmount()
                env.engine.shutdown()
                try? FileManager.default.removeItem(at: env.tempDir)
            }

            // 1. Check SafariMetrics.Sidebar constants & unused min/max bounds
            let defW = SafariMetrics.Sidebar.defaultWidth
            let outerInset = SafariMetrics.Sidebar.outerInset
            let metricTotalOcc = SafariMetrics.Sidebar.totalLeadingOccupation
            let expectedWebpageOffset = defW + outerInset + 8.0

            try ptkAssert(abs(defW - 242.0) < 0.001, "Expected Sidebar.defaultWidth=242, got \(defW)")
            try ptkAssert(abs(outerInset - 7.0) < 0.001, "Expected Sidebar.outerInset=7, got \(outerInset)")
            try ptkAssert(abs(metricTotalOcc - 256.0) < 0.001, "Expected Sidebar.totalLeadingOccupation=256 on HEAD, got \(metricTotalOcc)")
            try ptkAssert(
                abs(expectedWebpageOffset - metricTotalOcc - 1.0) < 0.001,
                "Expected 1pt discrepancy between webpage offset (\(expectedWebpageOffset)) and totalLeadingOccupation (\(metricTotalOcc))"
            )

            // 2. Mount compiled SafariRootWindowView with webpage tab + visible sidebar at 1280x840 and 640x840
            let winState = BrowserWindowState(isPrivate: false, appState: env.appState)
            let (webHandle, _) = env.engine.createTab(initialURL: "https://example.com", isPrivate: false, frame: CGRect(x: 0, y: 0, width: 1000, height: 700))
            let webTab = TabItem(engineHandle: webHandle, urlString: "https://example.com", title: "Example")
            winState.tabs = [webTab]
            winState.activeTabId = webTab.id
            winState.isSidebarVisible = true
            winState.isTabOverviewVisible = false
            env.appState.windows = [winState]
            env.appState.activeWindowId = winState.id

            let mount1280 = INV018Harness.shared.mount(
                SafariRootWindowView(appState: env.appState, windowState: winState),
                size: CGSize(width: 1280, height: 840)
            )
            guard let cef1280 = INV018Harness.findSubview(ofType: CEFHostContainerNSView.self, in: mount1280.host) else {
                try ptkFail("SafariRootWindowView did not mount CEFHostContainerNSView at 1280x840")
            }
            let cefRect1280 = cef1280.convert(cef1280.bounds, to: mount1280.container)

            try ptkAssert(
                abs(cefRect1280.origin.x - 257.0) <= 0.5 && abs(cefRect1280.size.width - (1280.0 - 257.0)) <= 0.5,
                "Expected CEFHostContainerNSView at x=257, w=1023; got \(cefRect1280)"
            )
            try ptkAssert(
                abs(cefRect1280.origin.x - metricTotalOcc) >= 0.9,
                "Webpage leading x (\(cefRect1280.origin.x)) matches totalLeadingOccupation (\(metricTotalOcc))"
            )

            let mount640 = INV018Harness.shared.mount(
                SafariRootWindowView(appState: env.appState, windowState: winState),
                size: CGSize(width: 640, height: 840)
            )
            guard let cef640 = INV018Harness.findSubview(ofType: CEFHostContainerNSView.self, in: mount640.host) else {
                try ptkFail("SafariRootWindowView did not mount CEFHostContainerNSView at 640x840")
            }
            let cefRect640 = cef640.convert(cef640.bounds, to: mount640.container)

            try ptkAssert(
                abs(cefRect640.origin.x - 257.0) <= 0.5 && abs(cefRect640.size.width - 383.0) <= 0.5,
                "Expected CEFHostContainerNSView at 640pt window to have x=257, w=383; got \(cefRect640)"
            )

            // 3. Mount compiled SafariRootWindowView with StartPageView + visible sidebar at 640x840
            // At W=640: sidebar occupies 249pt (7+242), StartPage ScrollView width=391.
            // StartPageView uses sidebarExtra=outerInset=7 -> usableW=384, hPad=20, contentW=344 -> first tile minX = 249+7+20 = 276 (effective leading=256 != 257).
            env.appState.bookmarks = [
                BookmarkItem.folder(
                    title: "个人收藏",
                    children: [BookmarkItem.favorite(title: "Alpha", urlString: "https://alpha.example")]
                )
            ]
            env.appState.settingsStore.startPageConfig = StartPageConfig(
                sectionOrder: [.favorites],
                enabledSections: [.favorites],
                backgroundPreset: .minimalSystem,
                showBackgroundImage: false
            )
            let startTab = TabItem(urlString: SafariumURL.startPage, title: "起始页")
            winState.tabs = [startTab]
            winState.activeTabId = startTab.id

            let mountSP640 = INV018Harness.shared.mount(
                SafariRootWindowView(appState: env.appState, windowState: winState),
                size: CGSize(width: 640, height: 840)
            )
            let scrollViews640 = INV018Harness.collectSubviews(in: mountSP640.host) { $0 is NSScrollView }
            let startScrollView = scrollViews640.first { sv in
                let r = sv.convert(sv.bounds, to: mountSP640.container)
                return abs(r.origin.x - (defW + outerInset)) <= 0.5 && abs(r.width - (640.0 - (defW + outerInset))) <= 0.5
            }
            guard let startScrollView else {
                try ptkFail("SafariRootWindowView(640x840) missing StartPage NSScrollView at x=249, w=391")
            }

            let tileW = SafariMetrics.StartPage.favoriteTileWidth
            let tileH = SafariMetrics.StartPage.favoriteTileTotalHeight
            let tileViews = INV018Harness.collectSubviews(in: startScrollView) { v in
                let r = v.convert(v.bounds, to: mountSP640.container)
                return abs(r.width - tileW) <= 0.5 && abs(r.height - tileH) <= 0.5
            }
            guard let favTileView = tileViews.first else {
                try ptkFail("StartPageView missing laid-out FavoriteTileView (\(tileW)x\(tileH)) inside NSScrollView at 640x840")
            }
            let favWinRect = favTileView.convert(favTileView.bounds, to: mountSP640.container)

            let expectedHPadAt640: CGFloat = 20.0
            let startPageEffectiveLeading = favWinRect.minX - expectedHPadAt640
            try ptkAssert(
                abs(favWinRect.minX - 276.0) <= 0.5 && abs(startPageEffectiveLeading - 256.0) <= 0.5,
                "Expected StartPageView first favorite minX=276 (effective leading=256pt) at W=640, got favWinRect=\(favWinRect)"
            )
            try ptkAssert(
                abs(cefRect640.origin.x - startPageEffectiveLeading - 1.0) <= 0.5,
                "Expected 1pt leading discrepancy between webpage (\(cefRect640.origin.x)) and StartPageView (\(startPageEffectiveLeading))"
            )

            // 4. Mount compiled SafariRootWindowView with TabOverviewView + visible sidebar at 1280x840
            // and verify TabOverviewView spans x=249..1280 while expandedViewportRect omits the 8pt sidebar gutter present on CEFHostContainerNSView (x=257..1280).
            winState.tabs = [webTab]
            winState.activeTabId = webTab.id
            winState.isTabOverviewVisible = true
            let mountOV = INV018Harness.shared.mount(
                SafariRootWindowView(appState: env.appState, windowState: winState),
                size: CGSize(width: 1280, height: 840)
            )
            let ovScrollViews = INV018Harness.collectSubviews(in: mountOV.host) { $0 is NSScrollView }
            let ovScrollView = ovScrollViews.first { sv in
                let r = sv.convert(sv.bounds, to: mountOV.container)
                return abs(r.origin.x - (defW + outerInset)) <= 0.5 && abs(r.width - (1280.0 - (defW + outerInset))) <= 0.5
            }
            guard let ovScrollView else {
                try ptkFail("TabOverviewView failed to mount NSScrollView at x=249, w=1031 alongside visible sidebar")
            }
            let ovScrollRect = ovScrollView.convert(ovScrollView.bounds, to: mountOV.container)
            try ptkAssert(
                abs(ovScrollRect.origin.x - 249.0) <= 0.5 && abs(ovScrollRect.width - 1031.0) <= 0.5,
                "Expected TabOverviewView scroll pane at x=249, w=1031, got \(ovScrollRect)"
            )

            if let root = INV018Harness.resolveRepoRoot() {
                let ovPath = root.appendingPathComponent("Sources/Safarium/Chrome/TabOverviewView.swift")
                let ovSrc = try String(contentsOf: ovPath, encoding: .utf8)
                try ptkAssert(
                    ovSrc.contains("return CGRect(x: 0, y: topY, width: viewportSize.width, height: max(1, viewportSize.height - topY))"),
                    "TabOverviewView.expandedViewportRect no longer returns x: 0 without 8pt sidebar gutter"
                )
                let entryPath = root.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift")
                let entrySrc = try String(contentsOf: entryPath, encoding: .utf8)
                try ptkAssert(
                    entrySrc.contains("SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8"),
                    "SafariumUIEntryPoint.swift no longer uses 257pt (defaultWidth + outerInset + 8)"
                )
            }

            return "totalLeadingOccupation=\(Int(metricTotalOcc))pt != webpageX=\(Int(cefRect1280.origin.x))pt (W=1280 w=\(Int(cefRect1280.width))pt, W=640 w=\(Int(cefRect640.width))pt); StartPageView(W=640) favMinX=\(Int(favWinRect.minX))pt => effectiveLeading=\(Int(startPageEffectiveLeading))pt (usableW=384pt vs webpage 383pt); TabOverviewView pane x=\(Int(ovScrollRect.origin.x)) w=\(Int(ovScrollRect.width)) & expandedViewportRect returns x=0,width=viewportSize.width (omits 8pt sidebar gutter); Sidebar.minWidth=\(Int(SafariMetrics.Sidebar.minWidth))/maxWidth=\(Int(SafariMetrics.Sidebar.maxWidth)) unused"
        }
    }
}
