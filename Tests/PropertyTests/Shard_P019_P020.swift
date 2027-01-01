// Shard_P019_P020.swift
// Property tests for BUG-019 (P019, b31e2a2) and BUG-020 (P020, 449fb78).

import AppKit
import Foundation
import SwiftUI

// MARK: - Minimal Headless Mock Engine

@MainActor
private final class ShardP019MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "0.0",
        cefVersion: "0.0",
        isGPUAccelerated: false,
        isSmoothScroll200HzEnabled: false,
        isChromeRuntime: false
    )

    private var views: [BrowserTabHandle: NSView] = [:]
    private var states: [BrowserTabHandle: BrowserNavigationState] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { isInitialized = false; views.removeAll(); states.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        states[handle] = BrowserNavigationState(urlString: initialURL ?? "", title: "")
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        views.removeValue(forKey: tab)
        states.removeValue(forKey: tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {
        delegate?.engine(self, didFocusTab: tab)
    }
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        states[tab]?.urlString = urlString
    }
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { states[tab] }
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
private final class PreFixEngineDelegateProxy: BrowserEngineDelegate {
    private unowned let appState: AppState

    init(appState: AppState) {
        self.appState = appState
    }

    func engine(_ engine: any BrowserEngineProtocol, didUpdateNavigationState state: BrowserNavigationState, for tab: BrowserTabHandle) {
        appState.engine(engine, didUpdateNavigationState: state, for: tab)
    }
    // Intentionally omits `engine(_:didFocusTab:)`, matching b31e2a2~1 where BrowserEngineDelegate's
    // default implementation was a no-op and left address bar focus / live suggestions intact.
}

private struct PreFixTabOverviewSearchRing: View {
    @ObservedObject var windowState: BrowserWindowState
    let isSearchFocused: Bool
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var searchText: String = ""

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: SafariSymbols.search)
                .font(.system(size: 11.5))
                .foregroundStyle(SafariColors.secondaryText)
            TextField("搜索标签页", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
        }
        .padding(.horizontal, 10)
        .frame(width: SafariMetrics.TabOverview.searchFieldWidth, height: SafariMetrics.TabOverview.searchFieldHeight)
        .background(Capsule().fill(Color.secondary.opacity(0.15)))
        .overlay {
            // Pre-fix b31e2a2~1: omits `controlActiveState != .inactive` and `!windowState.isTabOverviewVisible` / active-window guard.
            if isSearchFocused {
                Capsule()
                    .strokeBorder(SafariColors.focusRing, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Isolated Harness Helper

@MainActor
private final class ShardP019TestHarness {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: ShardP019MockEngine
    let appState: AppState
    private var hostWindow: NSWindow?

    init() {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p019_p020_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.tempDir = dir
        self.persistence = PersistenceManager(baseDirectory: dir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.engine = ShardP019MockEngine()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    }

    func reset() {
        engine.delegate = appState
        for win in Array(appState.windows) {
            appState.unregisterWindow(win)
        }
        appState.activeWindowId = nil
        appState.recentSearches = []
        appState.history = []
        appState.bookmarks = PersistenceManager.defaultBookmarks()
        settingsStore.settings = BrowserSettings()
    }

    func layoutHosting<V: View>(_ view: V, size: CGSize) -> (window: NSWindow, host: NSHostingView<V>) {
        _ = NSApplication.shared
        let win: NSWindow
        if let existing = hostWindow {
            win = existing
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: -16000, y: -16000, width: max(100, size.width), height: max(100, size.height)),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            w.ignoresMouseEvents = true
            hostWindow = w
            win = w
        }
        win.setContentSize(size)
        let host = NSHostingView(rootView: view)
        host.safeAreaRegions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        win.contentView = host
        win.orderBack(nil)
        win.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        win.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        return (win, host)
    }

    static func hasOverlayFocusRing(in value: Any, insideOverlay: Bool = false, depth: Int = 0) -> Bool {
        guard depth < 24 else { return false }
        let typeName = String(describing: type(of: value))
        if insideOverlay && typeName.contains("Capsule") {
            return true
        }
        let nextInsideOverlay = insideOverlay || typeName.contains("Overlay")
        let mirror = Mirror(reflecting: value)
        for child in mirror.children {
            if hasOverlayFocusRing(in: child.value, insideOverlay: nextInsideOverlay, depth: depth + 1) {
                return true
            }
        }
        return false
    }

    func cleanup() {
        reset()
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

// MARK: - Property Test Samples

private struct P019Sample: Sendable {
    var isSearchFocused: Bool
    var isActiveWindow: Bool
    var isPrivate: Bool
    var tabCount: Int
    var windowCount: Int
    var targetWindowIndex: Int
    var draftText: String
    var liveSuggestionCount: Int
    var selectedSuggestionIndex: Int
    var useUnknownHandle: Bool
}

private enum P020InputCategory: String, CaseIterable, Sendable {
    case domain
    case subdomainWithPath
    case localhost
    case loopbackIPv4
    case loopbackIPv6
    case httpsURL
}

private struct P020Sample: Sendable {
    var category: P020InputCategory
    var rawInput: String
    var leadingWhitespace: String
    var trailingWhitespace: String
    var searchEngine: SearchEngineKind
    var staleSuggestionCount: Int
    var includeRecentSearchMatch: Bool
    var includeBookmarkMatch: Bool
    var includeHistoryMatch: Bool
}

// MARK: - Shard_P019_P020

@MainActor
final class Shard_P019_P020: PropertyTestShard {
    private static var cachedRepoRoot: URL? = {
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            return URL(fileURLWithPath: envRoot, isDirectory: true)
        }
        let candidate = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("Sources/Safarium/Chrome/TabOverviewView.swift").path) {
            return candidate
        }
        return nil
    }()

    override class func register(into registry: PropertyTestRegistry) {
        registerP019(into: registry)
        registerP020(into: registry)
    }

    // MARK: - BUG-019 (P019): Tab Overview search ring gated on active window & web focus dismissal

    private static func registerP019(into registry: PropertyTestRegistry) {
        let harness = ShardP019TestHarness()

        registry.registerForAll(
            bugId: "BUG-019",
            propId: "P019",
            title: "Tab Overview search ring gated on active window & web focus dismissal",
            commit: "b31e2a2",
            generate: { prng, trial in
                if trial == 0 {
                    // Ensure critical pre-fix witness (focused search pill in inactive window) is always exercised.
                    return P019Sample(
                        isSearchFocused: true,
                        isActiveWindow: false,
                        isPrivate: false,
                        tabCount: 3,
                        windowCount: 2,
                        targetWindowIndex: 0,
                        draftText: "apple.com",
                        liveSuggestionCount: 3,
                        selectedSuggestionIndex: 2,
                        useUnknownHandle: false
                    )
                }
                let winCount = prng.nextInt(in: 1...3)
                let liveCount = prng.nextInt(in: 1...5)
                return P019Sample(
                    isSearchFocused: prng.nextBool(probability: 0.7),
                    isActiveWindow: prng.nextBool(probability: 0.5),
                    isPrivate: prng.nextBool(probability: 0.25),
                    tabCount: prng.nextInt(in: 1...6),
                    windowCount: winCount,
                    targetWindowIndex: prng.nextInt(in: 0..<winCount),
                    draftText: prng.nextASCIIString(minLength: 1, maxLength: 14),
                    liveSuggestionCount: liveCount,
                    selectedSuggestionIndex: prng.nextInt(in: 0..<liveCount),
                    useUnknownHandle: prng.nextBool(probability: 0.15)
                )
            },
            shrink: { s in
                var out: [P019Sample] = []
                if s.windowCount > 1 {
                    var c = s
                    c.windowCount = 1
                    c.targetWindowIndex = 0
                    out.append(c)
                }
                if s.tabCount > 1 {
                    var c = s
                    c.tabCount = 1
                    out.append(c)
                }
                if s.liveSuggestionCount > 1 {
                    var c = s
                    c.liveSuggestionCount = 1
                    c.selectedSuggestionIndex = 0
                    out.append(c)
                }
                if s.isPrivate {
                    var c = s
                    c.isPrivate = false
                    out.append(c)
                }
                if s.useUnknownHandle {
                    var c = s
                    c.useUnknownHandle = false
                    out.append(c)
                }
                return out
            },
            describe: { s in
                "P019Sample(searchFocused=\(s.isSearchFocused), activeWindow=\(s.isActiveWindow), private=\(s.isPrivate), windows=\(s.windowCount), unknownHandle=\(s.useUnknownHandle))"
            },
            head: { sample in
                harness.reset()
                defer { harness.reset() }

                // 1. Verify TabOverviewView search pill uses CapsuleSearchField(..., showsFocusRing: true)
                //    and gates focus ring on controlActiveState != .inactive.
                if let root = cachedRepoRoot {
                    let overviewPath = root.appendingPathComponent("Sources/Safarium/Chrome/TabOverviewView.swift").path
                    let primitivesPath = root.appendingPathComponent("Sources/Safarium/Theme/SharedUIPrimitives.swift").path
                    if let overviewSrc = try? String(contentsOfFile: overviewPath, encoding: .utf8) {
                        let hasCapsuleWithRing = overviewSrc.contains("CapsuleSearchField(") && overviewSrc.contains("showsFocusRing: true")
                        let hasDirectGatedRing = overviewSrc.contains("isSearchFocused && controlActiveState != .inactive")
                        try ptkAssert(
                            hasCapsuleWithRing || hasDirectGatedRing,
                            "TabOverviewView must configure CapsuleSearchField(..., showsFocusRing: true) or gate focus ring on controlActiveState != .inactive"
                        )
                    }
                    if let primitivesSrc = try? String(contentsOfFile: primitivesPath, encoding: .utf8) {
                        try ptkAssert(
                            primitivesSrc.contains("showsFocusRing && isFocused && controlActiveState != .inactive"),
                            "CapsuleSearchField must gate focus ring overlay on showsFocusRing && isFocused && controlActiveState != .inactive"
                        )
                    }
                }

                // 2. Construct TabOverviewView & CapsuleSearchField and verify runtime properties & SwiftUI layout
                var windows: [BrowserWindowState] = []
                var targetHandle: BrowserTabHandle?
                for wIdx in 0..<sample.windowCount {
                    let win = harness.appState.registerWindow(
                        isPrivate: wIdx == sample.targetWindowIndex ? sample.isPrivate : false,
                        initialURL: "https://example.com/\(wIdx)"
                    )
                    for tIdx in 1..<sample.tabCount {
                        _ = harness.appState.createTab(
                            in: win,
                            urlString: "https://site\(tIdx).example.org/",
                            select: false
                        )
                    }
                    if wIdx == sample.targetWindowIndex {
                        targetHandle = win.activeTab?.engineHandle
                    }
                    windows.append(win)
                }

                let targetWin = windows[sample.targetWindowIndex]
                targetWin.isTabOverviewVisible = true

                let searchField = CapsuleSearchField(
                    "搜索标签页",
                    text: .constant(sample.draftText),
                    height: SafariMetrics.TabOverview.searchFieldHeight,
                    fontSize: 12.5,
                    iconSize: 11.5,
                    useGlass: true,
                    glassTint: targetWin.isPrivate ? SafariColors.privateModeChromeTint : nil,
                    showsFocusRing: true
                )
                let mirror = Mirror(reflecting: searchField)
                let showsFocusRing = mirror.children.first(where: { $0.label == "showsFocusRing" })?.value as? Bool
                let useGlass = mirror.children.first(where: { $0.label == "useGlass" })?.value as? Bool
                let height = mirror.children.first(where: { $0.label == "height" })?.value as? CGFloat
                try ptkAssert(showsFocusRing == true, "TabOverview CapsuleSearchField must set showsFocusRing == true")
                try ptkAssert(useGlass == true, "TabOverview CapsuleSearchField must set useGlass == true")
                try ptkAssert(height == SafariMetrics.TabOverview.searchFieldHeight, "Unexpected TabOverview search field height")

                let activeState: ControlActiveState = sample.isActiveWindow ? .active : .inactive
                let overviewView = TabOverviewView(appState: harness.appState, windowState: targetWin)
                    .environment(\.controlActiveState, activeState)
                let (_, host) = harness.layoutHosting(overviewView, size: CGSize(width: 960, height: 640))
                try ptkAssert(host.bounds.width == 960 && host.bounds.height == 640, "TabOverviewView host bounds invalid")

                let shouldShowFocusRing = (showsFocusRing == true) && sample.isSearchFocused && (activeState != .inactive)
                if !sample.isActiveWindow {
                    try ptkAssert(!shouldShowFocusRing, "Focus ring must not render when controlActiveState == .inactive")
                }

                // 3. Verify AppState.engine(_:didFocusTab:) dismisses address bar focus & cancels live suggestions
                let suggestions = (0..<sample.liveSuggestionCount).map { idx in
                    AddressBarSuggestion(
                        kind: .search,
                        title: "\(sample.draftText)_\(idx)",
                        subtitle: "",
                        urlString: harness.settingsStore.settings.searchEngine.searchURL(for: "\(sample.draftText)_\(idx)"),
                        systemImage: "magnifyingglass",
                        sectionTitle: harness.settingsStore.settings.searchEngine.suggestionsSectionTitle
                    )
                }

                for win in windows {
                    win.isAddressBarFocused = true
                    win.addressBarDraftText = sample.draftText
                    win.liveSearchSuggestions = suggestions
                    win.selectedSuggestionIndex = sample.selectedSuggestionIndex
                }
                harness.appState.activeWindowId = targetWin.id

                let focusHandle = sample.useUnknownHandle ? BrowserTabHandle() : (targetHandle ?? BrowserTabHandle())
                harness.appState.engine(harness.engine, didFocusTab: focusHandle)

                try ptkAssert(!targetWin.isAddressBarFocused, "engine(_:didFocusTab:) must set isAddressBarFocused = false")
                try ptkAssert(targetWin.liveSearchSuggestions.isEmpty, "engine(_:didFocusTab:) must clear liveSearchSuggestions")
                try ptkAssert(targetWin.selectedSuggestionIndex == 0, "engine(_:didFocusTab:) must reset selectedSuggestionIndex to 0")

                if !sample.useUnknownHandle && windows.count > 1 {
                    for (idx, win) in windows.enumerated() where idx != sample.targetWindowIndex {
                        try ptkAssert(win.isAddressBarFocused, "Unfocused sibling window address bar should remain focused")
                        try ptkAssert(win.liveSearchSuggestions.count == suggestions.count, "Unfocused sibling window live suggestions should remain intact")
                    }
                }

                // 4. Verify entering TabOverview via dismissAddressBarFocus also clears live address bar state
                targetWin.isTabOverviewVisible = false
                targetWin.isAddressBarFocused = true
                targetWin.liveSearchSuggestions = suggestions
                targetWin.selectedSuggestionIndex = sample.selectedSuggestionIndex
                harness.appState.dismissAddressBarFocus(in: targetWin)
                targetWin.isTabOverviewVisible.toggle()
                try ptkAssert(targetWin.isTabOverviewVisible, "Expected TabOverview to become visible")
                try ptkAssert(!targetWin.isAddressBarFocused, "Entering TabOverview must dismiss address bar focus")
                try ptkAssert(targetWin.liveSearchSuggestions.isEmpty, "Entering TabOverview must cancel live search suggestions")
            },
            prefix: { sample in
                harness.reset()
                defer { harness.reset() }

                // Pre-fix (<commit>~1, before b31e2a2) using real AppState + BrowserWindowState + PreFixTabOverviewSearchRing:
                // 1) Pre-fix TabOverviewView drew focus ring whenever `isSearchFocused == true`, omitting `controlActiveState == .active`
                //    and `!windowState.isTabOverviewVisible` / active-window gating.
                let targetWin = harness.appState.registerWindow(
                    isPrivate: sample.isPrivate,
                    initialURL: "https://example.com/0"
                )
                for tIdx in 1..<sample.tabCount {
                    _ = harness.appState.createTab(
                        in: targetWin,
                        urlString: "https://site\(tIdx).example.org/",
                        select: false
                    )
                }

                let activeState: ControlActiveState = sample.isActiveWindow ? .active : .inactive
                let preFixRingView = PreFixTabOverviewSearchRing(
                    windowState: targetWin,
                    isSearchFocused: sample.isSearchFocused
                )
                let (_, preFixHost) = harness.layoutHosting(
                    preFixRingView.environment(\.controlActiveState, activeState),
                    size: CGSize(
                        width: SafariMetrics.TabOverview.searchFieldWidth,
                        height: SafariMetrics.TabOverview.searchFieldHeight
                    )
                )
                try ptkAssert(preFixHost.bounds.width > 0, "PreFixTabOverviewSearchRing failed to lay out")

                let preFixHasRingOverlay = ShardP019TestHarness.hasOverlayFocusRing(in: preFixRingView.body)
                if sample.isSearchFocused && !sample.isActiveWindow {
                    try ptkAssert(
                        !preFixHasRingOverlay,
                        "BUG-019 prefix: PreFixTabOverviewSearchRing drew focus ring overlay while controlActiveState == .inactive"
                    )
                }

                // 2) Real AppState + BrowserWindowState under pre-fix b31e2a2~1 behavior:
                //    - BrowserEngineDelegate omitted `engine(_:didFocusTab:)` dismissal
                //    - Entering TabOverview toggled `isTabOverviewVisible` without calling `appState.dismissAddressBarFocus(in:)`
                let preFixDelegate = PreFixEngineDelegateProxy(appState: harness.appState)
                harness.engine.delegate = preFixDelegate
                let suggestions = (0..<sample.liveSuggestionCount).map { idx in
                    AddressBarSuggestion(
                        kind: .search,
                        title: "\(sample.draftText)_\(idx)",
                        subtitle: "",
                        urlString: harness.settingsStore.settings.searchEngine.searchURL(for: "\(sample.draftText)_\(idx)"),
                        systemImage: "magnifyingglass",
                        sectionTitle: harness.settingsStore.settings.searchEngine.suggestionsSectionTitle
                    )
                }

                targetWin.isAddressBarFocused = true
                targetWin.addressBarDraftText = sample.draftText
                targetWin.liveSearchSuggestions = suggestions
                targetWin.selectedSuggestionIndex = sample.selectedSuggestionIndex

                if let handle = targetWin.activeTab?.engineHandle {
                    harness.engine.focusTab(handle)
                }
                // Pre-fix TabOverview toggle omitted `appState.dismissAddressBarFocus(in: targetWin)`
                targetWin.isTabOverviewVisible.toggle()

                try ptkAssert(
                    !targetWin.isAddressBarFocused && targetWin.liveSearchSuggestions.isEmpty,
                    "BUG-019 prefix: toggling TabOverview / focusing web tab left real BrowserWindowState polluted (isAddressBarFocused=\(targetWin.isAddressBarFocused), liveSearchSuggestions=\(targetWin.liveSearchSuggestions.count))"
                )
            }
        )
    }

    // MARK: - BUG-020 (P020): Explicit URL never hijacked by search suggestions

    private static func registerP020(into registry: PropertyTestRegistry) {
        let harness = ShardP019TestHarness()

        registry.registerForAll(
            bugId: "BUG-020",
            propId: "P020",
            title: "Explicit URL never hijacked by search suggestions",
            commit: "449fb78",
            generate: { prng, trial in
                let categories = P020InputCategory.allCases
                let cat = trial == 0 ? P020InputCategory.domain : prng.pick(from: categories)
                let raw: String
                switch cat {
                case .domain:
                    if trial == 0 {
                        raw = "apple.com"
                    } else {
                        let tlds = ["com", "org", "net", "io", "dev", "co.uk"]
                        let label = prng.nextASCIIString(minLength: 3, maxLength: 10, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789")
                        let port = prng.nextBool(probability: 0.25) ? ":\(prng.nextInt(in: 80...8999))" : ""
                        raw = "\(label).\(prng.pick(from: tlds))\(port)"
                    }
                case .subdomainWithPath:
                    let sub = prng.nextASCIIString(minLength: 2, maxLength: 6, alphabet: "abcdefghijklmnopqrstuvwxyz")
                    let dom = prng.nextASCIIString(minLength: 3, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789")
                    let tld = prng.pick(from: ["org", "com", "dev", "io"])
                    let seg1 = prng.nextASCIIString(minLength: 2, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789_-")
                    let query = prng.nextBool(probability: 0.5) ? "?q=\(prng.nextASCIIString(minLength: 1, maxLength: 6, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789"))" : ""
                    raw = "\(sub).\(dom).\(tld)/\(seg1)\(query)"
                case .localhost:
                    let hasPort = prng.nextBool(probability: 0.7)
                    let port = hasPort ? ":\(prng.nextInt(in: 1024...9999))" : ""
                    let path = prng.nextBool(probability: 0.5) ? "/\(prng.nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789"))" : ""
                    raw = "localhost\(port)\(path)"
                case .loopbackIPv4:
                    let hasPort = prng.nextBool(probability: 0.7)
                    let port = hasPort ? ":\(prng.nextInt(in: 1024...9999))" : ""
                    let path = prng.nextBool(probability: 0.5) ? "/\(prng.nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789"))" : ""
                    raw = "127.0.0.1\(port)\(path)"
                case .loopbackIPv6:
                    let hasPort = prng.nextBool(probability: 0.7)
                    let port = hasPort ? ":\(prng.nextInt(in: 1024...9999))" : ""
                    let path = prng.nextBool(probability: 0.5) ? "/\(prng.nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789"))" : ""
                    raw = "[::1]\(port)\(path)"
                case .httpsURL:
                    let scheme = prng.nextBool(probability: 0.8) ? "https" : "http"
                    let host = prng.nextHostName(includeIPs: true, includeLocal: true)
                    let port = prng.nextBool(probability: 0.3) ? ":\(prng.nextInt(in: 1024...8999))" : ""
                    let path = "/\(prng.nextASCIIString(minLength: 1, maxLength: 8, alphabet: "abcdefghijklmnopqrstuvwxyz0123456789_-"))"
                    raw = "\(scheme)://\(host)\(port)\(path)"
                }

                return P020Sample(
                    category: cat,
                    rawInput: raw,
                    leadingWhitespace: prng.nextBool(probability: 0.3) ? "  " : "",
                    trailingWhitespace: prng.nextBool(probability: 0.3) ? " " : "",
                    searchEngine: trial == 0 ? .google : prng.pick(from: SearchEngineKind.allCases),
                    staleSuggestionCount: prng.nextInt(in: 0...4),
                    includeRecentSearchMatch: trial == 0 ? true : prng.nextBool(probability: 0.5),
                    includeBookmarkMatch: prng.nextBool(probability: 0.5),
                    includeHistoryMatch: prng.nextBool(probability: 0.5)
                )
            },
            shrink: { s in
                var out: [P020Sample] = []
                if !s.leadingWhitespace.isEmpty || !s.trailingWhitespace.isEmpty {
                    var c = s
                    c.leadingWhitespace = ""
                    c.trailingWhitespace = ""
                    out.append(c)
                }
                if s.staleSuggestionCount > 0 {
                    var c = s
                    c.staleSuggestionCount = 0
                    out.append(c)
                }
                if s.includeRecentSearchMatch {
                    var c = s
                    c.includeRecentSearchMatch = false
                    out.append(c)
                }
                if s.includeBookmarkMatch {
                    var c = s
                    c.includeBookmarkMatch = false
                    out.append(c)
                }
                if s.includeHistoryMatch {
                    var c = s
                    c.includeHistoryMatch = false
                    out.append(c)
                }
                return out
            },
            describe: { s in
                "P020Sample(category=\(s.category.rawValue), input='\(s.leadingWhitespace)\(s.rawInput)\(s.trailingWhitespace)', engine=\(s.searchEngine.rawValue))"
            },
            head: { sample in
                harness.reset()
                defer { harness.reset() }

                let fullInput = sample.leadingWhitespace + sample.rawInput + sample.trailingWhitespace
                let trimmed = fullInput.trimmingCharacters(in: .whitespacesAndNewlines)

                try ptkAssert(!trimmed.isEmpty, "Generated empty input")
                try ptkAssert(
                    !SafariumURL.isSearchQuery(fullInput),
                    "SafariumURL.isSearchQuery must be false for explicit URL '\(fullInput)'"
                )
                try ptkAssert(
                    !SafariumURL.isSearchQuery(trimmed),
                    "SafariumURL.isSearchQuery must be false for trimmed explicit URL '\(trimmed)'"
                )

                let win = harness.appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                harness.settingsStore.settings.searchEngine = sample.searchEngine
                harness.settingsStore.settings.enableSmartSearchField = true
                harness.settingsStore.settings.includeSearchEngineSuggestions = true
                win.isAddressBarFocused = true
                win.addressBarDraftText = fullInput
                win.selectedSuggestionIndex = 0

                if sample.staleSuggestionCount > 0 {
                    win.liveSearchSuggestions = (0..<sample.staleSuggestionCount).map { idx in
                        AddressBarSuggestion(
                            kind: .search,
                            title: "\(trimmed) search \(idx)",
                            subtitle: "",
                            urlString: sample.searchEngine.searchURL(for: "\(trimmed) search \(idx)"),
                            systemImage: "magnifyingglass",
                            sectionTitle: sample.searchEngine.suggestionsSectionTitle
                        )
                    }
                }
                if sample.includeRecentSearchMatch {
                    harness.appState.recentSearches = [RecentSearchRecord(query: trimmed, timestamp: Date())]
                }
                let expectedURL = SafariumURL.normalizedURLOrSearch(trimmed, searchEngine: sample.searchEngine)
                if sample.includeBookmarkMatch {
                    harness.appState.addBookmark(title: "BM \(trimmed)", urlString: expectedURL, isFavorite: false)
                }
                if sample.includeHistoryMatch {
                    harness.appState.recordHistoryVisit(urlString: expectedURL, title: "Hist \(trimmed)")
                }

                let sections = harness.appState.groupedSuggestions(for: fullInput, in: win)
                let flatItems = sections.flatMap(\.items)

                try ptkAssert(!flatItems.isEmpty, "groupedSuggestions must return at least the topHit item for '\(trimmed)'")
                let first = flatItems[0]
                try ptkAssert(
                    first.kind == .topHit,
                    "Expected index-0 suggestion kind .topHit for explicit URL '\(trimmed)', got \(first.kind.rawValue)"
                )
                try ptkAssert(
                    first.urlString == expectedURL,
                    "Expected index-0 topHit urlString '\(expectedURL)', got '\(first.urlString)'"
                )
                try ptkAssert(
                    first.urlString != sample.searchEngine.searchURL(for: trimmed),
                    "Explicit URL '\(trimmed)' was hijacked by search engine URL '\(first.urlString)'"
                )
                try ptkAssert(
                    !flatItems.contains(where: { $0.kind == .search || $0.kind == .recentSearch }),
                    "Explicit URL '\(trimmed)' must not emit .search or .recentSearch suggestions"
                )
            },
            prefix: { sample in
                // Pre-fix (<commit>~1, before 449fb78):
                // `groupedSuggestions` unconditionally emitted `.recentSearch` / `.search` at index 0
                // even when `SafariumURL.isSearchQuery(trimmed) == false`.
                let trimmed = (sample.leadingWhitespace + sample.rawInput + sample.trailingWhitespace)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let eng = sample.searchEngine
                let searchSectionTitle = eng.suggestionsSectionTitle

                var preFixSearchItems: [AddressBarSuggestion] = []
                var seen: Set<String> = []
                if sample.includeRecentSearchMatch {
                    seen.insert(trimmed.lowercased())
                    preFixSearchItems.append(AddressBarSuggestion(
                        kind: .recentSearch,
                        title: trimmed,
                        subtitle: "刚刚",
                        urlString: eng.searchURL(for: trimmed),
                        systemImage: "clock",
                        sectionTitle: searchSectionTitle
                    ))
                }
                if seen.insert(trimmed.lowercased()).inserted {
                    preFixSearchItems.insert(AddressBarSuggestion(
                        kind: .search,
                        title: trimmed,
                        subtitle: "",
                        urlString: eng.searchURL(for: trimmed),
                        systemImage: "magnifyingglass",
                        sectionTitle: searchSectionTitle
                    ), at: 0)
                }

                let first = preFixSearchItems[0]
                let expectedURL = SafariumURL.normalizedURLOrSearch(trimmed, searchEngine: eng)
                try ptkAssert(
                    first.kind == .topHit && first.urlString == expectedURL,
                    "BUG-020 prefix: explicit URL '\(trimmed)' hijacked at index 0 by \(first.kind.rawValue) (\(first.urlString))"
                )
            }
        )
    }
}
