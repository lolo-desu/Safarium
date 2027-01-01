import AppKit
import ApplicationServices
import Combine
import Foundation
import SwiftUI

// MARK: - Isolated Test Doubles & Helpers (File-Scoped)

@MainActor
private final class MockBrowserEngine_P077_P078: BrowserEngineProtocol {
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

@MainActor
private func makeIsolatedAppState_P077_P078() -> (appState: AppState, engine: MockBrowserEngine_P077_P078, persistence: PersistenceManager, tempDir: URL) {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p077_p078_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let engine = MockBrowserEngine_P077_P078()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    return (appState, engine, persistence, tempDir)
}

// MARK: - P077 Hosting & Accessibility Hit-Testing Harness

private struct AXButtonSnapshot {
    let element: AXUIElement
    let frame: NSRect
    let textBag: String
    let help: String
}

private struct AXTextSnapshot {
    let frame: NSRect
    let text: String
}

@MainActor
private final class P077HostHarness {
    static let shared = P077HostHarness()
    private var window: NSWindow?
    private var didCallFinishLaunching = false
    private let windowTitle = "P077Host-\(UUID().uuidString)"

    func mount<V: View>(
        _ view: V,
        size: CGSize,
        pumpSeconds: TimeInterval = 0.025
    ) -> (window: NSWindow, container: NSView, host: NSHostingView<AnyView>, axWindows: [AXUIElement]) {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        if !didCallFinishLaunching && !NSRunningApplication.current.isFinishedLaunching {
            didCallFinishLaunching = true
            app.finishLaunching()
        }

        let win: NSWindow
        if let existing = window {
            win = existing
            win.title = windowTitle
            win.setFrame(NSRect(x: 120, y: 120, width: size.width, height: size.height), display: false)
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: 120, y: 120, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.title = windowTitle
            w.isReleasedWhenClosed = false
            w.alphaValue = 0.01
            window = w
            win = w
        }

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let host = NSHostingView(rootView: AnyView(view.coordinateSpace(name: "SafariWindowRoot")))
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
        RunLoop.main.run(until: Date(timeIntervalSinceNow: pumpSeconds))

        let axApp = AXUIElementCreateApplication(getpid())
        var axWins: CFTypeRef?
        var winList: [AXUIElement] = []
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &axWins) == .success,
           let list = axWins as? [AXUIElement] {
            let matching = list.filter { axWin in
                var titleRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef) == .success,
                   let t = titleRef as? String, t == windowTitle {
                    return true
                }
                return false
            }
            if !matching.isEmpty {
                winList = matching
            } else {
                winList = list.filter { axWin in
                    var posRef: CFTypeRef?
                    var pos = CGPoint.zero
                    if AXUIElementCopyAttributeValue(axWin, kAXPositionAttribute as CFString, &posRef) == .success,
                       let pv = posRef, CFGetTypeID(pv) == AXValueGetTypeID() {
                        AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
                    }
                    return pos.x >= 0 && pos.y >= 0
                }
            }
            for axWin in winList {
                var axCh: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(axWin, kAXChildrenAttribute as CFString, &axCh)
            }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
        win.layoutIfNeeded()
        container.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        return (win, container, host, winList)
    }

    func unmount() {
        window?.orderOut(nil)
        window?.contentView = nil
    }

    func collectAXElements(in axWindows: [AXUIElement]) -> (buttons: [AXButtonSnapshot], texts: [AXTextSnapshot]) {
        var rawButtons: [AXButtonSnapshot] = []
        var texts: [AXTextSnapshot] = []
        var visited = Set<CFHashCode>()

        func stringAttr(_ el: AXUIElement, _ key: String) -> String? {
            var val: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, key as CFString, &val) == .success else { return nil }
            if let s = val as? String, !s.isEmpty { return s }
            if let attr = val as? NSAttributedString, !attr.string.isEmpty { return attr.string }
            return nil
        }

        func frameAttr(_ el: AXUIElement) -> NSRect {
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            var pos = CGPoint.zero
            var sz = CGSize.zero
            if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
               let pv = posRef, CFGetTypeID(pv) == AXValueGetTypeID() {
                AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
            }
            if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
               let sv = sizeRef, CFGetTypeID(sv) == AXValueGetTypeID() {
                AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            }
            return NSRect(origin: pos, size: sz)
        }

        func childrenAttr(_ el: AXUIElement) -> [AXUIElement] {
            var chRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
                  let arr = chRef as? [AXUIElement] else { return [] }
            return arr
        }

        func gatherText(_ el: AXUIElement, depth: Int) -> String {
            guard depth < 12 else { return "" }
            var parts: [String] = []
            if let d = stringAttr(el, kAXDescriptionAttribute) { parts.append(d) }
            if let t = stringAttr(el, kAXTitleAttribute) { parts.append(t) }
            if let v = stringAttr(el, kAXValueAttribute) { parts.append(v) }
            for ch in childrenAttr(el) {
                let sub = gatherText(ch, depth: depth + 1)
                if !sub.isEmpty { parts.append(sub) }
            }
            return parts.joined(separator: " ")
        }

        func walk(_ el: AXUIElement, depth: Int) {
            guard depth < 18 else { return }
            let h = CFHash(el)
            guard visited.insert(h).inserted else { return }

            let role = stringAttr(el, kAXRoleAttribute) ?? ""
            let frame = frameAttr(el)
            if role == kAXButtonRole, frame.width > 0, frame.height > 0 {
                let help = stringAttr(el, kAXHelpAttribute) ?? ""
                let bag = gatherText(el, depth: 0)
                rawButtons.append(AXButtonSnapshot(element: el, frame: frame, textBag: bag, help: help))
            } else if role == kAXStaticTextRole, frame.width > 0, frame.height > 0 {
                let bag = gatherText(el, depth: 0)
                if !bag.isEmpty {
                    texts.append(AXTextSnapshot(frame: frame, text: bag))
                }
            }
            for ch in childrenAttr(el) {
                walk(ch, depth: depth + 1)
            }
        }

        for axWin in axWindows {
            walk(axWin, depth: 0)
        }
        let buttons = rawButtons.map { btn in
            let expanded = btn.frame.insetBy(dx: -2.0, dy: -2.0)
            let enclosedTexts = texts
                .filter { expanded.contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) }
                .map(\.text)
            let combinedBag = ([btn.textBag] + enclosedTexts).filter { !$0.isEmpty }.joined(separator: " ")
            return AXButtonSnapshot(element: btn.element, frame: btn.frame, textBag: combinedBag, help: btn.help)
        }
        return (buttons, texts)
    }

    func containerPoint(fromCGScreen cgPt: NSPoint, window: NSWindow, container: NSView) -> NSPoint {
        let primaryScreenH = NSScreen.screens.first?.frame.height ?? 1080.0
        let nsScreenPt = NSPoint(x: cgPt.x, y: primaryScreenH - cgPt.y)
        let winPt = window.convertPoint(fromScreen: nsScreenPt)
        return container.convert(winPt, from: nil)
    }

    func isAXElement(_ hit: AXUIElement, insideOrEqualTo target: AXUIElement) -> Bool {
        var current: AXUIElement? = hit
        for _ in 0..<10 {
            guard let cur = current else { break }
            if CFEqual(cur, target) { return true }
            var parentRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &parentRef) == .success,
                  let parent = parentRef else { break }
            current = (parent as! AXUIElement)
        }
        return false
    }

    func hasPressAction(_ element: AXUIElement) -> Bool {
        var namesRef: CFArray?
        guard AXUIElementCopyActionNames(element, &namesRef) == .success,
              let names = namesRef as? [String] else { return false }
        return names.contains(kAXPressAction)
    }

    func sendClick(in window: NSWindow, at localPt: NSPoint) {
        let winNumber = window.windowNumber
        if let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: localPt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: winNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ) {
            window.sendEvent(down)
        }
        if let up = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: localPt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.001,
            windowNumber: winNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0.0
        ) {
            window.sendEvent(up)
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }

    func verifyTransparentInteriorHits(
        button: AXButtonSnapshot,
        sampleCGPoints: [NSPoint],
        window: NSWindow,
        container: NSView,
        host: NSHostingView<AnyView>,
        label: String
    ) throws {
        try ptkAssert(hasPressAction(button.element), "\(label): AXButton missing kAXPressAction")

        let axApp = AXUIElementCreateApplication(getpid())
        var centerEl: AXUIElement?
        let centerErr = AXUIElementCopyElementAtPosition(axApp, Float(button.frame.midX), Float(button.frame.midY), &centerEl)
        let axHitTestActive = (centerErr == .success && centerEl != nil)

        for cgPt in sampleCGPoints {
            let localPt = containerPoint(fromCGScreen: cgPt, window: window, container: container)
            let viewHit = host.hitTest(localPt)
            try ptkAssert(
                viewHit != nil && viewHit!.isDescendant(of: host),
                "\(label): hitTest fell through to nil/outside host at local=\(localPt) cgScreen=\(cgPt) within card frame \(button.frame)"
            )
            if axHitTestActive {
                var hitEl: AXUIElement?
                let err = AXUIElementCopyElementAtPosition(axApp, Float(cgPt.x), Float(cgPt.y), &hitEl)
                try ptkAssert(
                    err == .success && hitEl != nil && isAXElement(hitEl!, insideOrEqualTo: button.element),
                    "\(label): AXUIElementCopyElementAtPosition at transparent interior point \(cgPt) fell through card button \(button.frame) (err=\(err.rawValue))"
                )
            }
        }
    }
}

/// Pre-fix (`564af82~1`) card lacking `.contentShape(Rectangle())` over transparent padding.
private struct PreFixUnshapedCardView_P077: View {
    let title: String
    let width: CGFloat
    let height: CGFloat
    let onPress: () -> Void

    var body: some View {
        Button(action: onPress) {
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor)
                    .frame(width: 40, height: 40)
                Text(title)
                    .font(.system(size: 12))
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(width: width, height: height, alignment: .topLeading)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - P078 Pre-Fix Model & Snapshot Helpers

/// Pre-fix (`cb61f0c~1`) separate-space fullscreen state model:
/// kept WebContents hidden (`shouldHide == true`) for the entire `active == true` interval.
private struct PreFixSeparateFullscreenState_P078 {
    var separateFullscreenTabIds: Set<UUID> = []

    mutating func handleNotification(tabId: UUID, active: Bool) {
        if active {
            separateFullscreenTabIds.insert(tabId)
        } else {
            separateFullscreenTabIds.remove(tabId)
        }
    }

    func shouldHideWebContents(activeTabId: UUID?) -> Bool {
        activeTabId.map { separateFullscreenTabIds.contains($0) } ?? false
    }
}

private func makeTinySnapshotImage(width: Int = 64, height: Int = 48) -> NSImage {
    let img = NSImage(size: NSSize(width: width, height: height))
    img.lockFocus()
    NSColor.systemBlue.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    img.unlockFocus()
    return img
}

@MainActor
private func applySeparateFullscreenUpdate(
    to windowState: BrowserWindowState,
    tabId: UUID,
    active: Bool,
    unblurred: Bool,
    revealViewport: Bool,
    snapshot: NSImage?
) {
    if active {
        windowState.separateFullscreenTabIds.insert(tabId)
        if unblurred {
            windowState.unblurredSeparateFullscreenTabIds.insert(tabId)
        } else {
            windowState.unblurredSeparateFullscreenTabIds.remove(tabId)
        }
        if revealViewport {
            windowState.revealViewportSeparateFullscreenTabIds.insert(tabId)
        } else {
            windowState.revealViewportSeparateFullscreenTabIds.remove(tabId)
        }
        if let snapshot {
            windowState.separateFullscreenSnapshots[tabId] = snapshot
        }
    } else {
        windowState.separateFullscreenTabIds.remove(tabId)
        windowState.unblurredSeparateFullscreenTabIds.remove(tabId)
        windowState.revealViewportSeparateFullscreenTabIds.remove(tabId)
        windowState.separateFullscreenSnapshots.removeValue(forKey: tabId)
    }
}

// MARK: - Shard_P077_P078

@MainActor
public final class Shard_P077_P078: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP077(into: registry)
        registerP078(into: registry)
    }

    private static func registerP077(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-077",
            propId: "P077",
            title: "Full-card contentShape hit-testing across Start Page, Sidebar, Tab Overview, & Settings",
            commit: "564af82",
            head: { prng, trial in
                let env = makeIsolatedAppState_P077_P078()
                let harness = P077HostHarness.shared
                defer {
                    harness.unmount()
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let winState = env.appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                defer { env.appState.unregisterWindow(winState) }

                // 1. TabsSettingsPane -> TabLayoutPreviewCard ("单独", "紧凑", "垂直")
                do {
                    env.appState.settingsStore.settings.tabBarLayout = prng.nextBool() ? .compact : .separate
                    let settingsPane = TabsSettingsPane(appState: env.appState, settingsStore: env.appState.settingsStore)
                    let paneSize = CGSize(width: SafariMetrics.Settings.windowWidth, height: SafariMetrics.Settings.tabsHeight)
                    let (w, c, host, axWindows) = harness.mount(settingsPane, size: paneSize)
                    let ax = harness.collectAXElements(in: axWindows)

                    for title in ["单独", "紧凑", "垂直"] {
                        guard let btn = ax.buttons.first(where: { $0.textBag.contains(title) }) else {
                            try ptkFail("TabsSettingsPane missing TabLayoutPreviewCard button '\(title)' (found=\(ax.buttons.map(\.textBag)))")
                        }
                        try ptkAssert(
                            btn.frame.width >= 72.0 && btn.frame.height >= 68.0,
                            "TabLayoutPreviewCard '\(title)' frame too small: \(btn.frame)"
                        )
                        // Bottom-left & bottom-right transparent corners beside centered short title text (CG top-down coordinates)
                        let leftPadX = btn.frame.minX + CGFloat(prng.nextDouble(in: 3.0...10.0))
                        let rightPadX = btn.frame.maxX - CGFloat(prng.nextDouble(in: 3.0...10.0))
                        let bottomPadY = btn.frame.maxY - CGFloat(prng.nextDouble(in: 3.0...10.0))
                        try harness.verifyTransparentInteriorHits(
                            button: btn,
                            sampleCGPoints: [
                                NSPoint(x: leftPadX, y: bottomPadY),
                                NSPoint(x: rightPadX, y: bottomPadY),
                            ],
                            window: w,
                            container: c,
                            host: host,
                            label: "TabsSettingsPane.TabLayoutPreviewCard('\(title)')"
                        )
                    }
                }

                // 2. Sidebar ReadingListView -> ReadingListRow & filter pills
                do {
                    let shortTitle = "A\(trial % 10)"
                    env.appState.readingList = [
                        ReadingListItem(title: shortTitle, urlString: "https://a.ex", summary: "")
                    ]
                    let rlView = ReadingListView(appState: env.appState, windowState: winState)
                    let sidebarW = SafariMetrics.Sidebar.defaultWidth + CGFloat(prng.nextInt(in: 0...40))
                    let (w, c, host, axWindows) = harness.mount(rlView, size: CGSize(width: sidebarW, height: 480))
                    let ax = harness.collectAXElements(in: axWindows)

                    guard let rowBtn = ax.buttons.first(where: { $0.textBag.contains(shortTitle) }) else {
                        try ptkFail("ReadingListView missing ReadingListRow button for '\(shortTitle)' (found=\(ax.buttons.map(\.textBag)))")
                    }
                    try ptkAssert(
                        rowBtn.frame.width >= sidebarW - 44.0,
                        "ReadingListRow button should span row width (got \(rowBtn.frame.width) for sidebarW=\(sidebarW))"
                    )
                    // Trailing transparent whitespace away from 20pt icon & short title/domain
                    let trailingPts = [
                        NSPoint(
                            x: rowBtn.frame.maxX - CGFloat(prng.nextDouble(in: 8.0...28.0)),
                            y: rowBtn.frame.minY + CGFloat(prng.nextDouble(in: 8.0...max(9.0, rowBtn.frame.height - 8.0)))
                        ),
                        NSPoint(
                            x: rowBtn.frame.maxX - CGFloat(prng.nextDouble(in: 32.0...56.0)),
                            y: rowBtn.frame.midY
                        ),
                    ]
                    try harness.verifyTransparentInteriorHits(
                        button: rowBtn,
                        sampleCGPoints: trailingPts,
                        window: w,
                        container: c,
                        host: host,
                        label: "ReadingListView.ReadingListRow"
                    )

                    guard let allPill = ax.buttons.first(where: { $0.textBag.contains("全部") }) else {
                        try ptkFail("ReadingListView missing '全部' filter pill button")
                    }
                    let edgePts = [
                        NSPoint(x: allPill.frame.minX + CGFloat(prng.nextDouble(in: 4.0...12.0)), y: allPill.frame.midY),
                        NSPoint(x: allPill.frame.maxX - CGFloat(prng.nextDouble(in: 4.0...12.0)), y: allPill.frame.midY),
                    ]
                    try harness.verifyTransparentInteriorHits(
                        button: allPill,
                        sampleCGPoints: edgePts,
                        window: w,
                        container: c,
                        host: host,
                        label: "ReadingListView.FilterPill"
                    )
                }

                // 3. StartPageView -> FavoriteTileView, FrequentlyVisitedCard, StartPageReadingListCard, RecentlyClosedRowCard, Edit button
                do {
                    let favTitle = "F"
                    let freqTitle = "Q"
                    let readTitle = "R"
                    let closedTitle = "C"

                    env.appState.bookmarks = [
                        BookmarkItem.folder(
                            title: "个人收藏",
                            children: [BookmarkItem.favorite(title: favTitle, urlString: "https://f.ex")]
                        )
                    ]
                    env.appState.history = [
                        HistoryEntry(title: freqTitle, urlString: "https://q.ex", domain: "q.ex", visitCount: 9)
                    ]
                    env.appState.readingList = [
                        ReadingListItem(title: readTitle, urlString: "https://r.ex", summary: "")
                    ]
                    env.appState.recentlyClosedTabs = [
                        ClosedTabRecord(urlString: "https://c.ex", title: closedTitle)
                    ]
                    env.appState.settingsStore.startPageConfig = StartPageConfig(
                        sectionOrder: [.favorites, .recentlyClosed, .frequentlyVisited, .readingList, .privacyReport],
                        enabledSections: [.favorites, .recentlyClosed, .frequentlyVisited, .readingList],
                        backgroundPreset: .minimalSystem,
                        showBackgroundImage: false
                    )

                    let startView = StartPageView(appState: env.appState, windowState: winState)
                    let spW: CGFloat = CGFloat(prng.nextInt(in: 980...1160))
                    let spH: CGFloat = 920
                    let (w, c, host, axWindows) = harness.mount(startView, size: CGSize(width: spW, height: spH))
                    let ax = harness.collectAXElements(in: axWindows)

                    // FavoriteTileView: entire VStack (icon + gap + title + transparent bottom/side margins)
                    guard let favBtn = ax.buttons.first(where: { $0.frame.width >= 68 && $0.frame.width <= 76 && $0.textBag.contains(favTitle) }) else {
                        try ptkFail("StartPageView missing FavoriteTileView button '\(favTitle)'")
                    }
                    try ptkAssert(
                        favBtn.frame.height >= SafariMetrics.StartPage.favoriteTileTotalHeight - 2.0,
                        "FavoriteTileView AXButton must span icon + label (\(SafariMetrics.StartPage.favoriteTileTotalHeight)pt), got \(favBtn.frame)"
                    )
                    // CG top-down: top 72pt is icon, 72..79 is gap, bottom margins beside short "F" are near maxY
                    let gapY = favBtn.frame.minY + SafariMetrics.StartPage.favoriteIconSize + 3.5
                    let bottomY = favBtn.frame.maxY - CGFloat(prng.nextDouble(in: 4.0...10.0))
                    try harness.verifyTransparentInteriorHits(
                        button: favBtn,
                        sampleCGPoints: [
                            NSPoint(x: favBtn.frame.midX, y: gapY),
                            NSPoint(x: favBtn.frame.minX + CGFloat(prng.nextDouble(in: 4.0...14.0)), y: bottomY),
                            NSPoint(x: favBtn.frame.maxX - CGFloat(prng.nextDouble(in: 4.0...14.0)), y: bottomY),
                        ],
                        window: w,
                        container: c,
                        host: host,
                        label: "StartPageView.FavoriteTileView"
                    )

                    // RecentlyClosedRowCard: trailing empty whitespace
                    guard let closedBtn = ax.buttons.first(where: { $0.textBag.contains(closedTitle) && $0.frame.width >= 200 }) else {
                        try ptkFail("StartPageView missing RecentlyClosedRowCard button '\(closedTitle)'")
                    }
                    let closedTrailingPt = NSPoint(
                        x: closedBtn.frame.maxX - CGFloat(prng.nextDouble(in: 10.0...40.0)),
                        y: closedBtn.frame.minY + CGFloat(prng.nextDouble(in: 8.0...max(9.0, closedBtn.frame.height - 8.0)))
                    )
                    try harness.verifyTransparentInteriorHits(
                        button: closedBtn,
                        sampleCGPoints: [closedTrailingPt],
                        window: w,
                        container: c,
                        host: host,
                        label: "StartPageView.RecentlyClosedRowCard"
                    )

                    // FrequentlyVisitedCard: trailing empty padding
                    guard let freqBtn = ax.buttons.first(where: { $0.textBag.contains(freqTitle) && $0.frame.width >= 120 }) else {
                        try ptkFail("StartPageView missing FrequentlyVisitedCard button '\(freqTitle)'")
                    }
                    let freqTrailingPt = NSPoint(
                        x: freqBtn.frame.maxX - CGFloat(prng.nextDouble(in: 10.0...28.0)),
                        y: freqBtn.frame.minY + CGFloat(prng.nextDouble(in: 10.0...max(11.0, freqBtn.frame.height - 10.0)))
                    )
                    try harness.verifyTransparentInteriorHits(
                        button: freqBtn,
                        sampleCGPoints: [freqTrailingPt],
                        window: w,
                        container: c,
                        host: host,
                        label: "StartPageView.FrequentlyVisitedCard"
                    )

                    // StartPageReadingListCard: trailing empty padding
                    guard let rlCardBtn = ax.buttons.first(where: { $0.textBag.contains(readTitle) && $0.frame.width >= 200 }) else {
                        try ptkFail("StartPageView missing StartPageReadingListCard button '\(readTitle)'")
                    }
                    let rlTrailingPt = NSPoint(
                        x: rlCardBtn.frame.maxX - CGFloat(prng.nextDouble(in: 10.0...40.0)),
                        y: rlCardBtn.frame.minY + CGFloat(prng.nextDouble(in: 10.0...max(11.0, rlCardBtn.frame.height - 10.0)))
                    )
                    try harness.verifyTransparentInteriorHits(
                        button: rlCardBtn,
                        sampleCGPoints: [rlTrailingPt],
                        window: w,
                        container: c,
                        host: host,
                        label: "StartPageView.StartPageReadingListCard"
                    )

                    // Edit Start Page capsule button
                    guard let editBtn = ax.buttons.first(where: { $0.textBag.contains("编辑") }) else {
                        try ptkFail("StartPageView missing '编辑' button")
                    }
                    try harness.verifyTransparentInteriorHits(
                        button: editBtn,
                        sampleCGPoints: [
                            NSPoint(x: editBtn.frame.minX + 5.0, y: editBtn.frame.midY),
                            NSPoint(x: editBtn.frame.maxX - 5.0, y: editBtn.frame.midY),
                        ],
                        window: w,
                        container: c,
                        host: host,
                        label: "StartPageView.EditButton"
                    )
                }

                // 4. TabOverviewView -> newTabCard & TabOverviewCard interior points
                do {
                    let tabTitle = "OV\(trial % 10)"
                    let tab0 = TabItem(engineHandle: BrowserTabHandle(), urlString: "https://ov0.ex", title: tabTitle)
                    winState.tabs = [tab0]
                    winState.activeTabId = tab0.id
                    winState.isTabOverviewVisible = true

                    let overview = TabOverviewView(appState: env.appState, windowState: winState)
                    let ovSize = CGSize(width: 1040, height: 760)
                    let (w, c, host, axWindows) = harness.mount(overview, size: ovSize, pumpSeconds: 0.030)
                    let ax = harness.collectAXElements(in: axWindows)

                    guard let newTabBtn = ax.buttons.first(where: { $0.help == "新建标签页" || $0.textBag.contains("新建标签页") }) else {
                        try ptkFail("TabOverviewView missing newTabCard button ('新建标签页') (found=\(ax.buttons.map { "\($0.help)|\($0.textBag)" }))")
                    }
                    try ptkAssert(
                        newTabBtn.frame.width >= 180.0 && newTabBtn.frame.height >= 120.0,
                        "TabOverviewView newTabCard frame unexpectedly small: \(newTabBtn.frame)"
                    )
                    // Corner interior points away from centered '+' glyph
                    let ptA = NSPoint(
                        x: newTabBtn.frame.minX + CGFloat(prng.nextDouble(in: 14.0...32.0)),
                        y: newTabBtn.frame.minY + CGFloat(prng.nextDouble(in: 14.0...32.0))
                    )
                    let ptB = NSPoint(
                        x: newTabBtn.frame.maxX - CGFloat(prng.nextDouble(in: 14.0...32.0)),
                        y: newTabBtn.frame.maxY - CGFloat(prng.nextDouble(in: 14.0...32.0))
                    )
                    try harness.verifyTransparentInteriorHits(
                        button: newTabBtn,
                        sampleCGPoints: [ptA, ptB],
                        window: w,
                        container: c,
                        host: host,
                        label: "TabOverviewView.NewTabCard"
                    )

                    // Also verify TabOverviewCard body interior away from header label hits the hosting view
                    guard let titleText = ax.texts.first(where: { $0.text.contains(tabTitle) }) else {
                        try ptkFail("TabOverviewView missing TabOverviewCard header text '\(tabTitle)'")
                    }
                    // CG top-down: card body is below header text maxY
                    let cardInteriorCG = NSPoint(
                        x: titleText.frame.midX + CGFloat(prng.nextDouble(in: -30.0...30.0)),
                        y: titleText.frame.maxY + CGFloat(prng.nextDouble(in: 24.0...72.0))
                    )
                    let localPt = harness.containerPoint(fromCGScreen: cardInteriorCG, window: w, container: c)
                    try ptkAssert(c.bounds.contains(localPt), "TabOverviewCard interior point \(localPt) outside container \(c.bounds)")
                    let hit = host.hitTest(localPt)
                    try ptkAssert(
                        hit != nil && hit!.isDescendant(of: host),
                        "TabOverviewCard interior hitTest returned nil at \(localPt)"
                    )
                }
            },
            prefix: { prng, _ in
                let cardW: CGFloat = 200
                let cardH: CGFloat = 110
                var pressed = false
                let preFixCard = PreFixUnshapedCardView_P077(title: "Site", width: cardW, height: cardH) {
                    pressed = true
                }
                let harness = P077HostHarness.shared
                let (win, container, _, axWindows) = harness.mount(preFixCard, size: CGSize(width: cardW, height: cardH))
                defer { harness.unmount() }

                let ax = harness.collectAXElements(in: axWindows)
                let btn = ax.buttons.first

                // Sample transparent padding / Spacer interior region away from the 40x40 icon and "Site" text
                let localPt = NSPoint(
                    x: CGFloat(prng.nextDouble(in: 115.0...185.0)),
                    y: CGFloat(prng.nextDouble(in: 18.0...90.0))
                )
                harness.sendClick(in: win, at: localPt)

                var axHitButton = false
                if let btn {
                    let axApp = AXUIElementCreateApplication(getpid())
                    let winScreenPt = win.convertPoint(toScreen: container.convert(localPt, to: nil))
                    let primaryScreenH = NSScreen.screens.first?.frame.height ?? 1080.0
                    let cgPt = NSPoint(x: winScreenPt.x, y: primaryScreenH - winScreenPt.y)
                    var hitEl: AXUIElement?
                    if AXUIElementCopyElementAtPosition(axApp, Float(cgPt.x), Float(cgPt.y), &hitEl) == .success,
                       let hitEl {
                        axHitButton = harness.isAXElement(hitEl, insideOrEqualTo: btn.element)
                    }
                }

                try ptkAssert(
                    pressed && (btn == nil || axHitButton),
                    "Pre-fix (<commit>~1) interactive card lacking .contentShape(Rectangle()) missed click/AX hit-test at transparent interior point \(localPt) (pressed=\(pressed), axHitButton=\(axHitButton))"
                )
            }
        )
    }

    private static func registerP078(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-078",
            propId: "P078",
            title: "Separate-space fullscreen exit reveals live WebContents underneath crisp snapshot",
            commit: "cb61f0c",
            head: { prng, trial in
                let env = makeIsolatedAppState_P077_P078()
                defer {
                    P077HostHarness.shared.unmount()
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let win = env.appState.registerWindow(isPrivate: prng.nextBool(), initialURL: "https://video-\(trial).example.com")
                defer { env.appState.unregisterWindow(win) }

                guard let fsTab = win.activeTab else {
                    try ptkFail("Expected active tab in registered window")
                }

                let extraTabs = prng.nextInt(in: 0...3)
                var siblingTab: TabItem?
                for i in 0..<extraTabs {
                    let t = env.appState.createTab(in: win, urlString: "https://sibling-\(i).example.com", select: false)
                    if siblingTab == nil { siblingTab = t }
                }

                let snapshot = makeTinySnapshotImage()

                // Phase 1: Enter separate-space fullscreen (active=true, unblurred=false, revealViewport=false)
                applySeparateFullscreenUpdate(
                    to: win,
                    tabId: fsTab.id,
                    active: true,
                    unblurred: false,
                    revealViewport: false,
                    snapshot: snapshot
                )
                try ptkAssert(
                    win.isActiveTabInSeparateFullscreen,
                    "Expected isActiveTabInSeparateFullscreen == true during active separate fullscreen"
                )
                try ptkAssert(
                    win.shouldHideViewportForSeparateFullscreen,
                    "Expected shouldHideViewportForSeparateFullscreen == true while blurred placeholder is shown (revealViewport=false)"
                )
                try ptkAssert(
                    !win.unblurredSeparateFullscreenTabIds.contains(fsTab.id),
                    "Expected unblurredSeparateFullscreenTabIds not to contain tab when unblurred=false"
                )

                // Switching to a sibling tab must not hide that sibling tab's viewport
                if let siblingTab {
                    env.appState.selectTab(siblingTab.id, in: win)
                    try ptkAssert(!win.isActiveTabInSeparateFullscreen, "Sibling tab must not be marked in separate fullscreen")
                    try ptkAssert(!win.shouldHideViewportForSeparateFullscreen, "Sibling tab viewport must not be hidden")
                    env.appState.selectTab(fsTab.id, in: win)
                    try ptkAssert(win.shouldHideViewportForSeparateFullscreen, "Returning to fsTab during revealViewport=false must re-hide viewport")
                }

                // Phase 2: Exit settle starts — crisp snapshot stays on top while revealViewport=true reveals live WebContents underneath
                let unblurredBeforeReveal = prng.nextBool()
                if unblurredBeforeReveal {
                    applySeparateFullscreenUpdate(
                        to: win,
                        tabId: fsTab.id,
                        active: true,
                        unblurred: true,
                        revealViewport: false,
                        snapshot: snapshot
                    )
                    try ptkAssert(
                        win.shouldHideViewportForSeparateFullscreen,
                        "Viewport must remain hidden until revealViewport flips true"
                    )
                }

                applySeparateFullscreenUpdate(
                    to: win,
                    tabId: fsTab.id,
                    active: true,
                    unblurred: true,
                    revealViewport: true,
                    snapshot: snapshot
                )
                try ptkAssert(
                    win.isActiveTabInSeparateFullscreen,
                    "Snapshot placeholder must remain active (isActiveTabInSeparateFullscreen == true) while DOM reflow settles"
                )
                try ptkAssert(
                    win.unblurredSeparateFullscreenTabIds.contains(fsTab.id),
                    "Crisp unblurred snapshot must be active during exit settle"
                )
                try ptkAssert(
                    win.revealViewportSeparateFullscreenTabIds.contains(fsTab.id),
                    "revealViewportSeparateFullscreenTabIds must track revealViewport=true"
                )
                try ptkAssert(
                    !win.shouldHideViewportForSeparateFullscreen,
                    "shouldHideViewportForSeparateFullscreen must become false as soon as revealViewport == true underneath crisp snapshot"
                )

                // Verify SafariRootWindowView mounts cleanly in NSHostingView during settle with snapshot overlay present
                if trial < 5 || trial % 25 == 0 {
                    let rootView = SafariRootWindowView(appState: env.appState, windowState: win)
                    let (_, _, _, axWindows) = P077HostHarness.shared.mount(rootView, size: CGSize(width: 960, height: 640), pumpSeconds: 0.015)
                    let ax = P077HostHarness.shared.collectAXElements(in: axWindows)
                    try ptkAssert(
                        !ax.texts.contains(where: { $0.text.contains(SafariMetrics.Fullscreen.placeholderTitle) }),
                        "Unblurred exit-settle snapshot must not show blurred placeholder prompt text"
                    )
                }

                // Phase 3: Fullscreen exit completes (active=false)
                applySeparateFullscreenUpdate(
                    to: win,
                    tabId: fsTab.id,
                    active: false,
                    unblurred: false,
                    revealViewport: false,
                    snapshot: nil
                )
                try ptkAssert(!win.isActiveTabInSeparateFullscreen, "active=false must clear isActiveTabInSeparateFullscreen")
                try ptkAssert(!win.shouldHideViewportForSeparateFullscreen, "active=false must keep shouldHideViewportForSeparateFullscreen == false")
                try ptkAssert(!win.separateFullscreenTabIds.contains(fsTab.id), "active=false must clear separateFullscreenTabIds")
                try ptkAssert(!win.unblurredSeparateFullscreenTabIds.contains(fsTab.id), "active=false must clear unblurredSeparateFullscreenTabIds")
                try ptkAssert(!win.revealViewportSeparateFullscreenTabIds.contains(fsTab.id), "active=false must clear revealViewportSeparateFullscreenTabIds")
                try ptkAssert(win.separateFullscreenSnapshots[fsTab.id] == nil, "active=false must release snapshot")
            },
            prefix: { prng, _ in
                var preFix = PreFixSeparateFullscreenState_P078()
                let tabId = UUID()
                _ = prng.nextBool()

                // Phase 1: enter separate fullscreen
                preFix.handleNotification(tabId: tabId, active: true)
                // Phase 2: exit settle (active=true, unblurred=true, revealViewport=true)
                // Pre-fix (<commit>~1) lacked revealViewportSeparateFullscreenTabIds and kept WebContents hidden until active=false.
                preFix.handleNotification(tabId: tabId, active: true)
                let shouldHideDuringSettle = preFix.shouldHideWebContents(activeTabId: tabId)

                try ptkAssert(
                    !shouldHideDuringSettle,
                    "Pre-fix (<commit>~1) kept WebContents hidden (shouldHide=true) throughout separate-space fullscreen exit settle"
                )
            }
        )
    }
}
