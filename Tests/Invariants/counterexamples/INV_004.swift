import AppKit
import Foundation

// MARK: - Private Mock Engine & Persistence Helpers (Scoped to INV_004)

@MainActor
private final class Inv004MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "136.0",
        cefVersion: "0",
        isGPUAccelerated: false,
        isSmoothScroll200HzEnabled: false,
        isChromeRuntime: false
    )

    private let placeholderView = NSView(frame: .zero)

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), placeholderView)
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { placeholderView }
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

private enum Inv004Harness {
    @MainActor
    static func withIsolatedAppState(
        seedHistory: [HistoryEntry]? = nil,
        _ body: (AppState, PersistenceManager, SettingsStore) throws -> Void
    ) throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv004_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: dir)
        defer {
            persistence.flushSync()
            try? FileManager.default.removeItem(at: dir)
        }

        var settings = BrowserSettings()
        settings.historyClearInterval = .afterOneYear
        persistence.save(settings, to: SettingsStore.settingsFilename, synchronous: true)
        if let seedHistory {
            persistence.save(seedHistory, to: AppState.historyFilename, synchronous: true)
        }

        let store = SettingsStore(persistence: persistence)
        let engine = Inv004MockEngine()
        let appState = AppState(engine: engine, settingsStore: store, persistence: persistence)
        try body(appState, persistence, store)
        persistence.flushSync()
    }

    static func isDescending(_ entries: [HistoryEntry]) -> Bool {
        guard entries.count > 1 else { return true }
        for i in 0..<(entries.count - 1) {
            if entries[i].visitedAt < entries[i + 1].visitedAt {
                return false
            }
        }
        return true
    }

    static func uniqueURLCount(_ entries: [HistoryEntry]) -> Int {
        Set(entries.map(\.urlString)).count
    }
}

// MARK: - INV-004 Counterexample Verifier

@MainActor
final class Inv004_HistoryInvariants: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-004",
            title: "History deduplication, uniqueness, 2000-entry cap & descending order violated on init/setter/canonicalization/clock-skew"
        ) { _ in
            var witnesses: [String] = []
            let now = Date()

            // CE-1: AppState.init loads malformed history.json (duplicates, >2000 entries, ascending timestamps)
            // without deduplicating, capping at 2000, or sorting descending.
            var malformed: [HistoryEntry] = []
            malformed.reserveCapacity(2006)
            let dupURL = "https://dup.example.com"
            malformed.append(HistoryEntry(title: "Dup Older", urlString: dupURL, visitedAt: now.addingTimeInterval(-3600), visitCount: 1))
            malformed.append(HistoryEntry(title: "Dup Newer", urlString: dupURL, visitedAt: now.addingTimeInterval(-1800), visitCount: 2))
            for i in 0..<2004 {
                // Intentionally ascending timestamps so index 0 is older than index 1.
                let ts = now.addingTimeInterval(-1700.0 + Double(i) * 0.5)
                malformed.append(HistoryEntry(
                    title: "Site \(i)",
                    urlString: "https://site-\(i).example.com",
                    visitedAt: ts,
                    visitCount: 1
                ))
            }

            try Inv004Harness.withIsolatedAppState(seedHistory: malformed) { appState, _, _ in
                let loaded = appState.history
                let dupMatches = loaded.filter { $0.urlString == dupURL }.count
                let uniqueCount = Inv004Harness.uniqueURLCount(loaded)
                let descending = Inv004Harness.isDescending(loaded)

                try ptkAssert(
                    loaded.count == 2006,
                    "Expected AppState.init to retain all 2006 entries from malformed history.json, got \(loaded.count)"
                )
                try ptkAssert(
                    dupMatches == 2 && uniqueCount == 2005,
                    "Expected duplicate '\(dupURL)' count=2 and unique=2005, got dup=\(dupMatches) unique=\(uniqueCount)"
                )
                try ptkAssert(
                    !descending,
                    "Expected loaded history from unsorted history.json to remain non-descending"
                )

                // Updating an existing duplicate URL via recordHistoryVisit leaves the second duplicate
                // orphaned in historyBuffer AND skips the >2000 eviction loop (which is only in the new-URL branch).
                appState.recordHistoryVisit(urlString: dupURL, title: "Dup Revisited")
                let afterRevisit = appState.history
                let dupAfterRevisit = afterRevisit.filter { $0.urlString == dupURL }.count
                try ptkAssert(
                    afterRevisit.count == 2006 && dupAfterRevisit == 2,
                    "Expected revisit of existing duplicate URL to remain uncapped (\(afterRevisit.count)) with orphaned duplicate (\(dupAfterRevisit))"
                )

                witnesses.append(
                    "CE-1(init load): count=\(loaded.count)>2000, dup('\(dupURL)')=\(dupMatches), unique=\(uniqueCount), descending=\(descending), postRevisitCount=\(afterRevisit.count)"
                )
            }

            // CE-2: AppState.history setter bypasses deduplication, 2000-entry cap, and descending sort.
            try Inv004Harness.withIsolatedAppState { appState, _, _ in
                var setterPayload: [HistoryEntry] = [
                    HistoryEntry(title: "Old", urlString: "https://setter-dup.example.com", visitedAt: now.addingTimeInterval(-500), visitCount: 1),
                    HistoryEntry(title: "New", urlString: "https://setter-dup.example.com", visitedAt: now.addingTimeInterval(-100), visitCount: 2),
                ]
                for i in 0..<2001 {
                    setterPayload.append(HistoryEntry(
                        title: "Setter \(i)",
                        urlString: "https://setter-\(i).example.com",
                        visitedAt: now.addingTimeInterval(-90.0 + Double(i) * 0.01),
                        visitCount: 1
                    ))
                }
                appState.history = setterPayload
                let actual = appState.history
                let dupCount = actual.filter { $0.urlString == "https://setter-dup.example.com" }.count
                try ptkAssert(
                    actual.count == 2003 && dupCount == 2 && !Inv004Harness.isDescending(actual),
                    "Expected AppState.history setter to retain 2003 entries with duplicates and unsorted order"
                )
                witnesses.append("CE-2(history.setter): count=\(actual.count)>2000, dup=2, descending=false")
            }

            // CE-3: Non-canonical URL variants ("https://apple.com", "https://apple.com/", "https://Apple.com")
            // are stored as separate history entries by recordHistoryVisit.
            try Inv004Harness.withIsolatedAppState { appState, _, _ in
                appState.recordHistoryVisit(urlString: "https://apple.com", title: "Apple")
                appState.recordHistoryVisit(urlString: "https://apple.com/", title: "Apple")
                appState.recordHistoryVisit(urlString: "https://Apple.com", title: "Apple")
                let h = appState.history
                try ptkAssert(
                    h.count == 3,
                    "Expected 3 uncanonicalized entries for apple.com variants, got \(h.count)"
                )
                witnesses.append(
                    "CE-3(non-canonical URLs): recorded \(h.count) entries for ['https://apple.com','https://apple.com/','https://Apple.com']"
                )
            }

            // CE-4: Backward wall-clock skew (or pre-existing future visitedAt) breaks descending order
            // because recordHistoryVisit prepends Date() without clamping or ordering against head.
            let futureVisit = HistoryEntry(
                title: "Pre-NTP Skew",
                urlString: "https://before-ntp.example.com",
                visitedAt: now.addingTimeInterval(3600),
                visitCount: 1
            )
            try Inv004Harness.withIsolatedAppState(seedHistory: [futureVisit]) { appState, _, _ in
                appState.recordHistoryVisit(urlString: "https://after-ntp.example.com", title: "Post-NTP")
                let h = appState.history
                try ptkAssert(
                    h.count == 2 && !Inv004Harness.isDescending(h),
                    "Expected backward clock skew to violate descending visitedAt order: \(h.map { ($0.urlString, $0.visitedAt.timeIntervalSince1970) })"
                )
                witnesses.append(
                    "CE-4(clock skew): history[0].visitedAt(\(h[0].visitedAt.timeIntervalSince1970)) < history[1].visitedAt(\(h[1].visitedAt.timeIntervalSince1970))"
                )
            }

            // Sanity check: verify the inductive step holds on clean state under monotonic clock + 2050 distinct URLs (plus revisits).
            try Inv004Harness.withIsolatedAppState { appState, _, _ in
                for i in 0..<2050 {
                    appState.recordHistoryVisit(
                        urlString: "https://example.com/item/\(i)",
                        title: "Clean \(i)"
                    )
                    if i % 10 == 0 && i > 0 {
                        appState.recordHistoryVisit(
                            urlString: "https://example.com/item/\(i - 1)",
                            title: "Revisit \(i - 1)"
                        )
                    }
                }
                let h = appState.history
                try ptkAssert(h.count == 2000, "Clean induction expected cap=2000, got \(h.count)")
                try ptkAssert(Inv004Harness.uniqueURLCount(h) == h.count, "Clean induction expected unique exact URLs")
                try ptkAssert(Inv004Harness.isDescending(h), "Clean induction expected descending order under monotonic clock")
            }

            return witnesses.joined(separator: "; ")
        }
    }
}
