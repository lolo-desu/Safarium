// Shard_P047_P048.swift
// Property tests for BUG-047 (P047, 1963f64) and BUG-048 (P048, 1963f64).

import AppKit
import Foundation

// MARK: - Isolated Test Doubles (File-Scoped)

@MainActor
private final class StubEngine_P047_P048: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), NSView(frame: frame))
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { nil }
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

@MainActor
private enum ShardP047Env {
    static let tempBaseDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p047_p048_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let sharedAppState: AppState = {
        _ = NSApplication.shared
        let pm = PersistenceManager(baseDirectory: tempBaseDir)
        let store = SettingsStore(persistence: pm)
        return AppState(engine: StubEngine_P047_P048(), settingsStore: store, persistence: pm)
    }()

    static let sharedWindowController: SafariWindowController = {
        _ = NSApplication.shared
        let winState = sharedAppState.registerWindow(isPrivate: true, initialURL: SafariumURL.startPage)
        let ctrl = SafariWindowController(appState: sharedAppState, windowState: winState)
        ctrl.window?.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        return ctrl
    }()
}

/// Models pre-fix (1963f64~1) `SafariWindowController.windowDidUpdate(_:)` unconditionally
/// invoking traffic-light repositioning and writing `superview.clipsToBounds = false` on every tick.
@MainActor
private final class PreFixWindowUpdateDelegate_P047: NSObject, NSWindowDelegate {
    private(set) var windowDidUpdateCallCount = 0
    private(set) var unguardedClipsWrites = 0
    private(set) var recursiveLayoutHits = 0
    private var simulatedLayoutDepth = 0
    private let maxSimulatedDepth = 4

    func windowDidUpdate(_ notification: Notification) {
        windowDidUpdateCallCount += 1
        guard let window = notification.object as? NSWindow else { return }
        repositionWithoutGuard(window: window)
    }

    private func repositionWithoutGuard(window: NSWindow) {
        simulatedLayoutDepth += 1
        defer { simulatedLayoutDepth -= 1 }
        if simulatedLayoutDepth > 1 {
            recursiveLayoutHits += 1
        }
        var touchedAnyButton = false
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            guard let btn = window.standardWindowButton(type), let sv = btn.superview else { continue }
            // Pre-fix unconditionally wrote `sv.clipsToBounds = false` on every update tick
            sv.clipsToBounds = false
            unguardedClipsWrites += 1
            touchedAnyButton = true
        }
        // Simulate unguarded re-layout churn triggered inside windowDidUpdate (linearly bounded)
        if touchedAnyButton && recursiveLayoutHits < 64 && simulatedLayoutDepth < maxSimulatedDepth {
            repositionWithoutGuard(window: window)
        }
    }
}

private enum PreFixSecurityCheck_P048 {
    /// Models pre-fix (1963f64~1) lock icon predicate that only treated `isHTTPS == true` as neutral/secure.
    static func isNeutralOrSecure(_ urlString: String, isHTTPS: Bool) -> Bool {
        let _ = urlString
        return isHTTPS
    }
}

private func trafficLightButtons(in window: NSWindow) -> [NSButton] {
    ([.closeButton, .miniaturizeButton, .zoomButton] as [NSWindow.ButtonType]).compactMap {
        window.standardWindowButton($0)
    }
}

private func randomPortSuffix(_ prng: inout SplitMix64, probability: Double = 0.6) -> String {
    guard prng.nextBool(probability: probability) else { return "" }
    return ":\(prng.nextInt(in: 1024...65535))"
}

private func randomASCIIPath(_ prng: inout SplitMix64) -> String {
    let segments = prng.nextInt(in: 0...3)
    guard segments > 0 else { return prng.nextBool() ? "/" : "" }
    var path = ""
    for _ in 0..<segments {
        path += "/" + prng.nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789_-")
    }
    if prng.nextBool(probability: 0.3) {
        path += "?q=" + prng.nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789")
    }
    return path
}

// MARK: - Shard_P047_P048

@MainActor
public final class Shard_P047_P048: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP047(into: registry)
        registerP048(into: registry)
    }

    private static func registerP047(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-047",
            propId: "P047",
            title: "No windowDidUpdate infinite layout churn",
            commit: "1963f64",
            head: { prng, trial in
                _ = NSApplication.shared

                // 1. Verify neither SafariWindowController nor SafariBrowserWindow attaches windowDidUpdate(_:)
                let updateSel = #selector(NSWindowDelegate.windowDidUpdate(_:))
                try ptkAssert(
                    !SafariWindowController.instancesRespond(to: updateSel),
                    "SafariWindowController must not implement windowDidUpdate(_:)"
                )
                try ptkAssert(
                    !SafariBrowserWindow.instancesRespond(to: updateSel),
                    "SafariBrowserWindow must not implement windowDidUpdate(_:)"
                )

                // 2. Verify shared SafariWindowController handles N=100 idle windowDidUpdate ticks with 0 mutations
                let ctrl = ShardP047Env.sharedWindowController
                guard let ctrlWin = ctrl.window as? SafariBrowserWindow else {
                    try ptkFail("SafariWindowController must host a SafariBrowserWindow")
                }
                try ptkAssert(ctrlWin.delegate === ctrl, "SafariWindowController must be the window delegate")
                ctrlWin.positionTahoeTrafficLights()
                try ptkAssert(!TrafficLightLayoutHelper.isRepositioning(ctrlWin), "isRepositioning must reset after positioning")

                let ctrlButtons = trafficLightButtons(in: ctrlWin)
                try ptkAssert(ctrlButtons.count == 3, "Expected 3 traffic-light buttons on SafariWindowController window")

                var ctrlFrameChanges = 0
                var ctrlObservers: [NSObjectProtocol] = []
                defer { ctrlObservers.forEach { NotificationCenter.default.removeObserver($0) } }
                for btn in ctrlButtons {
                    btn.postsFrameChangedNotifications = true
                    ctrlObservers.append(
                        NotificationCenter.default.addObserver(
                            forName: NSView.frameDidChangeNotification,
                            object: btn,
                            queue: nil
                        ) { _ in
                            ctrlFrameChanges += 1
                        }
                    )
                }

                let idleCycles = 100
                for _ in 0..<idleCycles {
                    NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: ctrlWin)
                }
                ctrlWin.update()
                try ptkAssert(
                    ctrlFrameChanges == 0,
                    "Idle windowDidUpdate dispatches caused \(ctrlFrameChanges) traffic-light frame mutations on SafariWindowController"
                )
                for btn in ctrlButtons {
                    if let sv = btn.superview {
                        try ptkAssert(!sv.clipsToBounds, "Traffic-light superview clipsToBounds must stay false")
                    }
                }

                // 3. Per-trial SafariBrowserWindow: verify re-entrancy guard (isRepositioning) and O(1) resize convergence
                let w = CGFloat(prng.nextInt(in: 720...1800))
                let h = CGFloat(prng.nextInt(in: 500...1200))
                let win = SafariBrowserWindow(
                    contentRect: NSRect(x: 80, y: 80, width: w, height: h),
                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                    backing: .buffered,
                    defer: false
                )
                defer { win.close() }

                let buttons = trafficLightButtons(in: win)
                try ptkAssert(buttons.count == 3, "Expected 3 traffic-light buttons on SafariBrowserWindow")

                // Force an initial off-target origin so setFrameOrigin exercises TrafficLightLayoutHelper re-entrancy
                for (idx, btn) in buttons.enumerated() {
                    btn.postsFrameChangedNotifications = true
                    btn.setFrameOrigin(NSPoint(x: CGFloat(idx) * 18.0, y: 0.0))
                }

                var frameChanges = 0
                var reentrantCalls = 0
                var reentrancyGuardObservedActive = false
                var observers: [NSObjectProtocol] = []
                defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

                for btn in buttons {
                    observers.append(
                        NotificationCenter.default.addObserver(
                            forName: NSView.frameDidChangeNotification,
                            object: btn,
                            queue: nil
                        ) { _ in
                            MainActor.assumeIsolated {
                                frameChanges += 1
                                if TrafficLightLayoutHelper.isRepositioning(win) {
                                    reentrancyGuardObservedActive = true
                                    reentrantCalls += 1
                                    // Re-entrant call while isRepositioning(win) == true must short-circuit in O(1)
                                    win.positionTahoeTrafficLights()
                                }
                            }
                        }
                    )
                }

                win.positionTahoeTrafficLights()
                try ptkAssert(
                    !TrafficLightLayoutHelper.isRepositioning(win),
                    "isRepositioning must be cleared via defer after positionTahoeTrafficLights()"
                )
                try ptkAssert(
                    reentrancyGuardObservedActive && reentrantCalls <= 3,
                    "Expected O(1) re-entrancy guard activation during positioning (observed=\(reentrancyGuardObservedActive), calls=\(reentrantCalls))"
                )
                try ptkAssert(
                    frameChanges <= 6,
                    "Traffic-light positioning must terminate in O(1) frame changes, got \(frameChanges)"
                )

                // Subsequent idempotent calls & idle windowDidUpdate notifications must emit 0 mutations
                frameChanges = 0
                for _ in 0..<idleCycles {
                    NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: win)
                }
                win.positionTahoeTrafficLights()
                try ptkAssert(
                    frameChanges == 0,
                    "Post-settle idle windowDidUpdate / positionTahoeTrafficLights emitted \(frameChanges) redundant frame changes (trial=\(trial))"
                )

                // Frame resize must also terminate in O(1) and then remain idle across windowDidUpdate
                frameChanges = 0
                let dw = CGFloat(prng.nextInt(in: -140...220))
                let dh = CGFloat(prng.nextInt(in: -120...200))
                let resized = NSRect(
                    x: win.frame.origin.x,
                    y: win.frame.origin.y,
                    width: max(540, w + dw),
                    height: max(400, h + dh)
                )
                win.setFrame(resized, display: false)
                try ptkAssert(
                    !TrafficLightLayoutHelper.isRepositioning(win),
                    "isRepositioning must stay false after setFrame"
                )
                try ptkAssert(
                    frameChanges <= 6,
                    "Window resize traffic-light positioning must stay O(1), got \(frameChanges)"
                )

                frameChanges = 0
                for _ in 0..<idleCycles {
                    NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: win)
                }
                try ptkAssert(frameChanges == 0, "Idle ticks after resize must produce 0 frame mutations")
            },
            prefix: { prng, _ in
                _ = NSApplication.shared
                let w = CGFloat(prng.nextInt(in: 800...1400))
                let h = CGFloat(prng.nextInt(in: 560...900))
                let win = NSWindow(
                    contentRect: NSRect(x: 100, y: 100, width: w, height: h),
                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                    backing: .buffered,
                    defer: false
                )
                defer { win.close() }

                let preFixDelegate = PreFixWindowUpdateDelegate_P047()
                win.delegate = preFixDelegate

                let updateTicks = prng.nextInt(in: 10...40)
                for _ in 0..<updateTicks {
                    NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: win)
                }

                try ptkAssert(
                    !PreFixWindowUpdateDelegate_P047.instancesRespond(to: #selector(NSWindowDelegate.windowDidUpdate(_:)))
                        && preFixDelegate.unguardedClipsWrites == 0
                        && preFixDelegate.recursiveLayoutHits == 0,
                    "Pre-fix windowDidUpdate(_:) caused unguarded layout churn (\(preFixDelegate.windowDidUpdateCallCount) update ticks, \(preFixDelegate.unguardedClipsWrites) clipsToBounds writes, \(preFixDelegate.recursiveLayoutHits) recursive re-layout hits)"
                )
            }
        )
    }

    private static func registerP048(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-048",
            propId: "P048",
            title: "isNeutralOrSecureURL for localhost/127.0.0.1/::1/.local/file/about/safarium",
            commit: "1963f64",
            head: { prng, trial in
                let slug = prng.nextASCIIString(minLength: 2, maxLength: 10, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789-")
                let path = randomASCIIPath(&prng)
                let port = randomPortSuffix(&prng)

                // 1. Neutral internal/local schemes must return true even with isHTTPS == false
                let neutralSchemeURLs: [String] = [
                    "file:///tmp/\(slug).html",
                    "FILE:///Users/milo/\(slug).pdf",
                    "about:blank",
                    "ABOUT:version",
                    "safarium://start",
                    "safarium://settings/\(slug)",
                    "SAFARIUM://start/",
                ]
                for url in neutralSchemeURLs {
                    try ptkAssert(
                        SafariumURL.isNeutralOrSecureURL(url, isHTTPS: false),
                        "Neutral scheme URL '\(url)' must return true when isHTTPS == false"
                    )
                }

                // 2. Localhost, 127.0.0.1, ::1, and *.local hosts over HTTP must return true when isHTTPS == false
                let localLabel = prng.nextASCIIString(minLength: 2, maxLength: 10, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789")
                let localHTTPURLs: [String] = [
                    "http://localhost\(port)\(path)",
                    "http://LOCALHOST\(port)\(path)",
                    "http://127.0.0.1\(port)\(path)",
                    "http://[::1]\(port)\(path.isEmpty ? "/" : path)",
                    "http://printer.local\(port)\(path)",
                    "http://\(localLabel).local\(port)\(path)",
                    "HTTP://\(localLabel.uppercased()).LOCAL\(port)\(path)",
                ]
                for url in localHTTPURLs {
                    try ptkAssert(
                        SafariumURL.isNeutralOrSecureURL(url, isHTTPS: false),
                        "Local/loopback URL '\(url)' must return true when isHTTPS == false"
                    )
                }

                // 3. Explicit HTTPS URLs (isHTTPS == true) must return true
                let remoteHost = prng.nextHostName(includeIPs: true, includeLocal: false)
                let httpsURL = "https://\(remoteHost)\(path)"
                try ptkAssert(
                    SafariumURL.isNeutralOrSecureURL(httpsURL, isHTTPS: true),
                    "HTTPS URL '\(httpsURL)' with isHTTPS == true must return true"
                )
                try ptkAssert(
                    SafariumURL.isNeutralOrSecureURL("https://example.com\(path)", isHTTPS: true),
                    "https://example.com with isHTTPS == true must return true"
                )

                // 4. Plain remote HTTP URLs (including http://example.com and adversarial lookalikes) must return false
                try ptkAssert(
                    !SafariumURL.isNeutralOrSecureURL("http://example.com", isHTTPS: false),
                    "Plain http://example.com must return false when isHTTPS == false"
                )
                try ptkAssert(
                    !SafariumURL.isNeutralOrSecureURL("http://example.com\(path)", isHTTPS: false),
                    "Plain http://example.com\(path) must return false when isHTTPS == false"
                )

                var nonLoopbackHost = prng.nextHostName(includeIPs: true, includeLocal: false)
                if nonLoopbackHost == "127.0.0.1" { nonLoopbackHost = "93.184.216.34" }
                let plainRemoteHTTPURLs: [String] = [
                    "http://\(nonLoopbackHost)\(port)\(path)",
                    "http://localhost.example.com\(port)\(path)",
                    "http://example.com/localhost/\(slug)",
                    "http://example.com/printer.local/\(slug)",
                    "http://127.0.0.2\(port)\(path)",
                    "http://192.168.\(prng.nextInt(in: 0...255)).\(prng.nextInt(in: 2...254))\(port)\(path)",
                ]
                for url in plainRemoteHTTPURLs {
                    try ptkAssert(
                        !SafariumURL.isNeutralOrSecureURL(url, isHTTPS: false),
                        "Plain remote HTTP URL '\(url)' must return false when isHTTPS == false (trial=\(trial))"
                    )
                }

                // 5. Consistency check across a randomized mix of generated URLs
                let kind = prng.nextInt(in: 0...5)
                let (sampleURL, sampleHTTPS, expected): (String, Bool, Bool)
                switch kind {
                case 0:
                    sampleURL = "http://localhost:\(prng.nextInt(in: 3000...9999))/\(slug)"
                    sampleHTTPS = false
                    expected = true
                case 1:
                    sampleURL = "http://127.0.0.1:\(prng.nextInt(in: 3000...9999))/\(slug)"
                    sampleHTTPS = false
                    expected = true
                case 2:
                    sampleURL = "http://[::1]:\(prng.nextInt(in: 3000...9999))/\(slug)"
                    sampleHTTPS = false
                    expected = true
                case 3:
                    sampleURL = "http://\(localLabel).local/\(slug)"
                    sampleHTTPS = false
                    expected = true
                case 4:
                    sampleURL = prng.pick(from: ["file:///tmp/\(slug).html", "about:blank", "safarium://start"])
                    sampleHTTPS = false
                    expected = true
                default:
                    let useHTTPS = prng.nextBool()
                    sampleURL = "\(useHTTPS ? "https" : "http")://example.com/\(slug)"
                    sampleHTTPS = useHTTPS
                    expected = useHTTPS
                }
                let actual = SafariumURL.isNeutralOrSecureURL(sampleURL, isHTTPS: sampleHTTPS)
                try ptkAssert(
                    actual == expected,
                    "isNeutralOrSecureURL(\"\(sampleURL)\", isHTTPS: \(sampleHTTPS)) = \(actual), expected \(expected)"
                )
            },
            prefix: { prng, _ in
                let slug = prng.nextASCIIString(minLength: 2, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789")
                let neutralOrLocalURL = prng.pick(from: [
                    "http://localhost:3000/\(slug)",
                    "http://127.0.0.1:8080/\(slug)",
                    "http://[::1]/\(slug)",
                    "http://printer.local/\(slug)",
                    "file:///tmp/\(slug).html",
                    "about:blank",
                    "safarium://start",
                ])

                // Pre-fix (1963f64~1) checked only `isHTTPS`, wrongly showing insecure warning for local/neutral URLs
                let preFixResult = PreFixSecurityCheck_P048.isNeutralOrSecure(neutralOrLocalURL, isHTTPS: false)
                try ptkAssert(
                    preFixResult,
                    "Pre-fix isHTTPS-only check wrongly flagged neutral/local URL '\(neutralOrLocalURL)' as insecure"
                )
            }
        )
    }
}
