import AppKit
import Combine
import Foundation

// MARK: - Isolated Test Doubles (File-Scoped)

@MainActor
private final class MockBrowserEngine_P041_P042: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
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

/// Pre-fix (1963f64~1) mirror: `@Published addressBarAnchorRect` directly on the window state with no 0.5pt threshold.
@MainActor
private final class PreFixWindowAnchorModel_P041: ObservableObject {
    @Published var addressBarAnchorRect: CGRect = .zero
}

/// Pre-fix (1963f64~1) mirror: random UUID identity and per-render `Date()` evaluation.
private struct PreFixSuggestion_P042: Identifiable, Equatable {
    let id: UUID
    let title: String
    let subtitle: String

    init(title: String, subtitle: String) {
        self.id = UUID()
        self.title = title
        self.subtitle = subtitle
    }
}

@MainActor
private func makeIsolatedAppState() -> (appState: AppState, engine: MockBrowserEngine_P041_P042, persistence: PersistenceManager, tempDir: URL) {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p041_p042_\(UUID().uuidString)", isDirectory: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let engine = MockBrowserEngine_P041_P042()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    return (appState, engine, persistence, tempDir)
}

private func timestampRank(_ text: String) -> (tier: Int, value: Int)? {
    if text == "刚刚" { return (0, 0) }
    let parts = text.split(separator: " ")
    guard parts.count == 2, let n = Int(parts[0]) else { return nil }
    switch parts[1] {
    case "秒钟前": return (1, n)
    case "分钟前": return (2, n)
    case "小时前": return (3, n)
    case "天前": return (4, n)
    default: return nil
    }
}

private func expectedRelativeText(elapsedSeconds e: Int) -> String {
    if e < 5 { return "刚刚" }
    if e < 60 { return "\(e) 秒钟前" }
    if e < 3600 { return "\(e / 60) 分钟前" }
    return e < 86_400 ? "\(e / 3600) 小时前" : "\(e / 86_400) 天前"
}

// MARK: - Shard_P041_P042

@MainActor
public final class Shard_P041_P042: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP041(into: registry)
        registerP042(into: registry)
    }

    private static func registerP041(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-041",
            propId: "P041",
            title: "AddressBarAnchorState threshold & batched navigation metadata update",
            commit: "1963f64",
            head: { prng, trial in
                let env = makeIsolatedAppState()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let win = env.appState.registerWindow(isPrivate: true, initialURL: "https://initial-\(trial).example.com")
                defer { env.appState.unregisterWindow(win) }

                var bag: Set<AnyCancellable> = []
                var windowChanges = 0
                var anchorChanges = 0
                win.objectWillChange.sink { _ in windowChanges += 1 }.store(in: &bag)
                win.addressBarAnchor.objectWillChange.sink { _ in anchorChanges += 1 }.store(in: &bag)

                // 1. AddressBarAnchorState isolates updates from BrowserWindowState and suppresses < 0.5pt jitter
                let baseRect = CGRect(
                    x: prng.nextDouble(in: 40.0...400.0),
                    y: prng.nextDouble(in: 8.0...60.0),
                    width: prng.nextDouble(in: 180.0...800.0),
                    height: prng.nextDouble(in: 24.0...44.0)
                )
                win.addressBarAnchor.updateIfNeeded(baseRect)
                try ptkAssert(anchorChanges == 1, "Initial valid rect should publish once on AddressBarAnchorState")
                try ptkAssert(windowChanges == 0, "AddressBarAnchorState update must not emit BrowserWindowState.objectWillChange")
                try ptkAssert(win.addressBarAnchor.rect == baseRect, "Stored rect should equal initial rect")

                // Sub-0.5pt jitter and degenerate <= 1pt rects must be suppressed
                for _ in 0..<8 {
                    let jitterRect = CGRect(
                        x: baseRect.origin.x + prng.nextDouble(in: -0.49...0.49),
                        y: baseRect.origin.y + prng.nextDouble(in: -0.49...0.49),
                        width: baseRect.size.width + prng.nextDouble(in: -0.49...0.49),
                        height: baseRect.size.height + prng.nextDouble(in: -0.49...0.49)
                    )
                    win.addressBarAnchorRect = jitterRect
                    try ptkAssert(anchorChanges == 1, "Sub-0.5pt jitter must not trigger AddressBarAnchorState.objectWillChange")
                    try ptkAssert(windowChanges == 0, "Sub-0.5pt jitter must not trigger BrowserWindowState.objectWillChange")
                    try ptkAssert(win.addressBarAnchor.rect == baseRect, "Stored rect must remain unchanged under < 0.5pt jitter")
                }

                let degenerateRect = CGRect(x: 100, y: 20, width: prng.nextDouble(in: 0.0...1.0), height: 28)
                win.addressBarAnchor.updateIfNeeded(degenerateRect)
                try ptkAssert(anchorChanges == 1 && win.addressBarAnchor.rect == baseRect, "Degenerate rect (width <= 1) must be ignored")

                // Significant (> 0.5pt) geometry change must propagate on AddressBarAnchorState only
                let axis = prng.nextInt(in: 0...3)
                let delta = prng.nextDouble(in: 0.55...25.0) * (prng.nextBool() ? 1.0 : -1.0)
                let shiftedRect = CGRect(
                    x: baseRect.origin.x + (axis == 0 ? delta : 0.0),
                    y: baseRect.origin.y + (axis == 1 ? delta : 0.0),
                    width: max(20.0, baseRect.size.width + (axis == 2 ? delta : 0.0)),
                    height: max(12.0, baseRect.size.height + (axis == 3 ? delta : 0.0))
                )
                win.addressBarAnchor.updateIfNeeded(shiftedRect)
                try ptkAssert(anchorChanges == 2, "Rect delta > 0.5pt must emit AddressBarAnchorState.objectWillChange")
                try ptkAssert(windowChanges == 0, "Significant anchor change must still not invalidate BrowserWindowState")
                try ptkAssert(win.addressBarAnchor.rect == shiftedRect, "Stored rect must update on > 0.5pt delta")

                // 2. AppState.engine(_:didUpdateNavigationState:) batches all TabItem mutations cleanly
                guard let handle = win.activeTab?.engineHandle else {
                    try ptkFail("Expected active tab to have an engineHandle")
                }

                let urlA = "https://\(prng.nextASCIIString(minLength: 3, maxLength: 10)).example.com/p/\(trial)"
                let titleA = "Title-\(prng.nextASCIIString(minLength: 3, maxLength: 12))"
                let navA = BrowserNavigationState(
                    urlString: urlA,
                    title: titleA,
                    isLoading: true,
                    loadingProgress: prng.nextDouble(in: 0.15...0.95),
                    canGoBack: prng.nextBool(),
                    canGoForward: prng.nextBool(),
                    isHTTPS: true,
                    certificate: BrowserCertificateInfo(isSecure: true, subjectName: "example.com", issuerName: "CA"),
                    faviconURL: "https://example.com/fav-\(trial).png",
                    isAudioPlaying: prng.nextBool(),
                    isMuted: prng.nextBool(),
                    zoomFactor: prng.nextDouble(in: 0.75...1.75)
                )

                windowChanges = 0
                env.appState.engine(env.engine, didUpdateNavigationState: navA, for: handle)
                try ptkAssert(windowChanges == 1, "Batched 12-field didUpdateNavigationState must emit at most 1 window objectWillChange, got \(windowChanges)")

                // Replaying identical navigation state must emit 0 objectWillChange events
                windowChanges = 0
                for _ in 0..<5 {
                    env.appState.engine(env.engine, didUpdateNavigationState: navA, for: handle)
                }
                try ptkAssert(windowChanges == 0, "Identical didUpdateNavigationState replays must emit 0 objectWillChange events, got \(windowChanges)")

                // Mutating multiple fields at once must still coalesce into a single write
                let navB = BrowserNavigationState(
                    urlString: urlA + "/next",
                    title: titleA + "-next",
                    isLoading: false,
                    loadingProgress: 1.0,
                    canGoBack: !navA.canGoBack,
                    canGoForward: !navA.canGoForward,
                    isHTTPS: false,
                    certificate: nil,
                    faviconURL: "https://example.com/fav2-\(trial).png",
                    isAudioPlaying: !navA.isAudioPlaying,
                    isMuted: !navA.isMuted,
                    zoomFactor: navA.zoomFactor + 0.25
                )
                windowChanges = 0
                env.appState.engine(env.engine, didUpdateNavigationState: navB, for: handle)
                try ptkAssert(windowChanges == 1, "Multi-field navigation update must batch into 1 objectWillChange, got \(windowChanges)")

                // Hover URL deduplication
                windowChanges = 0
                env.appState.engine(env.engine, didHoverURL: "https://hover.example.com/\(trial)", for: handle)
                env.appState.engine(env.engine, didHoverURL: "  https://hover.example.com/\(trial)  ", for: handle)
                try ptkAssert(windowChanges == 1, "Duplicate hoverURL must emit only 1 window objectWillChange, got \(windowChanges)")
            },
            prefix: { prng, _ in
                // Pre-fix (1963f64~1): un-throttled @Published addressBarAnchorRect directly on window state
                let preFixWin = PreFixWindowAnchorModel_P041()
                var bag: Set<AnyCancellable> = []
                var windowChanges = 0
                preFixWin.objectWillChange.sink { _ in windowChanges += 1 }.store(in: &bag)

                let baseRect = CGRect(
                    x: prng.nextDouble(in: 40.0...400.0),
                    y: prng.nextDouble(in: 8.0...60.0),
                    width: prng.nextDouble(in: 180.0...800.0),
                    height: prng.nextDouble(in: 24.0...44.0)
                )
                preFixWin.addressBarAnchorRect = baseRect
                windowChanges = 0

                let jitterRect = CGRect(
                    x: baseRect.origin.x + prng.nextDouble(in: 0.05...0.45),
                    y: baseRect.origin.y + prng.nextDouble(in: -0.45 ... -0.05),
                    width: baseRect.size.width + prng.nextDouble(in: 0.05...0.45),
                    height: baseRect.size.height
                )
                preFixWin.addressBarAnchorRect = jitterRect

                try ptkAssert(windowChanges == 0, "Pre-fix @Published addressBarAnchorRect churned window objectWillChange (\(windowChanges)x) on <0.5pt jitter")
            }
        )
    }

    private static func registerP042(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-042",
            propId: "P042",
            title: "Deterministic suggestion reference date & monotonic relativeTimestampText",
            commit: "1963f64",
            head: { prng, trial in
                let baseDate = Date(timeIntervalSince1970: 1_750_000_000.0 + Double(prng.nextInt(in: 0...10_000_000)))
                let rec = RecentSearchRecord(query: "safarium test \(trial)", timestamp: baseDate)

                // 1. Determinism and monotonicity of relativeTimestampText(now:) across 0..200_000s
                let offsetA = prng.nextInt(in: 0...200_000)
                let offsetB = prng.nextInt(in: offsetA...200_000)
                let nowA = baseDate.addingTimeInterval(Double(offsetA))
                let nowB = baseDate.addingTimeInterval(Double(offsetB))

                let textA1 = rec.relativeTimestampText(now: nowA)
                let textA2 = rec.relativeTimestampText(now: nowA)
                let textB = rec.relativeTimestampText(now: nowB)

                try ptkAssert(textA1 == textA2, "relativeTimestampText(now:) must be deterministic for fixed now")
                try ptkAssert(textA1 == expectedRelativeText(elapsedSeconds: offsetA), "Unexpected text '\(textA1)' for offset \(offsetA)")
                try ptkAssert(textB == expectedRelativeText(elapsedSeconds: offsetB), "Unexpected text '\(textB)' for offset \(offsetB)")

                guard let rankA = timestampRank(textA1), let rankB = timestampRank(textB) else {
                    try ptkFail("Unrecognized relativeTimestampText format: '\(textA1)' / '\(textB)'")
                }
                let nonDecreasing = (rankA.tier < rankB.tier) || (rankA.tier == rankB.tier && rankA.value <= rankB.value)
                try ptkAssert(nonDecreasing, "relativeTimestampText not monotonic: offset \(offsetA)->'\(textA1)' vs \(offsetB)->'\(textB)'")

                // 2. BrowserWindowState.suggestionReferenceDate freezes relative timestamps and ids in groupedSuggestions
                let env = makeIsolatedAppState()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let win = env.appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                defer { env.appState.unregisterWindow(win) }

                let query = "swift \(prng.nextASCIIString(minLength: 4, maxLength: 10)) \(trial)"
                let searchRecord = RecentSearchRecord(query: query, timestamp: baseDate)
                env.appState.recentSearches = [searchRecord]

                win.isAddressBarFocused = true
                win.addressBarDraftText = query
                let frozenRef = baseDate.addingTimeInterval(Double(offsetA))
                win.suggestionReferenceDate = frozenRef

                let sections1 = env.appState.groupedSuggestions(for: query, in: win)
                let sections2 = env.appState.groupedSuggestions(for: query, in: win)

                try ptkAssert(sections1 == sections2, "groupedSuggestions must be deterministic within same focus/query session")
                try ptkAssert(win.suggestionReferenceDate == frozenRef, "suggestionReferenceDate must remain frozen without focus/draft change")

                let recentItems = sections1.flatMap(\.items).filter { $0.kind == .recentSearch && $0.title == query }
                try ptkAssert(recentItems.count == 1, "Expected matching recentSearch suggestion for query '\(query)'")
                let item = recentItems[0]
                try ptkAssert(item.subtitle == textA1, "Suggestion subtitle '\(item.subtitle)' must use frozen suggestionReferenceDate ('\(textA1)')")
                let expectedID = "recentSearch|\(item.urlString.lowercased())|\(query.lowercased())"
                try ptkAssert(item.id == expectedID, "AddressBarSuggestion.id must be deterministic ('\(item.id)' != '\(expectedID)')")

                // Changing draft text refreshes suggestionReferenceDate
                let prevRef = Date(timeIntervalSince1970: 1_000_000)
                win.suggestionReferenceDate = prevRef
                win.addressBarDraftText = query + " x"
                try ptkAssert(win.suggestionReferenceDate > prevRef, "Editing addressBarDraftText must refresh suggestionReferenceDate")
            },
            prefix: { prng, trial in
                // Pre-fix (1963f64~1): random UUID() per suggestion AND un-frozen Date() drift between renders
                let baseDate = Date(timeIntervalSince1970: 1_750_000_000.0)
                let rec = RecentSearchRecord(query: "drift query \(trial)", timestamp: baseDate)
                let initialAge = prng.nextInt(in: 10...45)
                let drift = prng.nextInt(in: 1...10)

                let render1 = PreFixSuggestion_P042(
                    title: rec.query,
                    subtitle: rec.relativeTimestampText(now: baseDate.addingTimeInterval(Double(initialAge)))
                )
                let render2 = PreFixSuggestion_P042(
                    title: rec.query,
                    subtitle: rec.relativeTimestampText(now: baseDate.addingTimeInterval(Double(initialAge + drift)))
                )

                try ptkAssert(
                    render1 == render2 && render1.id == render2.id && render1.subtitle == render2.subtitle,
                    "Pre-fix suggestion drifted across renders: id1=\(render1.id) vs id2=\(render2.id), '\(render1.subtitle)' -> '\(render2.subtitle)'"
                )
            }
        )
    }
}
