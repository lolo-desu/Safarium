import AppKit
import Foundation

/// Swift implementation of `BrowserEngineProtocol` backed by the Objective-C++
/// Chromium Embedded Framework (CEF 156) bridge (`CEFBridgeEngine`).
@MainActor
public final class CEFEngineAdapter: NSObject, BrowserEngineProtocol {
    public static let shared = CEFEngineAdapter()

    public weak var delegate: (any BrowserEngineDelegate)?

    private let bridge: CEFBridgeEngine
    private var tabHandlesByString: [String: BrowserTabHandle] = [:]
    private var tabStates: [BrowserTabHandle: BrowserNavigationState] = [:]
    private var extensionPaths: [String] = []
    private var isEngineStarted = false

    public var isInitialized: Bool {
        isEngineStarted && bridge.isInitialized
    }

    public var capabilities: BrowserEngineCapabilities {
        BrowserEngineCapabilities(
            engineName: "Chromium / CEF",
            chromiumVersion: bridge.chromiumVersion,
            cefVersion: bridge.cefVersion,
            isGPUAccelerated: bridge.isGPUAccelerated,
            isSmoothScroll200HzEnabled: bridge.isSmoothScrollEnabled,
            isChromeRuntime: bridge.isChromeRuntime
        )
    }

    public override init() {
        self.bridge = CEFBridgeEngine.shared()
        super.init()
        self.bridge.delegate = self
    }

    // MARK: - Lifecycle

    public func initialize(configuration: BrowserEngineConfiguration) throws {
        if isInitialized { return }
        extensionPaths = configuration.extensionDirectories
        bridge.delegate = self
        try bridge.initialize(
            withProfilePath: configuration.profileDirectory.path,
            downloadsPath: configuration.downloadsDirectory.path,
            userAgent: configuration.userAgent,
            colorScheme: Self.mapColorScheme(configuration.colorScheme),
            injectOverlayScrollbars: configuration.injectOverlayScrollbars,
            blockTrackers: configuration.blockTrackersAndAds,
            httpsOnly: configuration.httpsOnlyMode,
            extensionDirectories: configuration.extensionDirectories,
            smoothScrolling: configuration.enableSmoothScrolling,
            hardwareGPU: configuration.enableHardwareGPU
        )
        isEngineStarted = true
    }

    public func shutdown() {
        guard isEngineStarted else { return }
        isEngineStarted = false
        tabHandlesByString.removeAll()
        tabStates.removeAll()
        bridge.shutdown()
    }

    // MARK: - Multi-Tab Management

    public func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let tabId = handle.id.uuidString
        tabHandlesByString[tabId] = handle

        let initialState = BrowserNavigationState(
            urlString: initialURL ?? "",
            title: "",
            isLoading: (initialURL != nil && !(initialURL?.isEmpty ?? true)),
            loadingProgress: 0.0,
            canGoBack: false,
            canGoForward: false,
            isHTTPS: initialURL?.lowercased().hasPrefix("https://") ?? false,
            certificate: nil,
            faviconURL: nil,
            isAudioPlaying: false,
            isMuted: false,
            zoomFactor: 1.0
        )
        tabStates[handle] = initialState

        let hostView = bridge.createTab(
            withId: tabId,
            initialURL: initialURL,
            isPrivate: isPrivate,
            frame: frame
        )
        return (handle, hostView)
    }

    public func destroyTab(_ tab: BrowserTabHandle) {
        let tabId = tab.id.uuidString
        bridge.destroyTab(withId: tabId)
        tabHandlesByString.removeValue(forKey: tabId)
        tabStates.removeValue(forKey: tab)
    }

    public func view(for tab: BrowserTabHandle) -> NSView? {
        bridge.view(forTabId: tab.id.uuidString)
    }

    public func showTab(_ tab: BrowserTabHandle) {
        bridge.showTab(withId: tab.id.uuidString)
    }

    public func hideTab(_ tab: BrowserTabHandle) {
        bridge.hideTab(withId: tab.id.uuidString)
    }

    public func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {
        bridge.resizeTab(withId: tab.id.uuidString, size: size)
    }

    public func focusTab(_ tab: BrowserTabHandle) {
        bridge.focusTab(withId: tab.id.uuidString)
    }

    // MARK: - Navigation

    public func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        bridge.navigateTab(withId: tab.id.uuidString, toURL: urlString)
    }

    public func goBack(_ tab: BrowserTabHandle) {
        bridge.goBackTab(withId: tab.id.uuidString)
    }

    public func goForward(_ tab: BrowserTabHandle) {
        bridge.goForwardTab(withId: tab.id.uuidString)
    }

    public func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {
        bridge.reloadTab(withId: tab.id.uuidString, ignoreCache: ignoreCache)
    }

    public func stopLoading(_ tab: BrowserTabHandle) {
        bridge.stopLoadingTab(withId: tab.id.uuidString)
    }

    public func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? {
        tabStates[tab]
    }

    public func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry] {
        let rawEntries = bridge.navigationHistoryForTab(withId: tab.id.uuidString)
        return rawEntries.enumerated().map { idx, dict in
            BrowserHistoryEntry(
                id: (dict["index"] as? Int) ?? idx,
                title: (dict["title"] as? String) ?? "",
                urlString: (dict["url"] as? String) ?? "",
                isCurrent: (dict["isCurrent"] as? Bool) ?? false
            )
        }
    }

    // MARK: - Audio & Zoom

    public func setMuted(_ muted: Bool, for tab: BrowserTabHandle) {
        bridge.setMuted(muted, forTabWithId: tab.id.uuidString)
        if var state = tabStates[tab] {
            state.isMuted = muted
            tabStates[tab] = state
            delegate?.engine(self, didUpdateNavigationState: state, for: tab)
        }
    }

    public func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle) {
        bridge.setZoomFactor(factor, forTabWithId: tab.id.uuidString)
    }

    public func zoomIn(_ tab: BrowserTabHandle) {
        bridge.zoomInTab(withId: tab.id.uuidString)
    }

    public func zoomOut(_ tab: BrowserTabHandle) {
        bridge.zoomOutTab(withId: tab.id.uuidString)
    }

    public func resetZoom(_ tab: BrowserTabHandle) {
        bridge.resetZoomTab(withId: tab.id.uuidString)
    }

    // MARK: - Find in Page

    public func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) {
        bridge.findInTab(withId: tab.id.uuidString, text: text, forward: forward, matchCase: matchCase, findNext: findNext)
    }

    public func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) {
        bridge.stopFindingInTab(withId: tab.id.uuidString, clearSelection: clearSelection)
    }

    // MARK: - DevTools & Page Actions

    public func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?) {
        if let pt = inspectPoint {
            bridge.openDevToolsForTab(withId: tab.id.uuidString, inspectX: Int(pt.x), inspectY: Int(pt.y), hasInspectPoint: true)
        } else {
            bridge.openDevToolsForTab(withId: tab.id.uuidString, inspectX: 0, inspectY: 0, hasInspectPoint: false)
        }
    }

    public func closeDevTools(for tab: BrowserTabHandle) {
        bridge.closeDevToolsForTab(withId: tab.id.uuidString)
    }

    public func printPage(_ tab: BrowserTabHandle) {
        bridge.printTab(withId: tab.id.uuidString)
    }

    public func viewSource(_ tab: BrowserTabHandle) {
        bridge.viewSourceForTab(withId: tab.id.uuidString)
    }

    public func executeJavaScript(_ script: String, in tab: BrowserTabHandle) {
        bridge.executeJavaScript(script, inTabWithId: tab.id.uuidString)
    }

    public func cancelDownload(id: Int) {
        bridge.cancelDownload(withId: id)
    }

    // MARK: - Settings Hooks

    public func updateUserAgent(_ userAgent: String?) {
        bridge.updateUserAgent(userAgent)
    }

    public func updateColorScheme(_ scheme: BrowserColorScheme) {
        bridge.update(Self.mapColorScheme(scheme))
    }

    public func setOverlayScrollbarsEnabled(_ enabled: Bool) {
        bridge.setOverlayScrollbarsEnabled(enabled)
    }

    public func setTrackerBlockingEnabled(_ enabled: Bool) {
        bridge.setTrackerBlockingEnabled(enabled)
    }

    public func setHTTPSOnlyEnabled(_ enabled: Bool) {
        bridge.setHTTPSOnlyEnabled(enabled)
    }

    public func setDownloadsDirectory(_ url: URL) {
        bridge.setDownloadsPath(url.path)
    }

    public func setExtensionDirectories(_ directories: [String]) {
        extensionPaths = directories
        bridge.setExtensionDirectories(directories)
    }

    public func loadedExtensions() -> [BrowserExtensionInfo] {
        extensionPaths.map { dirPath in
            let manifestURL = URL(fileURLWithPath: dirPath).appendingPathComponent("manifest.json")
            var name = URL(fileURLWithPath: dirPath).lastPathComponent
            var version = "1.0"
            var desc = ""
            var valid = false

            if let data = try? Data(contentsOf: manifestURL),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                valid = true
                if let n = json["name"] as? String, !n.isEmpty { name = n }
                if let v = json["version"] as? String, !v.isEmpty { version = v }
                if let d = json["description"] as? String { desc = d }
            }

            return BrowserExtensionInfo(
                id: dirPath,
                name: name,
                version: version,
                description: desc,
                directoryPath: dirPath,
                isEnabled: true,
                isLoaded: valid && isInitialized
            )
        }
    }

    public func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        bridge.clearBrowsingDataCache(cache, cookies: cookies) {
            Task { @MainActor in
                completion?()
            }
        }
    }

    public func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        bridge.fetchURL(urlString) { data, statusCode in
            Task { @MainActor in
                if let data, (200..<300).contains(statusCode) {
                    completion(data)
                } else {
                    completion(nil)
                }
            }
        }
    }

    public func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        bridge.captureSnapshotForTab(withId: tab.id.uuidString) { image in
            Task { @MainActor in
                completion(image)
            }
        }
    }

    // MARK: - Mapping Helpers

    private static func mapColorScheme(_ scheme: BrowserColorScheme) -> CEFBridgeColorScheme {
        switch scheme {
        case .system: return .system
        case .light: return .light
        case .dark: return .dark
        }
    }

    private func handle(for tabId: String) -> BrowserTabHandle? {
        if let existing = tabHandlesByString[tabId] {
            return existing
        }
        if let uuid = UUID(uuidString: tabId) {
            return BrowserTabHandle(id: uuid)
        }
        return nil
    }
}

// MARK: - CEFBridgeDelegate

extension CEFEngineAdapter: CEFBridgeDelegate {
    public nonisolated func cefBridge(
        _ engine: CEFBridgeEngine,
        didUpdateStateForTab tabId: String,
        url: String,
        title: String,
        isLoading: Bool,
        progress: Double,
        canGoBack: Bool,
        canGoForward: Bool,
        isHTTPS: Bool,
        certSubject: String,
        certIssuer: String,
        certValidFrom: Date?,
        certValidUntil: Date?,
        certHasErrors: Bool,
        certStatus: String,
        faviconURL: String?,
        isAudioPlaying: Bool,
        isMuted: Bool,
        zoomFactor: Double
    ) {
        let certInfo: BrowserCertificateInfo? = isHTTPS ? BrowserCertificateInfo(
            isSecure: !certHasErrors,
            subjectName: certSubject,
            issuerName: certIssuer,
            validFrom: certValidFrom,
            validUntil: certValidUntil,
            hasErrors: certHasErrors,
            statusDescription: certStatus
        ) : nil

        let navState = BrowserNavigationState(
            urlString: url,
            title: title,
            isLoading: isLoading,
            loadingProgress: progress,
            canGoBack: canGoBack,
            canGoForward: canGoForward,
            isHTTPS: isHTTPS,
            certificate: certInfo,
            faviconURL: faviconURL,
            isAudioPlaying: isAudioPlaying,
            isMuted: isMuted,
            zoomFactor: zoomFactor
        )

        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            self.tabStates[tab] = navState
            self.delegate?.engine(self, didUpdateNavigationState: navState, for: tab)
        }
    }

    public nonisolated func cefBridge(_ engine: CEFBridgeEngine, didUpdateFavicon image: NSImage?, url: String?, forTab tabId: String) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            if var state = self.tabStates[tab], let url {
                state.faviconURL = url
                self.tabStates[tab] = state
            }
            self.delegate?.engine(self, didUpdateFavicon: image, url: url, for: tab)
        }
    }

    public nonisolated func cefBridge(_ engine: CEFBridgeEngine, didHoverURL url: String?, forTab tabId: String) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            self.delegate?.engine(self, didHoverURL: url, for: tab)
        }
    }

    public nonisolated func cefBridge(_ engine: CEFBridgeEngine, didRequestNewTabWithURL url: String, disposition: CEFBridgePopupDisposition, fromTab sourceTabId: String?) {
        let mapped: BrowserPopupDisposition
        switch disposition {
        case .newForegroundTab: mapped = .newForegroundTab
        case .newBackgroundTab: mapped = .newBackgroundTab
        case .newWindow: mapped = .newWindow
        case .currentTab: mapped = .currentTab
        @unknown default: mapped = .newForegroundTab
        }

        MainActor.assumeIsolated {
            let sourceHandle = sourceTabId.flatMap { self.handle(for: $0) }
            self.delegate?.engine(self, didRequestNewTabWithURL: url, disposition: mapped, from: sourceHandle)
        }
    }

    public nonisolated func cefBridge(
        _ engine: CEFBridgeEngine,
        didUpdateDownloadId downloadId: Int,
        url: String,
        suggestedName: String,
        fullPath: String,
        mimeType: String,
        totalBytes: Int64,
        receivedBytes: Int64,
        percent: Int,
        speed: Int64,
        state: CEFBridgeDownloadState
    ) {
        let mappedState: BrowserDownloadState
        switch state {
        case .inProgress: mappedState = .inProgress
        case .completed: mappedState = .completed
        case .canceled: mappedState = .canceled
        case .interrupted: mappedState = .interrupted
        @unknown default: mappedState = .inProgress
        }

        let event = BrowserDownloadEvent(
            id: downloadId,
            urlString: url,
            suggestedFilename: suggestedName,
            fullPath: fullPath,
            mimeType: mimeType,
            totalBytes: totalBytes,
            receivedBytes: receivedBytes,
            percentComplete: percent,
            currentSpeed: speed,
            state: mappedState
        )

        MainActor.assumeIsolated {
            self.delegate?.engine(self, didUpdateDownload: event)
        }
    }

    public nonisolated func cefBridge(
        _ engine: CEFBridgeEngine,
        didRequestJSDialogForTab tabId: String,
        originURL: String,
        kind: CEFBridgeJSDialogKind,
        message: String,
        defaultPrompt: String,
        completion: @escaping (Bool, String?) -> Void
    ) {
        let mappedKind: BrowserJSDialogKind
        switch kind {
        case .alert: mappedKind = .alert
        case .confirm: mappedKind = .confirm
        case .prompt: mappedKind = .prompt
        case .beforeUnload: mappedKind = .beforeUnload
        @unknown default: mappedKind = .alert
        }

        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else {
                completion(false, nil)
                return
            }
            let req = BrowserJSDialogRequest(
                tabHandle: tab,
                originURL: originURL,
                kind: mappedKind,
                messageText: message,
                defaultPromptText: defaultPrompt,
                completion: { accepted, input in
                    completion(accepted, input)
                }
            )
            self.delegate?.engine(self, didRequestJSDialog: req)
        }
    }

    public nonisolated func cefBridge(
        _ engine: CEFBridgeEngine,
        didRequestHTTPAuthForTab tabId: String,
        host: String,
        port: Int,
        realm: String,
        isProxy: Bool,
        completion: @escaping (String?, String?) -> Void
    ) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else {
                completion(nil, nil)
                return
            }
            let req = BrowserHTTPAuthRequest(
                tabHandle: tab,
                host: host,
                port: port,
                realm: realm,
                isProxy: isProxy,
                completion: { username, password in
                    completion(username, password)
                }
            )
            self.delegate?.engine(self, didRequestHTTPAuth: req)
        }
    }

    public nonisolated func cefBridge(
        _ engine: CEFBridgeEngine,
        didRequestContextMenuForTab tabId: String,
        x: Double,
        y: Double,
        linkURL: String?,
        sourceURL: String?,
        pageURL: String,
        selectionText: String?,
        isEditable: Bool,
        hasImage: Bool
    ) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            let req = BrowserContextMenuRequest(
                tabHandle: tab,
                locationInView: CGPoint(x: x, y: y),
                linkURL: linkURL,
                sourceURL: sourceURL,
                pageURL: pageURL,
                selectionText: selectionText,
                isEditable: isEditable,
                hasImage: hasImage
            )
            self.delegate?.engine(self, didRequestContextMenu: req)
        }
    }

    public nonisolated func cefBridge(_ engine: CEFBridgeEngine, didUpdateFindForTab tabId: String, activeMatch: Int, matchCount: Int, finalUpdate: Bool) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            let res = BrowserFindResult(
                tabHandle: tab,
                activeMatchOrdinal: activeMatch,
                matchCount: matchCount,
                isFinalUpdate: finalUpdate
            )
            self.delegate?.engine(self, didUpdateFindResult: res)
        }
    }

    public nonisolated func cefBridge(_ engine: CEFBridgeEngine, didBlockTrackerForTab tabId: String, blockedHost: String, blockedURL: String, pageHost: String) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            let event = BrowserTrackerBlockEvent(
                tabHandle: tab,
                blockedHost: blockedHost,
                blockedURL: blockedURL,
                pageHost: pageHost
            )
            self.delegate?.engine(self, didBlockTracker: event)
        }
    }

    public nonisolated func cefBridge(_ engine: CEFBridgeEngine, didCloseTab tabId: String) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            self.tabHandlesByString.removeValue(forKey: tabId)
            self.tabStates.removeValue(forKey: tab)
            self.delegate?.engine(self, didCloseTab: tab)
        }
    }

    public nonisolated func cefBridge(_ engine: CEFBridgeEngine, didFocusTab tabId: String) {
        MainActor.assumeIsolated {
            guard let tab = self.handle(for: tabId) else { return }
            self.delegate?.engine(self, didFocusTab: tab)
        }
    }

    public nonisolated func cefBridgeDidFinishInitialSetup(_ engine: CEFBridgeEngine) {
        MainActor.assumeIsolated {
            self.delegate?.engine(self, didFinishInitialSetup: self.capabilities)
        }
    }
}
