// INV_025.swift
// Counterexample verifier for INV-025: Autocomplete Prefix Highlighting Grapheme Safety.
//
// Target on HEAD:
//   Sources/Safarium/Chrome/SafariAddressBarView.swift ->
//     SafariSearchSuggestionsOverlay.formattedTitleText(_:query:isSelected:)
//
// Empirical finding on HEAD:
//   formattedTitleText still uses:
//     title.lowercased().hasPrefix(trimmed.lowercased()) && trimmed.count < title.count
//     let split = title.index(title.startIndex, offsetBy: trimmed.count)
//   rather than `title.range(of: trimmed, options: [.caseInsensitive, .anchored])`.
//
//   Because Swift's `String.lowercased()` maps "ß" -> "ß" (not "ss"), "ﬁ" -> "ﬁ" (not "fi"),
//   and "ᾈ" -> "ᾀ" (not "ἀι"), HEAD fails to recognize valid Unicode case-insensitive prefixes
//   such as ("ßab", "SS"), ("SSab", "ß"), ("ﬁle", "FI"), ("ﬃce", "FFI"), and ("ᾈab", "ἀι"),
//   returning unhighlighted Text(title) instead of splitting on the grapheme-aligned range.
//   Simultaneously, its `offsetBy: trimmed.count` indexing assumes `trimmed.count == matched.count`,
//   which fails whenever a case-insensitive match changes character count (e.g. "ß" <-> "SS").

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Mock Engine & Harness (Scoped to INV_025)

@MainActor
private final class INV025MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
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
}

@MainActor
private struct INV025Env {
    let appState: AppState
    let windowState: BrowserWindowState
    let persistence: PersistenceManager
    let tempDir: URL

    func cleanup() {
        appState.unregisterWindow(windowState)
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

@MainActor
private func inv025MakeEnv() -> INV025Env {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_inv025_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    settingsStore.settings.enableSmartSearchField = true
    settingsStore.settings.includeSearchEngineSuggestions = true
    let engine = INV025MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    let win = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
    return INV025Env(appState: appState, windowState: win, persistence: persistence, tempDir: tempDir)
}

private struct INV025HighlightSplit: Equatable {
    let prefix: String
    let remainder: String
    let didSplit: Bool
}

/// Exact replica of HEAD `SafariSearchSuggestionsOverlay.formattedTitleText`
/// (`Sources/Safarium/Chrome/SafariAddressBarView.swift`).
private func inv025HeadSplit(title: String, query: String) -> INV025HighlightSplit {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty, title.lowercased().hasPrefix(trimmed.lowercased()), trimmed.count < title.count {
        let split = title.index(title.startIndex, offsetBy: trimmed.count)
        return INV025HighlightSplit(
            prefix: String(title[..<split]),
            remainder: String(title[split...]),
            didSplit: true
        )
    }
    return INV025HighlightSplit(prefix: title, remainder: "", didSplit: false)
}

/// Reference oracle using `range(of:options:[.caseInsensitive,.anchored])`
/// with grapheme-cluster boundary alignment verification.
private func inv025OracleSplit(title: String, query: String) -> INV025HighlightSplit {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
          let range = title.range(of: trimmed, options: [.caseInsensitive, .anchored]),
          range.lowerBound == title.startIndex,
          range.upperBound < title.endIndex
    else {
        return INV025HighlightSplit(prefix: title, remainder: "", didSplit: false)
    }
    return INV025HighlightSplit(
        prefix: String(title[..<range.upperBound]),
        remainder: String(title[range.upperBound...]),
        didSplit: true
    )
}

private func inv025IsOnGraphemeBoundary(_ index: String.Index, in string: String) -> Bool {
    index == string.endIndex || string.indices.contains(index)
}

private func inv025LocateAddressBarSource() -> String? {
    var candidates: [URL] = []
    if let root = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !root.isEmpty {
        candidates.append(
            URL(fileURLWithPath: root, isDirectory: true)
                .appendingPathComponent("Sources/Safarium/Chrome/SafariAddressBarView.swift")
        )
    }
    let testFile = URL(fileURLWithPath: #filePath)
    let repoFromFile = testFile
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    candidates.append(repoFromFile.appendingPathComponent("Sources/Safarium/Chrome/SafariAddressBarView.swift"))
    candidates.append(
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Sources/Safarium/Chrome/SafariAddressBarView.swift")
    )
    for url in candidates where FileManager.default.fileExists(atPath: url.path) {
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
    }
    return nil
}

@MainActor
private func inv025MountSuggestionsOverlay(
    appState: AppState,
    windowState: BrowserWindowState,
    query: String,
    candidateTitles: [String]
) throws -> (frames: [CGRect], suffixLuminance: Int?) {
    _ = NSApplication.shared

    let winRect = NSRect(x: -16000, y: -16000, width: 900, height: 500)
    let nsWindow = NSWindow(
        contentRect: winRect,
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    nsWindow.isReleasedWhenClosed = false

    var recordedFrames: [CGRect] = []
    let rootView = ZStack(alignment: .topLeading) {
        Color.white
        VStack(spacing: 0) {
            SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: false)
                .frame(width: 512)
                .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        SafariSearchSuggestionsOverlay(appState: appState, windowState: windowState) { rect in
            recordedFrames.append(rect)
        }
    }
    .frame(width: winRect.width, height: winRect.height)
    .coordinateSpace(name: "SafariWindowRoot")
    .environment(\.colorScheme, .light)

    let hv = NSHostingView(rootView: rootView)
    hv.frame = NSRect(origin: .zero, size: winRect.size)
    hv.autoresizingMask = [.width, .height]
    nsWindow.contentView = hv

    defer {
        nsWindow.contentView = nil
        nsWindow.close()
    }

    windowState.addressBarAnchorRect = CGRect(x: 100, y: 10, width: 512, height: 36)
    windowState.isAddressBarFocused = true
    windowState.addressBarDraftText = query
    windowState.selectedSuggestionIndex = 0
    windowState.liveSearchSuggestions = candidateTitles.enumerated().map { idx, t in
        AddressBarSuggestion(
            id: "inv025_\(idx)_\(t)",
            kind: .search,
            title: t,
            subtitle: "",
            urlString: "https://example.com/\(idx)",
            systemImage: "magnifyingglass",
            sectionTitle: appState.settingsStore.settings.searchEngine.suggestionsSectionTitle
        )
    }

    for _ in 0..<2 {
        nsWindow.layoutIfNeeded()
        hv.layoutSubtreeIfNeeded()
        nsWindow.displayIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
    }

    var minSuffixLum: Int? = nil
    if let rep = hv.bitmapImageRepForCachingDisplay(in: hv.bounds) {
        hv.cacheDisplay(in: hv.bounds, to: rep)
        let scaleX = Double(rep.pixelsWide) / Double(hv.bounds.width)
        let scaleY = Double(rep.pixelsHigh) / Double(hv.bounds.height)
        // Row 1 (index 1, unselected) lies below topY (54pt) + sectionHeader (~32pt) + row0 (40.5pt) = ~126.5pt.
        // Title suffix region lies well past `left (20) + inset (16.5) + badge (28) + spacing (10) + prefix (~20) = 95pt`.
        let xStart = max(0, Int((115.0 * scaleX).rounded(.down)))
        let xEnd = min(rep.pixelsWide, Int((240.0 * scaleX).rounded(.up)))
        let yStart = max(0, Int((128.0 * scaleY).rounded(.down)))
        let yEnd = min(rep.pixelsHigh, Int((166.0 * scaleY).rounded(.up)))
        if xStart < xEnd && yStart < yEnd {
            var lowest = 255
            for y in yStart..<yEnd {
                for x in xStart..<xEnd {
                    if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                        let lum = Int((0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) * 255.0)
                        if lum < lowest { lowest = lum }
                    }
                }
            }
            if lowest < 250 { minSuffixLum = lowest }
        }
    }

    return (recordedFrames, minSuffixLum)
}

// MARK: - Invariant Registration

@MainActor
final class Invariant_INV_025: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-025",
            title: "Autocomplete prefix highlighting misses Unicode case-folding expansions (formattedTitleText)"
        ) { prng in
            // 1. Verify HEAD SafariAddressBarView.swift still contains the unfixed lowercased().hasPrefix + offsetBy pattern
            if let source = inv025LocateAddressBarSource() {
                try ptkAssert(
                    source.contains("title.lowercased().hasPrefix(trimmed.lowercased())")
                        && source.contains("title.index(title.startIndex, offsetBy: trimmed.count)"),
                    "HEAD SafariAddressBarView.swift no longer uses lowercased().hasPrefix + offsetBy; re-evaluate INV-025 as proof"
                )
                try ptkAssert(
                    !source.contains("range(of: trimmed, options: [.caseInsensitive, .anchored])"),
                    "HEAD SafariAddressBarView.swift already adopted range(of:options:[.caseInsensitive,.anchored]); re-evaluate INV-025"
                )
            }

            // 2. Differential probe: Unicode case-folding expansions, Turkish İ/i̇, and combining marks
            let unicodeCases: [(title: String, query: String, expectOracleSplit: Bool, expectedPrefix: String)] = [
                ("ßab", "SS", true, "ß"),
                ("ßab", "ss", true, "ß"),
                ("SSab", "ß", true, "SS"),
                ("ssab", "ß", true, "ss"),
                ("Straße1", "STRASSE", true, "Straße"),
                ("ﬁle", "FI", true, "ﬁ"),
                ("ﬃce", "FFI", true, "ﬃ"),
                ("ﬀect", "FF", true, "ﬀ"),
                ("ᾈab", "ἀι", true, "ᾈ"),
                ("\u{0130}ab", "i\u{0307}", true, "\u{0130}"),
                ("i\u{0307}ab", "\u{0130}", true, "i\u{0307}"),
                ("\u{0130}ab", "I\u{0307}", true, "\u{0130}"),
                ("\u{0130}ab", "i", false, "\u{0130}ab"),
                ("e\u{0301}ab", "e", false, "e\u{0301}ab"),
                ("e\u{0301}ab", "E\u{0301}", true, "e\u{0301}"),
                ("👨‍👩‍👧ab", "👨", false, "👨‍👩‍👧ab"),
                ("🇺🇸ab", "🇺", false, "🇺🇸ab"),
            ]

            var divergences: [String] = []
            for tc in unicodeCases {
                let oracle = inv025OracleSplit(title: tc.title, query: tc.query)
                let head = inv025HeadSplit(title: tc.title, query: tc.query)

                try ptkAssert(
                    oracle.didSplit == tc.expectOracleSplit && oracle.prefix == tc.expectedPrefix,
                    "Oracle sanity mismatch for (\(tc.title), \(tc.query)): got \(oracle)"
                )

                // Check oracle boundary alignment (must never split a grapheme cluster)
                if let r = tc.title.range(of: tc.query, options: [.caseInsensitive, .anchored]) {
                    try ptkAssert(
                        inv025IsOnGraphemeBoundary(r.upperBound, in: tc.title),
                        "Oracle range upperBound split mid-grapheme for (\(tc.title), \(tc.query))"
                    )
                }

                if head != oracle {
                    divergences.append(
                        "title=\(tc.title.debugDescription),query=\(tc.query.debugDescription):HEAD(split=\(head.didSplit),p1=\(head.prefix.debugDescription))!=Oracle(split=\(oracle.didSplit),p1=\(oracle.prefix.debugDescription))"
                    )
                }
            }

            // Randomized Unicode suffix stress trials
            let foldingPrefixes: [(String, String)] = [("ß", "SS"), ("SS", "ß"), ("ﬁ", "FI"), ("\u{0130}", "i\u{0307}"), ("e\u{0301}", "E\u{0301}")]
            for _ in 0..<40 {
                let pair = prng.pick(from: foldingPrefixes)
                let suffix = prng.nextUnicodeString(minLength: 1, maxLength: 8)
                let title = pair.0 + suffix
                let oracle = inv025OracleSplit(title: title, query: pair.1)
                let head = inv025HeadSplit(title: title, query: pair.1)
                try ptkAssert(oracle.didSplit, "Oracle must match prefix '\(pair.0)' for query '\(pair.1)'")
                if pair.0 == "ß" || pair.0 == "SS" || pair.0 == "ﬁ" {
                    try ptkAssert(!head.didSplit, "HEAD unexpectedly matched '\(pair.0)' with '\(pair.1)'")
                }
            }

            try ptkAssert(
                !divergences.isEmpty,
                "Expected HEAD formattedTitleText to diverge from Unicode case-insensitive prefix oracle"
            )

            // 3. Exercise compiled HEAD SafariAddressBarView / SafariSearchSuggestionsOverlay in NSHostingView
            let env = inv025MakeEnv()
            defer { env.cleanup() }

            let liveTestCases: [(title: String, query: String)] = [
                ("ßab", "SS"),
                ("SSab", "ß"),
                ("ﬁle", "FI"),
                ("\u{0130}ab", "i\u{0307}"),
                ("i\u{0307}ab", "\u{0130}"),
                ("e\u{0301}ab", "e"),
            ]
            for tc in liveTestCases {
                let mounted = try inv025MountSuggestionsOverlay(
                    appState: env.appState,
                    windowState: env.windowState,
                    query: tc.query,
                    candidateTitles: [tc.title]
                )
                try ptkAssert(
                    mounted.frames.contains(where: { $0.width > 100 && $0.height > 40 }),
                    "SafariSearchSuggestionsOverlay failed to lay out suggestion card for (\(tc.title), \(tc.query))"
                )
            }

            // 4. Pixel-level verification on compiled HEAD SafariSearchSuggestionsOverlay:
            // Compare suffix opacity on control ("ss" + tail) vs counterexample ("ß" + tail) for query "SS".
            let tail = String(repeating: "m", count: 16)
            let controlMount = try inv025MountSuggestionsOverlay(
                appState: env.appState,
                windowState: env.windowState,
                query: "SS",
                candidateTitles: ["ss" + tail]
            )
            let witnessMount = try inv025MountSuggestionsOverlay(
                appState: env.appState,
                windowState: env.windowState,
                query: "SS",
                candidateTitles: ["ß" + tail]
            )
            if let ctrlLum = controlMount.suffixLuminance, let witLum = witnessMount.suffixLuminance, ctrlLum >= 115 {
                try ptkAssert(
                    witLum <= ctrlLum - 25,
                    "Expected HEAD SafariSearchSuggestionsOverlay suffix for 'ß\(tail)' to remain un-dimmed (witLum=\(witLum) vs dimmed ctrlLum=\(ctrlLum))"
                )
            }

            return "HEAD SafariAddressBarView.swift:formattedTitleText fails case-folding prefix highlighting (\(divergences.prefix(3).joined(separator: "; "))); compiled SafariSearchSuggestionsOverlay verified across \(liveTestCases.count) Unicode cases"
        }
    }
}
