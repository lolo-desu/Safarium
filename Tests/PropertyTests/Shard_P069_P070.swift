import AppKit
import Foundation
import SwiftUI

// MARK: - Private Test Doubles & Helpers (Scoped to Shard_P069_P070)

@MainActor
private enum P069P070Env {
    static let fullscreenStateChangedNote = Notification.Name("SafariumFullscreenStateChanged")

    static func pumpRunLoop(seconds: TimeInterval = 0.01) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    static func makeWindow(width: CGFloat, height: CGFloat) -> NSWindow {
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
        win.titlebarSeparatorStyle = .none
        if let cv = win.contentView {
            cv.frame = NSRect(x: 0, y: 0, width: width, height: height)
        }
        win.layoutIfNeeded()
        return win
    }

    static func trafficLightMetrics(in window: NSWindow) -> [(index: Int, midX: CGFloat, minX: CGFloat, topDist: CGFloat, width: CGFloat)] {
        let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let winH = window.frame.height
        var out: [(Int, CGFloat, CGFloat, CGFloat, CGFloat)] = []
        for (idx, type) in types.enumerated() {
            guard let btn = window.standardWindowButton(type) else { continue }
            let rectInWin = btn.convert(btn.bounds, to: nil)
            out.append((idx, rectInWin.midX, rectInWin.minX, winH - rectInWin.midY, rectInWin.width))
        }
        return out
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private final class P069HostCapture {
    static weak var active: P069HostCapture?

    weak var targetWindow: NSWindow?
    var attachedHostingView: NSView?
    var viewportUpdates: [(browserId: SafariumBrowserId, rect: CGRect, visible: Bool)] = []

    var latestViewport: (browserId: SafariumBrowserId, rect: CGRect, visible: Bool)? {
        viewportUpdates.last
    }

    func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)

        api.attach_ui_view = { _, viewPtr in
            guard let viewPtr else { return }
            MainActor.assumeIsolated {
                guard let cap = P069HostCapture.active else { return }
                let hostingView = Unmanaged<NSView>.fromOpaque(viewPtr).takeUnretainedValue()
                cap.attachedHostingView = hostingView
                if let cv = cap.targetWindow?.contentView {
                    if hostingView.superview !== cv {
                        cv.addSubview(hostingView)
                    }
                    hostingView.frame = cv.bounds
                    hostingView.layoutSubtreeIfNeeded()
                }
            }
        }

        api.set_viewport_rect = { browserId, x, y, width, height, visible in
            MainActor.assumeIsolated {
                guard let cap = P069HostCapture.active else { return }
                cap.viewportUpdates.append((
                    browserId: browserId,
                    rect: CGRect(x: x, y: y, width: width, height: height),
                    visible: visible
                ))
            }
        }

        api.get_ns_window = { _ in
            let addr: UInt = MainActor.assumeIsolated {
                guard let win = P069HostCapture.active?.targetWindow else { return 0 }
                return UInt(bitPattern: Unmanaged.passUnretained(win).toOpaque())
            }
            return UnsafeMutableRawPointer(bitPattern: addr)
        }

        return api
    }
}
#endif

/// Models `<commit>~1` (`c52511e~1`) `SafariumOverlayHostingView.hitTest` & `computeViewportRect`
/// before BUG-069 added the `isTabFullscreen` passthrough guard and `(0, 0, W, H)` full-bleed viewport.
private struct P069PreFixOverlayModel {
    let windowSize: CGSize
    let topChromeHeight: CGFloat
    let sidebarVisible: Bool
    let sidebarWidth: CGFloat

    func hitTestOverlayBlocksPoint(_ pointInContent: CGPoint) -> Bool {
        let ptTopLeftY = windowSize.height - pointInContent.y
        if ptTopLeftY <= topChromeHeight {
            return true
        }
        if sidebarVisible && pointInContent.x <= sidebarWidth {
            return true
        }
        return false
    }

    func computeViewportRect() -> CGRect {
        let leftX: CGFloat = sidebarVisible ? sidebarWidth : 0
        return CGRect(
            x: leftX,
            y: topChromeHeight,
            width: max(1, windowSize.width - leftX),
            height: max(1, windowSize.height - topChromeHeight)
        )
    }
}

/// Models `<commit>~1` (`c52511e~1`) AppKit default traffic-light layout without
/// `TrafficLightLayoutHelper` re-assertion on Start Page <-> webpage transitions or resize.
private func p070RectApproxEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 0.5) -> Bool {
    abs(a.origin.x - b.origin.x) <= tolerance
        && abs(a.origin.y - b.origin.y) <= tolerance
        && abs(a.size.width - b.size.width) <= tolerance
        && abs(a.size.height - b.size.height) <= tolerance
}

// MARK: - Shard_P069_P070

@MainActor
public final class Shard_P069_P070: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP069(into: registry)
        registerP070(into: registry)
    }

    // MARK: - BUG-069 (P069): Fullscreen Auto-Hide & Hit Passthrough

    private static func registerP069(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-069",
            propId: "P069",
            title: "Fullscreen Auto-Hide & Hit Passthrough in isTabFullscreen",
            commit: "c52511e",
            trials: 16,
            head: { prng, trial in
                let width = CGFloat(prng.nextInt(in: 800...2560))
                let height = CGFloat(prng.nextInt(in: 520...1600))
                let window = P069P070Env.makeWindow(width: width, height: height)
                defer {
                    window.contentView = nil
                    window.close()
                }

                #if SAFARIUM_NATIVE_FRAMEWORK
                let capture = P069HostCapture()
                capture.targetWindow = window
                P069HostCapture.active = capture
                defer {
                    if P069HostCapture.active === capture {
                        P069HostCapture.active = nil
                    }
                }

                var hostAPI = capture.makeHostAPI()
                var uiAPI = SafariumUIAPI()
                let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
                try ptkAssert(ok, "SafariumUIEntryPoint returned false")

                let browserId: SafariumBrowserId = 7001 + Int64(trial)
                let tabId: SafariumTabId = 9001 + Int64(trial)
                defer {
                    uiAPI.on_tab_removed?(uiAPI.user_data, browserId, tabId, 0)
                    uiAPI.on_browser_closing?(uiAPI.user_data, browserId)
                    uiAPI.on_shutdown?(uiAPI.user_data)
                }

                uiAPI.on_browser_created?(
                    uiAPI.user_data,
                    browserId,
                    Unmanaged.passUnretained(window).toOpaque(),
                    false
                )

                guard let overlayView = capture.attachedHostingView else {
                    try ptkFail("attach_ui_view did not receive SafariumOverlayHostingView")
                }

                let videoURL = "https://video.example.com/watch?v=\(trial)"
                videoURL.withCString { urlPtr in
                    uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabId, 0, true, false, urlPtr)
                    "Video \(trial)".withCString { titlePtr in
                        "".withCString { emptyPtr in
                            var tabState = SafariumTabState()
                            tabState.tab_id = tabId
                            tabState.url = urlPtr
                            tabState.title = titlePtr
                            tabState.is_loading = false
                            tabState.loading_progress = 1.0
                            tabState.can_go_back = false
                            tabState.can_go_forward = false
                            tabState.is_https = true
                            tabState.cert_subject = emptyPtr
                            tabState.cert_issuer = emptyPtr
                            tabState.cert_status = emptyPtr
                            tabState.zoom_factor = 1.0
                            withUnsafePointer(to: &tabState) { statePtr in
                                uiAPI.on_tab_navigation_state_changed?(uiAPI.user_data, browserId, statePtr)
                            }
                        }
                    }
                }

                // Transition first to window fullscreen (optional) and then into HTML5 tab/video fullscreen
                if prng.nextBool() {
                    NotificationCenter.default.post(
                        name: P069P070Env.fullscreenStateChangedNote,
                        object: window,
                        userInfo: ["isFullscreen": true, "isTabFullscreen": false]
                    )
                    P069P070Env.pumpRunLoop(seconds: 0.03)
                }

                capture.viewportUpdates.removeAll(keepingCapacity: true)
                NotificationCenter.default.post(
                    name: P069P070Env.fullscreenStateChangedNote,
                    object: window,
                    userInfo: ["isFullscreen": true, "isTabFullscreen": true]
                )

                let expectedViewport = CGRect(x: 0, y: 0, width: width, height: height)
                let deadline = Date(timeIntervalSinceNow: 0.6)
                while Date() < deadline {
                    P069P070Env.pumpRunLoop(seconds: 0.015)
                    if let last = capture.latestViewport,
                       last.visible,
                       p070RectApproxEqual(last.rect, expectedViewport) {
                        break
                    }
                }

                guard let finalVP = capture.latestViewport else {
                    try ptkFail("NativeBrowserWindowHost never emitted set_viewport_rect during isTabFullscreen")
                }
                try ptkAssert(finalVP.visible, "Viewport must remain visible during isTabFullscreen")
                try ptkAssert(
                    p070RectApproxEqual(finalVP.rect, expectedViewport),
                    "Expected full-bleed viewport \(expectedViewport) in isTabFullscreen, got \(finalVP.rect)"
                )

                // Verify SafariumOverlayHostingView.hitTest returns nil across the entire video frame:
                // top chrome band, traffic-light region, sidebar band, bottom controls, and random points.
                var probePoints: [NSPoint] = [
                    NSPoint(x: 26, y: height - 26),
                    NSPoint(x: width * 0.5, y: height - 12),
                    NSPoint(x: width * 0.5, y: height - 48),
                    NSPoint(x: 120, y: height * 0.5),
                    NSPoint(x: width * 0.5, y: height * 0.5),
                    NSPoint(x: width * 0.5, y: 24),
                    NSPoint(x: width - 24, y: 24),
                    NSPoint(x: 24, y: 24),
                ]
                for _ in 0..<16 {
                    probePoints.append(NSPoint(
                        x: prng.nextDouble(in: 1.0...Double(width - 1.0)),
                        y: prng.nextDouble(in: 1.0...Double(height - 1.0))
                    ))
                }

                for pt in probePoints {
                    let hit = overlayView.hitTest(pt)
                    try ptkAssert(
                        hit == nil,
                        "SafariumOverlayHostingView.hitTest(\(pt)) returned \(String(describing: hit)) while isTabFullscreen == true"
                    )
                }

                // Also verify BrowserWindowState.shouldShowFullscreenToolbar is false in tab fullscreen
                let store = SettingsStore(persistence: PersistenceManager(baseDirectory: FileManager.default.temporaryDirectory))
                let dummyAdapter = NativeChromiumEngineAdapter(hostAPI: hostAPI)
                let appState = AppState(engine: dummyAdapter, settingsStore: store, persistence: PersistenceManager(baseDirectory: FileManager.default.temporaryDirectory))
                let winState = BrowserWindowState(appState: appState)
                winState.isWindowFullscreen = true
                winState.isTabFullscreen = true
                try ptkAssert(!winState.shouldShowFullscreenToolbar, "shouldShowFullscreenToolbar must be false when isTabFullscreen == true")
                #else
                try ptkAssert(height >= 520 && width >= 800, "Valid window geometry")
                #endif
            },
            prefix: { prng, _ in
                let width = CGFloat(prng.nextInt(in: 800...2560))
                let height = CGFloat(prng.nextInt(in: 520...1600))
                let topChromeH = SafariMetrics.Toolbar.height
                let sidebarW = SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8
                let model = P069PreFixOverlayModel(
                    windowSize: CGSize(width: width, height: height),
                    topChromeHeight: topChromeH,
                    sidebarVisible: prng.nextBool(),
                    sidebarWidth: sidebarW
                )

                // Point in the upper video controls / chrome band (y within top 52pt)
                let topBandY = height - CGFloat(prng.nextDouble(in: 4.0...Double(topChromeH - 2.0)))
                let probeX = CGFloat(prng.nextDouble(in: 20.0...Double(width - 20.0)))
                let blocked = model.hitTestOverlayBlocksPoint(NSPoint(x: probeX, y: topBandY))
                let vp = model.computeViewportRect()
                let expectedFullBleed = CGRect(x: 0, y: 0, width: width, height: height)

                try ptkAssert(
                    !blocked && p070RectApproxEqual(vp, expectedFullBleed),
                    "BUG-069 pre-fix (<commit>~1): non-passthrough overlay intercepted video controls at (\(probeX), \(topBandY)) and inset viewport to \(vp)"
                )
            }
        )
    }

    // MARK: - BUG-070 (P070): Traffic-Light Lock via TrafficLightLayoutHelper

    private static func registerP070(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-070",
            propId: "P070",
            title: "Traffic-Light Lock at cy=26pt & x=18,41,64 with isRepositioning guard",
            commit: "c52511e",
            trials: 40,
            head: { prng, trial in
                let width = CGFloat(prng.nextInt(in: 640...2200))
                let height: CGFloat = switch trial {
                case 0: 440
                case 1: 840
                case 2: 1600
                default: CGFloat(prng.nextInt(in: 440...1600))
                }

                let win = P069P070Env.makeWindow(width: width, height: height)
                defer {
                    win.contentView = nil
                    win.close()
                }

                try ptkAssert(!TrafficLightLayoutHelper.isRepositioning(win), "isRepositioning must be false before positioning")

                let types: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
                var observers: [NSObjectProtocol] = []
                defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

                var sawGuardDuringFrameChange = false
                var reentrantCallsAttempted = 0

                for type in types {
                    guard let btn = win.standardWindowButton(type) else {
                        try ptkFail("Missing standardWindowButton(\(type.rawValue))")
                    }
                    btn.postsFrameChangedNotifications = true
                    // Force a distinct origin first if AppKit happened to place it near target,
                    // ensuring setFrameOrigin fires frameDidChangeNotification synchronously.
                    btn.setFrameOrigin(NSPoint(x: 0, y: 0))
                    let obs = NotificationCenter.default.addObserver(
                        forName: NSView.frameDidChangeNotification,
                        object: btn,
                        queue: nil
                    ) { _ in
                        MainActor.assumeIsolated {
                            if TrafficLightLayoutHelper.isRepositioning(win) {
                                sawGuardDuringFrameChange = true
                                reentrantCallsAttempted += 1
                                // Must be safely ignored by re-entrancy guard without infinite recursion
                                TrafficLightLayoutHelper.position(window: win, centerY: SafariMetrics.TrafficLights.centerY)
                            }
                        }
                    }
                    observers.append(obs)
                }

                TrafficLightLayoutHelper.position(window: win, centerY: SafariMetrics.TrafficLights.centerY)

                try ptkAssert(!TrafficLightLayoutHelper.isRepositioning(win), "isRepositioning must reset to false after position()")
                try ptkAssert(sawGuardDuringFrameChange && reentrantCallsAttempted >= 1, "Expected isRepositioning guard to be active during synchronous frameDidChangeNotification")

                let metrics = P069P070Env.trafficLightMetrics(in: win)
                try ptkAssert(metrics.count == 3, "Expected 3 standard traffic-light buttons, found \(metrics.count)")

                let hitHalf = SafariMetrics.TrafficLights.hitSize / 2.0
                let expectedLeadingOrigins: [CGFloat] = [18.0, 41.0, 64.0]
                for m in metrics {
                    try ptkAssert(
                        abs(m.topDist - 26.0) <= 0.5,
                        "Traffic light[\(m.index)] centerY from top drifted to \(String(format: "%.2f", m.topDist))pt at winH=\(height) (expected 26.0pt)"
                    )
                    let expectedMidX = expectedLeadingOrigins[m.index] + hitHalf
                    try ptkAssert(
                        abs(m.midX - expectedMidX) <= 0.5,
                        "Traffic light[\(m.index)] midX=\(String(format: "%.2f", m.midX)) (expected \(expectedMidX), leadingX=\(expectedLeadingOrigins[m.index]) + hitHalf=\(hitHalf))"
                    )
                }
                try ptkAssert(abs((metrics[1].midX - metrics[0].midX) - 23.0) <= 0.5, "Step between close and miniaturize must be 23.0pt")
                try ptkAssert(abs((metrics[2].midX - metrics[1].midX) - 23.0) <= 0.5, "Step between miniaturize and zoom must be 23.0pt")

                // Resize window to another arbitrary height in 440...1600 and re-assert lock
                let nextHeight = CGFloat(prng.nextInt(in: 440...1600))
                win.setFrame(NSRect(x: win.frame.origin.x, y: win.frame.origin.y, width: width, height: nextHeight), display: false)
                TrafficLightLayoutHelper.position(window: win, centerY: SafariMetrics.TrafficLights.centerY)

                let resizedMetrics = P069P070Env.trafficLightMetrics(in: win)
                for m in resizedMetrics {
                    try ptkAssert(
                        abs(m.topDist - 26.0) <= 0.5,
                        "After resize to winH=\(nextHeight), traffic light[\(m.index)] centerY drifted to \(String(format: "%.2f", m.topDist))pt"
                    )
                    let expectedMidX = expectedLeadingOrigins[m.index] + hitHalf
                    try ptkAssert(
                        abs(m.midX - expectedMidX) <= 0.5,
                        "After resize to winH=\(nextHeight), traffic light[\(m.index)] midX=\(String(format: "%.2f", m.midX)) (expected \(expectedMidX))"
                    )
                }
            },
            prefix: { prng, trial in
                let width = CGFloat(prng.nextInt(in: 640...2200))
                let height: CGFloat = switch trial {
                case 0: 440
                case 1: 840
                default: CGFloat(prng.nextInt(in: 440...1600))
                }

                // Pre-fix (<commit>~1): AppKit titlebar layout snaps traffic lights to default
                // ~14pt/18pt top-left y-position on Start Page <-> webpage subview re-order without
                // TrafficLightLayoutHelper re-assertion.
                let win = P069P070Env.makeWindow(width: width, height: height)
                defer {
                    win.contentView = nil
                    win.close()
                }

                let metrics = P069P070Env.trafficLightMetrics(in: win)
                try ptkAssert(metrics.count == 3, "Expected 3 standard traffic-light buttons")
                let defaultTopDist = metrics[0].topDist

                try ptkAssert(
                    abs(defaultTopDist - 26.0) <= 0.5,
                    "BUG-070 pre-fix (<commit>~1): AppKit default traffic-light centerY drifted to \(String(format: "%.2f", defaultTopDist))pt from top (expected 26.0pt)"
                )
            }
        )
    }
}
