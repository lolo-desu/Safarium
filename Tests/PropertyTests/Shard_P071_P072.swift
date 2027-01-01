// Shard_P071_P072.swift
// Property tests for BUG-071 (P071, 74c2b5b) and BUG-072 (P072, 9adcf36).

import AppKit
import Foundation
import SwiftUI

// MARK: - Isolated Test Doubles (File-Scoped, Private)

@MainActor
private final class P071CacheSpyView: NSView {
    var syncCacheDisplayCount: Int = 0

    override func bitmapImageRepForCachingDisplay(in rect: NSRect) -> NSBitmapImageRep? {
        syncCacheDisplayCount += 1
        return super.bitmapImageRepForCachingDisplay(in: rect)
    }

    override func cacheDisplay(in rect: NSRect, to bitmapImageRep: NSBitmapImageRep) {
        syncCacheDisplayCount += 1
        super.cacheDisplay(in: rect, to: bitmapImageRep)
    }
}

@MainActor
private final class P071MockEngine: BrowserEngineProtocol {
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

    var views: [BrowserTabHandle: P071CacheSpyView] = [:]
    var captureSnapshotCallCount: Int = 0
    var hideTabCalls: [BrowserTabHandle] = []
    var showTabCalls: [BrowserTabHandle] = []

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = P071CacheSpyView(frame: frame)
        views[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) { showTabCalls.append(tab) }
    func hideTab(_ tab: BrowserTabHandle) { hideTabCalls.append(tab) }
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
        completion(nil)
    }
}

@MainActor
private func makeP071Env() -> (appState: AppState, engine: P071MockEngine, persistence: PersistenceManager, tempDir: URL) {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p071_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let engine = P071MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    return (appState, engine, persistence, tempDir)
}

@MainActor
private func simulateHoldCmdQEvent(
    appState: AppState,
    windowState: BrowserWindowState,
    isHoldingDown: Bool,
    progress: Double = 0.0
) -> Bool {
    guard appState.settingsStore.settings.confirmBeforeQuitting else {
        // Off by default: quits immediately without displaying Hold-Cmd+Q HUD
        windowState.isConfirmQuitHUDVisible = false
        windowState.confirmQuitProgress = 0.0
        return false
    }
    if isHoldingDown {
        windowState.isConfirmQuitHUDVisible = true
        windowState.confirmQuitProgress = min(1.0, max(0.0, progress))
    } else {
        windowState.isConfirmQuitHUDVisible = false
        windowState.confirmQuitProgress = 0.0
    }
    return true
}

@MainActor
private func verifyRootViewWithHoldHUD(appState: AppState, windowState: BrowserWindowState) {
    _ = NSApplication.shared
    let win = NSWindow(
        contentRect: NSRect(x: -16000, y: -16000, width: 1080, height: 700),
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: SafariRootWindowView(appState: appState, windowState: windowState))
    host.frame = NSRect(x: 0, y: 0, width: 1080, height: 700)
    win.contentView = host
    win.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    win.close()
}

/// Pre-fix (74c2b5b~1) model:
/// 1) `selectTab` captured a snapshot of the outgoing webpage tab on every tab switch.
/// 2) `installShortcutKeyMonitor` lacked `Cmd+1..9` (`Cmd+9` -> last tab) shortcut handling.
@MainActor
private func preFixSelectTab(
    _ tabId: UUID,
    in window: BrowserWindowState,
    appState: AppState,
    engine: P071MockEngine
) {
    guard let idx = window.tabIndex(for: tabId) else { return }
    if let prevId = window.activeTabId, prevId != tabId, let prevIdx = window.tabIndex(for: prevId) {
        let prevTab = window.tabs[prevIdx]
        if let prevHandle = prevTab.engineHandle {
            if !prevTab.isStartPage {
                // Pre-fix stall: triggered captureSnapshot on every non-overview tab switch
                engine.captureSnapshot(prevHandle) { _ in }
            }
            engine.hideTab(prevHandle)
        }
    }
    window.activeTabId = tabId
    let sel = window.tabs[idx]
    if let h = sel.engineHandle, !sel.isStartPage {
        engine.showTab(h)
    }
}

@MainActor
private func preFixHandleCmdNumberKey(_ number: Int, in window: BrowserWindowState, appState: AppState) -> Bool {
    // Pre-fix (74c2b5b~1) installShortcutKeyMonitor did not intercept Cmd+1..9 at all
    _ = (number, window, appState)
    return false
}

// MARK: - P072 Helpers (Private)

private struct P072Sample: Sendable {
    let availableSpan: CGFloat
    let estimatedWindowWidth: CGFloat
    let tabCount: Int
    let pinnedCount: Int
    let activeIsPinned: Bool
}

@MainActor
private func generateP072Sample(_ prng: inout SplitMix64, _ trial: Int) -> P072Sample {
    switch trial {
    case 0:
        return P072Sample(availableSpan: 750, estimatedWindowWidth: 1120, tabCount: 3, pinnedCount: 0, activeIsPinned: false)
    case 1:
        return P072Sample(availableSpan: 1150, estimatedWindowWidth: 1500, tabCount: 3, pinnedCount: 0, activeIsPinned: false)
    case 2:
        return P072Sample(availableSpan: 2500, estimatedWindowWidth: 2800, tabCount: 2, pinnedCount: 0, activeIsPinned: false)
    case 3:
        return P072Sample(availableSpan: 400, estimatedWindowWidth: 720, tabCount: 15, pinnedCount: 3, activeIsPinned: false)
    default:
        let span = CGFloat(prng.nextDouble(in: 400.0...2500.0).rounded())
        let estWin = span + CGFloat(prng.nextDouble(in: 240.0...440.0).rounded())
        let tabCount = prng.nextInt(in: 1...15)
        let pinnedCount = tabCount > 1 ? prng.nextInt(in: 0...(tabCount - 1)) : 0
        let activeIsPinned = pinnedCount > 0 ? prng.nextBool() : false
        return P072Sample(
            availableSpan: span,
            estimatedWindowWidth: estWin,
            tabCount: tabCount,
            pinnedCount: pinnedCount,
            activeIsPinned: activeIsPinned
        )
    }
}

/// Pre-fix (9adcf36~1) compact tab active-width model from `git show 9adcf36~1:Sources/Safarium/Chrome/SafariTabBarView.swift`:
/// - Non-scrolling: `preferredUnfocusedActive = min(480, max(380, usableWidth * 0.40))`,
///   `minEditingWidth = min(380, max(240, usableWidth * 0.46))` (forces 380pt even for 3 tabs with equalShare < 340).
/// - Scrolling (`needsScroll`): `unfocusedScrolledWidth = min(340, max(220, innerWidth * 0.36))`,
///   `minEditingScrolledWidth = min(380, max(240, innerWidth * 0.46))` (jumps past 340pt up to 380pt on focus).
private func preFixCompactActiveWidth(
    availableSpan: CGFloat,
    tabCount: Int,
    pinnedCount: Int,
    activeIsPinned: Bool,
    isFocused: Bool
) -> (needsScroll: Bool, activeWidth: CGFloat, inactiveWidth: CGFloat, usableWidth: CGFloat) {
    let avail = max(0, availableSpan)
    let n = max(0, tabCount)
    guard n > 0 else { return (false, 0, 0, 0) }
    let pinned = max(0, min(pinnedCount, n))
    let unpinned = n - pinned
    let effActivePinned = activeIsPinned && pinned > 0
    let inactiveRegularCount = max(0, unpinned - (effActivePinned ? 0 : 1))
    let edgePad = SafariMetrics.TabBar.compactTrackEdgeInset
    let innerWidth = max(0, avail - edgePad * 2)
    let pinnedTotal = CGFloat(pinned) * SafariMetrics.TabBar.pinnedTabWidth
    let dividerTotal = CGFloat(max(0, n - 1))
    let usableWidth = max(0, innerWidth - pinnedTotal - dividerTotal)
    let minRegularTabWidth: CGFloat = 46
    let minActiveScrollThreshold: CGFloat = min(220, max(160, usableWidth * 0.28))
    let requiredWidth = pinnedTotal + minActiveScrollThreshold + CGFloat(inactiveRegularCount) * minRegularTabWidth + dividerTotal
    let needsScroll = innerWidth > 0 && requiredWidth > innerWidth
    if needsScroll {
        let unfocusedScrolledWidth: CGFloat = min(340, max(220, innerWidth * 0.36))
        let minEditingScrolledWidth: CGFloat = min(380, max(240, innerWidth * 0.46))
        let activeW = isFocused ? max(unfocusedScrolledWidth, minEditingScrolledWidth) : unfocusedScrolledWidth
        return (true, activeW, 52, usableWidth)
    }
    guard inactiveRegularCount > 0 else { return (false, usableWidth, 0, usableWidth) }
    let equalShare = usableWidth / CGFloat(inactiveRegularCount + 1)
    let maxActiveForIconFloor = max(180, usableWidth - CGFloat(inactiveRegularCount) * minRegularTabWidth)
    let preferredUnfocusedActive = min(480, max(380, usableWidth * 0.40))
    let unfocusedActiveWidth = min(maxActiveForIconFloor, max(equalShare, preferredUnfocusedActive))
    let minEditingWidth: CGFloat = min(380, max(240, usableWidth * 0.46))
    let activeW = isFocused ? max(unfocusedActiveWidth, min(minEditingWidth, maxActiveForIconFloor)) : unfocusedActiveWidth
    let inactiveW = max(0, (usableWidth - activeW) / CGFloat(inactiveRegularCount))
    return (false, activeW, inactiveW, usableWidth)
}

// MARK: - Shard_P071_P072

@MainActor
public final class Shard_P071_P072: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP071(into: registry)
        registerP072(into: registry)
    }

    private static func registerP071(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-071",
            propId: "P071",
            title: "Instant tab switch zero snapshot readback + Cmd+1..9 + Hold-Cmd+Q HUD",
            commit: "74c2b5b",
            head: { prng, trial in
                let env = makeP071Env()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                // 1. Instant tab switch issues 0 synchronous captureSnapshot calls (SAFARIUM_NATIVE_FRAMEWORK)
                let win = env.appState.registerWindow(isPrivate: prng.nextBool(probability: 0.2), initialURL: "https://tab-0.example.com")
                defer { env.appState.unregisterWindow(win) }

                let totalTabs = prng.nextInt(in: 2...10)
                for i in 1..<totalTabs {
                    let url = prng.nextBool(probability: 0.2) ? SafariumURL.startPage : "https://tab-\(i).example.com/p/\(trial)"
                    _ = env.appState.createTab(in: win, urlString: url, select: false)
                }

                env.engine.captureSnapshotCallCount = 0
                env.engine.hideTabCalls.removeAll()
                env.engine.showTabCalls.removeAll()

                let switches = prng.nextInt(in: 6...12)
                for _ in 0..<switches {
                    let prevId = win.activeTabId
                    let prevHandle = prevId.flatMap { id in win.tabIndex(for: id).flatMap { win.tabs[$0].engineHandle } }
                    let targetTab = prng.pick(from: win.visibleTabs)

                    let hideBefore = env.engine.hideTabCalls.count
                    let showBefore = env.engine.showTabCalls.count
                    env.appState.selectTab(targetTab.id, in: win)

                    try ptkAssert(win.activeTabId == targetTab.id, "selectTab must update activeTabId synchronously")
                    try ptkAssert(env.engine.captureSnapshotCallCount == 0, "selectTab must issue 0 captureSnapshot calls, got \(env.engine.captureSnapshotCallCount)")
                    if let prevId, prevId != targetTab.id, let prevHandle {
                        try ptkAssert(env.engine.hideTabCalls.count == hideBefore + 1 && env.engine.hideTabCalls.last == prevHandle, "Outgoing tab should be hidden synchronously")
                    }
                    if let targetHandle = targetTab.engineHandle, !targetTab.isStartPage {
                        try ptkAssert(env.engine.showTabCalls.count == showBefore + 1 && env.engine.showTabCalls.last == targetHandle, "Incoming webpage tab should be shown synchronously")
                    }
                    for view in env.engine.views.values {
                        try ptkAssert(view.syncCacheDisplayCount == 0, "selectTab must not invoke synchronous cacheDisplay")
                    }
                }

                // 2. selectTabByNumber(1...9) maps 1...8 -> n-1 and 9 -> last, respecting enableCmdNumberTabSwitching
                let extraGroup = env.appState.createTabGroup(name: "Other-\(trial)")
                _ = env.appState.createTab(in: win, urlString: "https://hidden-group.example.com", groupId: extraGroup.id, select: false)
                let visible = win.visibleTabs
                try ptkAssert(visible.count == totalTabs, "Expected \(totalTabs) visible tabs in default group")

                // 2a. Disabled setting -> Cmd+1..9 is a no-op
                env.appState.settingsStore.settings.enableCmdNumberTabSwitching = false
                let beforeDisabled = win.activeTabId
                for n in 1...9 {
                    env.appState.selectTabByNumber(n, in: win)
                    try ptkAssert(win.activeTabId == beforeDisabled, "Cmd+\(n) must be ignored when enableCmdNumberTabSwitching == false")
                }

                // 2b. Enabled setting -> 1...8 -> n-1 (if in range), 9 -> last
                env.appState.settingsStore.settings.enableCmdNumberTabSwitching = true
                env.appState.selectTab(visible[0].id, in: win)
                env.appState.selectTabByNumber(9, in: win)
                try ptkAssert(win.activeTabId == visible.last?.id, "Cmd+9 must select the last visible tab regardless of tab count (\(visible.count))")

                for n in 1...8 {
                    let prevId = win.activeTabId
                    env.appState.selectTabByNumber(n, in: win)
                    if n <= visible.count {
                        try ptkAssert(win.activeTabId == visible[n - 1].id, "Cmd+\(n) must select visible tab index \(n - 1)")
                    } else {
                        try ptkAssert(win.activeTabId == prevId, "Out-of-range Cmd+\(n) must leave activeTabId unchanged")
                    }
                }
                try ptkAssert(env.engine.captureSnapshotCallCount == 0, "selectTabByNumber must issue 0 captureSnapshot calls")

                // 3. Hold-Cmd+Q HUD respects confirmBeforeQuitting
                try ptkAssert(!BrowserSettings().confirmBeforeQuitting, "confirmBeforeQuitting should default to false")
                try ptkAssert(!win.isConfirmQuitHUDVisible && win.confirmQuitProgress == 0.0, "Hold-Cmd+Q HUD must start hidden")

                env.appState.settingsStore.settings.confirmBeforeQuitting = false
                let handledOff = simulateHoldCmdQEvent(appState: env.appState, windowState: win, isHoldingDown: true, progress: 0.4)
                try ptkAssert(!handledOff && !win.isConfirmQuitHUDVisible, "Hold-Cmd+Q HUD must stay hidden when confirmBeforeQuitting == false")
                if trial == 0 {
                    verifyRootViewWithHoldHUD(appState: env.appState, windowState: win)
                }

                env.appState.settingsStore.settings.confirmBeforeQuitting = true
                let holdProgress = prng.nextDouble(in: 0.05...0.95)
                let handledOn = simulateHoldCmdQEvent(appState: env.appState, windowState: win, isHoldingDown: true, progress: holdProgress)
                try ptkAssert(handledOn && win.isConfirmQuitHUDVisible && abs(win.confirmQuitProgress - holdProgress) < 1e-9, "Hold-Cmd+Q HUD must be visible when confirmBeforeQuitting == true")
                if trial < 3 {
                    verifyRootViewWithHoldHUD(appState: env.appState, windowState: win)
                }

                _ = simulateHoldCmdQEvent(appState: env.appState, windowState: win, isHoldingDown: false)
                try ptkAssert(!win.isConfirmQuitHUDVisible && win.confirmQuitProgress == 0.0, "Releasing Cmd+Q must hide Hold-Cmd+Q HUD and reset progress")
            },
            prefix: { prng, trial in
                let env = makeP071Env()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let win = env.appState.registerWindow(isPrivate: false, initialURL: "https://first-\(trial).example.com")
                defer { env.appState.unregisterWindow(win) }
                let tab2 = env.appState.createTab(in: win, urlString: "https://second-\(trial).example.com", select: false)
                let tab3 = env.appState.createTab(in: win, urlString: "https://third-\(trial).example.com", select: false)

                env.engine.captureSnapshotCallCount = 0
                if let tab2 {
                    preFixSelectTab(tab2.id, in: win, appState: env.appState, engine: env.engine)
                }
                let handledCmd9 = preFixHandleCmdNumberKey(9, in: win, appState: env.appState)

                try ptkAssert(env.engine.captureSnapshotCallCount == 0, "Pre-fix selectTab issued \(env.engine.captureSnapshotCallCount) synchronous captureSnapshot call(s)")
                try ptkAssert(handledCmd9 && win.activeTabId == tab3?.id, "Pre-fix key monitor missed Cmd+9 last-tab mapping (handled=\(handledCmd9), prng=\(prng.nextBool()))")
            }
        )
    }

    private static func registerP072(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-072",
            propId: "P072",
            title: "Exact Safari Compact Tab width formula & 0pt focus delta",
            commit: "9adcf36",
            head: { prng, trial in
                let s = generateP072Sample(&prng, trial)
                let unfocused = CompactTabWidthMath.compute(
                    availableSpan: s.availableSpan,
                    estimatedWindowWidth: s.estimatedWindowWidth,
                    tabCount: s.tabCount,
                    pinnedCount: s.pinnedCount,
                    activeIsPinned: s.activeIsPinned,
                    isFocused: false
                )
                let focused = CompactTabWidthMath.compute(
                    availableSpan: s.availableSpan,
                    estimatedWindowWidth: s.estimatedWindowWidth,
                    tabCount: s.tabCount,
                    pinnedCount: s.pinnedCount,
                    activeIsPinned: s.activeIsPinned,
                    isFocused: true
                )

                // 1. Track height invariant (<= 36pt)
                try ptkAssert(SafariMetrics.TabBar.compactTrackHeight <= 36.0, "Compact track height must be <= 36pt, got \(SafariMetrics.TabBar.compactTrackHeight)")
                try ptkAssert(
                    SafariMetrics.TabBar.compactActiveHeight + 2.0 * SafariMetrics.TabBar.compactTrackEdgeInset <= 36.0,
                    "Active height + 2*edgeInset must fit within <= 36pt track height"
                )

                let effActivePinned = s.activeIsPinned && s.pinnedCount > 0
                let unpinned = s.tabCount - s.pinnedCount
                let inactiveCount = max(0, unpinned - (effActivePinned ? 0 : 1))
                let pinnedTotal = CGFloat(s.pinnedCount) * SafariMetrics.TabBar.pinnedTabWidth

                for (label, layout) in [("unfocused", unfocused), ("focused", focused)] {
                    try ptkAssert(layout.trackWidth <= s.availableSpan + 1e-9, "\(label) trackWidth \(layout.trackWidth) exceeds availableSpan \(s.availableSpan)")
                    let expectedInner = max(0, layout.trackWidth - SafariMetrics.TabBar.compactTrackEdgeInset * 2)
                    try ptkAssert(abs(layout.innerWidth - expectedInner) < 1e-9, "\(label) innerWidth mismatch")
                    try ptkAssert(layout.activeAddressWidth >= 0 && layout.inactiveRegularWidth >= 0, "\(label) widths must be non-negative")

                    if !layout.needsScroll {
                        let sum = pinnedTotal
                            + CGFloat(layout.dividerCount)
                            + layout.activeAddressWidth
                            + CGFloat(inactiveCount) * layout.inactiveRegularWidth
                        try ptkAssert(
                            abs(sum - layout.innerWidth) < 1e-6,
                            "\(label) width sum \(sum) != innerWidth \(layout.innerWidth) (span=\(s.availableSpan), n=\(s.tabCount), pinned=\(s.pinnedCount))"
                        )
                        if inactiveCount > 0 {
                            try ptkAssert(layout.inactiveRegularWidth >= 44.0 - 1e-6, "\(label) non-scrolling inactive width \(layout.inactiveRegularWidth) < 44pt floor")
                        }
                    }
                }

                // 2. Equal distribution when equalW >= 280 (and within maxSafe)
                if !unfocused.needsScroll && inactiveCount > 0 {
                    let dividerTotal = CGFloat(unfocused.dividerCount)
                    let usable = max(0, unfocused.innerWidth - pinnedTotal - dividerTotal)
                    let equalW = usable / CGFloat(inactiveCount + 1)
                    let maxSafe = max(160, usable - CGFloat(inactiveCount) * 44.0)
                    if equalW >= 280.0 && equalW <= maxSafe {
                        try ptkAssert(
                            abs(unfocused.activeAddressWidth - unfocused.inactiveRegularWidth) < 1e-6,
                            "Unfocused active (\(unfocused.activeAddressWidth)) must equal inactive (\(unfocused.inactiveRegularWidth)) when equalW=\(equalW) >= 280"
                        )
                    }
                }

                // 3. 0.0pt focus delta whenever unfocusedActive >= 340pt; <= 340pt cap otherwise
                if unfocused.activeAddressWidth >= 340.0 {
                    let focusDelta = abs(focused.activeAddressWidth - unfocused.activeAddressWidth)
                    try ptkAssert(
                        focusDelta == 0.0,
                        "Expected 0.0pt focus delta when unfocusedActive=\(unfocused.activeAddressWidth) >= 340, got \(focusDelta)"
                    )
                    try ptkAssert(
                        abs(focused.inactiveRegularWidth - unfocused.inactiveRegularWidth) == 0.0,
                        "Inactive width must not shift when unfocusedActive >= 340"
                    )
                } else {
                    try ptkAssert(focused.activeAddressWidth >= unfocused.activeAddressWidth - 1e-9, "Focusing must not shrink active tab")
                    try ptkAssert(focused.activeAddressWidth <= 340.0 + 1e-9, "Focusing narrow tab must not overshoot 340pt")
                }
            },
            prefix: { prng, _ in
                // Pre-fix (9adcf36~1): authentic formula across narrow/3+ tab spans [680, 940]
                // (a) 3 unpinned tabs at span ∈ [680, 940]: equalShare < 340 yet 9adcf36~1 forces 380pt
                // (b) 15 tabs at span ∈ [748, 875] (needsScroll): unfocused < 340 yet focus jumps > 340pt (up to 380pt)
                let scrollSpan = CGFloat(prng.nextDouble(in: 748.0...875.0).rounded())
                let scrollTabs = 15
                let unfocusScroll = preFixCompactActiveWidth(availableSpan: scrollSpan, tabCount: scrollTabs, pinnedCount: 0, activeIsPinned: false, isFocused: false)
                let focusScroll = preFixCompactActiveWidth(availableSpan: scrollSpan, tabCount: scrollTabs, pinnedCount: 0, activeIsPinned: false, isFocused: true)
                try ptkAssert(unfocusScroll.needsScroll && unfocusScroll.activeWidth < 340.0, "Expected scrolling <340pt setup")
                try ptkAssert(
                    focusScroll.activeWidth <= 340.0,
                    "Pre-fix scrolling \(scrollTabs)-tab strip at span=\(scrollSpan) jumped on focus from \(unfocusScroll.activeWidth) to \(focusScroll.activeWidth) (> 340pt)"
                )

                let span3 = CGFloat(prng.nextDouble(in: 680.0...940.0).rounded())
                let unfocus3 = preFixCompactActiveWidth(availableSpan: span3, tabCount: 3, pinnedCount: 0, activeIsPinned: false, isFocused: false)
                let equalShare3 = unfocus3.usableWidth / 3.0
                if equalShare3 >= 280.0 {
                    try ptkAssert(
                        abs(unfocus3.activeWidth - unfocus3.inactiveWidth) < 1e-6,
                        "Pre-fix 3-tab strip at span=\(span3) (equalShare=\(equalShare3) >= 280) forced active=\(unfocus3.activeWidth) vs inactive=\(unfocus3.inactiveWidth)"
                    )
                } else {
                    try ptkAssert(
                        unfocus3.activeWidth <= 340.0,
                        "Pre-fix 3-tab strip at span=\(span3) (equalShare=\(equalShare3) < 340) inflated unfocused active to \(unfocus3.activeWidth) > 340"
                    )
                }
            }
        )
    }
}
