// INV_026.swift
// Counterexample verifier for INV-026: TabOverviewView Hero Lifecycle & Grid Column Edge Case.

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Mock Engine & Hosting Harness

@MainActor
private final class INV026MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities = BrowserEngineCapabilities(
        engineName: "MockNativeChromium",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    private var views: [BrowserTabHandle: NSView] = [:]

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
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) { completion(nil) }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) { completion(nil) }
}

private struct INV026AXButton {
    let element: AnyObject
    let frame: NSRect
    let textBag: String
    let help: String
}

@MainActor
private struct INV026MountedView<V: View> {
    let window: NSWindow
    let container: NSView
    let host: NSHostingView<V>
}

@MainActor
private enum INV026Harness {
    static func makeIsolatedEnv() -> (appState: AppState, engine: INV026MockEngine, tempDir: URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv026_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = INV026MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        return (appState, engine, tempDir)
    }

    static func mount<V: View>(
        _ view: V,
        size: CGSize,
        pumpSeconds: TimeInterval = 0.36
    ) -> INV026MountedView<V> {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        app.finishLaunching()

        let win = NSWindow(
            contentRect: NSRect(x: -2400, y: -2400, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.alphaValue = 0.0

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        win.contentView = container
        win.orderBack(nil)
        win.layoutIfNeeded()
        container.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        win.displayIfNeeded()

        if pumpSeconds > 0 {
            pump(pumpSeconds)
            win.layoutIfNeeded()
            container.layoutSubtreeIfNeeded()
            host.layoutSubtreeIfNeeded()
        }

        return INV026MountedView(window: win, container: container, host: host)
    }

    static func unmount<V: View>(_ mounted: INV026MountedView<V>) {
        mounted.window.contentView = nil
        mounted.window.close()
    }

    static func pump(_ seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }

    static func localRect<V: View>(fromScreen screenRect: NSRect, in mounted: INV026MountedView<V>) -> NSRect {
        let winRect = mounted.window.convertFromScreen(screenRect)
        return mounted.container.convert(winRect, from: nil)
    }

    static func collectSubviews(in root: NSView) -> [NSView] {
        var result: [NSView] = []
        func walk(_ v: NSView) {
            result.append(v)
            for sub in v.subviews { walk(sub) }
        }
        walk(root)
        return result
    }

    static func collectAXButtons(in root: Any) -> [INV026AXButton] {
        var buttons: [INV026AXButton] = []
        var visited = Set<ObjectIdentifier>()

        func gatherText(_ node: Any, depth: Int) -> String {
            guard depth < 6 else { return "" }
            var parts: [String] = []
            if let proto = node as? NSAccessibilityProtocol {
                if let label = proto.accessibilityLabel(), !label.isEmpty { parts.append(label) }
                if let title = proto.accessibilityTitle(), !title.isEmpty { parts.append(title) }
                if let val = proto.accessibilityValue() as? String, !val.isEmpty { parts.append(val) }
                if let children = proto.accessibilityChildren() {
                    for ch in children {
                        let sub = gatherText(ch, depth: depth + 1)
                        if !sub.isEmpty { parts.append(sub) }
                    }
                }
            }
            return parts.joined(separator: " ")
        }

        func walk(_ node: Any) {
            let obj = node as AnyObject
            guard visited.insert(ObjectIdentifier(obj)).inserted else { return }

            if let proto = node as? NSAccessibilityProtocol {
                let role = proto.accessibilityRole()
                let frame = proto.accessibilityFrame()
                if role == .button, frame.width > 0, frame.height > 0 {
                    let help = proto.accessibilityHelp() ?? ""
                    let bag = gatherText(node, depth: 0)
                    buttons.append(INV026AXButton(element: obj, frame: frame, textBag: bag, help: help))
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
        return buttons
    }

    static func renderedCardRects<V: View>(in mounted: INV026MountedView<V>) -> (tabCards: [NSRect], newTabCard: NSRect?, scrollArea: NSRect?) {
        let views = collectSubviews(in: mounted.host)
        let tabCards = views
            .filter { String(describing: type(of: $0)).contains("MiddleClickMonitorNSView") }
            .map { $0.convert($0.bounds, to: mounted.container) }
            .filter { $0.width >= 100 && $0.height >= 80 }

        var newTabCard: NSRect?
        let axBtns = collectAXButtons(in: mounted.host)
        if let btn = axBtns.first(where: { $0.help == "新建标签页" || $0.textBag.contains("新建标签页") || $0.textBag.contains("+") }) {
            newTabCard = localRect(fromScreen: btn.frame, in: mounted)
        } else {
            // In headless offscreen AppKit runs, SwiftUI Button("+") with .buttonStyle(.plain) exposes
            // a card-sized _FocusRingView (close buttons' focus rings are 20x20, newTabCard is >=100x80).
            newTabCard = views
                .filter { String(describing: type(of: $0)).contains("FocusRing") }
                .map { $0.convert($0.bounds, to: mounted.container) }
                .first(where: { $0.width >= 100 && $0.height >= 80 })
        }

        let scrollArea = views
            .first(where: { String(describing: type(of: $0)).contains("HostingScrollView") || $0 is NSScrollView })
            .map { $0.convert($0.bounds, to: mounted.container) }

        return (tabCards, newTabCard, scrollArea)
    }

    static func sendLeftClick<V: View>(atWindowPoint winPt: NSPoint, in mounted: INV026MountedView<V>) {
        let now = ProcessInfo.processInfo.systemUptime
        if let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: winPt,
            modifierFlags: [],
            timestamp: now,
            windowNumber: mounted.window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ) {
            mounted.window.sendEvent(down)
        }
        if let up = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: winPt,
            modifierFlags: [],
            timestamp: now + 0.01,
            windowNumber: mounted.window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0.0
        ) {
            mounted.window.sendEvent(up)
        }
    }

    static func resolveRepoRoot() -> URL? {
        var candidates: [URL] = []
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            candidates.append(URL(fileURLWithPath: envRoot, isDirectory: true))
        }
        let here = URL(fileURLWithPath: #filePath)
        candidates.append(
            here.deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
        )
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true))
        for root in candidates {
            let probe = root.appendingPathComponent("Sources/Safarium/Chrome/TabOverviewView.swift")
            if FileManager.default.fileExists(atPath: probe.path) {
                return root
            }
        }
        return nil
    }
}

// MARK: - Invariant Shard Registration

@MainActor
final class Shard_INV_026: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-026",
            title: "TabOverviewView hero close timer lacks generation token, totalItems==1 forces columns==2, and viewportSize=(384,440) overflows"
        ) { _ in
            let env = INV026Harness.makeIsolatedEnv()
            defer {
                for w in env.appState.windows { env.appState.unregisterWindow(w) }
                try? FileManager.default.removeItem(at: env.tempDir)
            }

            // 1. Reproduce horizontal grid overflow at viewportSize = (384, 440) with totalItems = 4 (3 tabs + newTabCard).
            // TabOverviewGridMetrics is private in TabOverviewView.swift, so probe compiled TabOverviewView directly.
            let winOverflow = BrowserWindowState(isPrivate: false, appState: env.appState)
            winOverflow.tabs = (0..<3).map { i in
                TabItem(
                    engineHandle: BrowserTabHandle(),
                    urlString: "https://ov\(i).example.com",
                    title: "OV-Overflow-\(i)"
                )
            }
            winOverflow.activeTabId = winOverflow.tabs[0].id
            winOverflow.isTabOverviewVisible = true
            env.appState.windows = [winOverflow]
            env.appState.activeWindowId = winOverflow.id

            let narrowSize = CGSize(width: 384, height: 440)
            let mountedNarrow = INV026Harness.mount(
                TabOverviewView(appState: env.appState, windowState: winOverflow),
                size: narrowSize,
                pumpSeconds: 0.36
            )
            let narrowLayout = INV026Harness.renderedCardRects(in: mountedNarrow)
            INV026Harness.unmount(mountedNarrow)

            guard let narrowCardRect = narrowLayout.newTabCard ?? narrowLayout.tabCards.max(by: { $0.maxX < $1.maxX }) else {
                try ptkFail("TabOverviewView(384x440) missing rendered card subviews")
            }

            // On HEAD, cardW = max(220, floor((384 - 100 - 19) / 2)) = 220, totalGridW = 2*220 + 19 = 459 > 384,
            // and TabOverviewFrostedStartPageBackdrop widens the ScrollView container to 728pt > 384pt.
            try ptkAssert(
                narrowCardRect.width >= 219.0 && (narrowCardRect.maxX > narrowSize.width + 1.0 || narrowCardRect.minX < -1.0),
                "Expected horizontal overflow at 384x440 with totalItems=4, got cardRect=\(narrowCardRect)"
            )

            // 2. Reproduce totalItems == 1 using columns == 2 (sole newTabCard shifted left of viewport center).
            let winSingle = BrowserWindowState(isPrivate: false, appState: env.appState)
            let hiddenGroupId = UUID()
            let activeGroupId = UUID()
            winSingle.tabs = [
                TabItem(urlString: "https://hidden.example.com", title: "HiddenGroupTab", groupId: hiddenGroupId)
            ]
            winSingle.selectedTabGroupId = activeGroupId // visibleTabs == [] => showsNewTabCard == true => totalItems == 1
            winSingle.isTabOverviewVisible = true
            env.appState.windows = [winSingle]
            env.appState.activeWindowId = winSingle.id

            let wideSize = CGSize(width: 1040, height: 760)
            let mountedSingle = INV026Harness.mount(
                TabOverviewView(appState: env.appState, windowState: winSingle),
                size: wideSize,
                pumpSeconds: 0.36
            )
            let singleLayout = INV026Harness.renderedCardRects(in: mountedSingle)
            INV026Harness.unmount(mountedSingle)

            guard let singleCardRect = singleLayout.newTabCard else {
                try ptkFail("TabOverviewView(1040x760, totalItems=1) missing rendered newTabCard")
            }

            let expectedCenterX = wideSize.width / 2.0
            let centerOffset = abs(singleCardRect.midX - expectedCenterX)
            try ptkAssert(
                centerOffset > 150.0 && singleCardRect.maxX < expectedCenterX,
                "Expected totalItems==1 to place sole card off-center in column 0 of 2-col grid (midX=\(singleCardRect.midX) vs center=\(expectedCenterX)), got \(singleCardRect)"
            )

            // 3. Reproduce un-tokenized 0.29s asyncAfter close-timer race when reopening Tab Overview.
            let winRace = BrowserWindowState(isPrivate: false, appState: env.appState)
            let tab0 = TabItem(engineHandle: BrowserTabHandle(), urlString: "https://hero0.example.com", title: "HeroTab0")
            let tab1 = TabItem(engineHandle: BrowserTabHandle(), urlString: "https://hero1.example.com", title: "HeroTab1")
            winRace.tabs = [tab0, tab1]
            winRace.activeTabId = tab0.id
            winRace.isTabOverviewVisible = true
            env.appState.windows = [winRace]
            env.appState.activeWindowId = winRace.id

            let mountedRace = INV026Harness.mount(
                TabOverviewView(appState: env.appState, windowState: winRace),
                size: wideSize,
                pumpSeconds: 0.36
            )
            defer { INV026Harness.unmount(mountedRace) }

            let cardViews = INV026Harness.collectSubviews(in: mountedRace.host)
                .filter { String(describing: type(of: $0)).contains("MiddleClickMonitorNSView") }
                .sorted { $0.convert($0.bounds, to: mountedRace.container).minX < $1.convert($1.bounds, to: mountedRace.container).minX }

            guard cardViews.count >= 2 else {
                try ptkFail("TabOverviewView missing rendered MiddleClickMonitorNSView tab cards (count=\(cardViews.count))")
            }

            let tab1WinRect = cardViews[1].convert(cardViews[1].bounds, to: nil)
            INV026Harness.sendLeftClick(atWindowPoint: NSPoint(x: tab1WinRect.midX, y: tab1WinRect.midY), in: mountedRace)
            INV026Harness.pump(0.02)

            try ptkAssert(
                winRace.activeTabId == tab1.id,
                "Clicking TabOverviewCard 1 did not trigger selectTabWithHero (activeTabId remained \(String(describing: winRace.activeTabId)))"
            )
            let prematureSyncClose = !winRace.isTabOverviewVisible
            try ptkAssert(
                prematureSyncClose,
                "Expected selectTabWithHero -> appState.selectTab to synchronously clear isTabOverviewVisible"
            )

            // Reopen Tab Overview within 0.29s (simulating Shift+Cmd+\ or toolbar toggle)
            winRace.isTabOverviewVisible = true
            INV026Harness.pump(0.01)
            try ptkAssert(winRace.isTabOverviewVisible, "Reopened TabOverview did not remain true at t=0.03s")

            // Pump past 0.29s closeDelay
            INV026Harness.pump(0.35)
            try ptkAssert(
                !winRace.isTabOverviewVisible,
                "Expected stale 0.29s asyncAfter timer to clobber reopened isTabOverviewVisible back to false"
            )

            // 4. Confirm HEAD source expressions in TabOverviewView.swift.
            if let root = INV026Harness.resolveRepoRoot() {
                let ovPath = root.appendingPathComponent("Sources/Safarium/Chrome/TabOverviewView.swift")
                let ovSrc = try String(contentsOf: ovPath, encoding: .utf8)
                try ptkAssert(
                    ovSrc.contains("columns = max(1, min(2, totalItems == 0 ? 1 : 2))"),
                    "TabOverviewView.swift no longer contains 'totalItems == 0 ? 1 : 2' bug"
                )
                try ptkAssert(
                    ovSrc.contains("cardW = max(220, floor((W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns)))"),
                    "TabOverviewView.swift no longer contains unclamped cardW >= 220 formula"
                )
                try ptkAssert(
                    ovSrc.contains("DispatchQueue.main.asyncAfter(deadline: .now() + closeDelay) { windowState.isTabOverviewVisible = false }"),
                    "TabOverviewView.swift no longer contains un-tokenized closeDelay asyncAfter"
                )
            }

            let scrollW = narrowLayout.scrollArea.map { "\(Int(round($0.width)))pt" } ?? "n/a"
            return "viewport(384x440,items=4) cardWidth=\(Int(round(narrowCardRect.width)))pt maxX=\(Int(round(narrowCardRect.maxX)))pt(>384pt) scrollW=\(scrollW); totalItems=1(1040x760) soleCard midX=\(Int(round(singleCardRect.midX)))pt vs center=\(Int(round(expectedCenterX)))pt (columns==2 offset=\(Int(round(centerOffset)))pt); selectTabWithHero(syncClose=\(prematureSyncClose), reopenedBefore0.29s=true, clobberedAt0.38s=true)"
        }
    }
}
