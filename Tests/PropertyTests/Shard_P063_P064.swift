import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Private Test Doubles & Recorders (P063)

@MainActor
private enum P063ViewportRecorder {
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
private func p063FlushMainQueue() {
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

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private func p063EmitNavigationState(
    adapter: NativeChromiumEngineAdapter,
    browserId: SafariumBrowserId,
    tabId: SafariumTabId,
    url: String,
    title: String,
    isLoading: Bool
) {
    url.withCString { urlPtr in
        title.withCString { titlePtr in
            "".withCString { emptyPtr in
                var state = SafariumTabState()
                state.tab_id = tabId
                state.url = urlPtr
                state.title = titlePtr
                state.is_loading = isLoading
                state.loading_progress = isLoading ? 0.45 : 1.0
                state.can_go_back = false
                state.can_go_forward = false
                state.is_https = url.lowercased().hasPrefix("https://")
                state.cert_subject = emptyPtr
                state.cert_issuer = emptyPtr
                state.cert_status = emptyPtr
                state.favicon_url = nil
                state.is_audio_playing = false
                state.is_muted = false
                state.zoom_factor = 1.0
                adapter.handleTabNavigationStateChanged(browserId: browserId, state: state)
            }
        }
    }
}
#endif

/// Pre-fix (`c52511e~1`) viewport scheduler & reveal predicate:
/// - `scheduleViewportUpdate` lacked `force: Bool` and always dropped calls when
///   `prev.visible == visible` and all rect deltas were `< 0.5pt`.
/// - `isTabReadyToRevealViewport` only checked `hasCommittedRealURL`, missing
///   loaded non-NTP `tabStates` after switching tabs or dismissing overlays.
private struct P063PreFixViewportModel {
    private var lastViewportByBrowser: [Int64: (rect: CGRect, visible: Bool)] = [:]
    private var hasCommittedRealURL: Set<Int64> = []
    private(set) var dispatched: [(browserId: Int64, rect: CGRect, visible: Bool)] = []

    mutating func commitRealURL(tabId: Int64) {
        hasCommittedRealURL.insert(tabId)
    }

    func isTabReadyToRevealViewport(tabId: Int64, urlString: String, isLoading: Bool) -> Bool {
        // Pre-fix bug: ignored `!isNewTabURL(urlString) && !isLoading` when set wasn't populated
        _ = urlString
        _ = isLoading
        return hasCommittedRealURL.contains(tabId)
    }

    mutating func scheduleViewportUpdate(browserId: Int64, rect: CGRect, visible: Bool) {
        if let prev = lastViewportByBrowser[browserId],
           prev.visible == visible,
           abs(prev.rect.origin.x - rect.origin.x) < 0.5,
           abs(prev.rect.origin.y - rect.origin.y) < 0.5,
           abs(prev.rect.size.width - rect.size.width) < 0.5,
           abs(prev.rect.size.height - rect.size.height) < 0.5 {
            return
        }
        lastViewportByBrowser[browserId] = (rect, visible)
        dispatched.append((browserId, rect, visible))
    }
}

// MARK: - Private Test Doubles & Animation Models (P064)

@MainActor
private final class P064MockEngine: BrowserEngineProtocol {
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
        let h = BrowserTabHandle()
        let v = NSView(frame: frame)
        views[h] = v
        return (h, v)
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

private struct P064CompactStripAnimationKey: Equatable {
    let tabCount: Int
    let activeTabId: UUID?
    let isAddressBarFocused: Bool
    let isFocusedInWindow: Bool
}

private struct P064PillBounds {
    let pillWidth: CGFloat
    let ringWidth: CGFloat
    let ringInset: CGFloat
}

private enum P064FocusRingSynchronizer {
    /// Unified single-spring evaluation: pill width and focus ring stroke bounds share one progress `p`.
    static func unifiedBounds(fromWidth: CGFloat, toWidth: CGFloat, progress p: CGFloat) -> P064PillBounds {
        let clamped = max(0, min(1, p))
        let pillW = fromWidth + (toWidth - fromWidth) * clamped
        let ringPad = SafariMetrics.Toolbar.focusRingWidth / 2.0
        let ringW = pillW + ringPad * 2.0
        return P064PillBounds(pillWidth: pillW, ringWidth: ringW, ringInset: -ringPad)
    }

    /// Evaluates mid-animation desynchronization between `focusExpand`/`tabSlide` spring
    /// and independent `SafariAnimation.focusRing` (0.18s easeOut) from `c52511e~1`.
    static func desynchronizedFrameDelta(
        fromWidth: CGFloat,
        toWidth: CGFloat,
        elapsedSeconds t: Double
    ) -> (pillWidth: CGFloat, ringWidth: CGFloat) {
        let expandProgress = min(1.0, max(0.0, t / 0.24))
        let ringProgress = min(1.0, max(0.0, 1.0 - pow(1.0 - min(1.0, t / 0.18), 2.0)))
        let pillW = fromWidth + (toWidth - fromWidth) * CGFloat(expandProgress)
        let ringPad = SafariMetrics.Toolbar.focusRingWidth / 2.0
        let ringTargetW = toWidth + ringPad * 2.0
        let ringStartW = fromWidth + ringPad * 2.0
        let ringW = ringStartW + (ringTargetW - ringStartW) * CGFloat(ringProgress)
        return (pillW, ringW)
    }
}

/// Pre-fix (`c52511e~1`) SwiftUI compact strip with 4 conflicting `.animation(...)` modifiers:
/// 3 separate strip animations (`focusExpand` 0.24s, `tabSlide` 0.26s on `activeTabId`,
/// `tabSlide` 0.26s on `tabCount`) plus an independent `SafariAnimation.focusRing` (0.18s)
/// on the capsule focus-ring overlay.
private struct PreFixCompactStripMultiDriverView_P064: View {
    let stripWidth: CGFloat
    let pillWidth: CGFloat
    let isFocused: Bool
    let activeTabId: UUID
    let tabCount: Int
    let onPillMeasured: (CGRect) -> Void
    let onRingMeasured: (CGRect) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Capsule()
                .fill(Color.secondary.opacity(0.12))
                .frame(width: pillWidth, height: SafariMetrics.TabBar.compactActiveHeight)
                .background {
                    GeometryReader { geo in
                        let f = geo.frame(in: .named("PreFixCompactSpace"))
                        Color.clear
                            .onAppear { onPillMeasured(f) }
                            .onChange(of: f) { _, nf in onPillMeasured(nf) }
                    }
                }
                .overlay {
                    Capsule()
                        .stroke(
                            SafariColors.focusRing.opacity(isFocused ? 1.0 : 0.0),
                            lineWidth: SafariMetrics.Toolbar.focusRingWidth
                        )
                        .padding(-SafariMetrics.Toolbar.focusRingWidth / 2)
                        .background {
                            GeometryReader { geo in
                                let rf = geo.frame(in: .named("PreFixCompactSpace"))
                                Color.clear
                                    .onAppear { onRingMeasured(rf) }
                                    .onChange(of: rf) { _, nf in onRingMeasured(nf) }
                            }
                        }
                        .animation(SafariAnimation.focusRing, value: isFocused)
                }
            if tabCount > 1 {
                Spacer(minLength: 4)
                Capsule()
                    .fill(Color.secondary.opacity(0.08))
                    .frame(width: max(60, stripWidth - pillWidth - 12), height: SafariMetrics.TabBar.compactActiveHeight)
            }
        }
        .padding(SafariMetrics.TabBar.compactTrackEdgeInset)
        .frame(width: stripWidth, height: SafariMetrics.TabBar.compactTrackHeight)
        .coordinateSpace(name: "PreFixCompactSpace")
        .animation(SafariAnimation.focusExpand, value: isFocused)
        .animation(SafariAnimation.tabSlide, value: activeTabId)
        .animation(SafariAnimation.tabSlide, value: tabCount)
    }
}

/// Unified single-driver compact strip (`c52511e` HEAD architecture):
/// one `CompactStripAnimationKey` spring drives the strip and focus ring together.
private struct HeadUnifiedCompactStripView_P064: View {
    let stripWidth: CGFloat
    let pillWidth: CGFloat
    let animKey: P064CompactStripAnimationKey

    var body: some View {
        HStack(spacing: 0) {
            Capsule()
                .fill(Color.secondary.opacity(0.12))
                .frame(width: pillWidth, height: SafariMetrics.TabBar.compactActiveHeight)
                .overlay {
                    Capsule()
                        .stroke(SafariColors.focusRing, lineWidth: SafariMetrics.Toolbar.focusRingWidth)
                        .padding(-SafariMetrics.Toolbar.focusRingWidth / 2)
                        .opacity(animKey.isAddressBarFocused && animKey.isFocusedInWindow ? 1.0 : 0.0)
                }
            if animKey.tabCount > 1 {
                Spacer(minLength: 4)
                Capsule()
                    .fill(Color.secondary.opacity(0.08))
                    .frame(width: max(60, stripWidth - pillWidth - 12), height: SafariMetrics.TabBar.compactActiveHeight)
            }
        }
        .padding(SafariMetrics.TabBar.compactTrackEdgeInset)
        .frame(width: stripWidth, height: SafariMetrics.TabBar.compactTrackHeight)
        .animation(.spring(response: 0.20, dampingFraction: 0.94), value: animKey)
    }
}

private struct P064AnimationModifierInfo {
    let modifierType: String
    let animationKind: String
}

private func p064InspectAnimationModifiers(in value: Any, depth: Int = 0) -> [P064AnimationModifierInfo] {
    guard depth < 24 else { return [] }
    let typeName = String(describing: type(of: value))
    var out: [P064AnimationModifierInfo] = []
    if typeName.hasPrefix("_AnimationModifier<") {
        let animDesc = String(reflecting: value)
        let kind: String
        if animDesc.contains("BezierAnimation") {
            kind = "BezierAnimation"
        } else if animDesc.contains("FluidSpringAnimation") || animDesc.contains("Spring") {
            kind = "Spring"
        } else {
            kind = "Other"
        }
        out.append(P064AnimationModifierInfo(modifierType: typeName, animationKind: kind))
    }
    for child in Mirror(reflecting: value).children {
        out.append(contentsOf: p064InspectAnimationModifiers(in: child.value, depth: depth + 1))
    }
    return out
}

private func p064FindRepoRoot() -> URL? {
    let fm = FileManager.default
    if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
        let candidate = URL(fileURLWithPath: envRoot, isDirectory: true)
        if fm.fileExists(atPath: candidate.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift").path) {
            return candidate
        }
    }
    var cur = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
    for _ in 0..<8 {
        if fm.fileExists(atPath: cur.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift").path) {
            return cur
        }
        let parent = cur.deletingLastPathComponent()
        if parent.path == cur.path { break }
        cur = parent
    }
    return nil
}

@MainActor
private func p064FindSubview<T: NSView>(in root: NSView, as type: T.Type) -> T? {
    if let matched = root as? T { return matched }
    for sub in root.subviews {
        if let found = p064FindSubview(in: sub, as: type) { return found }
    }
    return nil
}

@MainActor
private func p064MakeIsolatedAppState() -> (appState: AppState, persistence: PersistenceManager, tempDir: URL) {
    _ = NSApplication.shared
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p063_p064_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let engine = P064MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    return (appState, persistence, tempDir)
}

@MainActor
private func p064MakeOffscreenWindow(size: CGSize) -> NSWindow {
    _ = NSApplication.shared
    let win = NSWindow(
        contentRect: NSRect(x: -4000, y: -4000, width: size.width, height: size.height),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false
    win.alphaValue = 0.0
    return win
}

@MainActor
private func p064LayoutHosting<V: View>(_ view: V, in win: NSWindow, size: CGSize) -> NSHostingView<V> {
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(origin: .zero, size: size)
    win.setContentSize(size)
    win.contentView = host
    win.orderBack(nil)
    win.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    win.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    return host
}

@MainActor
private func p064Pump(win: NSWindow, host: NSView, timeout: TimeInterval = 1.5, until predicate: () -> Bool) {
    let deadline = Date(timeIntervalSinceNow: timeout)
    win.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    while !predicate() && Date() < deadline {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.006))
        win.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
    }
}

@MainActor
private func p064PumpTicks(win: NSWindow, host: NSView, _ count: Int = 2) {
    for _ in 0..<count {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.006))
        win.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
    }
}

@MainActor
private func p064MeasuredHeight<V: View>(_ host: NSHostingView<V>) -> CGFloat {
    host.fittingSize.height > 0 ? host.fittingSize.height : host.frame.height
}

// MARK: - Shard_P063_P064

@MainActor
public final class Shard_P063_P064: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP063(into: registry)
        registerP064(into: registry)
    }

    private static func registerP063(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-063",
            propId: "P063",
            title: "Tab-Switch Reveal force: true & non-NTP !isLoading",
            commit: "c52511e",
            head: { prng, trial in
                #if SAFARIUM_NATIVE_FRAMEWORK
                P063ViewportRecorder.reset()
                var api = SafariumHostAPI()
                api.abi_version = SAFARIUM_ABI_VERSION
                api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
                api.set_viewport_rect = P063ViewportRecorder.setViewportRectC

                let adapter = NativeChromiumEngineAdapter(hostAPI: api)
                let browserId: SafariumBrowserId = Int64(200 + trial)

                let ntpURLs = ["safarium://start", "about:blank", "chrome://newtab", "chrome://new-tab-page", ""]
                let ntpA = prng.pick(from: ntpURLs)
                let tabIdA: SafariumTabId = Int64(1000 + trial * 10 + 1)
                let tabIdB: SafariumTabId = Int64(1000 + trial * 10 + 2)

                // 1. NTP tab must not be ready to reveal viewport
                let regA = adapter.registerHostTab(browserId: browserId, tabId: tabIdA, initialURL: ntpA)
                try ptkAssert(
                    !adapter.isTabReadyToRevealViewport(regA.handle),
                    "NTP tab (\(ntpA)) must not be ready to reveal viewport"
                )

                // 2. Non-NTP loaded tab must report ready to reveal viewport
                let realURLA = "https://site-a-\(trial).example.com/page"
                p063EmitNavigationState(
                    adapter: adapter,
                    browserId: browserId,
                    tabId: tabIdA,
                    url: realURLA,
                    title: "Site A",
                    isLoading: false
                )
                try ptkAssert(
                    adapter.isTabReadyToRevealViewport(regA.handle),
                    "Non-NTP !isLoading tab must be ready to reveal viewport"
                )

                let realURLB = "https://site-b-\(trial).example.com/article"
                let regB = adapter.registerHostTab(browserId: browserId, tabId: tabIdB, initialURL: realURLB)
                p063EmitNavigationState(
                    adapter: adapter,
                    browserId: browserId,
                    tabId: tabIdB,
                    url: realURLB,
                    title: "Site B",
                    isLoading: false
                )
                try ptkAssert(
                    adapter.isTabReadyToRevealViewport(regB.handle),
                    "Second non-NTP !isLoading tab must be ready to reveal viewport"
                )

                // 3. Anchor view live rect resolution + hidden tab exclusion
                _ = NSApplication.shared
                let winW = CGFloat(prng.nextInt(in: 800...1600))
                let winH = CGFloat(prng.nextInt(in: 540...1000))
                let topInset = CGFloat(prng.nextInt(in: 52...96))
                let window = NSWindow(
                    contentRect: NSRect(x: -4000, y: -4000, width: winW, height: winH),
                    styleMask: [.titled, .resizable],
                    backing: .buffered,
                    defer: false
                )
                window.isReleasedWhenClosed = false
                window.alphaValue = 0.0
                let contentView = NSView(frame: NSRect(x: 0, y: 0, width: winW, height: winH))
                window.contentView = contentView
                window.orderBack(nil)
                defer {
                    window.contentView = nil
                    window.close()
                }

                regA.view.isHidden = true
                regB.view.isHidden = false
                contentView.addSubview(regA.view)
                contentView.addSubview(regB.view)
                let expectedFrame = NSRect(x: 0, y: 0, width: winW, height: winH - topInset)
                regA.view.frame = expectedFrame
                regB.view.frame = expectedFrame
                window.layoutIfNeeded()
                p063FlushMainQueue()

                let liveRect = adapter.currentAnchorViewportRect(for: browserId)
                try ptkAssert(liveRect != nil, "Visible anchor must resolve currentAnchorViewportRect")
                if let liveRect {
                    try ptkAssert(
                        abs(liveRect.origin.y - topInset) < 0.5 &&
                        abs(liveRect.size.width - winW) < 0.5 &&
                        abs(liveRect.size.height - (winH - topInset)) < 0.5,
                        "Resolved DIP anchor rect \(liveRect) did not match top-left viewport bounds"
                    )
                }

                // 4. force: false suppresses identical / < 0.5pt updates, whereas force: true bypasses hysteresis
                let baseRect = liveRect ?? CGRect(x: 0, y: Double(topInset), width: Double(winW), height: Double(winH - topInset))
                if P063ViewportRecorder.calls.isEmpty {
                    adapter.pushFallbackViewportRect(baseRect, visible: true, for: browserId, force: true)
                    p063FlushMainQueue()
                }
                let initialCount = P063ViewportRecorder.calls.count
                try ptkAssert(initialCount >= 1, "Initial pushFallbackViewportRect must dispatch set_viewport_rect")
                try ptkAssert(P063ViewportRecorder.calls.last?.visible == true, "Initial dispatch must be visible: true")

                // Sub-0.5pt identical push with force: false is suppressed
                let jitterRect = CGRect(
                    x: baseRect.origin.x + prng.nextDouble(in: -0.45...0.45),
                    y: baseRect.origin.y + prng.nextDouble(in: -0.45...0.45),
                    width: baseRect.size.width + prng.nextDouble(in: -0.45...0.45),
                    height: baseRect.size.height + prng.nextDouble(in: -0.45...0.45)
                )
                adapter.pushFallbackViewportRect(jitterRect, visible: true, for: browserId, force: false)
                p063FlushMainQueue()
                try ptkAssert(
                    P063ViewportRecorder.calls.count == initialCount,
                    "force: false must suppress < 0.5pt identical-rect updates"
                )

                // Simulate tab switch reveal (Tab B -> Tab A) with identical rect and force: true
                regB.view.isHidden = true
                regA.view.isHidden = false
                let revealedRect = adapter.currentAnchorViewportRect(for: browserId) ?? baseRect
                adapter.pushFallbackViewportRect(revealedRect, visible: true, for: browserId, force: true)
                p063FlushMainQueue()
                try ptkAssert(
                    P063ViewportRecorder.calls.count == initialCount + 1,
                    "force: true must bypass < 0.5pt hysteresis and dispatch set_viewport_rect on tab switch reveal"
                )
                try ptkAssert(
                    P063ViewportRecorder.calls.last == P063ViewportRecorder.Call(
                        browserId: browserId,
                        rect: revealedRect,
                        visible: true
                    ),
                    "Forced tab-switch reveal must dispatch exact revealed rect with visible: true"
                )

                // 5. Navigating back to NTP revokes reveal readiness
                p063EmitNavigationState(
                    adapter: adapter,
                    browserId: browserId,
                    tabId: tabIdA,
                    url: "safarium://start",
                    title: "起始页",
                    isLoading: false
                )
                try ptkAssert(
                    !adapter.isTabReadyToRevealViewport(regA.handle),
                    "Tab returning to Start Page must not remain ready to reveal viewport"
                )
                #endif
            },
            prefix: { prng, trial in
                var model = P063PreFixViewportModel()
                let browserId: Int64 = Int64(200 + trial)
                let rect = CGRect(
                    x: 0,
                    y: Double(prng.nextInt(in: 52...96)),
                    width: Double(prng.nextInt(in: 800...1600)),
                    height: Double(prng.nextInt(in: 500...950))
                )

                // Tab A loaded non-NTP and initially revealed at `rect`
                model.commitRealURL(tabId: 1)
                model.scheduleViewportUpdate(browserId: browserId, rect: rect, visible: true)
                let afterTabA = model.dispatched.count

                // Switch Tab A -> Tab B (non-NTP) -> Tab A at identical rect (with < 0.5pt jitter)
                let jitter = CGRect(
                    x: rect.origin.x + prng.nextDouble(in: -0.3...0.3),
                    y: rect.origin.y + prng.nextDouble(in: -0.3...0.3),
                    width: rect.size.width,
                    height: rect.size.height
                )
                model.scheduleViewportUpdate(browserId: browserId, rect: jitter, visible: true)

                try ptkAssert(
                    model.dispatched.count == afterTabA + 1,
                    "BUG-063 pre-fix: scheduleViewportUpdate dropped identical-rect reveal after switching tabs (dispatched=\(model.dispatched.count), expected=\(afterTabA + 1))"
                )
            }
        )
    }

    private static func registerP064(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-064",
            propId: "P064",
            title: "Unified CompactStripAnimationKey & synchronized focus ring",
            commit: "c52511e",
            head: { prng, trial in
                // 0. Verify HEAD SafariTabBarView.swift & SafariAddressBarView.swift use a single unified CompactStripAnimationKey
                if trial == 0, let repoRoot = p064FindRepoRoot() {
                    let tabBarURL = repoRoot.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift")
                    let addrBarURL = repoRoot.appendingPathComponent("Sources/Safarium/Chrome/SafariAddressBarView.swift")
                    let tabBarSrc = try String(contentsOf: tabBarURL, encoding: .utf8)
                    let addrBarSrc = try String(contentsOf: addrBarURL, encoding: .utf8)
                    try ptkAssert(
                        tabBarSrc.contains("struct CompactStripAnimationKey: Equatable") &&
                        tabBarSrc.contains("value: CompactStripAnimationKey("),
                        "SafariTabBarView.swift must define and animate via unified CompactStripAnimationKey"
                    )
                    try ptkAssert(
                        !tabBarSrc.contains("SafariAnimation.focusExpand") &&
                        !tabBarSrc.contains("SafariAnimation.tabSlide"),
                        "SafariTabBarView.swift must not retain conflicting focusExpand/tabSlide strip animations"
                    )
                    try ptkAssert(
                        !addrBarSrc.contains("SafariAnimation.focusRing"),
                        "SafariAddressBarView.swift must not animate focus ring independently via SafariAnimation.focusRing"
                    )
                }

                let env = p064MakeIsolatedAppState()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                env.appState.settingsStore.settings.tabBarLayout = .compact
                let win = env.appState.registerWindow(isPrivate: false, initialURL: "https://tab1-\(trial).example.com")
                defer { env.appState.unregisterWindow(win) }

                guard let tab1Id = win.activeTabId else {
                    try ptkFail("Expected initial tab in BrowserWindowState")
                }

                // 1. Mount real HEAD SafariCompactTabStripView in an ordered offscreen NSWindow across focus & 1 <-> 2 transitions
                let winW = CGFloat(prng.nextInt(in: 860...1480))
                let stripAvail = max(420, winW - 260)
                let stripSize = CGSize(width: stripAvail, height: SafariMetrics.TabBar.compactTrackHeight)
                let offscreenWin = p064MakeOffscreenWindow(size: stripSize)
                defer {
                    offscreenWin.contentView = nil
                    offscreenWin.close()
                }

                win.isAddressBarFocused = false
                let rootStripView = SafariCompactTabStripView(appState: env.appState, windowState: win)
                    .frame(width: stripAvail, height: SafariMetrics.TabBar.compactTrackHeight)
                    .coordinateSpace(name: "SafariWindowRoot")
                let stripHost = p064LayoutHosting(rootStripView, in: offscreenWin, size: stripSize)

                p064Pump(win: offscreenWin, host: stripHost) {
                    win.addressBarAnchorRect.width > 10 &&
                    abs(win.addressBarAnchorRect.height - SafariMetrics.TabBar.compactActiveHeight) < 1.0
                }
                let strip1H = p064MeasuredHeight(stripHost)
                try ptkAssert(win.visibleTabs.count == 1, "Initial window must start with 1 tab")
                try ptkAssert(
                    abs(strip1H - SafariMetrics.TabBar.compactTrackHeight) < 1.0,
                    "1-tab compact strip height expected \(SafariMetrics.TabBar.compactTrackHeight), got \(strip1H)"
                )
                let anchor1Unfocused = win.addressBarAnchorRect
                let expected1TabW = min(stripAvail, SafariMetrics.Toolbar.addressBarIdealWidth) - SafariMetrics.TabBar.compactTrackEdgeInset * 2
                try ptkAssert(
                    abs(anchor1Unfocused.width - expected1TabW) <= 1.5 &&
                    abs(anchor1Unfocused.height - SafariMetrics.TabBar.compactActiveHeight) <= 1.0,
                    "1-tab anchor rect \(anchor1Unfocused) mismatch vs expected width \(expected1TabW)"
                )
                try ptkAssert(
                    p064FindSubview(in: stripHost, as: FocusAwareURLTextField.self) == nil,
                    "Unfocused 1-tab compact strip must not mount FocusAwareURLTextField"
                )

                // Focus 1-tab compact pill -> FocusAwareURLTextField mounts inside anchor bounds without anchor flicker
                win.isAddressBarFocused = true
                p064Pump(win: offscreenWin, host: stripHost) {
                    p064FindSubview(in: stripHost, as: FocusAwareURLTextField.self) != nil
                }
                guard let field1 = p064FindSubview(in: stripHost, as: FocusAwareURLTextField.self) else {
                    try ptkFail("Focused 1-tab compact strip failed to mount FocusAwareURLTextField")
                }
                let field1Frame = field1.convert(field1.bounds, to: stripHost)
                let anchor1Focused = win.addressBarAnchorRect
                try ptkAssert(
                    field1Frame.width > 100 &&
                    field1Frame.minX >= anchor1Focused.minX - 1.0 &&
                    field1Frame.maxX <= anchor1Focused.maxX + 1.0 &&
                    field1Frame.height <= anchor1Focused.height + 1.0,
                    "1-tab FocusAwareURLTextField \(field1Frame) overflowed anchor \(anchor1Focused)"
                )
                p064PumpTicks(win: offscreenWin, host: stripHost, 2)
                try ptkAssert(
                    abs(win.addressBarAnchorRect.width - anchor1Focused.width) <= 0.5 &&
                    abs(win.addressBarAnchorRect.height - anchor1Focused.height) <= 0.5,
                    "1-tab addressBarAnchorRect flickered after focus: \(anchor1Focused) -> \(win.addressBarAnchorRect)"
                )

                // Transition 1 -> 2 tabs while focused -> pill width updates to CompactTabWidthMath 2-tab focused width
                let tab2 = env.appState.createTab(
                    in: win,
                    urlString: "https://tab2-\(trial).example.com",
                    select: false
                )
                guard let tab2Id = tab2?.id else {
                    try ptkFail("Failed to create second tab")
                }
                try ptkAssert(win.visibleTabs.count == 2, "Creating second tab must transition tabCount 1 -> 2")

                let estWinW = max(stripAvail + 300, stripAvail + 131)
                let focusedLayout2 = CompactTabWidthMath.compute(
                    availableSpan: stripAvail,
                    estimatedWindowWidth: estWinW,
                    tabCount: 2,
                    pinnedCount: 0,
                    activeIsPinned: false,
                    isFocused: true
                )
                let unfocusedLayout2 = CompactTabWidthMath.compute(
                    availableSpan: stripAvail,
                    estimatedWindowWidth: estWinW,
                    tabCount: 2,
                    pinnedCount: 0,
                    activeIsPinned: false,
                    isFocused: false
                )
                let expected2FocusedW = max(140, focusedLayout2.activeAddressWidth)
                let expected2UnfocusedW = max(140, unfocusedLayout2.activeAddressWidth)

                p064Pump(win: offscreenWin, host: stripHost) {
                    abs(win.addressBarAnchorRect.width - expected2FocusedW) <= 1.5 &&
                    p064FindSubview(in: stripHost, as: FocusAwareURLTextField.self) != nil
                }
                let strip2H = p064MeasuredHeight(stripHost)
                try ptkAssert(
                    abs(strip2H - SafariMetrics.TabBar.compactTrackHeight) < 1.0,
                    "2-tab compact strip height expected \(SafariMetrics.TabBar.compactTrackHeight), got \(strip2H)"
                )
                let anchor2Focused = win.addressBarAnchorRect
                try ptkAssert(
                    abs(anchor2Focused.width - expected2FocusedW) <= 1.5 &&
                    abs(anchor2Focused.height - SafariMetrics.TabBar.compactActiveHeight) <= 1.0,
                    "2-tab focused anchor \(anchor2Focused) mismatch vs CompactTabWidthMath width \(expected2FocusedW)"
                )
                if let field2 = p064FindSubview(in: stripHost, as: FocusAwareURLTextField.self) {
                    let field2Frame = field2.convert(field2.bounds, to: stripHost)
                    try ptkAssert(
                        field2Frame.width > 80 &&
                        field2Frame.minX >= anchor2Focused.minX - 1.0 &&
                        field2Frame.maxX <= anchor2Focused.maxX + 1.0 &&
                        field2Frame.height <= anchor2Focused.height + 1.0,
                        "2-tab FocusAwareURLTextField \(field2Frame) overflowed anchor \(anchor2Focused)"
                    )
                } else {
                    try ptkFail("Focused 2-tab compact strip failed to mount FocusAwareURLTextField")
                }

                // Blur & switch activeTabId -> verify anchor synchronizes to unfocused 2-tab width, then re-focus
                win.isAddressBarFocused = false
                p064Pump(win: offscreenWin, host: stripHost) {
                    p064FindSubview(in: stripHost, as: FocusAwareURLTextField.self) == nil &&
                    abs(win.addressBarAnchorRect.width - expected2UnfocusedW) <= 1.5
                }
                env.appState.selectTab(tab2Id, in: win)
                p064Pump(win: offscreenWin, host: stripHost) {
                    win.activeTabId == tab2Id &&
                    abs(win.addressBarAnchorRect.width - expected2UnfocusedW) <= 1.5
                }
                try ptkAssert(
                    abs(win.addressBarAnchorRect.width - expected2UnfocusedW) <= 1.5,
                    "2-tab unfocused switched anchor \(win.addressBarAnchorRect) mismatch vs \(expected2UnfocusedW)"
                )

                win.isAddressBarFocused = true
                p064Pump(win: offscreenWin, host: stripHost) {
                    p064FindSubview(in: stripHost, as: FocusAwareURLTextField.self) != nil &&
                    abs(win.addressBarAnchorRect.width - expected2FocusedW) <= 1.5
                }
                try ptkAssert(
                    abs(win.addressBarAnchorRect.width - expected2FocusedW) <= 1.5,
                    "2-tab re-focused anchor \(win.addressBarAnchorRect) mismatch vs \(expected2FocusedW)"
                )

                // Transition 2 -> 1 tab cleanly -> anchor returns to 1-tab compact width
                env.appState.closeTab(tab2Id, in: win)
                p064Pump(win: offscreenWin, host: stripHost) {
                    win.visibleTabs.count == 1 &&
                    abs(win.addressBarAnchorRect.width - expected1TabW) <= 1.5
                }
                try ptkAssert(win.visibleTabs.count == 1 && win.activeTabId == tab1Id, "2->1 tab close must restore single active tab")
                try ptkAssert(
                    abs(win.addressBarAnchorRect.width - expected1TabW) <= 1.5,
                    "Post-close 1-tab anchor \(win.addressBarAnchorRect) mismatch vs \(expected1TabW)"
                )

                // 2. Key equality & single unified SwiftUI _AnimationModifier driver verification
                let states: [(Int, UUID?, Bool, Bool)] = [
                    (1, tab1Id, false, true),
                    (1, tab1Id, true, true),
                    (2, tab1Id, false, true),
                    (2, tab1Id, true, true),
                    (2, tab2Id, true, true),
                    (2, tab2Id, false, true),
                    (2, tab2Id, true, false),
                    (1, tab2Id, false, true),
                ]
                let keys = states.map {
                    P064CompactStripAnimationKey(
                        tabCount: $0.0,
                        activeTabId: $0.1,
                        isAddressBarFocused: $0.2,
                        isFocusedInWindow: $0.3
                    )
                }
                for i in keys.indices {
                    let dup = P064CompactStripAnimationKey(
                        tabCount: states[i].0,
                        activeTabId: states[i].1,
                        isAddressBarFocused: states[i].2,
                        isFocusedInWindow: states[i].3
                    )
                    try ptkAssert(keys[i] == dup, "Identical animation key tuple must compare equal")
                    for j in keys.indices where i != j {
                        try ptkAssert(
                            keys[i] != keys[j],
                            "Distinct (tabCount, activeTabId, isAddressBarFocused, isFocusedInWindow) states must yield distinct animation keys"
                        )
                    }
                }

                let headUnified = HeadUnifiedCompactStripView_P064(
                    stripWidth: stripAvail,
                    pillWidth: expected2FocusedW,
                    animKey: keys[3]
                )
                let headMods = p064InspectAnimationModifiers(in: headUnified.body)
                try ptkAssert(
                    headMods.count == 1 && headMods[0].animationKind == "Spring",
                    "Unified CompactStripAnimationKey strip must attach exactly 1 Spring _AnimationModifier, got \(headMods)"
                )

                for step in 0...8 {
                    let p = CGFloat(step) / 8.0
                    let synced = P064FocusRingSynchronizer.unifiedBounds(
                        fromWidth: expected2UnfocusedW,
                        toWidth: expected2FocusedW,
                        progress: p
                    )
                    let expectedRingW = synced.pillWidth + SafariMetrics.Toolbar.focusRingWidth
                    try ptkAssert(
                        abs(synced.ringWidth - expectedRingW) < 1e-6 &&
                        abs(synced.ringInset + SafariMetrics.Toolbar.focusRingWidth / 2.0) < 1e-6,
                        "Focus ring must stay strictly locked to expanding pill capsule at progress=\(p)"
                    )
                }
            },
            prefix: { prng, _ in
                let fromW = CGFloat(prng.nextInt(in: 210...260))
                let toW = CGFloat(prng.nextInt(in: 310...340))
                let stripW: CGFloat = 620
                let activeTabId = UUID()
                let offscreenWin = p064MakeOffscreenWindow(size: CGSize(width: stripW, height: SafariMetrics.TabBar.compactTrackHeight))
                defer {
                    offscreenWin.contentView = nil
                    offscreenWin.close()
                }

                var measuredPill: CGRect = .zero
                var measuredRing: CGRect = .zero
                let preFixUnfocused = PreFixCompactStripMultiDriverView_P064(
                    stripWidth: stripW,
                    pillWidth: fromW,
                    isFocused: false,
                    activeTabId: activeTabId,
                    tabCount: 1,
                    onPillMeasured: { measuredPill = $0 },
                    onRingMeasured: { measuredRing = $0 }
                )
                let host1 = p064LayoutHosting(
                    preFixUnfocused,
                    in: offscreenWin,
                    size: CGSize(width: stripW, height: SafariMetrics.TabBar.compactTrackHeight)
                )
                p064Pump(win: offscreenWin, host: host1) { measuredPill.width > 10 && measuredRing.width > 10 }

                let preFixFocused = PreFixCompactStripMultiDriverView_P064(
                    stripWidth: stripW,
                    pillWidth: toW,
                    isFocused: true,
                    activeTabId: activeTabId,
                    tabCount: 2,
                    onPillMeasured: { measuredPill = $0 },
                    onRingMeasured: { measuredRing = $0 }
                )
                let host2 = p064LayoutHosting(
                    preFixFocused,
                    in: offscreenWin,
                    size: CGSize(width: stripW, height: SafariMetrics.TabBar.compactTrackHeight)
                )
                p064Pump(win: offscreenWin, host: host2) { abs(measuredPill.width - toW) < 1.0 }

                let mods = p064InspectAnimationModifiers(in: preFixFocused.body)
                let hasIndependentBezierRing = mods.contains { $0.animationKind == "BezierAnimation" }
                let midT = prng.nextDouble(in: 0.06...0.16)
                let delta = P064FocusRingSynchronizer.desynchronizedFrameDelta(
                    fromWidth: fromW,
                    toWidth: toW,
                    elapsedSeconds: midT
                )
                let expectedMidRingW = delta.pillWidth + SafariMetrics.Toolbar.focusRingWidth

                try ptkAssert(
                    mods.count == 1 && !hasIndependentBezierRing && abs(delta.ringWidth - expectedMidRingW) < 0.01,
                    "BUG-064 pre-fix: PreFixCompactStripMultiDriverView_P064 mounted \(mods.count) conflicting _AnimationModifiers (BezierAnimation ring=\(hasIndependentBezierRing)); laid-out pill=\(measuredPill.width) ring=\(measuredRing.width), mid-frame ring=\(delta.ringWidth) diverged from pill+ring=\(expectedMidRingW) at t=\(midT)s"
                )
            }
        )
    }
}
