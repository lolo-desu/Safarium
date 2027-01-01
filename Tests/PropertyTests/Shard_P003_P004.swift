import AppKit
import Foundation

// MARK: - Helpers & Mocks for BUG-003 and BUG-004

@MainActor
private final class MockCEFEngineP004: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()

    private var viewsByHandle: [BrowserTabHandle: NSView] = [:]
    var resizedSizes: [CGSize] = []

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        viewsByHandle[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        viewsByHandle.removeValue(forKey: tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? {
        viewsByHandle[tab]
    }

    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}

    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {
        resizedSizes.append(size)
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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        completion?()
    }
}

/// Pre-fix (`32272a0~1`) model of `CEFHostContainerNSView`:
/// - `clipsToBounds` left as `false`
/// - `syncWebViewFrame` assigns `webView.frame = bounds` instead of `NSRect(origin: .zero, size: bounds.size)`
/// - `setFrameOrigin` does not call `syncWebViewFrame()`
private final class PreFixCEFHostContainerNSView: NSView {
    private weak var embeddedWebView: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    func attachMockChild(_ view: NSView) {
        if let prev = embeddedWebView, prev.superview === self {
            prev.removeFromSuperview()
        }
        view.removeFromSuperview()
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = [.width, .height]
        view.frame = bounds
        addSubview(view)
        embeddedWebView = view
        syncWebViewFrame()
    }

    override func layout() {
        super.layout()
        syncWebViewFrame()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncWebViewFrame()
    }

    // Pre-fix bug: missing setFrameOrigin override syncing child webview frame.

    func syncWebViewFrame() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        if let wv = embeddedWebView {
            wv.frame = bounds
        }
    }
}

// MARK: - Property Samples

private struct P003Sample: Sendable {
    var primaryWidth: CGFloat
    var primaryHeight: CGFloat
    var secondaryOriginX: CGFloat
    var secondaryWidth: CGFloat
    var secondaryHeight: CGFloat
    var requestedWidth: CGFloat
    var requestedHeight: CGFloat
    var cascadeIndex: Int
    var hostScreenIsNil: Bool
    var launchDisplay: String
}

private struct P004Sample: Sendable {
    var initialWidth: CGFloat
    var initialHeight: CGFloat
    var boundsOriginX: CGFloat
    var boundsOriginY: CGFloat
    var newOriginX: CGFloat
    var newOriginY: CGFloat
    var newWidth: CGFloat
    var newHeight: CGFloat
    var operations: [Int]
}

// MARK: - Multi-Screen Placement Model (BUG-003)

private struct SimulatedScreen: Sendable {
    let frame: NSRect
    let visibleFrame: NSRect
    let isMain: Bool
}

private func selectTargetScreen(screens: [SimulatedScreen], launchDisplay: String) -> SimulatedScreen? {
    if launchDisplay.lowercased() == "secondary" {
        return screens.first(where: { $0.frame.origin.x >= 2048 })
            ?? screens.first(where: { !$0.isMain && $0.frame.origin != .zero })
            ?? (screens.count > 1 ? screens[1] : nil)
            ?? screens.first(where: { $0.isMain })
            ?? screens.first
    }
    return screens.first(where: { $0.isMain }) ?? screens.first
}

private func computeCenteredFrame(
    size: NSSize,
    cascadeIndex: Int,
    targetScreen: SimulatedScreen?
) -> NSRect {
    guard let screen = targetScreen else {
        return NSRect(x: 120, y: 120, width: size.width, height: size.height)
    }
    let vis = screen.visibleFrame
    let off = CGFloat(cascadeIndex % 6) * 24
    let w = min(size.width, max(SafariMetrics.Window.minWidth, vis.width - 28))
    let h = min(size.height, max(SafariMetrics.Window.minHeight, vis.height - 28))
    return NSRect(
        x: vis.origin.x + floor((vis.width - w) / 2) + off,
        y: max(vis.origin.y + 8, vis.origin.y + floor((vis.height - h) / 2) - off),
        width: w,
        height: h
    )
}

private func withLaunchDisplayEnv<T>(_ value: String?, body: () throws -> T) rethrows -> T {
    let key = "SAFARIUM_LAUNCH_DISPLAY"
    let hadExisting = getenv(key) != nil
    let previous = hadExisting ? String(cString: getenv(key)!) : nil
    defer {
        if let previous {
            setenv(key, previous, 1)
        } else {
            unsetenv(key)
        }
    }
    if let value {
        setenv(key, value, 1)
    } else {
        unsetenv(key)
    }
    return try body()
}

// MARK: - Shard Registration

@MainActor
public final class Shard_P003_P004: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP003(into: registry)
        registerP004(into: registry)
    }

    private static func registerP003(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-003",
            propId: "P003",
            title: "Secondary display placement / setFrame",
            commit: "32272a0",
            generate: { prng, trial in
                let launchOptions = ["secondary", "SECONDARY", "primary", ""]
                let launchDisplay = trial == 0
                    ? "secondary"
                    : (prng.nextBool(probability: 0.72) ? "secondary" : prng.pick(from: launchOptions))
                let hostScreenIsNil = trial == 0 ? true : prng.nextBool(probability: 0.75)
                let primaryW = CGFloat(prng.nextInt(in: 1440...2048))
                let primaryH = CGFloat(prng.nextInt(in: 900...1440))
                let secOriginX = CGFloat(max(2048, Int(primaryW) + prng.nextInt(in: 0...512)))
                let secW = CGFloat(prng.nextInt(in: 1280...3840))
                let secH = CGFloat(prng.nextInt(in: 800...2160))
                let reqW = CGFloat(prng.nextInt(in: 720...1400))
                let reqH = CGFloat(prng.nextInt(in: 520...1000))
                let cascade = prng.nextInt(in: 0...11)
                return P003Sample(
                    primaryWidth: primaryW,
                    primaryHeight: primaryH,
                    secondaryOriginX: secOriginX,
                    secondaryWidth: secW,
                    secondaryHeight: secH,
                    requestedWidth: reqW,
                    requestedHeight: reqH,
                    cascadeIndex: cascade,
                    hostScreenIsNil: hostScreenIsNil,
                    launchDisplay: launchDisplay
                )
            },
            shrink: { s in
                var out: [P003Sample] = []
                if s.cascadeIndex != 0 {
                    var c = s; c.cascadeIndex = 0; out.append(c)
                }
                if s.secondaryOriginX > 2048 {
                    var c = s; c.secondaryOriginX = 2048; out.append(c)
                }
                return out
            },
            head: { s in
                // 1. Verify real SafariumWindowPlacement API behavior with SAFARIUM_LAUNCH_DISPLAY.
                let envVal: String? = s.launchDisplay.isEmpty ? nil : s.launchDisplay
                try withLaunchDisplayEnv(envVal) {
                    let expectedSecondary = s.launchDisplay.lowercased() == "secondary"
                    try ptkAssert(
                        SafariumWindowPlacement.prefersSecondaryDisplay == expectedSecondary,
                        "SafariumWindowPlacement.prefersSecondaryDisplay mismatch for '\(s.launchDisplay)'"
                    )
                    let realScreen = SafariumWindowPlacement.targetScreen()
                    let centered = SafariumWindowPlacement.centeredFrame(
                        size: NSSize(width: s.requestedWidth, height: s.requestedHeight),
                        cascadeIndex: s.cascadeIndex
                    )
                    try ptkAssert(
                        centered.width >= SafariMetrics.Window.minWidth && centered.height >= SafariMetrics.Window.minHeight,
                        "Centered frame smaller than minimum window size: \(centered)"
                    )
                    if let scr = realScreen {
                        try ptkAssert(
                            scr.frame.intersects(centered),
                            "Centered frame \(centered) must intersect target screen \(scr.frame)"
                        )
                        if expectedSecondary && NSScreen.screens.contains(where: { $0.frame.origin.x >= 2048 }) {
                            try ptkAssert(
                                scr.frame.origin.x >= 2048 && centered.origin.x >= 2048,
                                "Expected secondary display x >= 2048 when secondary screen is present, got screen=\(scr.frame) frame=\(centered)"
                            )
                        }
                        // Exercise real NSWindow setFrame placement without ordering on screen.
                        let win = NSWindow(
                            contentRect: NSRect(x: 120, y: 120, width: 960, height: 680),
                            styleMask: [.titled, .closable, .resizable],
                            backing: .buffered,
                            defer: true
                        )
                        win.setFrame(centered, display: false)
                        try ptkAssert(
                            abs(win.frame.origin.x - centered.origin.x) <= 2.0 &&
                            abs(win.frame.origin.y - centered.origin.y) <= 2.0,
                            "NSWindow.setFrame failed to move window to target centered frame \(centered), got \(win.frame)"
                        )
                    }
                }

                // 2. Verify multi-screen geometry (including secondary x >= 2048) &
                // safariumEnsureTargetScreenIfSecondary relocation invariant.
                let primary = SimulatedScreen(
                    frame: NSRect(x: 0, y: 0, width: s.primaryWidth, height: s.primaryHeight),
                    visibleFrame: NSRect(x: 0, y: 40, width: s.primaryWidth, height: s.primaryHeight - 65),
                    isMain: true
                )
                let secondary = SimulatedScreen(
                    frame: NSRect(x: s.secondaryOriginX, y: 0, width: s.secondaryWidth, height: s.secondaryHeight),
                    visibleFrame: NSRect(x: s.secondaryOriginX, y: 0, width: s.secondaryWidth, height: s.secondaryHeight - 25),
                    isMain: false
                )
                let screens = [primary, secondary]
                let target = selectTargetScreen(screens: screens, launchDisplay: s.launchDisplay)
                try ptkAssert(target != nil, "Target screen must not be nil")

                // Start with an initially clamped primary-display rect and apply safariumEnsureTargetScreenIfSecondary + setFrame.
                var windowFrame = NSRect(x: 120, y: 120, width: 960, height: 680)
                if s.launchDisplay.lowercased() == "secondary", let t = target, !t.frame.intersects(windowFrame) {
                    windowFrame = computeCenteredFrame(
                        size: NSSize(width: s.requestedWidth, height: s.requestedHeight),
                        cascadeIndex: s.cascadeIndex,
                        targetScreen: t
                    )
                } else if s.hostScreenIsNil {
                    windowFrame = computeCenteredFrame(
                        size: NSSize(width: s.requestedWidth, height: s.requestedHeight),
                        cascadeIndex: s.cascadeIndex,
                        targetScreen: target
                    )
                }

                if s.launchDisplay.lowercased() == "secondary" && s.hostScreenIsNil {
                    try ptkAssert(
                        windowFrame.origin.x >= 2048,
                        "Secondary display placement must have origin.x >= 2048, got \(windowFrame)"
                    )
                    try ptkAssert(
                        secondary.frame.intersects(windowFrame) && secondary.visibleFrame.intersects(windowFrame),
                        "Window frame \(windowFrame) must lie within secondary visibleFrame \(secondary.visibleFrame)"
                    )
                }
            },
            prefix: { s in
                // Pre-fix (`32272a0~1`) behavior: when host screen is nil, ignore SAFARIUM_LAUNCH_DISPLAY=secondary,
                // hardcode (120, 120, 960, 680), and omit post-init setFrame / safariumEnsureTargetScreenIfSecondary.
                let secondary = SimulatedScreen(
                    frame: NSRect(x: s.secondaryOriginX, y: 0, width: s.secondaryWidth, height: s.secondaryHeight),
                    visibleFrame: NSRect(x: s.secondaryOriginX, y: 0, width: s.secondaryWidth, height: s.secondaryHeight - 25),
                    isMain: false
                )
                let preFixFrame = NSRect(x: 120, y: 120, width: 960, height: 680)
                if s.launchDisplay.lowercased() == "secondary" && s.hostScreenIsNil {
                    try ptkAssert(
                        preFixFrame.origin.x >= 2048 && secondary.frame.intersects(preFixFrame),
                        "Pre-fix placement defaulted to primary display \(preFixFrame) instead of secondary display \(secondary.frame)"
                    )
                }
            }
        )
    }

    private static func registerP004(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-004",
            propId: "P004",
            title: "CEFHostContainerNSView clipsToBounds & origin: .zero webview frame",
            commit: "32272a0",
            generate: { prng, _ in
                let signX: CGFloat = prng.nextBool() ? 1 : -1
                let signY: CGFloat = prng.nextBool() ? 1 : -1
                let opsCount = prng.nextInt(in: 2...5)
                var ops: [Int] = []
                ops.reserveCapacity(opsCount)
                for _ in 0..<opsCount {
                    ops.append(prng.nextInt(in: 0...2))
                }
                return P004Sample(
                    initialWidth: CGFloat(prng.nextInt(in: 240...1280)),
                    initialHeight: CGFloat(prng.nextInt(in: 180...900)),
                    boundsOriginX: signX * CGFloat(prng.nextInt(in: 6...160)),
                    boundsOriginY: signY * CGFloat(prng.nextInt(in: 6...160)),
                    newOriginX: CGFloat(prng.nextInt(in: 0...320)),
                    newOriginY: CGFloat(prng.nextInt(in: 0...240)),
                    newWidth: CGFloat(prng.nextInt(in: 240...1280)),
                    newHeight: CGFloat(prng.nextInt(in: 180...900)),
                    operations: ops
                )
            },
            shrink: { s in
                var out: [P004Sample] = []
                if s.operations.count > 1 {
                    var c = s
                    c.operations = Array(s.operations.prefix(1))
                    out.append(c)
                }
                if abs(s.boundsOriginX) > 10 || abs(s.boundsOriginY) > 10 {
                    var c = s
                    c.boundsOriginX = s.boundsOriginX >= 0 ? 10 : -10
                    c.boundsOriginY = s.boundsOriginY >= 0 ? 10 : -10
                    out.append(c)
                }
                return out
            },
            head: { s in
                let engine = MockCEFEngineP004()
                let initialRect = NSRect(x: 0, y: 0, width: s.initialWidth, height: s.initialHeight)
                let (handle, childView) = engine.createTab(initialURL: "https://example.com", isPrivate: false, frame: initialRect)
                let host = CEFHostContainerNSView(frame: initialRect)

                try ptkAssert(host.clipsToBounds == true, "CEFHostContainerNSView must set clipsToBounds = true")
                host.attach(handle: handle, engine: engine)
                try ptkAssert(childView.superview === host, "Attached child view must be a subview of CEFHostContainerNSView")

                // Apply non-zero bounds.origin and misaligned child frame, then drive setFrameOrigin / setFrameSize / layout.
                host.bounds = NSRect(
                    origin: NSPoint(x: s.boundsOriginX, y: s.boundsOriginY),
                    size: host.bounds.size
                )
                childView.frame = host.bounds

                for op in s.operations {
                    switch op {
                    case 0:
                        host.setFrameOrigin(NSPoint(x: s.newOriginX, y: s.newOriginY))
                    case 1:
                        host.setFrameSize(NSSize(width: s.newWidth, height: s.newHeight))
                    default:
                        host.layout()
                    }
                    try ptkAssert(host.clipsToBounds == true, "clipsToBounds must remain true after layout/geometry updates")
                    let expected = NSRect(origin: .zero, size: host.bounds.size)
                    try ptkAssert(
                        abs(childView.frame.origin.x - expected.origin.x) <= 0.5 &&
                        abs(childView.frame.origin.y - expected.origin.y) <= 0.5 &&
                        abs(childView.frame.size.width - expected.size.width) <= 0.5 &&
                        abs(childView.frame.size.height - expected.size.height) <= 0.5,
                        "Expected child.frame == \(expected), got \(childView.frame) with host.bounds=\(host.bounds)"
                    )
                }

                // Explicitly test setFrameOrigin sync when bounds.origin is non-zero.
                host.bounds = NSRect(
                    origin: NSPoint(x: s.boundsOriginX, y: s.boundsOriginY),
                    size: host.bounds.size
                )
                childView.frame = host.bounds
                host.setFrameOrigin(NSPoint(x: s.newOriginX + 12, y: s.newOriginY + 8))

                let finalExpected = NSRect(origin: .zero, size: host.bounds.size)
                try ptkAssert(
                    host.clipsToBounds == true && childView.frame == finalExpected,
                    "After setFrameOrigin with non-zero bounds.origin, expected clipsToBounds=true and child.frame=\(finalExpected), got clipsToBounds=\(host.clipsToBounds) frame=\(childView.frame)"
                )
            },
            prefix: { s in
                // Pre-fix (`32272a0~1`): clipsToBounds == false, webView.frame = bounds, no setFrameOrigin sync.
                let initialRect = NSRect(x: 0, y: 0, width: s.initialWidth, height: s.initialHeight)
                let host = PreFixCEFHostContainerNSView(frame: initialRect)
                let childView = NSView(frame: initialRect)
                host.attachMockChild(childView)

                host.bounds = NSRect(
                    origin: NSPoint(x: s.boundsOriginX, y: s.boundsOriginY),
                    size: host.bounds.size
                )
                host.setFrameOrigin(NSPoint(x: s.newOriginX, y: s.newOriginY))
                host.setFrameSize(NSSize(width: s.newWidth, height: s.newHeight))

                let expected = NSRect(origin: .zero, size: host.bounds.size)
                try ptkAssert(
                    host.clipsToBounds == true,
                    "Pre-fix CEFHostContainerNSView had clipsToBounds == false"
                )
                try ptkAssert(
                    childView.frame == expected,
                    "Pre-fix webView.frame = bounds misaligned child.frame \(childView.frame) vs \(expected)"
                )
            }
        )
    }
}
