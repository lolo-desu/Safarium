import AppKit
import Combine
import Foundation

@MainActor
public final class AddressBarAnchorState: ObservableObject {
    @Published public var rect: CGRect = .zero
    public init() {}
    public func updateIfNeeded(_ r: CGRect) {
        if r.width > 1, r.height > 1, abs(rect.origin.x - r.origin.x) > 0.5 || abs(rect.origin.y - r.origin.y) > 0.5 || abs(rect.size.width - r.size.width) > 0.5 || abs(rect.size.height - r.size.height) > 0.5 { rect = r }
    }
}

@MainActor
public final class BrowserWindowState: ObservableObject, Identifiable {
    public let id: UUID; public let isPrivate: Bool; public unowned let appState: AppState
    private var _tabIndexById: [UUID: Int]?; private var _visibleTabsCache: [TabItem]?; private var _pinnedCache: [TabItem]?; private var _unpinnedCache: [TabItem]?
    @Published public var tabs: [TabItem] = [] { didSet {
        _visibleTabsCache = nil; _pinnedCache = nil; _unpinnedCache = nil
        if tabs.count != oldValue.count { _tabIndexById = nil }
        else if _tabIndexById != nil { for i in tabs.indices where tabs[i].id != oldValue[i].id { _tabIndexById = nil; break } }
    } }
    @Published public var activeTabId: UUID?
    @Published public var selectedTabGroupId: UUID? = nil { didSet { if selectedTabGroupId != oldValue { _visibleTabsCache = nil; _pinnedCache = nil; _unpinnedCache = nil } } }
    @Published public var isSidebarVisible: Bool = false
    @Published public var sidebarSection: SidebarSection = .tabGroups
    @Published public var isTabOverviewVisible: Bool = false
    @Published public var revealViewportForTabOverview: Bool = false
    @Published public var tabOverviewDismissRequestID: UUID? = nil
    public var isEnteringTabOverview: Bool = false
    public func requestDismissTabOverview() { if isTabOverviewVisible { tabOverviewDismissRequestID = UUID() } }
    @Published public var isCustomizeToolbarPresented: Bool = false
    @Published public var isAddressBarFocused: Bool = false { didSet { if isAddressBarFocused && !oldValue { suggestionReferenceDate = Date() } } }
    @Published public var addressBarDraftText: String = "" { didSet { if addressBarDraftText != oldValue { suggestionReferenceDate = Date() } } }
    @Published public var liveSearchSuggestions: [AddressBarSuggestion] = []
    @Published public var selectedSuggestionIndex: Int = 0
    public var suggestionReferenceDate: Date = Date()
    public let addressBarAnchor = AddressBarAnchorState()
    public var addressBarAnchorRect: CGRect { get { addressBarAnchor.rect } set { addressBarAnchor.updateIfNeeded(newValue) } }
    @Published public var isFindBarVisible: Bool = false
    @Published public var findBarFocusRequestID: UUID = UUID()
    @Published public var findQuery: String = ""
    @Published public var findMatchCase: Bool = false
    @Published public var findResult: BrowserFindResult?
    @Published public var hoverURL: String?
    @Published public var isDownloadsPopoverPresented: Bool = false
    @Published public var isSiteInfoPopoverPresented: Bool = false
    @Published public var isExtensionsPopoverPresented: Bool = false
    @Published public var isTabGroupsPopoverPresented: Bool = false
    @Published public var isWindowFullscreen: Bool = false
    @Published public var isTabFullscreen: Bool = false
    @Published public var isFullscreenToolbarRevealed: Bool = false
    @Published public var isFullscreenMenuBarRevealed: Bool = false
    @Published public var fullscreenMenuBarRevealOffset: CGFloat = 0
    @Published public var separateFullscreenTabIds: Set<UUID> = []
    @Published public var unblurredSeparateFullscreenTabIds: Set<UUID> = []
    @Published public var revealViewportSeparateFullscreenTabIds: Set<UUID> = []
    @Published public var fadingOutSeparateFullscreenTabIds: Set<UUID> = []
    @Published public var separateFullscreenSnapshots: [UUID: NSImage] = [:]
    public var onSeparateFullscreenAction: ((String, UUID) -> Void)?
    public var isActiveTabInSeparateFullscreen: Bool { activeTabId.map { separateFullscreenTabIds.contains($0) } ?? false }
    public var shouldHideViewportForSeparateFullscreen: Bool { activeTabId.map { separateFullscreenTabIds.contains($0) && !revealViewportSeparateFullscreenTabIds.contains($0) } ?? false }
    public var hasAnyToolbarPopoverOpen: Bool { isDownloadsPopoverPresented || isSiteInfoPopoverPresented || isExtensionsPopoverPresented || isTabGroupsPopoverPresented || isCustomizeToolbarPresented }
    public var shouldShowFullscreenToolbar: Bool { !isTabFullscreen }
    @Published public var nativeExtensions: [NativeChromeExtensionAction] = []
    public var pinnedNativeExtensions: [NativeChromeExtensionAction] { nativeExtensions.filter { $0.isEnabled && $0.isPinned } }
    public func triggerNativeExtensionAction(id: String, anchorInWindow: CGRect) { appState.triggerNativeExtensionAction(id: id, anchorInWindow: anchorInWindow, in: self) }
    @Published public var pendingJSDialog: BrowserJSDialogRequest?
    @Published public var pendingHTTPAuth: BrowserHTTPAuthRequest?
    @Published public var statusToastMessage: String?
    @Published public var isConfirmQuitHUDVisible: Bool = false
    @Published public var confirmQuitProgress: Double = 0.0
    @Published public var isSessionRestorePromptVisible: Bool = false
    @Published public var pendingMultipleDownloadsHost: String? = nil
    public var onPromptDecision: ((String, Bool) -> Void)?
    @Published public var tabSwitchDirection: Int = 0
    @Published public var outgoingTabSnapshot: NSImage? = nil
    @Published public var outgoingTabWasStartPage: Bool = false
    @Published public var tabSwitchID: UUID = UUID()
    public func clearTabSwitchTransition() { tabSwitchDirection = 0; outgoingTabSnapshot = nil; outgoingTabWasStartPage = false }
    public init(id: UUID = UUID(), isPrivate: Bool = false, appState: AppState) { self.id = id; self.isPrivate = isPrivate; self.appState = appState }
    public var visibleTabs: [TabItem] {
        if let c = _visibleTabsCache { return c }; let gid = selectedTabGroupId
        let v = tabs.allSatisfy({ $0.groupId == gid }) ? tabs : tabs.filter { $0.groupId == gid }; _visibleTabsCache = v; return v
    }
    public var pinnedVisibleTabs: [TabItem] { _pinnedCache ?? { let p = visibleTabs.filter(\.isPinned); _pinnedCache = p; return p }() }
    public var unpinnedVisibleTabs: [TabItem] { _unpinnedCache ?? { let u = visibleTabs.filter { !$0.isPinned }; _unpinnedCache = u; return u }() }
    public var activeTab: TabItem? { (activeTabId.flatMap { tabIndex(for: $0) }.map { tabs[$0] }) ?? visibleTabs.first ?? tabs.first }
    public func tabIndex(for id: UUID) -> Int? {
        if _tabIndexById == nil { var m = [UUID: Int](minimumCapacity: tabs.count); for (i, t) in tabs.enumerated() { m[t.id] = i }; _tabIndexById = m }; return _tabIndexById?[id]
    }
    public func showToast(_ message: String) {
        statusToastMessage = message; Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(2.4)); if self?.statusToastMessage == message { self?.statusToastMessage = nil } }
    }
}

private final class SearchIndex {
    struct Entry { let title, subtitle, urlString: String; let isFavorite: Bool; let titleUTF8, urlUTF8: [UInt8] }
    private var bmVersion: UInt64 = .max, histVersion: UInt64 = .max, stampCounter: UInt32 = 0
    private var bmEntries: [Entry] = [], histEntries: [Entry] = [], bmBuckets: [UInt16: [Int32]] = [:], histBuckets: [UInt16: [Int32]] = [:]
    private var seenStamp = [UInt32](repeating: 0, count: 65_536)
    static func lowercaseUTF8(_ s: String) -> [UInt8] {
        var out: [UInt8] = []; out.reserveCapacity(s.utf8.count)
        for b in s.utf8 {
            if b >= 0x80 { return Array(s.precomposedStringWithCanonicalMapping.lowercased().utf8) }
            out.append((b >= 65 && b <= 90) ? (b &+ 32) : b)
        }
        return out
    }
    static func containsUTF8(_ hay: [UInt8], _ needle: [UInt8]) -> Bool {
        let n = needle.count, h = hay.count; if n == 0 { return true }; if h < n { return false }
        let f = needle[0]; if n == 1 { return hay.contains(f) }; var i = 0; let limit = h - n
        while i <= limit { if hay[i] == f { var j = 1; while j < n && hay[i + j] == needle[j] { j += 1 }; if j == n { return true } }; i += 1 }; return false
    }
    private func buildBuckets(for entries: [Entry], into buckets: inout [UInt16: [Int32]]) {
        buckets.removeAll(keepingCapacity: true)
        for (rawIdx, e) in entries.enumerated() {
            let idx = Int32(rawIdx); stampCounter &+= 1; if stampCounter == 0 { seenStamp.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }; stampCounter = 1 }
            for bytes in [e.titleUTF8, e.urlUTF8] where bytes.count >= 2 {
                for i in 0..<(bytes.count - 1) { let k = (UInt16(bytes[i]) << 8) | UInt16(bytes[i + 1]); if seenStamp[Int(k)] != stampCounter { seenStamp[Int(k)] = stampCounter; buckets[k, default: []].append(idx) } }
            }
        }
    }
    private static func makeEntry(title: String, subtitle: String, urlString: String, isFavorite: Bool) -> Entry {
        Entry(title: title, subtitle: subtitle, urlString: urlString, isFavorite: isFavorite, titleUTF8: lowercaseUTF8(title), urlUTF8: lowercaseUTF8(urlString))
    }
    func ensure(bmVersion vB: UInt64, bookmarks: [BookmarkItem], histVersion vH: UInt64, buffer: [HistoryEntry?], head: Int) {
        if bmVersion != vB {
            bmVersion = vB; bmEntries.removeAll(keepingCapacity: true)
            func walk(_ list: [BookmarkItem]) { for it in list { if it.isFolder { walk(it.children) } else { bmEntries.append(Self.makeEntry(title: it.title, subtitle: it.displayDomain, urlString: it.urlString, isFavorite: it.isFavorite)) } } }
            walk(bookmarks); buildBuckets(for: bmEntries, into: &bmBuckets)
        }
        if histVersion != vH {
            histVersion = vH; histEntries.removeAll(keepingCapacity: true); var i = buffer.count - 1
            while i >= head { if let e = buffer[i] { histEntries.append(Self.makeEntry(title: e.title, subtitle: e.domain, urlString: e.urlString, isFavorite: false)) }; i -= 1 }
            buildBuckets(for: histEntries, into: &histBuckets)
        }
    }
    func scan(needle: [UInt8], inBookmarks: Bool, limit: Int, skip: ((String) -> Bool)?, visit: (Entry) -> Void) {
        let entries = inBookmarks ? bmEntries : histEntries, buckets = inBookmarks ? bmBuckets : histBuckets; guard !entries.isEmpty, limit > 0 else { return }
        @inline(__always) func matches(_ e: Entry) -> Bool { Self.containsUTF8(e.titleUTF8, needle) || Self.containsUTF8(e.urlUTF8, needle) }
        var bestList: [Int32]?
        if needle.count >= 2 {
            var bestCount = Int.max
            for i in 0..<(needle.count - 1) {
                guard let list = buckets[(UInt16(needle[i]) << 8) | UInt16(needle[i + 1])], !list.isEmpty else { return }
                if list.count < bestCount { bestCount = list.count; bestList = list; if bestCount <= 4 { break } }
            }
        }
        var count = 0
        if let cands = bestList { for idx in cands { let e = entries[Int(idx)]; if matches(e), skip?(e.urlString) != true { visit(e); count += 1; if count >= limit { return } } } }
        else { for e in entries { if matches(e), skip?(e.urlString) != true { visit(e); count += 1; if count >= limit { return } } } }
    }
}

@MainActor
public final class AppState: ObservableObject, BrowserEngineDelegate {
    public static let bookmarksFilename = "bookmarks.json", readingListFilename = "reading_list.json", historyFilename = "history.json"
    public static let tabGroupsFilename = "tab_groups.json", privacyStatsFilename = "privacy_stats.json", closedTabsFilename = "closed_tabs.json", recentSearchesFilename = "recent_searches.json"
    public static let forceActiveAppearance: Bool = {
        let raw = ProcessInfo.processInfo.environment["SAFARIUM_FORCE_ACTIVE_APPEARANCE"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return raw == "1" || raw == "true" || raw == "yes"
    }()
    public let engine: any BrowserEngineProtocol; public let settingsStore: SettingsStore; public let persistence: PersistenceManager
    private var bookmarksVersion: UInt64 = 0, _cachedFavoritesVersion: UInt64 = .max, _bookmarkByIdVersion: UInt64 = .max
    private var _cachedFavorites: [BookmarkItem] = [], _bookmarkById: [UUID: BookmarkItem] = [:], _cachedFrequentlyVisited: [HistoryEntry] = []
    private var historyVersion: UInt64 = 0, _cachedFrequentlyVisitedVersion: UInt64 = .max, historyHeadOffset = 0, historyActiveCount = 0
    private var historyBuffer: [HistoryEntry?] = [], historyIndexByURL: [String: Int] = [:], _cachedHistory: [HistoryEntry]?
    private struct ReversedHistoryEncoder: Encodable, FastJSONEncodable {
        let buffer: [HistoryEntry?]; let head: Int; let count: Int
        func encode(to encoder: Encoder) throws { var c = encoder.unkeyedContainer(), i = buffer.count - 1; while i >= head { if let e = buffer[i] { try c.encode(e) }; i -= 1 } }
        func encodeFastJSONBytes() -> Data {
            var buf: [UInt8] = []; buf.reserveCapacity(max(2, count * 160 + 2)); buf.append(0x5B); var first = true, i = buffer.count - 1
            while i >= head { if let e = buffer[i] { if first { first = false } else { buf.append(0x2C) }; e.appendFastJSON(to: &buf) }; i -= 1 }
            buf.append(0x5D); return Data(buf)
        }
    }
    @Published public var bookmarks: [BookmarkItem] = [] { didSet { bookmarksVersion &+= 1; persistence.save(bookmarks, to: Self.bookmarksFilename) } }
    @Published public var readingList: [ReadingListItem] = [] { didSet { persistence.save(readingList, to: Self.readingListFilename) } }
    public var history: [HistoryEntry] {
        get { if let c = _cachedHistory { return c }; var out: [HistoryEntry] = []; out.reserveCapacity(historyActiveCount); var i = historyBuffer.count - 1; while i >= historyHeadOffset { if let e = historyBuffer[i] { out.append(e) }; i -= 1 }; _cachedHistory = out; return out }
        set { objectWillChange.send(); rebuildHistoryBuffer(fromNewestFirst: newValue); _cachedHistory = newValue; historyVersion &+= 1; persistence.save(newValue, to: Self.historyFilename) }
    }
    @Published public var tabGroups: [TabGroup] = [] { didSet { persistence.save(tabGroups, to: Self.tabGroupsFilename) } }
    @Published public var recentlyClosedTabs: [ClosedTabRecord] = [] { didSet { persistence.save(recentlyClosedTabs, to: Self.closedTabsFilename) } }
    @Published public var privacyStats: PrivacyStats = PrivacyStats() { didSet { persistence.save(privacyStats, to: Self.privacyStatsFilename) } }
    @Published public var recentSearches: [RecentSearchRecord] = [] { didSet { persistence.save(recentSearches, to: Self.recentSearchesFilename) } }
    @Published public var downloads: [DownloadItem] = []
    @Published public var faviconImages: [String: NSImage] = [:]
    @Published public var tabThumbnails: [UUID: NSImage] = [:]
    @Published public var nativeExtensions: [NativeChromeExtensionAction] = []
    @Published public var extensionIconImages: [String: NSImage] = [:]
    @Published public var engineCapabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    @Published public var windows: [BrowserWindowState] = [] { didSet { windowById = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0) }) } }
    @Published public var activeWindowId: UUID?
    @Published public var selectedSettingsPane: SettingsPaneKind = .general
    private var windowById: [UUID: BrowserWindowState] = [:]
    public var activeWindow: BrowserWindowState? { activeWindowId.flatMap { windowById[$0] } ?? windows.first }
    public var primaryWindow: BrowserWindowState? { activeWindow ?? windows.first }
    public var onOpenNewWindow: ((_ isPrivate: Bool, _ initialURL: String?) -> BrowserWindowState)?
    public var onOpenSettingsWindow: ((_ pane: SettingsPaneKind) -> Void)?
    public var onWindowShouldClose: ((_ windowId: UUID) -> Void)?
    public var onTriggerNativeExtensionAction: ((_ windowId: UUID, _ extensionId: String, _ anchorInWindow: CGRect) -> Void)?
    public var onOpenChromeWebStore: ((_ windowId: UUID) -> Void)?
    public var onOpenExtensionsPage: ((_ windowId: UUID) -> Void)?
    public var onSetNativeExtensionEnabled: ((_ windowId: UUID, _ extensionId: String, _ enabled: Bool) -> Void)?
    public var onUninstallNativeExtension: ((_ windowId: UUID, _ extensionId: String) -> Void)?
    public var openDownloadedFileHandler: (URL) -> Void = { NSWorkspace.shared.open($0) }
    private var handleToLocation: [BrowserTabHandle: (windowId: UUID, tabId: UUID)] = [:]
    private var liveSuggestTasks: [UUID: Task<Void, Never>] = [:], thumbnailCaptureTasks: [UUID: Task<Void, Never>] = [:]
    private var cancellables: Set<AnyCancellable> = []
    private let searchIndex = SearchIndex()

    public init(engine: any BrowserEngineProtocol, settingsStore: SettingsStore? = nil, persistence: PersistenceManager = .shared) {
        self.engine = engine; self.settingsStore = settingsStore ?? SettingsStore(persistence: persistence); self.persistence = persistence
        self.bookmarks = persistence.load([BookmarkItem].self, from: Self.bookmarksFilename) ?? PersistenceManager.defaultBookmarks()
        self.readingList = persistence.load([ReadingListItem].self, from: Self.readingListFilename) ?? PersistenceManager.defaultReadingList()
        let lh = persistence.load([HistoryEntry].self, from: Self.historyFilename) ?? []; rebuildHistoryBuffer(fromNewestFirst: lh); _cachedHistory = lh
        self.tabGroups = persistence.load([TabGroup].self, from: Self.tabGroupsFilename) ?? PersistenceManager.defaultTabGroups()
        self.recentlyClosedTabs = persistence.load([ClosedTabRecord].self, from: Self.closedTabsFilename) ?? []
        self.privacyStats = persistence.load(PrivacyStats.self, from: Self.privacyStatsFilename) ?? PrivacyStats()
        self.recentSearches = persistence.load([RecentSearchRecord].self, from: Self.recentSearchesFilename) ?? []
        self.engine.delegate = self; self.engineCapabilities = engine.capabilities; self.settingsStore.bind(engine: engine); pruneExpiredHistory()
        let flag = ProcessInfo.processInfo.environment["SAFARIUM_IMPORT_SAFARI_ON_LAUNCH"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if flag == "1" || flag == "true" || flag == "yes" { _ = syncFromSafariLibrary(replaceExisting: true) }
        self.settingsStore.$settings.sink { [weak self] n in
            guard let self else { return }; let o = self.settingsStore.settings
            if o.tabBarLayout != n.tabBarLayout || o.alwaysShowTabBar != n.alwaysShowTabBar || o.showWebsiteIconsInTabs != n.showWebsiteIconsInTabs || o.alwaysShowWebsiteTitlesInTabs != n.alwaysShowWebsiteTitlesInTabs || o.showColorInToolbar != n.showColorInToolbar || o.showFullWebsiteAddress != n.showFullWebsiteAddress || o.toolbarConfig != n.toolbarConfig || o.searchEngine != n.searchEngine || o.blockTrackersAndAds != n.blockTrackersAndAds || o.httpsOnlyMode != n.httpsOnlyMode || o.extensions != n.extensions || o.enableSmartSearchField != n.enableSmartSearchField || o.includeSearchEngineSuggestions != n.includeSearchEngineSuggestions || o.showDevelopMenu != n.showDevelopMenu { self.objectWillChange.send() }
        }.store(in: &cancellables)
        self.settingsStore.$adaptiveBackgroundColorScheme.removeDuplicates().dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        self.settingsStore.$hasActiveStartPageWallpaper.removeDuplicates().dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    private func tabLoc(_ h: BrowserTabHandle) -> (BrowserWindowState, Int, UUID)? {
        guard let loc = handleToLocation[h], let w = windowById[loc.windowId], let idx = w.tabIndex(for: loc.tabId) else { return nil }; return (w, idx, loc.tabId)
    }
    public func updateNativeExtensions(_ actions: [NativeChromeExtensionAction], for window: BrowserWindowState) {
        if window.nativeExtensions != actions { window.nativeExtensions = actions }
        if (activeWindowId == window.id || activeWindow?.id == window.id || nativeExtensions.isEmpty), nativeExtensions != actions { nativeExtensions = actions }
        for a in actions { if let png = a.iconPNGData, !png.isEmpty, let img = NSImage(data: png) { extensionIconImages[a.id] = img } }
    }
    public func extensionIcon(for action: NativeChromeExtensionAction) -> NSImage? {
        if let c = extensionIconImages[action.id] { return c }; guard let png = action.iconPNGData, !png.isEmpty, let img = NSImage(data: png) else { return nil }; extensionIconImages[action.id] = img; return img
    }
    public func triggerNativeExtensionAction(id: String, anchorInWindow: CGRect, in window: BrowserWindowState? = nil) { if let t = window ?? activeWindow { onTriggerNativeExtensionAction?(t.id, id, anchorInWindow) } }
    public func openChromeWebStore(in window: BrowserWindowState? = nil) { if let t = window ?? activeWindow, let h = onOpenChromeWebStore { h(t.id) } else { _ = createTab(in: window ?? activeWindow, urlString: "https://chromewebstore.google.com", select: true) } }
    public func openExtensionsPage(in window: BrowserWindowState? = nil) { if let t = window ?? activeWindow, let h = onOpenExtensionsPage { h(t.id) } else { openSettings(pane: .extensions) } }
    public func setNativeExtensionEnabled(_ enabled: Bool, id: String, in window: BrowserWindowState? = nil) { if let t = window ?? activeWindow { onSetNativeExtensionEnabled?(t.id, id, enabled) } }
    public func uninstallNativeExtension(id: String, in window: BrowserWindowState? = nil) { if let t = window ?? activeWindow { onUninstallNativeExtension?(t.id, id) } }
    public func registerWindow(isPrivate: Bool = false, initialURL: String? = nil) -> BrowserWindowState {
        let win = BrowserWindowState(isPrivate: isPrivate, appState: self); windows.append(win); activeWindowId = win.id
        let url = initialURL ?? (settingsStore.settings.newWindowOpensWith == .startPage ? SafariumURL.startPage : settingsStore.settings.newWindowOpensWith == .homepage ? settingsStore.settings.homepageURL : SafariumURL.blankPage)
        _ = createTab(in: win, urlString: url, select: true); return win
    }
    public func unregisterWindow(_ windowState: BrowserWindowState) {
        liveSuggestTasks[windowState.id]?.cancel(); liveSuggestTasks.removeValue(forKey: windowState.id)
        for tab in windowState.tabs { thumbnailCaptureTasks[tab.id]?.cancel(); thumbnailCaptureTasks.removeValue(forKey: tab.id); tabThumbnails.removeValue(forKey: tab.id); if let h = tab.engineHandle { handleToLocation.removeValue(forKey: h); engine.destroyTab(h) } }
        windows.removeAll { $0.id == windowState.id }; if activeWindowId == windowState.id { activeWindowId = windows.last?.id }
    }
    public func registerNativeEngineHandle(_ handle: BrowserTabHandle, windowId: UUID, tabId: UUID) { handleToLocation[handle] = (windowId, tabId) }
    public func unregisterNativeEngineHandle(_ handle: BrowserTabHandle) { handleToLocation.removeValue(forKey: handle) }
    public func openCustomizeToolbar() { primaryWindow?.isCustomizeToolbarPresented = true }
    public func openSettings(pane: SettingsPaneKind = .general) { selectedSettingsPane = pane; onOpenSettingsWindow?(pane) }
    public func setCurrentPageAsHomepage() { if let u = primaryWindow?.activeTab?.urlString, !SafariumURL.isStartPage(u) { settingsStore.settings.homepageURL = u } }

    @discardableResult
    public func createTab(in window: BrowserWindowState? = nil, urlString: String? = nil, groupId: UUID? = nil, select: Bool = true, afterTabId: UUID? = nil) -> TabItem? {
        guard let w = window ?? primaryWindow else { return nil }
        let url = urlString ?? (settingsStore.settings.newTabOpensWith == .startPage ? SafariumURL.startPage : settingsStore.settings.newTabOpensWith == .homepage ? settingsStore.settings.homepageURL : SafariumURL.blankPage)
        var tab = TabItem(urlString: url, title: SafariumURL.isStartPage(url) ? "起始页" : SafariumURL.displayDomain(for: url), isPrivate: w.isPrivate, groupId: groupId ?? w.selectedTabGroupId)
        if !tab.isStartPage { let c = engine.createTab(initialURL: url, isPrivate: w.isPrivate); tab.engineHandle = c.handle; tab.isLoading = true; tab.loadingProgress = 0.12; handleToLocation[c.handle] = (w.id, tab.id) }
        let pinnedEnd = w.tabs.lastIndex(where: \.isPinned).map { $0 + 1 } ?? 0
        if let afterTabId, let idx = w.tabIndex(for: afterTabId) { w.tabs.insert(tab, at: max(idx + 1, pinnedEnd)) } else { w.tabs.append(tab) }
        if select { selectTab(tab.id, in: w) }; return tab
    }
    public func selectTab(_ tabId: UUID, in window: BrowserWindowState? = nil, dismissTabOverview: Bool = true) {
        guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { return }
        if let pid = w.activeTabId, pid != tabId, let pi = w.tabIndex(for: pid), let h = w.tabs[pi].engineHandle {
            if !w.tabs[pi].isStartPage && tabThumbnails[pid] == nil { captureThumbnail(for: pid, in: w) }
            engine.hideTab(h)
        }
        if w.selectedTabGroupId != w.tabs[idx].groupId { w.selectedTabGroupId = w.tabs[idx].groupId }
        w.activeTabId = tabId; if dismissTabOverview && w.isTabOverviewVisible { w.isTabOverviewVisible = false; w.revealViewportForTabOverview = false }; if w.isAddressBarFocused { w.isAddressBarFocused = false }
        if w.selectedSuggestionIndex != 0 { w.selectedSuggestionIndex = 0 }; cancelLiveSearchSuggestions(in: w); if w.hoverURL != nil { w.hoverURL = nil }
        let sel = w.tabs[idx]; if sel.isStartPage && w.isFindBarVisible { w.isFindBarVisible = false }; if let h = sel.engineHandle, !sel.isStartPage { engine.showTab(h) }
    }
    public func navigateActiveTab(to rawInput: String, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow else { return }
        if let tid = w.activeTabId { navigate(tabId: tid, to: rawInput, in: w) }
        else { _ = createTab(in: w, urlString: SafariumURL.normalizedURLOrSearch(rawInput, searchEngine: settingsStore.settings.searchEngine), select: true) }
    }
    public func navigate(tabId: UUID, to rawInput: String, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { return }
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines); if !w.isPrivate, SafariumURL.isSearchQuery(trimmed) { recordRecentSearch(trimmed) }
        let norm = SafariumURL.normalizedURLOrSearch(rawInput, searchEngine: settingsStore.settings.searchEngine); var t = w.tabs[idx]
        if SafariumURL.isStartPage(norm) {
            if let h = t.engineHandle { engine.hideTab(h) }
            t.urlString = SafariumURL.startPage; t.title = "起始页"; t.isLoading = false; t.loadingProgress = 0; t.isHTTPS = false; t.certificate = nil
            w.tabs[idx] = t; w.isAddressBarFocused = false; return
        }
        if t.isStartPage { t.hasStartPageBackEntry = true }
        t.urlString = norm; t.isLoading = true; t.loadingProgress = 0.1; w.tabs[idx] = t; w.isAddressBarFocused = false; w.selectedSuggestionIndex = 0; cancelLiveSearchSuggestions(in: w)
        if let h = w.tabs[idx].engineHandle { engine.showTab(h); engine.navigate(h, to: norm) }
        else { let c = engine.createTab(initialURL: norm, isPrivate: w.isPrivate); w.tabs[idx].engineHandle = c.handle; handleToLocation[c.handle] = (w.id, tabId); engine.showTab(c.handle) }
    }
    public func closeTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { return }
        let closing = w.tabs[idx]
        if !closing.isPrivate, !closing.isStartPage {
            recentlyClosedTabs.insert(ClosedTabRecord(urlString: closing.urlString, title: closing.displayTitle, faviconURL: closing.faviconURL, closedAt: Date(), groupId: closing.groupId), at: 0)
            if recentlyClosedTabs.count > 30 { recentlyClosedTabs.removeLast(recentlyClosedTabs.count - 30) }
        }
        if let h = closing.engineHandle { handleToLocation.removeValue(forKey: h); engine.destroyTab(h) }
        thumbnailCaptureTasks[tabId]?.cancel(); thumbnailCaptureTasks.removeValue(forKey: tabId); tabThumbnails.removeValue(forKey: tabId)
        let pos = w.visibleTabs.firstIndex(where: { $0.id == tabId }) ?? 0; w.tabs.remove(at: idx); let rem = w.visibleTabs
        if rem.isEmpty {
            if w.tabs.isEmpty { w.activeTabId = nil; if windows.count > 1 { onWindowShouldClose?(w.id) } else { _ = createTab(in: w, urlString: SafariumURL.startPage, select: true) } }
            else { w.selectedTabGroupId = w.tabs.last?.groupId; if let fb = w.visibleTabs.last { selectTab(fb.id, in: w) } }
        } else if w.activeTabId == tabId { selectTab(rem[min(pos, rem.count - 1)].id, in: w) }
    }
    public func closeOtherTabs(except tabId: UUID, in window: BrowserWindowState? = nil) { guard let w = window ?? primaryWindow else { return }; for id in w.visibleTabs.filter({ $0.id != tabId && !$0.isPinned }).map(\.id) { closeTab(id, in: w) } }
    public func duplicateTab(_ tabId: UUID, in window: BrowserWindowState? = nil) { guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { return }; let t = w.tabs[idx]; _ = createTab(in: w, urlString: t.urlString, groupId: t.groupId, select: true, afterTabId: tabId) }
    public func togglePinTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { return }; var t = w.tabs.remove(at: idx); t.isPinned.toggle()
        w.tabs.insert(t, at: w.tabs.lastIndex(where: \.isPinned).map { $0 + 1 } ?? 0)
    }
    public func toggleMuteTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { return }; let m = !w.tabs[idx].isMuted; w.tabs[idx].isMuted = m; if let h = w.tabs[idx].engineHandle { engine.setMuted(m, for: h) }
    }
    public func moveTab(_ tabId: UUID, toGroup groupId: UUID?, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { return }; w.tabs[idx].groupId = groupId; if w.activeTabId == tabId { w.selectedTabGroupId = groupId }
    }
    public func reorderTab(_ sourceId: UUID, before targetId: UUID, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, sourceId != targetId, let f = w.tabIndex(for: sourceId), let t = w.tabIndex(for: targetId) else { return }
        let moving = w.tabs.remove(at: f), pinned = w.tabs.prefix(while: \.isPinned).count, raw = f < t ? t - 1 : t
        w.tabs.insert(moving, at: moving.isPinned ? max(0, min(pinned, raw)) : max(pinned, min(w.tabs.count, raw)))
    }
    public func reopenLastClosedTab(in window: BrowserWindowState? = nil) { if let first = recentlyClosedTabs.first { reopenClosedTab(first, in: window) } }
    public func reopenClosedTab(_ r: ClosedTabRecord, in window: BrowserWindowState? = nil) { recentlyClosedTabs.removeAll { $0.id == r.id }; _ = createTab(in: window, urlString: r.urlString, groupId: r.groupId, select: true) }
    public func cycleTab(delta: Int, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow else { return }; let list = w.visibleTabs
        guard list.count > 1, let aid = w.activeTabId, let cur = list.firstIndex(where: { $0.id == aid }) else { return }; selectTab(list[(cur + delta + list.count) % list.count].id, in: w)
    }
    public func selectTabByNumber(_ number: Int, in window: BrowserWindowState? = nil) {
        guard settingsStore.settings.enableCmdNumberTabSwitching, let w = window ?? primaryWindow else { return }; let list = w.visibleTabs; guard !list.isEmpty else { return }
        if number == 9, let last = list.last { selectTab(last.id, in: w) } else if number >= 1, number <= list.count { selectTab(list[number - 1].id, in: w) }
    }

    public func goBack(in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let tab = w.activeTab else { return }
        if let h = tab.engineHandle, tab.canGoBack { engine.goBack(h) } else if !tab.isStartPage, tab.hasStartPageBackEntry { navigate(tabId: tab.id, to: SafariumURL.startPage, in: w) }
    }
    public func goForward(in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let tab = w.activeTab, let h = tab.engineHandle else { return }
        if tab.isStartPage { if let s = engine.currentState(for: h), !s.urlString.isEmpty { if let i = w.tabIndex(for: tab.id) { w.tabs[i].urlString = s.urlString; w.tabs[i].title = s.title; w.tabs[i].isHTTPS = s.isHTTPS }; engine.showTab(h) } }
        else if tab.canGoForward { engine.goForward(h) }
    }
    public func reloadOrStop(in window: BrowserWindowState? = nil, ignoreCache: Bool = false) { guard let t = (window ?? primaryWindow)?.activeTab, let h = t.engineHandle, !t.isStartPage else { return }; if t.isLoading { engine.stopLoading(h) } else { engine.reload(h, ignoreCache: ignoreCache) } }
    public func zoomIn(in window: BrowserWindowState? = nil) { if let h = (window ?? primaryWindow)?.activeTab?.engineHandle { engine.zoomIn(h) } }
    public func zoomOut(in window: BrowserWindowState? = nil) { if let h = (window ?? primaryWindow)?.activeTab?.engineHandle { engine.zoomOut(h) } }
    public func resetZoom(in window: BrowserWindowState? = nil) { if let h = (window ?? primaryWindow)?.activeTab?.engineHandle { engine.resetZoom(h) } }
    public func openDevTools(in window: BrowserWindowState? = nil) { if let t = (window ?? primaryWindow)?.activeTab, let h = t.engineHandle, !t.isStartPage { engine.openDevTools(for: h) } }
    public func printActivePage(in window: BrowserWindowState? = nil) { if let t = (window ?? primaryWindow)?.activeTab, let h = t.engineHandle, !t.isStartPage { engine.printPage(h) } }
    public func viewSource(in window: BrowserWindowState? = nil) { if let t = (window ?? primaryWindow)?.activeTab, let h = t.engineHandle, !t.isStartPage { engine.viewSource(h) } }
    public func navigationHistoryEntriesForActiveTab(in window: BrowserWindowState? = nil) -> [BrowserHistoryEntry] { (window ?? primaryWindow)?.activeTab?.engineHandle.map { engine.navigationHistoryEntries(for: $0) } ?? [] }
    public func performFind(query: String, forward: Bool = true, findNext: Bool = false, in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let t = w.activeTab, let h = t.engineHandle, !t.isStartPage else { return }; w.findQuery = query
        if query.isEmpty { engine.stopFinding(h, clearSelection: true); w.findResult = nil } else { engine.find(h, text: query, forward: forward, matchCase: w.findMatchCase, findNext: findNext) }
    }
    public func closeFindBar(in window: BrowserWindowState? = nil) { guard let w = window ?? primaryWindow else { return }; w.isFindBarVisible = false; w.findResult = nil; if let h = w.activeTab?.engineHandle { engine.stopFinding(h, clearSelection: true) } }
    @discardableResult public func createTabGroup(name: String, iconName: String = "square.on.square") -> TabGroup { let t = name.trimmingCharacters(in: .whitespacesAndNewlines), g = TabGroup(name: t.isEmpty ? "新建标签页组" : t, iconName: iconName); tabGroups.append(g); return g }
    public func renameTabGroup(id: UUID, to newName: String) { let t = newName.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty, let i = tabGroups.firstIndex(where: { $0.id == id }) { tabGroups[i].name = t } }
    public func deleteTabGroup(id: UUID) {
        tabGroups.removeAll { $0.id == id }
        for w in windows { for i in w.tabs.indices where w.tabs[i].groupId == id { w.tabs[i].groupId = nil }; if w.selectedTabGroupId == id { w.selectedTabGroupId = nil; if let f = w.visibleTabs.first { selectTab(f.id, in: w) } } }
    }
    public func selectTabGroup(_ groupId: UUID?, in window: BrowserWindowState? = nil) { guard let w = window ?? primaryWindow else { return }; w.selectedTabGroupId = groupId; if let f = w.visibleTabs.first { selectTab(f.id, in: w) } else { _ = createTab(in: w, urlString: SafariumURL.startPage, groupId: groupId, select: true) } }
    public func tabsCount(inGroup groupId: UUID?, window: BrowserWindowState? = nil) -> Int { (window ?? primaryWindow)?.tabs.count(where: { $0.groupId == groupId }) ?? 0 }

    public var favoriteBookmarks: [BookmarkItem] {
        if _cachedFavoritesVersion == bookmarksVersion { return _cachedFavorites }; var out: [BookmarkItem] = []
        func walk(_ items: [BookmarkItem], inFav: Bool) { for it in items { if it.isFolder { walk(it.children, inFav: inFav || it.title == "个人收藏") } else if it.isFavorite || inFav { out.append(it) } } }
        walk(bookmarks, inFav: false); _cachedFavorites = out; _cachedFavoritesVersion = bookmarksVersion; return out
    }
    public func bookmark(for id: UUID) -> BookmarkItem? {
        if _bookmarkByIdVersion != bookmarksVersion {
            var map: [UUID: BookmarkItem] = [:]; func walk(_ items: [BookmarkItem]) { for it in items { map[it.id] = it; if it.isFolder { walk(it.children) } } }
            walk(bookmarks); _bookmarkById = map; _bookmarkByIdVersion = bookmarksVersion
        }
        return _bookmarkById[id]
    }
    public func addFavorite(title: String, urlString: String, iconColorHex: String? = nil) {
        let item = BookmarkItem.favorite(title: title, urlString: SafariumURL.normalizedURLOrSearch(urlString, searchEngine: settingsStore.settings.searchEngine), iconColorHex: iconColorHex)
        if let i = bookmarks.firstIndex(where: { $0.isFolder && $0.title == "个人收藏" }) { bookmarks[i].children.append(item) } else { bookmarks.insert(BookmarkItem.folder(title: "个人收藏", children: [item]), at: 0) }
    }
    public func addBookmark(title: String, urlString: String, toFolderId folderId: UUID? = nil, isFavorite: Bool = false) {
        let norm = SafariumURL.normalizedURLOrSearch(urlString, searchEngine: settingsStore.settings.searchEngine), item = BookmarkItem(title: title, urlString: norm, isFavorite: isFavorite)
        if let folderId, insertBookmark(item, into: folderId, list: &bookmarks) { return }; if isFavorite { addFavorite(title: title, urlString: norm) } else { bookmarks.append(item) }
    }
    public func addBookmarkFolder(title: String, parentFolderId: UUID? = nil) {
        let folder = BookmarkItem.folder(title: title); if let parentFolderId, insertBookmark(folder, into: parentFolderId, list: &bookmarks) { return }; bookmarks.append(folder)
    }
    public func updateBookmark(id: UUID, title: String, urlString: String) { _ = mutateBookmark(id: id, list: &bookmarks) { $0.title = title; if !$0.isFolder { $0.urlString = urlString } } }
    public func deleteBookmark(id: UUID) { removeBookmark(id: id, list: &bookmarks) }
    public func bookmarkCurrentPage(in window: BrowserWindowState? = nil, isFavorite: Bool = true) {
        guard let w = window ?? primaryWindow, let t = w.activeTab, !t.isStartPage else { return }
        addBookmark(title: t.displayTitle, urlString: t.urlString, isFavorite: isFavorite); w.showToast("已添加到\(isFavorite ? "个人收藏" : "书签")")
    }
    @discardableResult
    public func syncFromSafariLibrary(at url: URL = BookmarkImporter.defaultSafariBookmarksURL, replaceExisting: Bool = false) -> SafariLibraryImportResult {
        let result = BookmarkImporter.importFullSafariLibrary(at: url); guard case let .success(p) = result else { return result }
        if replaceExisting { bookmarks = p.bookmarks; readingList = p.readingList; tabGroups = [] } else {
            if !p.favorites.isEmpty {
                if let i = bookmarks.firstIndex(where: { $0.isFolder && $0.title == "个人收藏" }) { let ex = Set(bookmarks[i].children.map(\.urlString)); bookmarks[i].children.append(contentsOf: p.favorites.filter { !ex.contains($0.urlString) }) }
                else { bookmarks.insert(BookmarkItem.folder(title: "个人收藏", children: p.favorites), at: 0) }
            }
            let extra = p.bookmarks.filter { !($0.isFolder && $0.title == "个人收藏") }; if !extra.isEmpty { bookmarks.append(BookmarkItem.folder(title: "从 Safari 导入", children: extra)) }
            let exRL = Set(readingList.map(\.urlString)), newRL = p.readingList.filter { !exRL.contains($0.urlString) }; if !newRL.isEmpty { readingList.insert(contentsOf: newRL, at: 0) }
        }
        return result
    }
    @discardableResult public func importSafariBookmarks() -> BookmarkImportResult {
        switch syncFromSafariLibrary(replaceExisting: false) { case let .success(p): return .success(importedCount: p.totalImportedCount, folder: .folder(title: "从 Safari 导入", children: p.bookmarks)); case let .empty(m): return .empty(message: m); case let .failure(m): return .failure(message: m) }
    }
    @discardableResult public func importChromeBookmarks() -> BookmarkImportResult { let r = BookmarkImporter.importFromChrome(); if case let .success(_, f) = r { bookmarks.append(f) }; return r }
    private func insertBookmark(_ item: BookmarkItem, into fid: UUID, list: inout [BookmarkItem]) -> Bool {
        for i in list.indices where list[i].isFolder { if list[i].id == fid { list[i].children.append(item); return true }; if insertBookmark(item, into: fid, list: &list[i].children) { return true } }; return false
    }
    private func mutateBookmark(id: UUID, list: inout [BookmarkItem], transform: (inout BookmarkItem) -> Void) -> Bool {
        for i in list.indices { if list[i].id == id { transform(&list[i]); return true }; if list[i].isFolder, mutateBookmark(id: id, list: &list[i].children, transform: transform) { return true } }; return false
    }
    private func removeBookmark(id: UUID, list: inout [BookmarkItem]) { list.removeAll { $0.id == id }; for i in list.indices where list[i].isFolder { removeBookmark(id: id, list: &list[i].children) } }
    public func addToReadingList(title: String, urlString: String, summary: String = "") {
        guard !SafariumURL.isStartPage(urlString), !readingList.contains(where: { $0.urlString == urlString }) else { return }
        readingList.insert(ReadingListItem(title: title, urlString: urlString, summary: summary), at: 0)
    }
    public func addCurrentPageToReadingList(in window: BrowserWindowState? = nil) {
        guard let w = window ?? primaryWindow, let t = w.activeTab, !t.isStartPage else { return }; addToReadingList(title: t.displayTitle, urlString: t.urlString); w.showToast("已添加到阅读列表")
    }
    public func toggleReadingListRead(id: UUID) { if let i = readingList.firstIndex(where: { $0.id == id }) { readingList[i].isRead.toggle() } }
    public func removeReadingListItem(id: UUID) { readingList.removeAll { $0.id == id } }

    private func rebuildHistoryBuffer(fromNewestFirst list: [HistoryEntry]) {
        historyBuffer = list.reversed().map { Optional($0) }; historyHeadOffset = 0; historyActiveCount = list.count
        historyIndexByURL.removeAll(keepingCapacity: true); historyIndexByURL.reserveCapacity(list.count)
        for (i, e) in historyBuffer.enumerated() { if let e { historyIndexByURL[e.urlString] = i } }
    }
    private func compactHistoryBufferIfNeeded() {
        guard historyHeadOffset > 512 || historyBuffer.count > 4096 else { return }
        var c: [HistoryEntry?] = []; c.reserveCapacity(historyActiveCount); historyIndexByURL.removeAll(keepingCapacity: true)
        for i in historyHeadOffset..<historyBuffer.count { if let e = historyBuffer[i] { historyIndexByURL[e.urlString] = c.count; c.append(e) } }
        historyBuffer = c; historyHeadOffset = 0
    }
    public func recordHistoryVisit(urlString: String, title: String, faviconURL: String? = nil) {
        guard !SafariumURL.isStartPage(urlString), urlString != SafariumURL.blankPage else { return }
        objectWillChange.send(); let now = Date()
        if let oldIdx = historyIndexByURL[urlString], var entry = historyBuffer[oldIdx] {
            if !title.isEmpty { entry.title = title }; entry.visitedAt = now; entry.visitCount += 1; if let faviconURL { entry.faviconURL = faviconURL }
            if oldIdx == historyBuffer.count - 1 { historyBuffer[oldIdx] = entry } else { historyBuffer[oldIdx] = nil; historyBuffer.append(entry); historyIndexByURL[urlString] = historyBuffer.count - 1 }
        } else {
            let d = SafariumURL.displayDomain(for: urlString), entry = HistoryEntry(title: title.isEmpty ? d : title, urlString: urlString, domain: d, faviconURL: faviconURL, visitedAt: now, visitCount: 1)
            historyBuffer.append(entry); historyIndexByURL[urlString] = historyBuffer.count - 1; historyActiveCount += 1
            while historyActiveCount > 2000 && historyHeadOffset < historyBuffer.count {
                if let ev = historyBuffer[historyHeadOffset] { historyBuffer[historyHeadOffset] = nil; if historyIndexByURL[ev.urlString] == historyHeadOffset { historyIndexByURL.removeValue(forKey: ev.urlString) }; historyActiveCount -= 1 }
                historyHeadOffset += 1
            }
        }
        compactHistoryBufferIfNeeded(); _cachedHistory = nil; historyVersion &+= 1
        persistence.save(ReversedHistoryEncoder(buffer: historyBuffer, head: historyHeadOffset, count: historyActiveCount), to: Self.historyFilename)
    }
    public var frequentlyVisitedSites: [HistoryEntry] {
        if _cachedFrequentlyVisitedVersion == historyVersion { return _cachedFrequentlyVisited }
        var top: [HistoryEntry] = []; top.reserveCapacity(8)
        @inline(__always) func higher(_ a: HistoryEntry, _ b: HistoryEntry) -> Bool { a.visitCount != b.visitCount ? a.visitCount > b.visitCount : a.visitedAt > b.visitedAt }
        var i = historyBuffer.count - 1
        while i >= historyHeadOffset {
            if let e = historyBuffer[i], (top.count < 8 || higher(e, top[top.count - 1])) {
                var pos = top.count; if pos == 8 { top.removeLast(); pos = 7 }
                while pos > 0 && higher(e, top[pos - 1]) { pos -= 1 }
                top.insert(e, at: pos)
            }
            i -= 1
        }
        _cachedFrequentlyVisited = top; _cachedFrequentlyVisitedVersion = historyVersion; return top
    }
    public func deleteHistoryEntry(id: UUID) {
        for i in historyHeadOffset..<historyBuffer.count {
            if let e = historyBuffer[i], e.id == id {
                objectWillChange.send(); historyBuffer[i] = nil; if historyIndexByURL[e.urlString] == i { historyIndexByURL.removeValue(forKey: e.urlString) }
                historyActiveCount -= 1; _cachedHistory = nil; historyVersion &+= 1; persistence.save(ReversedHistoryEncoder(buffer: historyBuffer, head: historyHeadOffset, count: historyActiveCount), to: Self.historyFilename); return
            }
        }
    }
    public func clearHistory() {
        objectWillChange.send(); historyBuffer.removeAll(); historyIndexByURL.removeAll(); historyHeadOffset = 0; historyActiveCount = 0
        _cachedHistory = []; historyVersion &+= 1; persistence.save([HistoryEntry](), to: Self.historyFilename)
    }
    public func pruneExpiredHistory() {
        guard let maxAge = settingsStore.settings.historyClearInterval.timeInterval else { return }
        let cutoff = Date().addingTimeInterval(-maxAge); var changed = false
        for i in historyHeadOffset..<historyBuffer.count { if let e = historyBuffer[i], e.visitedAt < cutoff { if !changed { objectWillChange.send(); changed = true }; historyBuffer[i] = nil; if historyIndexByURL[e.urlString] == i { historyIndexByURL.removeValue(forKey: e.urlString) }; historyActiveCount -= 1 } }
        if changed { _cachedHistory = nil; historyVersion &+= 1; persistence.save(ReversedHistoryEncoder(buffer: historyBuffer, head: historyHeadOffset, count: historyActiveCount), to: Self.historyFilename) }
    }
    public func clearBrowsingData(cache: Bool = true, cookies: Bool = true, clearHistoryToo: Bool = false, completion: (@MainActor @Sendable () -> Void)? = nil) { if clearHistoryToo { clearHistory() }; engine.clearBrowsingData(cache: cache, cookies: cookies, completion: completion) }
    public var activeDownloadsProgress: Double? { let a = downloads.filter { $0.state == .inProgress }; return a.isEmpty ? nil : a.map(\.progress).reduce(0, +) / Double(a.count) }
    public func cancelDownload(id: Int) { engine.cancelDownload(id: id); if let i = downloads.firstIndex(where: { $0.id == id }) { downloads[i].state = .canceled } }
    public func clearCompletedDownloads() { downloads.removeAll { $0.state != .inProgress } }
    public func revealDownloadInFinder(_ item: DownloadItem) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.fullPath)]) }
    public func openDownload(_ item: DownloadItem) { openDownloadedFileHandler(URL(fileURLWithPath: item.fullPath)) }
    public func recordRecentSearch(_ query: String) {
        let t = query.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
        recentSearches.removeAll { $0.query.caseInsensitiveCompare(t) == .orderedSame }
        recentSearches.insert(RecentSearchRecord(query: t, timestamp: Date()), at: 0); if recentSearches.count > 50 { recentSearches.removeLast(recentSearches.count - 50) }
    }
    public func dismissAddressBarFocus(in window: BrowserWindowState? = nil) {
        guard let t = window ?? primaryWindow else { return }; if t.isAddressBarFocused { t.isAddressBarFocused = false }; t.selectedSuggestionIndex = 0; cancelLiveSearchSuggestions(in: t)
    }
    public func cancelLiveSearchSuggestions(in window: BrowserWindowState) {
        liveSuggestTasks[window.id]?.cancel(); liveSuggestTasks.removeValue(forKey: window.id); if !window.liveSearchSuggestions.isEmpty { window.liveSearchSuggestions = [] }
    }
    public func fetchLiveSearchSuggestions(for query: String, in window: BrowserWindowState) {
        liveSuggestTasks[window.id]?.cancel(); let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, settingsStore.settings.enableSmartSearchField, settingsStore.settings.includeSearchEngineSuggestions,
              SafariumURL.isSearchQuery(trimmed), let endpoint = settingsStore.settings.searchEngine.suggestEndpointURL(for: trimmed) else { window.liveSearchSuggestions = []; return }
        let engineKind = settingsStore.settings.searchEngine
        liveSuggestTasks[window.id] = Task { [weak self, weak window] in
            try? await Task.sleep(for: .milliseconds(100)); guard !Task.isCancelled else { return }
            var payload: Data? = await withCheckedContinuation { cont in Task { @MainActor [weak self] in guard let self else { cont.resume(returning: nil); return }; self.engine.fetchURL(endpoint.absoluteString) { cont.resume(returning: $0) } } }
            guard !Task.isCancelled else { return }
            if payload == nil || payload?.isEmpty == true {
                var req = URLRequest(url: endpoint); req.timeoutInterval = 2.5; req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                payload = try? await URLSession.shared.data(for: req).0
            }
            guard !Task.isCancelled, let payload, !payload.isEmpty else { return }
            let parsed = Self.parseSearchSuggestions(data: payload, engineKind: engineKind)
            await MainActor.run {
                guard let self, let window, window.isAddressBarFocused else { return }; let cur = window.addressBarDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard cur == trimmed else { return }; window.liveSearchSuggestions = parsed
                if window.selectedSuggestionIndex >= self.groupedSuggestions(for: cur, in: window).reduce(0, { $0 + $1.items.count }) { window.selectedSuggestionIndex = 0 }
            }
        }
    }
    private nonisolated static func parseSearchSuggestions(data: Data, engineKind: SearchEngineKind) -> [AddressBarSuggestion] {
        let obj = (try? JSONSerialization.jsonObject(with: data)) ?? String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))))?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        guard let obj else { return [] }; let sec = engineKind.suggestionsSectionTitle; var out: [AddressBarSuggestion] = [], seen: Set<String> = []
        func push(_ raw: String, desc: String = "") -> Bool {
            let term = raw.trimmingCharacters(in: .whitespacesAndNewlines); guard !term.isEmpty, seen.insert(term.lowercased()).inserted else { return false }
            out.append(AddressBarSuggestion(kind: .search, title: term, subtitle: desc, urlString: engineKind.searchURL(for: term), systemImage: "magnifyingglass", sectionTitle: sec)); return out.count >= 10
        }
        if let json = obj as? [Any], json.count >= 2, let terms = json[1] as? [String] { let descs = (json.count >= 3 ? json[2] as? [String] : nil) ?? []; for (i, t) in terms.enumerated() { if push(t, desc: i < descs.count ? descs[i].trimmingCharacters(in: .whitespacesAndNewlines) : "") { break } } }
        else if let dict = obj as? [String: Any], let group = dict["g"] as? [[String: Any]] { for item in group { if let t = item["q"] as? String, push(t) { break } } }
        return out
    }
    public func groupedSuggestions(for query: String, in window: BrowserWindowState) -> [AddressBarSuggestionSection] {
        guard settingsStore.settings.enableSmartSearchField else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines); guard !trimmed.isEmpty else { return [] }
        let needle = SearchIndex.lowercaseUTF8(trimmed), lower = String(decoding: needle, as: UTF8.self), eng = settingsStore.settings.searchEngine, searchTitle = eng.suggestionsSectionTitle
        var sections: [AddressBarSuggestionSection] = []
        if !SafariumURL.isSearchQuery(trimmed) {
            sections.append(AddressBarSuggestionSection(title: "最佳匹配", items: [AddressBarSuggestion(kind: .topHit, title: trimmed, subtitle: "前往网站", urlString: SafariumURL.normalizedURLOrSearch(trimmed, searchEngine: eng), systemImage: "globe", sectionTitle: "最佳匹配")]))
        } else if settingsStore.settings.includeSearchEngineSuggestions {
            var items: [AddressBarSuggestion] = [], seen: Set<String> = []
            for rec in recentSearches {
                let b = SearchIndex.lowercaseUTF8(rec.query); guard SearchIndex.containsUTF8(b, needle), seen.insert(String(decoding: b, as: UTF8.self)).inserted else { continue }
                items.append(AddressBarSuggestion(kind: .recentSearch, title: rec.query, subtitle: rec.relativeTimestampText(now: window.suggestionReferenceDate), urlString: eng.searchURL(for: rec.query), systemImage: "clock", sectionTitle: searchTitle))
                if items.count >= 3 { break }
            }
            if seen.insert(lower).inserted { items.insert(AddressBarSuggestion(kind: .search, title: trimmed, subtitle: "", urlString: eng.searchURL(for: trimmed), systemImage: "magnifyingglass", sectionTitle: searchTitle), at: 0) }
            for live in window.liveSearchSuggestions where seen.insert(live.title.lowercased()).inserted { items.append(live); if items.count >= 10 { break } }
            if !items.isEmpty { sections.append(AddressBarSuggestionSection(title: searchTitle, items: items)) }
        }
        searchIndex.ensure(bmVersion: bookmarksVersion, bookmarks: bookmarks, histVersion: historyVersion, buffer: historyBuffer, head: historyHeadOffset)
        var bh: [AddressBarSuggestion] = [], seenURLs: Set<String> = []
        searchIndex.scan(needle: needle, inBookmarks: true, limit: 3, skip: { !seenURLs.insert($0).inserted }) { bh.append(AddressBarSuggestion(kind: .bookmark, title: $0.title, subtitle: $0.subtitle, urlString: $0.urlString, systemImage: $0.isFavorite ? "star.fill" : "book", sectionTitle: "书签和历史记录")) }
        searchIndex.scan(needle: needle, inBookmarks: false, limit: max(0, 5 - bh.count), skip: { !seenURLs.insert($0).inserted }) { bh.append(AddressBarSuggestion(kind: .history, title: $0.title, subtitle: $0.subtitle, urlString: $0.urlString, systemImage: "clock", sectionTitle: "书签和历史记录")) }
        if !bh.isEmpty { sections.append(AddressBarSuggestionSection(title: "书签和历史记录", items: bh)) }
        return sections
    }
    public func suggestions(for query: String) -> [AddressBarSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines); guard !trimmed.isEmpty else { return [] }
        let needle = SearchIndex.lowercaseUTF8(trimmed)
        searchIndex.ensure(bmVersion: bookmarksVersion, bookmarks: bookmarks, histVersion: historyVersion, buffer: historyBuffer, head: historyHeadOffset)
        var results: [AddressBarSuggestion] = [], seenURLs: Set<String> = []
        searchIndex.scan(needle: needle, inBookmarks: true, limit: 4, skip: nil) { seenURLs.insert($0.urlString); results.append(AddressBarSuggestion(kind: .bookmark, title: $0.title, subtitle: $0.subtitle, urlString: $0.urlString, systemImage: $0.isFavorite ? "star.fill" : "book")) }
        searchIndex.scan(needle: needle, inBookmarks: false, limit: max(0, 7 - results.count), skip: { seenURLs.contains($0) }) { seenURLs.insert($0.urlString); results.append(AddressBarSuggestion(kind: .history, title: $0.title, subtitle: $0.subtitle, urlString: $0.urlString, systemImage: "clock")) }
        let eng = settingsStore.settings.searchEngine
        results.append(AddressBarSuggestion(kind: .search, title: "使用 \(eng.displayName) 搜索 “\(trimmed)”", subtitle: eng.displayName, urlString: eng.searchURL(for: trimmed), systemImage: "magnifyingglass")); return results
    }
    public func favicon(for urlString: String) -> NSImage? { faviconImages[SafariumURL.displayDomain(for: urlString)] ?? faviconImages[urlString] }
    public func thumbnail(for tabId: UUID) -> NSImage? { tabThumbnails[tabId] }
    public func setThumbnail(_ image: NSImage?, for tabId: UUID) { if let image { tabThumbnails[tabId] = image } else { tabThumbnails.removeValue(forKey: tabId) } }
    public func captureActiveTabThumbnail(in window: BrowserWindowState? = nil, completion: (@MainActor () -> Void)? = nil) {
        if let w = window ?? primaryWindow, let id = w.activeTabId { captureThumbnail(for: id, in: w, completion: completion) } else { completion?() }
    }
    public func captureThumbnail(for tabId: UUID, in window: BrowserWindowState? = nil, completion: (@MainActor () -> Void)? = nil) {
        guard let w = window ?? primaryWindow, let idx = w.tabIndex(for: tabId) else { completion?(); return }; let tab = w.tabs[idx]; guard !tab.isStartPage, let handle = tab.engineHandle else { completion?(); return }
        engine.captureSnapshot(handle) { [weak self] img in
            if let self, let img, img.size.width >= 16, img.size.height >= 16, self.windows.contains(where: { $0.tabIndex(for: tabId) != nil }) {
                self.tabThumbnails[tabId] = Self.downscaleThumbnail(img, maxWidth: 1600, maxHeight: 1100)
            }
            completion?()
        }
        if tabThumbnails[tabId] == nil, let fb = captureSynchronousFallbackThumbnail(for: tab) { tabThumbnails[tabId] = fb }
    }
    public func toggleTabOverview(in window: BrowserWindowState) {
        if window.isTabOverviewVisible {
            window.requestDismissTabOverview()
            return
        }
        guard !window.isEnteringTabOverview else { return }
        dismissAddressBarFocus(in: window)
        guard let active = window.activeTab, !active.isStartPage, active.engineHandle != nil else {
            window.revealViewportForTabOverview = false
            window.isTabOverviewVisible = true
            return
        }
        window.isEnteringTabOverview = true
        var opened = false
        let finishOpen: @MainActor () -> Void = { [weak window] in
            guard !opened, let window else { return }
            opened = true
            window.isEnteringTabOverview = false
            window.revealViewportForTabOverview = false
            window.isTabOverviewVisible = true
        }
        captureThumbnail(for: active.id, in: window) { finishOpen() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.095) { finishOpen() }
    }
    public func scheduleThumbnailCapture(for tabId: UUID, in window: BrowserWindowState, delayMs: Int = 350, alsoRefreshLate: Bool = false) {
        thumbnailCaptureTasks[tabId]?.cancel()
        thumbnailCaptureTasks[tabId] = Task { @MainActor [weak self, weak window] in
            try? await Task.sleep(for: .milliseconds(delayMs)); guard !Task.isCancelled, let self, let window, window.tabIndex(for: tabId) != nil else { return }; self.captureThumbnail(for: tabId, in: window)
            if alsoRefreshLate { try? await Task.sleep(for: .milliseconds(1050)); guard !Task.isCancelled, window.activeTabId == tabId, window.tabIndex(for: tabId) != nil else { return }; self.captureThumbnail(for: tabId, in: window) }
        }
    }
    private func captureSynchronousFallbackThumbnail(for tab: TabItem) -> NSImage? {
        guard !tab.isStartPage, let h = tab.engineHandle, let hv = engine.view(for: h), hv.window != nil, hv.bounds.width > 40, hv.bounds.height > 40, let rep = hv.bitmapImageRepForCachingDisplay(in: hv.bounds) else { return nil }
        hv.cacheDisplay(in: hv.bounds, to: rep); let raw = NSImage(size: hv.bounds.size); raw.addRepresentation(rep)
        let scaled = Self.downscaleThumbnail(raw, maxWidth: 546, maxHeight: 360); return ImagePixelSampler.hasNonTrivialContent(scaled) ? scaled : nil
    }
    private static func downscaleThumbnail(_ image: NSImage, maxWidth: CGFloat, maxHeight: CGFloat) -> NSImage {
        let src = image.size; guard src.width > 1, src.height > 1 else { return image }; let s = min(maxWidth / src.width, maxHeight / src.height, 1.0)
        return NSImage(size: NSSize(width: max(64, round(src.width * s)), height: max(48, round(src.height * s))), flipped: false) { rect in NSGraphicsContext.current?.imageInterpolation = .high; image.draw(in: rect, from: NSRect(origin: .zero, size: src), operation: .copy, fraction: 1.0); return true }
    }
    public func engine(_ engine: any BrowserEngineProtocol, didUpdateNavigationState state: BrowserNavigationState, for tab: BrowserTabHandle) {
        guard let (win, idx, tabId) = tabLoc(tab) else { return }; if win.tabs[idx].isStartPage && state.urlString.isEmpty { return }
        let prevURL = win.tabs[idx].urlString, prevTitle = win.tabs[idx].title, wasLoading = win.tabs[idx].isLoading; var u = win.tabs[idx]
        if !state.urlString.isEmpty { u.urlString = state.urlString }; if !state.title.isEmpty { u.title = state.title }
        u.isLoading = state.isLoading; u.loadingProgress = state.loadingProgress; u.canGoBack = state.canGoBack; u.canGoForward = state.canGoForward
        u.isHTTPS = state.isHTTPS; u.certificate = state.certificate; if let fav = state.faviconURL, !fav.isEmpty { u.faviconURL = fav }
        u.isAudioPlaying = state.isAudioPlaying; u.isMuted = state.isMuted; u.zoomFactor = state.zoomFactor; if u != win.tabs[idx] { win.tabs[idx] = u }
        if !win.isPrivate, !state.urlString.isEmpty, !SafariumURL.isStartPage(state.urlString), (!state.isLoading || state.urlString != prevURL || (!state.title.isEmpty && state.title != prevTitle)) { recordHistoryVisit(urlString: state.urlString, title: state.title, faviconURL: state.faviconURL) }
        if !win.tabs[idx].isStartPage {
            if wasLoading && !state.isLoading { scheduleThumbnailCapture(for: tabId, in: win, delayMs: 350, alsoRefreshLate: win.activeTabId == tabId) }
            else if win.activeTabId == tabId && !state.isLoading, (tabThumbnails[tabId] == nil || state.urlString != prevURL || (!state.title.isEmpty && state.title != prevTitle)) { scheduleThumbnailCapture(for: tabId, in: win, delayMs: 350, alsoRefreshLate: false) }
        }
    }
    public func engine(_ engine: any BrowserEngineProtocol, didUpdateFavicon image: NSImage?, url: String?, for tab: BrowserTabHandle) {
        guard let (win, idx, _) = tabLoc(tab) else { return }; if let url { win.tabs[idx].faviconURL = url }
        if let image { let u = win.tabs[idx].urlString, h = SafariumURL.displayDomain(for: u); if !h.isEmpty { faviconImages[h] = image }; faviconImages[u] = image }
    }
    public func engine(_ engine: any BrowserEngineProtocol, didHoverURL urlString: String?, for tab: BrowserTabHandle) {
        guard let (win, _, tabId) = tabLoc(tab), win.activeTabId == tabId else { return }; let t = urlString?.trimmingCharacters(in: .whitespacesAndNewlines), next = (t?.isEmpty == false) ? t : nil; if win.hoverURL != next { win.hoverURL = next }
    }
    public func engine(_ engine: any BrowserEngineProtocol, didRequestNewTabWithURL urlString: String, disposition: BrowserPopupDisposition, from sourceTab: BrowserTabHandle?) {
        let loc = sourceTab.flatMap { handleToLocation[$0] }, win = loc.flatMap { windowById[$0.windowId] } ?? primaryWindow, tid = loc?.tabId ?? primaryWindow?.activeTabId
        switch disposition {
        case .currentTab: if let win, let tid { navigate(tabId: tid, to: urlString, in: win) }
        case .newForegroundTab: _ = createTab(in: win, urlString: urlString, select: settingsStore.settings.switchToNewTabImmediately, afterTabId: tid)
        case .newBackgroundTab: _ = createTab(in: win, urlString: urlString, select: false, afterTabId: tid)
        case .newWindow: if let openWin = onOpenNewWindow { _ = openWin(win?.isPrivate ?? false, urlString) } else { _ = createTab(in: win, urlString: urlString, select: true, afterTabId: tid) }
        }
    }
    public func engine(_ engine: any BrowserEngineProtocol, didUpdateDownload event: BrowserDownloadEvent) {
        if let existingIdx = downloads.firstIndex(where: { $0.id == event.id }) {
            let wasCompleted = downloads[existingIdx].state == .completed
            downloads[existingIdx] = DownloadItem(from: event, startedAt: downloads[existingIdx].startedAt)
            if event.state == .completed, !wasCompleted, SafariumURL.shouldAutoOpenDownload(path: event.fullPath, settingEnabled: settingsStore.settings.openSafeFilesAfterDownloading, fileExists: FileManager.default.fileExists(atPath: event.fullPath)) { openDownloadedFileHandler(URL(fileURLWithPath: event.fullPath)) }
            return
        }
        guard event.state != .canceled else { return }
        downloads.insert(DownloadItem(from: event), at: 0)
        if event.state == .inProgress || event.state == .completed {
            DispatchQueue.main.async { [weak self] in self?.primaryWindow?.isDownloadsPopoverPresented = true }
        }
        if event.state == .completed, SafariumURL.shouldAutoOpenDownload(path: event.fullPath, settingEnabled: settingsStore.settings.openSafeFilesAfterDownloading, fileExists: FileManager.default.fileExists(atPath: event.fullPath)) { openDownloadedFileHandler(URL(fileURLWithPath: event.fullPath)) }
    }
    public func engine(_ engine: any BrowserEngineProtocol, didRequestJSDialog request: BrowserJSDialogRequest) { guard let win = handleToLocation[request.tabHandle].flatMap({ windowById[$0.windowId] }) ?? primaryWindow else { request.completion(false, nil); return }; win.pendingJSDialog = request }
    public func engine(_ engine: any BrowserEngineProtocol, didRequestHTTPAuth request: BrowserHTTPAuthRequest) { guard let win = handleToLocation[request.tabHandle].flatMap({ windowById[$0.windowId] }) ?? primaryWindow else { request.completion(nil, nil); return }; win.pendingHTTPAuth = request }
    public func engine(_ engine: any BrowserEngineProtocol, didUpdateFindResult result: BrowserFindResult) { guard let (win, _, tabId) = tabLoc(result.tabHandle), win.activeTabId == tabId else { return }; win.findResult = result }
    public func engine(_ engine: any BrowserEngineProtocol, didBlockTracker event: BrowserTrackerBlockEvent) { if let loc = handleToLocation[event.tabHandle] { if windowById[loc.windowId]?.isPrivate == true { return } } else if windows.count == 1 && windows[0].isPrivate { return }; privacyStats.recordBlock(host: event.blockedHost, pageHost: event.pageHost, at: event.timestamp) }
    public func engine(_ engine: any BrowserEngineProtocol, didCloseTab tab: BrowserTabHandle) { if let (win, _, tabId) = tabLoc(tab) { closeTab(tabId, in: win) } }
    public func engine(_ engine: any BrowserEngineProtocol, didFocusTab tab: BrowserTabHandle) { dismissAddressBarFocus(in: handleToLocation[tab].flatMap { windowById[$0.windowId] } ?? primaryWindow) }
    public func engine(_ engine: any BrowserEngineProtocol, didFinishInitialSetup capabilities: BrowserEngineCapabilities) { engineCapabilities = capabilities }
}
