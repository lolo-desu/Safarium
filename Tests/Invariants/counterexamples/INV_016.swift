import AppKit
import Foundation
import SwiftUI

// MARK: - Private Helpers (Scoped to INV_016)

@MainActor
private final class INV016MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        completion?()
    }
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        completion(nil)
    }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        completion(nil)
    }
}

private enum INV016Repo {
    static func resolveRoot(from filePath: StaticString = #filePath) -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            let url = URL(fileURLWithPath: envRoot, isDirectory: true)
            if fm.fileExists(atPath: url.appendingPathComponent("Sources/Safarium/Theme/SharedUIPrimitives.swift").path) {
                return url
            }
        }
        var cur = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent("Sources/Safarium/Theme/SharedUIPrimitives.swift").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("Sources/Safarium/Theme/SharedUIPrimitives.swift").path) {
            return cwd
        }
        return nil
    }
}

@MainActor
private enum INV016WindowVerifier {
    static let buttonTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    struct ButtonGeometry {
        let index: Int
        let midX: CGFloat
        let topDist: CGFloat
        let isHidden: Bool
    }

    static func makeBrowserWindow(width: CGFloat, height: CGFloat) -> SafariBrowserWindow {
        _ = NSApplication.shared
        let win = SafariBrowserWindow(
            contentRect: NSRect(x: -16000, y: -16000, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        return win
    }

    static func measureButtons(in window: NSWindow) -> [ButtonGeometry] {
        let winH = window.frame.height
        var out: [ButtonGeometry] = []
        for (idx, type) in buttonTypes.enumerated() {
            guard let btn = window.standardWindowButton(type) else { continue }
            let rectInWin = btn.convert(btn.bounds, to: nil)
            out.append(ButtonGeometry(
                index: idx,
                midX: rectInWin.midX,
                topDist: winH - rectInWin.midY,
                isHidden: btn.isHidden
            ))
        }
        return out
    }

    static func verifyWindowedAlignment(prng: inout SplitMix64) throws -> CGFloat {
        var lastTopDist: CGFloat = 0
        let hitHalf = SafariMetrics.TrafficLights.hitSize / 2.0

        for _ in 0..<12 {
            let winW = CGFloat(prng.nextInt(in: 640...1680))
            let winH = CGFloat(prng.nextInt(in: 440...1080))
            let win = makeBrowserWindow(width: winW, height: winH)
            defer { win.close() }

            TrafficLightLayoutHelper.position(window: win)
            try ptkAssert(!TrafficLightLayoutHelper.isRepositioning(win), "isRepositioning must reset after position()")

            let metrics = measureButtons(in: win)
            try ptkAssert(metrics.count == 3, "Expected 3 standard window buttons, found \(metrics.count)")
            for m in metrics {
                try ptkAssert(!m.isHidden, "Windowed traffic light[\(m.index)] must be visible")
                try ptkAssert(
                    abs(m.topDist - SafariMetrics.TrafficLights.centerY) <= 0.5,
                    "Windowed traffic light[\(m.index)] topDist=\(String(format: "%.2f", m.topDist))pt != \(SafariMetrics.TrafficLights.centerY)pt"
                )
                let expectedMidX = SafariMetrics.TrafficLights.closeX + CGFloat(m.index) * SafariMetrics.TrafficLights.stepX + hitHalf
                try ptkAssert(
                    abs(m.midX - expectedMidX) <= 0.5,
                    "Windowed traffic light[\(m.index)] midX=\(String(format: "%.2f", m.midX))pt != \(expectedMidX)pt"
                )
                lastTopDist = m.topDist
            }

            // Settings window traffic-light alignment (centerY: 15, leadingX: 7, stepX: 20).
            TrafficLightLayoutHelper.position(window: win, centerY: 15.0, leadingX: 7.0, stepX: 20.0)
            let settingsMetrics = measureButtons(in: win)
            try ptkAssert(settingsMetrics.count == 3, "Expected 3 standard buttons in settings layout")
            for m in settingsMetrics {
                try ptkAssert(
                    abs(m.topDist - 15.0) <= 0.5,
                    "Settings traffic light[\(m.index)] topDist=\(String(format: "%.2f", m.topDist))pt != 15.0pt"
                )
                let expectedSettingsMidX = 7.0 + CGFloat(m.index) * 20.0 + hitHalf
                try ptkAssert(
                    abs(m.midX - expectedSettingsMidX) <= 0.5,
                    "Settings traffic light[\(m.index)] midX=\(String(format: "%.2f", m.midX))pt != \(expectedSettingsMidX)pt"
                )
            }
        }
        return lastTopDist
    }

    static func verifyFullscreenHoverCounterexample(prng: inout SplitMix64, windowedTopDist: CGFloat) throws -> String {
        guard let root = INV016Repo.resolveRoot() else {
            try ptkFail("Unable to resolve Safarium repository root for INV-016 source inspection")
        }

        // 1. Empirical check of TrafficLightLayoutHelper under fullscreen-hover path:
        //    SafariumUIEntryPoint.positionTahoeTrafficLights() passes
        //    centerY: SafariMetrics.Fullscreen.trafficLightHoverCenterY (55.8pt) with default hidden: false,
        //    which un-hides all 3 AppKit standardWindowButton instances even if previously hidden.
        let winW = CGFloat(prng.nextInt(in: 1024...1600))
        let winH = CGFloat(prng.nextInt(in: 680...1000))
        let fsWin = makeBrowserWindow(width: winW, height: winH)
        defer { fsWin.close() }

        TrafficLightLayoutHelper.position(window: fsWin, hidden: true)
        let hiddenMetrics = measureButtons(in: fsWin)
        try ptkAssert(hiddenMetrics.count == 3 && hiddenMetrics.allSatisfy(\.isHidden), "Precondition failed: hidden:true did not hide NSWindow traffic lights")

        TrafficLightLayoutHelper.position(window: fsWin, centerY: SafariMetrics.Fullscreen.trafficLightHoverCenterY)
        let hoverMetrics = measureButtons(in: fsWin)
        try ptkAssert(hoverMetrics.count == 3, "Expected 3 standard window buttons in fullscreen hover")
        let visibleNativeButtons = hoverMetrics.filter { !$0.isHidden }
        let hoverNativeTopY = hoverMetrics.first?.topDist ?? -1

        // 2. Render SafariToolbarView in fullscreen hover state (!isSidebarVisible && isWindowFullscreen && isFullscreenMenuBarRevealed)
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_inv016_\(UUID().uuidString)", isDirectory: true)
        let persistence = PersistenceManager(baseDirectory: tmpDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = INV016MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let winState = BrowserWindowState(appState: appState)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        winState.tabs = [TabItem(urlString: SafariumURL.startPage, title: "起始页")]
        winState.activeTabId = winState.tabs.first?.id
        winState.isSidebarVisible = false
        winState.isWindowFullscreen = true
        winState.isTabFullscreen = false
        winState.isFullscreenMenuBarRevealed = true
        winState.fullscreenMenuBarRevealOffset = SafariMetrics.Fullscreen.toolbarHoverOffsetY

        let toolbarHost = NSHostingView(rootView: SafariToolbarView(appState: appState, windowState: winState))
        toolbarHost.frame = NSRect(x: 0, y: 0, width: winW, height: SafariMetrics.Toolbar.height)
        fsWin.contentView?.addSubview(toolbarHost)
        toolbarHost.layoutSubtreeIfNeeded()

        // 3. Verify both HEAD defects in SafariumUIEntryPoint.swift & SafariToolbarView.swift
        let entrySrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift"), encoding: .utf8)
        let toolbarSrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/Chrome/SafariToolbarView.swift"), encoding: .utf8)

        let entryUnhidesNativeInHover = entrySrc.contains("if windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed { return }")
            && entrySrc.contains("let cy = windowState.isWindowFullscreen ? SafariMetrics.Fullscreen.trafficLightHoverCenterY : SafariMetrics.TrafficLights.centerY")
            && entrySrc.contains("TrafficLightLayoutHelper.position(window: win, centerY: cy)")
            && !entrySrc.contains("hidden: true")

        let toolbarMountsFakeLights = toolbarSrc.contains("if windowState.isWindowFullscreen && windowState.isFullscreenMenuBarRevealed { FullscreenTrafficLightsView()")
        let fakeLightsTargetsKeyWindow = toolbarSrc.contains("NSApp.keyWindow?.performClose(nil)")
            && toolbarSrc.contains("NSApp.keyWindow?.toggleFullScreen(nil)")

        var witnesses: [String] = []
        if entryUnhidesNativeInHover && toolbarMountsFakeLights && visibleNativeButtons.count == 3 {
            witnesses.append(
                "duplicate_traffic_lights(nsWindowButtonsVisible=\(visibleNativeButtons.count)@cy=\(String(format: "%.1f", hoverNativeTopY))pt + SwiftUI FullscreenTrafficLightsView)"
            )
        }
        if fakeLightsTargetsKeyWindow {
            witnesses.append(
                "keyWindow_mistarget(FullscreenTrafficLightsView calls NSApp.keyWindow?.performClose/toggleFullScreen instead of owning NSWindow)"
            )
        }

        try ptkAssert(
            !witnesses.isEmpty,
            "INV-016 fullscreen hover violations no longer reproduce on HEAD; consider moving INV_016 to proofs/"
        )

        return "windowed_cy=\(String(format: "%.2f", windowedTopDist))pt [HOLDS]; fullscreen_hover: " + witnesses.joined(separator: "; ")
    }
}

// MARK: - INV_016_Shard

@MainActor
public final class INV_016_Shard: InvariantShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-016",
            title: "Traffic-light 26.0pt alignment & fullscreen hover single-owner/target invariant"
        ) { prng in
            let windowedTopDist = try INV016WindowVerifier.verifyWindowedAlignment(prng: &prng)
            return try INV016WindowVerifier.verifyFullscreenHoverCounterexample(
                prng: &prng,
                windowedTopDist: windowedTopDist
            )
        }
    }
}
