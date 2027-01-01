import AppKit
import Foundation

// MARK: - URL Utilities & Zero-Allocation UTF-8 Scanners
public enum SafariumURL {
    public static let startPage = "safarium://start"
    public static let blankPage = "about:blank"
    public static let safeAutoOpenExtensions: Set<String> = [
        "pdf", "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff",
        "mp4", "mov", "m4v", "mp3", "m4a", "wav", "aac", "txt", "rtf", "md", "csv", "zip", "gz", "tar"
    ]
    @inline(__always) private static func asciiLower(_ b: UInt8) -> UInt8 { (b >= 65 && b <= 90) ? (b &+ 32) : b }
    @inline(__always) private static func isASCIIWS(_ b: UInt8) -> Bool { b == 0x20 || (b >= 0x09 && b <= 0x0D) }
    @inline(__always) private static func maybeUniWS(_ b: UInt8) -> Bool { b == 0xC2 || b == 0xE1 || b == 0xE2 || b == 0xE3 || b == 0xEF }
    @inline(__always) private static func isQueryAllowed(_ b: UInt8) -> Bool {
        b < 64 ? ((UInt64(0xAFFFFFD200000000) & (UInt64(1) &<< UInt64(b))) != 0)
               : (b < 128 && ((UInt64(0x47FFFFFE87FFFFFF) & (UInt64(1) &<< UInt64(b &- 64))) != 0))
    }
    @inline(__always) private static func withUTF8Bytes<R>(_ s: String, _ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
        if let r = s.utf8.withContiguousStorageIfAvailable(body) { return r }
        var copy = s; return copy.withUTF8(body)
    }
    @inline(__always) private static func trimBounds(_ buf: UnsafeBufferPointer<UInt8>) -> (Int, Int)? {
        var lo = 0, hi = buf.count
        while lo < hi {
            let b = buf[lo]
            if b < 0x80 { if isASCIIWS(b) { lo += 1 } else { break } } else if maybeUniWS(b) { return nil } else { break }
        }
        while lo < hi {
            let b = buf[hi - 1]
            if b < 0x80 { if isASCIIWS(b) { hi -= 1 } else { break } }
            else { var p = hi - 1; while p > lo && (buf[p] & 0xC0) == 0x80 { p -= 1 }; if maybeUniWS(buf[p]) { return nil } else { break } }
        }
        return (lo, hi)
    }
    @inline(__always) private static func matchASCII(_ buf: UnsafeBufferPointer<UInt8>, _ lo: Int, _ hi: Int, _ target: StaticString, mode: Int) -> Bool {
        let n = target.utf8CodeUnitCount, len = hi - lo
        guard mode == 0 ? (len == n) : (len >= n) else { return false }
        let start = mode == 2 ? (hi - n) : lo
        return target.withUTF8Buffer { t in
            for i in 0..<n where asciiLower(buf[start + i]) != t[i] { return false }
            return true
        }
    }
    private static func parseASCIIURL(_ buf: UnsafeBufferPointer<UInt8>) -> (valid: Bool, fallback: Bool, schemeEnd: Int, hostStart: Int, hostEnd: Int) {
        let n = buf.count; var colon = -1
        for i in 0..<n {
            let b = buf[i]
            if b >= 0x80 {
                for k in 0..<n where k + 2 < n && buf[k] == 0x3A && buf[k + 1] == 0x2F && buf[k + 2] == 0x2F { return (false, true, 0, 0, 0) }
                return (true, false, 0, 0, 0)
            }
            if b <= 0x20 || b == 0x7F || b == 0x3C || b == 0x3E || b == 0x22 || b == 0x7B || b == 0x7D || b == 0x7C || b == 0x5C || b == 0x5E || b == 0x60 { return (false, false, 0, 0, 0) }
            if colon < 0 && b == 0x3A { colon = i }
        }
        guard colon >= 0 else { return (true, false, 0, 0, 0) }
        guard colon > 0, (buf[0] >= 65 && buf[0] <= 90) || (buf[0] >= 97 && buf[0] <= 122),
              (1..<colon).allSatisfy({ let b = buf[$0]; return (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 0x2B || b == 0x2D || b == 0x2E })
        else { return (false, false, 0, 0, 0) }
        guard colon + 2 < n && buf[colon + 1] == 0x2F && buf[colon + 2] == 0x2F else { return (true, false, colon, 0, 0) }
        let authStart = colon + 3, authEnd = (authStart..<n).first(where: { buf[$0] == 0x2F || buf[$0] == 0x3F || buf[$0] == 0x23 }) ?? n
        let hpStart = (authStart..<authEnd).last(where: { buf[$0] == 0x40 }).map { $0 + 1 } ?? authStart
        guard hpStart < authEnd else { return (true, false, colon, 0, 0) }
        if buf[hpStart] == 0x5B {
            guard let close = ((hpStart + 1)..<authEnd).first(where: { buf[$0] == 0x5D }) else { return (false, false, 0, 0, 0) }
            if close + 1 < authEnd, !(buf[close + 1] == 0x3A && ((close + 2)..<authEnd).allSatisfy({ buf[$0] >= 0x30 && buf[$0] <= 0x39 })) { return (false, false, 0, 0, 0) }
            return (true, false, colon, hpStart + 1, close)
        }
        let portColon = (hpStart..<authEnd).first(where: { buf[$0] == 0x3A }), hostEnd = portColon ?? authEnd
        if let pc = portColon, !((pc + 1)..<authEnd).allSatisfy({ buf[$0] >= 0x30 && buf[$0] <= 0x39 }) { return (false, false, 0, 0, 0) }
        if (hpStart..<hostEnd).contains(where: { buf[$0] == 0x5B || buf[$0] == 0x5D }) { return (false, false, 0, 0, 0) }
        return (true, false, colon, hpStart, hostEnd)
    }
    private enum InputKind { case empty, startPage, blankPage, explicitScheme, localHost, domainLike, search }
    private static func classifyBytes(_ rawInput: String, _ buf: UnsafeBufferPointer<UInt8>, trimmed: Bool = false) -> (lo: Int, hi: Int, kind: InputKind)? {
        let lo: Int, hi: Int
        if trimmed { lo = 0; hi = buf.count } else if let b = trimBounds(buf) { (lo, hi) = b } else { return nil }
        if lo >= hi { return (lo, hi, .empty) }
        if hi - lo == 16 && matchASCII(buf, lo, hi, "safarium://start", mode: 0) { return (lo, hi, .startPage) }
        if hi - lo == 11 && matchASCII(buf, lo, hi, "about:blank", mode: 0) { return (lo, hi, .blankPage) }
        var hasDot = false, hasSpace = false
        for i in lo..<hi {
            let b = buf[i]
            if b == 0x3A && i + 2 < hi && buf[i + 1] == 0x2F && buf[i + 2] == 0x2F { return (lo, hi, .explicitScheme) }
            if b == 0x20 { hasSpace = true } else if b == 0x2E { hasDot = true }
        }
        if matchASCII(buf, lo, hi, "localhost", mode: 1) || matchASCII(buf, lo, hi, "127.0.0.1", mode: 1) || matchASCII(buf, lo, hi, "[::1]", mode: 1) { return (lo, hi, .localHost) }
        if !hasSpace && hasDot {
            let hostEnd = (lo..<hi).first(where: { buf[$0] == 0x2F }) ?? hi
            var segs = 0, ls = lo, le = lo, i = lo
            while i < hostEnd {
                while i < hostEnd && buf[i] == 0x2E { i += 1 }; if i == hostEnd { break }
                ls = i; while i < hostEnd && buf[i] != 0x2E { i += 1 }; le = i; segs += 1
            }
            if segs >= 2 && (le - ls) >= 2 {
                if (ls..<le).allSatisfy({ buf[$0] < 0x80 }) {
                    if (ls..<le).allSatisfy({ let c = buf[$0]; return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 0x3A }) { return (lo, hi, .domainLike) }
                } else {
                    let u = rawInput.utf8
                    if rawInput[u.index(u.startIndex, offsetBy: ls)..<u.index(u.startIndex, offsetBy: le)].allSatisfy({ $0.isLetter || $0.isNumber || $0 == ":" }) { return (lo, hi, .domainLike) }
                }
            }
        }
        return (lo, hi, .search)
    }
    public static func isStartPage(_ urlString: String) -> Bool {
        if let fast = withUTF8Bytes(urlString, { buf -> Bool? in
            guard let (lo, hi) = trimBounds(buf) else { return nil }
            return lo >= hi || ((hi - lo == 16 || hi - lo == 17) && (matchASCII(buf, lo, hi, "safarium://start", mode: 0) || matchASCII(buf, lo, hi, "safarium://start/", mode: 0)))
        }) { return fast }
        let t = urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); return t.isEmpty || t == startPage || t == "safarium://start/"
    }
    public static func displayDomain(for urlString: String) -> String {
        let res = withUTF8Bytes(urlString) { buf -> (fallback: Bool, value: String?) in
            if buf.count == 0 { return (false, "起始页") }
            if (buf[0] <= 0x20 || asciiLower(buf[0]) == 0x73 || maybeUniWS(buf[0])), isStartPage(urlString) { return (false, "起始页") }
            if buf.count == 11 && urlString == blankPage { return (false, "") }
            let p = parseASCIIURL(buf); if p.fallback { return (true, nil) }
            guard p.valid, p.hostStart < p.hostEnd else { return (false, urlString) }
            var hs = p.hostStart; if p.hostEnd - hs >= 4 && buf[hs] == 0x77 && buf[hs + 1] == 0x77 && buf[hs + 2] == 0x77 && buf[hs + 3] == 0x2E { hs += 4 }
            return (false, (hs == 0 && p.hostEnd == buf.count) ? urlString : String(decoding: buf[hs..<p.hostEnd], as: UTF8.self))
        }
        if !res.fallback { return res.value ?? urlString }
        guard let host = URL(string: urlString)?.host, !host.isEmpty else { return urlString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
    private static func normalizeTrimmed(_ s: String, _ buf: UnsafeBufferPointer<UInt8>, searchEngine: SearchEngineKind, trimmed: Bool) -> String? {
        guard let (lo, hi, kind) = classifyBytes(s, buf, trimmed: trimmed) else { return nil }
        switch kind {
        case .empty, .startPage: return startPage; case .blankPage: return blankPage
        case .explicitScheme: return (lo == 0 && hi == buf.count) ? s : String(decoding: buf[lo..<hi], as: UTF8.self)
        case .localHost: return buildPrefixed("http://", buf, lo, hi); case .domainLike: return buildPrefixed("https://", buf, lo, hi)
        case .search: return buildSearchURL(searchEngine.searchPrefix, buf, lo, hi)
        }
    }
    public static func normalizedURLOrSearch(_ rawInput: String, searchEngine: SearchEngineKind) -> String {
        if let fast = withUTF8Bytes(rawInput, { normalizeTrimmed(rawInput, $0, searchEngine: searchEngine, trimmed: false) }) { return fast }
        let t = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return withUTF8Bytes(t) { normalizeTrimmed(t, $0, searchEngine: searchEngine, trimmed: true)! }
    }
    public static func isSearchQuery(_ rawInput: String) -> Bool {
        if let fast = withUTF8Bytes(rawInput, { classifyBytes(rawInput, $0, trimmed: false).map { $0.kind == .search } }) { return fast }
        let t = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return withUTF8Bytes(t) { classifyBytes(t, $0, trimmed: true)!.kind == .search }
    }
    @inline(__always) private static func buildPrefixed(_ prefix: StaticString, _ buf: UnsafeBufferPointer<UInt8>, _ lo: Int, _ hi: Int) -> String {
        prefix.withUTF8Buffer { p in
            var out: [UInt8] = []; out.reserveCapacity(p.count + (hi - lo)); out.append(contentsOf: p); out.append(contentsOf: buf[lo..<hi])
            return String(decoding: out, as: UTF8.self)
        }
    }
    @inline(__always) private static func buildSearchURL(_ prefix: StaticString, _ buf: UnsafeBufferPointer<UInt8>, _ lo: Int, _ hi: Int) -> String {
        let hex: StaticString = "0123456789ABCDEF"
        return prefix.withUTF8Buffer { p in hex.withUTF8Buffer { h in
            var out: [UInt8] = []; out.reserveCapacity(p.count + (hi - lo) + 16); out.append(contentsOf: p)
            for i in lo..<hi { let b = buf[i]; if isQueryAllowed(b) { out.append(b) } else { out.append(0x25); out.append(h[Int(b >> 4)]); out.append(h[Int(b & 0x0F)]) } }
            return String(decoding: out, as: UTF8.self)
        } }
    }
    public static func isNeutralOrSecureURL(_ urlString: String, isHTTPS: Bool) -> Bool {
        if isHTTPS { return true }
        if let fast = withUTF8Bytes(urlString, { buf -> Bool? in
            let p = parseASCIIURL(buf); if p.fallback { return nil }; if !p.valid { return true }
            if matchASCII(buf, 0, p.schemeEnd, "file", mode: 0) || matchASCII(buf, 0, p.schemeEnd, "about", mode: 0) || matchASCII(buf, 0, p.schemeEnd, "safarium", mode: 0) { return true }
            let hs = p.hostStart, he = p.hostEnd
            return matchASCII(buf, hs, he, "localhost", mode: 0) || matchASCII(buf, hs, he, "127.0.0.1", mode: 0)
                || matchASCII(buf, hs, he, "::1", mode: 0) || matchASCII(buf, hs, he, "[::1]", mode: 0) || matchASCII(buf, hs, he, ".local", mode: 2)
        }) { return fast }
        guard let url = URL(string: urlString) else { return true }
        let scheme = url.scheme?.lowercased() ?? "", host = url.host?.lowercased() ?? ""
        return scheme == "file" || scheme == "about" || scheme == "safarium"
            || host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" || host.hasSuffix(".local")
    }
    public static func shouldAutoOpenDownload(path: String, settingEnabled: Bool, fileExists: Bool) -> Bool {
        guard settingEnabled, fileExists, !path.isEmpty else { return false }
        return withUTF8Bytes(path) { buf in
            var end = buf.count; while end > 0 && buf[end - 1] == 0x2F { end -= 1 }; guard end > 0 else { return false }
            var nameStart = 0; for i in stride(from: end - 1, through: 0, by: -1) where buf[i] == 0x2F { nameStart = i + 1; break }
            var dot = -1; for i in stride(from: end - 1, through: nameStart + 1, by: -1) where buf[i] == 0x2E { dot = i; break }
            guard dot > nameStart, case let len = end - (dot + 1), len >= 2 && len <= 4 else { return false }
            var packed: UInt32 = 0; for i in (dot + 1)..<end { packed = (packed << 8) | UInt32(asciiLower(buf[i])) }
            switch packed {
            case 0x6D64, 0x677A, 0x706466, 0x706E67, 0x6A7067, 0x676966, 0x6D7034, 0x6D6F76, 0x6D3476, 0x6D7033, 0x6D3461,
                 0x776176, 0x616163, 0x747874, 0x727466, 0x637376, 0x7A6970, 0x746172, 0x6A706567, 0x77656270, 0x68656963, 0x74696666: return true
            default: return false
            }
        }
    }
    fileprivate static func percentEncodeQuery(_ s: String) -> String {
        withUTF8Bytes(s) { buf in buf.contains(where: { !isQueryAllowed($0) }) ? buildSearchURL("", buf, 0, buf.count) : s }
    }
}

// MARK: - Tab, Bookmark, History & Download Models
public struct TabItem: Identifiable, Equatable, Sendable {
    public let id: UUID; public var engineHandle: BrowserTabHandle?; public var urlString, title: String
    public var isLoading, canGoBack, canGoForward, isHTTPS, isPinned, isPrivate, isAudioPlaying, isMuted, hasStartPageBackEntry: Bool
    public var loadingProgress, zoomFactor: Double; public var certificate: BrowserCertificateInfo?
    public var faviconURL: String?; public var groupId: UUID?; public var lastAccessedAt: Date
    public init(id: UUID = UUID(), engineHandle: BrowserTabHandle? = nil, urlString: String = SafariumURL.startPage, title: String = "起始页",
                isLoading: Bool = false, loadingProgress: Double = 0.0, canGoBack: Bool = false, canGoForward: Bool = false,
                isHTTPS: Bool = false, certificate: BrowserCertificateInfo? = nil, faviconURL: String? = nil,
                isPinned: Bool = false, isPrivate: Bool = false, isAudioPlaying: Bool = false, isMuted: Bool = false,
                zoomFactor: Double = 1.0, groupId: UUID? = nil, lastAccessedAt: Date = Date(), hasStartPageBackEntry: Bool = false) {
        self.id = id; self.engineHandle = engineHandle; self.urlString = urlString; self.title = title; self.isLoading = isLoading
        self.loadingProgress = loadingProgress; self.canGoBack = canGoBack; self.canGoForward = canGoForward; self.isHTTPS = isHTTPS
        self.certificate = certificate; self.faviconURL = faviconURL; self.isPinned = isPinned; self.isPrivate = isPrivate
        self.isAudioPlaying = isAudioPlaying; self.isMuted = isMuted; self.zoomFactor = zoomFactor; self.groupId = groupId
        self.lastAccessedAt = lastAccessedAt; self.hasStartPageBackEntry = hasStartPageBackEntry
    }
    public var isStartPage: Bool { SafariumURL.isStartPage(urlString) }
    public var displayDomain: String { SafariumURL.displayDomain(for: urlString) }
    public var effectiveCanGoBack: Bool { canGoBack || (!isStartPage && hasStartPageBackEntry) }
    public var displayTitle: String {
        if isStartPage { return "起始页" }
        let c = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return c.isEmpty ? (displayDomain.isEmpty ? "无标题" : displayDomain) : c
    }
}
public struct ClosedTabRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID; public var urlString, title: String; public var faviconURL: String?; public var closedAt: Date; public var groupId: UUID?
    public init(id: UUID = UUID(), urlString: String, title: String, faviconURL: String? = nil, closedAt: Date = Date(), groupId: UUID? = nil) {
        self.id = id; self.urlString = urlString; self.title = title; self.faviconURL = faviconURL; self.closedAt = closedAt; self.groupId = groupId
    }
    public var displayDomain: String { SafariumURL.displayDomain(for: urlString) }
}
public struct TabGroup: Identifiable, Codable, Equatable, Sendable, FastJSONElementEncodable {
    public let id: UUID; public var name, iconName: String; public var colorHex: String?; public var createdAt: Date
    public init(id: UUID = UUID(), name: String, iconName: String = "square.on.square", colorHex: String? = nil, createdAt: Date = Date()) {
        self.id = id; self.name = name; self.iconName = iconName; self.colorHex = colorHex; self.createdAt = createdAt
    }
    public func appendFastJSON(to buf: inout [UInt8]) {
        buf.append(contentsOf: #"{"id":"#.utf8); FastJSON.appendUUID(id, to: &buf); buf.append(contentsOf: #","name":"#.utf8); FastJSON.appendString(name, to: &buf)
        buf.append(contentsOf: #","iconName":"#.utf8); FastJSON.appendString(iconName, to: &buf)
        if let c = colorHex { buf.append(contentsOf: #","colorHex":"#.utf8); FastJSON.appendString(c, to: &buf) }
        buf.append(contentsOf: #","createdAt":"#.utf8); FastJSON.appendDouble(createdAt.timeIntervalSince1970, to: &buf); buf.append(0x7D)
    }
}
public struct BookmarkItem: Identifiable, Codable, Equatable, Sendable, FastJSONElementEncodable {
    public let id: UUID; public var title, urlString: String; public var isFolder, isFavorite: Bool; public var children: [BookmarkItem]; public var faviconURL, iconColorHex: String?; public var createdAt: Date
    public init(id: UUID = UUID(), title: String, urlString: String = "", isFolder: Bool = false, children: [BookmarkItem] = [],
                faviconURL: String? = nil, iconColorHex: String? = nil, isFavorite: Bool = false, createdAt: Date = Date()) {
        self.id = id; self.title = title; self.urlString = urlString; self.isFolder = isFolder; self.children = children
        self.faviconURL = faviconURL; self.iconColorHex = iconColorHex; self.isFavorite = isFavorite; self.createdAt = createdAt
    }
    public static func favorite(title: String, urlString: String, iconColorHex: String? = nil, faviconURL: String? = nil) -> BookmarkItem {
        BookmarkItem(title: title, urlString: urlString, faviconURL: faviconURL, iconColorHex: iconColorHex, isFavorite: true)
    }
    public static func folder(title: String, children: [BookmarkItem] = []) -> BookmarkItem { BookmarkItem(title: title, isFolder: true, children: children) }
    public var displayDomain: String { SafariumURL.displayDomain(for: urlString) }
    public var monogram: String {
        if let f = title.trimmingCharacters(in: .whitespacesAndNewlines).first { return String(f).uppercased() }
        return displayDomain.first.map { String($0).uppercased() } ?? "S"
    }
    public func appendFastJSON(to buf: inout [UInt8]) {
        buf.append(contentsOf: #"{"id":"#.utf8); FastJSON.appendUUID(id, to: &buf); buf.append(contentsOf: #","title":"#.utf8); FastJSON.appendString(title, to: &buf)
        buf.append(contentsOf: #","urlString":"#.utf8); FastJSON.appendString(urlString, to: &buf); buf.append(contentsOf: #","isFolder":"#.utf8); FastJSON.appendBool(isFolder, to: &buf)
        buf.append(contentsOf: #","children":["#.utf8)
        for (i, ch) in children.enumerated() { if i > 0 { buf.append(0x2C) }; ch.appendFastJSON(to: &buf) }
        buf.append(0x5D)
        if let f = faviconURL { buf.append(contentsOf: #","faviconURL":"#.utf8); FastJSON.appendString(f, to: &buf) }
        if let c = iconColorHex { buf.append(contentsOf: #","iconColorHex":"#.utf8); FastJSON.appendString(c, to: &buf) }
        buf.append(contentsOf: #","isFavorite":"#.utf8); FastJSON.appendBool(isFavorite, to: &buf)
        buf.append(contentsOf: #","createdAt":"#.utf8); FastJSON.appendDouble(createdAt.timeIntervalSince1970, to: &buf); buf.append(0x7D)
    }
}
public struct ReadingListItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID; public var title, urlString, summary, domain: String; public var faviconURL: String?; public var isRead: Bool; public var addedAt: Date
    public init(id: UUID = UUID(), title: String, urlString: String, summary: String = "", domain: String? = nil, faviconURL: String? = nil, isRead: Bool = false, addedAt: Date = Date()) {
        self.id = id; self.title = title; self.urlString = urlString; self.summary = summary
        self.domain = domain ?? SafariumURL.displayDomain(for: urlString); self.faviconURL = faviconURL; self.isRead = isRead; self.addedAt = addedAt
    }
}
public struct HistoryEntry: Identifiable, Codable, Equatable, Sendable, FastJSONElementEncodable {
    public let id: UUID; public var title, urlString, domain: String; public var faviconURL: String?; public var visitedAt: Date; public var visitCount: Int
    public init(id: UUID = UUID(), title: String, urlString: String, domain: String? = nil, faviconURL: String? = nil, visitedAt: Date = Date(), visitCount: Int = 1) {
        self.id = id; self.title = title; self.urlString = urlString; self.domain = domain ?? SafariumURL.displayDomain(for: urlString)
        self.faviconURL = faviconURL; self.visitedAt = visitedAt; self.visitCount = visitCount
    }
    public func appendFastJSON(to buf: inout [UInt8]) {
        buf.append(contentsOf: #"{"id":"#.utf8); FastJSON.appendUUID(id, to: &buf); buf.append(contentsOf: #","title":"#.utf8); FastJSON.appendString(title, to: &buf)
        buf.append(contentsOf: #","urlString":"#.utf8); FastJSON.appendString(urlString, to: &buf); buf.append(contentsOf: #","domain":"#.utf8); FastJSON.appendString(domain, to: &buf)
        if let f = faviconURL { buf.append(contentsOf: #","faviconURL":"#.utf8); FastJSON.appendString(f, to: &buf) }
        buf.append(contentsOf: #","visitedAt":"#.utf8); FastJSON.appendDouble(visitedAt.timeIntervalSince1970, to: &buf)
        buf.append(contentsOf: #","visitCount":"#.utf8); FastJSON.appendInt(visitCount, to: &buf); buf.append(0x7D)
    }
}
extension Array: FastJSONEncodable where Element: FastJSONElementEncodable {
    public func encodeFastJSONBytes() -> Data {
        var b: [UInt8] = []; b.reserveCapacity(2 + count * 176); b.append(0x5B)
        for (i, e) in enumerated() { if i > 0 { b.append(0x2C) }; e.appendFastJSON(to: &b) }
        b.append(0x5D); return Data(b)
    }
}
public struct DownloadItem: Identifiable, Codable, Equatable, Sendable {
    public var id, percentComplete: Int; public var urlString, filename, fullPath, mimeType: String
    public var totalBytes, receivedBytes, currentSpeed: Int64; public var state: BrowserDownloadState; public var startedAt: Date
    public init(id: Int, urlString: String, filename: String, fullPath: String, mimeType: String = "",
                totalBytes: Int64 = 0, receivedBytes: Int64 = 0, percentComplete: Int = 0,
                currentSpeed: Int64 = 0, state: BrowserDownloadState = .inProgress, startedAt: Date = Date()) {
        self.id = id; self.urlString = urlString; self.filename = filename; self.fullPath = fullPath; self.mimeType = mimeType
        self.totalBytes = totalBytes; self.receivedBytes = receivedBytes; self.percentComplete = percentComplete; self.currentSpeed = currentSpeed; self.state = state; self.startedAt = startedAt
    }
    public init(from e: BrowserDownloadEvent, startedAt: Date = Date()) {
        self.init(id: e.id, urlString: e.urlString, filename: e.suggestedFilename.isEmpty ? URL(fileURLWithPath: e.fullPath).lastPathComponent : e.suggestedFilename,
                  fullPath: e.fullPath, mimeType: e.mimeType, totalBytes: e.totalBytes, receivedBytes: e.receivedBytes, percentComplete: e.percentComplete, currentSpeed: e.currentSpeed, state: e.state, startedAt: startedAt)
    }
    private static let byteFormatterLock = NSLock(), byteFormatter: ByteCountFormatter = { let f = ByteCountFormatter(); f.countStyle = .file; return f }()
    private static let useFastEn = (byteFormatter.string(fromByteCount: 0) == "Zero KB" && byteFormatter.string(fromByteCount: 1_250_000_000) == "1.25 GB")
    private static func fmt2(_ q: Int64, _ u: String) -> String {
        let w = q / 100, f = q % 100
        return f == 0 ? "\(w) \(u)" : (f % 10 == 0 ? "\(w).\(f / 10) \(u)" : (f < 10 ? "\(w).0\(f) \(u)" : "\(w).\(f) \(u)"))
    }
    private static func formatBytes(_ n: Int64) -> String {
        if useFastEn && n >= 0 && n < 999_995_000_000_000 {
            if n == 0 { return "Zero KB" }; if n == 1 { return "1 byte" }; if n < 1000 { return "\(n) bytes" }
            if n < 999_500 { return "\((n + 500) / 1000) KB" }
            if n < 999_950_000 { let t = (n + 50_000) / 100_000; return t % 10 == 0 ? "\(t / 10) MB" : "\(t / 10).\(t % 10) MB" }
            return n < 999_995_000_000 ? fmt2((n + 5_000_000) / 10_000_000, "GB") : fmt2((n + 5_000_000_000) / 10_000_000_000, "TB")
        }
        byteFormatterLock.lock(); defer { byteFormatterLock.unlock() }; return byteFormatter.string(fromByteCount: n)
    }
    public var progress: Double { state == .completed ? 1.0 : (totalBytes > 0 ? min(1.0, max(0.0, Double(receivedBytes) / Double(totalBytes))) : min(1.0, max(0.0, Double(percentComplete) / 100.0))) }
    public var formattedSize: String {
        if state == .inProgress, totalBytes > 0 { return "\(Self.formatBytes(receivedBytes)) / \(Self.formatBytes(totalBytes))" }
        return totalBytes > 0 ? Self.formatBytes(totalBytes) : (receivedBytes > 0 ? Self.formatBytes(receivedBytes) : "未知大小")
    }
    public var formattedStatus: String {
        switch state {
        case .inProgress: return currentSpeed > 0 ? "\(formattedSize) · \(Self.formatBytes(currentSpeed))/秒" : "\(formattedSize) · 正在下载"
        case .completed: return "\(formattedSize) · 已完成"
        case .canceled: return "已取消"
        case .interrupted: return "下载中断"
        }
    }
}

// MARK: - Privacy Report Models (O(1) Ring Buffer)
public struct TrackerBlockRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID; public var blockedHost, pageHost: String; public var timestamp: Date
    public init(id: UUID = UUID(), blockedHost: String, pageHost: String, timestamp: Date = Date()) { self.id = id; self.blockedHost = blockedHost; self.pageHost = pageHost; self.timestamp = timestamp }
}
public struct PrivacyStats: Codable, Equatable, Sendable, FastJSONEncodable {
    private static let recentCapacity = 100
    public var totalTrackersBlocked: Int; public var blockedByDomain: [String: Int]; private var ring: [TrackerBlockRecord]; private var ringHead: Int
    public var recentRecords: [TrackerBlockRecord] {
        get {
            guard !ring.isEmpty else { return [] }; var out: [TrackerBlockRecord] = []; out.reserveCapacity(ring.count)
            let count = ring.count, newest = (ringHead + count - 1) % count
            for offset in 0..<count { out.append(ring[(newest - offset + count) % count]) }
            return out
        }
        set { ring = Array(newValue.prefix(Self.recentCapacity).reversed()); ringHead = 0 }
    }
    private enum CodingKeys: String, CodingKey { case totalTrackersBlocked, blockedByDomain, recentRecords }
    public init(totalTrackersBlocked: Int = 0, blockedByDomain: [String: Int] = [:], recentRecords: [TrackerBlockRecord] = []) {
        self.totalTrackersBlocked = totalTrackersBlocked; self.blockedByDomain = blockedByDomain; self.ring = Array(recentRecords.prefix(Self.recentCapacity).reversed()); self.ringHead = 0
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.totalTrackersBlocked = c.opt(.totalTrackersBlocked, 0); self.blockedByDomain = c.opt(.blockedByDomain, [:])
        self.ring = Array(c.opt(.recentRecords, [TrackerBlockRecord]()).prefix(Self.recentCapacity).reversed()); self.ringHead = 0
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(totalTrackersBlocked, forKey: .totalTrackersBlocked); try c.encode(blockedByDomain, forKey: .blockedByDomain); try c.encode(recentRecords, forKey: .recentRecords)
    }
    public func encodeFastJSONBytes() -> Data {
        var b: [UInt8] = []; b.reserveCapacity(128 + blockedByDomain.count * 32 + ring.count * 128)
        b.append(contentsOf: #"{"totalTrackersBlocked":"#.utf8); FastJSON.appendInt(totalTrackersBlocked, to: &b); b.append(contentsOf: #","blockedByDomain":{"#.utf8)
        var first = true
        for (k, v) in blockedByDomain { if !first { b.append(0x2C) }; first = false; FastJSON.appendString(k, to: &b); b.append(0x3A); FastJSON.appendInt(v, to: &b) }
        b.append(contentsOf: #"},"recentRecords":["#.utf8)
        if !ring.isEmpty {
            let n = ring.count, newest = (ringHead + n - 1) % n
            for off in 0..<n {
                if off > 0 { b.append(0x2C) }; let r = ring[(newest - off + n) % n]
                b.append(contentsOf: #"{"id":"#.utf8); FastJSON.appendUUID(r.id, to: &b); b.append(contentsOf: #","blockedHost":"#.utf8); FastJSON.appendString(r.blockedHost, to: &b)
                b.append(contentsOf: #","pageHost":"#.utf8); FastJSON.appendString(r.pageHost, to: &b); b.append(contentsOf: #","timestamp":"#.utf8); FastJSON.appendDouble(r.timestamp.timeIntervalSince1970, to: &b); b.append(0x7D)
            }
        }
        b.append(contentsOf: "]}".utf8); return Data(b)
    }
    public static func == (lhs: PrivacyStats, rhs: PrivacyStats) -> Bool {
        lhs.totalTrackersBlocked == rhs.totalTrackersBlocked && lhs.blockedByDomain == rhs.blockedByDomain && lhs.recentRecords == rhs.recentRecords
    }
    public mutating func recordBlock(host: String, pageHost: String, at date: Date = Date()) {
        totalTrackersBlocked += 1; let key = host.isEmpty ? "unknown" : host; blockedByDomain[key, default: 0] += 1
        let record = TrackerBlockRecord(blockedHost: key, pageHost: pageHost, timestamp: date)
        if ring.count < Self.recentCapacity { if ring.capacity < Self.recentCapacity { ring.reserveCapacity(Self.recentCapacity) }; ring.append(record) }
        else { ring[ringHead] = record; ringHead = (ringHead + 1) % Self.recentCapacity }
    }
    public var topBlockedDomains: [(domain: String, count: Int)] {
        blockedByDomain.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(8).map { (domain: $0.key, count: $0.value) }
    }
}

// MARK: - Start Page & Modular Toolbar Configuration
public enum StartPageSectionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case favorites, frequentlyVisited, privacyReport, readingList, recentlyClosed
    public var id: String { rawValue }
    private static let meta: [Self: (String, String)] = [
        .favorites: ("个人收藏", "star.fill"), .frequentlyVisited: ("经常访问", "clock.arrow.circlepath"),
        .privacyReport: ("隐私报告", "shield.lefthalf.filled"), .readingList: ("阅读列表", "eyeglasses"), .recentlyClosed: ("最近关闭的标签页", "arrow.uturn.backward.circle")
    ]
    public var displayTitle: String { Self.meta[self]!.0 }
    public var systemImage: String { Self.meta[self]!.1 }
}
public enum StartPageBackgroundPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case tahoeGlass, sequoiaDawn, pacificDusk, auroraMist, midnightMesh, sandDunes, minimalSystem, customImage
    public var id: String { rawValue }
    private static let names: [Self: String] = [
        .tahoeGlass: "太浩液态玻璃", .sequoiaDawn: "红杉晨曦", .pacificDusk: "太平洋暮色", .auroraMist: "极光薄雾",
        .midnightMesh: "午夜流体", .sandDunes: "暖沙光影", .minimalSystem: "简约系统", .customImage: "自定图像"
    ]
    public var displayName: String { Self.names[self]! }
}
public struct StartPageConfig: Codable, Equatable, Sendable {
    public var sectionOrder, enabledSections: [StartPageSectionKind]; public var backgroundPreset: StartPageBackgroundPreset
    public var customBackgroundImagePath: String?; public var showBackgroundImage, useSameConfigAcrossWindows: Bool
    private static let defaultOrder: [StartPageSectionKind] = [.favorites, .privacyReport, .readingList, .frequentlyVisited, .recentlyClosed]
    public init(sectionOrder: [StartPageSectionKind] = [.favorites, .privacyReport, .readingList, .frequentlyVisited, .recentlyClosed],
                enabledSections: [StartPageSectionKind] = [.favorites, .privacyReport, .readingList, .frequentlyVisited, .recentlyClosed],
                backgroundPreset: StartPageBackgroundPreset = .minimalSystem, customBackgroundImagePath: String? = nil, showBackgroundImage: Bool = false, useSameConfigAcrossWindows: Bool = true) {
        self.sectionOrder = sectionOrder; self.enabledSections = enabledSections; self.backgroundPreset = backgroundPreset
        self.customBackgroundImagePath = customBackgroundImagePath; self.showBackgroundImage = showBackgroundImage; self.useSameConfigAcrossWindows = useSameConfigAcrossWindows
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = StartPageConfig()
        var order = Self.unique(c.lossyArray(StartPageSectionKind.self, forKey: .sectionOrder) ?? d.sectionOrder)
        for kind in Self.defaultOrder where !order.contains(kind) { order.append(kind) }
        self.sectionOrder = order
        self.enabledSections = Self.unique(c.lossyArray(StartPageSectionKind.self, forKey: .enabledSections) ?? d.enabledSections).filter { order.contains($0) }
        self.backgroundPreset = c.opt(.backgroundPreset, d.backgroundPreset)
        self.customBackgroundImagePath = (try? c.decodeIfPresent(String.self, forKey: .customBackgroundImagePath)) ?? d.customBackgroundImagePath
        self.showBackgroundImage = c.opt(.showBackgroundImage, d.showBackgroundImage); self.useSameConfigAcrossWindows = c.opt(.useSameConfigAcrossWindows, d.useSameConfigAcrossWindows)
    }
    private static func unique(_ list: [StartPageSectionKind]) -> [StartPageSectionKind] { var s = Set<StartPageSectionKind>(); return list.filter { s.insert($0).inserted } }
    public func isEnabled(_ section: StartPageSectionKind) -> Bool { enabledSections.contains(section) }
    public mutating func setEnabled(_ enabled: Bool, for section: StartPageSectionKind) {
        if enabled { if !enabledSections.contains(section) { enabledSections.append(section) } } else { enabledSections.removeAll { $0 == section } }
    }
    public var visibleOrderedSections: [StartPageSectionKind] { sectionOrder.filter { enabledSections.contains($0) } }
}
public enum ToolbarItemKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case sidebar, tabGroups, backForward, addressBar, share, downloads, newTab, extensions, tabOverview, bookmarks, readingList, history, privacyReport, autoFill, zoom, printPage, privateMode, devTools, space, flexibleSpace
    public var id: String { rawValue }
    private static let meta: [Self: (String, String)] = [
        .sidebar: ("侧边栏", "sidebar.left"), .tabGroups: ("标签页组", "chevron.down.circle"), .backForward: ("后退/前进", "chevron.left"),
        .addressBar: ("智能搜索栏", "magnifyingglass"), .share: ("分享", "square.and.arrow.up"), .downloads: ("下载", "arrow.down.circle"),
        .newTab: ("新建标签页", "plus"), .extensions: ("扩展", "puzzlepiece.extension"), .tabOverview: ("标签页概览", "square.on.square"),
        .bookmarks: ("书签", "book"), .readingList: ("阅读列表", "eyeglasses"), .history: ("历史记录", "clock"),
        .privacyReport: ("隐私报告", "shield.lefthalf.filled"), .autoFill: ("自动填充", "person.text.rectangle"), .zoom: ("缩放", "plus.magnifyingglass"),
        .printPage: ("打印", "printer"), .privateMode: ("新建隐私窗口", "hand.raised.fill"), .devTools: ("网页检查器", "wrench.and.screwdriver"),
        .space: ("空间", "rectangle.split.2x1"), .flexibleSpace: ("弹性空间", "arrow.left.and.right")
    ]
    public var displayName: String { Self.meta[self]!.0 }; public var systemImage: String { Self.meta[self]!.1 }
    public var isRequired: Bool { self == .addressBar }; public var allowsMultipleInstances: Bool { self == .flexibleSpace || self == .space }
}
public struct ToolbarItemEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID; public var kind: ToolbarItemKind
    public init(id: UUID = UUID(), kind: ToolbarItemKind) { self.id = id; self.kind = kind }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID(); self.kind = try c.decode(ToolbarItemKind.self, forKey: .kind)
    }
}
public struct ToolbarConfig: Codable, Equatable, Sendable {
    public var items: [ToolbarItemEntry]; public var showIconLabels: Bool
    public init(items: [ToolbarItemEntry] = ToolbarConfig.defaultEntries, showIconLabels: Bool = false) { self.items = items; self.showIconLabels = showIconLabels }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self); self.showIconLabels = c.opt(.showIconLabels, false)
        var seen = Set<ToolbarItemKind>()
        var decoded = (c.lossyArray(ToolbarItemEntry.self, forKey: .items) ?? Self.defaultEntries).filter { $0.kind.allowsMultipleInstances || seen.insert($0.kind).inserted }
        if !decoded.contains(where: { $0.kind == .addressBar }) {
            let idx = decoded.firstIndex(where: { $0.kind == .flexibleSpace }).map { $0 + 1 } ?? decoded.count
            decoded.insert(ToolbarItemEntry(kind: .addressBar), at: min(idx, decoded.count))
        }
        self.items = decoded
    }
    public static var defaultKinds: [ToolbarItemKind] { [.sidebar, .tabGroups, .backForward, .flexibleSpace, .addressBar, .flexibleSpace, .downloads, .share, .newTab, .tabOverview] }
    public static var defaultEntries: [ToolbarItemEntry] { defaultKinds.map { ToolbarItemEntry(kind: $0) } }
    public static var safariDefault: ToolbarConfig { ToolbarConfig(items: defaultEntries, showIconLabels: false) }
    public func contains(_ kind: ToolbarItemKind) -> Bool { items.contains { $0.kind == kind } }
}

// MARK: - Browser Settings & Enums
public enum TabBarLayoutStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case separate, compact
    public var id: String { rawValue }; public var displayName: String { self == .separate ? "单独" : "紧凑" }
    public var subtitle: String { self == .separate ? "标签栏显示在工具栏下方" : "标签页与地址栏合并为单行" }
}
public enum NewWindowOpenBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case startPage, homepage, emptyPage
    public var id: String { rawValue }; public var displayName: String { self == .startPage ? "起始页" : (self == .homepage ? "主页" : "空白页") }
}
public enum SearchEngineKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case google, bing, duckDuckGo, baidu, perplexity
    public var id: String { rawValue }
    private static let meta: [Self: (name: String, spaced: Bool, suggest: String, search: String)] = [
        .google: ("谷歌", false, "https://suggestqueries.google.com/complete/search?client=firefox&hl=zh-CN&q=", "https://www.google.com/search?q="),
        .bing: ("必应", false, "https://api.bing.com/osjson.aspx?query=", "https://www.bing.com/search?q="),
        .duckDuckGo: ("DuckDuckGo", true, "https://duckduckgo.com/ac/?type=list&q=", "https://duckduckgo.com/?q="),
        .baidu: ("百度", false, "https://www.baidu.com/sugrec?prod=pc&wd=", "https://www.baidu.com/s?wd="),
        .perplexity: ("Perplexity", true, "https://suggestqueries.google.com/complete/search?client=firefox&hl=zh-CN&q=", "https://www.perplexity.ai/search?q=")
    ]
    public var displayName: String { Self.meta[self]!.name }; public var localizedShortName: String { Self.meta[self]!.name }
    public var inlineSearchHint: String { "— 搜索“\(localizedShortName)”" }
    public var suggestionsSectionTitle: String { Self.meta[self]!.spaced ? "\(displayName) 建议" : "\(displayName)建议" }
    fileprivate var searchPrefix: StaticString {
        switch self {
        case .google: return "https://www.google.com/search?q="; case .bing: return "https://www.bing.com/search?q="
        case .duckDuckGo: return "https://duckduckgo.com/?q="; case .baidu: return "https://www.baidu.com/s?wd="; case .perplexity: return "https://www.perplexity.ai/search?q="
        }
    }
    public func suggestEndpointURL(for query: String) -> URL? {
        guard !query.isEmpty else { return nil }; let e = SafariumURL.percentEncodeQuery(query)
        return self == .duckDuckGo ? URL(string: "https://duckduckgo.com/ac/?q=\(e)&type=list") : URL(string: Self.meta[self]!.suggest + e)
    }
    public func searchURL(for query: String) -> String { Self.meta[self]!.search + SafariumURL.percentEncodeQuery(query) }
}
public enum HistoryClearInterval: String, Codable, CaseIterable, Identifiable, Sendable {
    case afterOneDay, afterOneWeek, afterTwoWeeks, afterOneMonth, afterOneYear, manually
    public var id: String { rawValue }
    private static let meta: [Self: (String, TimeInterval?)] = [
        .afterOneDay: ("一天以后", 86_400), .afterOneWeek: ("一周以后", 86_400 * 7), .afterTwoWeeks: ("两周以后", 86_400 * 14),
        .afterOneMonth: ("一个月以后", 86_400 * 30), .afterOneYear: ("一年以后", 86_400 * 365), .manually: ("手动", nil)
    ]
    public var displayName: String { Self.meta[self]!.0 }; public var timeInterval: TimeInterval? { Self.meta[self]!.1 }
}
public enum UserAgentPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case safari26, chrome, custom
    public var id: String { rawValue }
    private static let meta: [Self: (String, String?)] = [
        .safari26: ("Safari 26 (macOS Tahoe)", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"),
        .chrome: ("Google Chrome (macOS)", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36"),
        .custom: ("自定义 User-Agent", nil)
    ]
    public var displayName: String { Self.meta[self]!.0 }; public var defaultUserAgent: String? { Self.meta[self]!.1 }
}
public enum SidebarSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case tabGroups, bookmarks, readingList, history
    public var id: String { rawValue }
    private static let meta: [Self: (String, String)] = [.tabGroups: ("标签页组", "square.on.square"), .bookmarks: ("书签", "book"), .readingList: ("阅读列表", "eyeglasses"), .history: ("历史记录", "clock")]
    public var displayName: String { Self.meta[self]!.0 }; public var systemImage: String { Self.meta[self]!.1 }
}
public enum SettingsPaneKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case general, tabs, autoFill, passwords, search, security, privacy, websites, profiles, extensions, advanced
    public var id: String { rawValue }
    private static let meta: [Self: (String, String, CGFloat)] = [
        .general: ("通用", "gearshape", 509), .tabs: ("标签页", "square.on.square", 465), .autoFill: ("自动填充", "rectangle.and.pencil.and.ellipsis", 310),
        .passwords: ("密码", "key", 340), .search: ("搜索", "magnifyingglass", 354), .security: ("安全性", "lock", 290), .privacy: ("隐私", "hand.raised", 340),
        .websites: ("网站", "globe", 500), .profiles: ("用户场景", "person", 360), .extensions: ("扩展", "puzzlepiece.extension", 600), .advanced: ("高级", "gearshape.2", 538)
    ]
    public var displayName: String { Self.meta[self]!.0 }; public var systemImage: String { Self.meta[self]!.1 }; public var nativeWindowHeight: CGFloat { Self.meta[self]!.2 }
}

public struct BrowserSettings: Codable, Equatable, Sendable {
    public var startupOpensWith, homepageURL, downloadsFolderPath, favoritesFolderName, removeDownloadsInterval, openPagesInTabsMode, autoCloseTabsMode, advancedTrackingProtectionMode, defaultTextEncoding, customUserAgent: String
    public var newWindowOpensWith, newTabOpensWith: NewWindowOpenBehavior; public var historyClearInterval: HistoryClearInterval; public var tabBarLayout: TabBarLayoutStyle
    public var searchEngine, privateSearchEngine: SearchEngineKind; public var colorScheme: BrowserColorScheme; public var toolbarConfig: ToolbarConfig
    public var extensions: [BrowserExtensionInfo]; public var minimumFontSize: Int; public var userAgentPreset: UserAgentPreset
    public var openSafeFilesAfterDownloading, confirmBeforeQuitting, showColorInToolbar, alwaysShowWebsiteTitlesInTabs, cmdClickOpensInNewTab, switchToNewTabImmediately, enableCmdNumberTabSwitching, showWebsiteIconsInTabs, alwaysShowTabBar, autoFillContacts, autoFillUsernamesAndPasswords, autoFillCreditCards: Bool
    public var autoFillOtherForms, enableJavaScript, useSearchEngineInPrivate, includeSearchEngineSuggestions, includeSafariSuggestions, enableQuickWebsiteSearch, enableSmartSearchField, preloadTopHitInBackground, showStartPageInSearchField, blockTrackersAndAds, httpsOnlyMode, fraudulentWebsiteWarning: Bool
    public var hideIPFromTrackers, requirePasswordForLockedPrivateTabs, showFullWebsiteAddress, useMacOSOverlayScrollbars, minimumFontSizeEnabled, pressTabHighlightsWebpageItems, allowApplePayCheck, allowPrivacyPreservingAdMeasurement, blockAllCookies, saveReadingListOffline, showDevelopMenu, enableSmoothScrolling200Hz, enableHardwareGPU: Bool

    public init(
        startupOpensWith: String = "新窗口", homepageURL: String = "https://www.apple.com", newWindowOpensWith: NewWindowOpenBehavior = .startPage, newTabOpensWith: NewWindowOpenBehavior = .startPage,
        downloadsFolderPath: String = BrowserEngineConfiguration.defaultDownloadsDirectory.path, historyClearInterval: HistoryClearInterval = .afterOneYear, favoritesFolderName: String = "个人收藏", removeDownloadsInterval: String = "一天以后",
        openSafeFilesAfterDownloading: Bool = false, confirmBeforeQuitting: Bool = false, openPagesInTabsMode: String = "自动", autoCloseTabsMode: String = "手动", tabBarLayout: TabBarLayoutStyle = .compact, showColorInToolbar: Bool = true,
        alwaysShowWebsiteTitlesInTabs: Bool = false, cmdClickOpensInNewTab: Bool = true, switchToNewTabImmediately: Bool = true, enableCmdNumberTabSwitching: Bool = true, showWebsiteIconsInTabs: Bool = true, alwaysShowTabBar: Bool = false,
        autoFillContacts: Bool = true, autoFillUsernamesAndPasswords: Bool = true, autoFillCreditCards: Bool = true, autoFillOtherForms: Bool = true, enableJavaScript: Bool = true, searchEngine: SearchEngineKind = .google,
        useSearchEngineInPrivate: Bool = true, privateSearchEngine: SearchEngineKind = .baidu, includeSearchEngineSuggestions: Bool = true, includeSafariSuggestions: Bool = true, enableQuickWebsiteSearch: Bool = true,
        enableSmartSearchField: Bool = true, preloadTopHitInBackground: Bool = true, showStartPageInSearchField: Bool = true, blockTrackersAndAds: Bool = true, httpsOnlyMode: Bool = false, fraudulentWebsiteWarning: Bool = true,
        hideIPFromTrackers: Bool = true, requirePasswordForLockedPrivateTabs: Bool = false, colorScheme: BrowserColorScheme = .system, showFullWebsiteAddress: Bool = false, useMacOSOverlayScrollbars: Bool = true,
        toolbarConfig: ToolbarConfig = .safariDefault, extensions: [BrowserExtensionInfo] = [], minimumFontSizeEnabled: Bool = false, minimumFontSize: Int = 9, pressTabHighlightsWebpageItems: Bool = false,
        advancedTrackingProtectionMode: String = "在无痕浏览中", allowApplePayCheck: Bool = true, allowPrivacyPreservingAdMeasurement: Bool = true, blockAllCookies: Bool = false, saveReadingListOffline: Bool = false,
        defaultTextEncoding: String = "中文 (GB 18030)", showDevelopMenu: Bool = true, userAgentPreset: UserAgentPreset = .chrome, customUserAgent: String = "", enableSmoothScrolling200Hz: Bool = true, enableHardwareGPU: Bool = true
    ) {
        self.startupOpensWith = startupOpensWith; self.homepageURL = homepageURL; self.newWindowOpensWith = newWindowOpensWith; self.newTabOpensWith = newTabOpensWith; self.downloadsFolderPath = downloadsFolderPath; self.historyClearInterval = historyClearInterval
        self.favoritesFolderName = favoritesFolderName; self.removeDownloadsInterval = removeDownloadsInterval; self.openSafeFilesAfterDownloading = openSafeFilesAfterDownloading; self.confirmBeforeQuitting = confirmBeforeQuitting; self.openPagesInTabsMode = openPagesInTabsMode; self.autoCloseTabsMode = autoCloseTabsMode
        self.tabBarLayout = tabBarLayout; self.showColorInToolbar = showColorInToolbar; self.alwaysShowWebsiteTitlesInTabs = alwaysShowWebsiteTitlesInTabs; self.cmdClickOpensInNewTab = cmdClickOpensInNewTab; self.switchToNewTabImmediately = switchToNewTabImmediately; self.enableCmdNumberTabSwitching = enableCmdNumberTabSwitching
        self.showWebsiteIconsInTabs = showWebsiteIconsInTabs; self.alwaysShowTabBar = alwaysShowTabBar; self.autoFillContacts = autoFillContacts; self.autoFillUsernamesAndPasswords = autoFillUsernamesAndPasswords; self.autoFillCreditCards = autoFillCreditCards; self.autoFillOtherForms = autoFillOtherForms
        self.enableJavaScript = enableJavaScript; self.searchEngine = searchEngine; self.useSearchEngineInPrivate = useSearchEngineInPrivate; self.privateSearchEngine = privateSearchEngine; self.includeSearchEngineSuggestions = includeSearchEngineSuggestions; self.includeSafariSuggestions = includeSafariSuggestions
        self.enableQuickWebsiteSearch = enableQuickWebsiteSearch; self.enableSmartSearchField = enableSmartSearchField; self.preloadTopHitInBackground = preloadTopHitInBackground; self.showStartPageInSearchField = showStartPageInSearchField; self.blockTrackersAndAds = blockTrackersAndAds; self.httpsOnlyMode = httpsOnlyMode
        self.fraudulentWebsiteWarning = fraudulentWebsiteWarning; self.hideIPFromTrackers = hideIPFromTrackers; self.requirePasswordForLockedPrivateTabs = requirePasswordForLockedPrivateTabs; self.colorScheme = colorScheme; self.showFullWebsiteAddress = showFullWebsiteAddress; self.useMacOSOverlayScrollbars = useMacOSOverlayScrollbars
        self.toolbarConfig = toolbarConfig; self.extensions = extensions; self.minimumFontSizeEnabled = minimumFontSizeEnabled; self.minimumFontSize = minimumFontSize; self.pressTabHighlightsWebpageItems = pressTabHighlightsWebpageItems; self.advancedTrackingProtectionMode = advancedTrackingProtectionMode
        self.allowApplePayCheck = allowApplePayCheck; self.allowPrivacyPreservingAdMeasurement = allowPrivacyPreservingAdMeasurement; self.blockAllCookies = blockAllCookies; self.saveReadingListOffline = saveReadingListOffline; self.defaultTextEncoding = defaultTextEncoding; self.showDevelopMenu = showDevelopMenu
        self.userAgentPreset = userAgentPreset; self.customUserAgent = customUserAgent; self.enableSmoothScrolling200Hz = enableSmoothScrolling200Hz; self.enableHardwareGPU = enableHardwareGPU
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = BrowserSettings()
        startupOpensWith = c.opt(.startupOpensWith, d.startupOpensWith); homepageURL = c.opt(.homepageURL, d.homepageURL); newWindowOpensWith = c.opt(.newWindowOpensWith, d.newWindowOpensWith); newTabOpensWith = c.opt(.newTabOpensWith, d.newTabOpensWith); downloadsFolderPath = c.opt(.downloadsFolderPath, d.downloadsFolderPath); historyClearInterval = c.opt(.historyClearInterval, d.historyClearInterval)
        favoritesFolderName = c.opt(.favoritesFolderName, d.favoritesFolderName); removeDownloadsInterval = c.opt(.removeDownloadsInterval, d.removeDownloadsInterval); openSafeFilesAfterDownloading = c.opt(.openSafeFilesAfterDownloading, d.openSafeFilesAfterDownloading); confirmBeforeQuitting = c.opt(.confirmBeforeQuitting, d.confirmBeforeQuitting); openPagesInTabsMode = c.opt(.openPagesInTabsMode, d.openPagesInTabsMode); autoCloseTabsMode = c.opt(.autoCloseTabsMode, d.autoCloseTabsMode)
        tabBarLayout = c.opt(.tabBarLayout, d.tabBarLayout); showColorInToolbar = c.opt(.showColorInToolbar, d.showColorInToolbar); alwaysShowWebsiteTitlesInTabs = c.opt(.alwaysShowWebsiteTitlesInTabs, d.alwaysShowWebsiteTitlesInTabs); cmdClickOpensInNewTab = c.opt(.cmdClickOpensInNewTab, d.cmdClickOpensInNewTab); switchToNewTabImmediately = c.opt(.switchToNewTabImmediately, d.switchToNewTabImmediately); enableCmdNumberTabSwitching = c.opt(.enableCmdNumberTabSwitching, d.enableCmdNumberTabSwitching)
        showWebsiteIconsInTabs = c.opt(.showWebsiteIconsInTabs, d.showWebsiteIconsInTabs); alwaysShowTabBar = c.opt(.alwaysShowTabBar, d.alwaysShowTabBar); autoFillContacts = c.opt(.autoFillContacts, d.autoFillContacts); autoFillUsernamesAndPasswords = c.opt(.autoFillUsernamesAndPasswords, d.autoFillUsernamesAndPasswords); autoFillCreditCards = c.opt(.autoFillCreditCards, d.autoFillCreditCards); autoFillOtherForms = c.opt(.autoFillOtherForms, d.autoFillOtherForms)
        enableJavaScript = c.opt(.enableJavaScript, d.enableJavaScript); searchEngine = c.opt(.searchEngine, d.searchEngine); useSearchEngineInPrivate = c.opt(.useSearchEngineInPrivate, d.useSearchEngineInPrivate); privateSearchEngine = c.opt(.privateSearchEngine, d.privateSearchEngine); includeSearchEngineSuggestions = c.opt(.includeSearchEngineSuggestions, d.includeSearchEngineSuggestions); includeSafariSuggestions = c.opt(.includeSafariSuggestions, d.includeSafariSuggestions)
        enableQuickWebsiteSearch = c.opt(.enableQuickWebsiteSearch, d.enableQuickWebsiteSearch); enableSmartSearchField = c.opt(.enableSmartSearchField, d.enableSmartSearchField); preloadTopHitInBackground = c.opt(.preloadTopHitInBackground, d.preloadTopHitInBackground); showStartPageInSearchField = c.opt(.showStartPageInSearchField, d.showStartPageInSearchField); blockTrackersAndAds = c.opt(.blockTrackersAndAds, d.blockTrackersAndAds); httpsOnlyMode = c.opt(.httpsOnlyMode, d.httpsOnlyMode)
        fraudulentWebsiteWarning = c.opt(.fraudulentWebsiteWarning, d.fraudulentWebsiteWarning); hideIPFromTrackers = c.opt(.hideIPFromTrackers, d.hideIPFromTrackers); requirePasswordForLockedPrivateTabs = c.opt(.requirePasswordForLockedPrivateTabs, d.requirePasswordForLockedPrivateTabs); colorScheme = c.opt(.colorScheme, d.colorScheme); showFullWebsiteAddress = c.opt(.showFullWebsiteAddress, d.showFullWebsiteAddress); useMacOSOverlayScrollbars = c.opt(.useMacOSOverlayScrollbars, d.useMacOSOverlayScrollbars)
        toolbarConfig = c.opt(.toolbarConfig, d.toolbarConfig); extensions = c.opt(.extensions, d.extensions); minimumFontSizeEnabled = c.opt(.minimumFontSizeEnabled, d.minimumFontSizeEnabled); minimumFontSize = c.opt(.minimumFontSize, d.minimumFontSize); pressTabHighlightsWebpageItems = c.opt(.pressTabHighlightsWebpageItems, d.pressTabHighlightsWebpageItems); advancedTrackingProtectionMode = c.opt(.advancedTrackingProtectionMode, d.advancedTrackingProtectionMode)
        allowApplePayCheck = c.opt(.allowApplePayCheck, d.allowApplePayCheck); allowPrivacyPreservingAdMeasurement = c.opt(.allowPrivacyPreservingAdMeasurement, d.allowPrivacyPreservingAdMeasurement); blockAllCookies = c.opt(.blockAllCookies, d.blockAllCookies); saveReadingListOffline = c.opt(.saveReadingListOffline, d.saveReadingListOffline); defaultTextEncoding = c.opt(.defaultTextEncoding, d.defaultTextEncoding); showDevelopMenu = c.opt(.showDevelopMenu, d.showDevelopMenu)
        userAgentPreset = c.opt(.userAgentPreset, d.userAgentPreset); customUserAgent = c.opt(.customUserAgent, d.customUserAgent); enableSmoothScrolling200Hz = c.opt(.enableSmoothScrolling200Hz, d.enableSmoothScrolling200Hz); enableHardwareGPU = c.opt(.enableHardwareGPU, d.enableHardwareGPU)
    }

    public var effectiveUserAgent: String? {
        if userAgentPreset != .custom { return userAgentPreset.defaultUserAgent }
        let t = customUserAgent.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t
    }
    public var enabledExtensionDirectories: [String] { extensions.filter(\.isEnabled).map(\.directoryPath) }
    public var downloadsDirectoryURL: URL { URL(fileURLWithPath: downloadsFolderPath, isDirectory: true) }
}
// MARK: - Recent Search & Autocomplete Suggestion
public struct RecentSearchRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID; public var query: String; public var timestamp: Date
    public init(id: UUID = UUID(), query: String, timestamp: Date = Date()) { self.id = id; self.query = query; self.timestamp = timestamp }
    public func relativeTimestampText(now: Date = Date()) -> String {
        let e = max(0, Int(now.timeIntervalSince(timestamp)))
        if e < 5 { return "刚刚" }; if e < 60 { return "\(e) 秒钟前" }; if e < 3600 { return "\(e / 60) 分钟前" }
        return e < 86_400 ? "\(e / 3600) 小时前" : "\(e / 86_400) 天前"
    }
}
public struct AddressBarSuggestion: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case topHit, recentSearch, bookmark, history, search }
    public let id: String; public var kind: Kind; public var title, subtitle, urlString, systemImage, sectionTitle: String
    public init(id: String? = nil, kind: Kind, title: String, subtitle: String, urlString: String, systemImage: String, sectionTitle: String = "") {
        self.id = id ?? "\(kind.rawValue)|\(urlString.lowercased())|\(title.lowercased())"
        self.kind = kind; self.title = title; self.subtitle = subtitle; self.urlString = urlString; self.systemImage = systemImage; self.sectionTitle = sectionTitle
    }
}
public struct AddressBarSuggestionSection: Identifiable, Equatable, Sendable {
    public let id: String; public var title: String; public var items: [AddressBarSuggestion]
    public init(id: String? = nil, title: String, items: [AddressBarSuggestion]) { self.id = id ?? title; self.title = title; self.items = items }
}
private struct LossyDecodable<T: Decodable>: Decodable { let value: T?; init(from decoder: Decoder) throws { value = try? T(from: decoder) } }
private extension KeyedDecodingContainer {
    func opt<T: Decodable>(_ key: Key, _ fallback: T) -> T { (try? decodeIfPresent(T.self, forKey: key)) ?? fallback }
    func lossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T]? {
        guard contains(key), var unkeyed = try? nestedUnkeyedContainer(forKey: key) else { return nil }
        var out: [T] = []; while !unkeyed.isAtEnd { if let w = try? unkeyed.decode(LossyDecodable<T>.self), let v = w.value { out.append(v) } }
        return out
    }
}
