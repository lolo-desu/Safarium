import AppKit
import Combine
import Foundation
import SwiftUI

// MARK: - Isolated Test Doubles (File-Scoped)

@MainActor
private final class MockEngine_P045_P046: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    private var views: [BrowserTabHandle: NSView] = [:]
    var findCalls: [(tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool)] = []
    var stopFindingCalls: [(tab: BrowserTabHandle, clearSelection: Bool)] = []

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

    func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) {
        findCalls.append((tab, text, forward, matchCase, findNext))
    }

    func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) {
        stopFindingCalls.append((tab, clearSelection))
    }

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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) { completion?() }
}

@MainActor
private func makeIsolatedEnv_P045_P046() -> (appState: AppState, engine: MockEngine_P045_P046, persistence: PersistenceManager, tempDir: URL) {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p045_p046_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let engine = MockEngine_P045_P046()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    return (appState, engine, persistence, tempDir)
}

@MainActor
private func pumpRunLoop_P045_P046(until condition: () -> Bool, timeout: TimeInterval = 0.5) -> Bool {
    if condition() { return true }
    let deadline = Date(timeIntervalSinceNow: timeout)
    while Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005))
        if condition() { return true }
    }
    return condition()
}

@MainActor
private func pumpTicks_P045_P046(_ count: Int = 3, step: TimeInterval = 0.008) {
    for _ in 0..<count {
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: step))
    }
}

@MainActor
private func findSubview_P045_P046<T: NSView>(in root: NSView, as type: T.Type) -> T? {
    if let match = root as? T { return match }
    for child in root.subviews {
        if let found = findSubview_P045_P046(in: child, as: type) { return found }
    }
    return nil
}

@MainActor
private func findSubviewByClassName_P045_P046(in root: NSView, containing token: String) -> NSView? {
    if NSStringFromClass(type(of: root)).contains(token) { return root }
    for child in root.subviews {
        if let found = findSubviewByClassName_P045_P046(in: child, containing: token) { return found }
    }
    return nil
}

@MainActor
private func makeTestWindow_P045_P046(width: CGFloat = 980, height: CGFloat = 240) -> NSWindow {
    _ = NSApplication.shared
    let win = NSWindow(
        contentRect: NSRect(x: -16000, y: -16000, width: width, height: height),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false
    return win
}

#if SAFARIUM_NATIVE_FRAMEWORK
@MainActor
private enum NativeEntryCapture_P045_P046 {
    static weak var targetWindow: NSWindow?
    static weak var attachedHostView: NSView?

    static let attachUIView: @convention(c) (SafariumBrowserId, UnsafeMutableRawPointer?) -> Void = { _, ptr in
        MainActor.assumeIsolated {
            guard let ptr else { return }
            let view = Unmanaged<NSView>.fromOpaque(ptr).takeUnretainedValue()
            attachedHostView = view
            if let cv = targetWindow?.contentView {
                view.frame = cv.bounds
                cv.addSubview(view)
            }
        }
    }

    static func reset() {
        targetWindow = nil
        attachedHostView = nil
    }
}

@MainActor
private func extractHostStates_P045_P046(from hostView: NSView) -> (appState: AppState?, windowState: BrowserWindowState?) {
    var appState: AppState?
    var windowState: BrowserWindowState?
    for child in Mirror(reflecting: hostView).children {
        if child.label == "appState", let a = child.value as? AppState {
            appState = a
        } else if child.label == "windowState", let w = child.value as? BrowserWindowState {
            windowState = w
        }
    }
    return (appState, windowState)
}

@MainActor
private func makeCmdFEvent_P045_P046(windowNumber: Int) throws -> NSEvent {
    guard let ev = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [.command],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: windowNumber,
        context: nil,
        characters: "f",
        charactersIgnoringModifiers: "f",
        isARepeat: false,
        keyCode: 3
    ) else {
        try ptkFail("Failed to construct synthetic Cmd+F NSEvent")
    }
    return ev
}
#endif

// MARK: - P046 SwiftUI Host Harness

@MainActor
private final class URLFieldModel_P046: ObservableObject {
    @Published var text: String
    @Published var isFocused: Bool
    @Published var activeTabId: UUID?
    var committed: [String] = []
    var cancelCount: Int = 0

    init(text: String, isFocused: Bool = true, activeTabId: UUID? = UUID()) {
        self.text = text
        self.isFocused = isFocused
        self.activeTabId = activeTabId
    }
}

private struct URLFieldHarness_P046: View {
    @ObservedObject var model: URLFieldModel_P046

    var body: some View {
        SafariURLTextField(
            text: $model.text,
            isFocused: $model.isFocused,
            activeTabId: model.activeTabId,
            placeholder: "搜索或输入网站名称",
            onCommit: { model.committed.append($0) },
            onCancel: { model.cancelCount += 1 },
            onMoveSelection: { _ in }
        )
        .frame(width: 420, height: 24)
    }
}

// MARK: - Pre-Fix (<commit>~1) Models

@MainActor
private func simulatePreFixCmdF_P045(windowState: BrowserWindowState) {
    // 1963f64~1: Cmd+F / menuFindInPage unconditionally opened Find Bar without checking Start Page or Overview
    windowState.isFindBarVisible = true
    windowState.findBarFocusRequestID = UUID()
}

@MainActor
private func simulatePreFixUpdateNSView_P046(field: NSTextField, text: String) {
    // 1963f64~1: updateNSView checked `nsView.stringValue != text` without checking `!(editor?.hasMarkedText() ?? false)`
    if field.stringValue != text {
        field.stringValue = text
    }
}

// MARK: - Shard_P045_P046

@MainActor
public final class Shard_P045_P046: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP045(into: registry)
        registerP046(into: registry)
    }

    private static func registerP045(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-045",
            propId: "P045",
            title: "Cmd+F blocked on Start Page/Overview & FocusAwareFindTextField responder claim",
            commit: "1963f64",
            trials: 16,
            head: { prng, trial in
                // 1. AppState.selectTab auto-hides Find Bar when switching to Start Page & performFind ignores Start Page
                let env = makeIsolatedEnv_P045_P046()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let pageURL = "https://\(prng.nextASCIIString(minLength: 4, maxLength: 10)).example.com/p/\(trial)"
                let winState = env.appState.registerWindow(isPrivate: true, initialURL: pageURL)
                defer { env.appState.unregisterWindow(winState) }

                guard let pageTab = winState.activeTab, !pageTab.isStartPage else {
                    try ptkFail("Expected initial webpage tab")
                }
                guard let startTab = env.appState.createTab(in: winState, urlString: SafariumURL.startPage, select: false),
                      startTab.isStartPage else {
                    try ptkFail("Expected Start Page tab")
                }

                winState.isFindBarVisible = true
                env.appState.selectTab(startTab.id, in: winState)
                try ptkAssert(!winState.isFindBarVisible, "selectTab onto Start Page must auto-hide Find Bar")

                env.engine.findCalls.removeAll()
                let blockedQuery = "needle-\(prng.nextASCIIString(minLength: 3, maxLength: 8))"
                env.appState.performFind(query: blockedQuery, forward: true, findNext: false, in: winState)
                try ptkAssert(env.engine.findCalls.isEmpty, "performFind on Start Page must not invoke engine.find")
                try ptkAssert(winState.findQuery.isEmpty, "performFind on Start Page must not mutate findQuery")

                // 2. SafariumUIEntryPoint Cmd+F local event monitor gating across (isStartPage, isTabOverviewVisible)
                #if SAFARIUM_NATIVE_FRAMEWORK
                if trial < 4 {
                    let hostWin = makeTestWindow_P045_P046(width: 960, height: 600)
                    NativeEntryCapture_P045_P046.reset()
                    NativeEntryCapture_P045_P046.targetWindow = hostWin

                    var hostAPI = SafariumHostAPI()
                    hostAPI.abi_version = SAFARIUM_ABI_VERSION
                    hostAPI.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
                    hostAPI.attach_ui_view = NativeEntryCapture_P045_P046.attachUIView
                    var uiAPI = SafariumUIAPI()

                    let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
                    try ptkAssert(ok, "SafariumUIEntryPoint returned false")
                    defer {
                        uiAPI.on_browser_closing?(uiAPI.user_data, 1)
                        uiAPI.on_shutdown?(uiAPI.user_data)
                        NativeEntryCapture_P045_P046.reset()
                        hostWin.contentView = nil
                        hostWin.orderOut(nil)
                        hostWin.close()
                    }

                    uiAPI.on_browser_created?(uiAPI.user_data, 1, Unmanaged.passUnretained(hostWin).toOpaque(), false)
                    guard let hostView = NativeEntryCapture_P045_P046.attachedHostView else {
                        try ptkFail("SafariumUIEntryPoint did not attach hosting view")
                    }
                    let extracted = extractHostStates_P045_P046(from: hostView)
                    guard let entryWinState = extracted.windowState else {
                        try ptkFail("Unable to extract BrowserWindowState from SafariumOverlayHostingView")
                    }

                    // 2a. Start Page tab -> Cmd+F must NOT open Find Bar
                    "safarium://start".withCString { cURL in
                        uiAPI.on_tab_inserted?(uiAPI.user_data, 1, 101, 0, true, false, cURL)
                    }
                    try ptkAssert(entryWinState.activeTab?.isStartPage == true, "Expected active tab to be Start Page")
                    entryWinState.isFindBarVisible = false
                    NSApp.sendEvent(try makeCmdFEvent_P045_P046(windowNumber: hostWin.windowNumber))
                    try ptkAssert(!entryWinState.isFindBarVisible, "Cmd+F must stay blocked on Start Page")

                    // 2b. Webpage tab with Tab Overview visible -> Cmd+F must NOT open Find Bar
                    pageURL.withCString { cURL in
                        uiAPI.on_tab_inserted?(uiAPI.user_data, 1, 102, 1, true, false, cURL)
                    }
                    try ptkAssert(entryWinState.activeTab?.isStartPage == false, "Expected active tab to be webpage")
                    entryWinState.isTabOverviewVisible = true
                    entryWinState.isFindBarVisible = false
                    NSApp.sendEvent(try makeCmdFEvent_P045_P046(windowNumber: hostWin.windowNumber))
                    try ptkAssert(!entryWinState.isFindBarVisible, "Cmd+F must stay blocked while Tab Overview is visible")

                    // 2c. Webpage tab with Tab Overview hidden -> Cmd+F opens Find Bar & rotates findBarFocusRequestID
                    entryWinState.isTabOverviewVisible = false
                    let oldReqID = entryWinState.findBarFocusRequestID
                    NSApp.sendEvent(try makeCmdFEvent_P045_P046(windowNumber: hostWin.windowNumber))
                    try ptkAssert(entryWinState.isFindBarVisible, "Cmd+F on webpage without Tab Overview must open Find Bar")
                    try ptkAssert(entryWinState.findBarFocusRequestID != oldReqID, "Cmd+F must rotate findBarFocusRequestID")
                }
                #endif

                // 3. SafariRootWindowView gating + SafariFindBarView + FocusAwareFindTextField first-responder claim
                let uiWin = makeTestWindow_P045_P046(width: 960, height: 220)
                defer {
                    uiWin.contentView = nil
                    uiWin.orderOut(nil)
                    uiWin.close()
                }

                env.appState.selectTab(pageTab.id, in: winState)
                winState.isTabOverviewVisible = true
                winState.isFindBarVisible = true

                // When isTabOverviewVisible == true, SafariRootWindowView must not mount SafariFindBarView / FocusAwareFindTextField
                let rootHost = NSHostingView(rootView: SafariRootWindowView(appState: env.appState, windowState: winState))
                rootHost.frame = NSRect(x: 0, y: 0, width: 960, height: 220)
                uiWin.contentView = rootHost
                rootHost.layoutSubtreeIfNeeded()
                pumpTicks_P045_P046(2)
                try ptkAssert(
                    findSubviewByClassName_P045_P046(in: rootHost, containing: "FocusAwareFindTextField") == nil,
                    "Find Bar field must not be mounted while isTabOverviewVisible == true"
                )

                // Mount SafariFindBarView directly on webpage state (with address bar previously focused)
                winState.isTabOverviewVisible = false
                winState.isAddressBarFocused = true
                winState.findQuery = prng.nextBool() ? "" : "query\(trial)"
                winState.findBarFocusRequestID = UUID()

                let findHost = NSHostingView(rootView: SafariFindBarView(appState: env.appState, windowState: winState))
                findHost.frame = NSRect(x: 0, y: 0, width: 960, height: SafariMetrics.Overlays.findBarHeight)
                uiWin.contentView = findHost
                findHost.layoutSubtreeIfNeeded()

                let foundField = pumpRunLoop_P045_P046(until: {
                    findHost.layoutSubtreeIfNeeded()
                    return findSubviewByClassName_P045_P046(in: findHost, containing: "FocusAwareFindTextField") != nil
                }, timeout: 0.6)
                try ptkAssert(foundField, "SafariFindBarView must mount FocusAwareFindTextField")

                guard let findField = findSubviewByClassName_P045_P046(in: findHost, containing: "FocusAwareFindTextField") as? NSTextField else {
                    try ptkFail("Mounted FocusAwareFindTextField is not an NSTextField")
                }

                let claimed = pumpRunLoop_P045_P046(until: {
                    !winState.isAddressBarFocused && uiWin.firstResponder === findField.currentEditor()
                }, timeout: 0.6)
                try ptkAssert(claimed, "FocusAwareFindTextField must claim first responder when mounted in NSWindow")
                try ptkAssert(!winState.isAddressBarFocused, "SafariFindBarView must dismiss address bar focus")

                // Re-trigger Cmd+F focus request while find bar is open and address bar stole focus
                uiWin.makeFirstResponder(nil)
                winState.isAddressBarFocused = true
                winState.findBarFocusRequestID = UUID()
                let reclaimed = pumpRunLoop_P045_P046(until: {
                    !winState.isAddressBarFocused && uiWin.firstResponder === findField.currentEditor()
                }, timeout: 0.6)
                try ptkAssert(reclaimed, "Rotating findBarFocusRequestID must reclaim first responder on FocusAwareFindTextField")
                if !winState.findQuery.isEmpty, let ed = findField.currentEditor() as? NSTextView {
                    let expectedLen = (winState.findQuery as NSString).length
                    try ptkAssert(
                        ed.selectedRange() == NSRange(location: 0, length: expectedLen),
                        "Expected FocusAwareFindTextField to select all (\(expectedLen) chars), got \(ed.selectedRange())"
                    )
                }
            },
            prefix: { prng, trial in
                let env = makeIsolatedEnv_P045_P046()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let testStartPage = (trial % 2 == 0) || prng.nextBool()
                let initialURL = testStartPage ? SafariumURL.startPage : "https://example.org/\(trial)"
                let winState = env.appState.registerWindow(isPrivate: true, initialURL: initialURL)
                defer { env.appState.unregisterWindow(winState) }

                winState.isTabOverviewVisible = !testStartPage || prng.nextBool()
                winState.isFindBarVisible = false

                simulatePreFixCmdF_P045(windowState: winState)

                let blockedInvariant = !((winState.activeTab?.isStartPage == true || winState.isTabOverviewVisible) && winState.isFindBarVisible)
                try ptkAssert(
                    blockedInvariant,
                    "Pre-fix 1963f64~1 opened Find Bar while isStartPage=\(winState.activeTab?.isStartPage == true), isTabOverviewVisible=\(winState.isTabOverviewVisible)"
                )
            }
        )
    }

    private static func registerP046(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-046",
            propId: "P046",
            title: "IME hasMarkedText() protection & 1->2 tab focus reclaim via .safariumReclaimAddressBarFocus",
            commit: "1963f64",
            trials: 16,
            head: { prng, trial in
                // Part A: SafariURLTextField / FocusAwareURLTextField IME hasMarkedText() protection + insertNewline commit
                let imeWin = makeTestWindow_P045_P046(width: 680, height: 140)
                defer {
                    imeWin.contentView = nil
                    imeWin.orderOut(nil)
                    imeWin.close()
                }

                let initialText = prng.nextBool() ? "" : "https://init-\(trial).example.com"
                let model = URLFieldModel_P046(text: initialText, isFocused: true)
                let imeHost = NSHostingView(rootView: URLFieldHarness_P046(model: model))
                imeHost.frame = NSRect(x: 0, y: 0, width: 460, height: 32)
                imeWin.contentView = imeHost
                imeHost.layoutSubtreeIfNeeded()

                let urlFieldReady = pumpRunLoop_P045_P046(until: {
                    imeHost.layoutSubtreeIfNeeded()
                    guard let f = findSubview_P045_P046(in: imeHost, as: FocusAwareURLTextField.self) else { return false }
                    return imeWin.firstResponder === f.currentEditor()
                }, timeout: 0.6)
                try ptkAssert(urlFieldReady, "FocusAwareURLTextField failed to mount and become first responder")

                guard let urlField = findSubview_P045_P046(in: imeHost, as: FocusAwareURLTextField.self),
                      let editor = urlField.currentEditor() as? NSTextView,
                      let coord = urlField.delegate as? SafariURLTextField.Coordinator else {
                    try ptkFail("Missing FocusAwareURLTextField, field editor, or SafariURLTextField.Coordinator")
                }

                let markedPool = ["pingguo", "zhongwen", "nihao", "sousuo", "nihon", "kanji"]
                let markedText = prng.pick(from: markedPool) + "\(trial % 10)"
                let prefixText = prng.nextBool() ? "" : "中文"

                editor.string = prefixText
                let prefixLen = (prefixText as NSString).length
                editor.setSelectedRange(NSRange(location: prefixLen, length: 0))
                let markedLen = (markedText as NSString).length
                editor.setMarkedText(
                    markedText,
                    selectedRange: NSRange(location: markedLen, length: 0),
                    replacementRange: NSRange(location: NSNotFound, length: 0)
                )
                try ptkAssert(editor.hasMarkedText(), "Expected NSTextView field editor to enter marked IME composition")

                let composedEditorString = editor.string
                let composedFieldString = urlField.stringValue

                // Mutate bound text while IME composition is active -> updateNSView must NOT overwrite or cancel markedText
                let staleOverwrite = "https://stale-overwrite-\(prng.nextASCIIString(minLength: 3, maxLength: 8)).example"
                model.text = staleOverwrite
                pumpTicks_P045_P046(4)
                imeHost.layoutSubtreeIfNeeded()

                try ptkAssert(editor.hasMarkedText(), "updateNSView cancelled active IME composition (hasMarkedText became false)")
                try ptkAssert(
                    editor.string == composedEditorString,
                    "updateNSView overwrote IME marked editor string '\(composedEditorString)' with '\(editor.string)'"
                )
                try ptkAssert(
                    urlField.stringValue == composedFieldString,
                    "updateNSView overwrote stringValue '\(composedFieldString)' with '\(urlField.stringValue)' during IME composition"
                )

                // insertNewline: while IME / live editor text differs from stale parent.text must commit live IME string cleanly
                let handled = coord.control(
                    urlField,
                    textView: editor,
                    doCommandBy: #selector(NSResponder.insertNewline(_:))
                )
                try ptkAssert(handled, "Coordinator insertNewline: must return true")
                try ptkAssert(model.committed.count == 1, "Expected 1 commit on insertNewline:, got \(model.committed.count)")
                try ptkAssert(
                    model.committed[0] == composedEditorString && model.text == composedEditorString,
                    "insertNewline: committed '\(model.committed[0])' instead of live IME string '\(composedEditorString)'"
                )

                // Once IME unmarks text, updateNSView resumes syncing non-IME text updates
                editor.unmarkText()
                try ptkAssert(!editor.hasMarkedText(), "Expected unmarkText() to clear hasMarkedText()")
                let postCommitSynced = "https://after-ime-\(trial).example.com"
                model.text = postCommitSynced
                let syncedAfterUnmark = pumpRunLoop_P045_P046(until: {
                    imeHost.layoutSubtreeIfNeeded()
                    return urlField.stringValue == postCommitSynced || editor.string == postCommitSynced
                }, timeout: 0.4)
                try ptkAssert(syncedAfterUnmark, "updateNSView failed to sync after IME composition ended")

                // Part B: 1 -> 2 tab transition in SafariToolbarView + .safariumReclaimAddressBarFocus preservation
                let env = makeIsolatedEnv_P045_P046()
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }
                env.appState.settingsStore.settings.tabBarLayout = (trial % 4 == 3) ? .separate : .compact

                let tbWin = makeTestWindow_P045_P046(width: 1040, height: SafariMetrics.Toolbar.height + 40)
                defer {
                    tbWin.contentView = nil
                    tbWin.orderOut(nil)
                    tbWin.close()
                }

                let winState = env.appState.registerWindow(isPrivate: true, initialURL: SafariumURL.startPage)
                defer { env.appState.unregisterWindow(winState) }
                winState.isAddressBarFocused = true

                let tbHost = NSHostingView(rootView: SafariToolbarView(appState: env.appState, windowState: winState))
                tbHost.frame = NSRect(x: 0, y: 0, width: 1040, height: SafariMetrics.Toolbar.height)
                tbWin.contentView = tbHost
                tbHost.layoutSubtreeIfNeeded()

                let firstMounted = pumpRunLoop_P045_P046(until: {
                    tbHost.layoutSubtreeIfNeeded()
                    guard let f = findSubview_P045_P046(in: tbHost, as: FocusAwareURLTextField.self) else { return false }
                    return tbWin.firstResponder === f.currentEditor()
                }, timeout: 0.6)
                try ptkAssert(firstMounted, "Initial 1-tab toolbar failed to focus FocusAwareURLTextField")

                guard let fieldBefore = findSubview_P045_P046(in: tbHost, as: FocusAwareURLTextField.self) else {
                    try ptkFail("Missing initial FocusAwareURLTextField")
                }
                let fieldBeforeID = ObjectIdentifier(fieldBefore)

                // Perform 1 -> 2 tab transition (compact mode swaps centeredNativeLayout -> flowModularLayout)
                _ = env.appState.createTab(in: winState, urlString: SafariumURL.startPage, select: true)
                winState.isAddressBarFocused = true
                NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: tbWin)

                let preservedAfter2Tabs = pumpRunLoop_P045_P046(until: {
                    tbHost.layoutSubtreeIfNeeded()
                    guard let f = findSubview_P045_P046(in: tbHost, as: FocusAwareURLTextField.self) else { return false }
                    return tbWin.firstResponder === f.currentEditor()
                }, timeout: 0.7)
                try ptkAssert(winState.tabs.count == 2, "Expected 1 -> 2 tab transition")
                try ptkAssert(preservedAfter2Tabs, "FocusAwareURLTextField lost first responder across 1 -> 2 tab transition")

                guard let fieldAfter = findSubview_P045_P046(in: tbHost, as: FocusAwareURLTextField.self) else {
                    try ptkFail("Missing FocusAwareURLTextField after 1 -> 2 tab transition")
                }
                if env.appState.settingsStore.settings.tabBarLayout == .compact {
                    try ptkAssert(
                        ObjectIdentifier(fieldAfter) != fieldBeforeID,
                        "Expected compact layout 1 -> 2 swap to mount a new FocusAwareURLTextField"
                    )
                }

                // Wait past the 50ms settle tick and verify explicit .safariumReclaimAddressBarFocus reclaim after focus loss
                pumpTicks_P045_P046(8, step: 0.01)
                tbWin.makeFirstResponder(nil)
                try ptkAssert(tbWin.firstResponder !== fieldAfter.currentEditor(), "Expected first responder cleared before reclaim test")
                NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: tbWin)
                let reclaimed = pumpRunLoop_P045_P046(until: { tbWin.firstResponder === fieldAfter.currentEditor() }, timeout: 0.5)
                try ptkAssert(reclaimed, ".safariumReclaimAddressBarFocus failed to reclaim first responder on FocusAwareURLTextField")
            },
            prefix: { prng, trial in
                let win = makeTestWindow_P045_P046(width: 640, height: 140)
                defer {
                    win.contentView = nil
                    win.orderOut(nil)
                    win.close()
                }

                let field = NSTextField(frame: NSRect(x: 16, y: 40, width: 420, height: 24))
                field.isEditable = true
                field.isSelectable = true
                field.stringValue = ""
                win.contentView?.addSubview(field)
                defer { field.removeFromSuperview() }

                win.makeFirstResponder(field)
                guard let editor = field.currentEditor() as? NSTextView else {
                    try ptkFail("Failed to activate NSTextView field editor in prefix check")
                }

                let marked = prng.pick(from: ["nihao", "pingguo", "zhongwen"]) + "\(trial % 10)"
                editor.setMarkedText(
                    marked,
                    selectedRange: NSRange(location: (marked as NSString).length, length: 0),
                    replacementRange: NSRange(location: NSNotFound, length: 0)
                )
                try ptkAssert(editor.hasMarkedText(), "Expected marked text before pre-fix updateNSView")

                let staleText = "https://clobbered-\(trial).example.com"
                simulatePreFixUpdateNSView_P046(field: field, text: staleText)

                try ptkAssert(
                    editor.hasMarkedText() && editor.string == marked,
                    "Pre-fix 1963f64~1 updateNSView clobbered active IME composition '\(marked)' with '\(field.stringValue)'"
                )
            }
        )
    }
}
