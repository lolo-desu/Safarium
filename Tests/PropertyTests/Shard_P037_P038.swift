import AppKit
import ApplicationServices
import Foundation
import SwiftUI

// MARK: - Shared Mock Engine & Helpers (Private to avoid symbol collisions)

@MainActor
private final class P037MockEngine: BrowserEngineProtocol {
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

    private let sharedView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    var snapshotProvider: ((BrowserTabHandle) -> NSImage?)?
    var deferSnapshotForHandle: BrowserTabHandle?
    var deferredCompletion: (@MainActor @Sendable (NSImage?) -> Void)?
    var captureSnapshotCallCount: Int = 0
    var destroyedHandles: [BrowserTabHandle] = []

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), sharedView)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        destroyedHandles.append(tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? { sharedView }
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

    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        captureSnapshotCallCount += 1
        if deferSnapshotForHandle == tab {
            deferredCompletion = completion
            return
        }
        completion(snapshotProvider?(tab))
    }
}

@MainActor
private func makeIsolatedAppState(engine: P037MockEngine) -> (AppState, PersistenceManager, URL) {
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p037_p038_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tmpDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    return (appState, persistence, tmpDir)
}

private func makeSolidImage(width: Int, height: Int, r: UInt8 = 255, g: UInt8 = 255, b: UInt8 = 255, a: UInt8 = 255) -> NSImage {
    let w = max(1, width)
    let h = max(1, height)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: w,
        pixelsHigh: h,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return NSImage(size: NSSize(width: w, height: h))
    }
    if let ptr = rep.bitmapData {
        let bpr = rep.bytesPerRow
        let spp = rep.samplesPerPixel
        for y in 0..<h {
            let row = ptr + y * bpr
            for x in 0..<w {
                let px = row + x * spp
                px[0] = r
                px[1] = g
                px[2] = b
                if spp >= 4 { px[3] = a }
            }
        }
    }
    let img = NSImage(size: NSSize(width: w, height: h))
    img.addRepresentation(rep)
    return img
}

/// Exact `<commit>~1` (`7a30381~1`) downscale + `imageHasNonTrivialContent` gate from `AppState.swift`.
private func preFixDownscaleThumbnail(_ image: NSImage, maxWidth: CGFloat = 546, maxHeight: CGFloat = 360) -> NSImage {
    let srcSize = image.size
    guard srcSize.width > 1, srcSize.height > 1 else { return image }
    let scale = min(maxWidth / srcSize.width, maxHeight / srcSize.height, 1.0)
    let targetSize = NSSize(
        width: max(64, round(srcSize.width * scale)),
        height: max(48, round(srcSize.height * scale))
    )
    return NSImage(size: targetSize, flipped: false) { rect in
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: rect,
            from: NSRect(origin: .zero, size: srcSize),
            operation: .copy,
            fraction: 1.0
        )
        return true
    }
}

private func preFixImageHasNonTrivialContent(_ image: NSImage) -> Bool {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff)
    else { return false }
    let w = rep.pixelsWide
    let h = rep.pixelsHigh
    guard w >= 16, h >= 16 else { return false }
    var firstColor: NSColor?
    for gy in 1...4 {
        for gx in 1...4 {
            let x = (w * gx) / 5
            let y = (h * gy) / 5
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if let ref = firstColor {
                let diff = abs(c.redComponent - ref.redComponent)
                    + abs(c.greenComponent - ref.greenComponent)
                    + abs(c.blueComponent - ref.blueComponent)
                if diff > 0.04 {
                    return true
                }
            } else {
                firstColor = c
            }
        }
    }
    return false
}

// MARK: - P038 Case & Toolbar Inspection Helpers

private struct P038ToolbarCase: CustomStringConvertible {
    var layout: TabBarLayoutStyle
    var tabCount: Int
    var isStartPage: Bool
    var canGoBack: Bool
    var canGoForward: Bool
    var isTabOverviewVisible: Bool

    var expectedIsSingleStartPage: Bool {
        isStartPage && tabCount <= 1 && !canGoBack && !canGoForward
    }

    var expectedUsesCompactSingleBackButton: Bool {
        !isTabOverviewVisible && layout == .compact && !canGoForward && !expectedIsSingleStartPage
    }

    var description: String {
        "P038ToolbarCase(layout=\(layout.rawValue), tabs=\(tabCount), startPage=\(isStartPage), back=\(canGoBack), fwd=\(canGoForward), overview=\(isTabOverviewVisible))"
    }
}

@MainActor
private final class P038HostHarness {
    static let shared = P038HostHarness()
    private var window: NSWindow?
    private var didLaunchApp = false

    private func ensureAppLaunched() {
        let app = NSApplication.shared
        if !didLaunchApp {
            app.setActivationPolicy(.accessory)
            if !app.isRunning {
                app.finishLaunching()
            }
            didLaunchApp = true
        }
    }

    func hostAndQueryAXButtons(_ view: SafariToolbarView) -> (foundWindow: Bool, backCount: Int, forwardCount: Int, windowTitle: String) {
        ensureAppLaunched()
        let uniqueTitle = "Safarium-P038-\(UUID().uuidString)"
        let win: NSWindow
        if let existing = window {
            win = existing
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: -10_000, y: -10_000, width: 1280, height: SafariMetrics.Toolbar.height),
                styleMask: [.titled, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            window = w
            win = w
        }

        win.title = uniqueTitle
        let hosting = NSHostingView(rootView: view)
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.frame = NSRect(x: 0, y: 0, width: 1280, height: SafariMetrics.Toolbar.height)
        win.contentView = hosting
        win.orderBack(nil)
        win.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))

        let appAX = AXUIElementCreateApplication(getpid())
        guard let targetWinAX = findAXWindow(in: appAX, title: uniqueTitle) else {
            return (false, 0, 0, uniqueTitle)
        }
        let counts = countBackForwardButtons(in: targetWinAX)
        return (true, counts.backCount, counts.forwardCount, uniqueTitle)
    }

    private func axAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return err == .success ? value : nil
    }

    private func findAXWindow(in appAX: AXUIElement, title: String) -> AXUIElement? {
        if let windows = axAttribute(appAX, kAXWindowsAttribute) as? [AXUIElement] {
            for win in windows {
                if let t = axAttribute(win, kAXTitleAttribute) as? String, t == title {
                    return win
                }
            }
        }
        if let children = axAttribute(appAX, kAXChildrenAttribute) as? [AXUIElement] {
            for child in children {
                if let role = axAttribute(child, kAXRoleAttribute) as? String,
                   role == (kAXWindowRole as String),
                   let t = axAttribute(child, kAXTitleAttribute) as? String,
                   t == title {
                    return child
                }
            }
        }
        return nil
    }

    private func countBackForwardButtons(in root: AXUIElement) -> (backCount: Int, forwardCount: Int) {
        var backCount = 0
        var forwardCount = 0
        var visited = Set<AXUIElement>()
        var stack: [AXUIElement] = [root]

        while let el = stack.popLast() {
            guard visited.insert(el).inserted else { continue }

            if let role = axAttribute(el, kAXRoleAttribute) as? String,
               role == (kAXButtonRole as String) {
                let help = axAttribute(el, kAXHelpAttribute) as? String
                let title = axAttribute(el, kAXTitleAttribute) as? String
                let desc = axAttribute(el, kAXDescriptionAttribute) as? String
                let labels = [help, title, desc].compactMap { $0 }
                if labels.contains(where: { $0.contains("后退") }) {
                    backCount += 1
                } else if labels.contains(where: { $0.contains("前进") }) {
                    forwardCount += 1
                }
            }

            if let children = axAttribute(el, kAXChildrenAttribute) as? [AXUIElement] {
                for child in children {
                    stack.append(child)
                }
            }
        }
        return (backCount, forwardCount)
    }
}

// MARK: - Shard_P037_P038

final class Shard_P037_P038: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        registerP037(into: registry)
        registerP038(into: registry)
    }

    private static func registerP037(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-037",
            propId: "P037",
            title: "CDP thumbnail accepts valid solid white >=16x16 snapshots & closeTab cancels tasks",
            commit: "7a30381",
            trials: 100,
            head: { prng, trial in
                let engine = P037MockEngine()
                let (appState, _, tmpDir) = makeIsolatedAppState(engine: engine)
                defer { try? FileManager.default.removeItem(at: tmpDir) }

                let width = trial == 0 ? 100 : prng.nextInt(in: 16...1600)
                let height = trial == 0 ? 80 : prng.nextInt(in: 16...1200)
                let isWhite = trial == 0 || prng.nextBool(probability: 0.5)
                let r: UInt8 = isWhite ? 255 : UInt8(prng.nextInt(in: 0...255))
                let g: UInt8 = isWhite ? 255 : UInt8(prng.nextInt(in: 0...255))
                let b: UInt8 = isWhite ? 255 : UInt8(prng.nextInt(in: 0...255))
                let snapshot = makeSolidImage(width: width, height: height, r: r, g: g, b: b, a: 255)

                let win = appState.registerWindow(isPrivate: false, initialURL: "https://www.google.com/")
                guard let tab = win.activeTab, let handle = tab.engineHandle else {
                    try ptkFail("Expected active non-StartPage tab with engineHandle")
                }

                engine.snapshotProvider = { requested in
                    requested == handle ? snapshot : nil
                }

                appState.captureThumbnail(for: tab.id, in: win)

                let thumb = appState.tabThumbnails[tab.id]
                try ptkAssert(
                    thumb != nil,
                    "Expected solid (\(r),\(g),\(b)) \(width)x\(height) >=16x16 snapshot to populate appState.tabThumbnails[tab.id]"
                )
                if let thumb {
                    try ptkAssert(
                        thumb.size.width <= 1200 && thumb.size.height <= 800,
                        "Expected downscaled thumbnail <= 1200x800, got \(thumb.size)"
                    )
                }

                // Boundary: sub-16px snapshot must still be rejected
                if trial == 0 {
                    let tinyTab = appState.createTab(in: win, urlString: "https://example.org/tiny", select: false)
                    if let tinyTab, let tinyHandle = tinyTab.engineHandle {
                        let tinyImg = makeSolidImage(width: 15, height: 15, r: 255, g: 255, b: 255)
                        engine.snapshotProvider = { $0 == tinyHandle ? tinyImg : nil }
                        appState.captureThumbnail(for: tinyTab.id, in: win)
                        try ptkAssert(appState.tabThumbnails[tinyTab.id] == nil, "Sub-16x16 snapshot must be rejected")
                        appState.closeTab(tinyTab.id, in: win)
                    }
                }

                // Verify closeTab removes thumbnail & cancels pending capture task
                engine.captureSnapshotCallCount = 0
                appState.scheduleThumbnailCapture(for: tab.id, in: win, delayMs: 12, alsoRefreshLate: true)
                appState.closeTab(tab.id, in: win)

                try ptkAssert(appState.tabThumbnails[tab.id] == nil, "closeTab must remove tabThumbnails[tab.id]")
                try ptkAssert(engine.destroyedHandles.contains(handle), "closeTab must destroy engine handle")

                if trial < 4 || trial % 25 == 0 {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.025))
                    try ptkAssert(
                        engine.captureSnapshotCallCount == 0 && appState.tabThumbnails[tab.id] == nil,
                        "closeTab must cancel scheduled thumbnailCaptureTasks so captureSnapshot is not invoked"
                    )
                }

                // Verify deferred snapshot completion arriving after closeTab does not re-populate thumbnail
                if let tab2 = appState.createTab(in: win, urlString: "https://example.com/deferred", select: true),
                   let handle2 = tab2.engineHandle {
                    engine.deferSnapshotForHandle = handle2
                    appState.captureThumbnail(for: tab2.id, in: win)
                    appState.closeTab(tab2.id, in: win)
                    engine.deferredCompletion?(makeSolidImage(width: 100, height: 80, r: 255, g: 255, b: 255))
                    try ptkAssert(
                        appState.tabThumbnails[tab2.id] == nil,
                        "Late snapshot callback for a closed tab must not repopulate tabThumbnails"
                    )
                }
            },
            prefix: { prng, trial in
                let width = trial == 0 ? 100 : prng.nextInt(in: 16...1200)
                let height = trial == 0 ? 80 : prng.nextInt(in: 16...800)
                let solidWhite = makeSolidImage(width: width, height: height, r: 255, g: 255, b: 255, a: 255)
                let scaled = preFixDownscaleThumbnail(solidWhite, maxWidth: 546, maxHeight: 360)

                // Pre-fix (`7a30381~1`) captureThumbnail gated on `imageHasNonTrivialContent(scaled)`
                // and `closeTab` lacked `thumbnailCaptureTasks` cancellation.
                var preFixStoredThumbnail: NSImage? = nil
                if preFixImageHasNonTrivialContent(scaled) {
                    preFixStoredThumbnail = scaled
                }

                try ptkAssert(
                    preFixStoredThumbnail != nil,
                    "Pre-fix (<commit>~1) imageHasNonTrivialContent rejected solid #FFFFFF \(width)x\(height) snapshot"
                )
            }
        )
    }

    private static func registerP038(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-038",
            propId: "P038",
            title: "Single-tab non-StartPage Compact toolbar single Back button",
            commit: "7a30381",
            trials: 100,
            generate: { prng, trial in
                switch trial {
                case 0:
                    return P038ToolbarCase(layout: .compact, tabCount: 1, isStartPage: false, canGoBack: false, canGoForward: false, isTabOverviewVisible: false)
                case 1:
                    return P038ToolbarCase(layout: .compact, tabCount: 1, isStartPage: true, canGoBack: false, canGoForward: false, isTabOverviewVisible: false)
                case 2:
                    return P038ToolbarCase(layout: .compact, tabCount: 3, isStartPage: false, canGoBack: false, canGoForward: false, isTabOverviewVisible: false)
                case 3:
                    return P038ToolbarCase(layout: .separate, tabCount: 1, isStartPage: false, canGoBack: false, canGoForward: false, isTabOverviewVisible: false)
                case 4:
                    return P038ToolbarCase(layout: .compact, tabCount: 1, isStartPage: false, canGoBack: true, canGoForward: true, isTabOverviewVisible: false)
                default:
                    let layout: TabBarLayoutStyle = prng.nextBool() ? .compact : .separate
                    let tabCount = prng.nextInt(in: 1...5)
                    let isStartPage = prng.nextBool(probability: 0.35)
                    let canGoBack = prng.nextBool(probability: 0.3)
                    let canGoForward = prng.nextBool(probability: 0.25)
                    let isOverview = prng.nextBool(probability: 0.1)
                    return P038ToolbarCase(
                        layout: layout,
                        tabCount: tabCount,
                        isStartPage: isStartPage,
                        canGoBack: canGoBack,
                        canGoForward: canGoForward,
                        isTabOverviewVisible: isOverview
                    )
                }
            },
            shrink: { c in
                var out: [P038ToolbarCase] = []
                if c.tabCount > 1 {
                    var copy = c; copy.tabCount = 1; out.append(copy)
                }
                if c.isStartPage {
                    var copy = c; copy.isStartPage = false; out.append(copy)
                }
                if c.canGoForward {
                    var copy = c; copy.canGoForward = false; out.append(copy)
                }
                if c.canGoBack {
                    var copy = c; copy.canGoBack = false; out.append(copy)
                }
                if c.isTabOverviewVisible {
                    var copy = c; copy.isTabOverviewVisible = false; out.append(copy)
                }
                return out
            },
            head: { c in
                let engine = P037MockEngine()
                let (appState, _, tmpDir) = makeIsolatedAppState(engine: engine)
                defer { try? FileManager.default.removeItem(at: tmpDir) }

                appState.settingsStore.settings.tabBarLayout = c.layout
                appState.settingsStore.settings.toolbarConfig = .safariDefault

                let win = appState.registerWindow(
                    isPrivate: false,
                    initialURL: c.isStartPage ? SafariumURL.startPage : "https://example.com/tab0"
                )
                var tabs: [TabItem] = []
                tabs.reserveCapacity(c.tabCount)
                var first = win.tabs[0]
                first.canGoBack = c.canGoBack
                first.canGoForward = c.canGoForward
                tabs.append(first)
                for i in 1..<c.tabCount {
                    tabs.append(TabItem(
                        engineHandle: BrowserTabHandle(),
                        urlString: "https://example.com/tab\(i)",
                        title: "Tab \(i)"
                    ))
                }
                win.tabs = tabs
                win.activeTabId = first.id
                win.isTabOverviewVisible = c.isTabOverviewVisible

                let toolbar = SafariToolbarView(appState: appState, windowState: win)
                let ax = P038HostHarness.shared.hostAndQueryAXButtons(toolbar)

                let expectedSingleBack = c.expectedUsesCompactSingleBackButton
                let expectedBackCount = 1
                let expectedForwardCount = expectedSingleBack ? 0 : 1

                try ptkAssert(
                    ax.foundWindow,
                    "AX window '\(ax.windowTitle)' not found in AXUIElementCreateApplication(getpid()) for \(c)"
                )
                try ptkAssert(
                    ax.backCount == expectedBackCount && ax.forwardCount == expectedForwardCount,
                    "Expected AX Back=\(expectedBackCount), Forward=\(expectedForwardCount), got Back=\(ax.backCount), Forward=\(ax.forwardCount) for \(c)"
                )
            },
            prefix: { c in
                // Pre-fix (`7a30381~1`) predicate: `settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1 && !canGoForward`
                // This wrongly shows dual `[<|>]` pill on a 1-tab non-StartPage webpage in Compact mode.
                let preFixUsesSingleBack = (c.layout == .compact && c.tabCount > 1 && !c.canGoForward)
                try ptkAssert(
                    preFixUsesSingleBack == c.expectedUsesCompactSingleBackButton,
                    "Pre-fix (<commit>~1) showed dual [<|>] pill (singleBack=\(preFixUsesSingleBack)) instead of single Back (\(c.expectedUsesCompactSingleBackButton)) for \(c)"
                )
            }
        )
    }
}
