// Shard_P073_P074.swift
// Property tests for BUG-073 (P073, c359ddc) and BUG-074 (P074, 05ea0f5).

import AppKit
import Foundation
import SwiftUI

// MARK: - Isolated Test Doubles & Helpers (File-Scoped)

@MainActor
private final class MockBrowserEngine_P073_P074: BrowserEngineProtocol {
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
    var lastResizedSizeByHandle: [BrowserTabHandle: CGSize] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { views.removeAll(); lastResizedSizeByHandle.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        views.removeValue(forKey: tab)
        lastResizedSizeByHandle.removeValue(forKey: tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) { lastResizedSizeByHandle[tab] = size }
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

@MainActor
private struct IsolatedEnv_P073_P074 {
    let appState: AppState
    let engine: MockBrowserEngine_P073_P074
    let persistence: PersistenceManager
    let tempDir: URL

    init(tag: String) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_\(tag)_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pm = PersistenceManager(baseDirectory: dir)
        let store = SettingsStore(persistence: pm)
        let eng = MockBrowserEngine_P073_P074()
        self.appState = AppState(engine: eng, settingsStore: store, persistence: pm)
        self.engine = eng
        self.persistence = pm
        self.tempDir = dir
    }

    func cleanup() {
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

@MainActor
private func makeOffscreenBrowserWindow(width: Int, height: Int) -> NSWindow {
    _ = NSApplication.shared
    let rect = NSRect(x: -16_000, y: -16_000, width: width, height: height)
    let win = NSWindow(
        contentRect: rect,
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
private func mountAndPumpRootView(
    appState: AppState,
    windowState: BrowserWindowState,
    in window: NSWindow
) -> NSHostingView<SafariRootWindowView> {
    let rootView = SafariRootWindowView(appState: appState, windowState: windowState)
    let hv = NSHostingView(rootView: rootView)
    hv.safeAreaRegions = []
    hv.sizingOptions = []
    hv.translatesAutoresizingMaskIntoConstraints = true
    hv.autoresizingMask = [.width, .height]
    hv.frame = window.contentView?.bounds ?? NSRect(origin: .zero, size: window.frame.size)
    window.contentView = hv
    window.orderBack(nil)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    window.layoutIfNeeded()
    window.contentView?.layoutSubtreeIfNeeded()
    return hv
}

@MainActor
private func topDownY(of host: CEFHostContainerNSView, in window: NSWindow) -> CGFloat {
    guard let cv = window.contentView else { return 0 }
    let rect = host.convert(host.bounds, to: cv)
    return cv.isFlipped ? rect.origin.y : (cv.bounds.height - rect.maxY)
}

@MainActor
private func findCEFHostView(in root: NSView) -> CEFHostContainerNSView? {
    if let match = root as? CEFHostContainerNSView { return match }
    for sub in root.subviews {
        if let found = findCEFHostView(in: sub) { return found }
    }
    return nil
}

@MainActor
private func trafficLightMetrics(in window: NSWindow) -> [(index: Int, midX: CGFloat, topDist: CGFloat)] {
    let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
    let winH = window.frame.height
    var out: [(Int, CGFloat, CGFloat)] = []
    for (idx, type) in types.enumerated() {
        guard let btn = window.standardWindowButton(type) else { continue }
        let rectInWin = btn.convert(btn.bounds, to: nil)
        out.append((idx, rectInWin.midX, winH - rectInWin.midY))
    }
    return out
}

@MainActor
private func collectAXElementsByHelp(in root: Any) -> [String: CGRect] {
    var result: [String: CGRect] = [:]
    var visited = Set<ObjectIdentifier>()

    func walk(_ node: Any) {
        let obj = node as AnyObject
        guard visited.insert(ObjectIdentifier(obj)).inserted else { return }

        if let proto = node as? any NSAccessibilityProtocol {
            if let help = proto.accessibilityHelp(), !help.isEmpty {
                let rect = proto.accessibilityFrame()
                if rect.width > 0 {
                    result[help] = rect
                }
            }
            if let children = proto.accessibilityChildren() {
                for child in children { walk(child) }
            }
        }
        if let nsView = node as? NSView {
            for sub in nsView.subviews { walk(sub) }
        }
    }

    walk(root)
    return result
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private enum NativeEntryHook_P073_P074 {
    static var attachedHostingView: NSView?
    static var capturedViewportUpdates: [(browserId: SafariumBrowserId, rect: CGRect, visible: Bool)] = []

    static func reset() {
        attachedHostingView = nil
        capturedViewportUpdates.removeAll()
    }

    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        api.attach_ui_view = { _, nsViewPtr in
            guard let nsViewPtr else { return }
            MainActor.assumeIsolated {
                let view = Unmanaged<NSView>.fromOpaque(nsViewPtr).takeUnretainedValue()
                NativeEntryHook_P073_P074.attachedHostingView = view
            }
        }
        api.set_viewport_rect = { bId, x, y, w, h, visible in
            MainActor.assumeIsolated {
                NativeEntryHook_P073_P074.capturedViewportUpdates.append(
                    (bId, CGRect(x: x, y: y, width: w, height: h), visible)
                )
            }
        }
        return api
    }
}
#endif

// MARK: - Sample Models

private struct P073Sample {
    var isWindowFullscreen: Bool
    var isTabFullscreen: Bool
    var tabBarLayout: TabBarLayoutStyle
    var alwaysShowTabBar: Bool
    var tabCount: Int
    var isFindBarVisible: Bool
    var isFullscreenMenuBarRevealed: Bool
    var windowWidth: Int
    var windowHeight: Int

    var showsSeparateTabBar: Bool {
        tabBarLayout == .separate && (alwaysShowTabBar || tabCount > 1)
    }

    var expectedTopChromeHeight: CGFloat {
        SafariMetrics.Toolbar.height
            + (showsSeparateTabBar ? SafariMetrics.TabBar.separateTotalHeight : 0)
            + (isFindBarVisible ? SafariMetrics.Overlays.findBarHeight : 0)
    }

    var expectedRevealShift: CGFloat {
        (isWindowFullscreen && !isTabFullscreen && isFullscreenMenuBarRevealed)
            ? SafariMetrics.Fullscreen.toolbarHoverOffsetY
            : 0
    }

    var expectedViewportTopY: CGFloat {
        isTabFullscreen ? 0 : (expectedTopChromeHeight + expectedRevealShift)
    }
}

private struct P074Sample {
    var isWindowFullscreen: Bool
    var isTabFullscreen: Bool
    var isFullscreenMenuBarRevealed: Bool
    var isSidebarVisible: Bool
    var tabBarLayout: TabBarLayoutStyle
    var windowWidth: Int
    var windowHeight: Int

    var isFullscreenHoverRevealed: Bool {
        isWindowFullscreen && !isTabFullscreen && isFullscreenMenuBarRevealed
    }
}

// MARK: - Shard_P073_P074

@MainActor
public final class Shard_P073_P074: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP073(into: registry)
        registerP074(into: registry)
    }

    private static func registerP073(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-073",
            propId: "P073",
            title: "Browser Window Fullscreen keeps toolbar visible; hide only in HTML5 video fullscreen",
            commit: "c359ddc",
            generate: { prng, trial in
                let isWinFS: Bool
                let isTabFS: Bool
                switch trial {
                case 0: (isWinFS, isTabFS) = (true, false)   // Browser Window Fullscreen (primary counterexample)
                case 1: (isWinFS, isTabFS) = (true, true)    // HTML5 video fullscreen
                case 2: (isWinFS, isTabFS) = (false, false)  // Windowed
                case 3: (isWinFS, isTabFS) = (false, true)   // Tab fullscreen flag alone
                default:
                    isWinFS = prng.nextBool(probability: 0.65)
                    isTabFS = isWinFS ? prng.nextBool(probability: 0.35) : prng.nextBool(probability: 0.15)
                }
                let layout: TabBarLayoutStyle = (trial == 0 || prng.nextBool()) ? .compact : .separate
                let alwaysShow = prng.nextBool()
                let tabCount = trial == 0 ? 1 : prng.nextInt(in: 1...3)
                let findVisible = trial > 0 && prng.nextBool(probability: 0.25)
                let menuRevealed = isWinFS && !isTabFS && prng.nextBool(probability: 0.4)
                let width = prng.nextInt(in: 900...1600)
                let height = prng.nextInt(in: 600...1000)

                return P073Sample(
                    isWindowFullscreen: isWinFS,
                    isTabFullscreen: isTabFS,
                    tabBarLayout: layout,
                    alwaysShowTabBar: alwaysShow,
                    tabCount: tabCount,
                    isFindBarVisible: findVisible,
                    isFullscreenMenuBarRevealed: menuRevealed,
                    windowWidth: width,
                    windowHeight: height
                )
            },
            shrink: { s in
                var out: [P073Sample] = []
                if s.tabCount > 1 {
                    var c = s; c.tabCount = 1; out.append(c)
                }
                if s.isFindBarVisible {
                    var c = s; c.isFindBarVisible = false; out.append(c)
                }
                if s.isFullscreenMenuBarRevealed {
                    var c = s; c.isFullscreenMenuBarRevealed = false; out.append(c)
                }
                if s.tabBarLayout == .separate {
                    var c = s; c.tabBarLayout = .compact; out.append(c)
                }
                return out
            },
            describe: { s in
                "P073Sample(winFS=\(s.isWindowFullscreen), tabFS=\(s.isTabFullscreen), layout=\(s.tabBarLayout.rawValue), tabs=\(s.tabCount), find=\(s.isFindBarVisible), menuRevealed=\(s.isFullscreenMenuBarRevealed))"
            },
            head: { sample in
                let env = IsolatedEnv_P073_P074(tag: "p073")
                defer { env.cleanup() }

                env.appState.settingsStore.settings.tabBarLayout = sample.tabBarLayout
                env.appState.settingsStore.settings.alwaysShowTabBar = sample.alwaysShowTabBar

                let winState = env.appState.registerWindow(isPrivate: false, initialURL: "https://example.com/p073")
                for i in 1..<sample.tabCount {
                    _ = env.appState.createTab(in: winState, urlString: "https://example.com/p073-\(i)", select: false)
                }

                winState.isWindowFullscreen = sample.isWindowFullscreen
                winState.isTabFullscreen = sample.isTabFullscreen
                winState.isFindBarVisible = sample.isFindBarVisible
                winState.isFullscreenMenuBarRevealed = sample.isFullscreenMenuBarRevealed
                winState.fullscreenMenuBarRevealOffset = sample.expectedRevealShift

                // 1. BrowserWindowState invariant: toolbar stays shown in Browser Fullscreen, hides ONLY in HTML5 video fullscreen.
                let expectedShown = !sample.isTabFullscreen
                try ptkAssert(
                    winState.shouldShowFullscreenToolbar == expectedShown,
                    "shouldShowFullscreenToolbar=\(winState.shouldShowFullscreenToolbar) != expected \(expectedShown) for \(sample)"
                )

                // 2. Real SafariRootWindowView mounted in NSHostingView + NSWindow.
                let nsWin = makeOffscreenBrowserWindow(width: sample.windowWidth, height: sample.windowHeight)
                let hv = mountAndPumpRootView(appState: env.appState, windowState: winState, in: nsWin)
                defer {
                    nsWin.contentView = nil
                    nsWin.close()
                    env.appState.unregisterWindow(winState)
                }

                guard let cefView = findCEFHostView(in: hv) else {
                    try ptkFail("CEFHostContainerNSView missing from SafariRootWindowView hierarchy")
                }
                let contentH = nsWin.contentView?.bounds.height ?? CGFloat(sample.windowHeight)
                let actualTopY = topDownY(of: cefView, in: nsWin)
                let expectedTopY = sample.expectedViewportTopY
                let expectedHeight = max(1, contentH - expectedTopY)

                try ptkAssert(
                    abs(actualTopY - expectedTopY) <= 0.5,
                    "SafariRootWindowView viewport top Y=\(String(format: "%.2f", actualTopY))pt != expected \(String(format: "%.2f", expectedTopY))pt"
                )
                try ptkAssert(
                    abs(cefView.bounds.height - expectedHeight) <= 0.5,
                    "SafariRootWindowView viewport height=\(String(format: "%.2f", cefView.bounds.height))pt != expected \(String(format: "%.2f", expectedHeight))pt"
                )
                if let activeHandle = winState.activeTab?.engineHandle,
                   let resized = env.engine.lastResizedSizeByHandle[activeHandle]
                {
                    try ptkAssert(
                        abs(resized.height - expectedHeight) <= 0.5,
                        "Engine resizeTab height=\(String(format: "%.2f", resized.height))pt != expected \(String(format: "%.2f", expectedHeight))pt"
                    )
                }

                // 3. Optional AX check on SafariToolbarView when accessibility tree is populated.
                let axByHelp = collectAXElementsByHelp(in: hv)
                if let newTabRect = axByHelp["新建标签页 (⌘T)"] {
                    let topFromWinTop = nsWin.frame.maxY - newTabRect.midY
                    if expectedShown {
                        try ptkAssert(
                            topFromWinTop >= 0.0 && topFromWinTop <= sample.expectedTopChromeHeight + sample.expectedRevealShift,
                            "Toolbar button shifted out of visible top chrome (topDist=\(topFromWinTop)) when toolbar must be shown"
                        )
                    } else {
                        try ptkAssert(
                            topFromWinTop < 0.0,
                            "Toolbar button remained visible (topDist=\(topFromWinTop)) during HTML5 video fullscreen"
                        )
                    }
                }

                // 4. SafariumUIEntryPoint native ABI integration verification (on representative fullscreen combinations).
                #if SAFARIUM_NATIVE_FRAMEWORK
                if !sample.isFindBarVisible && sample.tabBarLayout == .compact && sample.tabCount == 1 && !sample.isFullscreenMenuBarRevealed {
                    try verifyP073NativeEntryPoint(sample: sample)
                }
                #endif
            },
            prefix: { sample in
                // Pre-fix (<commit>~1, c359ddc~1) hid toolbar & shifted viewport to y=0 whenever isWindowFullscreen == true
                // (unless temporarily hover-revealed).
                let preFixShouldShowToolbar = sample.isWindowFullscreen ? false : !sample.isTabFullscreen
                let preFixViewportTopY: CGFloat = preFixShouldShowToolbar ? sample.expectedTopChromeHeight : 0.0

                try ptkAssert(
                    preFixShouldShowToolbar == !sample.isTabFullscreen,
                    "BUG-073 pre-fix (<commit>~1): Browser Window Fullscreen hid toolbar (shouldShow=\(preFixShouldShowToolbar), expected=\(!sample.isTabFullscreen))"
                )
                try ptkAssert(
                    abs(preFixViewportTopY - sample.expectedViewportTopY) <= 0.5,
                    "BUG-073 pre-fix (<commit>~1): viewport shifted to y=\(preFixViewportTopY) instead of \(sample.expectedViewportTopY)"
                )
            }
        )
    }

    private static func registerP074(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-074",
            propId: "P074",
            title: "Pixel-exact fullscreen hover traffic lights cy = 55.8pt",
            commit: "05ea0f5",
            generate: { prng, trial in
                let isWinFS: Bool
                let isRevealed: Bool
                let isSidebar: Bool
                switch trial {
                case 0:
                    isWinFS = true; isRevealed = true; isSidebar = false
                case 1:
                    isWinFS = false; isRevealed = false; isSidebar = false
                case 2:
                    isWinFS = true; isRevealed = false; isSidebar = false
                default:
                    isWinFS = prng.nextBool(probability: 0.7)
                    isRevealed = isWinFS && prng.nextBool(probability: 0.7)
                    isSidebar = prng.nextBool(probability: 0.2)
                }
                return P074Sample(
                    isWindowFullscreen: isWinFS,
                    isTabFullscreen: false,
                    isFullscreenMenuBarRevealed: isRevealed,
                    isSidebarVisible: isSidebar,
                    tabBarLayout: prng.nextBool() ? .compact : .separate,
                    windowWidth: prng.nextInt(in: 900...1800),
                    windowHeight: prng.nextInt(in: 560...1100)
                )
            },
            shrink: { s in
                var out: [P074Sample] = []
                if s.isSidebarVisible {
                    var c = s; c.isSidebarVisible = false; out.append(c)
                }
                if s.tabBarLayout == .separate {
                    var c = s; c.tabBarLayout = .compact; out.append(c)
                }
                if s.windowWidth > 900 {
                    var c = s; c.windowWidth = 900; out.append(c)
                }
                if s.windowHeight > 560 {
                    var c = s; c.windowHeight = 560; out.append(c)
                }
                return out
            },
            describe: { s in
                "P074Sample(winFS=\(s.isWindowFullscreen), menuRevealed=\(s.isFullscreenMenuBarRevealed), sidebar=\(s.isSidebarVisible), size=\(s.windowWidth)x\(s.windowHeight))"
            },
            head: { sample in
                // 1. Pixel-exact metric constants from SafariMetrics.Fullscreen & SafariMetrics.TrafficLights.
                try ptkAssert(
                    abs(SafariMetrics.Fullscreen.toolbarHoverOffsetY - 30.0) <= 0.001,
                    "SafariMetrics.Fullscreen.toolbarHoverOffsetY=\(SafariMetrics.Fullscreen.toolbarHoverOffsetY) != 30.0"
                )
                try ptkAssert(
                    abs(SafariMetrics.Fullscreen.trafficLightHoverCenterY - 55.8) <= 0.001,
                    "SafariMetrics.Fullscreen.trafficLightHoverCenterY=\(SafariMetrics.Fullscreen.trafficLightHoverCenterY) != 55.8"
                )
                try ptkAssert(
                    abs(SafariMetrics.TrafficLights.centerY - 26.0) <= 0.001,
                    "SafariMetrics.TrafficLights.centerY=\(SafariMetrics.TrafficLights.centerY) != 26.0"
                )

                // 2. TrafficLightLayoutHelper.position on real NSWindow across fullscreen reveal (55.8pt) vs windowed (26.0pt).
                let nsWin = makeOffscreenBrowserWindow(width: sample.windowWidth, height: sample.windowHeight)
                let env = IsolatedEnv_P073_P074(tag: "p074")
                env.appState.settingsStore.settings.tabBarLayout = sample.tabBarLayout
                let winState = env.appState.registerWindow(isPrivate: false, initialURL: "https://example.com/p074")
                winState.isWindowFullscreen = sample.isWindowFullscreen
                winState.isTabFullscreen = sample.isTabFullscreen
                winState.isFullscreenMenuBarRevealed = sample.isFullscreenMenuBarRevealed
                winState.isSidebarVisible = sample.isSidebarVisible
                winState.fullscreenMenuBarRevealOffset = sample.isFullscreenHoverRevealed
                    ? SafariMetrics.Fullscreen.toolbarHoverOffsetY
                    : 0.0

                let hv = mountAndPumpRootView(appState: env.appState, windowState: winState, in: nsWin)
                defer {
                    nsWin.contentView = nil
                    nsWin.close()
                    env.appState.unregisterWindow(winState)
                    env.cleanup()
                }

                if sample.isFullscreenHoverRevealed {
                    try ptkAssert(
                        abs(winState.fullscreenMenuBarRevealOffset - 30.0) <= 0.001,
                        "fullscreenMenuBarRevealOffset=\(winState.fullscreenMenuBarRevealOffset) != 30.0"
                    )
                    TrafficLightLayoutHelper.position(
                        window: nsWin,
                        centerY: SafariMetrics.Fullscreen.trafficLightHoverCenterY
                    )
                    let lights = trafficLightMetrics(in: nsWin)
                    try ptkAssert(lights.count == 3, "Expected 3 standard window buttons, found \(lights.count)")
                    let hitHalf = SafariMetrics.TrafficLights.hitSize / 2.0
                    for m in lights {
                        try ptkAssert(
                            abs(m.topDist - 55.8) <= 0.5,
                            "Fullscreen hover traffic light[\(m.index)] cy=\(String(format: "%.2f", m.topDist))pt != 55.8pt"
                        )
                        let expectedMidX = SafariMetrics.TrafficLights.closeX + CGFloat(m.index) * SafariMetrics.TrafficLights.stepX + hitHalf
                        try ptkAssert(
                            abs(m.midX - expectedMidX) <= 0.5,
                            "Fullscreen hover traffic light[\(m.index)] midX=\(String(format: "%.2f", m.midX)) != \(expectedMidX)"
                        )
                    }
                } else if !sample.isWindowFullscreen {
                    try ptkAssert(
                        abs(winState.fullscreenMenuBarRevealOffset) <= 0.001,
                        "Windowed fullscreenMenuBarRevealOffset=\(winState.fullscreenMenuBarRevealOffset) != 0.0"
                    )
                    TrafficLightLayoutHelper.position(
                        window: nsWin,
                        centerY: SafariMetrics.TrafficLights.centerY
                    )
                    let lights = trafficLightMetrics(in: nsWin)
                    try ptkAssert(lights.count == 3, "Expected 3 standard window buttons, found \(lights.count)")
                    for m in lights {
                        try ptkAssert(
                            abs(m.topDist - 26.0) <= 0.5,
                            "Windowed traffic light[\(m.index)] cy=\(String(format: "%.2f", m.topDist))pt != 26.0pt"
                        )
                    }
                }

                // 3. Verify 30.0pt downward toolbar shift in SafariRootWindowView viewport layout.
                guard let cefView = findCEFHostView(in: hv) else {
                    try ptkFail("CEFHostContainerNSView missing from SafariRootWindowView")
                }
                let actualTopY = topDownY(of: cefView, in: nsWin)
                let baseTopChrome = SafariMetrics.Toolbar.height
                    + (sample.tabBarLayout == .separate && env.appState.settingsStore.settings.alwaysShowTabBar ? SafariMetrics.TabBar.separateTotalHeight : 0)
                let expectedTopY = baseTopChrome + (sample.isFullscreenHoverRevealed ? 30.0 : 0.0)
                try ptkAssert(
                    abs(actualTopY - expectedTopY) <= 0.5,
                    "Toolbar reveal viewport offset topY=\(String(format: "%.2f", actualTopY))pt != expected \(String(format: "%.2f", expectedTopY))pt"
                )

                // 4. FullscreenTrafficLightsView geometry & AX presence under fullscreen reveal.
                let axByHelp = collectAXElementsByHelp(in: hv)
                let hasFullscreenCloseBtn = axByHelp["关闭窗口"] != nil
                let hasFullscreenExitBtn = axByHelp["退出全屏"] != nil
                if !axByHelp.isEmpty {
                    let expectedTLView = sample.isFullscreenHoverRevealed && !sample.isSidebarVisible
                    if expectedTLView && (hasFullscreenCloseBtn || hasFullscreenExitBtn) {
                        if let closeRect = axByHelp["关闭窗口"] {
                            let cyFromTop = nsWin.frame.maxY - closeRect.midY
                            try ptkAssert(
                                abs(cyFromTop - 55.8) <= 0.5,
                                "FullscreenTrafficLightsView close button cy=\(String(format: "%.2f", cyFromTop))pt != 55.8pt"
                            )
                        }
                        if let exitRect = axByHelp["退出全屏"] {
                            let cyFromTop = nsWin.frame.maxY - exitRect.midY
                            try ptkAssert(
                                abs(cyFromTop - 55.8) <= 0.5,
                                "FullscreenTrafficLightsView exit button cy=\(String(format: "%.2f", cyFromTop))pt != 55.8pt"
                            )
                        }
                    } else if !expectedTLView {
                        try ptkAssert(
                            !hasFullscreenCloseBtn && !hasFullscreenExitBtn,
                            "FullscreenTrafficLightsView should not render when not in fullscreen menu-bar reveal without sidebar"
                        )
                    }
                }

                // 5. SafariumUIEntryPoint integration test on trial 0.
                #if SAFARIUM_NATIVE_FRAMEWORK
                if sample.isFullscreenHoverRevealed && !sample.isSidebarVisible && sample.tabBarLayout == .compact {
                    try verifyP074NativeEntryPoint(width: sample.windowWidth, height: sample.windowHeight)
                }
                #endif
            },
            prefix: { sample in
                // Pre-fix (<commit>~1, 05ea0f5~1): fullscreen hover traffic lights remained at windowed cy == 26.0
                // (or uncalibrated topOffset + 26.0 != 55.8pt).
                let nsWin = makeOffscreenBrowserWindow(width: sample.windowWidth, height: sample.windowHeight)
                defer { nsWin.close() }

                let preFixCenterY: CGFloat = SafariMetrics.TrafficLights.centerY // 26.0pt
                TrafficLightLayoutHelper.position(window: nsWin, centerY: preFixCenterY)
                let lights = trafficLightMetrics(in: nsWin)
                try ptkAssert(lights.count == 3, "Missing standard window buttons on pre-fix test window")

                let expectedCY: CGFloat = sample.isFullscreenHoverRevealed
                    ? SafariMetrics.Fullscreen.trafficLightHoverCenterY
                    : SafariMetrics.TrafficLights.centerY
                for m in lights {
                    try ptkAssert(
                        abs(m.topDist - expectedCY) <= 0.5,
                        "BUG-074 pre-fix (<commit>~1): fullscreen hover traffic light[\(m.index)] misaligned at cy=\(String(format: "%.2f", m.topDist))pt (expected \(String(format: "%.1f", expectedCY))pt)"
                    )
                }
            }
        )
    }

    #if SAFARIUM_NATIVE_FRAMEWORK
    private static func verifyP073NativeEntryPoint(sample: P073Sample) throws {
        NativeEntryHook_P073_P074.reset()
        var hostAPI = NativeEntryHook_P073_P074.makeHostAPI()
        var uiAPI = SafariumUIAPI()

        let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
        try ptkAssert(ok, "SafariumUIEntryPoint returned false")
        defer {
            uiAPI.on_browser_closing?(uiAPI.user_data, 1)
            uiAPI.on_shutdown?(uiAPI.user_data)
            NativeEntryHook_P073_P074.reset()
        }

        let win = makeOffscreenBrowserWindow(width: sample.windowWidth, height: sample.windowHeight)
        defer {
            win.contentView = nil
            win.close()
        }

        uiAPI.on_browser_created?(uiAPI.user_data, 1, Unmanaged.passUnretained(win).toOpaque(), false)
        if let hostView = NativeEntryHook_P073_P074.attachedHostingView {
            hostView.frame = win.contentView?.bounds ?? NSRect(origin: .zero, size: win.frame.size)
            win.contentView?.addSubview(hostView)
        }

        "https://example.com/native-p073".withCString { urlPtr in
            uiAPI.on_tab_inserted?(uiAPI.user_data, 1, 101, 0, true, false, urlPtr)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        NativeEntryHook_P073_P074.capturedViewportUpdates.removeAll()

        NotificationCenter.default.post(
            name: Notification.Name("SafariumFullscreenStateChanged"),
            object: win,
            userInfo: ["isFullscreen": sample.isWindowFullscreen, "isTabFullscreen": sample.isTabFullscreen]
        )
        for _ in 0..<5 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
            if !NativeEntryHook_P073_P074.capturedViewportUpdates.isEmpty { break }
        }

        if let latest = NativeEntryHook_P073_P074.capturedViewportUpdates.last(where: { $0.visible }) {
            if sample.isTabFullscreen {
                try ptkAssert(
                    abs(latest.rect.origin.y) <= 0.5,
                    "SafariumUIEntryPoint HTML5 video fullscreen viewport y=\(latest.rect.origin.y) != 0"
                )
            } else {
                try ptkAssert(
                    latest.rect.origin.y >= SafariMetrics.Toolbar.height - 0.5,
                    "SafariumUIEntryPoint fullscreen viewport y=\(latest.rect.origin.y) hid toolbar (< \(SafariMetrics.Toolbar.height))"
                )
            }
        }

        if let hostView = NativeEntryHook_P073_P074.attachedHostingView {
            let topHitPt = NSPoint(x: CGFloat(sample.windowWidth) * 0.5, y: CGFloat(sample.windowHeight) - 26.0)
            let hit = hostView.hitTest(topHitPt)
            if sample.isTabFullscreen {
                try ptkAssert(hit == nil, "SafariumOverlayHostingView should pass through hits in HTML5 video fullscreen")
            }
        }
    }

    private static func verifyP074NativeEntryPoint(width: Int, height: Int) throws {
        NativeEntryHook_P073_P074.reset()
        var hostAPI = NativeEntryHook_P073_P074.makeHostAPI()
        var uiAPI = SafariumUIAPI()

        let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
        try ptkAssert(ok, "SafariumUIEntryPoint returned false")
        defer {
            uiAPI.on_browser_closing?(uiAPI.user_data, 1)
            uiAPI.on_shutdown?(uiAPI.user_data)
            NativeEntryHook_P073_P074.reset()
        }

        let win = makeOffscreenBrowserWindow(width: width, height: height)
        defer {
            win.contentView = nil
            win.close()
        }

        uiAPI.on_browser_created?(uiAPI.user_data, 1, Unmanaged.passUnretained(win).toOpaque(), false)
        if let hostView = NativeEntryHook_P073_P074.attachedHostingView {
            hostView.frame = win.contentView?.bounds ?? NSRect(origin: .zero, size: win.frame.size)
            win.contentView?.addSubview(hostView)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))

        // Windowed state: traffic lights must be positioned at cy = 26.0pt.
        let windowedLights = trafficLightMetrics(in: win)
        try ptkAssert(windowedLights.count == 3, "Missing standard window buttons in SafariumUIEntryPoint windowed window")
        for m in windowedLights {
            try ptkAssert(
                abs(m.topDist - 26.0) <= 0.5,
                "SafariumUIEntryPoint windowed traffic light[\(m.index)] cy=\(String(format: "%.2f", m.topDist))pt != 26.0pt"
            )
        }

        // Enter Browser Window Fullscreen and dispatch top-edge mouseMoved if local monitors fire.
        "https://example.com/native-p074".withCString { urlPtr in
            uiAPI.on_tab_inserted?(uiAPI.user_data, 1, 201, 0, true, false, urlPtr)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        NotificationCenter.default.post(
            name: Notification.Name("SafariumFullscreenStateChanged"),
            object: win,
            userInfo: ["isFullscreen": true, "isTabFullscreen": false]
        )
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        NativeEntryHook_P073_P074.capturedViewportUpdates.removeAll()

        if let moveEv = NSEvent.mouseEvent(
            with: .mouseMoved,
            location: NSPoint(x: 200, y: CGFloat(height) - 1.0),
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
            if let revealedVP = NativeEntryHook_P073_P074.capturedViewportUpdates.last(where: { $0.visible }),
               revealedVP.rect.origin.y >= SafariMetrics.Toolbar.height + 29.5
            {
                let fsLights = trafficLightMetrics(in: win)
                for m in fsLights {
                    try ptkAssert(
                        abs(m.topDist - 55.8) <= 0.5,
                        "SafariumUIEntryPoint fullscreen hover traffic light[\(m.index)] cy=\(String(format: "%.2f", m.topDist))pt != 55.8pt"
                    )
                }
            }
        }
    }
    #endif
}
