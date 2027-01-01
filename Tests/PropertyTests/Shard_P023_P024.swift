import AppKit
import Foundation
import SwiftUI

// MARK: - Lightweight Mock Engine for Property Tests

@MainActor
private final class ShardP023P024MockEngine: BrowserEngineProtocol {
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

// MARK: - P023 Models & Helpers

private struct P023LeafSpec {
    let title: String
    let url: String
}

private struct P023FolderSpec {
    let title: String
    let leaves: [P023LeafSpec]
    let subfolders: [P023FolderSpec]
}

private struct P023ReadingListSpec {
    let title: String
    let url: String
    let summary: String
    let isRead: Bool
    let addedAt: Date
}

private struct P023Sample {
    let trial: Int
    let useBinaryPlist: Bool
    let barDirectLeaves: [P023LeafSpec]      // First leaf overlaps pre-existing favorite
    let barSubfolders: [P023FolderSpec]
    let menuLeaves: [P023LeafSpec]
    let menuSubfolders: [P023FolderSpec]
    let readingListEntries: [P023ReadingListSpec] // First entry overlaps pre-existing reading list item
    let historyLeaves: [P023LeafSpec]

    var plistFormat: PropertyListSerialization.PropertyListFormat {
        useBinaryPlist ? .binary : .xml
    }

    var allBarNestedLeafURLs: [String] {
        func collect(_ folders: [P023FolderSpec]) -> [String] {
            folders.flatMap { $0.leaves.map(\.url) + collect($0.subfolders) }
        }
        return collect(barSubfolders)
    }

    var allMenuLeafURLs: [String] {
        func collect(_ folders: [P023FolderSpec]) -> [String] {
            folders.flatMap { $0.leaves.map(\.url) + collect($0.subfolders) }
        }
        return menuLeaves.map(\.url) + collect(menuSubfolders)
    }

    var expectedTotalImportedCount: Int {
        barDirectLeaves.count + allBarNestedLeafURLs.count + allMenuLeafURLs.count + readingListEntries.count
    }

    func buildPlistDictionary() -> [String: Any] {
        func makeLeaf(_ spec: P023LeafSpec) -> [String: Any] {
            [
                "WebBookmarkType": "WebBookmarkTypeLeaf",
                "URLString": spec.url,
                "URIDictionary": ["title": spec.title]
            ]
        }

        func makeFolder(_ spec: P023FolderSpec) -> [String: Any] {
            var children: [[String: Any]] = spec.leaves.map(makeLeaf)
            children.append(contentsOf: spec.subfolders.map(makeFolder))
            return [
                "WebBookmarkType": "WebBookmarkTypeList",
                "Title": spec.title,
                "Children": children
            ]
        }

        var barChildren: [[String: Any]] = barDirectLeaves.map(makeLeaf)
        barChildren.append(contentsOf: barSubfolders.map(makeFolder))
        let bookmarksBar: [String: Any] = [
            "WebBookmarkType": "WebBookmarkTypeList",
            "Title": "BookmarksBar",
            "Children": barChildren
        ]

        var menuChildren: [[String: Any]] = menuLeaves.map(makeLeaf)
        menuChildren.append(contentsOf: menuSubfolders.map(makeFolder))
        // Embed a nested History node inside BookmarksMenu to verify recursive skip too.
        menuChildren.append([
            "WebBookmarkType": "WebBookmarkTypeList",
            "Title": "History",
            "Children": [
                makeLeaf(P023LeafSpec(title: "Nested History Item", url: "https://history-nested-\(trial).example.net/"))
            ]
        ])
        let bookmarksMenu: [String: Any] = [
            "WebBookmarkType": "WebBookmarkTypeList",
            "Title": "BookmarksMenu",
            "Children": menuChildren
        ]

        let rlChildren: [[String: Any]] = readingListEntries.map { entry in
            var rlDict: [String: Any] = [
                "DateAdded": entry.addedAt,
                "PreviewText": entry.summary
            ]
            if entry.isRead {
                rlDict["DateLastViewed"] = entry.addedAt.addingTimeInterval(120)
            }
            return [
                "WebBookmarkType": "WebBookmarkTypeLeaf",
                "URLString": entry.url,
                "URIDictionary": ["title": entry.title],
                "ReadingList": rlDict
            ]
        }
        let readingListNode: [String: Any] = [
            "WebBookmarkType": "WebBookmarkTypeList",
            "Title": "com.apple.ReadingList",
            "Children": rlChildren
        ]

        let historyNode: [String: Any] = [
            "WebBookmarkType": "WebBookmarkTypeList",
            "Title": "History",
            "Children": historyLeaves.map(makeLeaf)
        ]

        return [
            "WebBookmarkType": "WebBookmarkTypeList",
            "Title": "",
            "Children": [bookmarksBar, bookmarksMenu, readingListNode, historyNode]
        ]
    }
}

private func collectLeafURLs(in items: [BookmarkItem]) -> [String] {
    var out: [String] = []
    for item in items {
        if item.isFolder {
            out.append(contentsOf: collectLeafURLs(in: item.children))
        } else {
            out.append(item.urlString)
        }
    }
    return out
}

// MARK: - <commit>~1 (c854752~1) Pre-Fix Importer Reference

private enum LegacySafariImporterPreFix {
    static func parseChildren(_ dict: [String: Any], importedCount: inout Int) -> [BookmarkItem] {
        guard let children = dict["Children"] as? [[String: Any]] else { return [] }
        var results: [BookmarkItem] = []
        for child in children {
            let webType = child["WebBookmarkType"] as? String ?? ""
            if webType == "WebBookmarkTypeLeaf" {
                guard let urlString = child["URLString"] as? String, !urlString.isEmpty else { continue }
                let uriDict = child["URIDictionary"] as? [String: Any]
                let title = (uriDict?["title"] as? String) ?? SafariumURL.displayDomain(for: urlString)
                importedCount += 1
                results.append(BookmarkItem(title: title, urlString: urlString, isFolder: false))
            } else if webType == "WebBookmarkTypeList" {
                let title = (child["Title"] as? String) ?? "文件夹"
                // Pre-fix bug: skipped com.apple.ReadingList completely and never partitioned favorites!
                if title == "com.apple.ReadingList" || title == "History" { continue }
                let subItems = parseChildren(child, importedCount: &importedCount)
                if !subItems.isEmpty {
                    let displayTitle = (title == "BookmarksBar") ? "个人收藏栏"
                        : (title == "BookmarksMenu" ? "书签菜单" : title)
                    results.append(BookmarkItem.folder(title: displayTitle, children: subItems))
                }
            }
        }
        return results
    }

    static func importPlist(at url: URL) -> (bookmarks: [BookmarkItem], favorites: [BookmarkItem], readingList: [ReadingListItem]) {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return ([], [], []) }
        var count = 0
        let children = parseChildren(plist, importedCount: &count)
        return (bookmarks: children, favorites: [], readingList: [])
    }
}

// MARK: - P024 Models & Offscreen NSWindow/NSHostingView Layout Inspection

private struct P024Sample {
    let tabBarLayout: TabBarLayoutStyle
    let alwaysShowTabBar: Bool
    let tabCount: Int

    var expectedShowSeparateTabBar: Bool {
        tabBarLayout == .separate && (alwaysShowTabBar || tabCount > 1)
    }

    var expectedTopChromeHeight: CGFloat {
        SafariMetrics.Toolbar.height + (expectedShowSeparateTabBar ? SafariMetrics.TabBar.separateTotalHeight : 0)
    }
}

private struct HostedCustomizeLayoutMetrics {
    var customizeSheetTopY: CGFloat?
    var customizeSheetFrame: CGRect?
    var tabCellTopYs: [CGFloat] = []
    var tabCellBottomYs: [CGFloat] = []
    var subviewCount: Int = 0
}

@MainActor
private func collectHostedCustomizeLayoutMetrics(
    hosting: NSView,
    window: NSWindow
) -> HostedCustomizeLayoutMetrics {
    _ = window
    var metrics = HostedCustomizeLayoutMetrics()

    func walkNSViews(_ view: NSView) {
        for sub in view.subviews {
            metrics.subviewCount += 1
            let rectInHosting = sub.convert(sub.bounds, to: hosting)
            let topY = hosting.isFlipped ? rectInHosting.minY : (hosting.bounds.height - rectInHosting.maxY)
            let bottomY = hosting.isFlipped ? rectInHosting.maxY : (hosting.bounds.height - rectInHosting.minY)
            let className = NSStringFromClass(type(of: sub))

            if className.contains("MiddleClickMonitorNSView"), sub.bounds.height > 4 {
                metrics.tabCellTopYs.append(topY)
                metrics.tabCellBottomYs.append(bottomY)
            }

            // CustomizeToolbarSheet applies `.frame(maxWidth: 986).frame(height: 492)` + `.onDrop(...)`,
            // which SwiftUI backs with an AppKitPlatformViewHost / _PlatformDraggingDestinationView of 986x492.
            if className.contains("DraggingDestinationView"),
               rectInHosting.width > 600,
               abs(rectInHosting.height - 492.0) < 2.0
            {
                if metrics.customizeSheetTopY == nil || topY < metrics.customizeSheetTopY! {
                    metrics.customizeSheetTopY = topY
                    metrics.customizeSheetFrame = CGRect(x: rectInHosting.minX, y: topY, width: rectInHosting.width, height: rectInHosting.height)
                }
            }

            walkNSViews(sub)
        }
    }
    walkNSViews(hosting)
    return metrics
}

@MainActor
private func measureCustomizeToolbarLayout(
    appState: AppState,
    windowState: BrowserWindowState
) -> HostedCustomizeLayoutMetrics {
    _ = NSApplication.shared
    let winSize = NSSize(width: 1280, height: 840)
    let window = NSWindow(
        contentRect: NSRect(origin: NSPoint(x: -16000, y: -16000), size: winSize),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    window.isReleasedWhenClosed = false
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none

    let rootView = SafariRootWindowView(appState: appState, windowState: windowState)
    let hosting = NSHostingView(rootView: rootView)
    hosting.safeAreaRegions = []
    hosting.sizingOptions = []
    hosting.translatesAutoresizingMaskIntoConstraints = true
    hosting.autoresizingMask = [.width, .height]
    hosting.frame = NSRect(origin: .zero, size: winSize)
    window.contentView = hosting

    defer {
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }

    window.orderBack(nil)
    window.layoutIfNeeded()
    hosting.layoutSubtreeIfNeeded()
    window.displayIfNeeded()

    var metrics = collectHostedCustomizeLayoutMetrics(hosting: hosting, window: window)
    if metrics.customizeSheetTopY == nil {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        metrics = collectHostedCustomizeLayoutMetrics(hosting: hosting, window: window)
    }
    if metrics.customizeSheetTopY == nil {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        metrics = collectHostedCustomizeLayoutMetrics(hosting: hosting, window: window)
    }
    return metrics
}

// MARK: - Shard_P023_P024

public final class Shard_P023_P024: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP023(into: registry)
        registerP024(into: registry)
    }

    private static func registerP023(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-023",
            propId: "P023",
            title: "Safari Bookmarks.plist library import partition & dedup",
            commit: "c854752",
            generate: { prng, trial in
                let useBinary = (trial == 0) ? true : prng.nextBool()

                let barDirectCount = prng.nextInt(in: 1...4)
                var barDirect: [P023LeafSpec] = []
                for i in 0..<barDirectCount {
                    barDirect.append(P023LeafSpec(
                        title: "BarFav \(trial)-\(i) " + prng.nextASCIIString(minLength: 3, maxLength: 8),
                        url: "https://fav-\(trial)-\(i).example.com/\(prng.nextASCIIString(minLength: 3, maxLength: 6))"
                    ))
                }

                let barSubCount = prng.nextInt(in: 0...2)
                var barSubs: [P023FolderSpec] = []
                for s in 0..<barSubCount {
                    let leafCount = prng.nextInt(in: 1...3)
                    let leaves = (0..<leafCount).map { l in
                        P023LeafSpec(
                            title: "BarSubLeaf \(s)-\(l)",
                            url: "https://barsub-\(trial)-\(s)-\(l).example.org/item"
                        )
                    }
                    barSubs.append(P023FolderSpec(title: "BarFolder \(s)", leaves: leaves, subfolders: []))
                }

                let menuDirectCount = prng.nextInt(in: 0...2)
                let menuLeaves = (0..<menuDirectCount).map { i in
                    P023LeafSpec(
                        title: "MenuLeaf \(i)",
                        url: "https://menuleaf-\(trial)-\(i).example.org/p"
                    )
                }

                let menuFolderCount = prng.nextInt(in: 1...3)
                var menuSubs: [P023FolderSpec] = []
                for f in 0..<menuFolderCount {
                    let innerLeafCount = prng.nextInt(in: 1...3)
                    let innerLeaves = (0..<innerLeafCount).map { l in
                        P023LeafSpec(
                            title: "NestedLeaf \(f)-\(l)",
                            url: "https://nested-\(trial)-\(f)-\(l).example.dev/doc"
                        )
                    }
                    let deepLeaves = (0..<prng.nextInt(in: 1...2)).map { d in
                        P023LeafSpec(
                            title: "DeepLeaf \(f)-\(d)",
                            url: "https://deep-\(trial)-\(f)-\(d).example.dev/ref"
                        )
                    }
                    let deepFolder = P023FolderSpec(title: "SubMenu \(f)", leaves: deepLeaves, subfolders: [])
                    menuSubs.append(P023FolderSpec(title: "MenuGroup \(f)", leaves: innerLeaves, subfolders: [deepFolder]))
                }

                let rlCount = prng.nextInt(in: 1...5)
                var rlEntries: [P023ReadingListSpec] = []
                for i in 0..<rlCount {
                    rlEntries.append(P023ReadingListSpec(
                        title: "ReadItem \(trial)-\(i)",
                        url: "https://reading-\(trial)-\(i).example.io/article/\(i)",
                        summary: "Preview summary \(trial)-\(i)",
                        isRead: prng.nextBool(),
                        addedAt: Date(timeIntervalSince1970: 1_760_000_000 + Double(trial * 100 + i * 10))
                    ))
                }

                let histCount = prng.nextInt(in: 1...4)
                let historyLeaves = (0..<histCount).map { i in
                    P023LeafSpec(
                        title: "HistoryEntry \(trial)-\(i)",
                        url: "https://history-only-\(trial)-\(i).example.net/visit"
                    )
                }

                return P023Sample(
                    trial: trial,
                    useBinaryPlist: useBinary,
                    barDirectLeaves: barDirect,
                    barSubfolders: barSubs,
                    menuLeaves: menuLeaves,
                    menuSubfolders: menuSubs,
                    readingListEntries: rlEntries,
                    historyLeaves: historyLeaves
                )
            },
            describe: { s in
                "P023Sample(trial=\(s.trial), format=\(s.useBinaryPlist ? "binary" : "xml"), barDirect=\(s.barDirectLeaves.count), rl=\(s.readingListEntries.count), history=\(s.historyLeaves.count))"
            },
            head: { sample in
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_p023_head_\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let persistDir = tempDir.appendingPathComponent("persist", isDirectory: true)
                let persistence = PersistenceManager(baseDirectory: persistDir)
                defer {
                    persistence.flushSync()
                    try? FileManager.default.removeItem(at: tempDir)
                }

                let plistURL = tempDir.appendingPathComponent("Bookmarks.plist")
                let plistData = try PropertyListSerialization.data(
                    fromPropertyList: sample.buildPlistDictionary(),
                    format: sample.plistFormat,
                    options: 0
                )
                try plistData.write(to: plistURL, options: .atomic)

                // 1. Direct BookmarkImporter.importFullSafariLibrary partition verification
                let importRes = BookmarkImporter.importFullSafariLibrary(at: plistURL)
                guard case let .success(payload) = importRes else {
                    try ptkFail("Expected .success from BookmarkImporter.importFullSafariLibrary, got \(importRes)")
                }

                let importedFavURLs = payload.favorites.map(\.urlString)
                let expectedFavURLs = sample.barDirectLeaves.map(\.url)
                try ptkAssert(
                    importedFavURLs == expectedFavURLs,
                    "Favorites partition mismatch: got \(importedFavURLs), expected \(expectedFavURLs)"
                )
                try ptkAssert(
                    payload.favorites.allSatisfy(\.isFavorite),
                    "All imported BookmarksBar direct items must have isFavorite == true"
                )

                let importedRLURLs = payload.readingList.map(\.urlString)
                let expectedRLURLs = sample.readingListEntries.map(\.url)
                try ptkAssert(
                    importedRLURLs == expectedRLURLs,
                    "ReadingList partition mismatch: got \(importedRLURLs), expected \(expectedRLURLs)"
                )
                for (got, exp) in zip(payload.readingList, sample.readingListEntries) {
                    try ptkAssert(got.isRead == exp.isRead, "ReadingList isRead mismatch for \(exp.url)")
                    try ptkAssert(got.summary == exp.summary, "ReadingList summary mismatch for \(exp.url)")
                }

                let allTreeURLs = Set(collectLeafURLs(in: payload.bookmarks))
                let historyURLSet = Set(sample.historyLeaves.map(\.url) + ["https://history-nested-\(sample.trial).example.net/"])
                try ptkAssert(
                    allTreeURLs.isDisjoint(with: historyURLSet),
                    "History URLs leaked into bookmarks tree: \(allTreeURLs.intersection(historyURLSet))"
                )
                try ptkAssert(
                    Set(importedFavURLs).isDisjoint(with: historyURLSet),
                    "History URLs leaked into favorites"
                )
                try ptkAssert(
                    Set(importedRLURLs).isDisjoint(with: historyURLSet),
                    "History URLs leaked into readingList"
                )
                try ptkAssert(
                    allTreeURLs.isDisjoint(with: Set(expectedRLURLs)),
                    "ReadingList URLs leaked into bookmarks tree"
                )
                for expectedMenuURL in sample.allMenuLeafURLs {
                    try ptkAssert(allTreeURLs.contains(expectedMenuURL), "Missing BookmarksMenu URL \(expectedMenuURL)")
                }
                for expectedNestedBarURL in sample.allBarNestedLeafURLs {
                    try ptkAssert(allTreeURLs.contains(expectedNestedBarURL), "Missing BookmarksBar nested URL \(expectedNestedBarURL)")
                }
                try ptkAssert(
                    payload.totalImportedCount == sample.expectedTotalImportedCount,
                    "totalImportedCount mismatch: \(payload.totalImportedCount) != \(sample.expectedTotalImportedCount)"
                )

                // 2. AppState.syncFromSafariLibrary(at:replaceExisting: false) dedup & partition
                let settingsStore = SettingsStore(persistence: persistence)
                let engine = ShardP023P024MockEngine()
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

                // Seed pre-existing overlapping favorite and reading list item to test deduplication.
                let overlapFav = sample.barDirectLeaves[0]
                let overlapRL = sample.readingListEntries[0]
                appState.bookmarks = [
                    BookmarkItem.folder(
                        title: "个人收藏",
                        children: [BookmarkItem.favorite(title: overlapFav.title, urlString: overlapFav.url)]
                    )
                ]
                appState.readingList = [
                    ReadingListItem(title: overlapRL.title, urlString: overlapRL.url, summary: overlapRL.summary, isRead: overlapRL.isRead)
                ]

                _ = appState.syncFromSafariLibrary(at: plistURL, replaceExisting: false)
                // Run a second sync to ensure repeated merges produce zero duplicate URLs in favorites/readingList.
                _ = appState.syncFromSafariLibrary(at: plistURL, replaceExisting: false)

                let favFolder = appState.bookmarks.first(where: { $0.isFolder && $0.title == "个人收藏" })
                try ptkAssert(favFolder != nil, "Missing 个人收藏 folder after syncFromSafariLibrary")
                let syncedFavURLs = (favFolder?.children.filter { !$0.isFolder } ?? []).map(\.urlString)
                try ptkAssert(
                    Set(syncedFavURLs).count == syncedFavURLs.count,
                    "Duplicate URLs found in 个人收藏 after sync: \(syncedFavURLs)"
                )
                try ptkAssert(
                    Set(syncedFavURLs) == Set(expectedFavURLs),
                    "Synced 个人收藏 URLs mismatch: got \(syncedFavURLs), expected \(expectedFavURLs)"
                )

                let syncedRLURLs = appState.readingList.map(\.urlString)
                try ptkAssert(
                    Set(syncedRLURLs).count == syncedRLURLs.count,
                    "Duplicate URLs found in readingList after sync: \(syncedRLURLs)"
                )
                try ptkAssert(
                    Set(syncedRLURLs) == Set(expectedRLURLs),
                    "Synced readingList URLs mismatch: got \(syncedRLURLs), expected \(expectedRLURLs)"
                )

                let allSyncedBookmarkURLs = Set(collectLeafURLs(in: appState.bookmarks))
                try ptkAssert(
                    allSyncedBookmarkURLs.isDisjoint(with: historyURLSet),
                    "History URLs appeared in appState.bookmarks after sync"
                )
            },
            prefix: { sample in
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_p023_prefix_\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tempDir) }

                let plistURL = tempDir.appendingPathComponent("Bookmarks.plist")
                let plistData = try PropertyListSerialization.data(
                    fromPropertyList: sample.buildPlistDictionary(),
                    format: sample.plistFormat,
                    options: 0
                )
                try plistData.write(to: plistURL, options: .atomic)

                // Simulate <commit>~1 (c854752~1) importer: skips com.apple.ReadingList and lacks favorites partition/dedup.
                let legacy = LegacySafariImporterPreFix.importPlist(at: plistURL)
                try ptkAssert(
                    legacy.readingList.map(\.urlString) == sample.readingListEntries.map(\.url),
                    "pre-fix importer dropped com.apple.ReadingList (\(legacy.readingList.count) vs \(sample.readingListEntries.count))"
                )
                try ptkAssert(
                    legacy.favorites.map(\.urlString) == sample.barDirectLeaves.map(\.url),
                    "pre-fix importer failed to partition BookmarksBar into favorites"
                )
            }
        )
    }

    private static func registerP024(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-024",
            propId: "P024",
            title: "CustomizeToolbarSheet Separate Tab Bar top offset",
            commit: "c854752",
            generate: { prng, trial in
                if trial == 0 {
                    return P024Sample(tabBarLayout: .separate, alwaysShowTabBar: true, tabCount: 2)
                }
                let layout: TabBarLayoutStyle = prng.nextBool() ? .separate : .compact
                let alwaysShow = prng.nextBool()
                let tabCount = prng.nextInt(in: 1...5)
                return P024Sample(tabBarLayout: layout, alwaysShowTabBar: alwaysShow, tabCount: tabCount)
            },
            shrink: { s in
                var out: [P024Sample] = []
                if s.tabCount > 2 {
                    out.append(P024Sample(tabBarLayout: s.tabBarLayout, alwaysShowTabBar: s.alwaysShowTabBar, tabCount: 2))
                } else if s.tabCount == 2 && s.alwaysShowTabBar {
                    out.append(P024Sample(tabBarLayout: s.tabBarLayout, alwaysShowTabBar: false, tabCount: 2))
                }
                return out
            },
            describe: { s in
                "P024Sample(layout=\(s.tabBarLayout.rawValue), alwaysShowTabBar=\(s.alwaysShowTabBar), tabCount=\(s.tabCount), expectedTop=\(s.expectedTopChromeHeight))"
            },
            head: { sample in
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_p024_head_\(UUID().uuidString)", isDirectory: true)
                try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let persistence = PersistenceManager(baseDirectory: tempDir)
                defer {
                    persistence.flushSync()
                    try? FileManager.default.removeItem(at: tempDir)
                }

                let settingsStore = SettingsStore(persistence: persistence)
                settingsStore.settings.tabBarLayout = sample.tabBarLayout
                settingsStore.settings.alwaysShowTabBar = sample.alwaysShowTabBar

                let engine = ShardP023P024MockEngine()
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
                let windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                for _ in 1..<sample.tabCount {
                    _ = appState.createTab(in: windowState, urlString: SafariumURL.startPage, select: false)
                }
                windowState.isCustomizeToolbarPresented = true

                try ptkAssert(
                    windowState.visibleTabs.count == sample.tabCount,
                    "Expected \(sample.tabCount) visible tabs, got \(windowState.visibleTabs.count)"
                )

                let metrics = autoreleasepool {
                    measureCustomizeToolbarLayout(appState: appState, windowState: windowState)
                }

                guard let sheetTopY = metrics.customizeSheetTopY else {
                    try ptkFail("CustomizeToolbarSheet laid-out NSView frame not found in NSHostingView (subviews=\(metrics.subviewCount))")
                }

                let expectedOffset = sample.expectedTopChromeHeight
                // CustomizeToolbarSheet has `.padding(.top, 10)` inside the `.padding(.top, expectedOffset)` ZStack.
                let actualContainerOffset = sheetTopY - 10.0
                try ptkAssert(
                    abs(actualContainerOffset - expectedOffset) <= 0.5 && sheetTopY >= expectedOffset + 9.5,
                    "CustomizeToolbarSheet top offset mismatch: containerOffset=\(actualContainerOffset)pt (sheetTopY=\(sheetTopY)pt), expected \(expectedOffset)pt (52pt compact, 90pt separate)"
                )

                if sample.expectedShowSeparateTabBar {
                    try ptkAssert(
                        metrics.tabCellTopYs.contains(where: { $0 >= 50.0 && $0 < 90.0 })
                            && metrics.tabCellBottomYs.allSatisfy({ $0 <= 91.0 }),
                        "Separate tab bar cells out of 52..90pt band: tops=\(metrics.tabCellTopYs), bottoms=\(metrics.tabCellBottomYs)"
                    )
                    let tabBarMaxBottom = metrics.tabCellBottomYs.max() ?? 90.0
                    try ptkAssert(
                        sheetTopY >= tabBarMaxBottom,
                        "CustomizeToolbarSheet sheetTopY=\(sheetTopY)pt collided with Separate Tab Bar bottom=\(tabBarMaxBottom)pt"
                    )
                } else if !metrics.tabCellTopYs.isEmpty {
                    try ptkAssert(
                        metrics.tabCellTopYs.allSatisfy({ $0 < SafariMetrics.Toolbar.height }),
                        "Unexpected tab cells below 52pt toolbar when separate tab bar is hidden: tops=\(metrics.tabCellTopYs)"
                    )
                }
            },
            prefix: { sample in
                // Simulate <commit>~1 (c854752~1) SafariRootWindowView.body hardcoded `.padding(.top, SafariMetrics.Toolbar.height)` (52pt)
                let preFixHardcodedTopPadding = SafariMetrics.Toolbar.height // 52pt regardless of tabBarLayout
                try ptkAssert(
                    preFixHardcodedTopPadding >= sample.expectedTopChromeHeight,
                    "pre-fix hardcoded CustomizeToolbarSheet top padding \(preFixHardcodedTopPadding)pt < expected \(sample.expectedTopChromeHeight)pt (collides with Separate Tab Bar)"
                )
            }
        )
    }
}
