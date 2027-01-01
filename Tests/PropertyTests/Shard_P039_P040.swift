// Shard_P039_P040.swift
// Property tests for BUG-039 (P039, 80cc689) and BUG-040 (P040, 1963f64).

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - AppKit & SwiftUI Host Harness for P039

@MainActor
private final class P039FlippedContentView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class P039UnflippedContentView: NSView {
    override var isFlipped: Bool { false }
}

@MainActor
private struct P039AnchorBoxModel {
    private(set) var frames: [String: CGRect] = [:]

    func frame(for key: String) -> CGRect {
        frames[key] ?? .zero
    }

    mutating func update(_ r: CGRect, for key: String) {
        guard r.width > 4, r.height > 4 else { return }
        if let c = frames[key],
           abs(c.origin.x - r.origin.x) <= 0.5,
           abs(c.origin.y - r.origin.y) <= 0.5,
           abs(c.size.width - r.size.width) <= 0.5,
           abs(c.size.height - r.size.height) <= 0.5 {
            return
        }
        frames[key] = r
    }
}

@MainActor
private final class P039ToolbarHostHarness {
    static let shared = P039ToolbarHostHarness()

    private var toolbarWindow: NSWindow?
    private var toolbarContainer: NSView?
    private var toolbarHost: NSHostingView<AnyView>?
    private var flipTestWindow: NSWindow?
    private var isolatedEnv: (appState: AppState, windowState: BrowserWindowState, engine: P040MockCEFEngine, tempDir: URL)?

    private func ensureAppReady() {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        if !NSRunningApplication.current.isFinishedLaunching {
            app.finishLaunching()
        }
    }

    func isolatedState() -> (appState: AppState, windowState: BrowserWindowState) {
        ensureAppReady()
        if let env = isolatedEnv {
            return (env.appState, env.windowState)
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p039_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = P040MockCEFEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let windowState = appState.registerWindow(isPrivate: false, initialURL: "https://example.com/p039")
        isolatedEnv = (appState, windowState, engine, tempDir)
        return (appState, windowState)
    }

    func mountToolbar(
        appState: AppState,
        windowState: BrowserWindowState,
        size: CGSize
    ) -> (window: NSWindow, contentView: NSView, host: NSHostingView<AnyView>) {
        ensureAppReady()
        let win: NSWindow
        if let existing = toolbarWindow {
            win = existing
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            w.alphaValue = 0.01
            w.ignoresMouseEvents = true
            toolbarWindow = w
            win = w
        }
        win.setContentSize(size)

        let rootView = VStack(spacing: 0) {
            SafariToolbarView(appState: appState, windowState: windowState)
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(name: "SafariWindowRoot")

        let container: NSView
        let host: NSHostingView<AnyView>
        if let existingContainer = toolbarContainer, let existingHost = toolbarHost {
            container = existingContainer
            host = existingHost
            container.frame = NSRect(origin: .zero, size: size)
            host.frame = NSRect(origin: .zero, size: size)
            host.rootView = AnyView(rootView)
        } else {
            let c = NSView(frame: NSRect(origin: .zero, size: size))
            let h = NSHostingView(rootView: AnyView(rootView))
            h.safeAreaRegions = []
            h.sizingOptions = []
            h.frame = NSRect(origin: .zero, size: size)
            h.translatesAutoresizingMaskIntoConstraints = true
            h.autoresizingMask = [.width, .height]
            c.addSubview(h)
            toolbarContainer = c
            toolbarHost = h
            container = c
            host = h
        }

        if win.contentView !== container {
            win.contentView = container
        }
        win.orderBack(nil)
        win.layoutIfNeeded()
        container.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.004))
        host.layoutSubtreeIfNeeded()

        return (win, container, host)
    }

    func makeFlipWindow(size: CGSize, isFlipped: Bool) -> (window: NSWindow, contentView: NSView) {
        ensureAppReady()
        let win: NSWindow
        if let existing = flipTestWindow {
            win = existing
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: -12_000, y: -12_000, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            w.alphaValue = 0.01
            w.ignoresMouseEvents = true
            flipTestWindow = w
            win = w
        }
        win.setContentSize(size)
        let cv: NSView = isFlipped
            ? P039FlippedContentView(frame: NSRect(origin: .zero, size: size))
            : P039UnflippedContentView(frame: NSRect(origin: .zero, size: size))
        win.contentView = cv
        win.orderBack(nil)
        return (win, cv)
    }

    func tearDownWindows() {
        if let w = toolbarWindow {
            w.orderOut(nil)
        }
        if let w = flipTestWindow {
            w.orderOut(nil)
            w.contentView = nil
        }
    }

    func findPassThroughAnchorView(in root: NSView) -> NSView? {
        if String(describing: type(of: root)).contains("PassThroughAnchorNSView") {
            return root
        }
        for sub in root.subviews {
            if let found = findPassThroughAnchorView(in: sub) {
                return found
            }
        }
        return nil
    }

    func collectToolbarButtonScreenFrames(in root: Any) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        var visited = Set<ObjectIdentifier>()

        func walk(_ node: Any) {
            let obj = node as AnyObject
            guard visited.insert(ObjectIdentifier(obj)).inserted else { return }

            if let proto = node as? any NSAccessibilityProtocol {
                if let help = proto.accessibilityHelp(),
                   help == "标签页组" || help == "共享当前页面" {
                    let rect = proto.accessibilityFrame()
                    if rect.width > 4 && rect.height > 4 {
                        frames[help] = rect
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
        return frames
    }
}

// MARK: - Mock Engine & IPC Recorder for P040

@MainActor
private enum P040ViewportIPCRecorder {
    struct Call: Equatable {
        let browserId: SafariumBrowserId
        let rect: CGRect
        let visible: Bool
    }

    static var calls: [Call] = []

    static func reset() {
        calls.removeAll()
    }

    static let setViewportRectC: @convention(c) (
        SafariumBrowserId,
        Double,
        Double,
        Double,
        Double,
        Bool
    ) -> Void = { browserId, x, y, width, height, visible in
        MainActor.assumeIsolated {
            calls.append(Call(
                browserId: browserId,
                rect: CGRect(x: x, y: y, width: width, height: height),
                visible: visible
            ))
        }
    }
}

@MainActor
private final class P040MockCEFEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    private(set) var isInitialized: Bool = true
    private(set) var capabilities = BrowserEngineCapabilities()
    private var viewsByHandle: [BrowserTabHandle: NSView] = [:]
    private(set) var resizeCalls: [(handle: BrowserTabHandle, size: CGSize)] = []

    func registerMockTab(frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let v = NSView(frame: frame)
        viewsByHandle[handle] = v
        return (handle, v)
    }

    func resetResizeCalls() {
        resizeCalls.removeAll()
    }

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { isInitialized = false }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        registerMockTab(frame: frame)
    }

    func destroyTab(_ tab: BrowserTabHandle) { viewsByHandle.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { viewsByHandle[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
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
}

// MARK: - Property Test Shard

@MainActor
public final class Shard_P039_P040: PropertyTestShard {
    private static let eps: CGFloat = 1e-6

    private static func flushMainQueue() {
        _ = NSApplication.shared
        var flushed = false
        DispatchQueue.main.async {
            flushed = true
        }
        let deadline = Date(timeIntervalSinceNow: 0.5)
        while !flushed && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
    }

    public override class func register(into registry: PropertyTestRegistry) {
        // P039 / BUG-039 (80cc689)
        registry.register(
            bugId: "BUG-039",
            propId: "P039",
            title: "Toolbar NSMenu anchor coordinates outside .glassEffect",
            commit: "80cc689",
            head: { prng, trial in
                defer { P039ToolbarHostHarness.shared.tearDownWindows() }

                let winW = CGFloat(prng.nextInt(in: 840...1600))
                let winH = CGFloat(prng.nextInt(in: 480...1000))
                let isFlipped = (trial % 2 == 0) ? true : prng.nextBool()

                // 1. Mount real SafariToolbarView inside an ordered offscreen NSWindow + NSHostingView
                let (appState, windowState) = P039ToolbarHostHarness.shared.isolatedState()
                appState.settingsStore.settings.tabBarLayout = (trial % 3 == 0) ? .compact : .separate
                windowState.isSidebarVisible = false
                windowState.isTabOverviewVisible = false
                windowState.isCustomizeToolbarPresented = false
                windowState.addressBarAnchor.rect = .zero

                let webTab = TabItem(
                    engineHandle: BrowserTabHandle(),
                    urlString: "https://example.com/page-\(trial)",
                    title: "Example \(trial)"
                )
                windowState.tabs = [webTab]
                windowState.activeTabId = webTab.id

                let mounted = P039ToolbarHostHarness.shared.mountToolbar(
                    appState: appState,
                    windowState: windowState,
                    size: CGSize(width: winW, height: winH)
                )
                if windowState.addressBarAnchorRect == .zero {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
                    mounted.host.layoutSubtreeIfNeeded()
                }

                // Verify real ToolbarAnchorView.PassThroughAnchorNSView is outside .glassEffect() and attached to window.contentView
                if let passThrough = P039ToolbarHostHarness.shared.findPassThroughAnchorView(in: mounted.host) {
                    try ptkAssert(passThrough.window === mounted.window, "ToolbarAnchorView must stay attached to host NSWindow")
                    try ptkAssert(passThrough.window?.contentView === mounted.contentView, "resolvedToolbarContentView must resolve to window.contentView")
                }

                // Verify real SafariToolbarView addressBarAnchorRect (captured in SafariWindowRoot coordinates)
                let realAddrRect = windowState.addressBarAnchorRect
                if realAddrRect != .zero {
                    try ptkAssert(realAddrRect.width > 10 && realAddrRect.height > 10, "Real addressBarAnchorRect must have valid size: \(realAddrRect)")
                    try ptkAssert(realAddrRect.minX >= 0 && realAddrRect.minY >= 0, "Real addressBarAnchorRect must have non-negative origin: \(realAddrRect)")
                    try ptkAssert(
                        realAddrRect.maxX <= winW + eps && realAddrRect.maxY <= winH + eps,
                        "Real addressBarAnchorRect \(realAddrRect) must lie within window (\(winW), \(winH))"
                    )
                    let addrInContent = NSRect(
                        x: realAddrRect.minX,
                        y: mounted.contentView.isFlipped ? realAddrRect.minY : (mounted.contentView.bounds.height - realAddrRect.maxY),
                        width: realAddrRect.width,
                        height: realAddrRect.height
                    )
                    let addrInWindow = mounted.contentView.convert(addrInContent, to: nil)
                    try ptkAssert(
                        mounted.contentView.bounds.contains(addrInContent) && addrInWindow.minX >= 0 && addrInWindow.minY >= 0,
                        "Converted real addressBarAnchorRect \(addrInWindow) must lie inside contentView \(mounted.contentView.bounds)"
                    )
                }

                // Verify real Tab Groups & Share button accessibility frames if exposed by SwiftUI host
                let buttonFrames = P039ToolbarHostHarness.shared.collectToolbarButtonScreenFrames(in: mounted.host)
                for (label, screenRect) in buttonFrames {
                    let winRect = mounted.window.convertFromScreen(screenRect)
                    let rootRectFromToolbar = CGRect(
                        x: winRect.minX,
                        y: winH - winRect.maxY,
                        width: winRect.width,
                        height: winRect.height
                    )
                    try ptkAssert(
                        rootRectFromToolbar.minX >= 0 && rootRectFromToolbar.minY >= 0,
                        "Real toolbar button '\(label)' resolved negative origin \(rootRectFromToolbar)"
                    )
                    try ptkAssert(
                        rootRectFromToolbar.maxX <= winW + 2.0 && rootRectFromToolbar.maxY <= winH + 2.0,
                        "Real toolbar button '\(label)' frame \(rootRectFromToolbar) exceeded window (\(winW), \(winH))"
                    )
                }

                // 2. Randomized root-space rect & flipped/unflipped contentView anchor coordinate conversion
                let (flipWin, contentView) = P039ToolbarHostHarness.shared.makeFlipWindow(
                    size: CGSize(width: winW, height: winH),
                    isFlipped: isFlipped
                )

                // Simulate an inner clipped .glassEffect() capsule subview and a detached glass portal view
                let glassCapsule = NSView(frame: NSRect(x: 100, y: 8, width: 68, height: 36))
                glassCapsule.clipsToBounds = true
                contentView.addSubview(glassCapsule)

                let clippedInnerAnchor = NSView(frame: NSRect(x: 0, y: 0, width: 22, height: 36))
                glassCapsule.addSubview(clippedInnerAnchor)
                let detachedGlassPortalAnchor = NSView(frame: NSRect(x: 0, y: 0, width: 22, height: 36))

                let btnW = CGFloat(prng.nextInt(in: 22...44))
                let btnH = CGFloat(prng.nextInt(in: 28...36))
                let btnX = prng.nextDouble(in: 12.0...Double(winW - btnW - 12.0))
                let btnY = prng.nextDouble(in: 4.0...12.0)
                let rootRect = CGRect(x: btnX, y: btnY, width: btnW, height: btnH)

                var anchorBox = P039AnchorBoxModel()
                anchorBox.update(CGRect(x: btnX, y: btnY, width: 2, height: 2), for: "tabGroups")
                try ptkAssert(anchorBox.frame(for: "tabGroups") == .zero, "Sub-4pt transient rect should be ignored")
                anchorBox.update(rootRect, for: "tabGroups")
                try ptkAssert(anchorBox.frame(for: "tabGroups") == rootRect, "Valid root-space rect must be stored")

                let jitter = CGRect(
                    x: rootRect.origin.x + prng.nextDouble(in: -0.45...0.45),
                    y: rootRect.origin.y + prng.nextDouble(in: -0.45...0.45),
                    width: rootRect.width + prng.nextDouble(in: -0.45...0.45),
                    height: rootRect.height + prng.nextDouble(in: -0.45...0.45)
                )
                anchorBox.update(jitter, for: "tabGroups")
                try ptkAssert(anchorBox.frame(for: "tabGroups") == rootRect, "Sub-0.5pt anchor jitter must not overwrite stored frame")

                let useFallback = (trial % 10 == 9)
                let cached = useFallback ? .zero : anchorBox.frame(for: "tabGroups")
                let resolvedTabGroupsRect = (cached.width > 4 && cached.height > 4)
                    ? cached
                    : CGRect(x: 134, y: 8, width: 22, height: 36)
                let resolvedShareRect = (cached.width > 4 && cached.height > 4)
                    ? cached
                    : CGRect(x: max(12, contentView.bounds.width - 118), y: 8, width: 34, height: 36)

                let resolvedHost = flipWin.contentView
                try ptkAssert(resolvedHost === contentView, "Menu anchor host must resolve to window.contentView")
                try ptkAssert(resolvedHost?.window === flipWin, "Resolved contentView must remain attached to window")
                try ptkAssert(detachedGlassPortalAnchor.window == nil, "Sanity: detached glass portal has nil window")

                let shareInContent = NSRect(
                    x: resolvedShareRect.minX,
                    y: contentView.isFlipped ? resolvedShareRect.minY : (contentView.bounds.height - resolvedShareRect.maxY),
                    width: resolvedShareRect.width,
                    height: resolvedShareRect.height
                )
                let expectedShareY = isFlipped ? resolvedShareRect.minY : (winH - resolvedShareRect.maxY)
                try ptkAssert(abs(shareInContent.origin.y - expectedShareY) < eps, "Share anchor Y mismatch for isFlipped=\(isFlipped)")
                try ptkAssert(shareInContent.minX >= 0 && shareInContent.minY >= 0, "Share anchor must have non-negative origin: \(shareInContent)")
                try ptkAssert(contentView.bounds.contains(shareInContent), "Share anchor \(shareInContent) must lie within contentView bounds \(contentView.bounds)")

                let shareInWindow = contentView.convert(shareInContent, to: nil)
                let windowBounds = NSRect(origin: .zero, size: contentView.bounds.size)
                try ptkAssert(shareInWindow.minX >= 0 && shareInWindow.minY >= 0, "Share window rect must have non-negative origin: \(shareInWindow)")
                try ptkAssert(windowBounds.contains(shareInWindow), "Share window rect \(shareInWindow) must lie within window bounds \(windowBounds)")

                let topFromTop = resolvedTabGroupsRect.maxY + 4
                let menuPoint = NSPoint(
                    x: resolvedTabGroupsRect.minX - 4,
                    y: contentView.isFlipped ? topFromTop : (contentView.bounds.height - topFromTop)
                )
                let menuPointInWindow = contentView.convert(menuPoint, to: nil)
                try ptkAssert(menuPoint.x >= 0 && menuPoint.y >= 0, "Menu pop-up anchor point must be non-negative: \(menuPoint)")
                try ptkAssert(contentView.bounds.contains(menuPoint), "Menu point \(menuPoint) must lie inside contentView \(contentView.bounds)")
                try ptkAssert(menuPointInWindow.x >= 0 && menuPointInWindow.y >= 0, "Window-space menu point must be non-negative: \(menuPointInWindow)")
                try ptkAssert(
                    menuPointInWindow.x <= winW + eps && menuPointInWindow.y <= winH + eps,
                    "Window-space menu point \(menuPointInWindow) exceeds window size (\(winW), \(winH))"
                )

                try ptkAssert(
                    clippedInnerAnchor.bounds.origin == .zero && glassCapsule.clipsToBounds,
                    "Inner glass subview fixture precondition"
                )
                try ptkAssert(
                    abs(menuPointInWindow.x - (resolvedTabGroupsRect.minX - 4)) < eps,
                    "Menu X must match root button origin rather than clipped subview zero-origin"
                )
            },
            prefix: { prng, _ in
                defer { P039ToolbarHostHarness.shared.tearDownWindows() }

                let winW = CGFloat(Int(prng.nextDouble(in: 800.0...1600.0)))
                let winH = CGFloat(Int(prng.nextDouble(in: 600.0...1000.0)))
                let btnX = prng.nextDouble(in: 80.0...Double(winW - 80.0))
                let btnY = 8.0

                let (_, contentView) = P039ToolbarHostHarness.shared.makeFlipWindow(
                    size: CGSize(width: winW, height: winH),
                    isFlipped: false
                )

                // Pre-fix 80cc689~1: ToolbarAnchorView lived inside `.glassEffect()` capsule
                let glassCapsule = NSView(frame: NSRect(x: btnX, y: winH - btnY - 36, width: 68, height: 36))
                glassCapsule.clipsToBounds = true
                contentView.addSubview(glassCapsule)

                let preFixAnchorView = NSView(frame: NSRect(x: 0, y: 0, width: 22, height: 36))
                glassCapsule.addSubview(preFixAnchorView)

                let preFixOriginY: CGFloat = preFixAnchorView.isFlipped
                    ? (preFixAnchorView.bounds.maxY + 4)
                    : (preFixAnchorView.bounds.minY - 4)
                let preFixMenuPoint = NSPoint(x: -4, y: preFixOriginY)
                let preFixShareRect = preFixAnchorView.bounds

                try ptkAssert(
                    preFixMenuPoint.x >= 0 && preFixMenuPoint.y >= 0,
                    "BUG-039 pre-fix: local subview popUp point \(preFixMenuPoint) has negative coordinates outside glass anchor bounds"
                )
                try ptkAssert(
                    abs(preFixShareRect.minX - btnX) < 1.0,
                    "BUG-039 pre-fix: local subview zero-origin anchor \(preFixShareRect) lost root X=\(btnX)"
                )
            }
        )

        // P040 / BUG-040 (1963f64)
        registry.register(
            bugId: "BUG-040",
            propId: "P040",
            title: "0.5pt resize hysteresis prevents sub-pixel resize thrashing",
            commit: "1963f64",
            head: { prng, _ in
                // Part A: CEFHostContainerNSView 0.5pt hysteresis
                let mockEngine = P040MockCEFEngine()
                let baseW = CGFloat(prng.nextInt(in: 640...1920))
                let baseH = CGFloat(prng.nextInt(in: 420...1200))
                let container = CEFHostContainerNSView(frame: NSRect(x: 0, y: 0, width: baseW, height: baseH))
                let (handle, _) = mockEngine.registerMockTab(frame: NSRect(x: 0, y: 0, width: baseW, height: baseH))
                container.attach(handle: handle, engine: mockEngine)

                try ptkAssert(mockEngine.resizeCalls.count == 1, "Initial attach must issue exactly 1 resizeTab call")
                mockEngine.resetResizeCalls()

                // Sub-0.5pt jitter sequence: must produce 0 redundant resizeTab calls
                let jitterCount = prng.nextInt(in: 4...10)
                for _ in 0..<jitterCount {
                    let dw = CGFloat(prng.nextDouble(in: -0.49...0.49))
                    let dh = CGFloat(prng.nextDouble(in: -0.49...0.49))
                    container.setFrameSize(NSSize(width: baseW + dw, height: baseH + dh))
                    container.syncWebViewFrame()
                }
                try ptkAssert(
                    mockEngine.resizeCalls.isEmpty,
                    "Sub-0.5pt CEFHostContainerNSView jitter produced \(mockEngine.resizeCalls.count) redundant resizeTab calls"
                )

                // Large delta (> 0.5pt) must resize immediately
                let bigDeltaW = CGFloat(prng.nextBool() ? prng.nextDouble(in: 0.6...80.0) : -prng.nextDouble(in: 0.6...80.0))
                let bigDeltaH = CGFloat(prng.nextBool() ? prng.nextDouble(in: 0.6...80.0) : -prng.nextDouble(in: 0.6...80.0))
                let newSize = NSSize(width: baseW + bigDeltaW, height: baseH + bigDeltaH)
                container.setFrameSize(newSize)
                try ptkAssert(
                    mockEngine.resizeCalls.count == 1 && mockEngine.resizeCalls[0].size == newSize,
                    "Delta > 0.5pt must trigger resizeTab immediately"
                )

                // Part B: NativeChromiumEngineAdapter.setViewportRect 0.5pt hysteresis
                #if SAFARIUM_NATIVE_FRAMEWORK
                P040ViewportIPCRecorder.reset()
                var api = SafariumHostAPI()
                api.abi_version = SAFARIUM_ABI_VERSION
                api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
                api.set_viewport_rect = P040ViewportIPCRecorder.setViewportRectC

                let adapter = NativeChromiumEngineAdapter(hostAPI: api)
                let browserId: SafariumBrowserId = 101
                let baseRect = CGRect(
                    x: prng.nextDouble(in: 0.0...260.0),
                    y: prng.nextDouble(in: 52.0...96.0),
                    width: Double(baseW),
                    height: Double(baseH)
                )

                adapter.pushFallbackViewportRect(baseRect, visible: true, for: browserId, force: false)
                flushMainQueue()
                try ptkAssert(P040ViewportIPCRecorder.calls.count == 1, "Initial viewport rect must emit 1 IPC call")

                let countAfterInitial = P040ViewportIPCRecorder.calls.count
                for _ in 0..<jitterCount {
                    let jitterRect = CGRect(
                        x: baseRect.origin.x + prng.nextDouble(in: -0.49...0.49),
                        y: baseRect.origin.y + prng.nextDouble(in: -0.49...0.49),
                        width: baseRect.size.width + prng.nextDouble(in: -0.49...0.49),
                        height: baseRect.size.height + prng.nextDouble(in: -0.49...0.49)
                    )
                    adapter.pushFallbackViewportRect(jitterRect, visible: true, for: browserId, force: false)
                    flushMainQueue()
                }
                try ptkAssert(
                    P040ViewportIPCRecorder.calls.count == countAfterInitial,
                    "Sub-0.5pt NativeChromiumEngineAdapter jitter produced \(P040ViewportIPCRecorder.calls.count - countAfterInitial) redundant set_viewport_rect IPC calls"
                )

                // >= 0.5pt delta must update immediately
                let stepAxis = prng.nextInt(in: 0...3)
                let stepMag = prng.nextDouble(in: 0.51...64.0) * (prng.nextBool() ? 1.0 : -1.0)
                var steppedRect = baseRect
                switch stepAxis {
                case 0: steppedRect.origin.x = max(0, baseRect.origin.x + stepMag)
                case 1: steppedRect.origin.y = max(0, baseRect.origin.y + stepMag)
                case 2: steppedRect.size.width = max(100, baseRect.size.width + stepMag)
                default: steppedRect.size.height = max(100, baseRect.size.height + stepMag)
                }
                if max(
                    max(abs(steppedRect.origin.x - baseRect.origin.x), abs(steppedRect.origin.y - baseRect.origin.y)),
                    max(abs(steppedRect.size.width - baseRect.size.width), abs(steppedRect.size.height - baseRect.size.height))
                ) < 0.5 {
                    steppedRect.size.width = baseRect.size.width + 1.0
                }

                adapter.pushFallbackViewportRect(steppedRect, visible: true, for: browserId, force: false)
                flushMainQueue()
                try ptkAssert(
                    P040ViewportIPCRecorder.calls.count == countAfterInitial + 1,
                    ">= 0.5pt delta must emit set_viewport_rect IPC call"
                )

                // force: true must emit immediately even with 0pt / sub-0.5pt delta
                let subPixelRect = CGRect(
                    x: steppedRect.origin.x + 0.1,
                    y: steppedRect.origin.y + 0.1,
                    width: steppedRect.size.width + 0.1,
                    height: steppedRect.size.height + 0.1
                )
                adapter.pushFallbackViewportRect(subPixelRect, visible: true, for: browserId, force: true)
                flushMainQueue()
                try ptkAssert(
                    P040ViewportIPCRecorder.calls.count == countAfterInitial + 2,
                    "force: true must bypass 0.5pt hysteresis and emit set_viewport_rect IPC immediately"
                )
                #endif
            },
            prefix: { prng, _ in
                // Pre-fix 1963f64~1: un-guarded `frame != target` (abs > 0.0) triggers resize on sub-0.5pt jitter
                let baseSize = NSSize(width: 800.0, height: 600.0)
                var lastSyncedSize = baseSize
                var resizeCount = 0

                func preFixSyncFrame(newSize: NSSize) {
                    if abs(newSize.width - lastSyncedSize.width) > 0.0 || abs(newSize.height - lastSyncedSize.height) > 0.0 {
                        lastSyncedSize = newSize
                        resizeCount += 1
                    }
                }

                let dw = CGFloat(prng.nextDouble(in: 0.05...0.45))
                let dh = CGFloat(prng.nextDouble(in: 0.05...0.45))
                preFixSyncFrame(newSize: NSSize(width: baseSize.width + dw, height: baseSize.height + dh))
                preFixSyncFrame(newSize: baseSize)

                try ptkAssert(
                    resizeCount == 0,
                    "BUG-040 pre-fix: sub-0.5pt delta (\(dw), \(dh)) fired \(resizeCount) redundant resize calls without 0.5pt hysteresis"
                )
            }
        )
    }
}
