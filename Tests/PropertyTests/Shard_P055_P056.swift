import AppKit
import ApplicationServices
import Foundation
import SwiftUI

// MARK: - Isolated Settings Test Fixtures (File-Scoped)

@MainActor
private final class MockSettingsEngine_P055_P056: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { views.removeAll(); isInitialized = false }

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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) { completion?() }
}

@MainActor
private final class SettingsHostFixture_P055_P056 {
    private static var didFinishLaunchingApp = false

    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: MockSettingsEngine_P055_P056
    let appState: AppState
    let window: NSWindow
    let windowTitle: String
    private(set) var registeredWindows: [BrowserWindowState] = []

    init(windowCount: Int = 1) {
        let app = NSApplication.shared
        if app.activationPolicy() != .accessory {
            app.setActivationPolicy(.accessory)
        }
        if !Self.didFinishLaunchingApp {
            Self.didFinishLaunchingApp = true
            app.finishLaunching()
        }

        self.tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p055_p056_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        self.persistence = PersistenceManager(baseDirectory: tempDir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.engine = MockSettingsEngine_P055_P056()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

        for _ in 0..<max(0, windowCount) {
            let win = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
            registeredWindows.append(win)
        }

        self.windowTitle = "Safarium_PTK_P055_P056_\(UUID().uuidString)"
        self.window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: SafariMetrics.Settings.windowWidth, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        self.window.title = self.windowTitle
        self.window.isReleasedWhenClosed = false
        self.window.alphaValue = 0.0
    }

    func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSHostingView<V> {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        window.setContentSize(NSSize(width: width, height: height))
        window.contentView = hosting
        window.orderBack(nil)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    func pump(until predicate: () -> Bool, timeout: TimeInterval = 0.60) {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() && Date() < deadline {
            window.layoutIfNeeded()
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }

    func pumpTicks(_ count: Int = 3, stepSeconds: TimeInterval = 0.01) {
        for _ in 0..<count {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(stepSeconds))
        }
    }

    func cleanup() {
        window.orderOut(nil)
        window.contentView = nil
        window.close()
        for win in registeredWindows {
            appState.unregisterWindow(win)
        }
        registeredWindows.removeAll()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

// MARK: - Accessibility (AXUIElement) & Text Measurement Helpers

private func axStringAttr(_ element: AXUIElement, _ attr: String) -> String? {
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attr as CFString, &ref) == .success else { return nil }
    if let s = ref as? String, !s.isEmpty { return s }
    if let attrStr = ref as? NSAttributedString, !attrStr.string.isEmpty { return attrStr.string }
    return nil
}

private func axUIRole(_ element: AXUIElement) -> String? {
    axStringAttr(element, kAXRoleAttribute)
}

private func axUITexts(_ element: AXUIElement) -> [String] {
    var out: [String] = []
    for attr in [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute, kAXValueAttribute] {
        if let s = axStringAttr(element, attr) {
            out.append(s)
        }
    }
    return out
}

private func axUISize(_ element: AXUIElement) -> CGSize {
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &ref) == .success,
          let val = ref,
          CFGetTypeID(val) == AXValueGetTypeID() else {
        return .zero
    }
    var size = CGSize.zero
    if AXValueGetValue(val as! AXValue, .cgSize, &size) {
        return size
    }
    return .zero
}

private func axUIChildren(_ element: AXUIElement) -> [AXUIElement] {
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &ref) == .success,
          let list = ref as? [AXUIElement] else {
        return []
    }
    return list
}

private func axUIPerformPress(_ element: AXUIElement) -> Bool {
    AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
}

private func findAXUIWindow(titled title: String) -> AXUIElement? {
    let appAX = AXUIElementCreateApplication(getpid())
    var ref: CFTypeRef?
    guard AXUIElementCopyAttributeValue(appAX, kAXWindowsAttribute as CFString, &ref) == .success,
          let windows = ref as? [AXUIElement] else {
        return nil
    }
    if let exact = windows.first(where: { axStringAttr($0, kAXTitleAttribute) == title }) {
        return exact
    }
    return windows.first
}

private func collectAXUIElements(in root: AXUIElement, maxDepth: Int = 18) -> [AXUIElement] {
    var collected: [AXUIElement] = []
    func walk(_ node: AXUIElement, depth: Int) {
        guard depth <= maxDepth else { return }
        collected.append(node)
        for child in axUIChildren(node) {
            walk(child, depth: depth + 1)
        }
    }
    walk(root, depth: 0)
    return collected
}

private func axUIMatchesText(_ element: AXUIElement, title: String, helpSubstring: String?) -> Bool {
    let texts = axUITexts(element)
    if texts.contains(where: { $0 == title || $0.contains(title) }) {
        return true
    }
    if let helpSub = helpSubstring, texts.contains(where: { $0.contains(helpSub) }) {
        return true
    }
    return false
}

private func findAXUIButton(inWindowTitled windowTitle: String, title: String, helpSubstring: String? = nil) -> AXUIElement? {
    guard let winAX = findAXUIWindow(titled: windowTitle) else { return nil }
    var entries: [(node: AXUIElement, ancestors: [AXUIElement])] = []
    func walk(_ node: AXUIElement, ancestors: [AXUIElement], depth: Int) {
        guard depth <= 18 else { return }
        entries.append((node, ancestors))
        let next = ancestors + [node]
        for child in axUIChildren(node) {
            walk(child, ancestors: next, depth: depth + 1)
        }
    }
    walk(winAX, ancestors: [], depth: 0)

    let buttonRole = kAXButtonRole as String
    let staticTextRole = kAXStaticTextRole as String
    let groupRole = kAXGroupRole as String

    // 1. Direct AXButton match (own attributes or descendant text)
    for (element, _) in entries where axUIRole(element) == buttonRole {
        if axUIMatchesText(element, title: title, helpSubstring: helpSubstring) {
            return element
        }
        for desc in collectAXUIElements(in: element, maxDepth: 6) {
            if axUIMatchesText(desc, title: title, helpSubstring: helpSubstring) {
                return element
            }
        }
    }

    // 2. Child AXStaticText / AXGroup match -> resolve enclosing or sibling AXButton
    for (element, ancestors) in entries {
        let role = axUIRole(element)
        guard role == staticTextRole || role == groupRole || role == buttonRole else { continue }
        guard axUIMatchesText(element, title: title, helpSubstring: helpSubstring) else { continue }
        if role == buttonRole { return element }
        if let buttonAncestor = ancestors.reversed().first(where: { axUIRole($0) == buttonRole }) {
            return buttonAncestor
        }
        for ancestor in ancestors.reversed() where axUIRole(ancestor) == groupRole {
            if let siblingButton = axUIChildren(ancestor).first(where: { axUIRole($0) == buttonRole }) {
                return siblingButton
            }
        }
        if role == groupRole {
            return element
        }
    }
    return nil
}

private func expectedWrappedTextSize(
    _ text: String,
    width: CGFloat,
    fontSize: CGFloat = 11,
    lineSpacing: CGFloat = 0
) -> CGSize {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byWordWrapping
    if lineSpacing > 0 {
        paragraph.lineSpacing = lineSpacing
    }
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize),
        .paragraphStyle: paragraph
    ]
    let rect = (text as NSString).boundingRect(
        with: NSSize(width: width, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: attrs
    )
    return NSSize(width: ceil(rect.width), height: ceil(rect.height))
}

// MARK: - Pre-Fix (<commit>~1: 1963f64~1) Models

/// Faithful `<commit>~1` model of `TabsSettingsPane` tab layout cards where `.vertical`
/// hardcoded `isSelected: false` and only set `tabBarLayout = .compact` without setting `isSidebarVisible = true`.
private struct PreFixTabsLayoutCardsView_P055: View {
    @ObservedObject var settingsStore: SettingsStore

    var body: some View {
        HStack(spacing: 13) {
            Button("单独") {
                settingsStore.settings.tabBarLayout = .separate
            }
            Button("紧凑") {
                settingsStore.settings.tabBarLayout = .compact
            }
            Button("垂直") {
                settingsStore.settings.tabBarLayout = .compact
            }
            .help("侧边栏标签页视图（使用 ⇧⌘L 打开浮空侧栏）")
        }
        .padding(24)
    }
}

/// Faithful `<commit>~1` model of Settings footnotes lacking `.lineLimit(nil).fixedSize(horizontal: false, vertical: true)`
/// (single-line truncated under height compression or `ExtensionsSettingsPane` fixed `height: 36`).
private struct PreFixTruncatedFootnote_P056: View {
    let text: String
    let width: CGFloat
    let capHeight: CGFloat?

    var body: some View {
        if let capHeight {
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(SafariColors.secondaryText)
                .multilineTextAlignment(.leading)
                .lineSpacing(4)
                .frame(width: width, height: capHeight, alignment: .topLeading)
        } else {
            Text(text)
                .font(SafariTypography.settingsFootnote)
                .foregroundStyle(SafariColors.secondaryText)
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
    }
}

// MARK: - Property Test Cases & Generators

private enum TabCardAction_P055: String, CaseIterable {
    case separate = "单独"
    case compact = "紧凑"
    case vertical = "垂直"
}

private struct TabsLayoutCase_P055 {
    let initialLayout: TabBarLayoutStyle
    let initialSidebarVisible: Bool
    let windowCount: Int
    let sequence: [TabCardAction_P055]
}

private struct FootnoteWrappingCase_P056 {
    let paneWidth: CGFloat
    let columnWidth: CGFloat
    let footnoteText: String
    let extensionHeroText: String
}

// MARK: - Shard_P055_P056

@MainActor
public final class Shard_P055_P056: PropertyTestShard {
    private static let paneFootnotes: [(text: String, maxColWidth: CGFloat)] = [
        ("“安全”文件包括影片、图片、声音、文本文稿和归档。", 217),
        ("你的 IP 地址可用于确定你的位置等个人信息。为了保护此类信息，Safarium 浏览器可对已知跟踪器隐藏你的 IP 地址。", 329),
        ("每个用户场景可拥有独立的历史记录、标签页组和个人收藏。", 235),
        ("启用此选项后，Safarium 将自动拦截跨站追踪器并在下载完成后验证文件类型与来源。", 260)
    ]

    private static let extensionHeroSamples: [String] = [
        "通过可查找折扣、屏蔽广告等功能的已解压 Chrome 扩展提升 Safarium 浏览体验，并支持 Manifest V3 与开发调试。",
        "安装已解压的广告拦截、网页翻译、暗黑模式与密码辅助 Chrome 扩展程序以全面增强 Safarium 浏览器的日常使用体验。"
    ]

    public override class func register(into registry: PropertyTestRegistry) {
        registerP055(into: registry)
        registerP056(into: registry)
    }

    // MARK: - P055 (BUG-055, commit 1963f64)

    private static func registerP055(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-055",
            propId: "P055",
            title: "TabsLayoutCardsRow .vertical card sets isSidebarVisible = true",
            commit: "1963f64",
            trials: 16,
            generate: { prng, trial in
                let initialLayout: TabBarLayoutStyle = (trial % 2 == 0) ? .separate : .compact
                let initialSidebarVisible: Bool = ((trial / 2) % 2 == 0) ? false : true
                let windowCount = trial < 4 ? 1 : prng.nextInt(in: 1...3)
                var seq: [TabCardAction_P055] = [.vertical, .compact, .separate, .vertical]
                let extraCount = prng.nextInt(in: 1...4)
                for _ in 0..<extraCount {
                    seq.append(prng.pick(from: TabCardAction_P055.allCases))
                }
                return TabsLayoutCase_P055(
                    initialLayout: initialLayout,
                    initialSidebarVisible: initialSidebarVisible,
                    windowCount: windowCount,
                    sequence: seq
                )
            },
            describe: { c in
                "layout=\(c.initialLayout.rawValue), sidebar=\(c.initialSidebarVisible), wins=\(c.windowCount), seq=\(c.sequence.map(\.rawValue))"
            },
            head: { sample in
                let fixture = SettingsHostFixture_P055_P056(windowCount: sample.windowCount)
                defer { fixture.cleanup() }

                fixture.settingsStore.settings.tabBarLayout = sample.initialLayout
                for win in fixture.appState.windows {
                    win.isSidebarVisible = sample.initialSidebarVisible
                }
                try ptkAssert(fixture.appState.primaryWindow != nil, "Expected non-nil primaryWindow for TabsLayoutCardsRow")

                let pane = TabsSettingsPane(appState: fixture.appState, settingsStore: fixture.settingsStore)
                _ = fixture.mount(
                    pane,
                    width: SafariMetrics.Settings.windowWidth,
                    height: SafariMetrics.Settings.tabsHeight
                )

                var separateBtn: AXUIElement?
                var compactBtn: AXUIElement?
                var verticalBtn: AXUIElement?
                fixture.pump {
                    separateBtn = findAXUIButton(inWindowTitled: fixture.windowTitle, title: TabCardAction_P055.separate.rawValue)
                    compactBtn = findAXUIButton(inWindowTitled: fixture.windowTitle, title: TabCardAction_P055.compact.rawValue)
                    verticalBtn = findAXUIButton(inWindowTitled: fixture.windowTitle, title: TabCardAction_P055.vertical.rawValue, helpSubstring: "垂直")
                    return separateBtn != nil && compactBtn != nil && verticalBtn != nil
                }

                guard separateBtn != nil, compactBtn != nil, verticalBtn != nil else {
                    try ptkFail("TabsSettingsPane / TabsLayoutCardsRow missing layout card AXButtons (sep=\(separateBtn != nil), cmp=\(compactBtn != nil), vrt=\(verticalBtn != nil))")
                }

                for action in sample.sequence {
                    let wasVerticalMode = fixture.settingsStore.settings.tabBarLayout == .compact
                        && (fixture.appState.primaryWindow?.isSidebarVisible == true)
                    let prevSidebarStates = fixture.appState.windows.map(\.isSidebarVisible)

                    let helpSub: String? = (action == .vertical) ? "垂直" : nil
                    var resolvedBtn = findAXUIButton(inWindowTitled: fixture.windowTitle, title: action.rawValue, helpSubstring: helpSub)
                    if resolvedBtn == nil {
                        fixture.pump {
                            resolvedBtn = findAXUIButton(inWindowTitled: fixture.windowTitle, title: action.rawValue, helpSubstring: helpSub)
                            return resolvedBtn != nil
                        }
                    }
                    guard let targetBtn = resolvedBtn else {
                        try ptkFail("Missing AXButton for '\(action.rawValue)' card")
                    }
                    try ptkAssert(axUIPerformPress(targetBtn), "Failed to trigger AX press on '\(action.rawValue)' card")

                    switch action {
                    case .vertical:
                        fixture.pump {
                            fixture.settingsStore.settings.tabBarLayout == .compact
                                && fixture.appState.primaryWindow?.isSidebarVisible == true
                        }
                        try ptkAssert(
                            fixture.settingsStore.settings.tabBarLayout == .compact,
                            "Tapping .vertical did not set settings.tabBarLayout = .compact"
                        )
                        try ptkAssert(
                            fixture.appState.primaryWindow?.isSidebarVisible == true,
                            "Tapping .vertical did not set primaryWindow.isSidebarVisible = true"
                        )
                        try ptkAssert(
                            fixture.appState.windows.allSatisfy(\.isSidebarVisible),
                            "Tapping .vertical left at least one window with isSidebarVisible == false"
                        )

                    case .compact:
                        fixture.pump {
                            fixture.settingsStore.settings.tabBarLayout == .compact
                                && fixture.appState.primaryWindow?.isSidebarVisible == false
                        }
                        try ptkAssert(
                            fixture.settingsStore.settings.tabBarLayout == .compact,
                            "Tapping .compact did not set settings.tabBarLayout = .compact"
                        )
                        try ptkAssert(
                            fixture.appState.primaryWindow?.isSidebarVisible == false,
                            "Tapping .compact did not set primaryWindow.isSidebarVisible = false"
                        )
                        try ptkAssert(
                            fixture.appState.windows.allSatisfy { !$0.isSidebarVisible },
                            "Tapping .compact left at least one window with isSidebarVisible == true"
                        )

                    case .separate:
                        fixture.pump {
                            fixture.settingsStore.settings.tabBarLayout == .separate
                        }
                        try ptkAssert(
                            fixture.settingsStore.settings.tabBarLayout == .separate,
                            "Tapping .separate did not set settings.tabBarLayout = .separate"
                        )
                        if wasVerticalMode {
                            try ptkAssert(
                                fixture.appState.windows.allSatisfy { !$0.isSidebarVisible },
                                "Switching from .vertical to .separate did not collapse sidebar"
                            )
                        } else {
                            try ptkAssert(
                                fixture.appState.windows.map(\.isSidebarVisible) == prevSidebarStates,
                                "Switching to .separate when not in vertical mode unexpectedly mutated sidebar state"
                            )
                        }
                    }
                }
            },
            prefix: { sample in
                let fixture = SettingsHostFixture_P055_P056(windowCount: 1)
                defer { fixture.cleanup() }

                fixture.settingsStore.settings.tabBarLayout = sample.initialLayout
                fixture.appState.primaryWindow?.isSidebarVisible = false

                let preFixView = PreFixTabsLayoutCardsView_P055(settingsStore: fixture.settingsStore)
                _ = fixture.mount(preFixView, width: 420, height: 120)

                var verticalBtn: AXUIElement?
                fixture.pump {
                    verticalBtn = findAXUIButton(inWindowTitled: fixture.windowTitle, title: TabCardAction_P055.vertical.rawValue, helpSubstring: "侧边栏")
                    return verticalBtn != nil
                }

                guard let vrt = verticalBtn else {
                    try ptkFail("Pre-fix TabsLayoutCards view missing .vertical AXButton")
                }

                _ = axUIPerformPress(vrt)
                fixture.pumpTicks(4)

                try ptkAssert(
                    fixture.appState.primaryWindow?.isSidebarVisible == true,
                    "Pre-fix <commit>~1 .vertical card left primaryWindow.isSidebarVisible == false"
                )
            }
        )
    }

    // MARK: - P056 (BUG-056, commit 1963f64)

    private static func registerP056(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-056",
            propId: "P056",
            title: "Settings footnotes .fixedSize vertical wrapping without clipping",
            commit: "1963f64",
            trials: 16,
            generate: { prng, trial in
                let paneWidth: CGFloat = switch trial {
                case 0: 680
                case 1: 836
                default: CGFloat(prng.nextInt(in: 680...836))
                }
                let base = Self.paneFootnotes[trial % Self.paneFootnotes.count]
                let colWidth: CGFloat = trial < Self.paneFootnotes.count
                    ? base.maxColWidth
                    : CGFloat(prng.nextInt(in: 215...348))
                let extra = trial < Self.paneFootnotes.count
                    ? base.text
                    : base.text + "（附加说明：\(prng.nextASCIIString(minLength: 12, maxLength: 24))）"
                let heroText = Self.extensionHeroSamples[trial % Self.extensionHeroSamples.count]
                return FootnoteWrappingCase_P056(
                    paneWidth: paneWidth,
                    columnWidth: colWidth,
                    footnoteText: extra,
                    extensionHeroText: heroText
                )
            },
            describe: { c in
                "paneWidth=\(Int(c.paneWidth)), colWidth=\(Int(c.columnWidth)), textLen=\(c.footnoteText.count)"
            },
            head: { sample in
                let fixture = SettingsHostFixture_P055_P056(windowCount: 1)
                defer { fixture.cleanup() }

                // 1. Instantiate real Settings panes in NSHostingView at native pane widths (680-836pt)
                let panes: [(name: String, view: AnyView, height: CGFloat, expectedFootnotePrefix: String?)] = [
                    ("GeneralSettingsPane", AnyView(GeneralSettingsPane(appState: fixture.appState, settingsStore: fixture.settingsStore)), SafariMetrics.Settings.generalHeight - 88, "“安全”文件包括"),
                    ("PrivacySettingsPane", AnyView(PrivacySettingsPane(appState: fixture.appState, settingsStore: fixture.settingsStore)), SafariMetrics.Settings.privacyHeight - 88, "你的 IP 地址可用于"),
                    ("AdvancedSettingsPane", AnyView(AdvancedSettingsPane(appState: fixture.appState, settingsStore: fixture.settingsStore)), SafariMetrics.Settings.advancedHeight - 88, "按下 Option-Tab"),
                    ("ExtensionsSettingsPane", AnyView(ExtensionsSettingsPane(settingsStore: fixture.settingsStore)), SafariMetrics.Settings.extensionsHeight - 88, "通过可查找折扣"),
                    ("ProfilesSettingsPane", AnyView(ProfilesSettingsPane(appState: fixture.appState)), SettingsPaneKind.profiles.nativeWindowHeight - 88, "每个用户场景可拥有")
                ]

                let singleLine11 = NSHostingView(
                    rootView: SettingsFootnote("短").frame(width: sample.columnWidth, alignment: .leading)
                ).fittingSize.height
                try ptkAssert(singleLine11 > 8 && singleLine11 < 24, "Unexpected single-line footnote height: \(singleLine11)")

                for entry in panes {
                    let constrained = entry.view.frame(width: sample.paneWidth, alignment: .topLeading)
                    let hosting = fixture.mount(constrained, width: sample.paneWidth, height: entry.height)
                    fixture.pumpTicks(2)
                    hosting.layoutSubtreeIfNeeded()

                    let fit = hosting.fittingSize
                    try ptkAssert(
                        fit.width <= sample.paneWidth + 2.0 && fit.height > 0,
                        "\(entry.name) invalid fittingSize \(fit) at paneWidth=\(sample.paneWidth)"
                    )

                    if let prefix = entry.expectedFootnotePrefix,
                       let winAX = findAXUIWindow(titled: fixture.windowTitle) {
                        let staticTextRole = kAXStaticTextRole as String
                        let staticTexts = collectAXUIElements(in: winAX).filter { axUIRole($0) == staticTextRole }
                        if let target = staticTexts.first(where: { el in axUITexts(el).contains(where: { $0.hasPrefix(prefix) }) }) {
                            let size = axUISize(target)
                            if size.height > 0 && (entry.name == "GeneralSettingsPane" || entry.name == "PrivacySettingsPane" || entry.name == "ExtensionsSettingsPane") {
                                try ptkAssert(
                                    size.height > singleLine11 * 1.45,
                                    "\(entry.name) footnote AX height \(size.height) clipped to single line (single=\(singleLine11))"
                                )
                            }
                        }
                    }
                }

                // 2. Verify SettingsFootnote vertical expansion at columnWidth via NSHostingView.fittingSize
                let expectedRect = expectedWrappedTextSize(sample.footnoteText, width: sample.columnWidth, fontSize: 11)
                let footnoteHost = NSHostingView(
                    rootView: SettingsFootnote(sample.footnoteText).frame(width: sample.columnWidth, alignment: .leading)
                )
                let wrappedSize = footnoteHost.fittingSize
                try ptkAssert(
                    wrappedSize.width <= sample.columnWidth + 1.5,
                    "SettingsFootnote overflowed columnWidth \(sample.columnWidth): \(wrappedSize.width)"
                )
                try ptkAssert(
                    wrappedSize.height > singleLine11 * 1.45,
                    "SettingsFootnote did not wrap vertically (wrapped=\(wrappedSize.height), singleLine=\(singleLine11))"
                )
                try ptkAssert(
                    wrappedSize.height + 2.0 >= expectedRect.height,
                    "SettingsFootnote height \(wrappedSize.height) smaller than expected wrapped height \(expectedRect.height)"
                )

                // 3. Verify SettingsFootnote retains full wrapped height inside a tight vertical VStack (native pane pressure)
                let tightPaneHost = NSHostingView(
                    rootView: VStack(alignment: .leading, spacing: 6) {
                        SettingsFootnote(sample.footnoteText).frame(width: sample.columnWidth, alignment: .leading)
                        Spacer(minLength: 0)
                    }
                    .frame(width: sample.paneWidth, height: SafariMetrics.Settings.privacyHeight - 88, alignment: .topLeading)
                )
                let tightFit = tightPaneHost.fittingSize
                try ptkAssert(
                    tightFit.height >= wrappedSize.height - 1.0,
                    "Tight pane container compressed SettingsFootnote below wrapped height"
                )
            },
            prefix: { sample in
                let singleLine11 = NSHostingView(
                    rootView: SettingsFootnote("短").frame(width: sample.columnWidth, alignment: .leading)
                ).fittingSize.height
                let expectedFootnoteHeight = expectedWrappedTextSize(
                    sample.footnoteText,
                    width: sample.columnWidth,
                    fontSize: 11
                ).height

                // Model <commit>~1 single-line truncated footnote (no .lineLimit(nil).fixedSize(horizontal: false, vertical: true))
                let preFixSingleLineHost = NSHostingView(
                    rootView: PreFixTruncatedFootnote_P056(
                        text: sample.footnoteText,
                        width: sample.columnWidth,
                        capHeight: nil
                    )
                )
                let preFixFootnoteSize = preFixSingleLineHost.fittingSize

                // Also model <commit>~1 ExtensionsSettingsPane fixed height: 36 clipping a 3-line description
                let expectedHeroHeight = expectedWrappedTextSize(
                    sample.extensionHeroText,
                    width: 280,
                    fontSize: 13,
                    lineSpacing: 4
                ).height
                let preFixHeroHost = NSHostingView(
                    rootView: PreFixTruncatedFootnote_P056(
                        text: sample.extensionHeroText,
                        width: 280,
                        capHeight: 36
                    )
                )
                let preFixHeroSize = preFixHeroHost.fittingSize

                try ptkAssert(
                    preFixFootnoteSize.height + 2.0 >= expectedFootnoteHeight && preFixFootnoteSize.height > singleLine11 * 1.45,
                    "Pre-fix <commit>~1 footnote truncated to single line (actual=\(preFixFootnoteSize.height), expected>=\(expectedFootnoteHeight))"
                )
                try ptkAssert(
                    preFixHeroSize.height + 2.0 >= expectedHeroHeight,
                    "Pre-fix <commit>~1 extension description clipped at height=\(preFixHeroSize.height) (expected>=\(expectedHeroHeight))"
                )
            }
        )
    }
}
