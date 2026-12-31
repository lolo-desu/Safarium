#if SAFARIUM_NATIVE_FRAMEWORK
import AppKit
import Foundation

/// Transparent AppKit view hosted inside SwiftUI's `CEFWebViewContainer`.
/// Rather than embedding a separate CEF subview, it tracks the exact SwiftUI webpage slot
/// geometry and reports top-left DIP coordinates to Chromium's real `ContentsWebView`
/// (`WebContentsViewCocoa`) via `hostAPI.set_viewport_rect(...)`.
@MainActor
public final class NativeViewportAnchorView: NSView {
    public let tabHandle: BrowserTabHandle
    public var browserId: SafariumBrowserId
    public var onViewportChanged: ((SafariumBrowserId, CGRect, Bool) -> Void)?

    private var lastReportedRect: CGRect = .zero
    private var lastReportedVisible: Bool?

    public init(frame: NSRect, tabHandle: BrowserTabHandle, browserId: SafariumBrowserId) {
        self.tabHandle = tabHandle
        self.browserId = browserId
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var isHidden: Bool {
        didSet {
            if isHidden != oldValue {
                reportViewportIfNeeded(force: false)
            }
        }
    }

    public override func layout() {
        super.layout()
        reportViewportIfNeeded(force: false)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        reportViewportIfNeeded(force: false)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reportViewportIfNeeded(force: true)
    }

    public func reportViewportIfNeeded(force: Bool = false) {
        guard browserId != 0 else { return }
        guard let win = window, let content = win.contentView, !isHidden, !isHiddenOrHasHiddenAncestor else {
            // Do NOT send visible=false when temporarily detached during a SwiftUI view swap
            // (e.g. StartPageView -> CEFWebViewContainer on Cmd+L + Return).
            // NativeBrowserWindowHost.syncViewportVisibilityAndRect() is the single authority for hiding.
            lastReportedVisible = nil
            lastReportedRect = .zero
            return
        }

        let rectInContent = convert(bounds, to: content)
        let contentHeight = content.bounds.height
        let topLeftY = content.isFlipped ? rectInContent.origin.y : (contentHeight - rectInContent.maxY)
        let dipRect = CGRect(
            x: rectInContent.origin.x,
            y: topLeftY,
            width: rectInContent.width,
            height: rectInContent.height
        )
        guard dipRect.width > 1.0 && dipRect.height > 1.0 else {
            return
        }

        let delta = max(
            abs(dipRect.origin.x - lastReportedRect.origin.x),
            max(
                abs(dipRect.origin.y - lastReportedRect.origin.y),
                max(
                    abs(dipRect.size.width - lastReportedRect.size.width),
                    abs(dipRect.size.height - lastReportedRect.size.height)
                )
            )
        )

        if !force && lastReportedVisible == true && delta < 0.5 {
            return
        }

        lastReportedRect = dipRect
        lastReportedVisible = true
        onViewportChanged?(browserId, dipRect, true)
    }
}

// MARK: - C Callback Context Boxes (Main-Thread Safe)

private final class VoidCallbackBox {
    let handler: @MainActor @Sendable () -> Void
    init(_ handler: @escaping @MainActor @Sendable () -> Void) { self.handler = handler }
}

private final class SnapshotCallbackBox {
    let handler: @MainActor @Sendable (NSImage?) -> Void
    init(_ handler: @escaping @MainActor @Sendable (NSImage?) -> Void) { self.handler = handler }
}

private final class FetchCallbackBox {
    let handler: @MainActor @Sendable (Data?) -> Void
    init(_ handler: @escaping @MainActor @Sendable (Data?) -> Void) { self.handler = handler }
}

private final class HistoryCollectorBox {
    var entries: [BrowserHistoryEntry] = []
}

// MARK: - NativeChromiumEngineAdapter

/// Swift `BrowserEngineProtocol` adapter backed by true native Chromium 159 (`//chrome`)
/// through the `SafariumChromeABI.h` C99 contract.
@MainActor
public final class NativeChromiumEngineAdapter: NSObject, BrowserEngineProtocol {
    public weak var delegate: (any BrowserEngineDelegate)?

    public private(set) var hostAPI: SafariumHostAPI
    public private(set) var isInitialized: Bool = false
    public private(set) var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "Chromium 159 (Native //chrome)",
        chromiumVersion: "159.0.8154.112",
        cefVersion: "Native //chrome ABI v\(SAFARIUM_ABI_VERSION)",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    public var activeBrowserId: SafariumBrowserId = 0
    public var activeHostTabIdByBrowser: [SafariumBrowserId: SafariumTabId] = [:]
    public var isCreatingEngineTabFromSwift: Bool = false
    public var onViewportChanged: ((SafariumBrowserId, CGRect, Bool) -> Void)?
    public var onActiveWebpageNavigation: ((SafariumBrowserId) -> Void)?
    public var onExtensionsUpdated: ((SafariumBrowserId, [NativeChromeExtensionAction]) -> Void)?

    private var handleToTabId: [BrowserTabHandle: SafariumTabId] = [:]
    private var tabIdToHandle: [SafariumTabId: BrowserTabHandle] = [:]
    private var tabIdToBrowserId: [SafariumTabId: SafariumBrowserId] = [:]
    private var tabStates: [BrowserTabHandle: BrowserNavigationState] = [:]
    private var pendingNavigationURLByHandle: [BrowserTabHandle: (url: String, timestamp: Date)] = [:]
    private var hasCommittedRealURLByHandle: Set<BrowserTabHandle> = []
    private var anchorViews: [BrowserTabHandle: NativeViewportAnchorView] = [:]
    private var extensionsByBrowser: [SafariumBrowserId: [NativeChromeExtensionAction]] = [:]
    private var overlayScrollbarsEnabled: Bool = true
    private var trackerBlockingEnabled: Bool = true
    private var httpsOnlyEnabled: Bool = false
    private var viewportOverrideHiddenBrowsers: Set<SafariumBrowserId> = []
    private var lastKnownValidRectByBrowser: [SafariumBrowserId: CGRect] = [:]
    private var lastViewportByBrowser: [SafariumBrowserId: (rect: CGRect, visible: Bool)] = [:]
    private var pendingViewportByBrowser: [SafariumBrowserId: (rect: CGRect, visible: Bool)] = [:]
    private var viewportFlushScheduled: Bool = false

    /// Recognizes Chromium/Helium's built-in New Tab URLs so Safarium renders its native Start Page.
    public static func isNativeNewTabURL(_ urlString: String) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "about:blank" || trimmed == "safarium://start" {
            return true
        }
        let stripped = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        return stripped == "chrome://newtab"
            || stripped == "chrome://new-tab-page"
            || stripped == "helium://newtab"
            || stripped == "helium://new-tab-page"
    }

    /// Prevents echoing host-initiated tab mutations back into Chromium.
    public var isSyncingFromHost: Bool = false

    public init(hostAPI: SafariumHostAPI) {
        self.hostAPI = hostAPI
        super.init()
    }

    // MARK: - Mapping Helpers

    public func handle(forTabId tabId: SafariumTabId) -> BrowserTabHandle? {
        tabIdToHandle[tabId]
    }

    public func tabId(for handle: BrowserTabHandle) -> SafariumTabId? {
        handleToTabId[handle]
    }

    public func browserId(forTabId tabId: SafariumTabId) -> SafariumBrowserId? {
        tabIdToBrowserId[tabId]
    }

    @discardableResult
    public func registerHostTab(
        browserId: SafariumBrowserId,
        tabId: SafariumTabId,
        initialURL: String
    ) -> (handle: BrowserTabHandle, view: NativeViewportAnchorView) {
        if let existing = tabIdToHandle[tabId], let view = anchorViews[existing] {
            tabIdToBrowserId[tabId] = browserId
            view.browserId = browserId
            return (existing, view)
        }

        let handle = BrowserTabHandle()
        handleToTabId[handle] = tabId
        tabIdToHandle[tabId] = handle
        tabIdToBrowserId[tabId] = browserId

        let view = NativeViewportAnchorView(
            frame: CGRect(x: 0, y: 0, width: 1200, height: 800),
            tabHandle: handle,
            browserId: browserId
        )
        view.onViewportChanged = { [weak self] bId, rect, visible in
            self?.forwardViewportRect(browserId: bId, rect: rect, visible: visible)
        }
        anchorViews[handle] = view

        tabStates[handle] = BrowserNavigationState(
            urlString: initialURL,
            title: "",
            isLoading: !initialURL.isEmpty && initialURL != "about:blank",
            loadingProgress: 0.0,
            canGoBack: false,
            canGoForward: false,
            isHTTPS: initialURL.lowercased().hasPrefix("https://"),
            certificate: nil,
            faviconURL: nil,
            isAudioPlaying: false,
            isMuted: false,
            zoomFactor: 1.0
        )
        if !Self.isNativeNewTabURL(initialURL) {
            hasCommittedRealURLByHandle.insert(handle)
        }
        return (handle, view)
    }

    public func isTabReadyToRevealViewport(_ handle: BrowserTabHandle) -> Bool {
        if hasCommittedRealURLByHandle.contains(handle) {
            return true
        }
        if let state = tabStates[handle],
           !Self.isNativeNewTabURL(state.urlString),
           !state.isLoading
        {
            return true
        }
        return false
    }

    public func unregisterHostTab(tabId: SafariumTabId) -> BrowserTabHandle? {
        guard let handle = tabIdToHandle.removeValue(forKey: tabId) else { return nil }
        handleToTabId.removeValue(forKey: handle)
        if let bId = tabIdToBrowserId.removeValue(forKey: tabId),
           activeHostTabIdByBrowser[bId] == tabId
        {
            activeHostTabIdByBrowser.removeValue(forKey: bId)
        }
        tabStates.removeValue(forKey: handle)
        pendingNavigationURLByHandle.removeValue(forKey: handle)
        hasCommittedRealURLByHandle.remove(handle)
        anchorViews.removeValue(forKey: handle)
        return handle
    }

    public func setViewportForceHidden(_ hidden: Bool, for browserId: SafariumBrowserId) {
        if hidden {
            let wasHidden = viewportOverrideHiddenBrowsers.contains(browserId)
            viewportOverrideHiddenBrowsers.insert(browserId)
            if !wasHidden || lastViewportByBrowser[browserId]?.visible != false {
                scheduleViewportUpdate(browserId: browserId, rect: .zero, visible: false)
            }
        } else {
            viewportOverrideHiddenBrowsers.remove(browserId)
            var foundAttachedAnchor = false
            for view in anchorViews.values
                where view.browserId == browserId
                && view.window != nil
                && !view.isHidden
                && !view.isHiddenOrHasHiddenAncestor
                && view.bounds.width > 1
                && view.bounds.height > 1
            {
                foundAttachedAnchor = true
                view.reportViewportIfNeeded(force: true)
            }
            if !foundAttachedAnchor, let cached = lastKnownValidRectByBrowser[browserId], cached.width > 1, cached.height > 1 {
                scheduleViewportUpdate(browserId: browserId, rect: cached, visible: true)
            }
        }
    }

    public func currentAnchorViewportRect(for browserId: SafariumBrowserId) -> CGRect? {
        for anchor in anchorViews.values
            where anchor.browserId == browserId
            && anchor.window != nil
            && !anchor.isHidden
            && !anchor.isHiddenOrHasHiddenAncestor
            && anchor.bounds.width > 1
            && anchor.bounds.height > 1
        {
            guard let content = anchor.window?.contentView else { continue }
            let rectInContent = anchor.convert(anchor.bounds, to: content)
            let contentHeight = content.bounds.height
            let topLeftY = content.isFlipped ? rectInContent.origin.y : (contentHeight - rectInContent.maxY)
            let dipRect = CGRect(
                x: rectInContent.origin.x,
                y: topLeftY,
                width: rectInContent.width,
                height: rectInContent.height
            )
            if dipRect.width > 1 && dipRect.height > 1 {
                return dipRect
            }
        }
        return nil
    }

    public func pushFallbackViewportRect(
        _ rect: CGRect,
        visible: Bool,
        for browserId: SafariumBrowserId,
        force: Bool = false
    ) {
        if rect.width > 1 && rect.height > 1 {
            lastKnownValidRectByBrowser[browserId] = rect
        }
        let effectiveVisible = visible && !viewportOverrideHiddenBrowsers.contains(browserId)
        scheduleViewportUpdate(browserId: browserId, rect: rect, visible: effectiveVisible, force: force)
    }

    private func forwardViewportRect(browserId: SafariumBrowserId, rect: CGRect, visible: Bool) {
        if rect.width > 1 && rect.height > 1 {
            lastKnownValidRectByBrowser[browserId] = rect
        }
        onViewportChanged?(browserId, rect, visible)
        let effectiveVisible = visible && !viewportOverrideHiddenBrowsers.contains(browserId)
        scheduleViewportUpdate(browserId: browserId, rect: rect, visible: effectiveVisible, force: false)
    }

    /// Coalesces & dispatches `set_viewport_rect` on the next main-queue turn so Chromium's
    /// synchronous `DeprecatedLayoutImmediately()` never re-enters SwiftUI's AttributeGraph pass.
    private func scheduleViewportUpdate(
        browserId: SafariumBrowserId,
        rect: CGRect,
        visible: Bool,
        force: Bool = false
    ) {
        guard browserId != 0 else { return }
        if !force,
           let prev = lastViewportByBrowser[browserId],
           prev.visible == visible,
           abs(prev.rect.origin.x - rect.origin.x) < 0.5,
           abs(prev.rect.origin.y - rect.origin.y) < 0.5,
           abs(prev.rect.size.width - rect.size.width) < 0.5,
           abs(prev.rect.size.height - rect.size.height) < 0.5
        {
            return
        }
        pendingViewportByBrowser[browserId] = (rect, visible)
        guard !viewportFlushScheduled else { return }
        viewportFlushScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.viewportFlushScheduled = false
            let batch = self.pendingViewportByBrowser
            self.pendingViewportByBrowser.removeAll()
            for (bId, item) in batch {
                self.lastViewportByBrowser[bId] = item
                self.hostAPI.set_viewport_rect?(
                    bId,
                    Double(item.rect.origin.x),
                    Double(item.rect.origin.y),
                    Double(item.rect.size.width),
                    Double(item.rect.size.height),
                    item.visible
                )
            }
        }
    }

    // MARK: - Lifecycle

    public func initialize(configuration: BrowserEngineConfiguration) throws {
        isInitialized = true
        overlayScrollbarsEnabled = configuration.injectOverlayScrollbars
        trackerBlockingEnabled = configuration.blockTrackersAndAds
        httpsOnlyEnabled = configuration.httpsOnlyMode

        updateColorScheme(configuration.colorScheme)
        if let ua = configuration.userAgent, !ua.isEmpty {
            updateUserAgent(ua)
        }
        setDownloadsDirectory(configuration.downloadsDirectory)
    }

    public func shutdown() {
        isInitialized = false
        handleToTabId.removeAll()
        tabIdToHandle.removeAll()
        tabIdToBrowserId.removeAll()
        tabStates.removeAll()
        pendingNavigationURLByHandle.removeAll()
        hasCommittedRealURLByHandle.removeAll()
        anchorViews.removeAll()
        extensionsByBrowser.removeAll()
    }

    // MARK: - Multi-Tab Management

    public func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let targetBrowser = activeBrowserId
        let startURL = (initialURL?.isEmpty == false) ? initialURL! : "about:blank"

        var createdTabId: SafariumTabId = 0
        if targetBrowser != 0, let createFn = hostAPI.create_tab {
            isCreatingEngineTabFromSwift = true
            defer { isCreatingEngineTabFromSwift = false }
            createdTabId = startURL.withCString { cURL in
                createFn(targetBrowser, cURL, true, -1)
            }
        }

        if createdTabId != 0 {
            let pair = registerHostTab(browserId: targetBrowser, tabId: createdTabId, initialURL: startURL)
            pair.view.frame = frame.width > 1 && frame.height > 1 ? frame : CGRect(x: 0, y: 0, width: 1200, height: 800)
            return (pair.handle, pair.view)
        }

        // Detached placeholder fallback before a native BrowserId is bound
        let handle = BrowserTabHandle()
        let view = NativeViewportAnchorView(
            frame: frame.width > 1 && frame.height > 1 ? frame : CGRect(x: 0, y: 0, width: 1200, height: 800),
            tabHandle: handle,
            browserId: targetBrowser
        )
        view.onViewportChanged = { [weak self] bId, rect, visible in
            self?.forwardViewportRect(browserId: bId, rect: rect, visible: visible)
        }
        anchorViews[handle] = view
        tabStates[handle] = BrowserNavigationState(urlString: startURL)
        return (handle, view)
    }

    public func destroyTab(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else {
            anchorViews.removeValue(forKey: tab)
            tabStates.removeValue(forKey: tab)
            return
        }
        let bId = tabIdToBrowserId[tabId] ?? activeBrowserId
        handleToTabId.removeValue(forKey: tab)
        tabIdToHandle.removeValue(forKey: tabId)
        tabIdToBrowserId.removeValue(forKey: tabId)
        tabStates.removeValue(forKey: tab)
        anchorViews.removeValue(forKey: tab)

        if !isSyncingFromHost, bId != 0 {
            hostAPI.close_tab?(bId, tabId)
        }
    }

    public func view(for tab: BrowserTabHandle) -> NSView? {
        anchorViews[tab]
    }

    public func showTab(_ tab: BrowserTabHandle) {
        if let view = anchorViews[tab] {
            view.isHidden = false
            if view.window != nil && hasCommittedRealURLByHandle.contains(tab) {
                view.reportViewportIfNeeded(force: true)
            }
        }
        guard !isSyncingFromHost, let tabId = handleToTabId[tab] else { return }
        let bId = tabIdToBrowserId[tabId] ?? activeBrowserId
        guard bId != 0 else { return }
        // Never re-enter Chromium's TabStripModel::ActivateTab synchronously (avoids CHECK SIGABRT)
        // and skip redundant activation when Chromium already has this tab active.
        if activeHostTabIdByBrowser[bId] != tabId {
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      !self.isSyncingFromHost,
                      self.handleToTabId[tab] == tabId,
                      self.activeHostTabIdByBrowser[bId] != tabId
                else { return }
                self.activeHostTabIdByBrowser[bId] = tabId
                self.hostAPI.select_tab?(bId, tabId)
            }
        }
        onActiveWebpageNavigation?(bId)
    }

    public func hideTab(_ tab: BrowserTabHandle) {
        if let view = anchorViews[tab] {
            view.isHidden = true
        }
    }

    public func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {
        guard let view = anchorViews[tab], size.width > 0, size.height > 0 else { return }
        if abs(view.frame.size.width - size.width) >= 0.5 || abs(view.frame.size.height - size.height) >= 0.5 {
            view.setFrameSize(size)
        }
        view.reportViewportIfNeeded(force: false)
    }

    public func focusTab(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        let bId = tabIdToBrowserId[tabId] ?? activeBrowserId
        if bId != 0 {
            hostAPI.focus_tab?(bId, tabId)
        }
    }

    // MARK: - Navigation

    public func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        guard let tabId = handleToTabId[tab] else { return }
        let bId = tabIdToBrowserId[tabId] ?? activeBrowserId
        if !Self.isNativeNewTabURL(urlString) {
            pendingNavigationURLByHandle[tab] = (urlString, Date())
            if var state = tabStates[tab] {
                state.urlString = urlString
                state.isLoading = true
                tabStates[tab] = state
            }
            // Only reveal viewport immediately if this tab has ALREADY committed a real non-newtab URL.
            // If it's leaving Start Page (underlying Chromium tab is still on chrome://newtab/),
            // keep multi_contents_view hidden until Chromium commits the real URL so Chrome's NTP never flashes!
            if bId != 0 && hasCommittedRealURLByHandle.contains(tab) {
                viewportOverrideHiddenBrowsers.remove(bId)
                onActiveWebpageNavigation?(bId)
            }
        } else {
            pendingNavigationURLByHandle.removeValue(forKey: tab)
            hasCommittedRealURLByHandle.remove(tab)
            if bId != 0 {
                onActiveWebpageNavigation?(bId)
            }
        }
        urlString.withCString { cURL in
            hostAPI.navigate?(tabId, cURL)
        }
    }

    public func goBack(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.go_back?(tabId)
    }

    public func goForward(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.go_forward?(tabId)
    }

    public func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.reload?(tabId, ignoreCache)
    }

    public func stopLoading(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.stop_loading?(tabId)
    }

    public func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? {
        tabStates[tab]
    }

    public func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry] {
        guard let tabId = handleToTabId[tab], let getHistory = hostAPI.get_navigation_history else {
            return []
        }
        let box = HistoryCollectorBox()
        let rawCtx = Unmanaged.passUnretained(box).toOpaque()
        getHistory(tabId, { ctx, itemsPtr, count in
            guard let ctx, let itemsPtr, count > 0 else { return }
            let collector = Unmanaged<HistoryCollectorBox>.fromOpaque(ctx).takeUnretainedValue()
            let buffer = UnsafeBufferPointer(start: itemsPtr, count: count)
            for item in buffer {
                let title = item.title.map { String(cString: $0) } ?? ""
                let url = item.url.map { String(cString: $0) } ?? ""
                collector.entries.append(
                    BrowserHistoryEntry(
                        id: Int(item.index),
                        title: title,
                        urlString: url,
                        isCurrent: item.is_current
                    )
                )
            }
        }, rawCtx)
        return box.entries
    }

    // MARK: - Audio & Zoom

    public func setMuted(_ muted: Bool, for tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.set_muted?(tabId, muted)
        if var state = tabStates[tab] {
            state.isMuted = muted
            tabStates[tab] = state
            delegate?.engine(self, didUpdateNavigationState: state, for: tab)
        }
    }

    public func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.set_zoom_factor?(tabId, factor)
    }

    public func zoomIn(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.zoom_in?(tabId)
    }

    public func zoomOut(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.zoom_out?(tabId)
    }

    public func resetZoom(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.reset_zoom?(tabId)
    }

    // MARK: - Find-in-Page

    public func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) {
        guard let tabId = handleToTabId[tab] else { return }
        text.withCString { cText in
            hostAPI.find_in_page?(tabId, cText, forward, matchCase, findNext)
        }
    }

    public func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.stop_finding?(tabId, clearSelection)
    }

    // MARK: - Developer & Page Actions

    public func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?) {
        guard let tabId = handleToTabId[tab] else { return }
        if let pt = inspectPoint {
            hostAPI.open_devtools?(tabId, Int32(pt.x), Int32(pt.y), true)
        } else {
            hostAPI.open_devtools?(tabId, 0, 0, false)
        }
    }

    public func closeDevTools(for tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.close_devtools?(tabId)
    }

    public func printPage(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.print_page?(tabId)
    }

    public func viewSource(_ tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        hostAPI.view_source?(tabId)
    }

    public func executeJavaScript(_ script: String, in tab: BrowserTabHandle) {
        guard let tabId = handleToTabId[tab] else { return }
        script.withCString { cScript in
            hostAPI.execute_javascript?(tabId, cScript)
        }
    }

    public func cancelDownload(id: Int) {
        hostAPI.cancel_download?(SafariumDownloadId(id))
    }

    public func revealDownload(id: Int) {
        hostAPI.reveal_download?(SafariumDownloadId(id))
    }

    // MARK: - Settings & Runtime Hooks

    public func updateUserAgent(_ userAgent: String?) {
        if let ua = userAgent, !ua.isEmpty {
            ua.withCString { cUA in
                hostAPI.set_user_agent?(cUA)
            }
        } else {
            hostAPI.set_user_agent?(nil)
        }
    }

    public func updateColorScheme(_ scheme: BrowserColorScheme) {
        let mapped: SafariumColorScheme
        switch scheme {
        case .system: mapped = SAFARIUM_COLOR_SCHEME_SYSTEM
        case .light: mapped = SAFARIUM_COLOR_SCHEME_LIGHT
        case .dark: mapped = SAFARIUM_COLOR_SCHEME_DARK
        }
        hostAPI.set_color_scheme?(mapped)
    }

    public func setOverlayScrollbarsEnabled(_ enabled: Bool) {
        overlayScrollbarsEnabled = enabled
        // Native Chromium 159 enforces true macOS Overlay Scrollbars (0px layout width, auto-hiding)
        // at the engine level; never inject post-load ::-webkit-scrollbar CSS that squeezes page width.
    }

    public func setTrackerBlockingEnabled(_ enabled: Bool) {
        trackerBlockingEnabled = enabled
    }

    public func setHTTPSOnlyEnabled(_ enabled: Bool) {
        httpsOnlyEnabled = enabled
    }

    public func setDownloadsDirectory(_ url: URL) {
        url.path.withCString { cPath in
            hostAPI.set_downloads_directory?(cPath)
        }
    }

    public func setExtensionDirectories(_ directories: [String]) {
        guard activeBrowserId != 0, let loadFn = hostAPI.load_unpacked_extension else { return }
        for dir in directories where !dir.isEmpty {
            dir.withCString { cDir in
                loadFn(activeBrowserId, cDir)
            }
        }
    }

    public func loadedExtensions() -> [BrowserExtensionInfo] {
        let items = extensionsByBrowser[activeBrowserId]
            ?? extensionsByBrowser.values.first
            ?? []
        return items.map { ext in
            BrowserExtensionInfo(
                id: ext.id,
                name: ext.name,
                version: ext.version,
                description: ext.description,
                directoryPath: ext.id,
                isEnabled: ext.isEnabled,
                isLoaded: true
            )
        }
    }

    public func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        guard let clearFn = hostAPI.clear_browsing_data else {
            completion?()
            return
        }
        let box = VoidCallbackBox(completion ?? {})
        let rawCtx = Unmanaged.passRetained(box).toOpaque()
        clearFn(cache, cookies, { ctx in
            guard let ctx else { return }
            let box = Unmanaged<VoidCallbackBox>.fromOpaque(ctx).takeRetainedValue()
            MainActor.assumeIsolated {
                box.handler()
            }
        }, rawCtx)
    }

    public func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        guard let fetchFn = hostAPI.fetch_url else {
            completion(nil)
            return
        }
        let box = FetchCallbackBox(completion)
        let rawCtx = Unmanaged.passRetained(box).toOpaque()
        urlString.withCString { cURL in
            fetchFn(cURL, { ctx, bodyBytes, bodyLen, statusCode in
                guard let ctx else { return }
                let box = Unmanaged<FetchCallbackBox>.fromOpaque(ctx).takeRetainedValue()
                let data: Data? = (bodyBytes != nil && bodyLen > 0 && (200..<300).contains(Int(statusCode)))
                    ? Data(bytes: bodyBytes!, count: bodyLen)
                    : nil
                MainActor.assumeIsolated {
                    box.handler(data)
                }
            }, rawCtx)
        }
    }

    public func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        guard let tabId = handleToTabId[tab], let snapFn = hostAPI.capture_snapshot else {
            completion(nil)
            return
        }
        let box = SnapshotCallbackBox(completion)
        let rawCtx = Unmanaged.passRetained(box).toOpaque()
        snapFn(tabId, { ctx, pngBytes, pngLen in
            guard let ctx else { return }
            let box = Unmanaged<SnapshotCallbackBox>.fromOpaque(ctx).takeRetainedValue()
            let image: NSImage? = (pngBytes != nil && pngLen > 0)
                ? NSImage(data: Data(bytes: pngBytes!, count: pngLen))
                : nil
            MainActor.assumeIsolated {
                box.handler(image)
            }
        }, rawCtx)
    }

    // MARK: - Real Chrome Extensions API (chrome.action Popups + Chrome Web Store)

    public func toolbarExtensions(for browserId: SafariumBrowserId) -> [NativeChromeExtensionAction] {
        extensionsByBrowser[browserId] ?? []
    }

    public func refreshExtensions(for browserId: SafariumBrowserId) {
        guard browserId != 0 else { return }
        hostAPI.refresh_extensions?(browserId)
    }

    public func triggerExtensionAction(
        browserId: SafariumBrowserId,
        extensionId: String,
        anchorRectInWindowTopLeft: CGRect
    ) {
        guard browserId != 0 else { return }
        extensionId.withCString { cId in
            hostAPI.trigger_extension_action?(
                browserId,
                cId,
                Double(anchorRectInWindowTopLeft.origin.x),
                Double(anchorRectInWindowTopLeft.origin.y),
                Double(anchorRectInWindowTopLeft.size.width),
                Double(anchorRectInWindowTopLeft.size.height)
            )
        }
    }

    public func openChromeWebStore(in browserId: SafariumBrowserId) {
        let target = browserId != 0 ? browserId : activeBrowserId
        guard target != 0 else { return }
        hostAPI.open_chrome_web_store?(target)
    }

    public func openExtensionsPage(in browserId: SafariumBrowserId) {
        let target = browserId != 0 ? browserId : activeBrowserId
        guard target != 0 else { return }
        hostAPI.open_extensions_page?(target)
    }

    public func setExtensionEnabled(_ enabled: Bool, extensionId: String, in browserId: SafariumBrowserId) {
        let target = browserId != 0 ? browserId : activeBrowserId
        guard target != 0 else { return }
        extensionId.withCString { cId in
            hostAPI.set_extension_enabled?(target, cId, enabled)
        }
    }

    public func uninstallExtension(extensionId: String, in browserId: SafariumBrowserId) {
        let target = browserId != 0 ? browserId : activeBrowserId
        guard target != 0 else { return }
        extensionId.withCString { cId in
            hostAPI.uninstall_extension?(target, cId)
        }
    }

    // MARK: - Host -> Swift Callback Receivers (Invoked from SafariumUIEntryPoint)

    public func handleEngineReady(_ info: SafariumEngineInfo) {
        let name = info.engine_name.map { String(cString: $0) } ?? "Chromium 159 (Native //chrome)"
        let version = info.chromium_version.map { String(cString: $0) } ?? "159.0.8154.112"
        capabilities = BrowserEngineCapabilities(
            engineName: name,
            chromiumVersion: version,
            cefVersion: info.is_widevine_enabled ? "Native //chrome + Widevine" : "Native //chrome",
            isGPUAccelerated: info.is_gpu_accelerated,
            isSmoothScroll200HzEnabled: true,
            isChromeRuntime: true
        )
        isInitialized = true
        delegate?.engine(self, didFinishInitialSetup: capabilities)
    }

    public func handleTabNavigationStateChanged(browserId: SafariumBrowserId, state: SafariumTabState) {
        let rawURL = state.url.map { String(cString: $0) } ?? ""
        let isStart = Self.isNativeNewTabURL(rawURL)
        let urlStr = isStart ? SafariumURL.startPage : rawURL
        let handle = tabIdToHandle[state.tab_id] ?? registerHostTab(browserId: browserId, tabId: state.tab_id, initialURL: urlStr).handle

        // Guard against transient chrome://newtab/ callbacks arriving while a user-initiated
        // navigation (e.g. Cmd+L -> chrome://extensions or http://...) is pending commit.
        if isStart, let pending = pendingNavigationURLByHandle[handle] {
            if Date().timeIntervalSince(pending.timestamp) < 5.0 {
                return
            } else {
                pendingNavigationURLByHandle.removeValue(forKey: handle)
            }
        }
        if !isStart {
            pendingNavigationURLByHandle.removeValue(forKey: handle)
            hasCommittedRealURLByHandle.insert(handle)
        } else {
            hasCommittedRealURLByHandle.remove(handle)
        }

        var titleStr = isStart ? "起始页" : (state.title.map { String(cString: $0) } ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !isStart && titleStr.isEmpty {
            let lower = urlStr.lowercased()
            if lower.hasPrefix("chrome://extensions") {
                titleStr = "扩展程序"
            } else if !state.is_loading {
                titleStr = SafariumURL.displayDomain(for: urlStr)
            }
        }

        let certInfo: BrowserCertificateInfo? = (!isStart && state.is_https) ? BrowserCertificateInfo(
            isSecure: !state.cert_has_errors,
            subjectName: state.cert_subject.map { String(cString: $0) } ?? "",
            issuerName: state.cert_issuer.map { String(cString: $0) } ?? "",
            validFrom: state.cert_valid_from_epoch > 0 ? Date(timeIntervalSince1970: state.cert_valid_from_epoch) : nil,
            validUntil: state.cert_valid_until_epoch > 0 ? Date(timeIntervalSince1970: state.cert_valid_until_epoch) : nil,
            hasErrors: state.cert_has_errors,
            statusDescription: state.cert_status.map { String(cString: $0) } ?? ""
        ) : nil

        let navState = BrowserNavigationState(
            urlString: urlStr,
            title: titleStr,
            isLoading: isStart ? false : state.is_loading,
            loadingProgress: isStart ? 0.0 : state.loading_progress,
            canGoBack: isStart ? false : state.can_go_back,
            canGoForward: isStart ? false : state.can_go_forward,
            isHTTPS: isStart ? false : state.is_https,
            certificate: certInfo,
            faviconURL: isStart ? nil : state.favicon_url.map { String(cString: $0) },
            isAudioPlaying: state.is_audio_playing,
            isMuted: state.is_muted,
            zoomFactor: state.zoom_factor > 0 ? state.zoom_factor : 1.0
        )

        tabStates[handle] = navState
        delegate?.engine(self, didUpdateNavigationState: navState, for: handle)

        // Ensure viewport is unhidden as soon as a real webpage navigation commits
        if !isStart {
            onActiveWebpageNavigation?(browserId)
        }
    }

    public func handleTabFaviconUpdated(tabId: SafariumTabId, faviconURL: String?, pngData: Data?) {
        guard let handle = tabIdToHandle[tabId] else { return }
        let image = pngData.flatMap { NSImage(data: $0) }
        if var state = tabStates[handle], let faviconURL {
            state.faviconURL = faviconURL
            tabStates[handle] = state
        }
        delegate?.engine(self, didUpdateFavicon: image, url: faviconURL, for: handle)
    }

    public func handleTabHoverURL(tabId: SafariumTabId, url: String?) {
        guard let handle = tabIdToHandle[tabId] else { return }
        let trimmed = (url?.isEmpty == false) ? url : nil
        delegate?.engine(self, didHoverURL: trimmed, for: handle)
    }

    public func handleTabWebContentsFocused(tabId: SafariumTabId) {
        guard let handle = tabIdToHandle[tabId] else { return }
        delegate?.engine(self, didFocusTab: handle)
        NotificationCenter.default.post(
            name: .safariumWebViewDidReceiveFocus,
            object: self,
            userInfo: ["tabId": handle.id.uuidString]
        )
    }

    public func handleFindResult(tabId: SafariumTabId, activeMatch: Int, matchCount: Int, isFinal: Bool) {
        guard let handle = tabIdToHandle[tabId] else { return }
        let result = BrowserFindResult(
            tabHandle: handle,
            activeMatchOrdinal: activeMatch,
            matchCount: matchCount,
            isFinalUpdate: isFinal
        )
        delegate?.engine(self, didUpdateFindResult: result)
    }

    public func handleExtensionsChanged(browserId: SafariumBrowserId, items: [NativeChromeExtensionAction]) {
        extensionsByBrowser[browserId] = items
        onExtensionsUpdated?(browserId, items)
    }

    public func handleDownloadUpdated(_ info: SafariumDownloadInfo) {
        let mappedState: BrowserDownloadState
        switch info.state {
        case SAFARIUM_DOWNLOAD_IN_PROGRESS: mappedState = .inProgress
        case SAFARIUM_DOWNLOAD_COMPLETED: mappedState = .completed
        case SAFARIUM_DOWNLOAD_CANCELED: mappedState = .canceled
        case SAFARIUM_DOWNLOAD_INTERRUPTED: mappedState = .interrupted
        default: mappedState = .inProgress
        }

        let event = BrowserDownloadEvent(
            id: Int(info.download_id),
            urlString: info.url.map { String(cString: $0) } ?? "",
            suggestedFilename: info.suggested_filename.map { String(cString: $0) } ?? "",
            fullPath: info.full_path.map { String(cString: $0) } ?? "",
            mimeType: info.mime_type.map { String(cString: $0) } ?? "",
            totalBytes: info.total_bytes,
            receivedBytes: info.received_bytes,
            percentComplete: Int(info.percent_complete),
            currentSpeed: info.current_speed,
            state: mappedState
        )
        delegate?.engine(self, didUpdateDownload: event)
    }

    private static func overlayScrollbarScript(enabled: Bool) -> String {
        if !enabled {
            return "(function(){var el=document.getElementById('__safarium_overlay_scrollbars__');if(el)el.remove();})();"
        }
        return "(function(){var id='__safarium_overlay_scrollbars__';var s=document.getElementById(id);if(!s){s=document.createElement('style');s.id=id;}s.textContent='html,body{scrollbar-width:auto !important;scrollbar-color:auto !important;}::-webkit-scrollbar{width:11px !important;height:11px !important;background:transparent !important;}::-webkit-scrollbar-track{background:transparent !important;}::-webkit-scrollbar-corner{background:transparent !important;}::-webkit-scrollbar-thumb{background-color:rgba(128,128,128,0.52) !important;border-radius:999px !important;border:2px solid transparent !important;background-clip:content-box !important;min-height:36px !important;}::-webkit-scrollbar-thumb:hover{background-color:rgba(128,128,128,0.78) !important;}@media(prefers-color-scheme:dark){::-webkit-scrollbar-thumb{background-color:rgba(160,160,160,0.48) !important;}::-webkit-scrollbar-thumb:hover{background-color:rgba(185,185,185,0.75) !important;}}';var t=document.head||document.documentElement;if(t&&s.parentNode!==t){t.appendChild(s);}})();"
    }
}
#endif
