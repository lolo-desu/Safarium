import AppKit
import Foundation

// MARK: - Constants

public enum SafariumURL {
    public static let startPage = "safarium://start"
    public static let blankPage = "about:blank"

    public static func isStartPage(_ urlString: String) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty || trimmed == startPage || trimmed == "safarium://start/"
    }

    public static func displayDomain(for urlString: String) -> String {
        if isStartPage(urlString) {
            return "起始页"
        }
        if urlString == blankPage {
            return ""
        }
        guard let url = URL(string: urlString), let host = url.host, !host.isEmpty else {
            return urlString
        }
        if host.hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }

    public static func normalizedURLOrSearch(
        _ rawInput: String,
        searchEngine: SearchEngineKind
    ) -> String {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return startPage
        }
        if trimmed.lowercased() == startPage || trimmed.lowercased() == blankPage {
            return trimmed.lowercased()
        }
        if trimmed.contains("://") {
            return trimmed
        }
        if trimmed.lowercased().hasPrefix("localhost")
            || trimmed.lowercased().hasPrefix("127.0.0.1")
            || trimmed.lowercased().hasPrefix("[::1]")
        {
            return "http://\(trimmed)"
        }
        // Heuristic: no spaces, contains a dot, and TLD-like suffix -> URL
        if !trimmed.contains(" "), trimmed.contains(".") {
            let parts = trimmed.split(separator: "/")
            if let hostPart = parts.first {
                let hostSegments = hostPart.split(separator: ".")
                if hostSegments.count >= 2,
                   let last = hostSegments.last,
                   last.count >= 2,
                   last.allSatisfy({ $0.isLetter || $0.isNumber || $0 == ":" })
                {
                    return "https://\(trimmed)"
                }
            }
        }
        return searchEngine.searchURL(for: trimmed)
    }

    public static func isSearchQuery(_ rawInput: String) -> Bool {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        let lower = trimmed.lowercased()
        if lower == startPage || lower == blankPage || trimmed.contains("://") {
            return false
        }
        if lower.hasPrefix("localhost") || lower.hasPrefix("127.0.0.1") || lower.hasPrefix("[::1]") {
            return false
        }
        if !trimmed.contains(" "), trimmed.contains(".") {
            let parts = trimmed.split(separator: "/")
            if let hostPart = parts.first {
                let hostSegments = hostPart.split(separator: ".")
                if hostSegments.count >= 2,
                   let last = hostSegments.last,
                   last.count >= 2,
                   last.allSatisfy({ $0.isLetter || $0.isNumber || $0 == ":" })
                {
                    return false
                }
            }
        }
        return true
    }
}

// MARK: - Tab Models

public struct TabItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var engineHandle: BrowserTabHandle?
    public var urlString: String
    public var title: String
    public var isLoading: Bool
    public var loadingProgress: Double
    public var canGoBack: Bool
    public var canGoForward: Bool
    public var isHTTPS: Bool
    public var certificate: BrowserCertificateInfo?
    public var faviconURL: String?
    public var isPinned: Bool
    public var isPrivate: Bool
    public var isAudioPlaying: Bool
    public var isMuted: Bool
    public var zoomFactor: Double
    public var groupId: UUID?
    public var lastAccessedAt: Date
    public var hasStartPageBackEntry: Bool

    public init(
        id: UUID = UUID(),
        engineHandle: BrowserTabHandle? = nil,
        urlString: String = SafariumURL.startPage,
        title: String = "起始页",
        isLoading: Bool = false,
        loadingProgress: Double = 0.0,
        canGoBack: Bool = false,
        canGoForward: Bool = false,
        isHTTPS: Bool = false,
        certificate: BrowserCertificateInfo? = nil,
        faviconURL: String? = nil,
        isPinned: Bool = false,
        isPrivate: Bool = false,
        isAudioPlaying: Bool = false,
        isMuted: Bool = false,
        zoomFactor: Double = 1.0,
        groupId: UUID? = nil,
        lastAccessedAt: Date = Date(),
        hasStartPageBackEntry: Bool = false
    ) {
        self.id = id
        self.engineHandle = engineHandle
        self.urlString = urlString
        self.title = title
        self.isLoading = isLoading
        self.loadingProgress = loadingProgress
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.isHTTPS = isHTTPS
        self.certificate = certificate
        self.faviconURL = faviconURL
        self.isPinned = isPinned
        self.isPrivate = isPrivate
        self.isAudioPlaying = isAudioPlaying
        self.isMuted = isMuted
        self.zoomFactor = zoomFactor
        self.groupId = groupId
        self.lastAccessedAt = lastAccessedAt
        self.hasStartPageBackEntry = hasStartPageBackEntry
    }

    public var isStartPage: Bool {
        SafariumURL.isStartPage(urlString)
    }

    public var displayDomain: String {
        SafariumURL.displayDomain(for: urlString)
    }

    public var displayTitle: String {
        if isStartPage {
            return "起始页"
        }
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            return cleaned
        }
        return displayDomain.isEmpty ? "无标题" : displayDomain
    }

    public var effectiveCanGoBack: Bool {
        canGoBack || (!isStartPage && hasStartPageBackEntry)
    }
}

public struct ClosedTabRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var urlString: String
    public var title: String
    public var faviconURL: String?
    public var closedAt: Date
    public var groupId: UUID?

    public init(
        id: UUID = UUID(),
        urlString: String,
        title: String,
        faviconURL: String? = nil,
        closedAt: Date = Date(),
        groupId: UUID? = nil
    ) {
        self.id = id
        self.urlString = urlString
        self.title = title
        self.faviconURL = faviconURL
        self.closedAt = closedAt
        self.groupId = groupId
    }

    public var displayDomain: String {
        SafariumURL.displayDomain(for: urlString)
    }
}

public struct TabGroup: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var iconName: String
    public var colorHex: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "square.on.square",
        colorHex: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorHex = colorHex
        self.createdAt = createdAt
    }
}

// MARK: - Bookmarks, Reading List, History, Downloads

public struct BookmarkItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var urlString: String
    public var isFolder: Bool
    public var children: [BookmarkItem]
    public var faviconURL: String?
    public var iconColorHex: String?
    public var isFavorite: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        urlString: String = "",
        isFolder: Bool = false,
        children: [BookmarkItem] = [],
        faviconURL: String? = nil,
        iconColorHex: String? = nil,
        isFavorite: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.isFolder = isFolder
        self.children = children
        self.faviconURL = faviconURL
        self.iconColorHex = iconColorHex
        self.isFavorite = isFavorite
        self.createdAt = createdAt
    }

    public static func favorite(
        title: String,
        urlString: String,
        iconColorHex: String? = nil,
        faviconURL: String? = nil
    ) -> BookmarkItem {
        BookmarkItem(
            title: title,
            urlString: urlString,
            isFolder: false,
            children: [],
            faviconURL: faviconURL,
            iconColorHex: iconColorHex,
            isFavorite: true
        )
    }

    public static func folder(title: String, children: [BookmarkItem] = []) -> BookmarkItem {
        BookmarkItem(
            title: title,
            urlString: "",
            isFolder: true,
            children: children,
            isFavorite: false
        )
    }

    public var displayDomain: String {
        SafariumURL.displayDomain(for: urlString)
    }

    public var monogram: String {
        let base = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = base.first {
            return String(first).uppercased()
        }
        let host = displayDomain
        if let first = host.first {
            return String(first).uppercased()
        }
        return "S"
    }
}

public struct ReadingListItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var urlString: String
    public var summary: String
    public var domain: String
    public var faviconURL: String?
    public var isRead: Bool
    public var addedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        summary: String = "",
        domain: String? = nil,
        faviconURL: String? = nil,
        isRead: Bool = false,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.summary = summary
        self.domain = domain ?? SafariumURL.displayDomain(for: urlString)
        self.faviconURL = faviconURL
        self.isRead = isRead
        self.addedAt = addedAt
    }
}

public struct HistoryEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var urlString: String
    public var domain: String
    public var faviconURL: String?
    public var visitedAt: Date
    public var visitCount: Int

    public init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        domain: String? = nil,
        faviconURL: String? = nil,
        visitedAt: Date = Date(),
        visitCount: Int = 1
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.domain = domain ?? SafariumURL.displayDomain(for: urlString)
        self.faviconURL = faviconURL
        self.visitedAt = visitedAt
        self.visitCount = visitCount
    }
}

public struct DownloadItem: Identifiable, Codable, Equatable, Sendable {
    public var id: Int
    public var urlString: String
    public var filename: String
    public var fullPath: String
    public var mimeType: String
    public var totalBytes: Int64
    public var receivedBytes: Int64
    public var percentComplete: Int
    public var currentSpeed: Int64
    public var state: BrowserDownloadState
    public var startedAt: Date

    public init(
        id: Int,
        urlString: String,
        filename: String,
        fullPath: String,
        mimeType: String = "",
        totalBytes: Int64 = 0,
        receivedBytes: Int64 = 0,
        percentComplete: Int = 0,
        currentSpeed: Int64 = 0,
        state: BrowserDownloadState = .inProgress,
        startedAt: Date = Date()
    ) {
        self.id = id
        self.urlString = urlString
        self.filename = filename
        self.fullPath = fullPath
        self.mimeType = mimeType
        self.totalBytes = totalBytes
        self.receivedBytes = receivedBytes
        self.percentComplete = percentComplete
        self.currentSpeed = currentSpeed
        self.state = state
        self.startedAt = startedAt
    }

    public init(from event: BrowserDownloadEvent, startedAt: Date = Date()) {
        self.id = event.id
        self.urlString = event.urlString
        self.filename = event.suggestedFilename.isEmpty
            ? URL(fileURLWithPath: event.fullPath).lastPathComponent
            : event.suggestedFilename
        self.fullPath = event.fullPath
        self.mimeType = event.mimeType
        self.totalBytes = event.totalBytes
        self.receivedBytes = event.receivedBytes
        self.percentComplete = event.percentComplete
        self.currentSpeed = event.currentSpeed
        self.state = event.state
        self.startedAt = startedAt
    }

    public var progress: Double {
        if state == .completed { return 1.0 }
        if totalBytes > 0 {
            return min(1.0, max(0.0, Double(receivedBytes) / Double(totalBytes)))
        }
        return min(1.0, max(0.0, Double(percentComplete) / 100.0))
    }

    public var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        if state == .inProgress, totalBytes > 0 {
            return "\(formatter.string(fromByteCount: receivedBytes)) / \(formatter.string(fromByteCount: totalBytes))"
        }
        if totalBytes > 0 {
            return formatter.string(fromByteCount: totalBytes)
        }
        if receivedBytes > 0 {
            return formatter.string(fromByteCount: receivedBytes)
        }
        return "未知大小"
    }

    public var formattedStatus: String {
        switch state {
        case .inProgress:
            if currentSpeed > 0 {
                let speedFormatter = ByteCountFormatter()
                speedFormatter.countStyle = .file
                return "\(formattedSize) · \(speedFormatter.string(fromByteCount: currentSpeed))/秒"
            }
            return "\(formattedSize) · 正在下载"
        case .completed:
            return "\(formattedSize) · 已完成"
        case .canceled:
            return "已取消"
        case .interrupted:
            return "下载中断"
        }
    }
}

// MARK: - Privacy Report Models

public struct TrackerBlockRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var blockedHost: String
    public var pageHost: String
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        blockedHost: String,
        pageHost: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.blockedHost = blockedHost
        self.pageHost = pageHost
        self.timestamp = timestamp
    }
}

public struct PrivacyStats: Codable, Equatable, Sendable {
    public var totalTrackersBlocked: Int
    public var blockedByDomain: [String: Int]
    public var recentRecords: [TrackerBlockRecord]

    public init(
        totalTrackersBlocked: Int = 0,
        blockedByDomain: [String: Int] = [:],
        recentRecords: [TrackerBlockRecord] = []
    ) {
        self.totalTrackersBlocked = totalTrackersBlocked
        self.blockedByDomain = blockedByDomain
        self.recentRecords = recentRecords
    }

    public mutating func recordBlock(host: String, pageHost: String, at date: Date = Date()) {
        totalTrackersBlocked += 1
        let key = host.isEmpty ? "unknown" : host
        blockedByDomain[key, default: 0] += 1
        recentRecords.insert(TrackerBlockRecord(blockedHost: key, pageHost: pageHost, timestamp: date), at: 0)
        if recentRecords.count > 100 {
            recentRecords = Array(recentRecords.prefix(100))
        }
    }

    public var topBlockedDomains: [(domain: String, count: Int)] {
        blockedByDomain
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(8)
            .map { (domain: $0.key, count: $0.value) }
    }
}

// MARK: - Start Page Configuration

public enum StartPageSectionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case favorites
    case frequentlyVisited
    case privacyReport
    case readingList
    case recentlyClosed

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .favorites: return "个人收藏"
        case .frequentlyVisited: return "经常访问"
        case .privacyReport: return "隐私报告"
        case .readingList: return "阅读列表"
        case .recentlyClosed: return "最近关闭的标签页"
        }
    }

    public var systemImage: String {
        switch self {
        case .favorites: return "star.fill"
        case .frequentlyVisited: return "clock.arrow.circlepath"
        case .privacyReport: return "shield.lefthalf.filled"
        case .readingList: return "eyeglasses"
        case .recentlyClosed: return "arrow.uturn.backward.circle"
        }
    }
}

public enum StartPageBackgroundPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case tahoeGlass
    case sequoiaDawn
    case pacificDusk
    case auroraMist
    case midnightMesh
    case sandDunes
    case minimalSystem
    case customImage

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tahoeGlass: return "太浩液态玻璃"
        case .sequoiaDawn: return "红杉晨曦"
        case .pacificDusk: return "太平洋暮色"
        case .auroraMist: return "极光薄雾"
        case .midnightMesh: return "午夜流体"
        case .sandDunes: return "暖沙光影"
        case .minimalSystem: return "简约系统"
        case .customImage: return "自定图像"
        }
    }
}

public struct StartPageConfig: Codable, Equatable, Sendable {
    public var sectionOrder: [StartPageSectionKind]
    public var enabledSections: [StartPageSectionKind]
    public var backgroundPreset: StartPageBackgroundPreset
    public var customBackgroundImagePath: String?
    public var showBackgroundImage: Bool
    public var useSameConfigAcrossWindows: Bool

    public init(
        sectionOrder: [StartPageSectionKind] = [.favorites, .privacyReport, .readingList, .frequentlyVisited, .recentlyClosed],
        enabledSections: [StartPageSectionKind] = [.favorites, .privacyReport, .readingList, .frequentlyVisited, .recentlyClosed],
        backgroundPreset: StartPageBackgroundPreset = .minimalSystem,
        customBackgroundImagePath: String? = nil,
        showBackgroundImage: Bool = false,
        useSameConfigAcrossWindows: Bool = true
    ) {
        self.sectionOrder = sectionOrder
        self.enabledSections = enabledSections
        self.backgroundPreset = backgroundPreset
        self.customBackgroundImagePath = customBackgroundImagePath
        self.showBackgroundImage = showBackgroundImage
        self.useSameConfigAcrossWindows = useSameConfigAcrossWindows
    }

    public func isEnabled(_ section: StartPageSectionKind) -> Bool {
        enabledSections.contains(section)
    }

    public mutating func setEnabled(_ enabled: Bool, for section: StartPageSectionKind) {
        if enabled {
            if !enabledSections.contains(section) {
                enabledSections.append(section)
            }
        } else {
            enabledSections.removeAll { $0 == section }
        }
    }

    public var visibleOrderedSections: [StartPageSectionKind] {
        sectionOrder.filter { enabledSections.contains($0) }
    }
}

// MARK: - Modular Toolbar Configuration

public enum ToolbarItemKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case sidebar
    case tabGroups
    case backForward
    case addressBar
    case share
    case downloads
    case newTab
    case extensions
    case tabOverview
    case bookmarks
    case readingList
    case history
    case privacyReport
    case autoFill
    case zoom
    case printPage
    case privateMode
    case devTools
    case space
    case flexibleSpace

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sidebar: return "侧边栏"
        case .tabGroups: return "标签页组"
        case .backForward: return "后退/前进"
        case .addressBar: return "智能搜索栏"
        case .share: return "分享"
        case .downloads: return "下载"
        case .newTab: return "新建标签页"
        case .extensions: return "扩展"
        case .tabOverview: return "标签页概览"
        case .bookmarks: return "书签"
        case .readingList: return "阅读列表"
        case .history: return "历史记录"
        case .privacyReport: return "隐私报告"
        case .autoFill: return "自动填充"
        case .zoom: return "缩放"
        case .printPage: return "打印"
        case .privateMode: return "新建隐私窗口"
        case .devTools: return "网页检查器"
        case .space: return "空间"
        case .flexibleSpace: return "弹性空间"
        }
    }

    public var systemImage: String {
        switch self {
        case .sidebar: return "sidebar.left"
        case .tabGroups: return "chevron.down.circle"
        case .backForward: return "chevron.left"
        case .addressBar: return "magnifyingglass"
        case .share: return "square.and.arrow.up"
        case .downloads: return "arrow.down.circle"
        case .newTab: return "plus"
        case .extensions: return "puzzlepiece.extension"
        case .tabOverview: return "square.on.square"
        case .bookmarks: return "book"
        case .readingList: return "eyeglasses"
        case .history: return "clock"
        case .privacyReport: return "shield.lefthalf.filled"
        case .autoFill: return "person.text.rectangle"
        case .zoom: return "plus.magnifyingglass"
        case .printPage: return "printer"
        case .privateMode: return "hand.raised.fill"
        case .devTools: return "wrench.and.screwdriver"
        case .space: return "rectangle.split.2x1"
        case .flexibleSpace: return "arrow.left.and.right"
        }
    }

    public var isRequired: Bool {
        self == .addressBar
    }

    public var allowsMultipleInstances: Bool {
        self == .flexibleSpace || self == .space
    }
}

public struct ToolbarItemEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var kind: ToolbarItemKind

    public init(id: UUID = UUID(), kind: ToolbarItemKind) {
        self.id = id
        self.kind = kind
    }
}

public struct ToolbarConfig: Codable, Equatable, Sendable {
    public var items: [ToolbarItemEntry]
    public var showIconLabels: Bool

    public init(
        items: [ToolbarItemEntry] = ToolbarConfig.defaultEntries,
        showIconLabels: Bool = false
    ) {
        self.items = items
        self.showIconLabels = showIconLabels
    }

    public static var defaultKinds: [ToolbarItemKind] {
        [
            .sidebar,
            .tabGroups,
            .backForward,
            .flexibleSpace,
            .addressBar,
            .flexibleSpace,
            .downloads,
            .share,
            .newTab,
            .tabOverview
        ]
    }

    public static var defaultEntries: [ToolbarItemEntry] {
        defaultKinds.map { ToolbarItemEntry(kind: $0) }
    }

    public static var safariDefault: ToolbarConfig {
        ToolbarConfig(items: defaultEntries, showIconLabels: false)
    }

    public func contains(_ kind: ToolbarItemKind) -> Bool {
        items.contains { $0.kind == kind }
    }
}

// MARK: - Browser Settings & Enums

public enum TabBarLayoutStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case separate
    case compact

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .separate: return "单独"
        case .compact: return "紧凑"
        }
    }

    public var subtitle: String {
        switch self {
        case .separate: return "标签栏显示在工具栏下方"
        case .compact: return "标签页与地址栏合并为单行"
        }
    }
}

public enum NewWindowOpenBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case startPage
    case homepage
    case emptyPage

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .startPage: return "起始页"
        case .homepage: return "主页"
        case .emptyPage: return "空白页"
        }
    }
}

public enum SearchEngineKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case google
    case bing
    case duckDuckGo
    case baidu
    case perplexity

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .google: return "谷歌"
        case .bing: return "必应"
        case .duckDuckGo: return "DuckDuckGo"
        case .baidu: return "百度"
        case .perplexity: return "Perplexity"
        }
    }

    /// Native macOS 26 Safari zh-Hans engine short name (`谷歌` / `百度` / `必应`).
    public var localizedShortName: String {
        switch self {
        case .google: return "谷歌"
        case .bing: return "必应"
        case .duckDuckGo: return "DuckDuckGo"
        case .baidu: return "百度"
        case .perplexity: return "Perplexity"
        }
    }

    /// Inline address bar hint suffix shown after cursor (`— 搜索“谷歌”`).
    public var inlineSearchHint: String {
        "— 搜索“\(localizedShortName)”"
    }

    /// Section title at top of search suggestions popover (`谷歌建议`).
    public var suggestionsSectionTitle: String {
        switch self {
        case .google, .bing, .baidu:
            return "\(localizedShortName)建议"
        case .duckDuckGo, .perplexity:
            return "\(localizedShortName) 建议"
        }
    }

    public func suggestEndpointURL(for query: String) -> URL? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              !encoded.isEmpty
        else { return nil }
        switch self {
        case .google, .perplexity:
            return URL(string: "https://suggestqueries.google.com/complete/search?client=firefox&hl=zh-CN&q=\(encoded)")
        case .baidu:
            return URL(string: "https://www.baidu.com/sugrec?prod=pc&wd=\(encoded)")
        case .bing:
            return URL(string: "https://api.bing.com/osjson.aspx?query=\(encoded)")
        case .duckDuckGo:
            return URL(string: "https://duckduckgo.com/ac/?q=\(encoded)&type=list")
        }
    }

    public func searchURL(for query: String) -> String {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        switch self {
        case .google:
            return "https://www.google.com/search?q=\(encoded)"
        case .bing:
            return "https://www.bing.com/search?q=\(encoded)"
        case .duckDuckGo:
            return "https://duckduckgo.com/?q=\(encoded)"
        case .baidu:
            return "https://www.baidu.com/s?wd=\(encoded)"
        case .perplexity:
            return "https://www.perplexity.ai/search?q=\(encoded)"
        }
    }
}

public enum HistoryClearInterval: String, Codable, CaseIterable, Identifiable, Sendable {
    case afterOneDay
    case afterOneWeek
    case afterTwoWeeks
    case afterOneMonth
    case afterOneYear
    case manually

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .afterOneDay: return "一天以后"
        case .afterOneWeek: return "一周以后"
        case .afterTwoWeeks: return "两周以后"
        case .afterOneMonth: return "一个月以后"
        case .afterOneYear: return "一年以后"
        case .manually: return "手动"
        }
    }

    public var timeInterval: TimeInterval? {
        switch self {
        case .afterOneDay: return 86_400
        case .afterOneWeek: return 86_400 * 7
        case .afterTwoWeeks: return 86_400 * 14
        case .afterOneMonth: return 86_400 * 30
        case .afterOneYear: return 86_400 * 365
        case .manually: return nil
        }
    }
}

public enum UserAgentPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case safari26
    case chrome
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .safari26: return "Safari 26 (macOS Tahoe)"
        case .chrome: return "Google Chrome (macOS)"
        case .custom: return "自定义 User-Agent"
        }
    }

    public var defaultUserAgent: String? {
        switch self {
        case .safari26:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        case .chrome:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36"
        case .custom:
            return nil
        }
    }
}

public enum SidebarSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case tabGroups
    case bookmarks
    case readingList
    case history

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tabGroups: return "标签页组"
        case .bookmarks: return "书签"
        case .readingList: return "阅读列表"
        case .history: return "历史记录"
        }
    }

    public var systemImage: String {
        switch self {
        case .tabGroups: return "square.on.square"
        case .bookmarks: return "book"
        case .readingList: return "eyeglasses"
        case .history: return "clock"
        }
    }
}

public enum SettingsPaneKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case general
    case tabs
    case autoFill
    case passwords
    case search
    case security
    case privacy
    case websites
    case profiles
    case extensions
    case advanced

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .general: return "通用"
        case .tabs: return "标签页"
        case .autoFill: return "自动填充"
        case .passwords: return "密码"
        case .search: return "搜索"
        case .security: return "安全性"
        case .privacy: return "隐私"
        case .websites: return "网站"
        case .profiles: return "用户场景"
        case .extensions: return "扩展"
        case .advanced: return "高级"
        }
    }

    public var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .tabs: return "square.on.square"
        case .autoFill: return "rectangle.and.pencil.and.ellipsis"
        case .passwords: return "key"
        case .search: return "magnifyingglass"
        case .security: return "lock"
        case .privacy: return "hand.raised"
        case .websites: return "globe"
        case .profiles: return "person"
        case .extensions: return "puzzlepiece.extension"
        case .advanced: return "gearshape.2"
        }
    }

    /// Exact native macOS 26 Safari Settings window height (pt) for `836pt`-wide window.
    public var nativeWindowHeight: CGFloat {
        switch self {
        case .general: return 509
        case .tabs: return 465
        case .autoFill: return 310
        case .passwords: return 340
        case .search: return 354
        case .security: return 290
        case .privacy: return 340
        case .websites: return 500
        case .profiles: return 360
        case .extensions: return 600
        case .advanced: return 538
        }
    }
}

public struct BrowserSettings: Codable, Equatable, Sendable {
    // General
    public var startupOpensWith: String
    public var homepageURL: String
    public var newWindowOpensWith: NewWindowOpenBehavior
    public var newTabOpensWith: NewWindowOpenBehavior
    public var downloadsFolderPath: String
    public var historyClearInterval: HistoryClearInterval
    public var favoritesFolderName: String
    public var removeDownloadsInterval: String
    public var openSafeFilesAfterDownloading: Bool
    public var confirmBeforeQuitting: Bool

    // Tabs
    public var openPagesInTabsMode: String
    public var autoCloseTabsMode: String
    public var tabBarLayout: TabBarLayoutStyle
    public var showColorInToolbar: Bool
    public var alwaysShowWebsiteTitlesInTabs: Bool
    public var cmdClickOpensInNewTab: Bool
    public var switchToNewTabImmediately: Bool
    public var enableCmdNumberTabSwitching: Bool
    public var showWebsiteIconsInTabs: Bool
    public var alwaysShowTabBar: Bool

    // AutoFill & Security
    public var autoFillContacts: Bool
    public var autoFillUsernamesAndPasswords: Bool
    public var autoFillCreditCards: Bool
    public var autoFillOtherForms: Bool
    public var enableJavaScript: Bool

    // Search
    public var searchEngine: SearchEngineKind
    public var useSearchEngineInPrivate: Bool
    public var privateSearchEngine: SearchEngineKind
    public var includeSearchEngineSuggestions: Bool
    public var includeSafariSuggestions: Bool
    public var enableQuickWebsiteSearch: Bool
    public var enableSmartSearchField: Bool
    public var preloadTopHitInBackground: Bool
    public var showStartPageInSearchField: Bool

    // Privacy
    public var blockTrackersAndAds: Bool
    public var httpsOnlyMode: Bool
    public var fraudulentWebsiteWarning: Bool
    public var hideIPFromTrackers: Bool
    public var requirePasswordForLockedPrivateTabs: Bool

    // Appearance & Modular
    public var colorScheme: BrowserColorScheme
    public var showFullWebsiteAddress: Bool
    public var useMacOSOverlayScrollbars: Bool
    public var toolbarConfig: ToolbarConfig

    // Extensions
    public var extensions: [BrowserExtensionInfo]

    // Advanced
    public var minimumFontSizeEnabled: Bool
    public var minimumFontSize: Int
    public var pressTabHighlightsWebpageItems: Bool
    public var advancedTrackingProtectionMode: String
    public var allowApplePayCheck: Bool
    public var allowPrivacyPreservingAdMeasurement: Bool
    public var blockAllCookies: Bool
    public var saveReadingListOffline: Bool
    public var defaultTextEncoding: String
    public var showDevelopMenu: Bool
    public var userAgentPreset: UserAgentPreset
    public var customUserAgent: String
    public var enableSmoothScrolling200Hz: Bool
    public var enableHardwareGPU: Bool

    public init(
        startupOpensWith: String = "新窗口",
        homepageURL: String = "https://www.apple.com",
        newWindowOpensWith: NewWindowOpenBehavior = .startPage,
        newTabOpensWith: NewWindowOpenBehavior = .startPage,
        downloadsFolderPath: String = BrowserEngineConfiguration.defaultDownloadsDirectory.path,
        historyClearInterval: HistoryClearInterval = .afterOneYear,
        favoritesFolderName: String = "个人收藏",
        removeDownloadsInterval: String = "一天以后",
        openSafeFilesAfterDownloading: Bool = false,
        confirmBeforeQuitting: Bool = false,
        openPagesInTabsMode: String = "自动",
        autoCloseTabsMode: String = "手动",
        tabBarLayout: TabBarLayoutStyle = .compact,
        showColorInToolbar: Bool = true,
        alwaysShowWebsiteTitlesInTabs: Bool = false,
        cmdClickOpensInNewTab: Bool = true,
        switchToNewTabImmediately: Bool = true,
        enableCmdNumberTabSwitching: Bool = true,
        showWebsiteIconsInTabs: Bool = true,
        alwaysShowTabBar: Bool = false,
        autoFillContacts: Bool = true,
        autoFillUsernamesAndPasswords: Bool = true,
        autoFillCreditCards: Bool = true,
        autoFillOtherForms: Bool = true,
        enableJavaScript: Bool = true,
        searchEngine: SearchEngineKind = .google,
        useSearchEngineInPrivate: Bool = true,
        privateSearchEngine: SearchEngineKind = .baidu,
        includeSearchEngineSuggestions: Bool = true,
        includeSafariSuggestions: Bool = true,
        enableQuickWebsiteSearch: Bool = true,
        enableSmartSearchField: Bool = true,
        preloadTopHitInBackground: Bool = true,
        showStartPageInSearchField: Bool = true,
        blockTrackersAndAds: Bool = true,
        httpsOnlyMode: Bool = false,
        fraudulentWebsiteWarning: Bool = true,
        hideIPFromTrackers: Bool = true,
        requirePasswordForLockedPrivateTabs: Bool = false,
        colorScheme: BrowserColorScheme = .system,
        showFullWebsiteAddress: Bool = false,
        useMacOSOverlayScrollbars: Bool = true,
        toolbarConfig: ToolbarConfig = .safariDefault,
        extensions: [BrowserExtensionInfo] = [],
        minimumFontSizeEnabled: Bool = false,
        minimumFontSize: Int = 9,
        pressTabHighlightsWebpageItems: Bool = false,
        advancedTrackingProtectionMode: String = "在无痕浏览中",
        allowApplePayCheck: Bool = true,
        allowPrivacyPreservingAdMeasurement: Bool = true,
        blockAllCookies: Bool = false,
        saveReadingListOffline: Bool = false,
        defaultTextEncoding: String = "中文 (GB 18030)",
        showDevelopMenu: Bool = true,
        userAgentPreset: UserAgentPreset = .chrome,
        customUserAgent: String = "",
        enableSmoothScrolling200Hz: Bool = true,
        enableHardwareGPU: Bool = true
    ) {
        self.startupOpensWith = startupOpensWith
        self.homepageURL = homepageURL
        self.newWindowOpensWith = newWindowOpensWith
        self.newTabOpensWith = newTabOpensWith
        self.downloadsFolderPath = downloadsFolderPath
        self.historyClearInterval = historyClearInterval
        self.favoritesFolderName = favoritesFolderName
        self.removeDownloadsInterval = removeDownloadsInterval
        self.openSafeFilesAfterDownloading = openSafeFilesAfterDownloading
        self.confirmBeforeQuitting = confirmBeforeQuitting
        self.openPagesInTabsMode = openPagesInTabsMode
        self.autoCloseTabsMode = autoCloseTabsMode
        self.tabBarLayout = tabBarLayout
        self.showColorInToolbar = showColorInToolbar
        self.alwaysShowWebsiteTitlesInTabs = alwaysShowWebsiteTitlesInTabs
        self.cmdClickOpensInNewTab = cmdClickOpensInNewTab
        self.switchToNewTabImmediately = switchToNewTabImmediately
        self.enableCmdNumberTabSwitching = enableCmdNumberTabSwitching
        self.showWebsiteIconsInTabs = showWebsiteIconsInTabs
        self.alwaysShowTabBar = alwaysShowTabBar
        self.autoFillContacts = autoFillContacts
        self.autoFillUsernamesAndPasswords = autoFillUsernamesAndPasswords
        self.autoFillCreditCards = autoFillCreditCards
        self.autoFillOtherForms = autoFillOtherForms
        self.enableJavaScript = enableJavaScript
        self.searchEngine = searchEngine
        self.useSearchEngineInPrivate = useSearchEngineInPrivate
        self.privateSearchEngine = privateSearchEngine
        self.includeSearchEngineSuggestions = includeSearchEngineSuggestions
        self.includeSafariSuggestions = includeSafariSuggestions
        self.enableQuickWebsiteSearch = enableQuickWebsiteSearch
        self.enableSmartSearchField = enableSmartSearchField
        self.preloadTopHitInBackground = preloadTopHitInBackground
        self.showStartPageInSearchField = showStartPageInSearchField
        self.blockTrackersAndAds = blockTrackersAndAds
        self.httpsOnlyMode = httpsOnlyMode
        self.fraudulentWebsiteWarning = fraudulentWebsiteWarning
        self.hideIPFromTrackers = hideIPFromTrackers
        self.requirePasswordForLockedPrivateTabs = requirePasswordForLockedPrivateTabs
        self.colorScheme = colorScheme
        self.showFullWebsiteAddress = showFullWebsiteAddress
        self.useMacOSOverlayScrollbars = useMacOSOverlayScrollbars
        self.toolbarConfig = toolbarConfig
        self.extensions = extensions
        self.minimumFontSizeEnabled = minimumFontSizeEnabled
        self.minimumFontSize = minimumFontSize
        self.pressTabHighlightsWebpageItems = pressTabHighlightsWebpageItems
        self.advancedTrackingProtectionMode = advancedTrackingProtectionMode
        self.allowApplePayCheck = allowApplePayCheck
        self.allowPrivacyPreservingAdMeasurement = allowPrivacyPreservingAdMeasurement
        self.blockAllCookies = blockAllCookies
        self.saveReadingListOffline = saveReadingListOffline
        self.defaultTextEncoding = defaultTextEncoding
        self.showDevelopMenu = showDevelopMenu
        self.userAgentPreset = userAgentPreset
        self.customUserAgent = customUserAgent
        self.enableSmoothScrolling200Hz = enableSmoothScrolling200Hz
        self.enableHardwareGPU = enableHardwareGPU
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BrowserSettings()
        self.startupOpensWith = try c.decodeIfPresent(String.self, forKey: .startupOpensWith) ?? d.startupOpensWith
        self.homepageURL = try c.decodeIfPresent(String.self, forKey: .homepageURL) ?? d.homepageURL
        self.newWindowOpensWith = try c.decodeIfPresent(NewWindowOpenBehavior.self, forKey: .newWindowOpensWith) ?? d.newWindowOpensWith
        self.newTabOpensWith = try c.decodeIfPresent(NewWindowOpenBehavior.self, forKey: .newTabOpensWith) ?? d.newTabOpensWith
        self.downloadsFolderPath = try c.decodeIfPresent(String.self, forKey: .downloadsFolderPath) ?? d.downloadsFolderPath
        self.historyClearInterval = try c.decodeIfPresent(HistoryClearInterval.self, forKey: .historyClearInterval) ?? d.historyClearInterval
        self.favoritesFolderName = try c.decodeIfPresent(String.self, forKey: .favoritesFolderName) ?? d.favoritesFolderName
        self.removeDownloadsInterval = try c.decodeIfPresent(String.self, forKey: .removeDownloadsInterval) ?? d.removeDownloadsInterval
        self.openSafeFilesAfterDownloading = try c.decodeIfPresent(Bool.self, forKey: .openSafeFilesAfterDownloading) ?? d.openSafeFilesAfterDownloading
        self.confirmBeforeQuitting = try c.decodeIfPresent(Bool.self, forKey: .confirmBeforeQuitting) ?? d.confirmBeforeQuitting
        self.openPagesInTabsMode = try c.decodeIfPresent(String.self, forKey: .openPagesInTabsMode) ?? d.openPagesInTabsMode
        self.autoCloseTabsMode = try c.decodeIfPresent(String.self, forKey: .autoCloseTabsMode) ?? d.autoCloseTabsMode
        self.tabBarLayout = try c.decodeIfPresent(TabBarLayoutStyle.self, forKey: .tabBarLayout) ?? d.tabBarLayout
        self.showColorInToolbar = try c.decodeIfPresent(Bool.self, forKey: .showColorInToolbar) ?? d.showColorInToolbar
        self.alwaysShowWebsiteTitlesInTabs = try c.decodeIfPresent(Bool.self, forKey: .alwaysShowWebsiteTitlesInTabs) ?? d.alwaysShowWebsiteTitlesInTabs
        self.cmdClickOpensInNewTab = try c.decodeIfPresent(Bool.self, forKey: .cmdClickOpensInNewTab) ?? d.cmdClickOpensInNewTab
        self.switchToNewTabImmediately = try c.decodeIfPresent(Bool.self, forKey: .switchToNewTabImmediately) ?? d.switchToNewTabImmediately
        self.enableCmdNumberTabSwitching = try c.decodeIfPresent(Bool.self, forKey: .enableCmdNumberTabSwitching) ?? d.enableCmdNumberTabSwitching
        self.showWebsiteIconsInTabs = try c.decodeIfPresent(Bool.self, forKey: .showWebsiteIconsInTabs) ?? d.showWebsiteIconsInTabs
        self.alwaysShowTabBar = try c.decodeIfPresent(Bool.self, forKey: .alwaysShowTabBar) ?? d.alwaysShowTabBar
        self.autoFillContacts = try c.decodeIfPresent(Bool.self, forKey: .autoFillContacts) ?? d.autoFillContacts
        self.autoFillUsernamesAndPasswords = try c.decodeIfPresent(Bool.self, forKey: .autoFillUsernamesAndPasswords) ?? d.autoFillUsernamesAndPasswords
        self.autoFillCreditCards = try c.decodeIfPresent(Bool.self, forKey: .autoFillCreditCards) ?? d.autoFillCreditCards
        self.autoFillOtherForms = try c.decodeIfPresent(Bool.self, forKey: .autoFillOtherForms) ?? d.autoFillOtherForms
        self.enableJavaScript = try c.decodeIfPresent(Bool.self, forKey: .enableJavaScript) ?? d.enableJavaScript
        self.searchEngine = try c.decodeIfPresent(SearchEngineKind.self, forKey: .searchEngine) ?? d.searchEngine
        self.useSearchEngineInPrivate = try c.decodeIfPresent(Bool.self, forKey: .useSearchEngineInPrivate) ?? d.useSearchEngineInPrivate
        self.privateSearchEngine = try c.decodeIfPresent(SearchEngineKind.self, forKey: .privateSearchEngine) ?? d.privateSearchEngine
        self.includeSearchEngineSuggestions = try c.decodeIfPresent(Bool.self, forKey: .includeSearchEngineSuggestions) ?? d.includeSearchEngineSuggestions
        self.includeSafariSuggestions = try c.decodeIfPresent(Bool.self, forKey: .includeSafariSuggestions) ?? d.includeSafariSuggestions
        self.enableQuickWebsiteSearch = try c.decodeIfPresent(Bool.self, forKey: .enableQuickWebsiteSearch) ?? d.enableQuickWebsiteSearch
        self.enableSmartSearchField = try c.decodeIfPresent(Bool.self, forKey: .enableSmartSearchField) ?? d.enableSmartSearchField
        self.preloadTopHitInBackground = try c.decodeIfPresent(Bool.self, forKey: .preloadTopHitInBackground) ?? d.preloadTopHitInBackground
        self.showStartPageInSearchField = try c.decodeIfPresent(Bool.self, forKey: .showStartPageInSearchField) ?? d.showStartPageInSearchField
        self.blockTrackersAndAds = try c.decodeIfPresent(Bool.self, forKey: .blockTrackersAndAds) ?? d.blockTrackersAndAds
        self.httpsOnlyMode = try c.decodeIfPresent(Bool.self, forKey: .httpsOnlyMode) ?? d.httpsOnlyMode
        self.fraudulentWebsiteWarning = try c.decodeIfPresent(Bool.self, forKey: .fraudulentWebsiteWarning) ?? d.fraudulentWebsiteWarning
        self.hideIPFromTrackers = try c.decodeIfPresent(Bool.self, forKey: .hideIPFromTrackers) ?? d.hideIPFromTrackers
        self.requirePasswordForLockedPrivateTabs = try c.decodeIfPresent(Bool.self, forKey: .requirePasswordForLockedPrivateTabs) ?? d.requirePasswordForLockedPrivateTabs
        self.colorScheme = try c.decodeIfPresent(BrowserColorScheme.self, forKey: .colorScheme) ?? d.colorScheme
        self.showFullWebsiteAddress = try c.decodeIfPresent(Bool.self, forKey: .showFullWebsiteAddress) ?? d.showFullWebsiteAddress
        self.useMacOSOverlayScrollbars = try c.decodeIfPresent(Bool.self, forKey: .useMacOSOverlayScrollbars) ?? d.useMacOSOverlayScrollbars
        self.toolbarConfig = try c.decodeIfPresent(ToolbarConfig.self, forKey: .toolbarConfig) ?? d.toolbarConfig
        self.extensions = try c.decodeIfPresent([BrowserExtensionInfo].self, forKey: .extensions) ?? d.extensions
        self.minimumFontSizeEnabled = try c.decodeIfPresent(Bool.self, forKey: .minimumFontSizeEnabled) ?? d.minimumFontSizeEnabled
        self.minimumFontSize = try c.decodeIfPresent(Int.self, forKey: .minimumFontSize) ?? d.minimumFontSize
        self.pressTabHighlightsWebpageItems = try c.decodeIfPresent(Bool.self, forKey: .pressTabHighlightsWebpageItems) ?? d.pressTabHighlightsWebpageItems
        self.advancedTrackingProtectionMode = try c.decodeIfPresent(String.self, forKey: .advancedTrackingProtectionMode) ?? d.advancedTrackingProtectionMode
        self.allowApplePayCheck = try c.decodeIfPresent(Bool.self, forKey: .allowApplePayCheck) ?? d.allowApplePayCheck
        self.allowPrivacyPreservingAdMeasurement = try c.decodeIfPresent(Bool.self, forKey: .allowPrivacyPreservingAdMeasurement) ?? d.allowPrivacyPreservingAdMeasurement
        self.blockAllCookies = try c.decodeIfPresent(Bool.self, forKey: .blockAllCookies) ?? d.blockAllCookies
        self.saveReadingListOffline = try c.decodeIfPresent(Bool.self, forKey: .saveReadingListOffline) ?? d.saveReadingListOffline
        self.defaultTextEncoding = try c.decodeIfPresent(String.self, forKey: .defaultTextEncoding) ?? d.defaultTextEncoding
        self.showDevelopMenu = try c.decodeIfPresent(Bool.self, forKey: .showDevelopMenu) ?? d.showDevelopMenu
        self.userAgentPreset = try c.decodeIfPresent(UserAgentPreset.self, forKey: .userAgentPreset) ?? d.userAgentPreset
        self.customUserAgent = try c.decodeIfPresent(String.self, forKey: .customUserAgent) ?? d.customUserAgent
        self.enableSmoothScrolling200Hz = try c.decodeIfPresent(Bool.self, forKey: .enableSmoothScrolling200Hz) ?? d.enableSmoothScrolling200Hz
        self.enableHardwareGPU = try c.decodeIfPresent(Bool.self, forKey: .enableHardwareGPU) ?? d.enableHardwareGPU
    }

    public var effectiveUserAgent: String? {
        switch userAgentPreset {
        case .safari26, .chrome:
            return userAgentPreset.defaultUserAgent
        case .custom:
            let trimmed = customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    public var enabledExtensionDirectories: [String] {
        extensions.filter(\.isEnabled).map(\.directoryPath)
    }

    public var downloadsDirectoryURL: URL {
        URL(fileURLWithPath: downloadsFolderPath, isDirectory: true)
    }
}

// MARK: - Recent Search & Autocomplete Suggestion

public struct RecentSearchRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var query: String
    public var timestamp: Date

    public init(id: UUID = UUID(), query: String, timestamp: Date = Date()) {
        self.id = id
        self.query = query
        self.timestamp = timestamp
    }

    /// Native macOS 26 Safari relative age string (`34 秒钟前`, `2 分钟前`, etc.).
    public func relativeTimestampText(now: Date = Date()) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(timestamp)))
        if elapsed < 5 {
            return "刚刚"
        } else if elapsed < 60 {
            return "\(elapsed) 秒钟前"
        } else if elapsed < 3600 {
            return "\(elapsed / 60) 分钟前"
        } else if elapsed < 86_400 {
            return "\(elapsed / 3600) 小时前"
        } else {
            return "\(elapsed / 86_400) 天前"
        }
    }
}

public struct AddressBarSuggestion: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case topHit
        case recentSearch
        case bookmark
        case history
        case search
    }

    /// Deterministic stable identity so SwiftUI `ForEach` never destroys/recreates rows on re-renders.
    public let id: String
    public var kind: Kind
    public var title: String
    public var subtitle: String
    public var urlString: String
    public var systemImage: String
    public var sectionTitle: String

    public init(
        id: String? = nil,
        kind: Kind,
        title: String,
        subtitle: String,
        urlString: String,
        systemImage: String,
        sectionTitle: String = ""
    ) {
        self.id = id ?? "\(kind.rawValue)|\(urlString.lowercased())|\(title.lowercased())"
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.urlString = urlString
        self.systemImage = systemImage
        self.sectionTitle = sectionTitle
    }
}

public struct AddressBarSuggestionSection: Identifiable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var items: [AddressBarSuggestion]

    public init(id: String? = nil, title: String, items: [AddressBarSuggestion]) {
        self.id = id ?? title
        self.title = title
        self.items = items
    }
}
