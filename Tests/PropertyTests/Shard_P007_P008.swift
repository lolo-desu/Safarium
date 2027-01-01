import AppKit
import Foundation
import SwiftUI

private struct P007Sample: Sendable {
    var enableSmartSearchField: Bool
    var includeSearchEngineSuggestions: Bool
    var queryToken: String
    var searchEngine: SearchEngineKind
}

private struct P008Sample: Sendable {
    var matchCount: Int
    var activeMatchOrdinal: Int
}

@MainActor
final class Shard_P007_P008: PropertyTestShard {
    private final class MockEngine: BrowserEngineProtocol {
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

        private let dummyView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))

        func initialize(configuration: BrowserEngineConfiguration) throws {}
        func shutdown() {}
        func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
            (BrowserTabHandle(), dummyView)
        }
        func destroyTab(_ tab: BrowserTabHandle) {}
        func view(for tab: BrowserTabHandle) -> NSView? { dummyView }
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

    private static var cachedHarness: (appState: AppState, windowState: BrowserWindowState)?

    private static func harness() -> (appState: AppState, windowState: BrowserWindowState) {
        if let existing = cachedHarness { return existing }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium-ptk-p007-p008-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let appState = AppState(engine: MockEngine(), settingsStore: settingsStore, persistence: persistence)
        let windowState = BrowserWindowState(isPrivate: false, appState: appState)
        cachedHarness = (appState, windowState)
        return (appState, windowState)
    }

    private static func configureP007State(_ sample: P007Sample) -> (AppState, BrowserWindowState) {
        let (appState, windowState) = harness()
        let token = sample.queryToken

        appState.settingsStore.settings.enableSmartSearchField = sample.enableSmartSearchField
        appState.settingsStore.settings.includeSearchEngineSuggestions = sample.includeSearchEngineSuggestions
        appState.settingsStore.settings.searchEngine = sample.searchEngine

        appState.bookmarks = [
            BookmarkItem(
                title: "\(token) Bookmark Guide",
                urlString: "https://bm.\(token).example.org/docs"
            )
        ]
        appState.history = [
            HistoryEntry(
                title: "\(token) History Article",
                urlString: "https://hist.\(token).example.net/read",
                domain: "hist.\(token).example.net"
            )
        ]
        appState.recentSearches = [
            RecentSearchRecord(query: "\(token) recent")
        ]
        windowState.liveSearchSuggestions = [
            AddressBarSuggestion(
                kind: .search,
                title: "\(token) live",
                subtitle: sample.searchEngine.displayName,
                urlString: sample.searchEngine.searchURL(for: "\(token) live"),
                systemImage: "magnifyingglass",
                sectionTitle: sample.searchEngine.suggestionsSectionTitle
            )
        ]
        windowState.isAddressBarFocused = true
        windowState.addressBarDraftText = token
        return (appState, windowState)
    }

    private static func assertP007Invariant(
        items: [AddressBarSuggestion],
        sample: P007Sample,
        label: String
    ) throws {
        if !sample.enableSmartSearchField {
            try ptkAssert(
                items.isEmpty,
                "\(label): expected empty suggestions when enableSmartSearchField=false, got \(items.map(\.kind.rawValue))"
            )
            return
        }

        if !sample.includeSearchEngineSuggestions {
            try ptkAssert(
                items.allSatisfy { $0.kind != .search && $0.kind != .recentSearch },
                "\(label): expected no .search/.recentSearch items when includeSearchEngineSuggestions=false, got \(items.map(\.kind.rawValue))"
            )
            try ptkAssert(
                items.contains(where: { $0.kind == .bookmark }),
                "\(label): expected matching bookmark to remain when includeSearchEngineSuggestions=false"
            )
            try ptkAssert(
                items.contains(where: { $0.kind == .history }),
                "\(label): expected matching history to remain when includeSearchEngineSuggestions=false"
            )
        } else {
            try ptkAssert(
                items.contains(where: { $0.kind == .search }),
                "\(label): expected .search item when both suggestion toggles are true"
            )
            try ptkAssert(
                items.contains(where: { $0.kind == .bookmark }),
                "\(label): expected matching bookmark when both suggestion toggles are true"
            )
            try ptkAssert(
                items.contains(where: { $0.kind == .history }),
                "\(label): expected matching history when both suggestion toggles are true"
            )
        }
    }

    private static func collectStrings(from value: Any, into out: inout [String], depth: Int = 0) {
        guard depth < 12 else { return }
        if let s = value as? String {
            out.append(s)
            return
        }
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .class { return }
        for child in mirror.children {
            collectStrings(from: child.value, into: &out, depth: depth + 1)
        }
    }

    private static func extractRenderedTexts(from value: Any, into out: inout [String], depth: Int = 0) {
        guard depth < 32 else { return }
        if value is Text {
            collectStrings(from: value, into: &out)
            return
        }
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .class { return }
        for child in mirror.children {
            extractRenderedTexts(from: child.value, into: &out, depth: depth + 1)
        }
    }

    private static func extractMatchCounterText(from view: SafariFindBarView) throws -> String {
        var rawTexts: [String] = []
        extractRenderedTexts(from: view.body, into: &rawTexts)
        let staticLabels: Set<String> = ["包含", "区分大小写", "完成", "搜索"]
        let candidates = rawTexts.filter { !$0.isEmpty && !staticLabels.contains($0) }
        try ptkAssert(
            candidates.count == 1,
            "Expected exactly 1 matchCounterText node in SafariFindBarView, found \(candidates)"
        )
        return candidates[0]
    }

    private static func assertMatchCounterInvariant(
        counterText: String,
        sample: P008Sample,
        label: String
    ) throws {
        if sample.matchCount == 0 {
            try ptkAssert(
                counterText == "未找到",
                "\(label): expected '未找到' when matchCount == 0, got '\(counterText)'"
            )
            return
        }

        let parts = counterText.components(separatedBy: " / ")
        try ptkAssert(
            parts.count == 2,
            "\(label): expected 'ordinal / matchCount' format, got '\(counterText)'"
        )
        guard let ordinal = Int(parts[0]), let total = Int(parts[1]) else {
            try ptkFail("\(label): non-integer match counter '\(counterText)'")
        }
        try ptkAssert(
            total == sample.matchCount,
            "\(label): expected total == \(sample.matchCount), got \(total) in '\(counterText)'"
        )
        try ptkAssert(
            ordinal >= 1 && ordinal <= sample.matchCount,
            "\(label): ordinal \(ordinal) out of clamped bounds 1...\(sample.matchCount) in '\(counterText)'"
        )
        let expectedOrdinal = min(sample.matchCount, max(1, sample.activeMatchOrdinal))
        try ptkAssert(
            ordinal == expectedOrdinal,
            "\(label): expected clamped ordinal \(expectedOrdinal), got \(ordinal)"
        )
    }

    override class func register(into registry: PropertyTestRegistry) {
        let queryPool = ["swift", "webkit", "tahoe", "safarium", "chromium", "quantum", "galileo"]

        registry.registerForAll(
            bugId: "BUG-007",
            propId: "P007",
            title: "enableSmartSearchField vs includeSearchEngineSuggestions",
            commit: "32272a0",
            generate: { prng, trial in
                switch trial {
                case 0:
                    return P007Sample(
                        enableSmartSearchField: false,
                        includeSearchEngineSuggestions: true,
                        queryToken: "swift",
                        searchEngine: .google
                    )
                case 1:
                    return P007Sample(
                        enableSmartSearchField: true,
                        includeSearchEngineSuggestions: false,
                        queryToken: "webkit",
                        searchEngine: .bing
                    )
                case 2:
                    return P007Sample(
                        enableSmartSearchField: false,
                        includeSearchEngineSuggestions: false,
                        queryToken: "tahoe",
                        searchEngine: .duckDuckGo
                    )
                case 3:
                    return P007Sample(
                        enableSmartSearchField: true,
                        includeSearchEngineSuggestions: true,
                        queryToken: "safarium",
                        searchEngine: .baidu
                    )
                default:
                    let token = prng.nextBool(probability: 0.5)
                        ? prng.pick(from: queryPool)
                        : prng.nextASCIIString(minLength: 3, maxLength: 10, alphabet: "abcdefghijklmnopqrstuvwxyz")
                    return P007Sample(
                        enableSmartSearchField: prng.nextBool(),
                        includeSearchEngineSuggestions: prng.nextBool(),
                        queryToken: token,
                        searchEngine: prng.pick(from: SearchEngineKind.allCases)
                    )
                }
            },
            shrink: { sample in
                var out: [P007Sample] = []
                for shortened in Shrink.string(sample.queryToken) where shortened.count >= 2 && SafariumURL.isSearchQuery(shortened) {
                    var copy = sample
                    copy.queryToken = shortened
                    out.append(copy)
                }
                return out
            },
            describe: { s in
                "(enableSmartSearchField=\(s.enableSmartSearchField), includeSearchEngineSuggestions=\(s.includeSearchEngineSuggestions), query=\"\(s.queryToken)\", engine=\(s.searchEngine.rawValue))"
            },
            head: { sample in
                let (appState, windowState) = configureP007State(sample)
                try ptkAssert(
                    SafariumURL.isSearchQuery(sample.queryToken),
                    "Generated token '\(sample.queryToken)' must classify as search query"
                )
                let rawAll = appState.suggestions(for: sample.queryToken)
                try ptkAssert(rawAll.contains(where: { $0.kind == .bookmark }), "Baseline suggestions(for:) missing bookmark")
                try ptkAssert(rawAll.contains(where: { $0.kind == .history }), "Baseline suggestions(for:) missing history")
                try ptkAssert(rawAll.contains(where: { $0.kind == .search }), "Baseline suggestions(for:) missing search")

                let grouped = appState.groupedSuggestions(for: sample.queryToken, in: windowState).flatMap(\.items)
                try assertP007Invariant(items: grouped, sample: sample, label: "head")
            },
            prefix: { sample in
                let (appState, windowState) = configureP007State(sample)
                // 32272a0~1 SafariAddressBarView.suggestions coupling:
                // gated everything on includeSearchEngineSuggestions and ignored enableSmartSearchField.
                let preFixSuggestions: [AddressBarSuggestion] = (windowState.isAddressBarFocused && appState.settingsStore.settings.includeSearchEngineSuggestions)
                    ? appState.suggestions(for: windowState.addressBarDraftText)
                    : []
                try assertP007Invariant(items: preFixSuggestions, sample: sample, label: "prefix")
            }
        )

        registry.registerForAll(
            bugId: "BUG-008",
            propId: "P008",
            title: "Find bar matchCounterText clamping",
            commit: "32272a0",
            generate: { prng, trial in
                switch trial {
                case 0: return P008Sample(matchCount: 5, activeMatchOrdinal: 0)
                case 1: return P008Sample(matchCount: 5, activeMatchOrdinal: 6)
                case 2: return P008Sample(matchCount: 0, activeMatchOrdinal: 0)
                case 3: return P008Sample(matchCount: 500, activeMatchOrdinal: -10)
                case 4: return P008Sample(matchCount: 500, activeMatchOrdinal: 510)
                default:
                    return P008Sample(
                        matchCount: prng.nextInt(in: 0...500),
                        activeMatchOrdinal: prng.nextInt(in: -10...510)
                    )
                }
            },
            shrink: { sample in
                Shrink.pair(
                    (sample.matchCount, sample.activeMatchOrdinal),
                    shrinkA: { v in Shrink.int(v).filter { $0 >= 0 && $0 <= 500 } },
                    shrinkB: { v in Shrink.int(v).filter { $0 >= -10 && $0 <= 510 } }
                ).map { P008Sample(matchCount: $0.0, activeMatchOrdinal: $0.1) }
            },
            describe: { s in
                "BrowserFindResult(activeMatchOrdinal: \(s.activeMatchOrdinal), matchCount: \(s.matchCount))"
            },
            head: { sample in
                let (appState, windowState) = harness()
                windowState.findQuery = "safari"
                windowState.findMatchCase = false
                windowState.findResult = BrowserFindResult(
                    tabHandle: BrowserTabHandle(),
                    activeMatchOrdinal: sample.activeMatchOrdinal,
                    matchCount: sample.matchCount,
                    isFinalUpdate: true
                )
                let findBar = SafariFindBarView(appState: appState, windowState: windowState)
                let counterText = try extractMatchCounterText(from: findBar)
                try assertMatchCounterInvariant(counterText: counterText, sample: sample, label: "head")
            },
            prefix: { sample in
                let result = BrowserFindResult(
                    tabHandle: BrowserTabHandle(),
                    activeMatchOrdinal: sample.activeMatchOrdinal,
                    matchCount: sample.matchCount,
                    isFinalUpdate: true
                )
                // 32272a0~1 SafariFindBarView.matchCounterText: un-clamped interpolation
                let preFixCounterText = result.matchCount == 0
                    ? "未找到"
                    : "\(result.activeMatchOrdinal) / \(result.matchCount)"
                try assertMatchCounterInvariant(counterText: preFixCounterText, sample: sample, label: "prefix")
            }
        )
    }
}
