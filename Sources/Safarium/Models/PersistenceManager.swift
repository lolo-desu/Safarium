import Foundation

/// Handles atomic JSON persistence in `~/Library/Application Support/Safarium/`
/// and bookmark importing from macOS Safari & Google Chrome.
public final class PersistenceManager: @unchecked Sendable {
    public static let shared = PersistenceManager()

    public let baseDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let fileManager = FileManager.default

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            self.baseDirectory = appSupport.appendingPathComponent("Safarium", isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        ensureBaseDirectory()
    }

    public func ensureBaseDirectory() {
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    public func fileURL(named filename: String) -> URL {
        baseDirectory.appendingPathComponent(filename, isDirectory: false)
    }

    public func save<T: Encodable>(_ value: T, to filename: String) {
        ensureBaseDirectory()
        let url = fileURL(named: filename)
        do {
            let data = try encoder.encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("[Safarium Persistence] Failed to save %@: %@", filename, error.localizedDescription)
        }
    }

    public func load<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = fileURL(named: filename)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try decoder.decode(type, from: data)
        } catch {
            NSLog("[Safarium Persistence] Failed to load %@: %@", filename, error.localizedDescription)
            return nil
        }
    }

    // MARK: - Default Seed Data

    public static func defaultBookmarks() -> [BookmarkItem] {
        let favoritesFolder = BookmarkItem.folder(
            title: "个人收藏",
            children: [
                .favorite(title: "Apple", urlString: "https://www.apple.com", iconColorHex: "#1D1D1F"),
                .favorite(title: "GitHub", urlString: "https://github.com", iconColorHex: "#24292F"),
                .favorite(title: "Bilibili", urlString: "https://www.bilibili.com", iconColorHex: "#FB7299"),
                .favorite(title: "Google", urlString: "https://www.google.com", iconColorHex: "#4285F4"),
                .favorite(title: "YouTube", urlString: "https://www.youtube.com", iconColorHex: "#FF0033"),
                .favorite(title: "Wikipedia", urlString: "https://www.wikipedia.org", iconColorHex: "#636466"),
                .favorite(title: "百度", urlString: "https://www.baidu.com", iconColorHex: "#2932E1"),
                .favorite(title: "MDN Web Docs", urlString: "https://developer.mozilla.org", iconColorHex: "#0060DF")
            ]
        )

        let devFolder = BookmarkItem.folder(
            title: "开发资源",
            children: [
                BookmarkItem(title: "Apple Developer", urlString: "https://developer.apple.com", iconColorHex: "#007AFF"),
                BookmarkItem(title: "Swift.org", urlString: "https://www.swift.org", iconColorHex: "#F05138"),
                BookmarkItem(title: "Chromium", urlString: "https://www.chromium.org", iconColorHex: "#4587F3"),
                BookmarkItem(title: "Hacker News", urlString: "https://news.ycombinator.com", iconColorHex: "#FF6600")
            ]
        )

        return [favoritesFolder, devFolder]
    }

    public static func defaultReadingList() -> [ReadingListItem] {
        [
            ReadingListItem(
                title: "WebKit & Modern Web Standards",
                urlString: "https://webkit.org/blog/",
                summary: "探索现代 Web 渲染、排版与隐私保护技术的最新进展。",
                domain: "webkit.org",
                isRead: false
            ),
            ReadingListItem(
                title: "Swift Language Guide",
                urlString: "https://docs.swift.org/swift-book/",
                summary: "Swift 语言官方文档，涵盖并发、协议与 macOS 原生应用开发。",
                domain: "docs.swift.org",
                isRead: false
            )
        ]
    }

    public static func defaultTabGroups() -> [TabGroup] {
        [
            TabGroup(name: "工作与开发", iconName: "hammer"),
            TabGroup(name: "阅读与灵感", iconName: "sparkles")
        ]
    }
}

// MARK: - Safari & Chrome Bookmark Importer

public enum BookmarkImportResult: Sendable {
    case success(importedCount: Int, folder: BookmarkItem)
    case empty(message: String)
    case failure(message: String)
}

public enum BookmarkImporter {
    /// Imports bookmarks from native macOS Safari (`~/Library/Safari/Bookmarks.plist`).
    public static func importFromSafari() -> BookmarkImportResult {
        let path = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Safari/Bookmarks.plist")
        return importFromSafariPlist(at: URL(fileURLWithPath: path))
    }

    public static func importFromSafariPlist(at url: URL) -> BookmarkImportResult {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            return .failure(message: "无法读取 Safari 书签文件（需要在“系统设置 → 隐私与安全性 → 完全磁盘访问权限”中授权 Safarium，或手动选择导出的书签文件）。")
        }
        do {
            let data = try Data(contentsOf: url)
            guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                return .failure(message: "Safari Bookmarks.plist 格式无效。")
            }
            var count = 0
            let parsedChildren = parseSafariNodeChildren(plist, importedCount: &count)
            if count == 0 {
                return .empty(message: "未在 Safari 中找到可导入的书签。")
            }
            let folder = BookmarkItem.folder(title: "从 Safari 导入", children: parsedChildren)
            return .success(importedCount: count, folder: folder)
        } catch {
            return .failure(message: "读取 Safari 书签失败：\(error.localizedDescription)")
        }
    }

    private static func parseSafariNodeChildren(_ dict: [String: Any], importedCount: inout Int) -> [BookmarkItem] {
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
                if title == "com.apple.ReadingList" || title == "History" { continue }
                let subItems = parseSafariNodeChildren(child, importedCount: &importedCount)
                if !subItems.isEmpty {
                    let displayTitle: String
                    if title == "BookmarksBar" {
                        displayTitle = "个人收藏栏"
                    } else if title == "BookmarksMenu" {
                        displayTitle = "书签菜单"
                    } else {
                        displayTitle = title
                    }
                    results.append(BookmarkItem.folder(title: displayTitle, children: subItems))
                }
            }
        }
        return results
    }

    /// Imports bookmarks from Google Chrome (`~/Library/Application Support/Google/Chrome/Default/Bookmarks`).
    public static func importFromChrome() -> BookmarkImportResult {
        let path = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Application Support/Google/Chrome/Default/Bookmarks")
        return importFromChromeJSON(at: URL(fileURLWithPath: path))
    }

    public static func importFromChromeJSON(at url: URL) -> BookmarkImportResult {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            return .failure(message: "未找到 Google Chrome 书签文件（\(url.path)）。")
        }
        do {
            let data = try Data(contentsOf: url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let roots = json["roots"] as? [String: Any]
            else {
                return .failure(message: "Chrome 书签 JSON 格式无效。")
            }

            var count = 0
            var topFolders: [BookmarkItem] = []
            for key in ["bookmark_bar", "other", "synced"] {
                if let rootNode = roots[key] as? [String: Any] {
                    let items = parseChromeChildren(rootNode, importedCount: &count)
                    if !items.isEmpty {
                        let name = (rootNode["name"] as? String) ?? key
                        topFolders.append(BookmarkItem.folder(title: name, children: items))
                    }
                }
            }
            if count == 0 {
                return .empty(message: "未在 Google Chrome 中找到可导入的书签。")
            }
            let folder = BookmarkItem.folder(title: "从 Chrome 导入", children: topFolders)
            return .success(importedCount: count, folder: folder)
        } catch {
            return .failure(message: "读取 Chrome 书签失败：\(error.localizedDescription)")
        }
    }

    private static func parseChromeChildren(_ node: [String: Any], importedCount: inout Int) -> [BookmarkItem] {
        guard let children = node["children"] as? [[String: Any]] else { return [] }
        var results: [BookmarkItem] = []
        for child in children {
            let type = child["type"] as? String ?? ""
            let name = (child["name"] as? String) ?? "未命名"
            if type == "url", let urlString = child["url"] as? String, !urlString.isEmpty {
                importedCount += 1
                results.append(BookmarkItem(title: name, urlString: urlString, isFolder: false))
            } else if type == "folder" {
                let subItems = parseChromeChildren(child, importedCount: &importedCount)
                if !subItems.isEmpty {
                    results.append(BookmarkItem.folder(title: name, children: subItems))
                }
            }
        }
        return results
    }
}
