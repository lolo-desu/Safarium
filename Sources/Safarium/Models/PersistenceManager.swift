import Foundation

public protocol FastJSONEncodable { func encodeFastJSONBytes() -> Data }
public protocol FastJSONElementEncodable: FastJSONEncodable { func appendFastJSON(to buf: inout [UInt8]) }
public extension FastJSONElementEncodable {
    func encodeFastJSONBytes() -> Data { var b: [UInt8] = []; b.reserveCapacity(192); appendFastJSON(to: &b); return Data(b) }
}

public enum FastJSON {
    private static let hex: StaticString = "0123456789ABCDEF"
    @inline(__always) public static func appendBool(_ v: Bool, to buf: inout [UInt8]) {
        buf.append(contentsOf: v ? "true".utf8 : "false".utf8)
    }
    @inline(__always) public static func appendString(_ s: String, to buf: inout [UInt8]) {
        buf.append(0x22)
        let write: (UnsafeBufferPointer<UInt8>) -> Void = { p in
            if !(0..<p.count).contains(where: { p[$0] < 0x20 || p[$0] == 0x22 || p[$0] == 0x5C }) { buf.append(contentsOf: p); return }
            hex.withUTF8Buffer { h in for i in 0..<p.count { let b = p[i]; switch b {
                case 0x22: buf.append(contentsOf: [0x5C, 0x22]); case 0x5C: buf.append(contentsOf: [0x5C, 0x5C])
                case 0x08: buf.append(contentsOf: [0x5C, 0x62]); case 0x0C: buf.append(contentsOf: [0x5C, 0x66])
                case 0x0A: buf.append(contentsOf: [0x5C, 0x6E]); case 0x0D: buf.append(contentsOf: [0x5C, 0x72])
                case 0x09: buf.append(contentsOf: [0x5C, 0x74])
                case 0..<0x20: buf.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, h[Int(b >> 4)], h[Int(b & 0x0F)]])
                default: buf.append(b)
            } } }
        }
        if s.utf8.withContiguousStorageIfAvailable(write) == nil { var copy = s; copy.withUTF8(write) }
        buf.append(0x22)
    }
    @inline(__always) public static func appendUUID(_ id: UUID, to buf: inout [UInt8]) {
        buf.append(0x22)
        hex.withUTF8Buffer { h in withUnsafeBytes(of: id.uuid) { raw in for i in 0..<16 {
            if i == 4 || i == 6 || i == 8 || i == 10 { buf.append(0x2D) }
            let b = raw[i]; buf.append(h[Int(b >> 4)]); buf.append(h[Int(b & 0x0F)])
        } } }
        buf.append(0x22)
    }
    @inline(__always) public static func appendInt(_ v: Int, to buf: inout [UInt8]) {
        if v == 0 { buf.append(0x30); return }
        if v == Int.min { buf.append(contentsOf: String(v).utf8); return }
        var n = v; if n < 0 { buf.append(0x2D); n = -n }
        var tmp = (UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0),UInt8(0))
        var count = 0
        withUnsafeMutableBytes(of: &tmp) { p in
            while n > 0 { p[count] = 0x30 &+ UInt8(n % 10); n /= 10; count += 1 }
            for i in stride(from: count - 1, through: 0, by: -1) { buf.append(p[i]) }
        }
    }
    @inline(__always) public static func appendDouble(_ v: Double, to buf: inout [UInt8]) {
        guard v.isFinite else { buf.append(0x30); return }
        if v == v.rounded(.towardZero) && abs(v) < 9e15 { appendInt(Int(v), to: &buf) } else { buf.append(contentsOf: String(v).utf8) }
    }
}

/// Thread-safe coalesced atomic JSON persistence and Safari/Chrome bookmark importer.
public final class PersistenceManager: @unchecked Sendable {
    public static let shared = PersistenceManager()
    public let baseDirectory: URL
    private let ioQueue = DispatchQueue(label: "com.safarium.persistence.io", qos: .utility)
    private let stateLock = NSLock(), fileManager = FileManager.default, debounceMs = 180
    private var pendingWrites: [String: (gen: UInt64, encode: @Sendable (JSONEncoder) throws -> Data)] = [:]
    private var writeGenerations: [String: UInt64] = [:]
    private var isFlushScheduled = false, dirEnsured = false
    private static let isoLock = NSLock()
    private static let isoBasic: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private static let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private struct PendingBox<T>: @unchecked Sendable { let value: T }
    public init(baseDirectory: URL? = nil) {
        self.baseDirectory = baseDirectory ?? (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)).appendingPathComponent("Safarium", isDirectory: true)
        ensureBaseDirectory()
    }
    public var hasPendingWrites: Bool { stateLock.lock(); defer { stateLock.unlock() }; return !pendingWrites.isEmpty }
    public func ensureBaseDirectory() { try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true); stateLock.lock(); dirEnsured = true; stateLock.unlock() }
    public func fileURL(named filename: String) -> URL { baseDirectory.appendingPathComponent(filename, isDirectory: false) }
    public func save<T: Encodable>(_ value: T, to filename: String) { save(value, to: filename, synchronous: false) }
    public func save<T: Encodable>(_ value: T, to filename: String, synchronous: Bool) {
        let encodeClosure: @Sendable (JSONEncoder) throws -> Data
        if let fast = value as? any FastJSONEncodable { let b = PendingBox(value: fast); encodeClosure = { _ in b.value.encodeFastJSONBytes() } }
        else { let b = PendingBox(value: value); encodeClosure = { encoder in try encoder.encode(b.value) } }
        var scheduleAsync = false
        stateLock.lock()
        let nextGen = (writeGenerations[filename] ?? 0) &+ 1; writeGenerations[filename] = nextGen; pendingWrites[filename] = (nextGen, encodeClosure)
        if !synchronous && !isFlushScheduled { isFlushScheduled = true; scheduleAsync = true }
        stateLock.unlock()
        if synchronous { flushSync() } else if scheduleAsync { ioQueue.asyncAfter(deadline: .now() + .milliseconds(debounceMs)) { [weak self] in self?.flushPendingOnIOQueue() } }
    }
    public func flushSync() { ioQueue.sync { self.flushPendingOnIOQueue() } }
    private func flushPendingOnIOQueue() {
        stateLock.lock(); isFlushScheduled = false; let batch = pendingWrites, ensured = dirEnsured; stateLock.unlock()
        guard !batch.isEmpty else { return }; if !ensured { ensureBaseDirectory() }
        var encoder: JSONEncoder?
        for (filename, item) in batch {
            do {
                let enc = encoder ?? { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; encoder = e; return e }()
                try item.encode(enc).write(to: fileURL(named: filename), options: .atomic)
                stateLock.lock(); if pendingWrites[filename]?.gen == item.gen { pendingWrites.removeValue(forKey: filename) }; stateLock.unlock()
            } catch { stateLock.lock(); dirEnsured = false; stateLock.unlock(); NSLog("[Safarium Persistence] Failed to save %@: %@", filename, error.localizedDescription) }
        }
    }
    public func load<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = fileURL(named: filename); guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .custom { decoder in
                let c = try decoder.singleValueContainer()
                if let seconds = try? c.decode(Double.self) { return Date(timeIntervalSince1970: seconds) }
                let iso = try c.decode(String.self); Self.isoLock.lock(); defer { Self.isoLock.unlock() }
                if let date = Self.isoBasic.date(from: iso) ?? Self.isoFrac.date(from: iso) { return date }
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid date value: \(iso)")
            }
            return try dec.decode(type, from: Data(contentsOf: url))
        } catch { NSLog("[Safarium Persistence] Failed to load %@: %@", filename, error.localizedDescription); return nil }
    }
    public static func defaultBookmarks() -> [BookmarkItem] {
        [.folder(title: "个人收藏", children: [
            .favorite(title: "Apple", urlString: "https://www.apple.com", iconColorHex: "#1D1D1F"), .favorite(title: "GitHub", urlString: "https://github.com", iconColorHex: "#24292F"),
            .favorite(title: "Bilibili", urlString: "https://www.bilibili.com", iconColorHex: "#FB7299"), .favorite(title: "Google", urlString: "https://www.google.com", iconColorHex: "#4285F4"),
            .favorite(title: "YouTube", urlString: "https://www.youtube.com", iconColorHex: "#FF0033"), .favorite(title: "Wikipedia", urlString: "https://www.wikipedia.org", iconColorHex: "#636466"),
            .favorite(title: "百度", urlString: "https://www.baidu.com", iconColorHex: "#2932E1"), .favorite(title: "MDN Web Docs", urlString: "https://developer.mozilla.org", iconColorHex: "#0060DF")
        ]),
        .folder(title: "开发资源", children: [
            BookmarkItem(title: "Apple Developer", urlString: "https://developer.apple.com", iconColorHex: "#007AFF"), BookmarkItem(title: "Swift.org", urlString: "https://www.swift.org", iconColorHex: "#F05138"),
            BookmarkItem(title: "Chromium", urlString: "https://www.chromium.org", iconColorHex: "#4587F3"), BookmarkItem(title: "Hacker News", urlString: "https://news.ycombinator.com", iconColorHex: "#FF6600")
        ])]
    }
    public static func defaultReadingList() -> [ReadingListItem] {
        [ReadingListItem(title: "WebKit & Modern Web Standards", urlString: "https://webkit.org/blog/", summary: "探索现代 Web 渲染、排版与隐私保护技术的最新进展。", domain: "webkit.org"),
         ReadingListItem(title: "Swift Language Guide", urlString: "https://docs.swift.org/swift-book/", summary: "Swift 语言官方文档，涵盖并发、协议与 macOS 原生应用开发。", domain: "docs.swift.org")]
    }
    public static func defaultTabGroups() -> [TabGroup] { [] }
}

// MARK: - Safari & Chrome Bookmark Importer
public struct SafariLibraryImportPayload: Sendable {
    public var favorites, bookmarks: [BookmarkItem]; public var readingList: [ReadingListItem]; public var totalImportedCount: Int
    public init(favorites: [BookmarkItem], bookmarks: [BookmarkItem], readingList: [ReadingListItem], totalImportedCount: Int) {
        self.favorites = favorites; self.bookmarks = bookmarks; self.readingList = readingList; self.totalImportedCount = totalImportedCount
    }
}
public enum SafariLibraryImportResult: Sendable { case success(SafariLibraryImportPayload), empty(message: String), failure(message: String) }
public enum BookmarkImportResult: Sendable { case success(importedCount: Int, folder: BookmarkItem), empty(message: String), failure(message: String) }

public enum BookmarkImporter {
    public static var defaultSafariBookmarksURL: URL {
        if let c = ProcessInfo.processInfo.environment["SAFARIUM_SAFARI_BOOKMARKS_PLIST"]?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty { return URL(fileURLWithPath: c) }
        return URL(fileURLWithPath: (NSHomeDirectory() as NSString).appendingPathComponent("Library/Safari/Bookmarks.plist"))
    }
    public static func importFullSafariLibrary(at url: URL = defaultSafariBookmarksURL) -> SafariLibraryImportResult {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            return .failure(message: "无法读取 Safari 书签文件（需要在“系统设置 → 隐私与安全性 → 完全磁盘访问权限”中授权 Safarium，或手动选择导出的书签文件）。")
        }
        do {
            guard let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any] else { return .failure(message: "Safari Bookmarks.plist 格式无效。") }
            var favorites: [BookmarkItem] = [], tree: [BookmarkItem] = [], readingList: [ReadingListItem] = [], total = 0
            for child in (plist["Children"] as? [[String: Any]] ?? []) {
                let wt = child["WebBookmarkType"] as? String ?? "", raw = (child["Title"] as? String) ?? ""
                if wt == "WebBookmarkTypeList" {
                    if raw == "History" { continue }
                    if raw == "com.apple.ReadingList" { let p = parseSafariReadingList(child); readingList.append(contentsOf: p); total += p.count }
                    else {
                        var count = 0; let isBar = (raw == "BookmarksBar"), items = parseSafariChildren(child, markAsFavorite: isBar, importedCount: &count)
                        if isBar { favorites.append(contentsOf: items.filter { !$0.isFolder }); tree.insert(.folder(title: "个人收藏", children: items), at: 0); total += count }
                        else if !items.isEmpty { tree.append(.folder(title: raw == "BookmarksMenu" ? "书签菜单" : (raw.isEmpty ? "文件夹" : raw), children: items)); total += count }
                    }
                } else if wt == "WebBookmarkTypeLeaf", let u = child["URLString"] as? String, !u.isEmpty {
                    tree.append(BookmarkItem(title: ((child["URIDictionary"] as? [String: Any])?["title"] as? String) ?? SafariumURL.displayDomain(for: u), urlString: u)); total += 1
                }
            }
            if total == 0 && tree.isEmpty && readingList.isEmpty { return .empty(message: "未在 Safari 中找到可导入的个人收藏、书签或阅读列表。") }
            return .success(SafariLibraryImportPayload(favorites: favorites, bookmarks: tree, readingList: readingList, totalImportedCount: total))
        } catch { return .failure(message: "读取 Safari 书签失败：\(error.localizedDescription)") }
    }
    public static func importFromSafari() -> BookmarkImportResult { importFromSafariPlist(at: defaultSafariBookmarksURL) }
    public static func importFromSafariPlist(at url: URL) -> BookmarkImportResult {
        switch importFullSafariLibrary(at: url) {
        case let .success(p): return .success(importedCount: p.totalImportedCount, folder: .folder(title: "从 Safari 导入", children: p.bookmarks))
        case let .empty(m): return .empty(message: m); case let .failure(m): return .failure(message: m)
        }
    }
    private static func parseSafariReadingList(_ dict: [String: Any]) -> [ReadingListItem] {
        (dict["Children"] as? [[String: Any]] ?? []).compactMap { c in
            guard (c["WebBookmarkType"] as? String) == "WebBookmarkTypeLeaf", let u = c["URLString"] as? String, !u.isEmpty else { return nil }
            let uri = c["URIDictionary"] as? [String: Any], rl = c["ReadingList"] as? [String: Any]
            return ReadingListItem(title: (uri?["title"] as? String) ?? SafariumURL.displayDomain(for: u), urlString: u, summary: (rl?["PreviewText"] as? String) ?? "",
                                   domain: SafariumURL.displayDomain(for: u), isRead: (rl?["DateLastViewed"] as? Date) != nil, addedAt: (rl?["DateAdded"] as? Date) ?? Date())
        }
    }
    private static func parseSafariChildren(_ dict: [String: Any], markAsFavorite: Bool = false, importedCount: inout Int) -> [BookmarkItem] {
        (dict["Children"] as? [[String: Any]] ?? []).compactMap { c in
            switch c["WebBookmarkType"] as? String {
            case "WebBookmarkTypeLeaf":
                guard let u = c["URLString"] as? String, !u.isEmpty else { return nil }; importedCount += 1
                return BookmarkItem(title: ((c["URIDictionary"] as? [String: Any])?["title"] as? String) ?? SafariumURL.displayDomain(for: u), urlString: u, isFavorite: markAsFavorite)
            case "WebBookmarkTypeList":
                let raw = (c["Title"] as? String) ?? "文件夹"; if raw == "com.apple.ReadingList" || raw == "History" { return nil }
                let sub = parseSafariChildren(c, importedCount: &importedCount); guard !sub.isEmpty else { return nil }
                return .folder(title: raw == "BookmarksBar" ? "个人收藏" : (raw == "BookmarksMenu" ? "书签菜单" : raw), children: sub)
            default: return nil
            }
        }
    }
    public static func importFromChrome() -> BookmarkImportResult {
        importFromChromeJSON(at: URL(fileURLWithPath: (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/Google/Chrome/Default/Bookmarks")))
    }
    public static func importFromChromeJSON(at url: URL) -> BookmarkImportResult {
        guard FileManager.default.isReadableFile(atPath: url.path) else { return .failure(message: "未找到 Google Chrome 书签文件（\(url.path)）。") }
        do {
            guard let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], let roots = json["roots"] as? [String: Any] else {
                return .failure(message: "Chrome 书签 JSON 格式无效。")
            }
            var count = 0
            let top = ["bookmark_bar", "other", "synced"].compactMap { key -> BookmarkItem? in
                guard let node = roots[key] as? [String: Any] else { return nil }
                let items = parseChromeChildren(node, importedCount: &count); return items.isEmpty ? nil : .folder(title: (node["name"] as? String) ?? key, children: items)
            }
            return count == 0 ? .empty(message: "未在 Google Chrome 中找到可导入的书签。") : .success(importedCount: count, folder: .folder(title: "从 Chrome 导入", children: top))
        } catch { return .failure(message: "读取 Chrome 书签失败：\(error.localizedDescription)") }
    }
    private static func parseChromeChildren(_ node: [String: Any], importedCount: inout Int) -> [BookmarkItem] {
        (node["children"] as? [[String: Any]] ?? []).compactMap { c in
            let type = c["type"] as? String ?? "", name = (c["name"] as? String) ?? "未命名"
            if type == "url", let u = c["url"] as? String, !u.isEmpty { importedCount += 1; return BookmarkItem(title: name, urlString: u) }
            if type == "folder" { let sub = parseChromeChildren(c, importedCount: &importedCount); return sub.isEmpty ? nil : .folder(title: name, children: sub) }
            return nil
        }
    }
}
