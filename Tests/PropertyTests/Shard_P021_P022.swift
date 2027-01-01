import AppKit
import Foundation

// MARK: - Isolated Mock Engine for Search Suggestion Parser Testing

@MainActor
private final class P021MockBrowserEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()

    var payloadByEndpointPrefix: [(prefix: String, data: Data)] = []
    var requestedURLs: [String] = []

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), NSView(frame: frame))
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { nil }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {}
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { nil }
    func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry] { [] }
    func setMuted(_ muted: Bool, for tab: BrowserTabHandle) {}
    func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle) {}
    func zoomIn(_ tab: BrowserTabHandle) {}
    func zoomOut(_ tab: BrowserTabHandle) {}
    func resetZoom(_ tab: BrowserTabHandle) {}
    func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) {}
    func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) {}
    func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?) {}
    func closeDevTools(for tab: BrowserTabHandle) {}
    func printPage(_ tab: BrowserTabHandle) {}
    func viewSource(_ tab: BrowserTabHandle) {}
    func executeJavaScript(_ script: String, in tab: BrowserTabHandle) {}
    func cancelDownload(id: Int) {}
    func updateUserAgent(_ userAgent: String?) {}
    func updateColorScheme(_ scheme: BrowserColorScheme) {}
    func setOverlayScrollbarsEnabled(_ enabled: Bool) {}
    func setTrackerBlockingEnabled(_ enabled: Bool) {}
    func setHTTPSOnlyEnabled(_ enabled: Bool) {}
    func setDownloadsDirectory(_ url: URL) {}
    func setExtensionDirectories(_ directories: [String]) {}
    func loadedExtensions() -> [BrowserExtensionInfo] { [] }
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        completion?()
    }
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        requestedURLs.append(urlString)
        if let match = payloadByEndpointPrefix.first(where: { urlString.contains($0.prefix) }) {
            completion(match.data)
        } else {
            completion(Data("{}".utf8))
        }
    }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        completion(nil)
    }
}

// MARK: - Shard P021 & P022

@MainActor
public final class Shard_P021_P022: PropertyTestShard {
    private static let sentinelTitle = "__PTK_P021_PENDING__"

    private static var gb18030Encoding: String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
    }

    private static func makeOpenSearchPayload(query: String, terms: [String], descs: [String]) throws -> Data {
        let arr: [Any] = [query, terms, descs]
        return try JSONSerialization.data(withJSONObject: arr, options: [])
    }

    private static func makeBaiduSugrecPayload(query: String, terms: [String]) throws -> Data {
        let items: [[String: Any]] = terms.map { ["q": $0] }
        let dict: [String: Any] = ["q": query, "g": items]
        return try JSONSerialization.data(withJSONObject: dict, options: [])
    }

    private static func encodeGB18030JSON(_ utf8Data: Data) -> Data? {
        guard let str = String(data: utf8Data, encoding: .utf8) else { return nil }
        return str.data(using: gb18030Encoding)
    }

    /// Reference normalization matching AppState.parseSearchSuggestions invariants.
    private static func expectedNormalizedTerms(from rawTerms: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in rawTerms {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            out.append(trimmed)
            if out.count >= 10 { break }
        }
        return out
    }

    /// Pre-fix `<commit>~1` (`449fb78~1`) parser: UTF-8 OpenSearch array only, no case-dedup, no cap 10, no Baidu `sugrec` dict.
    private static func prefixParseOpenSearchSuggestions(data: Data, engineKind: SearchEngineKind) -> [AddressBarSuggestion] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              json.count >= 2,
              let terms = json[1] as? [String] else {
            return []
        }
        let descriptions = (json.count >= 3 ? json[2] as? [String] : nil) ?? []
        var out: [AddressBarSuggestion] = []
        for (idx, rawTerm) in terms.enumerated() {
            let term = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            let desc = idx < descriptions.count ? descriptions[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            out.append(AddressBarSuggestion(
                kind: .search,
                title: term,
                subtitle: desc,
                urlString: engineKind.searchURL(for: term),
                systemImage: "magnifyingglass",
                sectionTitle: engineKind.suggestionsSectionTitle
            ))
        }
        return out
    }

    @MainActor
    private static func pumpRunLoop(until condition: () -> Bool, timeout: TimeInterval = 2.0) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        return condition()
    }

    public override class func register(into registry: PropertyTestRegistry) {
        // MARK: BUG-021 (P021)
        registry.register(
            bugId: "BUG-021",
            propId: "P021",
            title: "Search suggestion parser safety, GB18030/UTF-8, dedup & cap 10",
            commit: "449fb78",
            trials: 12,
            head: { prng, trial in
                let baiduURL = SearchEngineKind.baidu.suggestEndpointURL(for: "天气预报")
                try ptkAssert(
                    baiduURL?.absoluteString.hasPrefix("https://www.baidu.com/sugrec?prod=pc&wd=") == true,
                    "Baidu suggest endpoint must target www.baidu.com/sugrec"
                )

                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ptk_p021_\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: tmpDir) }

                let pm = PersistenceManager(baseDirectory: tmpDir)
                let store = SettingsStore(persistence: pm)
                store.settings.enableSmartSearchField = true
                store.settings.includeSearchEngineSuggestions = true

                let mockEngine = P021MockBrowserEngine()
                let appState = AppState(engine: mockEngine, settingsStore: store, persistence: pm)

                // Generate >20 raw terms with case-variants, whitespace padding, and empties
                var rawTerms: [String] = []
                var descs: [String] = []
                let baseCount = prng.nextInt(in: 12...16)
                for i in 0..<baseCount {
                    let word = "Term\(trial)_\(i)_" + prng.nextASCIIString(minLength: 3, maxLength: 8)
                    rawTerms.append(word)
                    descs.append(prng.nextBool() ? "desc_\(i)" : "")
                    if prng.nextBool(probability: 0.7) {
                        rawTerms.append(word.uppercased())
                        descs.append("dup_upper")
                    }
                    if prng.nextBool(probability: 0.5) {
                        rawTerms.append("  \(word.lowercased())  ")
                        descs.append("dup_lower")
                    }
                }
                rawTerms.insert("", at: 0)
                descs.insert("", at: 0)
                rawTerms.append("   \n\t ")
                descs.append("")
                try ptkAssert(rawTerms.count > 20, "Generator must produce >20 suggestion candidates")

                let openSearchEngine = prng.pick(from: [SearchEngineKind.google, .bing, .duckDuckGo, .perplexity])
                let qOpen = "qopen\(trial)_\(prng.nextASCIIString(minLength: 3, maxLength: 6))"
                let qBaiduUTF8 = "qbaidu\(trial)_\(prng.nextASCIIString(minLength: 3, maxLength: 6))"
                let qBaiduGB = "qgb\(trial)_\(prng.nextASCIIString(minLength: 3, maxLength: 6))"
                let qOpenGB = "qogb\(trial)_\(prng.nextASCIIString(minLength: 3, maxLength: 6))"
                let qBad = "qbad\(trial)_\(prng.nextASCIIString(minLength: 3, maxLength: 6))"

                let openPayload = try makeOpenSearchPayload(query: qOpen, terms: rawTerms, descs: descs)
                let baiduUTF8Payload = try makeBaiduSugrecPayload(query: qBaiduUTF8, terms: rawTerms)

                let cnRawTerms = (0..<14).map { idx -> String in
                    let ascii = prng.nextASCIIString(minLength: 2, maxLength: 5)
                    return idx % 3 == 0 ? "中文建议\(idx)_\(ascii.uppercased())" : "中文建议\(idx % 5)_\(ascii.lowercased())"
                }
                let baiduGBUTF8 = try makeBaiduSugrecPayload(query: qBaiduGB, terms: cnRawTerms)
                guard let baiduGBPayload = encodeGB18030JSON(baiduGBUTF8) else {
                    try ptkFail("Failed to encode Baidu sugrec test payload as GB18030")
                }
                try ptkAssert((try? JSONSerialization.jsonObject(with: baiduGBPayload)) == nil,
                              "GB18030 Baidu payload must not be valid UTF-8 JSON")

                let openGBUTF8 = try makeOpenSearchPayload(query: qOpenGB, terms: cnRawTerms, descs: [])
                guard let openGBPayload = encodeGB18030JSON(openGBUTF8) else {
                    try ptkFail("Failed to encode OpenSearch test payload as GB18030")
                }

                let malformedChoices: [Data] = [
                    Data("{truncated".utf8),
                    Data("[123, {\"not\": \"strings\"}]".utf8),
                    Data("{\"g\": \"not-an-array\"}".utf8),
                    Data((0..<prng.nextInt(in: 4...32)).map { _ in UInt8(prng.nextInt(in: 1...254)) })
                ]
                var badPayload = prng.pick(from: malformedChoices)
                if badPayload.isEmpty { badPayload = Data("{bad".utf8) }

                mockEngine.payloadByEndpointPrefix = [
                    (qOpen, openPayload),
                    (qBaiduUTF8, baiduUTF8Payload),
                    (qBaiduGB, baiduGBPayload),
                    (qOpenGB, openGBPayload),
                    (qBad, badPayload),
                ]

                @MainActor
                func makePendingWindow(query: String) -> BrowserWindowState {
                    let w = BrowserWindowState(appState: appState)
                    w.isAddressBarFocused = true
                    w.addressBarDraftText = query
                    w.liveSearchSuggestions = [
                        AddressBarSuggestion(kind: .search, title: sentinelTitle, subtitle: "", urlString: "", systemImage: "magnifyingglass")
                    ]
                    return w
                }

                let wOpen = makePendingWindow(query: qOpen)
                let wBaiduUTF8 = makePendingWindow(query: qBaiduUTF8)
                let wBaiduGB = makePendingWindow(query: qBaiduGB)
                let wOpenGB = makePendingWindow(query: qOpenGB)
                let wBad = makePendingWindow(query: qBad)

                store.settings.searchEngine = openSearchEngine
                appState.fetchLiveSearchSuggestions(for: qOpen, in: wOpen)
                appState.fetchLiveSearchSuggestions(for: qOpenGB, in: wOpenGB)
                appState.fetchLiveSearchSuggestions(for: qBad, in: wBad)

                store.settings.searchEngine = .baidu
                appState.fetchLiveSearchSuggestions(for: qBaiduUTF8, in: wBaiduUTF8)
                appState.fetchLiveSearchSuggestions(for: qBaiduGB, in: wBaiduGB)

                let allWindows = [wOpen, wBaiduUTF8, wBaiduGB, wOpenGB, wBad]
                let finished = pumpRunLoop(until: {
                    allWindows.allSatisfy { w in
                        !w.liveSearchSuggestions.contains(where: { $0.title == sentinelTitle })
                    }
                }, timeout: 2.5)
                try ptkAssert(finished, "fetchLiveSearchSuggestions did not finish within timeout")
                try ptkAssert(mockEngine.requestedURLs.count == 5, "All 5 suggestion fetches must route through engine.fetchURL")

                let expectedRaw = expectedNormalizedTerms(from: rawTerms)
                let expectedCN = expectedNormalizedTerms(from: cnRawTerms)

                for (label, list, expected) in [
                    ("OpenSearch UTF-8", wOpen.liveSearchSuggestions, expectedRaw),
                    ("Baidu sugrec UTF-8", wBaiduUTF8.liveSearchSuggestions, expectedRaw),
                    ("Baidu sugrec GB18030", wBaiduGB.liveSearchSuggestions, expectedCN),
                    ("OpenSearch GB18030", wOpenGB.liveSearchSuggestions, expectedCN),
                ] {
                    try ptkAssert(list.count <= 10, "\(label): count \(list.count) exceeded cap 10")
                    try ptkAssert(!list.isEmpty, "\(label): expected non-empty parsed suggestions")
                    let lowerSet = Set(list.map { $0.title.lowercased() })
                    try ptkAssert(lowerSet.count == list.count, "\(label): duplicate case-insensitive suggestions found")
                    try ptkAssert(list.map(\.title) == expected, "\(label): parsed titles mismatch expected deduplicated order")
                }

                // Malformed JSON may legitimately parse as [] or safely produce <=10 deduped items if random bytes happen to form valid JSON
                try ptkAssert(wBad.liveSearchSuggestions.count <= 10, "Malformed payload exceeded cap 10")
                try ptkAssert(
                    Set(wBad.liveSearchSuggestions.map { $0.title.lowercased() }).count == wBad.liveSearchSuggestions.count,
                    "Malformed payload produced duplicate suggestions"
                )
            },
            prefix: { prng, trial in
                var rawTerms: [String] = []
                for i in 0..<14 {
                    let t = "Term\(trial)_\(i)_" + prng.nextASCIIString(minLength: 3, maxLength: 6)
                    rawTerms.append(t)
                    rawTerms.append(t.uppercased())
                }
                let openPayload = try makeOpenSearchPayload(query: "test", terms: rawTerms, descs: [])
                let openParsed = prefixParseOpenSearchSuggestions(data: openPayload, engineKind: .google)

                let baiduUTF8 = try makeBaiduSugrecPayload(query: "百度", terms: ["12306官网", "12306订票"])
                let baiduParsed = prefixParseOpenSearchSuggestions(data: baiduUTF8, engineKind: .baidu)

                let baiduGB = encodeGB18030JSON(baiduUTF8) ?? Data()
                let baiduGBParsed = prefixParseOpenSearchSuggestions(data: baiduGB, engineKind: .baidu)

                try ptkAssert(openParsed.count <= 10, "Pre-fix parser exceeded cap 10 (got \(openParsed.count))")
                try ptkAssert(Set(openParsed.map { $0.title.lowercased() }).count == openParsed.count,
                              "Pre-fix parser failed case-insensitive dedup")
                try ptkAssert(!baiduParsed.isEmpty, "Pre-fix parser failed on Baidu sugrec UTF-8 JSON")
                try ptkAssert(!baiduGBParsed.isEmpty, "Pre-fix parser failed on Baidu GB18030 payload")
            }
        )

        // MARK: BUG-022 (P022)
        registry.register(
            bugId: "BUG-022",
            propId: "P022",
            title: "FocusAwareURLTextField immediate first responder & click-select-all",
            commit: "8fe015b",
            trials: 30,
            head: { prng, trial in
                _ = NSApplication.shared

                let textSamples = [
                    "",
                    "https://www.apple.com",
                    "https://example.org/\(prng.nextASCIIString(minLength: 4, maxLength: 16))",
                    "https://测试.example/\(prng.nextUnicodeString(minLength: 2, maxLength: 8))",
                ]
                let text = prng.pick(from: textSamples)

                let win = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 640, height: 140),
                    styleMask: [.titled, .closable],
                    backing: .buffered,
                    defer: false
                )
                defer { win.orderOut(nil) }

                let field = FocusAwareURLTextField(frame: NSRect(x: 16, y: 40, width: 420, height: 24))
                field.isEditable = true
                field.isSelectable = true
                field.stringValue = text
                field.shouldFocusOnAttach = true

                // Calling claimFirstResponderAndSelectAll before window attach must keep shouldFocusOnAttach = true.
                field.claimFirstResponderAndSelectAll()
                try ptkAssert(field.shouldFocusOnAttach, "Trial \(trial): shouldFocusOnAttach must stay true while window is nil")

                win.contentView?.addSubview(field)
                defer { field.removeFromSuperview() }

                let claimed = pumpRunLoop(until: {
                    !field.shouldFocusOnAttach && win.firstResponder === field.currentEditor()
                }, timeout: 0.5)
                try ptkAssert(claimed, "Trial \(trial): FocusAwareURLTextField failed to claim first responder on window attach")
                try ptkAssert(!field.shouldFocusOnAttach, "Trial \(trial): shouldFocusOnAttach must clear after attach")
                try ptkAssert(win.firstResponder === field.currentEditor(), "Trial \(trial): window.firstResponder !== field.currentEditor()")

                if !text.isEmpty {
                    let editor = field.currentEditor() as? NSTextView
                    let expectedLen = (text as NSString).length
                    try ptkAssert(
                        editor?.selectedRange() == NSRange(location: 0, length: expectedLen),
                        "Trial \(trial): expected full selection (0, \(expectedLen)), got \(String(describing: editor?.selectedRange()))"
                    )
                }

                // Verify .safariumReclaimAddressBarFocus notification reclaims first responder after focus loss.
                win.makeFirstResponder(nil)
                try ptkAssert(win.firstResponder !== field.currentEditor(), "Trial \(trial): failed to clear first responder")
                NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win)
                let reclaimed = pumpRunLoop(until: { win.firstResponder === field.currentEditor() }, timeout: 0.5)
                try ptkAssert(reclaimed, "Trial \(trial): .safariumReclaimAddressBarFocus failed to reclaim first responder")

                // Verify shouldFocusOnAttach = false does NOT steal first responder on attach.
                let win2 = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 480, height: 120),
                    styleMask: [.titled, .closable],
                    backing: .buffered,
                    defer: false
                )
                defer { win2.orderOut(nil) }

                let unfocusedField = FocusAwareURLTextField(frame: NSRect(x: 16, y: 40, width: 320, height: 24))
                unfocusedField.isEditable = true
                unfocusedField.stringValue = text
                unfocusedField.shouldFocusOnAttach = false
                win2.contentView?.addSubview(unfocusedField)
                defer { unfocusedField.removeFromSuperview() }

                _ = pumpRunLoop(until: { false }, timeout: 0.03)
                try ptkAssert(
                    win2.firstResponder !== unfocusedField.currentEditor(),
                    "Trial \(trial): field with shouldFocusOnAttach=false unexpectedly stole first responder"
                )
            },
            prefix: { prng, trial in
                _ = NSApplication.shared

                let text = prng.nextBool() ? "https://apple.com" : "https://example.org/\(prng.nextASCIIString(minLength: 3, maxLength: 8))"
                let win = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 640, height: 140),
                    styleMask: [.titled, .closable],
                    backing: .buffered,
                    defer: false
                )
                defer { win.orderOut(nil) }

                // Simulate pre-fix (`8fe015b~1`) plain NSTextField without `FocusAwareURLTextField` / `viewDidMoveToWindow` hook:
                // `makeNSView` returns an unattached NSTextField (`window == nil`), `updateNSView` skips `makeFirstResponder`,
                // and attaching to NSWindow drops first responder.
                let plainField = NSTextField(frame: NSRect(x: 16, y: 40, width: 420, height: 24))
                plainField.isEditable = true
                plainField.isSelectable = true
                plainField.stringValue = text

                let isFocused = true
                if isFocused, let attachedWin = plainField.window {
                    DispatchQueue.main.async {
                        if attachedWin.firstResponder !== plainField.currentEditor() {
                            attachedWin.makeFirstResponder(plainField)
                        }
                    }
                }

                win.contentView?.addSubview(plainField)
                defer { plainField.removeFromSuperview() }

                _ = pumpRunLoop(until: { win.firstResponder === plainField.currentEditor() }, timeout: 0.04)
                try ptkAssert(
                    win.firstResponder === plainField.currentEditor(),
                    "Trial \(trial): pre-fix plain NSTextField dropped first responder after attach (window was nil during updateNSView)"
                )
            }
        )
    }
}
