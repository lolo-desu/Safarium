import AppKit
import Combine
import Foundation

// MARK: - Dedicated Address Bar Anchor Observable (Isolates GeometryReader updates from root window)

@MainActor
public final class AddressBarAnchorState: ObservableObject {
    @Published public var rect: CGRect = .zero

    public func updateIfNeeded(_ newRect: CGRect) {
        guard newRect.width > 1, newRect.height > 1 else { return }
        if abs(rect.origin.x - newRect.origin.x) > 0.5
            || abs(rect.origin.y - newRect.origin.y) > 0.5
            || abs(rect.size.width - newRect.size.width) > 0.5
            || abs(rect.size.height - newRect.size.height) > 0.5
        {
            rect = newRect
        }
    }
}

// MARK: - Per-Window Observable State

/// Holds all tab, sidebar, toolbar overlay, and dialog state for a single Safarium browser window.
@MainActor
public final class BrowserWindowState: ObservableObject, Identifiable {
    public let id: UUID
    public let isPrivate: Bool
    public unowned let appState: AppState

    @Published public var tabs: [TabItem] = []
    @Published public var activeTabId: UUID?
    @Published public var selectedTabGroupId: UUID? = nil

    // Chrome UI state
    @Published public var isSidebarVisible: Bool = false
    @Published public var sidebarSection: SidebarSection = .tabGroups
    @Published public var isTabOverviewVisible: Bool = false
    @Published public var isCustomizeToolbarPresented: Bool = false
    @Published public var isAddressBarFocused: Bool = false {
        didSet {
            if isAddressBarFocused && !oldValue {
                suggestionReferenceDate = Date()
            }
        }
    }
    @Published public var addressBarDraftText: String = "" {
        didSet {
            if addressBarDraftText != oldValue {
                suggestionReferenceDate = Date()
            }
        }
    }
    @Published public var liveSearchSuggestions: [AddressBarSuggestion] = []
    @Published public var selectedSuggestionIndex: Int = 0
    /// Frozen reference date per focus/query session so `relativeTimestampText` stays deterministic across renders.
    public var suggestionReferenceDate: Date = Date()
    /// Isolated observable for address bar pill frame in window root coordinates (avoids broadcasting
    /// `BrowserWindowState.objectWillChange` to Start Page / Sidebar / CEF on animation frames).
    public let addressBarAnchor = AddressBarAnchorState()
    public var addressBarAnchorRect: CGRect {
        get { addressBarAnchor.rect }
        set { addressBarAnchor.updateIfNeeded(newValue) }
    }

    // Overlays & popovers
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

    // Fullscreen state (HTML5 content/video fullscreen vs Browser window fullscreen)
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

    /// Wired by NativeBrowserWindowHost to post `SafariumSeparateFullscreenAction` ("activate" / "exit")
    public var onSeparateFullscreenAction: ((String, UUID) -> Void)?

    public var isActiveTabInSeparateFullscreen: Bool {
        guard let activeId = activeTabId else { return false }
        return separateFullscreenTabIds.contains(activeId)
    }

    /// True when the active tab is in Separate-Space Fullscreen AND NOT yet in the post-exit
    /// reflow-settling phase (`revealViewport == true` keeps `WebContents` live underneath the opaque crisp snapshot).
    public var shouldHideViewportForSeparateFullscreen: Bool {
        guard let activeId = activeTabId else { return false }
        return separateFullscreenTabIds.contains(activeId)
            && !revealViewportSeparateFullscreenTabIds.contains(activeId)
    }

    public var hasAnyToolbarPopoverOpen: Bool {
        isDownloadsPopoverPresented
            || isSiteInfoPopoverPresented
            || isExtensionsPopoverPresented
            || isTabGroupsPopoverPresented
            || isCustomizeToolbarPresented
    }

    /// Toolbar stays visible in both windowed mode and Browser Window Fullscreen (matching native macOS Safari);
    /// hidden ONLY during HTML5 video/content fullscreen (`isTabFullscreen == true`).
    public var shouldShowFullscreenToolbar: Bool {
        !isTabFullscreen
    }

    // Live Chrome extension actions pushed by native Chromium's ToolbarActionsModel (empty on CEF builds)
    @Published public var nativeExtensions: [NativeChromeExtensionAction] = []

    public var pinnedNativeExtensions: [NativeChromeExtensionAction] {
        nativeExtensions.filter { $0.isEnabled && $0.isPinned }
    }

    /// Triggers a native Chrome extension's `chrome.action` popup or click handler.
    /// `anchorInWindow` is the clicked toolbar button rect in SwiftUI `"SafariWindowRoot"` top-left DIP coordinates.
    public func triggerNativeExtensionAction(id: String, anchorInWindow: CGRect) {
        appState.triggerNativeExtensionAction(id: id, anchorInWindow: anchorInWindow, in: self)
    }

    // Native modal dialogs wired from CEF
    @Published public var pendingJSDialog: BrowserJSDialogRequest?
    @Published public var pendingHTTPAuth: BrowserHTTPAuthRequest?

    // Transient UI toast & optional Liquid Glass Hold-Cmd+Q HUD
    @Published public var statusToastMessage: String?
    @Published public var isConfirmQuitHUDVisible: Bool = false
    @Published public var confirmQuitProgress: Double = 0.0

    // Lightweight 1-screen horizontal tab-switch slide transition state
    @Published public var tabSwitchDirection: Int = 0
    @Published public var outgoingTabSnapshot: NSImage? = nil
    @Published public var outgoingTabWasStartPage: Bool = false
    @Published public var tabSwitchID: UUID = UUID()

    public func clearTabSwitchTransition() {
        tabSwitchDirection = 0
        outgoingTabSnapshot = nil
        outgoingTabWasStartPage = false
    }

    public init(id: UUID = UUID(), isPrivate: Bool = false, appState: AppState) {
        self.id = id
        self.isPrivate = isPrivate
        self.appState = appState
    }

    public var visibleTabs: [TabItem] {
        tabs.filter { $0.groupId == selectedTabGroupId }
    }

    public var pinnedVisibleTabs: [TabItem] {
        visibleTabs.filter(\.isPinned)
    }

    public var unpinnedVisibleTabs: [TabItem] {
        visibleTabs.filter { !$0.isPinned }
    }

    public var activeTab: TabItem? {
        guard let activeTabId else { return visibleTabs.first ?? tabs.first }
        return tabs.first(where: { $0.id == activeTabId }) ?? visibleTabs.first ?? tabs.first
    }

    public func tabIndex(for id: UUID) -> Int? {
        tabs.firstIndex(where: { $0.id == id })
    }

    public func showToast(_ message: String) {
        statusToastMessage = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            if self?.statusToastMessage == message {
                self?.statusToastMessage = nil
            }
        }
    }
}

// MARK: - Global Shared AppState

/// Single source of truth for Safarium's persistent data, browser engine coordination,
/// and multi-window tab operations.
@MainActor
public final class AppState: ObservableObject, BrowserEngineDelegate {
    public static let bookmarksFilename = "bookmarks.json"
    public static let readingListFilename = "reading_list.json"
    public static let historyFilename = "history.json"
    public static let tabGroupsFilename = "tab_groups.json"
    public static let privacyStatsFilename = "privacy_stats.json"
    public static let closedTabsFilename = "closed_tabs.json"
    public static let recentSearchesFilename = "recent_searches.json"

    /// Test-only flag (`SAFARIUM_FORCE_ACTIVE_APPEARANCE=1`) so secondary-display visual audits
    /// can render active traffic lights & `.controlActiveState(.active)` without calling `NSApp.activate()`.
    public static let forceActiveAppearance: Bool = {
        let raw = ProcessInfo.processInfo.environment["SAFARIUM_FORCE_ACTIVE_APPEARANCE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return raw == "1" || raw == "true" || raw == "yes"
    }()

    public let engine: any BrowserEngineProtocol
    public let settingsStore: SettingsStore
    public let persistence: PersistenceManager

    // Persistent Collections
    @Published public var bookmarks: [BookmarkItem] = [] {
        didSet { persistence.save(bookmarks, to: Self.bookmarksFilename) }
    }
    @Published public var readingList: [ReadingListItem] = [] {
        didSet { persistence.save(readingList, to: Self.readingListFilename) }
    }
    @Published public var history: [HistoryEntry] = [] {
        didSet { persistence.save(history, to: Self.historyFilename) }
    }
    @Published public var tabGroups: [TabGroup] = [] {
        didSet { persistence.save(tabGroups, to: Self.tabGroupsFilename) }
    }
    @Published public var recentlyClosedTabs: [ClosedTabRecord] = [] {
        didSet { persistence.save(recentlyClosedTabs, to: Self.closedTabsFilename) }
    }
    @Published public var privacyStats: PrivacyStats = PrivacyStats() {
        didSet { persistence.save(privacyStats, to: Self.privacyStatsFilename) }
    }
    @Published public var recentSearches: [RecentSearchRecord] = [] {
        didSet { persistence.save(recentSearches, to: Self.recentSearchesFilename) }
    }

    // Runtime Collections
    @Published public var downloads: [DownloadItem] = []
    @Published public var faviconImages: [String: NSImage] = [:]
    @Published public var tabThumbnails: [UUID: NSImage] = [:]
    @Published public var nativeExtensions: [NativeChromeExtensionAction] = []
    @Published public var extensionIconImages: [String: NSImage] = [:]
    @Published public var engineCapabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    @Published public var windows: [BrowserWindowState] = []
    @Published public var activeWindowId: UUID?
    @Published public var selectedSettingsPane: SettingsPaneKind = .general

    public var activeWindow: BrowserWindowState? {
        if let activeWindowId, let found = windows.first(where: { $0.id == activeWindowId }) {
            return found
        }
        return windows.first
    }

    // Callbacks wired by SafariumApp / WindowCoordinator / SafariumNativeUIController
    public var onOpenNewWindow: ((_ isPrivate: Bool, _ initialURL: String?) -> BrowserWindowState)?
    public var onOpenSettingsWindow: ((_ pane: SettingsPaneKind) -> Void)?
    public var onWindowShouldClose: ((_ windowId: UUID) -> Void)?
    public var onTriggerNativeExtensionAction: ((_ windowId: UUID, _ extensionId: String, _ anchorInWindow: CGRect) -> Void)?
    public var onOpenChromeWebStore: ((_ windowId: UUID) -> Void)?
    public var onOpenExtensionsPage: ((_ windowId: UUID) -> Void)?
    public var onSetNativeExtensionEnabled: ((_ windowId: UUID, _ extensionId: String, _ enabled: Bool) -> Void)?
    public var onUninstallNativeExtension: ((_ windowId: UUID, _ extensionId: String) -> Void)?

    // MARK: - Native Chrome Extensions Bridge

    public func updateNativeExtensions(_ actions: [NativeChromeExtensionAction], for window: BrowserWindowState) {
        if window.nativeExtensions != actions {
            window.nativeExtensions = actions
        }
        if activeWindowId == window.id || activeWindow?.id == window.id || nativeExtensions.isEmpty {
            if nativeExtensions != actions {
                nativeExtensions = actions
            }
        }
        for action in actions {
            if let png = action.iconPNGData, !png.isEmpty, let img = NSImage(data: png) {
                extensionIconImages[action.id] = img
            }
        }
    }

    public func extensionIcon(for action: NativeChromeExtensionAction) -> NSImage? {
        if let cached = extensionIconImages[action.id] {
            return cached
        }
        if let png = action.iconPNGData, !png.isEmpty, let img = NSImage(data: png) {
            extensionIconImages[action.id] = img
            return img
        }
        return nil
    }

    /// Triggers a native Chrome extension action anchored at `anchorInWindow` (top-left DIPs in `"SafariWindowRoot"`).
    public func triggerNativeExtensionAction(id: String, anchorInWindow: CGRect, in window: BrowserWindowState? = nil) {
        guard let target = window ?? activeWindow else { return }
        onTriggerNativeExtensionAction?(target.id, id, anchorInWindow)
    }

    /// Opens Chrome Web Store in the active browser (uses native Chromium host hook when available,
    /// falling back to a new tab navigating to `https://chromewebstore.google.com`).
    public func openChromeWebStore(in window: BrowserWindowState? = nil) {
        let target = window ?? activeWindow
        if let target, let hook = onOpenChromeWebStore {
            hook(target.id)
        } else {
            _ = createTab(in: target, urlString: "https://chromewebstore.google.com", select: true)
        }
    }

    /// Opens `chrome://extensions` in native Chromium, or falls back to Settings -> Extensions on CEF.
    public func openExtensionsPage(in window: BrowserWindowState? = nil) {
        let target = window ?? activeWindow
        if let target, let hook = onOpenExtensionsPage {
            hook(target.id)
        } else {
            openSettings(pane: .extensions)
        }
    }

    public func setNativeExtensionEnabled(_ enabled: Bool, id: String, in window: BrowserWindowState? = nil) {
        guard let target = window ?? activeWindow else { return }
        onSetNativeExtensionEnabled?(target.id, id, enabled)
    }

    public func uninstallNativeExtension(id: String, in window: BrowserWindowState? = nil) {
        guard let target = window ?? activeWindow else { return }
        onUninstallNativeExtension?(target.id, id)
    }

    private var handleToLocation: [BrowserTabHandle: (windowId: UUID, tabId: UUID)] = [:]
    private var liveSuggestTasks: [UUID: Task<Void, Never>] = [:]
    private var thumbnailCaptureTasks: [UUID: Task<Void, Never>] = [:]
    private var cancellables: Set<AnyCancellable> = []

    public init(
        engine: any BrowserEngineProtocol,
        settingsStore: SettingsStore? = nil,
        persistence: PersistenceManager = .shared
    ) {
        self.engine = engine
        self.settingsStore = settingsStore ?? SettingsStore(persistence: persistence)
        self.persistence = persistence

        self.bookmarks = persistence.load([BookmarkItem].self, from: Self.bookmarksFilename)
            ?? PersistenceManager.defaultBookmarks()
        self.readingList = persistence.load([ReadingListItem].self, from: Self.readingListFilename)
            ?? PersistenceManager.defaultReadingList()
        self.history = persistence.load([HistoryEntry].self, from: Self.historyFilename) ?? []
        self.tabGroups = persistence.load([TabGroup].self, from: Self.tabGroupsFilename)
            ?? PersistenceManager.defaultTabGroups()
        self.recentlyClosedTabs = persistence.load([ClosedTabRecord].self, from: Self.closedTabsFilename) ?? []
        self.privacyStats = persistence.load(PrivacyStats.self, from: Self.privacyStatsFilename) ?? PrivacyStats()
        self.recentSearches = persistence.load([RecentSearchRecord].self, from: Self.recentSearchesFilename) ?? []

        self.engine.delegate = self
        self.engineCapabilities = engine.capabilities
        self.settingsStore.bind(engine: engine)

        pruneExpiredHistory()

        // Optional 1:1 Safari library sync on launch (Favorites + Bookmarks + Reading List)
        let importFlag = ProcessInfo.processInfo.environment["SAFARIUM_IMPORT_SAFARI_ON_LAUNCH"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if importFlag == "1" || importFlag == "true" || importFlag == "yes" {
            _ = syncFromSafariLibrary(replaceExisting: true)
        }

        self.settingsStore.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    // MARK: - Window Lifecycle

    public func registerWindow(isPrivate: Bool = false, initialURL: String? = nil) -> BrowserWindowState {
        let win = BrowserWindowState(isPrivate: isPrivate, appState: self)
        windows.append(win)
        activeWindowId = win.id

        let resolvedInitialURL: String
        if let initialURL {
            resolvedInitialURL = initialURL
        } else {
            switch settingsStore.settings.newWindowOpensWith {
            case .startPage: resolvedInitialURL = SafariumURL.startPage
            case .homepage: resolvedInitialURL = settingsStore.settings.homepageURL
            case .emptyPage: resolvedInitialURL = SafariumURL.blankPage
            }
        }
        _ = createTab(in: win, urlString: resolvedInitialURL, select: true)
        return win
    }

    public func unregisterWindow(_ windowState: BrowserWindowState) {
        for tab in windowState.tabs {
            if let handle = tab.engineHandle {
                handleToLocation.removeValue(forKey: handle)
                engine.destroyTab(handle)
            }
        }
        windows.removeAll { $0.id == windowState.id }
        if activeWindowId == windowState.id {
            activeWindowId = windows.last?.id
        }
    }

    #if SAFARIUM_NATIVE_FRAMEWORK
    /// Registers a Chromium-inserted tab handle so `BrowserEngineDelegate` callbacks
    /// (`didUpdateNavigationState`, `didUpdateFavicon`, `didHoverURL`, `didFocusTab`, `didUpdateFindResult`)
    /// route directly to the matching `TabItem` in `BrowserWindowState`.
    public func registerNativeEngineHandle(_ handle: BrowserTabHandle, windowId: UUID, tabId: UUID) {
        handleToLocation[handle] = (windowId, tabId)
    }

    public func unregisterNativeEngineHandle(_ handle: BrowserTabHandle) {
        handleToLocation.removeValue(forKey: handle)
    }
    #endif

    public var primaryWindow: BrowserWindowState? {
        activeWindow ?? windows.first
    }

    public func openCustomizeToolbar() {
        primaryWindow?.isCustomizeToolbarPresented = true
    }

    public func openSettings(pane: SettingsPaneKind = .general) {
        selectedSettingsPane = pane
        onOpenSettingsWindow?(pane)
    }

    public func setCurrentPageAsHomepage() {
        guard let url = primaryWindow?.activeTab?.urlString, !SafariumURL.isStartPage(url) else { return }
        settingsStore.settings.homepageURL = url
    }

    // MARK: - Tab Operations

    @discardableResult
    public func createTab(
        in window: BrowserWindowState? = nil,
        urlString: String? = nil,
        groupId: UUID? = nil,
        select: Bool = true,
        afterTabId: UUID? = nil
    ) -> TabItem? {
        guard let targetWindow = window ?? primaryWindow else { return nil }

        let targetURL: String
        if let urlString {
            targetURL = urlString
        } else {
            switch settingsStore.settings.newTabOpensWith {
            case .startPage: targetURL = SafariumURL.startPage
            case .homepage: targetURL = settingsStore.settings.homepageURL
            case .emptyPage: targetURL = SafariumURL.blankPage
            }
        }

        let resolvedGroupId = groupId ?? targetWindow.selectedTabGroupId
        var tab = TabItem(
            urlString: targetURL,
            title: SafariumURL.isStartPage(targetURL) ? "起始页" : SafariumURL.displayDomain(for: targetURL),
            isPrivate: targetWindow.isPrivate,
            groupId: resolvedGroupId
        )

        if !tab.isStartPage {
            let created = engine.createTab(initialURL: targetURL, isPrivate: targetWindow.isPrivate)
            tab.engineHandle = created.handle
            tab.isLoading = true
            tab.loadingProgress = 0.12
            handleToLocation[created.handle] = (targetWindow.id, tab.id)
        }

        if let afterTabId, let idx = targetWindow.tabs.firstIndex(where: { $0.id == afterTabId }) {
            targetWindow.tabs.insert(tab, at: idx + 1)
        } else {
            targetWindow.tabs.append(tab)
        }

        if select {
            selectTab(tab.id, in: targetWindow)
        }
        return tab
    }

    public func selectTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        guard let idx = targetWindow.tabs.firstIndex(where: { $0.id == tabId }) else { return }

        let wasOverviewVisible = targetWindow.isTabOverviewVisible
        let prevVisible = targetWindow.visibleTabs
        let oldVisibleIdx = targetWindow.activeTabId.flatMap { aid in
            prevVisible.firstIndex(where: { $0.id == aid })
        }
        let newVisibleIdx = prevVisible.firstIndex(where: { $0.id == tabId })

        // Hide previous engine tab
        if let prevId = targetWindow.activeTabId,
           prevId != tabId,
           let prevTab = targetWindow.tabs.first(where: { $0.id == prevId })
        {
            #if SAFARIUM_NATIVE_FRAMEWORK
            // Native Chromium 159: zero synchronous/async thumbnail readback on tab switch
            // (eliminates 100-200ms main-thread + GPU stall; thumbnails capture lazily on Tab Overview open).
            if let prevHandle = prevTab.engineHandle {
                engine.hideTab(prevHandle)
            }
            #else
            if !wasOverviewVisible, let oIdx = oldVisibleIdx, let nIdx = newVisibleIdx, oIdx != nIdx {
                let dir = nIdx > oIdx ? 1 : -1
                let cachedSnap: NSImage?
                if prevTab.isStartPage {
                    cachedSnap = nil
                } else {
                    cachedSnap = tabThumbnails[prevId] ?? captureSynchronousFallbackThumbnail(for: prevTab)
                }
                targetWindow.outgoingTabSnapshot = cachedSnap
                targetWindow.outgoingTabWasStartPage = prevTab.isStartPage
                targetWindow.tabSwitchDirection = dir
                targetWindow.tabSwitchID = UUID()
            } else {
                targetWindow.clearTabSwitchTransition()
            }

            if let prevHandle = prevTab.engineHandle {
                if !prevTab.isStartPage {
                    captureThumbnail(for: prevId, in: targetWindow)
                }
                engine.hideTab(prevHandle)
            }
            #endif
        }

        #if !SAFARIUM_NATIVE_FRAMEWORK
        targetWindow.tabs[idx].lastAccessedAt = Date()
        #endif
        if targetWindow.selectedTabGroupId != targetWindow.tabs[idx].groupId {
            targetWindow.selectedTabGroupId = targetWindow.tabs[idx].groupId
        }
        targetWindow.activeTabId = tabId
        if targetWindow.isTabOverviewVisible {
            targetWindow.isTabOverviewVisible = false
        }
        if targetWindow.isAddressBarFocused {
            targetWindow.isAddressBarFocused = false
        }
        if targetWindow.selectedSuggestionIndex != 0 {
            targetWindow.selectedSuggestionIndex = 0
        }
        cancelLiveSearchSuggestions(in: targetWindow)
        if targetWindow.hoverURL != nil {
            targetWindow.hoverURL = nil
        }

        let selected = targetWindow.tabs[idx]
        if selected.isStartPage && targetWindow.isFindBarVisible {
            targetWindow.isFindBarVisible = false
        }
        if let handle = selected.engineHandle, !selected.isStartPage {
            engine.showTab(handle)
        }
    }

    public func navigateActiveTab(to rawInput: String, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        guard let tabId = targetWindow.activeTabId else {
            let normalized = SafariumURL.normalizedURLOrSearch(rawInput, searchEngine: settingsStore.settings.searchEngine)
            _ = createTab(in: targetWindow, urlString: normalized, select: true)
            return
        }
        navigate(tabId: tabId, to: rawInput, in: targetWindow)
    }

    public func navigate(tabId: UUID, to rawInput: String, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        guard let idx = targetWindow.tabs.firstIndex(where: { $0.id == tabId }) else { return }

        let trimmedInput = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !targetWindow.isPrivate, SafariumURL.isSearchQuery(trimmedInput) {
            recordRecentSearch(trimmedInput)
        }

        let normalized = SafariumURL.normalizedURLOrSearch(rawInput, searchEngine: settingsStore.settings.searchEngine)
        let wasStartPage = targetWindow.tabs[idx].isStartPage

        if SafariumURL.isStartPage(normalized) {
            if let handle = targetWindow.tabs[idx].engineHandle {
                engine.hideTab(handle)
            }
            targetWindow.tabs[idx].urlString = SafariumURL.startPage
            targetWindow.tabs[idx].title = "起始页"
            targetWindow.tabs[idx].isLoading = false
            targetWindow.tabs[idx].loadingProgress = 0
            targetWindow.tabs[idx].isHTTPS = false
            targetWindow.tabs[idx].certificate = nil
            targetWindow.isAddressBarFocused = false
            return
        }

        if wasStartPage {
            targetWindow.tabs[idx].hasStartPageBackEntry = true
        }
        targetWindow.tabs[idx].urlString = normalized
        targetWindow.tabs[idx].isLoading = true
        targetWindow.tabs[idx].loadingProgress = 0.1
        targetWindow.isAddressBarFocused = false
        targetWindow.selectedSuggestionIndex = 0
        cancelLiveSearchSuggestions(in: targetWindow)

        if let handle = targetWindow.tabs[idx].engineHandle {
            engine.showTab(handle)
            engine.navigate(handle, to: normalized)
        } else {
            let created = engine.createTab(initialURL: normalized, isPrivate: targetWindow.isPrivate)
            targetWindow.tabs[idx].engineHandle = created.handle
            handleToLocation[created.handle] = (targetWindow.id, tabId)
            engine.showTab(created.handle)
        }
    }

    public func closeTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        guard let idx = targetWindow.tabs.firstIndex(where: { $0.id == tabId }) else { return }

        let closingTab = targetWindow.tabs[idx]

        // Record in recently closed if not private & not start page
        if !closingTab.isPrivate, !closingTab.isStartPage {
            let record = ClosedTabRecord(
                urlString: closingTab.urlString,
                title: closingTab.displayTitle,
                faviconURL: closingTab.faviconURL,
                closedAt: Date(),
                groupId: closingTab.groupId
            )
            recentlyClosedTabs.insert(record, at: 0)
            if recentlyClosedTabs.count > 30 {
                recentlyClosedTabs = Array(recentlyClosedTabs.prefix(30))
            }
        }

        if let handle = closingTab.engineHandle {
            handleToLocation.removeValue(forKey: handle)
            engine.destroyTab(handle)
        }
        thumbnailCaptureTasks[tabId]?.cancel()
        thumbnailCaptureTasks.removeValue(forKey: tabId)
        tabThumbnails.removeValue(forKey: tabId)

        let sameGroupBefore = targetWindow.visibleTabs
        let groupPos = sameGroupBefore.firstIndex(where: { $0.id == tabId }) ?? 0

        targetWindow.tabs.remove(at: idx)

        let remainingInGroup = targetWindow.visibleTabs
        if remainingInGroup.isEmpty {
            if targetWindow.tabs.isEmpty {
                // Keep window alive with a fresh Start Page tab unless multiple windows exist
                if windows.count > 1 {
                    onWindowShouldClose?(targetWindow.id)
                } else {
                    _ = createTab(in: targetWindow, urlString: SafariumURL.startPage, select: true)
                }
            } else {
                // Fall back to another group or ungrouped tabs
                targetWindow.selectedTabGroupId = targetWindow.tabs.last?.groupId
                if let fallback = targetWindow.visibleTabs.last {
                    selectTab(fallback.id, in: targetWindow)
                }
            }
        } else if targetWindow.activeTabId == tabId {
            let nextIndex = min(groupPos, remainingInGroup.count - 1)
            selectTab(remainingInGroup[nextIndex].id, in: targetWindow)
        }
    }

    public func closeOtherTabs(except tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        let toClose = targetWindow.visibleTabs.filter { $0.id != tabId && !$0.isPinned }.map(\.id)
        for id in toClose {
            closeTab(id, in: targetWindow)
        }
    }

    public func duplicateTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.tabs.first(where: { $0.id == tabId })
        else { return }
        _ = createTab(in: targetWindow, urlString: tab.urlString, groupId: tab.groupId, select: true, afterTabId: tabId)
    }

    public func togglePinTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let idx = targetWindow.tabs.firstIndex(where: { $0.id == tabId })
        else { return }
        targetWindow.tabs[idx].isPinned.toggle()
        // Keep pinned tabs grouped at the front of the tab array
        let tab = targetWindow.tabs.remove(at: idx)
        if tab.isPinned {
            let insertAt = targetWindow.tabs.lastIndex(where: \.isPinned).map { $0 + 1 } ?? 0
            targetWindow.tabs.insert(tab, at: insertAt)
        } else {
            let insertAt = targetWindow.tabs.lastIndex(where: \.isPinned).map { $0 + 1 } ?? 0
            targetWindow.tabs.insert(tab, at: insertAt)
        }
    }

    public func toggleMuteTab(_ tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let idx = targetWindow.tabs.firstIndex(where: { $0.id == tabId })
        else { return }
        let newMuted = !targetWindow.tabs[idx].isMuted
        targetWindow.tabs[idx].isMuted = newMuted
        if let handle = targetWindow.tabs[idx].engineHandle {
            engine.setMuted(newMuted, for: handle)
        }
    }

    public func moveTab(_ tabId: UUID, toGroup groupId: UUID?, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let idx = targetWindow.tabs.firstIndex(where: { $0.id == tabId })
        else { return }
        targetWindow.tabs[idx].groupId = groupId
        if targetWindow.activeTabId == tabId {
            targetWindow.selectedTabGroupId = groupId
        }
    }

    public func reorderTab(_ sourceId: UUID, before targetId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              sourceId != targetId,
              let fromIdx = targetWindow.tabs.firstIndex(where: { $0.id == sourceId }),
              let toIdx = targetWindow.tabs.firstIndex(where: { $0.id == targetId })
        else { return }
        let moving = targetWindow.tabs.remove(at: fromIdx)
        let adjustedTarget = fromIdx < toIdx ? toIdx - 1 : toIdx
        targetWindow.tabs.insert(moving, at: max(0, min(targetWindow.tabs.count, adjustedTarget)))
    }

    public func reopenLastClosedTab(in window: BrowserWindowState? = nil) {
        guard let first = recentlyClosedTabs.first else { return }
        reopenClosedTab(first, in: window)
    }

    public func reopenClosedTab(_ record: ClosedTabRecord, in window: BrowserWindowState? = nil) {
        recentlyClosedTabs.removeAll { $0.id == record.id }
        _ = createTab(in: window, urlString: record.urlString, groupId: record.groupId, select: true)
    }

    public func cycleTab(delta: Int, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        let list = targetWindow.visibleTabs
        guard list.count > 1,
              let activeId = targetWindow.activeTabId,
              let currentIdx = list.firstIndex(where: { $0.id == activeId })
        else { return }
        let nextIdx = (currentIdx + delta + list.count) % list.count
        selectTab(list[nextIdx].id, in: targetWindow)
    }

    public func selectTabByNumber(_ number: Int, in window: BrowserWindowState? = nil) {
        guard settingsStore.settings.enableCmdNumberTabSwitching,
              let targetWindow = window ?? primaryWindow
        else { return }
        let list = targetWindow.visibleTabs
        guard !list.isEmpty else { return }
        if number == 9 {
            if let last = list.last { selectTab(last.id, in: targetWindow) }
        } else if number >= 1, number <= list.count {
            selectTab(list[number - 1].id, in: targetWindow)
        }
    }

    // MARK: - Navigation & Page Actions

    public func goBack(in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.activeTab
        else { return }

        if let handle = tab.engineHandle, tab.canGoBack {
            engine.goBack(handle)
        } else if !tab.isStartPage, tab.hasStartPageBackEntry {
            navigate(tabId: tab.id, to: SafariumURL.startPage, in: targetWindow)
        }
    }

    public func goForward(in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.activeTab,
              let handle = tab.engineHandle
        else { return }

        if tab.isStartPage {
            // Re-show the underlying engine tab
            if let state = engine.currentState(for: handle), !state.urlString.isEmpty {
                if let idx = targetWindow.tabIndex(for: tab.id) {
                    targetWindow.tabs[idx].urlString = state.urlString
                    targetWindow.tabs[idx].title = state.title
                    targetWindow.tabs[idx].isHTTPS = state.isHTTPS
                }
                engine.showTab(handle)
            }
        } else if tab.canGoForward {
            engine.goForward(handle)
        }
    }

    public func reloadOrStop(in window: BrowserWindowState? = nil, ignoreCache: Bool = false) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.activeTab,
              let handle = tab.engineHandle,
              !tab.isStartPage
        else { return }

        if tab.isLoading {
            engine.stopLoading(handle)
        } else {
            engine.reload(handle, ignoreCache: ignoreCache)
        }
    }

    public func zoomIn(in window: BrowserWindowState? = nil) {
        guard let tab = (window ?? primaryWindow)?.activeTab, let handle = tab.engineHandle else { return }
        engine.zoomIn(handle)
    }

    public func zoomOut(in window: BrowserWindowState? = nil) {
        guard let tab = (window ?? primaryWindow)?.activeTab, let handle = tab.engineHandle else { return }
        engine.zoomOut(handle)
    }

    public func resetZoom(in window: BrowserWindowState? = nil) {
        guard let tab = (window ?? primaryWindow)?.activeTab, let handle = tab.engineHandle else { return }
        engine.resetZoom(handle)
    }

    public func openDevTools(in window: BrowserWindowState? = nil) {
        guard let tab = (window ?? primaryWindow)?.activeTab, let handle = tab.engineHandle, !tab.isStartPage else { return }
        engine.openDevTools(for: handle)
    }

    public func printActivePage(in window: BrowserWindowState? = nil) {
        guard let tab = (window ?? primaryWindow)?.activeTab, let handle = tab.engineHandle, !tab.isStartPage else { return }
        engine.printPage(handle)
    }

    public func viewSource(in window: BrowserWindowState? = nil) {
        guard let tab = (window ?? primaryWindow)?.activeTab, let handle = tab.engineHandle, !tab.isStartPage else { return }
        engine.viewSource(handle)
    }

    public func navigationHistoryEntriesForActiveTab(in window: BrowserWindowState? = nil) -> [BrowserHistoryEntry] {
        guard let tab = (window ?? primaryWindow)?.activeTab, let handle = tab.engineHandle else { return [] }
        return engine.navigationHistoryEntries(for: handle)
    }

    // MARK: - Find-in-Page

    public func performFind(query: String, forward: Bool = true, findNext: Bool = false, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.activeTab,
              let handle = tab.engineHandle,
              !tab.isStartPage
        else { return }

        targetWindow.findQuery = query
        if query.isEmpty {
            engine.stopFinding(handle, clearSelection: true)
            targetWindow.findResult = nil
        } else {
            engine.find(handle, text: query, forward: forward, matchCase: targetWindow.findMatchCase, findNext: findNext)
        }
    }

    public func closeFindBar(in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        targetWindow.isFindBarVisible = false
        targetWindow.findResult = nil
        if let handle = targetWindow.activeTab?.engineHandle {
            engine.stopFinding(handle, clearSelection: true)
        }
    }

    // MARK: - Tab Groups

    @discardableResult
    public func createTabGroup(name: String, iconName: String = "square.on.square") -> TabGroup {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = TabGroup(name: trimmed.isEmpty ? "新建标签页组" : trimmed, iconName: iconName)
        tabGroups.append(group)
        return group
    }

    public func renameTabGroup(id: UUID, to newName: String) {
        guard let idx = tabGroups.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            tabGroups[idx].name = trimmed
        }
    }

    public func deleteTabGroup(id: UUID) {
        tabGroups.removeAll { $0.id == id }
        for win in windows {
            for idx in win.tabs.indices where win.tabs[idx].groupId == id {
                win.tabs[idx].groupId = nil
            }
            if win.selectedTabGroupId == id {
                win.selectedTabGroupId = nil
                if let first = win.visibleTabs.first {
                    selectTab(first.id, in: win)
                }
            }
        }
    }

    public func selectTabGroup(_ groupId: UUID?, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow else { return }
        targetWindow.selectedTabGroupId = groupId
        if let first = targetWindow.visibleTabs.first {
            selectTab(first.id, in: targetWindow)
        } else {
            _ = createTab(in: targetWindow, urlString: SafariumURL.startPage, groupId: groupId, select: true)
        }
    }

    public func tabsCount(inGroup groupId: UUID?, window: BrowserWindowState? = nil) -> Int {
        guard let targetWindow = window ?? primaryWindow else { return 0 }
        return targetWindow.tabs.filter { $0.groupId == groupId }.count
    }

    // MARK: - Bookmarks & Favorites

    public var favoriteBookmarks: [BookmarkItem] {
        var collected: [BookmarkItem] = []
        func walk(_ items: [BookmarkItem], insideFavoritesFolder: Bool) {
            for item in items {
                if item.isFolder {
                    walk(item.children, insideFavoritesFolder: insideFavoritesFolder || item.title == "个人收藏")
                } else if item.isFavorite || insideFavoritesFolder {
                    collected.append(item)
                }
            }
        }
        walk(bookmarks, insideFavoritesFolder: false)
        return collected
    }

    public func addFavorite(title: String, urlString: String, iconColorHex: String? = nil) {
        let normalized = SafariumURL.normalizedURLOrSearch(urlString, searchEngine: settingsStore.settings.searchEngine)
        let item = BookmarkItem.favorite(title: title, urlString: normalized, iconColorHex: iconColorHex)
        if let favIdx = bookmarks.firstIndex(where: { $0.isFolder && $0.title == "个人收藏" }) {
            bookmarks[favIdx].children.append(item)
        } else {
            bookmarks.insert(BookmarkItem.folder(title: "个人收藏", children: [item]), at: 0)
        }
    }

    public func addBookmark(title: String, urlString: String, toFolderId folderId: UUID? = nil, isFavorite: Bool = false) {
        let normalized = SafariumURL.normalizedURLOrSearch(urlString, searchEngine: settingsStore.settings.searchEngine)
        let item = BookmarkItem(title: title, urlString: normalized, isFavorite: isFavorite)
        if let folderId {
            if insertBookmark(item, intoFolderId: folderId, list: &bookmarks) {
                return
            }
        }
        if isFavorite {
            addFavorite(title: title, urlString: normalized)
        } else {
            bookmarks.append(item)
        }
    }

    public func addBookmarkFolder(title: String, parentFolderId: UUID? = nil) {
        let folder = BookmarkItem.folder(title: title)
        if let parentFolderId, insertBookmark(folder, intoFolderId: parentFolderId, list: &bookmarks) {
            return
        }
        bookmarks.append(folder)
    }

    public func updateBookmark(id: UUID, title: String, urlString: String) {
        _ = mutateBookmark(id: id, list: &bookmarks) { item in
            item.title = title
            if !item.isFolder {
                item.urlString = urlString
            }
        }
    }

    public func deleteBookmark(id: UUID) {
        removeBookmark(id: id, list: &bookmarks)
    }

    public func bookmarkCurrentPage(in window: BrowserWindowState? = nil, isFavorite: Bool = true) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.activeTab,
              !tab.isStartPage
        else { return }
        addBookmark(title: tab.displayTitle, urlString: tab.urlString, isFavorite: isFavorite)
        targetWindow.showToast("已添加到\(isFavorite ? "个人收藏" : "书签")")
    }

    @discardableResult
    public func syncFromSafariLibrary(
        at url: URL = BookmarkImporter.defaultSafariBookmarksURL,
        replaceExisting: Bool = false
    ) -> SafariLibraryImportResult {
        let result = BookmarkImporter.importFullSafariLibrary(at: url)
        guard case let .success(payload) = result else {
            return result
        }

        if replaceExisting {
            bookmarks = payload.bookmarks
            readingList = payload.readingList
            tabGroups = []
        } else {
            // Merge Safari Favorites into "个人收藏" without duplicates
            if !payload.favorites.isEmpty {
                if let favIdx = bookmarks.firstIndex(where: { $0.isFolder && $0.title == "个人收藏" }) {
                    let existingURLs = Set(bookmarks[favIdx].children.map(\.urlString))
                    let newFavs = payload.favorites.filter { !existingURLs.contains($0.urlString) }
                    bookmarks[favIdx].children.append(contentsOf: newFavs)
                } else {
                    bookmarks.insert(BookmarkItem.folder(title: "个人收藏", children: payload.favorites), at: 0)
                }
            }
            // Append non-Favorites folders under "从 Safari 导入"
            let extraNodes = payload.bookmarks.filter { !($0.isFolder && $0.title == "个人收藏") }
            if !extraNodes.isEmpty {
                bookmarks.append(BookmarkItem.folder(title: "从 Safari 导入", children: extraNodes))
            }
            // Merge Reading List without duplicates
            if !payload.readingList.isEmpty {
                let existingRL = Set(readingList.map(\.urlString))
                let newRL = payload.readingList.filter { !existingRL.contains($0.urlString) }
                readingList.insert(contentsOf: newRL, at: 0)
            }
        }
        return result
    }

    @discardableResult
    public func importSafariBookmarks() -> BookmarkImportResult {
        switch syncFromSafariLibrary(replaceExisting: false) {
        case let .success(payload):
            let folder = BookmarkItem.folder(title: "从 Safari 导入", children: payload.bookmarks)
            return .success(importedCount: payload.totalImportedCount, folder: folder)
        case let .empty(msg):
            return .empty(message: msg)
        case let .failure(msg):
            return .failure(message: msg)
        }
    }

    @discardableResult
    public func importChromeBookmarks() -> BookmarkImportResult {
        let result = BookmarkImporter.importFromChrome()
        if case let .success(_, folder) = result {
            bookmarks.append(folder)
        }
        return result
    }

    private func insertBookmark(_ item: BookmarkItem, intoFolderId folderId: UUID, list: inout [BookmarkItem]) -> Bool {
        for idx in list.indices {
            if list[idx].id == folderId && list[idx].isFolder {
                list[idx].children.append(item)
                return true
            }
            if list[idx].isFolder, insertBookmark(item, intoFolderId: folderId, list: &list[idx].children) {
                return true
            }
        }
        return false
    }

    private func mutateBookmark(id: UUID, list: inout [BookmarkItem], transform: (inout BookmarkItem) -> Void) -> Bool {
        for idx in list.indices {
            if list[idx].id == id {
                transform(&list[idx])
                return true
            }
            if list[idx].isFolder, mutateBookmark(id: id, list: &list[idx].children, transform: transform) {
                return true
            }
        }
        return false
    }

    private func removeBookmark(id: UUID, list: inout [BookmarkItem]) {
        list.removeAll { $0.id == id }
        for idx in list.indices where list[idx].isFolder {
            removeBookmark(id: id, list: &list[idx].children)
        }
    }

    // MARK: - Reading List

    public func addToReadingList(title: String, urlString: String, summary: String = "") {
        guard !SafariumURL.isStartPage(urlString) else { return }
        if readingList.contains(where: { $0.urlString == urlString }) { return }
        let item = ReadingListItem(title: title, urlString: urlString, summary: summary)
        readingList.insert(item, at: 0)
    }

    public func addCurrentPageToReadingList(in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.activeTab,
              !tab.isStartPage
        else { return }
        addToReadingList(title: tab.displayTitle, urlString: tab.urlString)
        targetWindow.showToast("已添加到阅读列表")
    }

    public func toggleReadingListRead(id: UUID) {
        guard let idx = readingList.firstIndex(where: { $0.id == id }) else { return }
        readingList[idx].isRead.toggle()
    }

    public func removeReadingListItem(id: UUID) {
        readingList.removeAll { $0.id == id }
    }

    // MARK: - History & Frequently Visited

    public func recordHistoryVisit(urlString: String, title: String, faviconURL: String? = nil) {
        guard !SafariumURL.isStartPage(urlString), urlString != SafariumURL.blankPage else { return }
        let domain = SafariumURL.displayDomain(for: urlString)
        if let idx = history.firstIndex(where: { $0.urlString == urlString }) {
            var entry = history.remove(at: idx)
            entry.title = title.isEmpty ? entry.title : title
            entry.visitedAt = Date()
            entry.visitCount += 1
            if let faviconURL { entry.faviconURL = faviconURL }
            history.insert(entry, at: 0)
        } else {
            let entry = HistoryEntry(
                title: title.isEmpty ? domain : title,
                urlString: urlString,
                domain: domain,
                faviconURL: faviconURL,
                visitedAt: Date(),
                visitCount: 1
            )
            history.insert(entry, at: 0)
            if history.count > 2000 {
                history = Array(history.prefix(2000))
            }
        }
    }

    public var frequentlyVisitedSites: [HistoryEntry] {
        let sorted = history.sorted { lhs, rhs in
            if lhs.visitCount != rhs.visitCount { return lhs.visitCount > rhs.visitCount }
            return lhs.visitedAt > rhs.visitedAt
        }
        return Array(sorted.prefix(8))
    }

    public func deleteHistoryEntry(id: UUID) {
        history.removeAll { $0.id == id }
    }

    public func clearHistory() {
        history.removeAll()
    }

    public func pruneExpiredHistory() {
        guard let maxAge = settingsStore.settings.historyClearInterval.timeInterval else { return }
        let cutoff = Date().addingTimeInterval(-maxAge)
        history.removeAll { $0.visitedAt < cutoff }
    }

    public func clearBrowsingData(cache: Bool = true, cookies: Bool = true, clearHistoryToo: Bool = false, completion: (@MainActor @Sendable () -> Void)? = nil) {
        if clearHistoryToo {
            history.removeAll()
        }
        engine.clearBrowsingData(cache: cache, cookies: cookies, completion: completion)
    }

    // MARK: - Downloads

    public var activeDownloadsProgress: Double? {
        let active = downloads.filter { $0.state == .inProgress }
        guard !active.isEmpty else { return nil }
        let avg = active.map(\.progress).reduce(0, +) / Double(active.count)
        return avg
    }

    public func cancelDownload(id: Int) {
        engine.cancelDownload(id: id)
        if let idx = downloads.firstIndex(where: { $0.id == id }) {
            downloads[idx].state = .canceled
        }
    }

    public func clearCompletedDownloads() {
        downloads.removeAll { $0.state != .inProgress }
    }

    public func revealDownloadInFinder(_ item: DownloadItem) {
        let url = URL(fileURLWithPath: item.fullPath)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func openDownload(_ item: DownloadItem) {
        let url = URL(fileURLWithPath: item.fullPath)
        NSWorkspace.shared.open(url)
    }

    // MARK: - Address Bar Autocomplete & Live Search Suggestions

    public func recordRecentSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0.query.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentSearches.insert(RecentSearchRecord(query: trimmed, timestamp: Date()), at: 0)
        if recentSearches.count > 50 {
            recentSearches.removeLast(recentSearches.count - 50)
        }
    }

    public func dismissAddressBarFocus(in window: BrowserWindowState? = nil) {
        let target = window ?? primaryWindow
        guard let target else { return }
        if target.isAddressBarFocused {
            target.isAddressBarFocused = false
        }
        target.selectedSuggestionIndex = 0
        cancelLiveSearchSuggestions(in: target)
    }

    public func cancelLiveSearchSuggestions(in window: BrowserWindowState) {
        liveSuggestTasks[window.id]?.cancel()
        liveSuggestTasks.removeValue(forKey: window.id)
        if !window.liveSearchSuggestions.isEmpty {
            window.liveSearchSuggestions = []
        }
    }

    public func fetchLiveSearchSuggestions(for query: String, in window: BrowserWindowState) {
        liveSuggestTasks[window.id]?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              settingsStore.settings.enableSmartSearchField,
              settingsStore.settings.includeSearchEngineSuggestions,
              SafariumURL.isSearchQuery(trimmed)
        else {
            window.liveSearchSuggestions = []
            return
        }

        let engineKind = settingsStore.settings.searchEngine
        guard let endpoint = engineKind.suggestEndpointURL(for: trimmed) else {
            window.liveSearchSuggestions = []
            return
        }

        let windowId = window.id
        liveSuggestTasks[windowId] = Task { [weak self, weak window] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }

            let fetchedData: Data? = await withCheckedContinuation { continuation in
                Task { @MainActor [weak self] in
                    guard let self else {
                        continuation.resume(returning: nil)
                        return
                    }
                    self.engine.fetchURL(endpoint.absoluteString) { data in
                        continuation.resume(returning: data)
                    }
                }
            }
            guard !Task.isCancelled else { return }

            var payload = fetchedData
            if payload == nil || payload?.isEmpty == true {
                var request = URLRequest(url: endpoint)
                request.timeoutInterval = 2.5
                request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                payload = try? await URLSession.shared.data(for: request).0
            }
            guard !Task.isCancelled, let payload, !payload.isEmpty else { return }

            let parsed = Self.parseSearchSuggestions(data: payload, engineKind: engineKind)
            await MainActor.run {
                guard let self, let window else { return }
                let current = window.addressBarDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard window.isAddressBarFocused, current == trimmed else { return }
                window.liveSearchSuggestions = parsed
                let total = self.groupedSuggestions(for: current, in: window).reduce(0) { $0 + $1.items.count }
                if window.selectedSuggestionIndex >= total {
                    window.selectedSuggestionIndex = 0
                }
            }
        }
    }

    private nonisolated static func decodeJSONObject(_ data: Data) -> Any? {
        if let obj = try? JSONSerialization.jsonObject(with: data) {
            return obj
        }
        // Fallback for legacy GB18030-encoded endpoints
        let gb18030 = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        if let text = String(data: data, encoding: gb18030),
           let utf8Data = text.data(using: .utf8)
        {
            return try? JSONSerialization.jsonObject(with: utf8Data)
        }
        return nil
    }

    private nonisolated static func parseSearchSuggestions(
        data: Data,
        engineKind: SearchEngineKind
    ) -> [AddressBarSuggestion] {
        guard let obj = decodeJSONObject(data) else { return [] }
        let section = engineKind.suggestionsSectionTitle
        var out: [AddressBarSuggestion] = []
        var seen: Set<String> = []

        // 1. OpenSearch JSON array format: [query, [terms...], [descriptions...]] (Google / Bing / DuckDuckGo)
        if let json = obj as? [Any],
           json.count >= 2,
           let terms = json[1] as? [String]
        {
            let descriptions = (json.count >= 3 ? json[2] as? [String] : nil) ?? []
            for (idx, rawTerm) in terms.enumerated() {
                let term = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !term.isEmpty else { continue }
                let key = term.lowercased()
                guard seen.insert(key).inserted else { continue }
                let desc = idx < descriptions.count ? descriptions[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                out.append(AddressBarSuggestion(
                    kind: .search,
                    title: term,
                    subtitle: desc,
                    urlString: engineKind.searchURL(for: term),
                    systemImage: "magnifyingglass",
                    sectionTitle: section
                ))
                if out.count >= 10 { break }
            }
            return out
        }

        // 2. Baidu UTF-8 sugrec JSON format: {"q":"...", "g":[{"q":"12306官网", ...}, ...]}
        if let dict = obj as? [String: Any],
           let group = dict["g"] as? [[String: Any]]
        {
            for item in group {
                guard let rawTerm = item["q"] as? String else { continue }
                let term = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !term.isEmpty else { continue }
                let key = term.lowercased()
                guard seen.insert(key).inserted else { continue }
                out.append(AddressBarSuggestion(
                    kind: .search,
                    title: term,
                    subtitle: "",
                    urlString: engineKind.searchURL(for: term),
                    systemImage: "magnifyingglass",
                    sectionTitle: section
                ))
                if out.count >= 10 { break }
            }
            return out
        }

        return []
    }

    /// Native macOS 26 Safari grouped autocomplete sections (`最佳匹配` / `谷歌建议` + `书签和历史记录`).
    public func groupedSuggestions(for query: String, in window: BrowserWindowState) -> [AddressBarSuggestionSection] {
        guard settingsStore.settings.enableSmartSearchField else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()
        let engineKind = settingsStore.settings.searchEngine
        let searchSectionTitle = engineKind.suggestionsSectionTitle
        let isSearch = SafariumURL.isSearchQuery(trimmed)
        let now = window.suggestionReferenceDate

        var sections: [AddressBarSuggestionSection] = []

        if !isSearch {
            // Explicit URL / domain / localhost: NEVER hijack to search engine at index 0!
            let directURL = SafariumURL.normalizedURLOrSearch(trimmed, searchEngine: engineKind)
            let topHit = AddressBarSuggestion(
                kind: .topHit,
                title: trimmed,
                subtitle: "前往网站",
                urlString: directURL,
                systemImage: "globe",
                sectionTitle: "最佳匹配"
            )
            sections.append(AddressBarSuggestionSection(title: "最佳匹配", items: [topHit]))
        } else if settingsStore.settings.includeSearchEngineSuggestions {
            // Search engine suggestions section (recent searches + typed query + live API suggestions)
            var searchItems: [AddressBarSuggestion] = []
            var seenQueries: Set<String> = []

            // Recent matching searches (clock icon + relative age like "34 秒钟前")
            for rec in recentSearches where rec.query.lowercased().hasPrefix(lower) || rec.query.lowercased().contains(lower) {
                let key = rec.query.lowercased()
                guard seenQueries.insert(key).inserted else { continue }
                searchItems.append(AddressBarSuggestion(
                    kind: .recentSearch,
                    title: rec.query,
                    subtitle: rec.relativeTimestampText(now: now),
                    urlString: engineKind.searchURL(for: rec.query),
                    systemImage: "clock",
                    sectionTitle: searchSectionTitle
                ))
                if searchItems.count >= 3 { break }
            }

            // Ensure the exact typed query is selectable first if not already in recent searches
            if !seenQueries.contains(lower) {
                seenQueries.insert(lower)
                searchItems.insert(AddressBarSuggestion(
                    kind: .search,
                    title: trimmed,
                    subtitle: "",
                    urlString: engineKind.searchURL(for: trimmed),
                    systemImage: "magnifyingglass",
                    sectionTitle: searchSectionTitle
                ), at: 0)
            }

            // Append live network search suggestions
            for live in window.liveSearchSuggestions {
                let key = live.title.lowercased()
                guard seenQueries.insert(key).inserted else { continue }
                searchItems.append(live)
                if searchItems.count >= 10 { break }
            }

            if !searchItems.isEmpty {
                sections.append(AddressBarSuggestionSection(title: searchSectionTitle, items: searchItems))
            }
        }

        // 2. Bookmarks & History section
        var bhItems: [AddressBarSuggestion] = []
        var seenURLs: Set<String> = []

        var flatBookmarks: [BookmarkItem] = []
        func flatten(_ list: [BookmarkItem]) {
            for item in list {
                if item.isFolder { flatten(item.children) } else { flatBookmarks.append(item) }
            }
        }
        flatten(bookmarks)

        for bm in flatBookmarks where bm.title.lowercased().contains(lower) || bm.urlString.lowercased().contains(lower) {
            guard seenURLs.insert(bm.urlString).inserted else { continue }
            bhItems.append(AddressBarSuggestion(
                kind: .bookmark,
                title: bm.title,
                subtitle: bm.displayDomain,
                urlString: bm.urlString,
                systemImage: bm.isFavorite ? "star.fill" : "book",
                sectionTitle: "书签和历史记录"
            ))
            if bhItems.count >= 3 { break }
        }

        for entry in history where entry.title.lowercased().contains(lower) || entry.urlString.lowercased().contains(lower) {
            guard seenURLs.insert(entry.urlString).inserted else { continue }
            bhItems.append(AddressBarSuggestion(
                kind: .history,
                title: entry.title,
                subtitle: entry.domain,
                urlString: entry.urlString,
                systemImage: "clock",
                sectionTitle: "书签和历史记录"
            ))
            if bhItems.count >= 5 { break }
        }

        if !bhItems.isEmpty {
            sections.append(AddressBarSuggestionSection(title: "书签和历史记录", items: bhItems))
        }

        return sections
    }

    public func suggestions(for query: String) -> [AddressBarSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()
        var results: [AddressBarSuggestion] = []

        // Search bookmarks
        var flatBookmarks: [BookmarkItem] = []
        func flatten(_ list: [BookmarkItem]) {
            for item in list {
                if item.isFolder { flatten(item.children) } else { flatBookmarks.append(item) }
            }
        }
        flatten(bookmarks)

        for bm in flatBookmarks where bm.title.lowercased().contains(lower) || bm.urlString.lowercased().contains(lower) {
            results.append(AddressBarSuggestion(
                kind: .bookmark,
                title: bm.title,
                subtitle: bm.displayDomain,
                urlString: bm.urlString,
                systemImage: bm.isFavorite ? "star.fill" : "book"
            ))
            if results.count >= 4 { break }
        }

        // Search history
        for entry in history where entry.title.lowercased().contains(lower) || entry.urlString.lowercased().contains(lower) {
            if results.contains(where: { $0.urlString == entry.urlString }) { continue }
            results.append(AddressBarSuggestion(
                kind: .history,
                title: entry.title,
                subtitle: entry.domain,
                urlString: entry.urlString,
                systemImage: "clock"
            ))
            if results.count >= 7 { break }
        }

        // Direct search suggestion
        let engineKind = settingsStore.settings.searchEngine
        results.append(AddressBarSuggestion(
            kind: .search,
            title: "使用 \(engineKind.displayName) 搜索 “\(trimmed)”",
            subtitle: engineKind.displayName,
            urlString: engineKind.searchURL(for: trimmed),
            systemImage: "magnifyingglass"
        ))

        return results
    }

    public func favicon(for urlString: String) -> NSImage? {
        let host = SafariumURL.displayDomain(for: urlString)
        return faviconImages[host] ?? faviconImages[urlString]
    }

    // MARK: - Tab Overview Thumbnails

    public func thumbnail(for tabId: UUID) -> NSImage? {
        tabThumbnails[tabId]
    }

    public func setThumbnail(_ image: NSImage?, for tabId: UUID) {
        if let image {
            tabThumbnails[tabId] = image
        } else {
            tabThumbnails.removeValue(forKey: tabId)
        }
    }

    public func captureActiveTabThumbnail(in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let activeId = targetWindow.activeTabId
        else { return }
        captureThumbnail(for: activeId, in: targetWindow)
    }

    public func captureThumbnail(for tabId: UUID, in window: BrowserWindowState? = nil) {
        guard let targetWindow = window ?? primaryWindow,
              let tab = targetWindow.tabs.first(where: { $0.id == tabId }),
              !tab.isStartPage,
              let handle = tab.engineHandle
        else { return }

        // Primary path: GPU-composited CDP Page.captureScreenshot (works for Metal/Video/WebGL/light Google pages with zero TCC)
        engine.captureSnapshot(handle) { [weak self] image in
            guard let self, let image, image.size.width >= 16, image.size.height >= 16 else { return }
            let scaled = Self.downscaleThumbnail(image, maxWidth: 1200, maxHeight: 800)
            self.tabThumbnails[tabId] = scaled
        }

        // Fast synchronous fallback if host view already has cached AppKit content
        if tabThumbnails[tabId] == nil,
           let fallback = captureSynchronousFallbackThumbnail(for: tab)
        {
            tabThumbnails[tabId] = fallback
        }
    }

    public func scheduleThumbnailCapture(
        for tabId: UUID,
        in window: BrowserWindowState,
        delayMs: Int = 350,
        alsoRefreshLate: Bool = false
    ) {
        thumbnailCaptureTasks[tabId]?.cancel()
        thumbnailCaptureTasks[tabId] = Task { @MainActor [weak self, weak window] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self, let window, window.activeTabId == tabId else { return }
            self.captureThumbnail(for: tabId, in: window)

            if alsoRefreshLate {
                try? await Task.sleep(for: .milliseconds(1050))
                guard !Task.isCancelled, window.activeTabId == tabId else { return }
                self.captureThumbnail(for: tabId, in: window)
            }
        }
    }

    private func captureSynchronousFallbackThumbnail(for tab: TabItem) -> NSImage? {
        guard !tab.isStartPage,
              let handle = tab.engineHandle,
              let hostView = engine.view(for: handle),
              hostView.window != nil
        else { return nil }
        let bounds = hostView.bounds
        guard bounds.width > 40, bounds.height > 40,
              let rep = hostView.bitmapImageRepForCachingDisplay(in: bounds)
        else { return nil }
        hostView.cacheDisplay(in: bounds, to: rep)
        let raw = NSImage(size: bounds.size)
        raw.addRepresentation(rep)
        let scaled = Self.downscaleThumbnail(raw, maxWidth: 546, maxHeight: 360)
        return Self.imageHasNonTrivialContent(scaled) ? scaled : nil
    }

    private static func downscaleThumbnail(_ image: NSImage, maxWidth: CGFloat, maxHeight: CGFloat) -> NSImage {
        let srcSize = image.size
        guard srcSize.width > 1, srcSize.height > 1 else { return image }
        let scale = min(maxWidth / srcSize.width, maxHeight / srcSize.height, 1.0)
        let targetSize = NSSize(
            width: max(64, round(srcSize.width * scale)),
            height: max(48, round(srcSize.height * scale))
        )
        let scaled = NSImage(size: targetSize)
        scaled.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: NSRect(origin: .zero, size: targetSize),
            from: NSRect(origin: .zero, size: srcSize),
            operation: .copy,
            fraction: 1.0
        )
        scaled.unlockFocus()
        return scaled
    }

    private static func imageHasNonTrivialContent(_ image: NSImage) -> Bool {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return false }
        let w = rep.pixelsWide
        let h = rep.pixelsHigh
        guard w >= 16, h >= 16 else { return false }
        var firstColor: NSColor?
        for gy in 1...4 {
            for gx in 1...4 {
                let x = (w * gx) / 5
                let y = (h * gy) / 5
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if let ref = firstColor {
                    let diff = abs(c.redComponent - ref.redComponent)
                        + abs(c.greenComponent - ref.greenComponent)
                        + abs(c.blueComponent - ref.blueComponent)
                    if diff > 0.04 {
                        return true
                    }
                } else {
                    firstColor = c
                }
            }
        }
        return false
    }

    // MARK: - BrowserEngineDelegate

    public func engine(_ engine: any BrowserEngineProtocol, didUpdateNavigationState state: BrowserNavigationState, for tab: BrowserTabHandle) {
        guard let loc = handleToLocation[tab],
              let win = windows.first(where: { $0.id == loc.windowId }),
              let idx = win.tabs.firstIndex(where: { $0.id == loc.tabId })
        else { return }

        if win.tabs[idx].isStartPage && state.urlString.isEmpty {
            return
        }

        let previousURL = win.tabs[idx].urlString
        let previousTitle = win.tabs[idx].title
        let wasLoading = win.tabs[idx].isLoading

        // Batch all 12 property updates into a single struct write (1 objectWillChange instead of 12)
        var updated = win.tabs[idx]
        if !state.urlString.isEmpty {
            updated.urlString = state.urlString
        }
        if !state.title.isEmpty {
            updated.title = state.title
        }
        updated.isLoading = state.isLoading
        updated.loadingProgress = state.loadingProgress
        updated.canGoBack = state.canGoBack
        updated.canGoForward = state.canGoForward
        updated.isHTTPS = state.isHTTPS
        updated.certificate = state.certificate
        if let fav = state.faviconURL, !fav.isEmpty {
            updated.faviconURL = fav
        }
        updated.isAudioPlaying = state.isAudioPlaying
        updated.isMuted = state.isMuted
        updated.zoomFactor = state.zoomFactor
        if updated != win.tabs[idx] {
            win.tabs[idx] = updated
        }

        // Record history when navigation finishes or URL/title stabilizes
        if !win.isPrivate,
           !state.urlString.isEmpty,
           !SafariumURL.isStartPage(state.urlString),
           (!state.isLoading || state.urlString != previousURL || (!state.title.isEmpty && state.title != previousTitle))
        {
            recordHistoryVisit(urlString: state.urlString, title: state.title, faviconURL: state.faviconURL)
        }

        // Automatically trigger throttled GPU thumbnail capture once active webpage finishes loading or updates
        if win.activeTabId == loc.tabId && !win.tabs[idx].isStartPage {
            if wasLoading && !state.isLoading {
                scheduleThumbnailCapture(for: loc.tabId, in: win, delayMs: 350, alsoRefreshLate: true)
            } else if !state.isLoading,
                      (tabThumbnails[loc.tabId] == nil
                       || state.urlString != previousURL
                       || (!state.title.isEmpty && state.title != previousTitle))
            {
                scheduleThumbnailCapture(for: loc.tabId, in: win, delayMs: 350, alsoRefreshLate: false)
            }
        }
    }

    public func engine(_ engine: any BrowserEngineProtocol, didUpdateFavicon image: NSImage?, url: String?, for tab: BrowserTabHandle) {
        guard let loc = handleToLocation[tab],
              let win = windows.first(where: { $0.id == loc.windowId }),
              let idx = win.tabs.firstIndex(where: { $0.id == loc.tabId })
        else { return }

        if let url {
            win.tabs[idx].faviconURL = url
        }
        if let image {
            let tabURL = win.tabs[idx].urlString
            let host = SafariumURL.displayDomain(for: tabURL)
            if !host.isEmpty {
                faviconImages[host] = image
            }
            faviconImages[tabURL] = image
        }
    }

    public func engine(_ engine: any BrowserEngineProtocol, didHoverURL urlString: String?, for tab: BrowserTabHandle) {
        guard let loc = handleToLocation[tab],
              let win = windows.first(where: { $0.id == loc.windowId }),
              win.activeTabId == loc.tabId
        else { return }
        let trimmed = urlString?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextHover = (trimmed?.isEmpty == false) ? trimmed : nil
        if win.hoverURL != nextHover {
            win.hoverURL = nextHover
        }
    }

    public func engine(_ engine: any BrowserEngineProtocol, didRequestNewTabWithURL urlString: String, disposition: BrowserPopupDisposition, from sourceTab: BrowserTabHandle?) {
        let sourceWin: BrowserWindowState?
        let sourceTabId: UUID?
        if let sourceTab, let loc = handleToLocation[sourceTab] {
            sourceWin = windows.first(where: { $0.id == loc.windowId })
            sourceTabId = loc.tabId
        } else {
            sourceWin = primaryWindow
            sourceTabId = primaryWindow?.activeTabId
        }

        switch disposition {
        case .currentTab:
            if let win = sourceWin, let tid = sourceTabId {
                navigate(tabId: tid, to: urlString, in: win)
            }
        case .newForegroundTab:
            _ = createTab(in: sourceWin, urlString: urlString, select: settingsStore.settings.switchToNewTabImmediately, afterTabId: sourceTabId)
        case .newBackgroundTab:
            _ = createTab(in: sourceWin, urlString: urlString, select: false, afterTabId: sourceTabId)
        case .newWindow:
            if let openWindow = onOpenNewWindow {
                _ = openWindow(sourceWin?.isPrivate ?? false, urlString)
            } else {
                _ = createTab(in: sourceWin, urlString: urlString, select: true, afterTabId: sourceTabId)
            }
        }
    }

    private static let safeAutoOpenExtensions: Set<String> = [
        "pdf", "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff",
        "mp4", "mov", "m4v", "mp3", "m4a", "wav", "aac",
        "txt", "rtf", "md", "csv", "zip", "gz", "tar"
    ]

    public func engine(_ engine: any BrowserEngineProtocol, didUpdateDownload event: BrowserDownloadEvent) {
        let wasCompleted: Bool
        if let idx = downloads.firstIndex(where: { $0.id == event.id }) {
            wasCompleted = (downloads[idx].state == .completed)
            let started = downloads[idx].startedAt
            downloads[idx] = DownloadItem(from: event, startedAt: started)
        } else {
            wasCompleted = false
            downloads.insert(DownloadItem(from: event), at: 0)
            primaryWindow?.isDownloadsPopoverPresented = true
        }

        if event.state == .completed,
           !wasCompleted,
           settingsStore.settings.openSafeFilesAfterDownloading,
           !event.fullPath.isEmpty
        {
            let url = URL(fileURLWithPath: event.fullPath)
            let ext = url.pathExtension.lowercased()
            if Self.safeAutoOpenExtensions.contains(ext),
               FileManager.default.fileExists(atPath: url.path)
            {
                NSWorkspace.shared.open(url)
            }
        }
    }

    public func engine(_ engine: any BrowserEngineProtocol, didRequestJSDialog request: BrowserJSDialogRequest) {
        let win = handleToLocation[request.tabHandle].flatMap { loc in
            windows.first(where: { $0.id == loc.windowId })
        } ?? primaryWindow
        guard let win else {
            request.completion(false, nil)
            return
        }
        win.pendingJSDialog = request
    }

    public func engine(_ engine: any BrowserEngineProtocol, didRequestHTTPAuth request: BrowserHTTPAuthRequest) {
        let win = handleToLocation[request.tabHandle].flatMap { loc in
            windows.first(where: { $0.id == loc.windowId })
        } ?? primaryWindow
        guard let win else {
            request.completion(nil, nil)
            return
        }
        win.pendingHTTPAuth = request
    }

    public func engine(_ engine: any BrowserEngineProtocol, didUpdateFindResult result: BrowserFindResult) {
        guard let loc = handleToLocation[result.tabHandle],
              let win = windows.first(where: { $0.id == loc.windowId }),
              win.activeTabId == loc.tabId
        else { return }
        win.findResult = result
    }

    public func engine(_ engine: any BrowserEngineProtocol, didBlockTracker event: BrowserTrackerBlockEvent) {
        privacyStats.recordBlock(host: event.blockedHost, pageHost: event.pageHost, at: event.timestamp)
    }

    public func engine(_ engine: any BrowserEngineProtocol, didCloseTab tab: BrowserTabHandle) {
        guard let loc = handleToLocation[tab],
              let win = windows.first(where: { $0.id == loc.windowId })
        else { return }
        closeTab(loc.tabId, in: win)
    }

    public func engine(_ engine: any BrowserEngineProtocol, didFocusTab tab: BrowserTabHandle) {
        if let loc = handleToLocation[tab],
           let win = windows.first(where: { $0.id == loc.windowId })
        {
            dismissAddressBarFocus(in: win)
        } else {
            dismissAddressBarFocus(in: primaryWindow)
        }
    }

    public func engine(_ engine: any BrowserEngineProtocol, didFinishInitialSetup capabilities: BrowserEngineCapabilities) {
        engineCapabilities = capabilities
    }
}
