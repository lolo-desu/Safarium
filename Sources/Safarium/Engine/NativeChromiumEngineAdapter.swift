#if SAFARIUM_NATIVE_FRAMEWORK
import AppKit
import Foundation

@MainActor
public final class NativeViewportAnchorView: NSView {
    public let tabHandle: BrowserTabHandle
    public var browserId: SafariumBrowserId
    public var onViewportChanged: ((SafariumBrowserId, CGRect, Bool) -> Void)?
    private var lastReportedRect: CGRect = .zero
    private var lastReportedVisible: Bool?

    public init(frame: NSRect, tabHandle: BrowserTabHandle, browserId: SafariumBrowserId) {
        self.tabHandle = tabHandle; self.browserId = browserId; super.init(frame: frame)
        wantsLayer = true; layer?.backgroundColor = NSColor.clear.cgColor; autoresizingMask = [.width, .height]
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    public override var isHidden: Bool { didSet { if isHidden != oldValue { reportViewportIfNeeded(force: false) } } }
    public override func layout() { super.layout(); reportViewportIfNeeded(force: false) }
    public override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); reportViewportIfNeeded(force: false) }
    public override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); reportViewportIfNeeded(force: true) }

    fileprivate func dipRectInContent() -> CGRect? {
        guard let content = window?.contentView else { return nil }
        let r = convert(bounds, to: content)
        let rawY = content.isFlipped ? r.origin.y : (content.bounds.height - r.maxY)
        let x0 = floor(r.origin.x), y0 = floor(rawY)
        let w = ceil(r.origin.x + r.width) - x0, h = ceil(rawY + r.height) - y0
        let dip = CGRect(x: x0, y: y0, width: w, height: h)
        return (dip.width > 1.0 && dip.height > 1.0) ? dip : nil
    }

    public func reportViewportIfNeeded(force: Bool = false) {
        guard browserId != 0 else { return }
        guard window != nil, !isHidden, !isHiddenOrHasHiddenAncestor, let dip = dipRectInContent() else {
            lastReportedVisible = nil; lastReportedRect = .zero; return
        }
        let delta = max(max(abs(dip.origin.x - lastReportedRect.origin.x), abs(dip.origin.y - lastReportedRect.origin.y)),
                        max(abs(dip.size.width - lastReportedRect.size.width), abs(dip.size.height - lastReportedRect.size.height)))
        guard force || lastReportedVisible != true || delta >= 0.5 else { return }
        lastReportedRect = dip; lastReportedVisible = true
        onViewportChanged?(browserId, dip, true)
    }
}

@MainActor private protocol CallbackBoxProtocol: AnyObject { var owner: NativeChromiumEngineAdapter? { get }; var tabHandle: BrowserTabHandle? { get }; func cancel() }
private final class CallbackBox<T>: CallbackBoxProtocol {
    weak var owner: NativeChromiumEngineAdapter?; let tabHandle: BrowserTabHandle?; let fallback: T; var handler: (@MainActor @Sendable (T) -> Void)?
    init(_ owner: NativeChromiumEngineAdapter, tab: BrowserTabHandle? = nil, fallback: T, _ handler: @escaping @MainActor @Sendable (T) -> Void) { self.owner = owner; self.tabHandle = tab; self.fallback = fallback; self.handler = handler }
    func cancel() { let h = handler; handler = nil; h?(fallback) }
}
private typealias VoidCallbackBox = CallbackBox<Void>
private typealias FetchCallbackBox = CallbackBox<Data?>
private typealias SnapshotCallbackBox = CallbackBox<NSImage?>
private final class HistoryCollectorBox { var entries: [BrowserHistoryEntry] = [] }
private func cStr(_ p: UnsafePointer<CChar>?) -> String { p.map { String(cString: $0) } ?? "" }

@MainActor
public final class NativeChromiumEngineAdapter: NSObject, BrowserEngineProtocol {
    public weak var delegate: (any BrowserEngineDelegate)?
    public private(set) var hostAPI: SafariumHostAPI
    public private(set) var isInitialized: Bool = false
    public private(set) var capabilities = BrowserEngineCapabilities(engineName: "Chromium 159 (Native //chrome)", chromiumVersion: "159.0.8154.112", cefVersion: "Native //chrome ABI v\(SAFARIUM_ABI_VERSION)", isGPUAccelerated: true, isSmoothScroll200HzEnabled: true, isChromeRuntime: true)

    public var activeBrowserId: SafariumBrowserId = 0
    public var activeHostTabIdByBrowser: [SafariumBrowserId: SafariumTabId] = [:] {
        didSet {
            guard !isFlushingHostTabSelection else { return }
            for (bId, p) in pendingHostTabIdByBrowser { if let cur = activeHostTabIdByBrowser[bId], p != cur { pendingHostTabIdByBrowser.removeValue(forKey: bId) } }
        }
    }
    public var pendingHostTabIdByBrowser: [SafariumBrowserId: SafariumTabId] = [:]
    public var isCreatingEngineTabFromSwift: Bool = false
    public var isSyncingFromHost: Bool = false
    public var onViewportChanged: ((SafariumBrowserId, CGRect, Bool) -> Void)?
    public var onActiveWebpageNavigation: ((SafariumBrowserId) -> Void)?
    public var onExtensionsUpdated: ((SafariumBrowserId, [NativeChromeExtensionAction]) -> Void)?

    private static var activeCallbackTokens: Set<UnsafeMutableRawPointer> = []
    private var ownedCallbackTokens: Set<UnsafeMutableRawPointer> = []
    private var isFlushingHostTabSelection = false
    private var handleToTabId: [BrowserTabHandle: SafariumTabId] = [:]
    private var tabIdToHandle: [SafariumTabId: BrowserTabHandle] = [:]
    private var tabIdToBrowserId: [SafariumTabId: SafariumBrowserId] = [:]
    private var tabStates: [BrowserTabHandle: BrowserNavigationState] = [:]
    private var pendingNavigationURLByHandle: [BrowserTabHandle: (url: String, timestamp: Date)] = [:]
    private var hasCommittedRealURLByHandle: Set<BrowserTabHandle> = []
    private var anchorViews: [BrowserTabHandle: NativeViewportAnchorView] = [:]
    private var extensionsByBrowser: [SafariumBrowserId: [NativeChromeExtensionAction]] = [:]
    private var overlayScrollbarsEnabled = true, trackerBlockingEnabled = true, httpsOnlyEnabled = false
    private var viewportOverrideHiddenBrowsers: Set<SafariumBrowserId> = []
    private var lastKnownValidRectByBrowser: [SafariumBrowserId: CGRect] = [:]
    private var lastViewportByBrowser: [SafariumBrowserId: (rect: CGRect, visible: Bool)] = [:]
    private var pendingViewportByBrowser: [SafariumBrowserId: (rect: CGRect, visible: Bool)] = [:]
    private var viewportFlushScheduled = false

    public var pendingCallbackCount: Int { ownedCallbackTokens.count }
    public static func validateHostABI(_ hostAPI: SafariumHostAPI) -> Bool { hostAPI.abi_version == SAFARIUM_ABI_VERSION && hostAPI.struct_size == UInt32(MemoryLayout<SafariumHostAPI>.size) }
    public static func validateUIABI(_ uiAPI: SafariumUIAPI) -> Bool { uiAPI.abi_version == SAFARIUM_ABI_VERSION && uiAPI.struct_size == UInt32(MemoryLayout<SafariumUIAPI>.size) }
    public static func isNativeNewTabURL(_ urlString: String) -> Bool {
        let t = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.isEmpty || t == "about:blank" || t == "safarium://start" { return true }
        let s = t.hasSuffix("/") ? String(t.dropLast()) : t
        return s == "chrome://newtab" || s == "chrome://new-tab-page" || s == "helium://newtab" || s == "helium://new-tab-page"
    }

    public init(hostAPI: SafariumHostAPI) { self.hostAPI = hostAPI; super.init() }

    private func retainBox<T: CallbackBoxProtocol>(_ box: T) -> UnsafeMutableRawPointer {
        let raw = Unmanaged.passRetained(box).toOpaque(); Self.activeCallbackTokens.insert(raw); ownedCallbackTokens.insert(raw); return raw
    }
    private static func takeBox<T: CallbackBoxProtocol>(_ ctx: UnsafeMutableRawPointer?, as _: T.Type) -> T? {
        guard let ctx, activeCallbackTokens.remove(ctx) != nil else { return nil }
        let box = Unmanaged<T>.fromOpaque(ctx).takeRetainedValue(); box.owner?.ownedCallbackTokens.remove(ctx); return box
    }
    public func cleanupPendingCallbacks(for tab: BrowserTabHandle? = nil) {
        for token in Array(ownedCallbackTokens) {
            guard Self.activeCallbackTokens.contains(token) else { ownedCallbackTokens.remove(token); continue }
            let peek = Unmanaged<AnyObject>.fromOpaque(token).takeUnretainedValue() as? CallbackBoxProtocol
            if let tab, peek?.tabHandle != tab { continue }
            Self.activeCallbackTokens.remove(token); ownedCallbackTokens.remove(token)
            (Unmanaged<AnyObject>.fromOpaque(token).takeRetainedValue() as? CallbackBoxProtocol)?.cancel()
        }
    }

    public func handle(forTabId tabId: SafariumTabId) -> BrowserTabHandle? { tabIdToHandle[tabId] }
    public func tabId(for handle: BrowserTabHandle) -> SafariumTabId? { handleToTabId[handle] }
    public func browserId(forTabId tabId: SafariumTabId) -> SafariumBrowserId? { tabIdToBrowserId[tabId] }
    private func callTab(_ tab: BrowserTabHandle, _ fn: ((SafariumTabId) -> Void)?) { if let id = handleToTabId[tab] { fn?(id) } }
    private func withTab(_ tab: BrowserTabHandle, _ body: (SafariumTabId, SafariumHostAPI) -> Void) { if let id = handleToTabId[tab] { body(id, hostAPI) } }
    private func withTargetBrowser(_ b: SafariumBrowserId, _ body: (SafariumBrowserId, SafariumHostAPI) -> Void) { let t = b != 0 ? b : activeBrowserId; if t != 0 { body(t, hostAPI) } }

    private func makeAnchorView(frame: CGRect, handle: BrowserTabHandle, browserId: SafariumBrowserId) -> NativeViewportAnchorView {
        let view = NativeViewportAnchorView(frame: (frame.width > 1 && frame.height > 1) ? frame : CGRect(x: 0, y: 0, width: 1200, height: 800), tabHandle: handle, browserId: browserId)
        view.onViewportChanged = { [weak self] bId, rect, visible in self?.forwardViewportRect(browserId: bId, rect: rect, visible: visible) }
        return view
    }
    private func visibleAnchors(for browserId: SafariumBrowserId) -> [NativeViewportAnchorView] {
        anchorViews.values.filter { $0.browserId == browserId && $0.window != nil && !$0.isHidden && !$0.isHiddenOrHasHiddenAncestor && $0.bounds.width > 1 && $0.bounds.height > 1 }
    }
    private func clearTabState(handle: BrowserTabHandle, tabId: SafariumTabId, browserId: SafariumBrowserId) {
        if activeHostTabIdByBrowser[browserId] == tabId { activeHostTabIdByBrowser.removeValue(forKey: browserId) }
        if pendingHostTabIdByBrowser[browserId] == tabId { pendingHostTabIdByBrowser.removeValue(forKey: browserId) }
        tabStates.removeValue(forKey: handle); pendingNavigationURLByHandle.removeValue(forKey: handle)
        hasCommittedRealURLByHandle.remove(handle); anchorViews.removeValue(forKey: handle)
        cleanupPendingCallbacks(for: handle)
    }

    @discardableResult
    public func registerHostTab(browserId: SafariumBrowserId, tabId: SafariumTabId, initialURL: String, markCommitted: Bool = true) -> (handle: BrowserTabHandle, view: NativeViewportAnchorView) {
        if let existing = tabIdToHandle[tabId], let view = anchorViews[existing] {
            tabIdToBrowserId[tabId] = browserId; view.browserId = browserId; return (existing, view)
        }
        let handle = BrowserTabHandle()
        handleToTabId[handle] = tabId; tabIdToHandle[tabId] = handle; tabIdToBrowserId[tabId] = browserId
        let view = makeAnchorView(frame: .zero, handle: handle, browserId: browserId)
        anchorViews[handle] = view
        tabStates[handle] = BrowserNavigationState(urlString: initialURL, isLoading: !initialURL.isEmpty && initialURL != "about:blank", isHTTPS: initialURL.lowercased().hasPrefix("https://"))
        if markCommitted && !Self.isNativeNewTabURL(initialURL) { hasCommittedRealURLByHandle.insert(handle) }
        return (handle, view)
    }

    public func isTabReadyToRevealViewport(_ handle: BrowserTabHandle) -> Bool {
        hasCommittedRealURLByHandle.contains(handle) || (tabStates[handle].map { !Self.isNativeNewTabURL($0.urlString) && !$0.isLoading } ?? false)
    }

    public func unregisterHostTab(tabId: SafariumTabId) -> BrowserTabHandle? {
        guard let handle = tabIdToHandle.removeValue(forKey: tabId) else { return nil }
        handleToTabId.removeValue(forKey: handle)
        clearTabState(handle: handle, tabId: tabId, browserId: tabIdToBrowserId.removeValue(forKey: tabId) ?? 0)
        return handle
    }

    public func setViewportForceHidden(_ hidden: Bool, for browserId: SafariumBrowserId) {
        if hidden {
            let wasHidden = viewportOverrideHiddenBrowsers.contains(browserId); viewportOverrideHiddenBrowsers.insert(browserId)
            if !wasHidden || lastViewportByBrowser[browserId]?.visible != false { scheduleViewportUpdate(browserId: browserId, rect: .zero, visible: false) }
        } else {
            viewportOverrideHiddenBrowsers.remove(browserId)
            let anchors = visibleAnchors(for: browserId); anchors.forEach { $0.reportViewportIfNeeded(force: true) }
            if anchors.isEmpty, let c = lastKnownValidRectByBrowser[browserId], c.width > 1, c.height > 1 { scheduleViewportUpdate(browserId: browserId, rect: c, visible: true) }
        }
    }

    public func currentAnchorViewportRect(for browserId: SafariumBrowserId) -> CGRect? {
        visibleAnchors(for: browserId).lazy.compactMap { $0.dipRectInContent() }.first
    }
    public func pushFallbackViewportRect(_ rect: CGRect, visible: Bool, for browserId: SafariumBrowserId, force: Bool = false) {
        if rect.width > 1 && rect.height > 1 { lastKnownValidRectByBrowser[browserId] = rect }
        scheduleViewportUpdate(browserId: browserId, rect: rect, visible: visible && !viewportOverrideHiddenBrowsers.contains(browserId), force: force)
    }
    private func forwardViewportRect(browserId: SafariumBrowserId, rect: CGRect, visible: Bool) {
        if rect.width > 1 && rect.height > 1 { lastKnownValidRectByBrowser[browserId] = rect }
        onViewportChanged?(browserId, rect, visible)
        scheduleViewportUpdate(browserId: browserId, rect: rect, visible: visible && !viewportOverrideHiddenBrowsers.contains(browserId), force: false)
    }
    private func scheduleViewportUpdate(browserId: SafariumBrowserId, rect: CGRect, visible: Bool, force: Bool = false) {
        guard browserId != 0 else { return }
        if !force, let p = lastViewportByBrowser[browserId], p.visible == visible,
           abs(p.rect.origin.x - rect.origin.x) < 0.5, abs(p.rect.origin.y - rect.origin.y) < 0.5,
           abs(p.rect.size.width - rect.size.width) < 0.5, abs(p.rect.size.height - rect.size.height) < 0.5 { return }
        pendingViewportByBrowser[browserId] = (rect, visible)
        guard !viewportFlushScheduled else { return }
        viewportFlushScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.viewportFlushScheduled = false
            let batch = self.pendingViewportByBrowser; self.pendingViewportByBrowser.removeAll()
            for (bId, item) in batch {
                self.lastViewportByBrowser[bId] = item
                self.hostAPI.set_viewport_rect?(bId, Double(item.rect.origin.x), Double(item.rect.origin.y), Double(item.rect.size.width), Double(item.rect.size.height), item.visible)
            }
        }
    }

    public func initialize(configuration: BrowserEngineConfiguration) throws {
        isInitialized = true; overlayScrollbarsEnabled = configuration.injectOverlayScrollbars
        trackerBlockingEnabled = configuration.blockTrackersAndAds; httpsOnlyEnabled = configuration.httpsOnlyMode
        updateColorScheme(configuration.colorScheme)
        if let ua = configuration.userAgent, !ua.isEmpty { updateUserAgent(ua) }
        setDownloadsDirectory(configuration.downloadsDirectory)
    }
    public func shutdown() {
        isInitialized = false; cleanupPendingCallbacks()
        handleToTabId.removeAll(); tabIdToHandle.removeAll(); tabIdToBrowserId.removeAll()
        activeHostTabIdByBrowser.removeAll(); pendingHostTabIdByBrowser.removeAll(); tabStates.removeAll()
        pendingNavigationURLByHandle.removeAll(); hasCommittedRealURLByHandle.removeAll(); anchorViews.removeAll(); extensionsByBrowser.removeAll()
    }

    public func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let targetBrowser = activeBrowserId, startURL = (initialURL?.isEmpty == false) ? initialURL! : "about:blank"
        var createdTabId: SafariumTabId = 0
        if targetBrowser != 0, let createFn = hostAPI.create_tab {
            isCreatingEngineTabFromSwift = true; defer { isCreatingEngineTabFromSwift = false }
            createdTabId = startURL.withCString { createFn(targetBrowser, $0, true, -1) }
        }
        if createdTabId != 0 {
            let pair = registerHostTab(browserId: targetBrowser, tabId: createdTabId, initialURL: startURL, markCommitted: false)
            if frame.width > 1 && frame.height > 1 { pair.view.frame = frame }
            return (pair.handle, pair.view)
        }
        let handle = BrowserTabHandle(), view = makeAnchorView(frame: frame, handle: handle, browserId: targetBrowser)
        anchorViews[handle] = view; tabStates[handle] = BrowserNavigationState(urlString: startURL)
        return (handle, view)
    }

    public func destroyTab(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId.removeValue(forKey: tab) else {
            anchorViews.removeValue(forKey: tab); tabStates.removeValue(forKey: tab); cleanupPendingCallbacks(for: tab); return
        }
        let bId = tabIdToBrowserId.removeValue(forKey: tabId) ?? activeBrowserId
        tabIdToHandle.removeValue(forKey: tabId); clearTabState(handle: tab, tabId: tabId, browserId: bId)
        if !isSyncingFromHost, bId != 0 { hostAPI.close_tab?(bId, tabId) }
    }

    public func view(for tab: BrowserTabHandle) -> NSView? { anchorViews[tab] }

    public func showTab(_ tab: BrowserTabHandle) {
        if let view = anchorViews[tab] {
            view.isHidden = false
            if view.window != nil && hasCommittedRealURLByHandle.contains(tab) { view.reportViewportIfNeeded(force: true) }
        }
        guard !isSyncingFromHost, let tabId = handleToTabId[tab] else { return }
        let bId = tabIdToBrowserId[tabId] ?? activeBrowserId
        guard bId != 0 else { return }
        pendingHostTabIdByBrowser[bId] = tabId
        if activeHostTabIdByBrowser[bId] != tabId {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isSyncingFromHost, self.handleToTabId[tab] == tabId, self.pendingHostTabIdByBrowser[bId] == tabId else { return }
                self.pendingHostTabIdByBrowser.removeValue(forKey: bId)
                guard self.activeHostTabIdByBrowser[bId] != tabId else { return }
                self.isFlushingHostTabSelection = true; self.activeHostTabIdByBrowser[bId] = tabId; self.isFlushingHostTabSelection = false
                self.hostAPI.select_tab?(bId, tabId)
            }
        }
        onActiveWebpageNavigation?(bId)
    }

    public func hideTab(_ tab: BrowserTabHandle) { anchorViews[tab]?.isHidden = true }
    public func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {
        guard let view = anchorViews[tab], size.width > 0, size.height > 0 else { return }
        if abs(view.frame.size.width - size.width) >= 0.5 || abs(view.frame.size.height - size.height) >= 0.5 { view.setFrameSize(size) }
        view.reportViewportIfNeeded(force: false)
    }
    public func focusTab(_ tab: BrowserTabHandle) { if let id = handleToTabId[tab] { withTargetBrowser(tabIdToBrowserId[id] ?? 0) { $1.focus_tab?($0, id) } } }

    public func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        guard let tabId = handleToTabId[tab] else { return }
        let bId = tabIdToBrowserId[tabId] ?? activeBrowserId
        if !Self.isNativeNewTabURL(urlString) {
            pendingNavigationURLByHandle[tab] = (urlString, Date())
            if var s = tabStates[tab] { s.urlString = urlString; s.isLoading = true; tabStates[tab] = s }
            if bId != 0 && hasCommittedRealURLByHandle.contains(tab) { viewportOverrideHiddenBrowsers.remove(bId); onActiveWebpageNavigation?(bId) }
        } else {
            pendingNavigationURLByHandle.removeValue(forKey: tab); hasCommittedRealURLByHandle.remove(tab)
            if bId != 0 { onActiveWebpageNavigation?(bId) }
        }
        urlString.withCString { hostAPI.navigate?(tabId, $0) }
    }

    public func goBack(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.go_back) }
    public func goForward(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.go_forward) }
    public func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) { withTab(tab) { $1.reload?($0, ignoreCache) } }
    public func stopLoading(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.stop_loading) }
    public func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { tabStates[tab] }

    public func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry] {
        guard let tabId = handleToTabId[tab], let getHistory = hostAPI.get_navigation_history else { return [] }
        let box = HistoryCollectorBox()
        getHistory(tabId, { ctx, itemsPtr, count in
            guard let ctx, let itemsPtr, count > 0 else { return }
            let collector = Unmanaged<HistoryCollectorBox>.fromOpaque(ctx).takeUnretainedValue()
            for item in UnsafeBufferPointer(start: itemsPtr, count: count) {
                collector.entries.append(BrowserHistoryEntry(id: Int(item.index), title: cStr(item.title), urlString: cStr(item.url), isCurrent: item.is_current))
            }
        }, Unmanaged.passUnretained(box).toOpaque())
        return box.entries
    }

    public func setMuted(_ muted: Bool, for tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.set_muted?(tabId, muted)
        if var s = tabStates[tab] { s.isMuted = muted; tabStates[tab] = s; delegate?.engine(self, didUpdateNavigationState: s, for: tab) }
    }
    public func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle) { withTab(tab) { $1.set_zoom_factor?($0, factor) } }
    public func zoomIn(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.zoom_in) }
    public func zoomOut(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.zoom_out) }
    public func resetZoom(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.reset_zoom) }
    public func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) { withTab(tab) { id, api in text.withCString { api.find_in_page?(id, $0, forward, matchCase, findNext) } } }
    public func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) { withTab(tab) { $1.stop_finding?($0, clearSelection) } }
    public func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?) {
        withTab(tab) { id, api in if let pt = inspectPoint { api.open_devtools?(id, Int32(pt.x), Int32(pt.y), true) } else { api.open_devtools?(id, 0, 0, false) } }
    }
    public func closeDevTools(for tab: BrowserTabHandle) { callTab(tab, hostAPI.close_devtools) }
    public func printPage(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.print_page) }
    public func viewSource(_ tab: BrowserTabHandle) { callTab(tab, hostAPI.view_source) }
    public func executeJavaScript(_ script: String, in tab: BrowserTabHandle) { withTab(tab) { id, api in script.withCString { api.execute_javascript?(id, $0) } } }
    public func cancelDownload(id: Int) { hostAPI.cancel_download?(SafariumDownloadId(id)) }
    public func revealDownload(id: Int) { hostAPI.reveal_download?(SafariumDownloadId(id)) }

    public func updateUserAgent(_ userAgent: String?) { if let ua = userAgent, !ua.isEmpty { ua.withCString { hostAPI.set_user_agent?($0) } } else { hostAPI.set_user_agent?(nil) } }
    public func updateColorScheme(_ scheme: BrowserColorScheme) {
        let m: SafariumColorScheme = switch scheme { case .system: SAFARIUM_COLOR_SCHEME_SYSTEM; case .light: SAFARIUM_COLOR_SCHEME_LIGHT; case .dark: SAFARIUM_COLOR_SCHEME_DARK }
        hostAPI.set_color_scheme?(m)
    }
    public func setOverlayScrollbarsEnabled(_ enabled: Bool) { overlayScrollbarsEnabled = enabled }
    public func setTrackerBlockingEnabled(_ enabled: Bool) { trackerBlockingEnabled = enabled }
    public func setHTTPSOnlyEnabled(_ enabled: Bool) { httpsOnlyEnabled = enabled }
    public func setDownloadsDirectory(_ url: URL) { url.path.withCString { hostAPI.set_downloads_directory?($0) } }
    public func setExtensionDirectories(_ directories: [String]) {
        guard activeBrowserId != 0, let loadFn = hostAPI.load_unpacked_extension else { return }
        for dir in directories where !dir.isEmpty { dir.withCString { loadFn(activeBrowserId, $0) } }
    }
    public func loadedExtensions() -> [BrowserExtensionInfo] {
        (extensionsByBrowser[activeBrowserId] ?? extensionsByBrowser.values.first ?? []).map {
            BrowserExtensionInfo(id: $0.id, name: $0.name, version: $0.version, description: $0.description, directoryPath: $0.id, isEnabled: $0.isEnabled, isLoaded: true)
        }
    }

    public func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        guard let fn = hostAPI.clear_browsing_data else { completion?(); return }
        fn(cache, cookies, { ctx in MainActor.assumeIsolated {
            if let b = NativeChromiumEngineAdapter.takeBox(ctx, as: VoidCallbackBox.self) { let h = b.handler; b.handler = nil; h?(()) }
        } }, retainBox(VoidCallbackBox(self, fallback: (), completion ?? {})))
    }
    public func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        guard let fn = hostAPI.fetch_url else { completion(nil); return }
        let raw = retainBox(FetchCallbackBox(self, fallback: nil, completion))
        urlString.withCString { fn($0, { ctx, bytes, len, status in MainActor.assumeIsolated {
            guard let b = NativeChromiumEngineAdapter.takeBox(ctx, as: FetchCallbackBox.self) else { return }
            let d = (bytes != nil && len > 0 && (200..<300).contains(Int(status))) ? Data(bytes: bytes!, count: len) : nil; let h = b.handler; b.handler = nil; h?(d)
        } }, raw) }
    }
    public func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        guard let tabId = handleToTabId[tab], let fn = hostAPI.capture_snapshot else { completion(nil); return }
        fn(tabId, { ctx, png, len in MainActor.assumeIsolated {
            guard let b = NativeChromiumEngineAdapter.takeBox(ctx, as: SnapshotCallbackBox.self) else { return }
            let img = (png != nil && len > 0) ? NSImage(data: Data(bytes: png!, count: len)) : nil; let h = b.handler; b.handler = nil; h?(img)
        } }, retainBox(SnapshotCallbackBox(self, tab: tab, fallback: nil, completion)))
    }

    public func toolbarExtensions(for browserId: SafariumBrowserId) -> [NativeChromeExtensionAction] { extensionsByBrowser[browserId] ?? [] }
    public func refreshExtensions(for browserId: SafariumBrowserId) { if browserId != 0 { hostAPI.refresh_extensions?(browserId) } }
    public func triggerExtensionAction(browserId: SafariumBrowserId, extensionId: String, anchorRectInWindowTopLeft r: CGRect) {
        if browserId != 0 { extensionId.withCString { hostAPI.trigger_extension_action?(browserId, $0, Double(r.origin.x), Double(r.origin.y), Double(r.size.width), Double(r.size.height)) } }
    }
    public func openChromeWebStore(in browserId: SafariumBrowserId) { withTargetBrowser(browserId) { $1.open_chrome_web_store?($0) } }
    public func openExtensionsPage(in browserId: SafariumBrowserId) { withTargetBrowser(browserId) { $1.open_extensions_page?($0) } }
    public func setExtensionEnabled(_ enabled: Bool, extensionId: String, in browserId: SafariumBrowserId) { withTargetBrowser(browserId) { b, api in extensionId.withCString { api.set_extension_enabled?(b, $0, enabled) } } }
    public func uninstallExtension(extensionId: String, in browserId: SafariumBrowserId) { withTargetBrowser(browserId) { b, api in extensionId.withCString { api.uninstall_extension?(b, $0) } } }

    public func handleEngineReady(_ info: SafariumEngineInfo) {
        capabilities = BrowserEngineCapabilities(engineName: info.engine_name.map { String(cString: $0) } ?? "Chromium 159 (Native //chrome)", chromiumVersion: info.chromium_version.map { String(cString: $0) } ?? "159.0.8154.112", cefVersion: info.is_widevine_enabled ? "Native //chrome + Widevine" : "Native //chrome", isGPUAccelerated: info.is_gpu_accelerated, isSmoothScroll200HzEnabled: true, isChromeRuntime: true)
        isInitialized = true; delegate?.engine(self, didFinishInitialSetup: capabilities)
    }

    public func handleTabNavigationStateChanged(browserId: SafariumBrowserId, state: SafariumTabState) {
        let rawURL = cStr(state.url), isStart = Self.isNativeNewTabURL(rawURL), urlStr = isStart ? SafariumURL.startPage : rawURL
        let handle = tabIdToHandle[state.tab_id] ?? registerHostTab(browserId: browserId, tabId: state.tab_id, initialURL: urlStr).handle
        if isStart, let pending = pendingNavigationURLByHandle[handle] {
            if Date().timeIntervalSince(pending.timestamp) < 5.0 { return }
            pendingNavigationURLByHandle.removeValue(forKey: handle)
        }
        if !isStart {
            pendingNavigationURLByHandle.removeValue(forKey: handle)
            if !state.is_loading || state.loading_progress >= 0.35 || hasCommittedRealURLByHandle.contains(handle) {
                hasCommittedRealURLByHandle.insert(handle)
            }
        } else { hasCommittedRealURLByHandle.remove(handle) }
        var titleStr = isStart ? "起始页" : cStr(state.title).trimmingCharacters(in: .whitespacesAndNewlines)
        if !isStart && titleStr.isEmpty {
            if urlStr.lowercased().hasPrefix("chrome://extensions") { titleStr = "扩展程序" }
            else if !state.is_loading { titleStr = SafariumURL.displayDomain(for: urlStr) }
        }
        let certInfo: BrowserCertificateInfo? = (!isStart && state.is_https) ? BrowserCertificateInfo(
            isSecure: !state.cert_has_errors, subjectName: cStr(state.cert_subject), issuerName: cStr(state.cert_issuer),
            validFrom: state.cert_valid_from_epoch > 0 ? Date(timeIntervalSince1970: state.cert_valid_from_epoch) : nil,
            validUntil: state.cert_valid_until_epoch > 0 ? Date(timeIntervalSince1970: state.cert_valid_until_epoch) : nil,
            hasErrors: state.cert_has_errors, statusDescription: cStr(state.cert_status)) : nil
        let navState = BrowserNavigationState(
            urlString: urlStr, title: titleStr, isLoading: !isStart && state.is_loading, loadingProgress: isStart ? 0 : state.loading_progress,
            canGoBack: !isStart && state.can_go_back, canGoForward: !isStart && state.can_go_forward, isHTTPS: !isStart && state.is_https,
            certificate: certInfo, faviconURL: isStart ? nil : state.favicon_url.map { String(cString: $0) },
            isAudioPlaying: state.is_audio_playing, isMuted: state.is_muted, zoomFactor: state.zoom_factor > 0 ? state.zoom_factor : 1.0)
        tabStates[handle] = navState; delegate?.engine(self, didUpdateNavigationState: navState, for: handle)
        if !isStart { onActiveWebpageNavigation?(browserId) }
    }

    public func handleTabFaviconUpdated(tabId: SafariumTabId, faviconURL: String?, pngData: Data?) {
        guard let handle = tabIdToHandle[tabId] else { return }
        if var s = tabStates[handle], let faviconURL { s.faviconURL = faviconURL; tabStates[handle] = s }
        delegate?.engine(self, didUpdateFavicon: pngData.flatMap { NSImage(data: $0) }, url: faviconURL, for: handle)
    }
    public func handleTabHoverURL(tabId: SafariumTabId, url: String?) {
        if let handle = tabIdToHandle[tabId] { delegate?.engine(self, didHoverURL: (url?.isEmpty == false) ? url : nil, for: handle) }
    }
    public func handleTabWebContentsFocused(tabId: SafariumTabId) {
        guard let handle = tabIdToHandle[tabId] else { return }
        delegate?.engine(self, didFocusTab: handle)
        NotificationCenter.default.post(name: .safariumWebViewDidReceiveFocus, object: self, userInfo: ["tabId": handle.id.uuidString])
    }
    public func handleFindResult(tabId: SafariumTabId, activeMatch: Int, matchCount: Int, isFinal: Bool) {
        if let handle = tabIdToHandle[tabId] { delegate?.engine(self, didUpdateFindResult: BrowserFindResult(tabHandle: handle, activeMatchOrdinal: activeMatch, matchCount: matchCount, isFinalUpdate: isFinal)) }
    }
    public func handleExtensionsChanged(browserId: SafariumBrowserId, items: [NativeChromeExtensionAction]) {
        extensionsByBrowser[browserId] = items; onExtensionsUpdated?(browserId, items)
    }
    public func handleDownloadUpdated(_ info: SafariumDownloadInfo) {
        let state: BrowserDownloadState = switch info.state {
        case SAFARIUM_DOWNLOAD_COMPLETED: .completed; case SAFARIUM_DOWNLOAD_CANCELED: .canceled
        case SAFARIUM_DOWNLOAD_INTERRUPTED: .interrupted; default: .inProgress
        }
        delegate?.engine(self, didUpdateDownload: BrowserDownloadEvent(id: Int(info.download_id), urlString: cStr(info.url), suggestedFilename: cStr(info.suggested_filename), fullPath: cStr(info.full_path), mimeType: cStr(info.mime_type), totalBytes: info.total_bytes, receivedBytes: info.received_bytes, percentComplete: Int(info.percent_complete), currentSpeed: info.current_speed, state: state))
    }
}
#endif
