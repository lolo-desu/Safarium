import AppKit
import Foundation

// MARK: - Core Value Types

/// Unique opaque identifier for a browser tab owned by the engine.
public struct BrowserTabHandle: Hashable, Codable, Sendable, Identifiable {
    public let id: UUID

    public init(id: UUID = UUID()) {
        self.id = id
    }
}

/// TLS/HTTPS certificate metadata for the active navigation entry.
public struct BrowserCertificateInfo: Equatable, Sendable {
    public var isSecure: Bool
    public var subjectName: String
    public var issuerName: String
    public var validFrom: Date?
    public var validUntil: Date?
    public var hasErrors: Bool
    public var statusDescription: String

    public init(
        isSecure: Bool = false,
        subjectName: String = "",
        issuerName: String = "",
        validFrom: Date? = nil,
        validUntil: Date? = nil,
        hasErrors: Bool = false,
        statusDescription: String = ""
    ) {
        self.isSecure = isSecure
        self.subjectName = subjectName
        self.issuerName = issuerName
        self.validFrom = validFrom
        self.validUntil = validUntil
        self.hasErrors = hasErrors
        self.statusDescription = statusDescription
    }
}

/// Snapshot of a tab's navigation, loading, security, audio, and zoom state.
public struct BrowserNavigationState: Equatable, Sendable {
    public var urlString: String
    public var title: String
    public var isLoading: Bool
    public var loadingProgress: Double
    public var canGoBack: Bool
    public var canGoForward: Bool
    public var isHTTPS: Bool
    public var certificate: BrowserCertificateInfo?
    public var faviconURL: String?
    public var isAudioPlaying: Bool
    public var isMuted: Bool
    public var zoomFactor: Double

    public init(
        urlString: String = "",
        title: String = "",
        isLoading: Bool = false,
        loadingProgress: Double = 0.0,
        canGoBack: Bool = false,
        canGoForward: Bool = false,
        isHTTPS: Bool = false,
        certificate: BrowserCertificateInfo? = nil,
        faviconURL: String? = nil,
        isAudioPlaying: Bool = false,
        isMuted: Bool = false,
        zoomFactor: Double = 1.0
    ) {
        self.urlString = urlString
        self.title = title
        self.isLoading = isLoading
        self.loadingProgress = loadingProgress
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.isHTTPS = isHTTPS
        self.certificate = certificate
        self.faviconURL = faviconURL
        self.isAudioPlaying = isAudioPlaying
        self.isMuted = isMuted
        self.zoomFactor = zoomFactor
    }
}

/// State of an active or historical download.
public enum BrowserDownloadState: String, Codable, Sendable {
    case inProgress
    case completed
    case canceled
    case interrupted
}

/// Progress and completion updates for a browser download.
public struct BrowserDownloadEvent: Identifiable, Equatable, Sendable {
    public var id: Int
    public var urlString: String
    public var suggestedFilename: String
    public var fullPath: String
    public var mimeType: String
    public var totalBytes: Int64
    public var receivedBytes: Int64
    public var percentComplete: Int
    public var currentSpeed: Int64
    public var state: BrowserDownloadState

    public init(
        id: Int,
        urlString: String,
        suggestedFilename: String,
        fullPath: String,
        mimeType: String = "",
        totalBytes: Int64 = 0,
        receivedBytes: Int64 = 0,
        percentComplete: Int = 0,
        currentSpeed: Int64 = 0,
        state: BrowserDownloadState = .inProgress
    ) {
        self.id = id
        self.urlString = urlString
        self.suggestedFilename = suggestedFilename
        self.fullPath = fullPath
        self.mimeType = mimeType
        self.totalBytes = totalBytes
        self.receivedBytes = receivedBytes
        self.percentComplete = percentComplete
        self.currentSpeed = currentSpeed
        self.state = state
    }
}

/// Type of JavaScript modal dialog requested by a page.
public enum BrowserJSDialogKind: String, Codable, Sendable {
    case alert
    case confirm
    case prompt
    case beforeUnload
}

/// Request to present a native macOS sheet for a page's JS dialog.
public struct BrowserJSDialogRequest: Identifiable, Sendable {
    public let id: UUID
    public let tabHandle: BrowserTabHandle
    public let originURL: String
    public let kind: BrowserJSDialogKind
    public let messageText: String
    public let defaultPromptText: String
    public let completion: @MainActor @Sendable (_ accepted: Bool, _ userInput: String?) -> Void

    public init(
        id: UUID = UUID(),
        tabHandle: BrowserTabHandle,
        originURL: String,
        kind: BrowserJSDialogKind,
        messageText: String,
        defaultPromptText: String = "",
        completion: @escaping @MainActor @Sendable (_ accepted: Bool, _ userInput: String?) -> Void
    ) {
        self.id = id
        self.tabHandle = tabHandle
        self.originURL = originURL
        self.kind = kind
        self.messageText = messageText
        self.defaultPromptText = defaultPromptText
        self.completion = completion
    }
}

/// Request to present a native macOS HTTP Basic/Digest authentication sheet.
public struct BrowserHTTPAuthRequest: Identifiable, Sendable {
    public let id: UUID
    public let tabHandle: BrowserTabHandle
    public let host: String
    public let port: Int
    public let realm: String
    public let isProxy: Bool
    public let completion: @MainActor @Sendable (_ username: String?, _ password: String?) -> Void

    public init(
        id: UUID = UUID(),
        tabHandle: BrowserTabHandle,
        host: String,
        port: Int,
        realm: String,
        isProxy: Bool = false,
        completion: @escaping @MainActor @Sendable (_ username: String?, _ password: String?) -> Void
    ) {
        self.id = id
        self.tabHandle = tabHandle
        self.host = host
        self.port = port
        self.realm = realm
        self.isProxy = isProxy
        self.completion = completion
    }
}

/// Context menu metadata for right-click events inside web content.
public struct BrowserContextMenuRequest: Equatable, Sendable {
    public var tabHandle: BrowserTabHandle
    public var locationInView: CGPoint
    public var linkURL: String?
    public var sourceURL: String?
    public var pageURL: String
    public var selectionText: String?
    public var isEditable: Bool
    public var hasImage: Bool

    public init(
        tabHandle: BrowserTabHandle,
        locationInView: CGPoint,
        linkURL: String? = nil,
        sourceURL: String? = nil,
        pageURL: String = "",
        selectionText: String? = nil,
        isEditable: Bool = false,
        hasImage: Bool = false
    ) {
        self.tabHandle = tabHandle
        self.locationInView = locationInView
        self.linkURL = linkURL
        self.sourceURL = sourceURL
        self.pageURL = pageURL
        self.selectionText = selectionText
        self.isEditable = isEditable
        self.hasImage = hasImage
    }
}

/// Match count and active match ordinal for Find-in-Page.
public struct BrowserFindResult: Equatable, Sendable {
    public var tabHandle: BrowserTabHandle
    public var activeMatchOrdinal: Int
    public var matchCount: Int
    public var isFinalUpdate: Bool

    public init(
        tabHandle: BrowserTabHandle,
        activeMatchOrdinal: Int = 0,
        matchCount: Int = 0,
        isFinalUpdate: Bool = true
    ) {
        self.tabHandle = tabHandle
        self.activeMatchOrdinal = activeMatchOrdinal
        self.matchCount = matchCount
        self.isFinalUpdate = isFinalUpdate
    }
}

/// How a popup or target=_blank navigation should be opened by the UI.
public enum BrowserPopupDisposition: String, Codable, Sendable {
    case newForegroundTab
    case newBackgroundTab
    case newWindow
    case currentTab
}

/// Preferred web content color scheme.
public enum BrowserColorScheme: String, Codable, Sendable, CaseIterable {
    case system
    case light
    case dark
}

/// Notification when the built-in ad/tracker blocker intercepts a request.
public struct BrowserTrackerBlockEvent: Equatable, Sendable {
    public var tabHandle: BrowserTabHandle
    public var blockedHost: String
    public var blockedURL: String
    public var pageHost: String
    public var timestamp: Date

    public init(
        tabHandle: BrowserTabHandle,
        blockedHost: String,
        blockedURL: String,
        pageHost: String,
        timestamp: Date = Date()
    ) {
        self.tabHandle = tabHandle
        self.blockedHost = blockedHost
        self.blockedURL = blockedURL
        self.pageHost = pageHost
        self.timestamp = timestamp
    }
}

/// Metadata for an unpacked Chrome extension configured for Safarium.
public struct BrowserExtensionInfo: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var name: String
    public var version: String
    public var description: String
    public var directoryPath: String
    public var isEnabled: Bool
    public var isLoaded: Bool

    public init(
        id: String,
        name: String,
        version: String = "1.0",
        description: String = "",
        directoryPath: String,
        isEnabled: Bool = true,
        isLoaded: Bool = false
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.description = description
        self.directoryPath = directoryPath
        self.isEnabled = isEnabled
        self.isLoaded = isLoaded
    }
}

/// Live Chrome toolbar extension action item backed by Chromium's `ToolbarActionsModel`
/// and `ExtensionActionViewController` (empty on CEF builds with zero regression).
public struct NativeChromeExtensionAction: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var version: String
    public var description: String
    public var badgeText: String
    public var badgeBackgroundRGBA: UInt32
    public var tooltip: String
    public var iconPNGData: Data?
    public var isEnabled: Bool
    public var hasPopup: Bool
    public var isPinned: Bool

    public init(
        id: String,
        name: String,
        version: String = "",
        description: String = "",
        badgeText: String = "",
        badgeBackgroundRGBA: UInt32 = 0,
        tooltip: String = "",
        iconPNGData: Data? = nil,
        isEnabled: Bool = true,
        hasPopup: Bool = false,
        isPinned: Bool = true
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.description = description
        self.badgeText = badgeText
        self.badgeBackgroundRGBA = badgeBackgroundRGBA
        self.tooltip = tooltip
        self.iconPNGData = iconPNGData
        self.isEnabled = isEnabled
        self.hasPopup = hasPopup
        self.isPinned = isPinned
    }
}

/// Entry in a tab's back/forward navigation stack.
public struct BrowserHistoryEntry: Identifiable, Equatable, Sendable {
    public var id: Int
    public var title: String
    public var urlString: String
    public var isCurrent: Bool

    public init(id: Int, title: String, urlString: String, isCurrent: Bool) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.isCurrent = isCurrent
    }
}

/// Startup configuration passed to `BrowserEngineProtocol.initialize(configuration:)`.
public struct BrowserEngineConfiguration: Equatable, Sendable {
    public var profileDirectory: URL
    public var downloadsDirectory: URL
    public var userAgent: String?
    public var colorScheme: BrowserColorScheme
    public var injectOverlayScrollbars: Bool
    public var blockTrackersAndAds: Bool
    public var httpsOnlyMode: Bool
    public var extensionDirectories: [String]
    public var enableSmoothScrolling: Bool
    public var enableHardwareGPU: Bool

    public static var defaultProfileDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport.appendingPathComponent("Safarium/Profile", isDirectory: true)
    }

    public static var defaultDownloadsDirectory: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
    }

    public init(
        profileDirectory: URL = BrowserEngineConfiguration.defaultProfileDirectory,
        downloadsDirectory: URL = BrowserEngineConfiguration.defaultDownloadsDirectory,
        userAgent: String? = nil,
        colorScheme: BrowserColorScheme = .system,
        injectOverlayScrollbars: Bool = true,
        blockTrackersAndAds: Bool = true,
        httpsOnlyMode: Bool = false,
        extensionDirectories: [String] = [],
        enableSmoothScrolling: Bool = true,
        enableHardwareGPU: Bool = true
    ) {
        self.profileDirectory = profileDirectory
        self.downloadsDirectory = downloadsDirectory
        self.userAgent = userAgent
        self.colorScheme = colorScheme
        self.injectOverlayScrollbars = injectOverlayScrollbars
        self.blockTrackersAndAds = blockTrackersAndAds
        self.httpsOnlyMode = httpsOnlyMode
        self.extensionDirectories = extensionDirectories
        self.enableSmoothScrolling = enableSmoothScrolling
        self.enableHardwareGPU = enableHardwareGPU
    }
}

/// Runtime capabilities and version readout exposed to Advanced Settings UI.
public struct BrowserEngineCapabilities: Equatable, Sendable {
    public var engineName: String
    public var chromiumVersion: String
    public var cefVersion: String
    public var isGPUAccelerated: Bool
    public var isSmoothScroll200HzEnabled: Bool
    public var isChromeRuntime: Bool

    public init(
        engineName: String = "Chromium / CEF",
        chromiumVersion: String = "",
        cefVersion: String = "",
        isGPUAccelerated: Bool = true,
        isSmoothScroll200HzEnabled: Bool = true,
        isChromeRuntime: Bool = false
    ) {
        self.engineName = engineName
        self.chromiumVersion = chromiumVersion
        self.cefVersion = cefVersion
        self.isGPUAccelerated = isGPUAccelerated
        self.isSmoothScroll200HzEnabled = isSmoothScroll200HzEnabled
        self.isChromeRuntime = isChromeRuntime
    }
}

// MARK: - Engine Delegate

/// Callbacks delivered on the MainActor from the browser engine to the SwiftUI/AppKit UI layer.
@MainActor
public protocol BrowserEngineDelegate: AnyObject {
    func engine(_ engine: any BrowserEngineProtocol, didUpdateNavigationState state: BrowserNavigationState, for tab: BrowserTabHandle)
    func engine(_ engine: any BrowserEngineProtocol, didUpdateFavicon image: NSImage?, url: String?, for tab: BrowserTabHandle)
    func engine(_ engine: any BrowserEngineProtocol, didHoverURL urlString: String?, for tab: BrowserTabHandle)
    func engine(_ engine: any BrowserEngineProtocol, didRequestNewTabWithURL urlString: String, disposition: BrowserPopupDisposition, from sourceTab: BrowserTabHandle?)
    func engine(_ engine: any BrowserEngineProtocol, didUpdateDownload event: BrowserDownloadEvent)
    func engine(_ engine: any BrowserEngineProtocol, didRequestJSDialog request: BrowserJSDialogRequest)
    func engine(_ engine: any BrowserEngineProtocol, didRequestHTTPAuth request: BrowserHTTPAuthRequest)
    func engine(_ engine: any BrowserEngineProtocol, didRequestContextMenu request: BrowserContextMenuRequest)
    func engine(_ engine: any BrowserEngineProtocol, didUpdateFindResult result: BrowserFindResult)
    func engine(_ engine: any BrowserEngineProtocol, didBlockTracker event: BrowserTrackerBlockEvent)
    func engine(_ engine: any BrowserEngineProtocol, didCloseTab tab: BrowserTabHandle)
    func engine(_ engine: any BrowserEngineProtocol, didFocusTab tab: BrowserTabHandle)
    func engine(_ engine: any BrowserEngineProtocol, didFinishInitialSetup capabilities: BrowserEngineCapabilities)
}

public extension BrowserEngineDelegate {
    func engine(_ engine: any BrowserEngineProtocol, didUpdateFavicon image: NSImage?, url: String?, for tab: BrowserTabHandle) {}
    func engine(_ engine: any BrowserEngineProtocol, didHoverURL urlString: String?, for tab: BrowserTabHandle) {}
    func engine(_ engine: any BrowserEngineProtocol, didRequestNewTabWithURL urlString: String, disposition: BrowserPopupDisposition, from sourceTab: BrowserTabHandle?) {}
    func engine(_ engine: any BrowserEngineProtocol, didUpdateDownload event: BrowserDownloadEvent) {}
    func engine(_ engine: any BrowserEngineProtocol, didRequestJSDialog request: BrowserJSDialogRequest) {
        request.completion(false, nil)
    }
    func engine(_ engine: any BrowserEngineProtocol, didRequestHTTPAuth request: BrowserHTTPAuthRequest) {
        request.completion(nil, nil)
    }
    func engine(_ engine: any BrowserEngineProtocol, didRequestContextMenu request: BrowserContextMenuRequest) {}
    func engine(_ engine: any BrowserEngineProtocol, didUpdateFindResult result: BrowserFindResult) {}
    func engine(_ engine: any BrowserEngineProtocol, didBlockTracker event: BrowserTrackerBlockEvent) {}
    func engine(_ engine: any BrowserEngineProtocol, didCloseTab tab: BrowserTabHandle) {}
    func engine(_ engine: any BrowserEngineProtocol, didFocusTab tab: BrowserTabHandle) {}
    func engine(_ engine: any BrowserEngineProtocol, didFinishInitialSetup capabilities: BrowserEngineCapabilities) {}
}

public extension Notification.Name {
    static let safariumWebViewDidReceiveFocus = Notification.Name("SafariumWebViewDidReceiveFocus")
}

// MARK: - Engine Protocol

/// Abstract interface implemented by `CEFEngineAdapter` (backed by Chromium Embedded Framework).
@MainActor
public protocol BrowserEngineProtocol: AnyObject {
    var delegate: (any BrowserEngineDelegate)? { get set }
    var isInitialized: Bool { get }
    var capabilities: BrowserEngineCapabilities { get }

    // Lifecycle
    func initialize(configuration: BrowserEngineConfiguration) throws
    func shutdown()

    // Multi-tab lifecycle & NSView hosting
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView)
    func destroyTab(_ tab: BrowserTabHandle)
    func view(for tab: BrowserTabHandle) -> NSView?
    func showTab(_ tab: BrowserTabHandle)
    func hideTab(_ tab: BrowserTabHandle)
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize)
    func focusTab(_ tab: BrowserTabHandle)

    // Navigation
    func navigate(_ tab: BrowserTabHandle, to urlString: String)
    func goBack(_ tab: BrowserTabHandle)
    func goForward(_ tab: BrowserTabHandle)
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool)
    func stopLoading(_ tab: BrowserTabHandle)
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState?
    func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry]

    // Audio & Zoom
    func setMuted(_ muted: Bool, for tab: BrowserTabHandle)
    func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle)
    func zoomIn(_ tab: BrowserTabHandle)
    func zoomOut(_ tab: BrowserTabHandle)
    func resetZoom(_ tab: BrowserTabHandle)

    // Find-in-Page
    func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool)
    func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool)

    // Developer & Page Actions
    func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?)
    func closeDevTools(for tab: BrowserTabHandle)
    func printPage(_ tab: BrowserTabHandle)
    func viewSource(_ tab: BrowserTabHandle)
    func executeJavaScript(_ script: String, in tab: BrowserTabHandle)
    func cancelDownload(id: Int)

    // Settings & Engine Hooks
    func updateUserAgent(_ userAgent: String?)
    func updateColorScheme(_ scheme: BrowserColorScheme)
    func setOverlayScrollbarsEnabled(_ enabled: Bool)
    func setTrackerBlockingEnabled(_ enabled: Bool)
    func setHTTPSOnlyEnabled(_ enabled: Bool)
    func setDownloadsDirectory(_ url: URL)
    func setExtensionDirectories(_ directories: [String])
    func loadedExtensions() -> [BrowserExtensionInfo]
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?)
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void)
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void)
}

public extension BrowserEngineProtocol {
    func createTab(initialURL: String? = nil, isPrivate: Bool = false, frame: CGRect = CGRect(x: 0, y: 0, width: 1200, height: 800)) -> (handle: BrowserTabHandle, view: NSView) {
        createTab(initialURL: initialURL, isPrivate: isPrivate, frame: frame)
    }

    func reload(_ tab: BrowserTabHandle) {
        reload(tab, ignoreCache: false)
    }

    func openDevTools(for tab: BrowserTabHandle) {
        openDevTools(for: tab, inspectPoint: nil)
    }

    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        completion(nil)
    }

    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        completion(nil)
    }
}
