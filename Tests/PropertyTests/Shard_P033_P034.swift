// Shard_P033_P034.swift
// Property tests for BUG-033 (P033) and BUG-034 (P034) from commit 044e8d3.

import AppKit
import Foundation
import SwiftUI

@MainActor
private final class StubEngineP033_P034: BrowserEngineProtocol {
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
}

@MainActor
private final class PreFixSettingsWindow: NSWindow {
    func positionSettingsTrafficLights() {
        TrafficLightLayoutHelper.position(window: self, centerY: 15, leadingX: 7, stepX: 20)
    }
}

@MainActor
private final class PreFixSettingsWindowController: NSWindowController {
    init(initialPane: SettingsPaneKind) {
        let size = SettingsWindowView.nativeWindowSize(for: initialPane)
        let frame = SafariumWindowPlacement.centeredFrame(size: size)
        let win = PreFixSettingsWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.setFrame(frame, display: false)
        win.title = "设置"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.positionSettingsTrafficLights()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Exact 044e8d3~1 pre-fix resizeForPane: animated resize without completionHandler re-snap.
    func resizeForPane(_ pane: SettingsPaneKind, animated: Bool) {
        guard let win = window else { return }
        let t = SettingsWindowView.nativeWindowSize(for: pane)
        let newFrame = NSRect(x: win.frame.origin.x, y: win.frame.maxY - t.height, width: t.width, height: t.height)
        guard abs(win.frame.width - newFrame.width) > 0.5 || abs(win.frame.height - newFrame.height) > 0.5 else { return }
        if animated {
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.14
                $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                win.animator().setFrame(newFrame, display: true)
            }
            // Pre-fix 044e8d3~1 only snapped synchronously without a completionHandler re-snap:
            (win as? PreFixSettingsWindow)?.positionSettingsTrafficLights()
        } else {
            win.setFrame(newFrame, display: true, animate: false)
            (win as? PreFixSettingsWindow)?.positionSettingsTrafficLights()
        }
    }
}

@MainActor
private enum ShardP033P034Env {
    static let tempBaseDir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p033_p034_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static let sharedAppState: AppState = {
        _ = NSApplication.shared
        let pm = PersistenceManager(baseDirectory: tempBaseDir)
        let store = SettingsStore(persistence: pm)
        return AppState(engine: StubEngineP033_P034(), settingsStore: store, persistence: pm)
    }()

    static let sharedSettingsController: SettingsWindowController = {
        _ = NSApplication.shared
        let ctrl = SettingsWindowController(appState: sharedAppState)
        ctrl.window?.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        return ctrl
    }()

    static func pumpRunLoop(seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    static func trafficLightMetrics(in window: NSWindow) -> [(index: Int, midX: CGFloat, topDist: CGFloat)] {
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
}

@MainActor
final class Shard_P033_P034: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        registerP033(into: registry)
        registerP034(into: registry)
    }

    private static func registerP033(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-033",
            propId: "P033",
            title: "Share button never clobbers NSPasteboard before menu click",
            commit: "044e8d3",
            trials: 50,
            head: { prng, trial in
                _ = NSApplication.shared
                let pb = NSPasteboard.general
                let savedClipboard = pb.string(forType: .string)
                defer {
                    pb.clearContents()
                    if let savedClipboard {
                        pb.setString(savedClipboard, forType: .string)
                    }
                }

                let sentinel = "KEEP_ME_\(prng.nextASCIIString(minLength: 6, maxLength: 14))"
                let rawURL = prng.nextURLString(includeSpecialSchemes: false)
                let urlString = rawURL.isEmpty ? "https://example.com" : rawURL
                guard let url = URL(string: urlString) else {
                    try ptkFail("Generated invalid URL: \(urlString)")
                }

                pb.clearContents()
                try ptkAssert(pb.setString(sentinel, forType: .string), "Failed to seed NSPasteboard sentinel")
                let beforeCount = pb.changeCount
                try ptkAssert(pb.string(forType: .string) == sentinel, "Sentinel mismatch right after seeding")

                // 1. Construct SafariToolbarView on a non-start-page tab and lay it out.
                let appState = ShardP033P034Env.sharedAppState
                let winState = appState.windows.first ?? appState.registerWindow(isPrivate: false, initialURL: urlString)
                if let active = winState.activeTab, let idx = winState.tabIndex(for: active.id) {
                    winState.tabs[idx].urlString = urlString
                    winState.tabs[idx].title = "Test Page"
                }
                let toolbar = SafariToolbarView(appState: appState, windowState: winState)
                let host = NSHostingView(rootView: toolbar)
                host.frame = NSRect(x: 0, y: 0, width: 1200, height: SafariMetrics.Toolbar.height)
                host.layoutSubtreeIfNeeded()

                try ptkAssert(
                    pb.changeCount == beforeCount && pb.string(forType: .string) == sentinel,
                    "Rendering SafariToolbarView altered NSPasteboard before Share click"
                )

                // 2. Instantiate HEAD's real SafariSharingCoordinator and present against an unattached anchor view
                // (so AppKit does not enter a modal NSMenu tracking loop) while wiring the real onCopyLink closure.
                @MainActor final class ShareActionFlags { var bookmark = false; var readingList = false }
                let flags = ShareActionFlags()
                let coordinator = SafariSharingCoordinator()
                let anchorView = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: SafariMetrics.Toolbar.height))
                let anchorRect = NSRect(x: 1080, y: 8, width: 34, height: 36)
                coordinator.present(
                    url: url,
                    relativeTo: anchorRect,
                    of: anchorView,
                    onCopyLink: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(urlString, forType: .string)
                        winState.showToast("已拷贝链接")
                    },
                    onAddBookmark: { flags.bookmark = true },
                    onAddToReadingList: { flags.readingList = true }
                )

                try ptkAssert(
                    pb.changeCount == beforeCount && pb.string(forType: .string) == sentinel,
                    "SafariSharingCoordinator.present clobbered NSPasteboard before menu click (changeCount \(beforeCount) -> \(pb.changeCount))"
                )

                let picker = NSSharingServicePicker(items: [url])
                picker.delegate = coordinator
                let services = coordinator.sharingServicePicker(
                    picker,
                    sharingServicesForItems: [url],
                    proposedSharingServices: []
                )

                try ptkAssert(
                    pb.changeCount == beforeCount && pb.string(forType: .string) == sentinel,
                    "SafariSharingCoordinator.sharingServicePicker clobbered NSPasteboard (changeCount \(beforeCount) -> \(pb.changeCount))"
                )
                try ptkAssert(!flags.bookmark && !flags.readingList, "Unexpected side-effect before Share item invocation")

                guard let copyService = services.first(where: { $0.title == "拷贝链接" }) else {
                    try ptkFail("Missing custom '拷贝链接' service from SafariSharingCoordinator")
                }

                // 3. Explicitly invoke 拷贝链接 and verify clipboard updates iff chosen.
                try withExtendedLifetime(coordinator) {
                    copyService.perform(withItems: [url])
                    let deadline = Date(timeIntervalSinceNow: 1.5)
                    while Date() < deadline && pb.changeCount == beforeCount {
                        ShardP033P034Env.pumpRunLoop(seconds: 0.005)
                    }

                    try ptkAssert(
                        pb.changeCount != beforeCount && pb.string(forType: .string) == urlString,
                        "Invoking '拷贝链接' on SafariSharingCoordinator failed to write URL '\(urlString)' to NSPasteboard (got '\(pb.string(forType: .string) ?? "nil")')"
                    )
                }
            },
            prefix: { prng, _ in
                _ = NSApplication.shared
                let pb = NSPasteboard.general
                let savedClipboard = pb.string(forType: .string)
                defer {
                    pb.clearContents()
                    if let savedClipboard {
                        pb.setString(savedClipboard, forType: .string)
                    }
                }

                let sentinel = "KEEP_ME_\(prng.nextASCIIString(minLength: 6, maxLength: 14))"
                let rawURL = prng.nextURLString(includeSpecialSchemes: false)
                let urlString = rawURL.isEmpty ? "https://example.com" : rawURL

                pb.clearContents()
                pb.setString(sentinel, forType: .string)
                let beforeCount = pb.changeCount

                // Pre-fix <commit>~1 (044e8d3~1) SafariToolbarView.shareActivePage() eagerly wrote NSPasteboard before picker selection.
                pb.clearContents()
                pb.setString(urlString, forType: .string)

                try ptkAssert(
                    pb.changeCount == beforeCount && pb.string(forType: .string) == sentinel,
                    "Pre-fix shareActivePage clobbered NSPasteboard.general before menu click (expected '\(sentinel)', got '\(pb.string(forType: .string) ?? "nil")')"
                )
            }
        )
    }

    private static func registerP034(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-034",
            propId: "P034",
            title: "SettingsWindowController resizeForPane re-snaps traffic lights",
            commit: "044e8d3",
            trials: 22,
            head: { prng, _ in
                _ = NSApplication.shared
                let appState = ShardP033P034Env.sharedAppState
                let controller = ShardP033P034Env.sharedSettingsController
                guard let win = controller.window else {
                    try ptkFail("SettingsWindowController has nil window")
                }

                let allPanes = SettingsPaneKind.allCases
                let currentPane = appState.selectedSettingsPane
                var nextPane = prng.pick(from: allPanes)
                if nextPane == currentPane {
                    let candidates = allPanes.filter { $0.nativeWindowHeight != currentPane.nativeWindowHeight }
                    if !candidates.isEmpty {
                        nextPane = prng.pick(from: candidates)
                    }
                }

                let targetSize = SettingsWindowView.nativeWindowSize(for: nextPane)
                appState.selectedSettingsPane = nextPane

                let deadline = Date(timeIntervalSinceNow: 2.5)
                while Date() < deadline {
                    ShardP033P034Env.pumpRunLoop(seconds: 0.02)
                    let sizeMatched = abs(win.frame.width - targetSize.width) <= 0.5
                        && abs(win.frame.height - targetSize.height) <= 0.5
                    let lights = ShardP033P034Env.trafficLightMetrics(in: win)
                    let lightsSnapped = lights.count == 3 && lights.allSatisfy { abs($0.topDist - 15.0) <= 0.5 }
                    if sizeMatched && lightsSnapped {
                        break
                    }
                }

                try ptkAssert(
                    abs(win.frame.width - targetSize.width) <= 0.5 && abs(win.frame.height - targetSize.height) <= 0.5,
                    "Settings window did not resize to \(targetSize) for pane \(nextPane.rawValue); actual=\(win.frame.size)"
                )

                let lights = ShardP033P034Env.trafficLightMetrics(in: win)
                try ptkAssert(lights.count == 3, "Expected 3 traffic-light buttons on Settings window, found \(lights.count)")

                let hitHalf = SafariMetrics.TrafficLights.hitSize / 2.0
                for m in lights {
                    try ptkAssert(
                        abs(m.topDist - 15.0) <= 0.5,
                        "Settings traffic light[\(m.index)] midY drifted to \(String(format: "%.2f", m.topDist))pt from top after switching to \(nextPane.rawValue) (expected 15.0pt)"
                    )
                    let expectedMidX = 7.0 + CGFloat(m.index) * 20.0 + hitHalf
                    try ptkAssert(
                        abs(m.midX - expectedMidX) <= 0.5,
                        "Settings traffic light[\(m.index)] midX=\(String(format: "%.2f", m.midX)) (expected \(expectedMidX))"
                    )
                }
            },
            prefix: { prng, _ in
                _ = NSApplication.shared
                let allPanes = SettingsPaneKind.allCases
                let fromPane = prng.pick(from: allPanes)
                let diffHeightPanes = allPanes.filter { abs($0.nativeWindowHeight - fromPane.nativeWindowHeight) > 1.0 }
                let toPane = prng.pick(from: diffHeightPanes)

                let preFixCtrl = PreFixSettingsWindowController(initialPane: fromPane)
                guard let win = preFixCtrl.window else {
                    try ptkFail("PreFixSettingsWindowController has nil window")
                }
                let targetSize = SettingsWindowView.nativeWindowSize(for: toPane)

                // Drive 044e8d3~1 resizeForPane with real NSAnimationContext (animate: true) without completionHandler re-snap.
                try withExtendedLifetime(preFixCtrl) {
                    preFixCtrl.resizeForPane(toPane, animated: true)

                    let deadline = Date(timeIntervalSinceNow: 2.5)
                    while Date() < deadline {
                        ShardP033P034Env.pumpRunLoop(seconds: 0.02)
                        if abs(win.frame.width - targetSize.width) <= 0.5
                            && abs(win.frame.height - targetSize.height) <= 0.5
                        {
                            ShardP033P034Env.pumpRunLoop(seconds: 0.04)
                            break
                        }
                    }

                    let afterMetrics = ShardP033P034Env.trafficLightMetrics(in: win)
                    try ptkAssert(afterMetrics.count == 3, "Missing traffic-light buttons after pre-fix animated resize")
                    for m in afterMetrics {
                        try ptkAssert(
                            abs(m.topDist - 15.0) <= 0.5,
                            "Pre-fix resizeForPane(\(fromPane.rawValue) -> \(toPane.rawValue)) drifted traffic light[\(m.index)] to \(String(format: "%.2f", m.topDist))pt from top (expected 15.0pt)"
                        )
                    }
                }
            }
        )
    }
}
