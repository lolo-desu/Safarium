import AppKit
import Foundation

// MARK: - Private Test Doubles & Helpers (Scoped to Shard_P083_P084)

@MainActor
private final class MockEngine_P083: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()

    private(set) var showTabCallCount: Int = 0
    private(set) var shownHandles: [BrowserTabHandle] = []
    private(set) var resizeCalls: [(handle: BrowserTabHandle, size: CGSize)] = []
    private var views: [BrowserTabHandle: NSView] = [:]

    func registerTab(frame: CGRect = NSRect(x: 0, y: 0, width: 800, height: 600)) -> (handle: BrowserTabHandle, view: NSView) {
        createTab(initialURL: nil, isPrivate: false, frame: frame)
    }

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

    func showTab(_ tab: BrowserTabHandle) {
        showTabCallCount += 1
        shownHandles.append(tab)
    }

    func hideTab(_ tab: BrowserTabHandle) {}

    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {
        resizeCalls.append((tab, size))
    }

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

/// Pre-fix (3e8fb53~1) model of `CEFHostContainerNSView`:
/// unconditionally invoked `engine.showTab(handle)` during `attach(handle:engine:)`,
/// even when running under `SAFARIUM_NATIVE_FRAMEWORK`.
private final class PreFixCEFHostContainerNSView_P083: NSView {
    var currentHandle: BrowserTabHandle?
    weak var engine: (any BrowserEngineProtocol)?
    private weak var embeddedWebView: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    func attach(handle: BrowserTabHandle?, engine: any BrowserEngineProtocol) {
        self.engine = engine
        if currentHandle == handle, let existing = embeddedWebView, existing.superview === self {
            syncWebViewFrame()
            return
        }
        if let prev = embeddedWebView, prev.superview === self {
            prev.removeFromSuperview()
        }
        embeddedWebView = nil
        currentHandle = handle
        guard let handle, let webView = engine.view(for: handle) else { return }
        if webView.superview !== self {
            webView.removeFromSuperview()
            webView.translatesAutoresizingMaskIntoConstraints = true
            webView.autoresizingMask = [.width, .height]
            webView.frame = NSRect(origin: .zero, size: bounds.size)
            addSubview(webView)
        }
        embeddedWebView = webView
        // Pre-fix 3e8fb53~1 bug: called engine.showTab(handle) unconditionally without #if !SAFARIUM_NATIVE_FRAMEWORK.
        engine.showTab(handle)
        syncWebViewFrame()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncWebViewFrame()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncWebViewFrame()
    }

    func syncWebViewFrame() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        if let wv = embeddedWebView {
            wv.frame = NSRect(origin: .zero, size: bounds.size)
        }
        if let h = currentHandle {
            engine?.resizeTab(h, to: bounds.size)
        }
    }
}

@MainActor
private enum P084WindowHelpers {
    static let buttonTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    static func makeTestWindow(width: CGFloat, height: CGFloat) -> NSWindow {
        _ = NSApplication.shared
        let win = NSWindow(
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

    static func trafficLightMetrics(in window: NSWindow) -> [(index: Int, midX: CGFloat, topDist: CGFloat)] {
        let winH = window.frame.height
        var out: [(Int, CGFloat, CGFloat)] = []
        for (idx, type) in buttonTypes.enumerated() {
            guard let btn = window.standardWindowButton(type) else { continue }
            let rectInWin = btn.convert(btn.bounds, to: nil)
            out.append((idx, rectInWin.midX, winH - rectInWin.midY))
        }
        return out
    }

    static func perturbButton(
        _ btn: NSButton,
        in window: NSWindow,
        index: Int,
        topCenterY: CGFloat,
        leadingX: CGFloat = 7.0,
        stepX: CGFloat = 20.0
    ) throws {
        guard let sv = btn.superview else {
            try ptkFail("Standard window button[\(index)] has no superview")
        }
        let sz = btn.frame.size
        let cx = leadingX + CGFloat(index) * stepX + sz.width / 2.0
        let winRect = NSRect(
            x: cx - sz.width / 2.0,
            y: (window.frame.height - topCenterY) - sz.height / 2.0,
            width: sz.width,
            height: sz.height
        )
        let localRect = sv.convert(winRect, from: nil)
        btn.setFrameOrigin(localRect.origin)
    }

    static func areTrafficLightsAtTahoePosition(in window: NSWindow) -> Bool {
        let metrics = trafficLightMetrics(in: window)
        guard metrics.count == 3 else { return false }
        let hitHalf = SafariMetrics.TrafficLights.hitSize / 2.0
        for m in metrics {
            let expectedMidX = SafariMetrics.TrafficLights.closeX + CGFloat(m.index) * SafariMetrics.TrafficLights.stepX + hitHalf
            if abs(m.topDist - SafariMetrics.TrafficLights.centerY) > 0.5 || abs(m.midX - expectedMidX) > 0.5 {
                return false
            }
        }
        return true
    }

    static func pumpUntilTrafficLightsSnapped(in window: NSWindow, timeout: TimeInterval = 0.5) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while Date() < deadline {
            if areTrafficLightsAtTahoePosition(in: window) {
                return true
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        return areTrafficLightsAtTahoePosition(in: window)
    }
}

// MARK: - Shard_P083_P084

@MainActor
public final class Shard_P083_P084: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP083(into: registry)
        registerP084(into: registry)
    }

    private static func registerP083(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-083",
            propId: "P083",
            title: "Embedded CEFHostContainerNSView never calls redundant engine.showTab in Native mode",
            commit: "3e8fb53",
            head: { prng, _ in
                _ = NSApplication.shared
                let mockEngine = MockEngine_P083()

                let w1 = CGFloat(prng.nextInt(in: 640...1600))
                let h1 = CGFloat(prng.nextInt(in: 400...1000))
                let w2 = CGFloat(prng.nextInt(in: 640...1600))
                let h2 = CGFloat(prng.nextInt(in: 400...1000))

                let win = NSWindow(
                    contentRect: NSRect(x: -16000, y: -16000, width: w1, height: h1),
                    styleMask: [.titled, .closable, .resizable],
                    backing: .buffered,
                    defer: false
                )
                win.isReleasedWhenClosed = false
                defer { win.close() }

                let container = CEFHostContainerNSView(frame: NSRect(x: 0, y: 0, width: w1, height: h1))
                let (handle1, webView1) = mockEngine.registerTab(frame: NSRect(x: 0, y: 0, width: w1, height: h1))
                let (handle2, webView2) = mockEngine.registerTab(frame: NSRect(x: 0, y: 0, width: w1, height: h1))

                container.attach(handle: handle1, engine: mockEngine)
                try ptkAssert(container.currentHandle == handle1, "Expected currentHandle == handle1 after attach")
                try ptkAssert(webView1.superview === container, "Expected webView1 embedded in CEFHostContainerNSView")

                win.contentView?.addSubview(container)
                container.setFrameSize(NSSize(width: w2, height: h2))
                container.viewDidMoveToWindow()
                container.layout()

                // Re-attach same handle and switch to another handle as SwiftUI updateNSView does.
                container.attach(handle: handle1, engine: mockEngine)
                container.attach(handle: handle2, engine: mockEngine)
                try ptkAssert(webView2.superview === container, "Expected webView2 embedded after handle switch")
                try ptkAssert(webView1.superview == nil, "Expected previous webView1 removed on handle switch")

                container.attach(handle: nil, engine: mockEngine)
                try ptkAssert(!mockEngine.resizeCalls.isEmpty, "Expected resizeTab calls during attach/setFrameSize/viewDidMoveToWindow")

                #if SAFARIUM_NATIVE_FRAMEWORK
                try ptkAssert(
                    mockEngine.showTabCallCount == 0,
                    "Embedded CEFHostContainerNSView must never call engine.showTab under SAFARIUM_NATIVE_FRAMEWORK (got \(mockEngine.showTabCallCount))"
                )
                #else
                try ptkAssert(
                    mockEngine.showTabCallCount == 0,
                    "Embedded CEFHostContainerNSView must never call redundant engine.showTab (got \(mockEngine.showTabCallCount))"
                )
                #endif
            },
            prefix: { prng, _ in
                _ = NSApplication.shared
                let mockEngine = MockEngine_P083()

                let w = CGFloat(prng.nextInt(in: 640...1600))
                let h = CGFloat(prng.nextInt(in: 400...1000))
                let container = PreFixCEFHostContainerNSView_P083(frame: NSRect(x: 0, y: 0, width: w, height: h))
                let (handle, _) = mockEngine.registerTab(frame: NSRect(x: 0, y: 0, width: w, height: h))

                container.attach(handle: handle, engine: mockEngine)
                container.setFrameSize(NSSize(width: w + 40, height: h + 20))
                container.viewDidMoveToWindow()

                try ptkAssert(
                    mockEngine.showTabCallCount == 0,
                    "Pre-fix 3e8fb53~1 CEFHostContainerNSView.attach unconditionally called engine.showTab (\(mockEngine.showTabCallCount)x) in Native mode"
                )
            }
        )
    }

    private static func registerP084(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-084",
            propId: "P084",
            title: "Traffic-light drift lock via frameDidChangeNotification & re-entrancy guard",
            commit: "3e8fb53",
            trials: 16,
            head: { prng, trial in
                #if SAFARIUM_NATIVE_FRAMEWORK
                let winW = CGFloat(prng.nextInt(in: 720...1600))
                let winH = CGFloat(prng.nextInt(in: 480...1000))
                let win = P084WindowHelpers.makeTestWindow(width: winW, height: winH)
                win.orderBack(nil)

                var hostAPI = SafariumHostAPI()
                hostAPI.abi_version = SAFARIUM_ABI_VERSION
                hostAPI.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
                var uiAPI = SafariumUIAPI()

                let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
                try ptkAssert(ok, "SafariumUIEntryPoint returned false")

                let browserId: SafariumBrowserId = 8400 + SafariumBrowserId(trial)
                var didCreateBrowser = false
                var passiveObserver: NSObjectProtocol?
                defer {
                    if let obs = passiveObserver {
                        NotificationCenter.default.removeObserver(obs)
                        passiveObserver = nil
                    }
                    if didCreateBrowser {
                        uiAPI.on_browser_closing?(uiAPI.user_data, browserId)
                    }
                    uiAPI.on_shutdown?(uiAPI.user_data)
                    win.orderOut(nil)
                    win.close()
                }

                uiAPI.on_browser_created?(
                    uiAPI.user_data,
                    browserId,
                    Unmanaged.passUnretained(win).toOpaque(),
                    false
                )
                didCreateBrowser = true

                // Wait for NativeBrowserWindowHost's async initial positionTahoeTrafficLights() pass.
                let initiallySnapped = P084WindowHelpers.pumpUntilTrafficLightsSnapped(in: win, timeout: 0.5)
                try ptkAssert(
                    initiallySnapped,
                    "NativeBrowserWindowHost did not initially snap traffic lights to (18, 41, 64), cy=26pt: \(P084WindowHelpers.trafficLightMetrics(in: win))"
                )

                for type in P084WindowHelpers.buttonTypes {
                    guard let btn = win.standardWindowButton(type) else {
                        try ptkFail("Missing standard window button \(type)")
                    }
                    try ptkAssert(
                        btn.postsFrameChangedNotifications,
                        "NativeBrowserWindowHost must enable postsFrameChangedNotifications on \(type)"
                    )
                }

                let targetIdx = prng.nextInt(in: 0..<P084WindowHelpers.buttonTypes.count)
                let targetType = P084WindowHelpers.buttonTypes[targetIdx]
                guard let targetBtn = win.standardWindowButton(targetType) else {
                    try ptkFail("Missing target button \(targetType)")
                }

                // Passive counter only — never repositions; snap-back must come from NativeBrowserWindowHost.
                var frameDidChangeCount = 0
                passiveObserver = NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification,
                    object: targetBtn,
                    queue: nil
                ) { _ in
                    MainActor.assumeIsolated {
                        frameDidChangeCount += 1
                    }
                }

                // Perturb button Y away from 26.0pt (including AppKit's default ~18.0pt top-left origin).
                let driftedTopY: CGFloat = (trial == 0 || prng.nextBool(probability: 0.5))
                    ? 18.0
                    : CGFloat(prng.nextDouble(in: 12.0...22.0))
                try ptkAssert(
                    abs(driftedTopY - SafariMetrics.TrafficLights.centerY) > 2.0,
                    "Test drift target must differ from 26.0pt"
                )
                try P084WindowHelpers.perturbButton(targetBtn, in: win, index: targetIdx, topCenterY: driftedTopY)

                // Pump RunLoop.main so any queued notifications or async layout passes settle.
                let resnapped = P084WindowHelpers.pumpUntilTrafficLightsSnapped(in: win, timeout: 0.5)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))

                try ptkAssert(
                    resnapped,
                    "NativeBrowserWindowHost frameDidChangeNotification lock failed to snap drifted button[\(targetIdx)] back to (18, 41, 64), cy=26pt: \(P084WindowHelpers.trafficLightMetrics(in: win))"
                )
                try ptkAssert(
                    frameDidChangeCount >= 2 && frameDidChangeCount <= 8,
                    "Expected perturbation + bounded snap-back NSView.frameDidChangeNotification count (2...8) without infinite recursion, got \(frameDidChangeCount)"
                )
                try ptkAssert(
                    !TrafficLightLayoutHelper.isRepositioning(win),
                    "TrafficLightLayoutHelper.isRepositioning must reset to false after snap-back completes"
                )

                let snappedMetrics = P084WindowHelpers.trafficLightMetrics(in: win)
                let hitHalf = SafariMetrics.TrafficLights.hitSize / 2.0
                for m in snappedMetrics {
                    try ptkAssert(
                        abs(m.topDist - SafariMetrics.TrafficLights.centerY) <= 0.5,
                        "Traffic light[\(m.index)] midY remained drifted at \(String(format: "%.2f", m.topDist))pt from top (expected \(SafariMetrics.TrafficLights.centerY)pt)"
                    )
                    let expectedMidX = SafariMetrics.TrafficLights.closeX + CGFloat(m.index) * SafariMetrics.TrafficLights.stepX + hitHalf
                    try ptkAssert(
                        abs(m.midX - expectedMidX) <= 0.5,
                        "Traffic light[\(m.index)] midX=\(String(format: "%.2f", m.midX))pt (expected \(expectedMidX)pt)"
                    )
                }
                #else
                try ptkFail("P084 requires SAFARIUM_NATIVE_FRAMEWORK to exercise SafariumUIEntryPoint / NativeBrowserWindowHost")
                #endif
            },
            prefix: { prng, _ in
                let winW = CGFloat(prng.nextInt(in: 720...1600))
                let winH = CGFloat(prng.nextInt(in: 480...1000))
                let win = P084WindowHelpers.makeTestWindow(width: winW, height: winH)
                defer { win.close() }

                // Pre-fix 3e8fb53~1: positioned traffic lights initially without installing
                // NSView.frameDidChangeNotification observers on standard window buttons.
                TrafficLightLayoutHelper.position(window: win, centerY: SafariMetrics.TrafficLights.centerY)

                let targetIdx = prng.nextInt(in: 0..<P084WindowHelpers.buttonTypes.count)
                guard let targetBtn = win.standardWindowButton(P084WindowHelpers.buttonTypes[targetIdx]) else {
                    try ptkFail("Missing target button in pre-fix model")
                }

                // Simulate AppKit NSThemeFrame resetting traffic light Y back to default ~18pt.
                try P084WindowHelpers.perturbButton(targetBtn, in: win, index: targetIdx, topCenterY: 18.0)

                let metrics = P084WindowHelpers.trafficLightMetrics(in: win)
                let afterTopDist = metrics[targetIdx].topDist
                try ptkAssert(
                    abs(afterTopDist - SafariMetrics.TrafficLights.centerY) <= 0.5,
                    "Pre-fix 3e8fb53~1 lacked frameDidChangeNotification lock: traffic light[\(targetIdx)] drifted to \(String(format: "%.2f", afterTopDist))pt from top (expected \(SafariMetrics.TrafficLights.centerY)pt)"
                )
            }
        )
    }
}
