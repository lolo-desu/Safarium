import AppKit
import Foundation

// MARK: - Lightweight Mock BrowserEngineProtocol (Zero WebKit/Chromium Dependency)

@MainActor
private final class BenchmarkMockEngine: BrowserEngineProtocol {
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

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), sharedView)
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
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
}

// MARK: - Deterministic FNV-1a Hasher

private struct Checksum {
    private(set) var value: UInt64 = 14_695_981_039_346_656_037

    mutating func mix(_ intVal: Int) {
        mix(UInt64(bitPattern: Int64(intVal)))
    }

    mutating func mix(_ uVal: UInt64) {
        var v = uVal
        for _ in 0..<8 {
            value ^= (v & 0xFF)
            value &*= 1_099_511_628_211
            v >>= 8
        }
    }

    mutating func mix(_ boolVal: Bool) {
        mix(boolVal ? 1 : 0)
    }

    mutating func mix(_ str: String) {
        for b in str.utf8 {
            value ^= UInt64(b)
            value &*= 1_099_511_628_211
        }
        value ^= 0xFF
        value &*= 1_099_511_628_211
    }
}

@inline(__always)
private func nowNs() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
}

@main
struct CompositeBenchmarkMain {
    @MainActor
    static func main() {
        var persistenceDirArg: String?
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--persistence-dir"), idx + 1 < args.count {
            persistenceDirArg = args[idx + 1]
        }

        let createdTempDir: URL?
        let tempDir: URL
        if let arg = persistenceDirArg {
            tempDir = URL(fileURLWithPath: arg, isDirectory: true)
            createdTempDir = nil
        } else {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("safarium_composite_bench_\(ProcessInfo.processInfo.processIdentifier)_\(UUID().uuidString)", isDirectory: true)
            tempDir = dir
            createdTempDir = dir
        }

        defer {
            if let createdTempDir {
                try? FileManager.default.removeItem(at: createdTempDir)
            }
        }

        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = BenchmarkMockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

        // MARK: - Step 1: Seed 5,000 nested bookmarks, 2,000 history entries, 500 tabs across 5 TabGroups

        let fixedBaseDate = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01T00:00:00Z
        let topics = [
            "Swift Concurrency", "WebKit Rendering", "Chromium Architecture", "Metal Shaders",
            "macOS Tahoe", "Privacy Protection", "Developer Docs", "API Reference",
            "Performance Tuning", "Browser Security", "Open Source", "Design Guidelines",
            "System Programming", "Networking Stack", "JavaScript Engine", "Memory Safety",
            "UI Layout", "Accessibility Guide", "Build Pipeline", "Release Notes"
        ]
        let domains = [
            "github.com", "developer.apple.com", "swift.org", "webkit.org",
            "chromium.org", "developer.mozilla.org", "news.ycombinator.com", "wikipedia.org",
            "google.com", "bilibili.com", "baidu.com", "apple.com",
            "stackoverflow.com", "rust-lang.org", "llvm.org", "w3.org"
        ]

        // 5,000 bookmarks: 25 favorites + 4,975 nested across 10 top folders x 10 subfolders (~50 leaves each)
        var favoritesChildren: [BookmarkItem] = []
        favoritesChildren.reserveCapacity(25)
        for i in 0..<25 {
            let dom = domains[i % domains.count]
            favoritesChildren.append(BookmarkItem.favorite(
                title: "Fav \(i) \(topics[i % topics.count])",
                urlString: "https://www.\(dom)/fav/\(i)"
            ))
        }
        var seededBookmarks: [BookmarkItem] = [
            BookmarkItem.folder(title: "个人收藏", children: favoritesChildren)
        ]

        var leafIdx = 25
        for top in 0..<10 {
            var subFolders: [BookmarkItem] = []
            subFolders.reserveCapacity(10)
            for sub in 0..<10 {
                let countInSub = (top == 9 && sub == 9) ? 25 : 50
                var leaves: [BookmarkItem] = []
                leaves.reserveCapacity(countInSub)
                for _ in 0..<countInSub {
                    let dom = domains[leafIdx % domains.count]
                    let topic = topics[leafIdx % topics.count]
                    leaves.append(BookmarkItem(
                        title: "Bookmark \(leafIdx) \(topic)",
                        urlString: "https://\(dom)/bm/\(top)/\(sub)/\(leafIdx)",
                        isFolder: false,
                        isFavorite: false,
                        createdAt: fixedBaseDate
                    ))
                    leafIdx += 1
                }
                subFolders.append(BookmarkItem.folder(title: "Subfolder \(top)-\(sub)", children: leaves))
            }
            seededBookmarks.append(BookmarkItem.folder(title: "Category \(top)", children: subFolders))
        }
        precondition(leafIdx == 5000, "Expected 5000 leaf bookmarks, got \(leafIdx)")
        appState.bookmarks = seededBookmarks

        // 2,000 history entries
        var seededHistory: [HistoryEntry] = []
        seededHistory.reserveCapacity(2000)
        for i in 0..<2000 {
            let dom = "site\(i % 200).\(domains[i % domains.count])"
            let topic = topics[i % topics.count]
            let visits = (i < 8) ? (1000 - i) : ((i % 20) + 1)
            seededHistory.append(HistoryEntry(
                title: "History \(i) \(topic)",
                urlString: "https://\(dom)/article/\(i)",
                domain: dom,
                visitedAt: Date().addingTimeInterval(-Double(i + 10) * 60.0),
                visitCount: visits
            ))
        }
        appState.history = seededHistory

        // 5 TabGroups + 500 tabs in a non-private window
        let groups: [TabGroup] = (0..<5).map { g in
            TabGroup(name: "Group \(g)", createdAt: fixedBaseDate)
        }
        appState.tabGroups = groups

        let windowState = appState.registerWindow(isPrivate: false, initialURL: "https://www.apple.com")
        guard let primaryHandle = windowState.tabs.first?.engineHandle else {
            fatalError("Expected primary tab handle from registerWindow")
        }

        var seededTabs: [TabItem] = []
        seededTabs.reserveCapacity(500)
        if var firstTab = windowState.tabs.first {
            firstTab.isPinned = true
            firstTab.groupId = groups[0].id
            seededTabs.append(firstTab)
        }
        for i in 1..<500 {
            let groupIdx = i % 5
            let isPinned = (i / 5) < 2 // first 2 per group pinned
            let dom = domains[i % domains.count]
            seededTabs.append(TabItem(
                urlString: "https://\(dom)/tab/\(i)",
                title: "Tab \(i) - \(topics[i % topics.count])",
                isPinned: isPinned,
                isPrivate: false,
                groupId: groups[groupIdx].id,
                lastAccessedAt: fixedBaseDate
            ))
        }
        windowState.tabs = seededTabs
        windowState.selectedTabGroupId = groups[0].id
        windowState.activeTabId = seededTabs[0].id

        // Prepare 200 distinct realistic queries (never repeated)
        var distinctQueries: [String] = []
        distinctQueries.reserveCapacity(200)
        let searchTerms = [
            "swift concurrency", "webkit rendering", "chromium tabs", "metal shader",
            "macos tahoe", "privacy stats", "developer guide", "api docs",
            "performance test", "security model", "open source", "design spec",
            "system call", "network layer", "js engine", "memory safety",
            "layout engine", "accessibility", "build script", "release notes"
        ]
        for i in 0..<200 {
            let q: String
            switch i % 5 {
            case 0:
                q = "Bookmark \(100 + i * 17)"
            case 1:
                q = "History \(200 + i * 7)"
            case 2:
                q = "\(searchTerms[i % searchTerms.count]) \(i)"
            case 3:
                q = "https://\(domains[i % domains.count])/path/\(i)"
            default:
                q = "中文查询 \(topics[i % topics.count]) \(i)"
            }
            distinctQueries.append(q)
        }
        precondition(Set(distinctQueries).count == 200, "Queries must be 200 distinct strings")

        // Prepare URL inputs for SafariumURL benchmark
        let urlInputs: [String] = [
            "https://www.apple.com/safari/",
            "https://github.com/apple/swift/issues?page=2",
            "http://developer.mozilla.org/en-US/docs/Web",
            "https://www.bilibili.com/video/BV1xx411c7mD",
            "safarium://start",
            "about:blank",
            "localhost:8080/api/v1/status",
            "127.0.0.1:3000/dashboard",
            "[::1]:8443/metrics",
            "webkit.org/blog/performance",
            "swift.org/documentation",
            "how to optimize swift string parsing",
            "macos 26 liquid glass",
            "www.google.com/search?q=safarium",
            "https://news.ycombinator.com/item?id=42000",
            "chromium.org/developers/design-documents",
            "   https://WWW.Wikipedia.ORG/wiki/Swift   ",
            "192.168.1.1/index.html",
            "中文搜索 测试查询",
            "apple.com"
        ]

        // Prepare DownloadItems for DownloadItem formatting benchmark
        let sampleDownloads: [DownloadItem] = [
            DownloadItem(id: 1, urlString: "https://example.com/a.dmg", filename: "a.dmg", fullPath: "/tmp/a.dmg", totalBytes: 104_857_600, receivedBytes: 52_428_800, percentComplete: 50, currentSpeed: 4_194_304, state: .inProgress),
            DownloadItem(id: 2, urlString: "https://example.com/b.zip", filename: "b.zip", fullPath: "/tmp/b.zip", totalBytes: 2_500_000, receivedBytes: 2_500_000, percentComplete: 100, currentSpeed: 0, state: .completed),
            DownloadItem(id: 3, urlString: "https://example.com/c.tar", filename: "c.tar", fullPath: "/tmp/c.tar", totalBytes: 0, receivedBytes: 1_024_000, percentComplete: 0, currentSpeed: 0, state: .inProgress),
            DownloadItem(id: 4, urlString: "https://example.com/d.pkg", filename: "d.pkg", fullPath: "/tmp/d.pkg", totalBytes: 8_388_608, receivedBytes: 1_000_000, percentComplete: 12, currentSpeed: 0, state: .canceled),
            DownloadItem(id: 5, urlString: "https://example.com/e.iso", filename: "e.iso", fullPath: "/tmp/e.iso", totalBytes: 0, receivedBytes: 0, percentComplete: 0, currentSpeed: 0, state: .interrupted)
        ]

        let trackerHosts = [
            "doubleclick.net", "google-analytics.com", "connect.facebook.net",
            "bat.bing.com", "criteo.com", "taboola.com", "hotjar.com",
            "mixpanel.com", "hm.baidu.com", "ads.tiktok.com"
        ]

        var checksum = Checksum()

        // MARK: - Step 2 & 3 (Timed): 300 history visits + 300 tracker blocks (+ flushSync on HEAD)
        let t1Start = nowNs()
        for i in 0..<300 {
            if i < 150 {
                // Re-visit existing entries [8..<158] (never touches top 8 frequentlyVisited [0..<8])
                let idx = 8 + i
                let dom = "site\(idx % 200).\(domains[idx % domains.count])"
                appState.recordHistoryVisit(
                    urlString: "https://\(dom)/article/\(idx)",
                    title: "Revisited \(idx)"
                )
            } else {
                let dom = domains[i % domains.count]
                appState.recordHistoryVisit(
                    urlString: "https://new\(i).\(dom)/visit/\(i)",
                    title: "New Visit \(i)"
                )
            }
        }
        for i in 0..<300 {
            let th = trackerHosts[i % trackerHosts.count]
            let ph = "news\(i % 10).example.com"
            appState.engine(engine, didBlockTracker: BrowserTrackerBlockEvent(
                tabHandle: primaryHandle,
                blockedHost: th,
                blockedURL: "https://\(th)/track/\(i).js",
                pageHost: ph,
                timestamp: fixedBaseDate
            ))
        }
        #if OPTIMIZED_HEAD
        persistence.flushSync()
        #endif
        let t1End = nowNs()
        let historyPrivacyNs = t1End &- t1Start

        // MARK: - Step 4 (Timed): 200 distinct groupedSuggestions queries
        let t2Start = nowNs()
        var suggestionCountTotal = 0
        for q in distinctQueries {
            let sections = appState.groupedSuggestions(for: q, in: windowState)
            for s in sections {
                suggestionCountTotal += s.items.count
                checksum.mix(s.title)
                for item in s.items {
                    checksum.mix(item.urlString)
                }
            }
        }
        let t2End = nowNs()
        let suggestionsNs = t2End &- t2Start
        checksum.mix(suggestionCountTotal)

        // MARK: - Step 5 (Timed): 200 batches of 500 SafariumURL calls
        let t3Start = nowNs()
        var urlByteSum = 0
        var searchQueryTrueCount = 0
        for _ in 0..<200 {
            for j in 0..<500 {
                let inp = urlInputs[j % urlInputs.count]
                let d = SafariumURL.displayDomain(for: inp)
                let n = SafariumURL.normalizedURLOrSearch(inp, searchEngine: .google)
                let sq = SafariumURL.isSearchQuery(inp)
                urlByteSum &+= d.utf8.count &+ n.utf8.count
                if sq { searchQueryTrueCount &+= 1 }
            }
        }
        let t3End = nowNs()
        let urlParsingNs = t3End &- t3Start
        checksum.mix(urlByteSum)
        checksum.mix(searchQueryTrueCount)

        // MARK: - Step 6 (Timed): 100 lookups across state & 500 tabs
        let allTabIds = windowState.tabs.map(\.id)
        let t4Start = nowNs()
        var stateAcc = 0
        for i in 0..<100 {
            let freq = appState.frequentlyVisitedSites
            let favs = appState.favoriteBookmarks
            let vis = windowState.visibleTabs
            stateAcc &+= freq.count &+ favs.count &+ vis.count
            for k in 0..<5 {
                let tid = allTabIds[(i * 5 + k) % allTabIds.count]
                if let idx = windowState.tabIndex(for: tid) {
                    stateAcc &+= idx
                }
            }
        }
        let t4End = nowNs()
        let stateLookupsNs = t4End &- t4Start
        checksum.mix(stateAcc)

        // MARK: - Step 7 (Timed): 200 DownloadItem formatting calls
        let t5Start = nowNs()
        var dlAcc = 0
        for i in 0..<200 {
            let item = sampleDownloads[i % sampleDownloads.count]
            dlAcc &+= item.formattedSize.utf8.count &+ item.formattedStatus.utf8.count
        }
        let t5End = nowNs()
        let downloadFmtNs = t5End &- t5Start
        checksum.mix(dlAcc)

        // MARK: - Step 8: Semantic State & Reloaded-from-Disk Verification
        checksum.mix(appState.history.count)
        for entry in appState.history.prefix(10) {
            checksum.mix(entry.urlString)
            checksum.mix(entry.title)
            checksum.mix(entry.visitCount)
        }
        for entry in appState.frequentlyVisitedSites {
            checksum.mix(entry.urlString)
            checksum.mix(entry.visitCount)
        }
        checksum.mix(appState.favoriteBookmarks.count)
        for fav in appState.favoriteBookmarks.prefix(10) {
            checksum.mix(fav.urlString)
        }
        checksum.mix(windowState.visibleTabs.count)
        checksum.mix(appState.privacyStats.totalTrackersBlocked)
        for (domain, count) in appState.privacyStats.blockedByDomain.sorted(by: { $0.key < $1.key }) {
            checksum.mix(domain)
            checksum.mix(count)
        }
        checksum.mix(appState.privacyStats.recentRecords.count)

        // Reload from disk via independent PersistenceManager
        let reloadPM = PersistenceManager(baseDirectory: tempDir)
        guard let diskHistory = reloadPM.load([HistoryEntry].self, from: AppState.historyFilename),
              let diskPrivacy = reloadPM.load(PrivacyStats.self, from: AppState.privacyStatsFilename)
        else {
            fputs("ERROR: Failed to reload history.json or privacy_stats.json from \(tempDir.path)\n", stderr)
            exit(2)
        }

        guard diskHistory.count == appState.history.count else {
            fputs("ERROR: Disk history count mismatch: \(diskHistory.count) vs \(appState.history.count)\n", stderr)
            exit(3)
        }
        guard diskPrivacy.totalTrackersBlocked == appState.privacyStats.totalTrackersBlocked,
              diskPrivacy.blockedByDomain == appState.privacyStats.blockedByDomain,
              diskPrivacy.recentRecords.count == appState.privacyStats.recentRecords.count
        else {
            fputs("ERROR: Disk privacyStats mismatch\n", stderr)
            exit(4)
        }

        var diskChecksum = Checksum()
        diskChecksum.mix(diskHistory.count)
        for entry in diskHistory.prefix(20) {
            diskChecksum.mix(entry.urlString)
            diskChecksum.mix(entry.title)
            diskChecksum.mix(entry.domain)
            diskChecksum.mix(entry.visitCount)
        }
        diskChecksum.mix(diskPrivacy.totalTrackersBlocked)
        for (domain, count) in diskPrivacy.blockedByDomain.sorted(by: { $0.key < $1.key }) {
            diskChecksum.mix(domain)
            diskChecksum.mix(count)
        }
        for rec in diskPrivacy.recentRecords.prefix(20) {
            diskChecksum.mix(rec.blockedHost)
            diskChecksum.mix(rec.pageHost)
        }

        let totalNs = historyPrivacyNs &+ suggestionsNs &+ urlParsingNs &+ stateLookupsNs &+ downloadFmtNs
        let json = """
        {
          "history_privacy_write_ms": \(String(format: "%.6f", Double(historyPrivacyNs) / 1_000_000.0)),
          "grouped_suggestions_ms": \(String(format: "%.6f", Double(suggestionsNs) / 1_000_000.0)),
          "url_parsing_ms": \(String(format: "%.6f", Double(urlParsingNs) / 1_000_000.0)),
          "state_lookups_ms": \(String(format: "%.6f", Double(stateLookupsNs) / 1_000_000.0)),
          "download_formatting_ms": \(String(format: "%.6f", Double(downloadFmtNs) / 1_000_000.0)),
          "composite_total_ms": \(String(format: "%.6f", Double(totalNs) / 1_000_000.0)),
          "checksum": "\(String(format: "%016llx", checksum.value))",
          "disk_checksum": "\(String(format: "%016llx", diskChecksum.value))",
          "history_count": \(diskHistory.count),
          "trackers_blocked": \(diskPrivacy.totalTrackersBlocked)
        }
        """
        print(json)
    }
}
