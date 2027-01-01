// INV_019.swift
// Counterexample & partial-fix verification for INV-019:
// SafariumOverlayHostingView Z-Order, NSGlassEffectView & Hit-Testing Invariants.

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Helpers (Scoped to INV_019)

@MainActor
private final class INV019TrackingView: NSView {
    var moveWindowCount: Int = 0
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        moveWindowCount += 1
    }
}

private final class INV019SortContext {
    let topView: NSView
    let order: [NSView]

    init(topView: NSView, order: [NSView]) {
        self.topView = topView
        self.order = order
    }
}

@MainActor
private enum INV019Helpers {
    static let separateFSNote = Notification.Name("SafariumTabSeparateFullscreenChanged")

    static func pumpRunLoop(seconds: TimeInterval = 0.02) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    static func makeOffscreenWindow(width: CGFloat = 1280, height: CGFloat = 800) -> NSWindow {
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

    static func findSubview<T: NSView>(in root: NSView, as type: T.Type) -> T? {
        if let match = root as? T { return match }
        for child in root.subviews {
            if let found = findSubview(in: child, as: type) { return found }
        }
        return nil
    }

    static func resolveRepoRoot(from filePath: StaticString = #filePath) -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            let url = URL(fileURLWithPath: envRoot, isDirectory: true)
            if fm.fileExists(atPath: url.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h").path) {
                return url
            }
        }
        var cur = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h").path) {
            return cwd
        }
        return nil
    }

    private static func rectApproxEqual(_ a: CGRect, _ b: CGRect, tol: CGFloat = 0.5) -> Bool {
        abs(a.origin.x - b.origin.x) <= tol
            && abs(a.origin.y - b.origin.y) <= tol
            && abs(a.size.width - b.size.width) <= tol
            && abs(a.size.height - b.size.height) <= tol
    }

    static func verifyNSGlassHostM4aFix() throws {
        if #available(macOS 26.0, *) {
            let win = makeOffscreenWindow(width: 480, height: 160)
            defer {
                win.contentView = nil
                win.close()
            }

            let root = SafariNSGlassHost(style: .regular, cornerRadius: 18) {
                AnyView(
                    Text("INV-019 Glass Host")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }

            let outerHost = NSHostingView(rootView: root)
            outerHost.safeAreaRegions = []
            outerHost.sizingOptions = []
            outerHost.translatesAutoresizingMaskIntoConstraints = true
            outerHost.autoresizingMask = [.width, .height]
            outerHost.frame = NSRect(x: 0, y: 0, width: 480, height: 160)
            win.contentView = outerHost
            win.layoutIfNeeded()
            outerHost.layoutSubtreeIfNeeded()
            pumpRunLoop(seconds: 0.02)

            guard let glassView = findSubview(in: outerHost, as: NSGlassEffectView.self) else {
                try ptkFail("SafariNSGlassHost did not create NSGlassEffectView")
            }
            guard let innerHost = glassView.contentView as? NSHostingView<AnyView> else {
                try ptkFail("NSGlassEffectView.contentView is not NSHostingView<AnyView>")
            }

            try ptkAssert(innerHost.safeAreaRegions.isEmpty, "SafariNSGlassHost inner NSHostingView must clear safeAreaRegions (M4a)")
            try ptkAssert(innerHost.sizingOptions.isEmpty, "SafariNSGlassHost inner NSHostingView must clear sizingOptions (M4a)")
            try ptkAssert(
                glassView.bounds.width > 10 && glassView.bounds.height > 10 && rectApproxEqual(innerHost.frame, glassView.bounds),
                "SafariNSGlassHost inner NSHostingView frame \(innerHost.frame) must fill glassView.bounds \(glassView.bounds)"
            )

            // Resize window and confirm NSGlassEffectView keeps innerHost pinned to glassView.bounds.
            win.setContentSize(NSSize(width: 640, height: 96))
            win.layoutIfNeeded()
            outerHost.layoutSubtreeIfNeeded()
            glassView.layoutSubtreeIfNeeded()
            pumpRunLoop(seconds: 0.02)

            try ptkAssert(
                abs(glassView.bounds.width - 640) <= 1.0 && abs(glassView.bounds.height - 96) <= 1.0,
                "Expected glassView to resize with window to 640x96, got \(glassView.bounds)"
            )
            try ptkAssert(
                rectApproxEqual(innerHost.frame, glassView.bounds),
                "SafariNSGlassHost inner NSHostingView frame \(innerHost.frame) drifted from glassView.bounds \(glassView.bounds) after resize"
            )
        }
    }

    static func verifyKeepUIViewOnTopM3cFix() throws {
        let win = makeOffscreenWindow(width: 800, height: 600)
        defer {
            win.contentView = nil
            win.close()
        }
        guard let cv = win.contentView else {
            try ptkFail("Missing NSWindow contentView")
        }

        let webContentsMock = NSView(frame: cv.bounds)
        let uiOverlayMock = INV019TrackingView(frame: cv.bounds)
        cv.addSubview(webContentsMock)
        cv.addSubview(uiOverlayMock)
        uiOverlayMock.moveWindowCount = 0

        // Simulate Chromium inserting a new WebContentsViewCocoa above ui_view.
        let lateWebContentsMock = NSView(frame: cv.bounds)
        cv.addSubview(lateWebContentsMock, positioned: .above, relativeTo: nil)
        try ptkAssert(cv.subviews.last === lateWebContentsMock, "Setup failed: late view should sit above overlay")

        let ctx = INV019SortContext(topView: uiOverlayMock, order: cv.subviews)
        let rawCtx = Unmanaged.passUnretained(ctx).toOpaque()
        cv.sortSubviews({ a, b, raw in
            guard let raw else { return .orderedSame }
            let sortCtx = Unmanaged<INV019SortContext>.fromOpaque(raw).takeUnretainedValue()
            if a === sortCtx.topView { return .orderedDescending }
            if b === sortCtx.topView { return .orderedAscending }
            let ia = sortCtx.order.firstIndex(where: { $0 === a }) ?? 0
            let ib = sortCtx.order.firstIndex(where: { $0 === b }) ?? 0
            return ia < ib ? .orderedAscending : (ia > ib ? .orderedDescending : .orderedSame)
        }, context: rawCtx)

        try ptkAssert(cv.subviews.last === uiOverlayMock, "KeepUIViewOnTop sortSubviews must keep overlay on top")
        try ptkAssert(uiOverlayMock.moveWindowCount == 0, "KeepUIViewOnTop sortSubviews must NOT trigger viewDidMoveToWindow (M3c)")
    }

    static func verifyABIDocVsBridgeContradiction() throws -> String {
        guard let root = resolveRepoRoot() else {
            try ptkFail("Unable to resolve Safarium repository root")
        }
        let abiURL = root.appendingPathComponent("Sources/NativeChromiumABI/SafariumChromeABI.h")
        let patchURL = root.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch")
        let entryURL = root.appendingPathComponent("Sources/Safarium/App/SafariumUIEntryPoint.swift")

        let abiSrc = try String(contentsOf: abiURL, encoding: .utf8)
        let patchSrc = try String(contentsOf: patchURL, encoding: .utf8)
        let entrySrc = try String(contentsOf: entryURL, encoding: .utf8)

        let docSaysBeneath = abiSrc.contains("beneath WebContentsViewCocoa")
        let bridgeUsesAbove = patchSrc.contains("[cv addSubview:ui_view positioned:NSWindowAbove relativeTo:nil]")
            && patchSrc.contains("sortSubviewsUsingFunction:CompareSubviewsKeepTop")
            && !patchSrc.contains("[ui_view removeFromSuperviewWithoutNeedingDisplay]")
        let swiftSaysAbove = entrySrc.contains("Sits ABOVE Chromium's WebContentsViewCocoa")

        try ptkAssert(bridgeUsesAbove, "Expected KeepUIViewOnTop to use NSWindowAbove + sortSubviewsUsingFunction without removeFromSuperviewWithoutNeedingDisplay (M3c)")
        try ptkAssert(docSaysBeneath && swiftSaysAbove, "Expected SafariumChromeABI.h doc vs SafariumUIEntryPoint/bridge z-order contradiction")

        return "SafariumChromeABI.h attach_ui_view doc claims 'beneath WebContentsViewCocoa', contradicting SafariumChromeBridge (NSWindowAbove + KeepUIViewOnTop) and SafariumOverlayHostingView ('Sits ABOVE WebContentsViewCocoa')"
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private final class INV019HostCapture {
    static weak var active: INV019HostCapture?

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
                guard let cap = INV019HostCapture.active else { return }
                let hostingView = Unmanaged<NSView>.fromOpaque(viewPtr).takeUnretainedValue()
                cap.attachedHostingView = hostingView
                if let cv = cap.targetWindow?.contentView {
                    if hostingView.superview !== cv {
                        cv.addSubview(hostingView, positioned: .above, relativeTo: nil)
                    }
                    hostingView.frame = cv.bounds
                    hostingView.layoutSubtreeIfNeeded()
                }
            }
        }

        api.set_viewport_rect = { browserId, x, y, width, height, visible in
            MainActor.assumeIsolated {
                guard let cap = INV019HostCapture.active else { return }
                cap.viewportUpdates.append((
                    browserId: browserId,
                    rect: CGRect(x: x, y: y, width: width, height: height),
                    visible: visible
                ))
            }
        }

        api.get_ns_window = { _ in
            let bits: UInt? = MainActor.assumeIsolated {
                guard let win = INV019HostCapture.active?.targetWindow else { return nil }
                return UInt(bitPattern: Unmanaged.passUnretained(win).toOpaque())
            }
            return bits.flatMap { UnsafeMutableRawPointer(bitPattern: $0) }
        }

        return api
    }
}

@MainActor
private func extractHostStates_INV019(from hostView: NSView) -> (appState: AppState?, windowState: BrowserWindowState?) {
    var appState: AppState?
    var windowState: BrowserWindowState?
    for child in Mirror(reflecting: hostView).children {
        if child.label == "appState", let a = child.value as? AppState {
            appState = a
        } else if child.label == "windowState", let w = child.value as? BrowserWindowState {
            windowState = w
        }
    }
    return (appState, windowState)
}
#endif

// MARK: - INV_019_Shard

@MainActor
public final class INV_019_Shard: InvariantShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-019",
            title: "SafariumOverlayHostingView Z-Order, NSGlassEffectView & Hit-Testing Invariants"
        ) { _ in
            // 1. Verify M4a and M3c-patches fixes hold on HEAD.
            try INV019Helpers.verifyNSGlassHostM4aFix()
            try INV019Helpers.verifyKeepUIViewOnTopM3cFix()
            let abiWitness = try INV019Helpers.verifyABIDocVsBridgeContradiction()

            #if SAFARIUM_NATIVE_FRAMEWORK
            let win = INV019Helpers.makeOffscreenWindow(width: 1280, height: 800)
            defer {
                win.contentView = nil
                win.close()
            }

            let capture = INV019HostCapture()
            capture.targetWindow = win
            INV019HostCapture.active = capture
            defer {
                if INV019HostCapture.active === capture {
                    INV019HostCapture.active = nil
                }
            }

            var hostAPI = capture.makeHostAPI()
            var uiAPI = SafariumUIAPI()
            let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
            try ptkAssert(ok, "SafariumUIEntryPoint returned false")

            let browserId: SafariumBrowserId = 1901
            let tabId: SafariumTabId = 19001
            defer {
                uiAPI.on_tab_removed?(uiAPI.user_data, browserId, tabId, 0)
                uiAPI.on_browser_closing?(uiAPI.user_data, browserId)
                uiAPI.on_shutdown?(uiAPI.user_data)
            }

            uiAPI.on_browser_created?(
                uiAPI.user_data,
                browserId,
                Unmanaged.passUnretained(win).toOpaque(),
                false
            )

            guard let overlayView = capture.attachedHostingView,
                  let overlayHost = overlayView as? NSHostingView<AnyView> else {
                try ptkFail("attach_ui_view did not attach SafariumOverlayHostingView as NSHostingView<AnyView>")
            }

            try ptkAssert(!overlayView.isOpaque, "SafariumOverlayHostingView.isOpaque must be false")
            try ptkAssert(!overlayView.mouseDownCanMoveWindow, "SafariumOverlayHostingView.mouseDownCanMoveWindow must be false")
            try ptkAssert(overlayHost.safeAreaRegions.isEmpty, "SafariumOverlayHostingView must clear safeAreaRegions")
            try ptkAssert(overlayHost.sizingOptions.isEmpty, "SafariumOverlayHostingView must clear sizingOptions")

            let states = extractHostStates_INV019(from: overlayView)
            guard let appState = states.appState, let winState = states.windowState else {
                try ptkFail("Unable to extract AppState/BrowserWindowState from SafariumOverlayHostingView")
            }

            "about:blank".withCString { cURL in
                uiAPI.on_tab_inserted?(uiAPI.user_data, browserId, tabId, 0, true, false, cURL)
            }
            INV019Helpers.pumpRunLoop(seconds: 0.02)

            guard let startTab = winState.activeTab else {
                try ptkFail("Missing active Start Page tab")
            }

            // Counterexample 1: Navigate Start Page tab to a real URL before Chromium commits it.
            // activeTab.isStartPage becomes false while isTabReadyToRevealViewport remains false,
            // so syncViewportVisibilityAndRect hides WebContentsViewCocoa (visible=false) while
            // SafariumOverlayHostingView.hitTest still passes through (returns nil) in the webpage area.
            capture.viewportUpdates.removeAll()
            appState.navigate(tabId: startTab.id, to: "https://example.com/pre-commit", in: winState)
            overlayView.layoutSubtreeIfNeeded()
            INV019Helpers.pumpRunLoop(seconds: 0.03)

            let preCommitVP = capture.latestViewport
            try ptkAssert(
                preCommitVP?.visible == false,
                "Expected WebContentsViewCocoa viewport to remain hidden (visible=false) while !activeTabReady, got \(String(describing: preCommitVP))"
            )
            try ptkAssert(
                winState.activeTab?.isStartPage == false,
                "Expected activeTab.isStartPage == false after navigate()"
            )

            let centerPt = NSPoint(x: 640, y: 400)
            let preCommitHit = overlayView.hitTest(centerPt)
            try ptkAssert(
                preCommitHit == nil,
                "Expected SafariumOverlayHostingView.hitTest(\(centerPt)) to expose counterexample returning nil while WebContentsViewCocoa is hidden, got \(String(describing: preCommitHit))"
            )

            // Counterexample 2: Separate-space fullscreen reveal phase.
            // Commit real navigation so viewport becomes visible, then enter separate-FS reveal phase
            // (active=true, unblurred=true, revealViewport=true).
            let committedURL = strdup("https://example.com/video")
            let committedTitle = strdup("Video")
            defer {
                free(committedURL)
                free(committedTitle)
            }
            var tabState = SafariumTabState()
            tabState.tab_id = tabId
            tabState.url = committedURL.map { UnsafePointer($0) }
            tabState.title = committedTitle.map { UnsafePointer($0) }
            tabState.is_loading = false
            tabState.loading_progress = 1.0
            uiAPI.on_tab_navigation_state_changed?(uiAPI.user_data, browserId, &tabState)
            INV019Helpers.pumpRunLoop(seconds: 0.03)

            capture.viewportUpdates.removeAll()
            NotificationCenter.default.post(
                name: INV019Helpers.separateFSNote,
                object: win,
                userInfo: [
                    "tabId": NSNumber(value: tabId),
                    "active": true,
                    "unblurred": true,
                    "revealViewport": true
                ]
            )
            overlayView.layoutSubtreeIfNeeded()
            INV019Helpers.pumpRunLoop(seconds: 0.03)

            let revealVP = capture.latestViewport
            try ptkAssert(
                revealVP?.visible == true && !winState.shouldHideViewportForSeparateFullscreen,
                "Expected WebContentsViewCocoa viewport visible=true during revealViewport phase"
            )
            try ptkAssert(
                winState.isActiveTabInSeparateFullscreen,
                "Expected isActiveTabInSeparateFullscreen == true during revealViewport phase"
            )
            let revealHit = overlayView.hitTest(centerPt)
            try ptkAssert(
                revealHit != nil,
                "Expected SafariumOverlayHostingView.hitTest(\(centerPt)) to block revealed WebContentsViewCocoa via isActiveTabInSeparateFullscreen guard"
            )

            return "\(abiWitness); pre-commit !activeTabReady sets viewport visible=false yet SafariumOverlayHostingView.hitTest(\(centerPt))==nil; separate-FS revealViewport sets viewport visible=true yet hitTest(\(centerPt))==\(type(of: revealHit!))"
            #else
            return abiWitness
            #endif
        }
    }
}
