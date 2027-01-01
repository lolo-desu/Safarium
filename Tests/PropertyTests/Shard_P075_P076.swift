import AppKit
import Foundation
import SwiftUI

// MARK: - Private Test Doubles & Helpers (File-Scoped)

@MainActor
private final class P075P076MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    private var viewsByHandle: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { viewsByHandle.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let v = NSView(frame: frame)
        viewsByHandle[handle] = v
        return (handle, v)
    }

    func destroyTab(_ tab: BrowserTabHandle) { viewsByHandle.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { viewsByHandle[tab] }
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
}

private struct P075Sample {
    let availableSpan: CGFloat
    let estimatedWindowWidth: CGFloat
    let tabCount: Int
    let pinnedCount: Int
    let isFocused: Bool
}

private struct P076Sample {
    let windowWidth: CGFloat
    let windowHeight: CGFloat
    let hasSnapshot: Bool
    let isDark: Bool
    let useSeparateTabBar: Bool
    let isUnblurred: Bool
    let tapNormX: Double
    let tapNormY: Double
}

private struct P076PlaceholderMirror {
    let hasSnapshot: Bool
    let isUnblurred: Bool
    let onExitFullscreen: (() -> Void)?
}

private func makeDummySnapshotImage(width: Int = 320, height: Int = 200) -> NSImage {
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()
    NSColor.systemBlue.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
    image.unlockFocus()
    return image
}

private func findSeparateFullscreenPlaceholder(in value: Any, depth: Int = 0) -> P076PlaceholderMirror? {
    guard depth < 48 else { return nil }
    let typeName = String(describing: type(of: value))
    let mirror = Mirror(reflecting: value)

    if typeName == "SafariSeparateFullscreenPlaceholderView",
       mirror.children.contains(where: { $0.label == "onExitFullscreen" }) {
        var hasSnapshot = false
        var isUnblurred = false
        var callback: (() -> Void)?
        for child in mirror.children {
            switch child.label {
            case "snapshot":
                if let img = child.value as? NSImage {
                    hasSnapshot = img.size.width > 0 && img.size.height > 0
                }
            case "isUnblurred":
                isUnblurred = (child.value as? Bool) ?? false
            case "onExitFullscreen":
                callback = child.value as? (() -> Void)
            default:
                break
            }
        }
        return P076PlaceholderMirror(hasSnapshot: hasSnapshot, isUnblurred: isUnblurred, onExitFullscreen: callback)
    }

    for child in mirror.children {
        if let found = findSeparateFullscreenPlaceholder(in: child.value, depth: depth + 1) {
            return found
        }
    }
    return nil
}

@MainActor
private func axTextCandidates(of element: AnyObject) -> [String] {
    var out: [String] = []
    if let proto = element as? any NSAccessibilityProtocol {
        if let val = proto.accessibilityValue() as? String, !val.isEmpty { out.append(val) }
        if let lbl = proto.accessibilityLabel(), !lbl.isEmpty { out.append(lbl) }
        if let ttl = proto.accessibilityTitle(), !ttl.isEmpty { out.append(ttl) }
    }
    return out
}

@MainActor
private func findAXLabelMatch(
    in root: AnyObject,
    target: String,
    maxDepth: Int = 24
) -> (found: Bool, frame: CGRect?) {
    var visited = Set<ObjectIdentifier>()

    func walk(_ node: AnyObject, depth: Int) -> (found: Bool, frame: CGRect?)? {
        guard depth <= maxDepth else { return nil }
        let oid = ObjectIdentifier(node)
        guard visited.insert(oid).inserted else { return nil }

        if axTextCandidates(of: node).contains(target) {
            let rect = (node as? any NSAccessibilityProtocol)?.accessibilityFrame()
            return (true, rect)
        }

        if let proto = node as? any NSAccessibilityProtocol, let children = proto.accessibilityChildren() {
            for child in children {
                if let match = walk(child as AnyObject, depth: depth + 1) { return match }
            }
        }

        if let nsView = node as? NSView {
            for sub in nsView.subviews {
                if let match = walk(sub, depth: depth + 1) { return match }
            }
        }
        return nil
    }

    return walk(root, depth: 0) ?? (false, nil)
}

@MainActor
private func sampleRenderedPlaceholderPixel(
    in hostingView: NSView,
    xPoint: CGFloat,
    yFromTopPoint: CGFloat
) -> (r: Int, g: Int, b: Int)? {
    guard let rep = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds),
          hostingView.bounds.width > 0, hostingView.bounds.height > 0 else { return nil }
    hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
    let scaleX = CGFloat(rep.pixelsWide) / hostingView.bounds.width
    let scaleY = CGFloat(rep.pixelsHigh) / hostingView.bounds.height
    let px = max(0, min(rep.pixelsWide - 1, Int((xPoint * scaleX).rounded())))
    let py = max(0, min(rep.pixelsHigh - 1, Int((yFromTopPoint * scaleY).rounded())))
    guard let c = rep.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { return nil }
    return (
        Int((c.redComponent * 255.0).rounded()),
        Int((c.greenComponent * 255.0).rounded()),
        Int((c.blueComponent * 255.0).rounded())
    )
}

@MainActor
private func pumpHostingWindow(_ window: NSWindow, _ hostingView: NSView) {
    window.layoutIfNeeded()
    hostingView.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
    window.layoutIfNeeded()
    hostingView.layoutSubtreeIfNeeded()
}

// MARK: - Pre-Fix (<commit>~1) Faithful Models

/// Pre-fix (05ea0f5~1): 2-tab track expanded up to 980pt across the toolbar, and 3+ tabs capped at 220/240pt.
private func preFixCompactTwoTabTrackWidth(
    availableSpan: CGFloat,
    pinnedCount: Int
) -> CGFloat {
    let pinnedTotal = CGFloat(max(0, pinnedCount)) * SafariMetrics.TabBar.pinnedTabWidth
    let maxTrack = pinnedTotal + 980.0
    return min(max(0, availableSpan), maxTrack)
}

/// Pre-fix (5e6de1c~1): Separate-space fullscreen placeholder rendered a card with "此视频正在全屏模式下播放"
/// and a small "退出全屏" button instead of full-bleed blurred snapshot + 7-char "点按以退出全屏幕" tap-anywhere label.
private struct PreFixSeparateFullscreenPlaceholder {
    let headerText = "此视频正在全屏模式下播放"
    let exitButtonTitle = "退出全屏"
    let buttonBounds = CGRect(x: 560, y: 420, width: 96, height: 32)
    let hasBlurredSnapshotBackdrop = false

    func handleTap(at point: CGPoint) -> Bool {
        buttonBounds.contains(point)
    }
}

// MARK: - Shard_P075_P076

@MainActor
public final class Shard_P075_P076: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP075(into: registry)
        registerP076(into: registry)
    }

    private static func registerP075(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-075",
            propId: "P075",
            title: "Compact tab metrology: 2-tab 605pt cap & 3+ tab 280pt cap",
            commit: "05ea0f5",
            trials: 100,
            generate: { prng, trial in
                if trial == 0 {
                    // Canonical 1250pt window with 2 unpinned tabs
                    return P075Sample(
                        availableSpan: 970,
                        estimatedWindowWidth: 1250,
                        tabCount: 2,
                        pinnedCount: 0,
                        isFocused: false
                    )
                }
                if trial == 1 {
                    // Canonical 2-tab <= 1247pt window hitting exact 605pt cap
                    return P075Sample(
                        availableSpan: 940,
                        estimatedWindowWidth: 1200,
                        tabCount: 2,
                        pinnedCount: 0,
                        isFocused: false
                    )
                }
                if trial == 2 {
                    // 3-tab wide span testing 280pt equal-width threshold
                    return P075Sample(
                        availableSpan: 1200,
                        estimatedWindowWidth: 1500,
                        tabCount: 3,
                        pinnedCount: 0,
                        isFocused: false
                    )
                }
                let span = CGFloat(prng.nextInt(in: 900...2000))
                let estWin = CGFloat(prng.nextInt(in: Int(span)...2200))
                let isTwoTab = prng.nextBool(probability: 0.45)
                let tabCount = isTwoTab ? 2 : prng.nextInt(in: 3...10)
                let pinnedCount = isTwoTab ? 0 : (prng.nextBool(probability: 0.2) ? prng.nextInt(in: 0...min(2, tabCount - 2)) : 0)
                let isFocused = prng.nextBool(probability: 0.25)
                return P075Sample(
                    availableSpan: span,
                    estimatedWindowWidth: estWin,
                    tabCount: tabCount,
                    pinnedCount: pinnedCount,
                    isFocused: isFocused
                )
            },
            describe: { s in
                "P075(span=\(s.availableSpan), estWin=\(s.estimatedWindowWidth), tabs=\(s.tabCount), pinned=\(s.pinnedCount), focused=\(s.isFocused))"
            },
            head: { s in
                try ptkAssert(
                    SafariMetrics.TabBar.compactTwoTabMaxTrackWidth == 605,
                    "Expected compactTwoTabMaxTrackWidth == 605, got \(SafariMetrics.TabBar.compactTwoTabMaxTrackWidth)"
                )
                try ptkAssert(
                    SafariMetrics.TabBar.compactActiveUnfocusedMinWidth == 280,
                    "Expected compactActiveUnfocusedMinWidth == 280, got \(SafariMetrics.TabBar.compactActiveUnfocusedMinWidth)"
                )

                let layout = CompactTabWidthMath.compute(
                    availableSpan: s.availableSpan,
                    estimatedWindowWidth: s.estimatedWindowWidth,
                    tabCount: s.tabCount,
                    pinnedCount: s.pinnedCount,
                    activeIsPinned: false,
                    isFocused: s.isFocused
                )

                let unpinned = s.tabCount - s.pinnedCount
                let pinnedTotal = CGFloat(s.pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth
                let edgePad = SafariMetrics.TabBar.compactTrackEdgeInset
                let dividerTotal = CGFloat(max(0, s.tabCount - 1))

                if unpinned == 2 {
                    let expectedCap = min(980.0, max(605.0, s.estimatedWindowWidth * 0.485))
                    try ptkAssert(
                        abs(layout.trackWidth - min(s.availableSpan, pinnedTotal + expectedCap)) < 0.01,
                        "2-tab trackWidth \(layout.trackWidth) != expected \(min(s.availableSpan, pinnedTotal + expectedCap))"
                    )
                    if s.pinnedCount == 0 && s.estimatedWindowWidth <= 1247 {
                        try ptkAssert(
                            layout.trackWidth <= 605.0 + 0.01,
                            "Unpinned 2-tab trackWidth \(layout.trackWidth) exceeded 605pt cap at estWin=\(s.estimatedWindowWidth)"
                        )
                    }
                    if s.pinnedCount == 0 && abs(s.estimatedWindowWidth - 1250) < 0.5 {
                        try ptkAssert(
                            layout.trackWidth <= 607.0,
                            "Unpinned 2-tab trackWidth \(layout.trackWidth) exceeded ~605pt (607pt) cap at 1250pt window"
                        )
                    }
                    if !s.isFocused && !layout.needsScroll {
                        try ptkAssert(
                            abs(layout.activeAddressWidth - layout.inactiveRegularWidth) < 0.01,
                            "Unfocused 2-tab split not 50/50: active=\(layout.activeAddressWidth) inactive=\(layout.inactiveRegularWidth)"
                        )
                    }
                } else {
                    let expectedMaxTrack = pinnedTotal + CGFloat(unpinned) * 490.0 + dividerTotal + edgePad * 2.0
                    try ptkAssert(
                        abs(layout.trackWidth - min(s.availableSpan, expectedMaxTrack)) < 0.01,
                        "3+ tab trackWidth \(layout.trackWidth) != expected \(min(s.availableSpan, expectedMaxTrack))"
                    )
                    if !layout.needsScroll && !s.isFocused {
                        let usable = max(0, layout.innerWidth - pinnedTotal - dividerTotal)
                        let equalW = usable / CGFloat(unpinned)
                        if equalW >= 280.0 {
                            try ptkAssert(
                                abs(layout.activeAddressWidth - equalW) < 0.01 && abs(layout.inactiveRegularWidth - equalW) < 0.01,
                                "3+ tabs with equalW=\(equalW) >= 280 should stay equal (active=\(layout.activeAddressWidth), inactive=\(layout.inactiveRegularWidth))"
                            )
                        } else {
                            try ptkAssert(
                                layout.activeAddressWidth <= 280.0 + 0.01,
                                "3+ tabs unfocused activeAddressWidth \(layout.activeAddressWidth) exceeded 280pt cap when equalW=\(equalW) < 280"
                            )
                        }
                    }
                }
            },
            prefix: { _ in
                // Pre-fix 05ea0f5~1: 2 unpinned tabs on a 1250pt window (availableSpan=970) stretched across the toolbar (~970pt).
                let preFixTrack = preFixCompactTwoTabTrackWidth(availableSpan: 970, pinnedCount: 0)
                try ptkAssert(
                    preFixTrack <= 607.0,
                    "Pre-fix 2-tab trackWidth stretched to \(preFixTrack)pt instead of <= 607pt (~605pt)"
                )
            }
        )
    }

    private static func registerP076(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-076",
            propId: "P076",
            title: "Separate-space video fullscreen blurred webpage placeholder & exact label",
            commit: "5e6de1c",
            trials: 40,
            generate: { prng, trial in
                if trial == 0 {
                    return P076Sample(
                        windowWidth: 1280,
                        windowHeight: 800,
                        hasSnapshot: true,
                        isDark: false,
                        useSeparateTabBar: false,
                        isUnblurred: false,
                        tapNormX: 0.12,
                        tapNormY: 0.18
                    )
                }
                return P076Sample(
                    windowWidth: CGFloat(prng.nextInt(in: 900...1600)),
                    windowHeight: CGFloat(prng.nextInt(in: 600...1000)),
                    hasSnapshot: prng.nextBool(probability: 0.7),
                    isDark: prng.nextBool(),
                    useSeparateTabBar: prng.nextBool(probability: 0.35),
                    isUnblurred: trial % 7 == 0,
                    tapNormX: prng.nextDouble(in: 0.04...0.96),
                    tapNormY: prng.nextDouble(in: 0.04...0.96)
                )
            },
            describe: { s in
                "P076(size=\(Int(s.windowWidth))x\(Int(s.windowHeight)), snap=\(s.hasSnapshot), dark=\(s.isDark), separateBar=\(s.useSeparateTabBar), unblurred=\(s.isUnblurred))"
            },
            head: { s in
                _ = NSApplication.shared

                let expectedTitle = "点按以退出全屏幕"
                try ptkAssert(
                    SafariMetrics.Fullscreen.placeholderTitle == expectedTitle,
                    "Expected SafariMetrics.Fullscreen.placeholderTitle == \(expectedTitle), got \(SafariMetrics.Fullscreen.placeholderTitle)"
                )
                try ptkAssert(
                    SafariMetrics.Fullscreen.placeholderTitle.count == expectedTitle.count,
                    "Expected placeholder label '\(expectedTitle)' (count=\(expectedTitle.count)), got count=\(SafariMetrics.Fullscreen.placeholderTitle.count)"
                )
                try ptkAssert(
                    SafariMetrics.Fullscreen.placeholderBlurRadius == 38.0,
                    "Expected placeholderBlurRadius == 38.0, got \(SafariMetrics.Fullscreen.placeholderBlurRadius)"
                )

                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_ptk_p076_\(UUID().uuidString)", isDirectory: true)
                try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let persistence = PersistenceManager(baseDirectory: tempDir)
                let settingsStore = SettingsStore(persistence: persistence)
                settingsStore.settings.tabBarLayout = s.useSeparateTabBar ? .separate : .compact
                settingsStore.settings.alwaysShowTabBar = s.useSeparateTabBar

                let engine = P075P076MockEngine()
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
                let windowState = appState.registerWindow(isPrivate: false, initialURL: "https://example.com/video")
                guard let tab = windowState.activeTab else {
                    try ptkFail("Expected active non-StartPage tab")
                }

                if s.hasSnapshot {
                    windowState.separateFullscreenSnapshots[tab.id] = makeDummySnapshotImage()
                }
                windowState.separateFullscreenTabIds.insert(tab.id)
                if s.isUnblurred {
                    windowState.unblurredSeparateFullscreenTabIds.insert(tab.id)
                }

                var exitEvents: [(String, UUID)] = []
                windowState.onSeparateFullscreenAction = { action, id in
                    exitEvents.append((action, id))
                }

                let winRect = NSRect(x: -16000, y: -16000, width: s.windowWidth, height: s.windowHeight)
                let nsWindow = NSWindow(
                    contentRect: winRect,
                    styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                    backing: .buffered,
                    defer: false
                )
                nsWindow.isReleasedWhenClosed = false
                nsWindow.appearance = NSAppearance(named: s.isDark ? .darkAqua : .aqua)

                let rootView = SafariRootWindowView(appState: appState, windowState: windowState)
                let hostingView = NSHostingView(rootView: rootView)
                hostingView.appearance = nsWindow.appearance
                hostingView.safeAreaRegions = []
                hostingView.sizingOptions = []
                hostingView.frame = NSRect(origin: .zero, size: winRect.size)
                hostingView.autoresizingMask = [.width, .height]
                nsWindow.contentView = hostingView

                defer {
                    nsWindow.contentView = nil
                    nsWindow.close()
                    appState.unregisterWindow(windowState)
                    persistence.flushSync()
                    try? FileManager.default.removeItem(at: tempDir)
                }

                pumpHostingWindow(nsWindow, hostingView)

                guard let placeholder = findSeparateFullscreenPlaceholder(in: rootView.body) else {
                    try ptkFail("SafariSeparateFullscreenPlaceholderView missing from SafariRootWindowView.body")
                }
                try ptkAssert(
                    placeholder.hasSnapshot == s.hasSnapshot,
                    "Placeholder snapshot presence mismatch: expected \(s.hasSnapshot), got \(placeholder.hasSnapshot)"
                )
                try ptkAssert(
                    placeholder.isUnblurred == s.isUnblurred,
                    "Placeholder isUnblurred mismatch: expected \(s.isUnblurred), got \(placeholder.isUnblurred)"
                )

                let topChromeH = SafariMetrics.Toolbar.height + (s.useSeparateTabBar && settingsStore.settings.alwaysShowTabBar ? SafariMetrics.TabBar.separateTotalHeight : 0)
                let placeholderHeight = max(40, s.windowHeight - topChromeH)
                let tapX = CGFloat(s.tapNormX) * s.windowWidth
                let tapY = CGFloat(s.tapNormY) * placeholderHeight
                let ptInSuper = hostingView.superview?.convert(NSPoint(x: tapX, y: tapY), from: hostingView) ?? NSPoint(x: tapX, y: tapY)
                let hit = hostingView.hitTest(ptInSuper)

                if let rgb = sampleRenderedPlaceholderPixel(
                    in: hostingView,
                    xPoint: s.windowWidth * 0.15,
                    yFromTopPoint: topChromeH + placeholderHeight * 0.25
                ) {
                    if s.hasSnapshot {
                        try ptkAssert(
                            rgb.b > rgb.r + 25,
                            "Expected NSHostingView rendered placeholder to show blue-tinted snapshot backdrop, got RGB=(\(rgb.r),\(rgb.g),\(rgb.b))"
                        )
                    } else {
                        try ptkAssert(
                            abs(rgb.r - rgb.b) <= 15,
                            "Expected NSHostingView without snapshot to render neutral backdrop, got RGB=(\(rgb.r),\(rgb.g),\(rgb.b))"
                        )
                    }
                }

                if !s.isUnblurred {
                    try ptkAssert(
                        hit != nil,
                        "Expected tap-anywhere hitTest inside placeholder (\(tapX), \(tapY)) to hit hosting hierarchy"
                    )

                    let axMatch = findAXLabelMatch(in: hostingView, target: expectedTitle)
                    if axMatch.found, let rect = axMatch.frame, rect.width > 0 {
                        let localMidX = rect.midX - nsWindow.frame.origin.x
                        let expectedCenterX = s.windowWidth / 2.0
                        try ptkAssert(
                            abs(localMidX - expectedCenterX) <= 24.0,
                            "Expected centered placeholder label around x=\(expectedCenterX), got midX=\(localMidX)"
                        )
                    }

                    placeholder.onExitFullscreen?()
                    try ptkAssert(
                        exitEvents.count == 1 && exitEvents[0].0 == "exit" && exitEvents[0].1 == tab.id,
                        "Expected tap-anywhere callback to emit ('exit', \(tab.id)), got \(exitEvents)"
                    )
                }
            },
            prefix: { s in
                let preFix = PreFixSeparateFullscreenPlaceholder()
                let cornerTap = CGPoint(x: CGFloat(s.tapNormX) * 400.0, y: CGFloat(s.tapNormY) * 300.0)
                let didExit = preFix.handleTap(at: cornerTap)
                try ptkAssert(
                    preFix.hasBlurredSnapshotBackdrop
                        && preFix.exitButtonTitle == "点按以退出全屏幕"
                        && preFix.exitButtonTitle.count == 8
                        && didExit,
                    "Pre-fix placeholder lacked blurred snapshot backdrop, used '\(preFix.headerText)'/'\(preFix.exitButtonTitle)' (!= '点按以退出全屏幕'), and ignored tap at \(cornerTap)"
                )
            }
        )
    }
}
