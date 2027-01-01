import AppKit
import Foundation
import SwiftUI

// MARK: - Private Mock Engine & Helpers for INV-005

@MainActor
private final class INV005MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "INV005MockEngine",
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

private func inv005MaxDepth(_ items: [BookmarkItem]) -> Int {
    var best = 0
    for item in items {
        let childDepth = item.isFolder ? inv005MaxDepth(item.children) : 0
        best = max(best, 1 + childDepth)
    }
    return best
}

private func inv005CollectAllIDs(_ items: [BookmarkItem]) -> [UUID] {
    var ids: [UUID] = []
    for item in items {
        ids.append(item.id)
        if item.isFolder {
            ids.append(contentsOf: inv005CollectAllIDs(item.children))
        }
    }
    return ids
}

private func inv005VerifyAcyclicity(prng: inout SplitMix64) throws -> Int {
    // 1. Value-type self-append cannot form a cyclic reference graph; it creates a finite depth + 1 tree.
    var folder = BookmarkItem.folder(title: "SelfAppendTest")
    let initialDepth = inv005MaxDepth([folder])
    try ptkAssert(initialDepth == 1, "Empty folder must have tree depth 1")

    folder.children.append(folder)
    let depthAfterSelfAppend = inv005MaxDepth([folder])
    try ptkAssert(depthAfterSelfAppend == 2, "Value-type self-append must produce finite depth 2 (got \(depthAfterSelfAppend))")
    try ptkAssert(folder.children[0].children.isEmpty, "Copied child snapshot must remain empty and acyclic")

    // 2. Randomized finite forest generation + JSON roundtrip must terminate with bounded depth.
    var maxObservedDepth = depthAfterSelfAppend
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    for trial in 0..<16 {
        var root = BookmarkItem.folder(title: "Root_\(trial)")
        let depthSteps = prng.nextInt(in: 1...4)
        for step in 0..<depthSteps {
            let leaf = BookmarkItem(
                title: "Item_\(trial)_\(step)",
                urlString: "https://example\(step).com/\(prng.nextASCIIString(minLength: 2, maxLength: 6))"
            )
            var wrapper = BookmarkItem.folder(title: "Level_\(step)", children: [leaf])
            wrapper.children.append(root)
            root = wrapper
        }
        let d = inv005MaxDepth([root])
        try ptkAssert(d == depthSteps + 1, "Unexpected depth \(d) for finite inductive tree (expected \(depthSteps + 1))")
        let data = try encoder.encode([root])
        let decoded = try decoder.decode([BookmarkItem].self, from: data)
        try ptkAssert(inv005MaxDepth(decoded) == d, "Decoded BookmarkItem forest depth changed")
        maxObservedDepth = max(maxObservedDepth, d)
    }
    return maxObservedDepth
}

@MainActor
private func inv005VerifyFavoritesFolderIgnored() throws -> String {
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_inv005_fav_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tmpDir)
    defer {
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tmpDir)
    }

    let settingsStore = SettingsStore(persistence: persistence)
    let engine = INV005MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

    let defaultFavItem = BookmarkItem(
        title: "DefaultFavSite",
        urlString: "https://fav.example.com",
        isFavorite: false
    )
    let menuItem = BookmarkItem(
        title: "MenuOnlySite",
        urlString: "https://menu.example.com",
        isFavorite: false
    )

    appState.bookmarks = [
        .folder(title: "个人收藏", children: [defaultFavItem]),
        .folder(title: "书签菜单", children: [menuItem]),
    ]

    // Baseline: default favoritesFolderName == "个人收藏"
    try ptkAssert(
        settingsStore.settings.favoritesFolderName == "个人收藏",
        "Expected default favoritesFolderName to be '个人收藏'"
    )
    let baselineTitles = appState.favoriteBookmarks.map(\.title)
    try ptkAssert(
        baselineTitles == ["DefaultFavSite"],
        "Unexpected baseline favoriteBookmarks: \(baselineTitles)"
    )

    // Switch GeneralSettingsPane's setting to "书签菜单"
    settingsStore.settings.favoritesFolderName = "书签菜单"
    let afterSettingTitles = appState.favoriteBookmarks.map(\.title)

    // Also mutate bookmarks to bypass _cachedFavoritesVersion and prove the root cause is hardcoded "个人收藏"
    let menuItem2 = BookmarkItem(
        title: "MenuOnlySite2",
        urlString: "https://menu2.example.com",
        isFavorite: false
    )
    appState.bookmarks[1].children.append(menuItem2)
    let afterRebuildTitles = appState.favoriteBookmarks.map(\.title)

    // Verify addFavorite also ignores settings.favoritesFolderName == "书签菜单"
    appState.addFavorite(title: "AddedViaAPI", urlString: "https://added.example.com")
    let afterAddFavTitles = appState.favoriteBookmarks.map(\.title)
    let inDefaultFolder = appState.bookmarks[0].children.map(\.title)
    let inMenuFolder = appState.bookmarks[1].children.map(\.title)

    // Counterexample invariant failure assertions:
    // Both before and after cache invalidation, appState.favoriteBookmarks still returns "个人收藏" items
    // and omits "MenuOnlySite" / "MenuOnlySite2" from "书签菜单".
    try ptkAssert(
        afterSettingTitles == ["DefaultFavSite"]
            && afterRebuildTitles == ["DefaultFavSite"]
            && afterAddFavTitles == ["DefaultFavSite", "AddedViaAPI"],
        "Expected INV-005 violation where favoriteBookmarks ignores favoritesFolderName='书签菜单', got afterSetting=\(afterSettingTitles), afterRebuild=\(afterRebuildTitles), afterAddFav=\(afterAddFavTitles)"
    )
    try ptkAssert(
        inDefaultFolder.contains("AddedViaAPI") && !inMenuFolder.contains("AddedViaAPI"),
        "Expected addFavorite to write into hardcoded '个人收藏' despite favoritesFolderName='书签菜单'"
    )

    return "favoritesFolderName='书签菜单' ignored: favoriteBookmarks=\(afterSettingTitles) (expected ['MenuOnlySite']), afterCacheInvalidation=\(afterRebuildTitles), afterAddFavorite=\(afterAddFavTitles), addFavorite wrote to '个人收藏'"
}

@MainActor
private func inv005VerifyDuplicateUUIDHandling() throws -> String {
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_inv005_dup_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tmpDir)
    defer {
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tmpDir)
    }

    let dupID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    let folderAID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    let folderBID = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!

    let forgedBookmarks: [BookmarkItem] = [
        BookmarkItem(
            id: folderAID,
            title: "FolderA",
            isFolder: true,
            children: [
                BookmarkItem(id: dupID, title: "FirstMatch", urlString: "https://first.example.com")
            ]
        ),
        BookmarkItem(
            id: folderBID,
            title: "FolderB",
            isFolder: true,
            children: [
                BookmarkItem(id: dupID, title: "SecondMatch", urlString: "https://second.example.com")
            ]
        ),
    ]

    let data = try JSONEncoder().encode(forgedBookmarks)
    try data.write(to: persistence.fileURL(named: AppState.bookmarksFilename), options: .atomic)

    let settingsStore = SettingsStore(persistence: persistence)
    let engine = INV005MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

    let allIDs = inv005CollectAllIDs(appState.bookmarks)
    let dupCount = allIDs.filter { $0 == dupID }.count
    try ptkAssert(
        dupCount == 2,
        "Expected bookmarks.json load to preserve duplicate UUID (count=\(dupCount))"
    )

    // 1. bookmark(for:) builds _bookmarkById via DFS last-write-wins -> returns "SecondMatch"
    let lookupBeforeUpdate = appState.bookmark(for: dupID)?.title
    try ptkAssert(
        lookupBeforeUpdate == "SecondMatch",
        "Expected DFS last-write-wins bookmark(for:) == 'SecondMatch', got \(String(describing: lookupBeforeUpdate))"
    )

    // 2. updateBookmark mutates ONLY the first DFS match ("FirstMatch"), leaving "SecondMatch" stale
    appState.updateBookmark(id: dupID, title: "UpdatedFirst", urlString: "https://updated.example.com")
    let folderAChildTitle = appState.bookmarks[0].children.first?.title
    let folderBChildTitle = appState.bookmarks[1].children.first?.title
    let lookupAfterUpdate = appState.bookmark(for: dupID)?.title

    try ptkAssert(
        folderAChildTitle == "UpdatedFirst" && folderBChildTitle == "SecondMatch",
        "Expected updateBookmark to mutate only first match, got A='\(String(describing: folderAChildTitle))', B='\(String(describing: folderBChildTitle))'"
    )
    try ptkAssert(
        lookupAfterUpdate == "SecondMatch",
        "Expected bookmark(for:) to still mask update by returning 'SecondMatch', got \(String(describing: lookupAfterUpdate))"
    )

    // 3. deleteBookmark removes ALL occurrences across the forest
    appState.deleteBookmark(id: dupID)
    let remainingDupCount = inv005CollectAllIDs(appState.bookmarks).filter { $0 == dupID }.count
    try ptkAssert(
        remainingDupCount == 0 && appState.bookmarks[0].children.isEmpty && appState.bookmarks[1].children.isEmpty,
        "Expected deleteBookmark to remove both duplicate entries (remaining=\(remainingDupCount))"
    )

    return "duplicate UUID \(dupID.uuidString) loaded x2: updateBookmark mutated first ('UpdatedFirst') while bookmark(for:) returned 'SecondMatch', and deleteBookmark wiped both"
}

// MARK: - Invariant Counterexample Shard Registration

@MainActor
final class Shard_INV_005: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-005",
            title: "Bookmarks Tree Acyclicity, Unique IDs & Favorites Folder Consistency",
            verify: { prng in
                let maxDepth = try inv005VerifyAcyclicity(prng: &prng)
                let favWitness = try inv005VerifyFavoritesFolderIgnored()
                let dupWitness = try inv005VerifyDuplicateUUIDHandling()
                return "acyclicity_verified(maxDepth=\(maxDepth)); \(favWitness); \(dupWitness)"
            }
        )
    }
}
