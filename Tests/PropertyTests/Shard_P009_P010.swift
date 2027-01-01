import AppKit
import Foundation
import SwiftUI

// MARK: - Lightweight Mock Engine & Shared Test Harness

@MainActor
private final class ShardP009P010MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    private let sharedView = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), sharedView)
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { sharedView }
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
private enum ShardP009P010Fixture {
    private static var cachedAppState: AppState?
    private static var cachedWindowState: BrowserWindowState?

    static func makeContext() -> (AppState, BrowserWindowState) {
        _ = NSApplication.shared
        if let appState = cachedAppState, let windowState = cachedWindowState {
            return (appState, windowState)
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p009_p010_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        let persistence = PersistenceManager(baseDirectory: tempDir)
        let engine = ShardP009P010MockEngine()
        let settingsStore = SettingsStore(persistence: persistence)
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
        cachedAppState = appState
        cachedWindowState = windowState
        return (appState, windowState)
    }
}

// MARK: - Pre-Fix (<commit>~1 at 32272a0~1) Reproduction Views for P009

private struct PreFixUnboundedJSDialogSheetView: View {
    let request: BrowserJSDialogRequest
    @State private var promptInput: String

    init(request: BrowserJSDialogRequest) {
        self.request = request
        self._promptInput = State(initialValue: request.defaultPromptText)
    }

    private var headerTitle: String {
        let host = SafariumURL.displayDomain(for: request.originURL)
        let prefix = host.isEmpty ? "网页" : "“\(host)”"
        switch request.kind {
        case .alert: return "\(prefix) 显示"
        case .confirm: return "\(prefix) 确认"
        case .prompt: return "\(prefix) 提示输入"
        case .beforeUnload: return "离开 \(prefix)？"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "safari.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 6) {
                    Text(headerTitle)
                        .font(.system(size: 14, weight: .semibold))
                    // Pre-fix 32272a0~1: unbounded Text without ScrollView or maxHeight
                    Text(request.messageText)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if request.kind == .prompt {
                TextField("请输入内容", text: $promptInput)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                if request.kind != .alert {
                    Button("取消") {}
                }
                Button(request.kind == .beforeUnload ? "离开页面" : "好") {}
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}

private struct PreFixUnboundedExtensionsPopoverView: View {
    let extensions: [BrowserExtensionInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Chrome 扩展")
                    .font(SafariTypography.popoverTitle)
                Spacer()
                Button("管理扩展…") {}
                    .buttonStyle(.link)
                    .font(.system(size: 12))
            }

            Divider().opacity(0.5)

            // Pre-fix 32272a0~1: unbounded ForEach without ScrollView or maxHeight
            ForEach(extensions) { ext in
                HStack(spacing: 10) {
                    Image(systemName: SafariSymbols.extensions)
                        .font(.system(size: 15))
                        .foregroundStyle(ext.isEnabled ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ext.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                        Text("v\(ext.version)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: .constant(ext.isEnabled))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .frame(width: 280)
    }
}

// MARK: - Pre-Fix (<commit>~1 at 32272a0~1) Compact Strip Model for P010

private struct PreFixCompactLayoutResult {
    let activeAddressWidth: CGFloat
    let needsScroll: Bool
    let minRequiredWidth: CGFloat
}

private func preFixCompactLayout(
    availableSpan: CGFloat,
    tabCount: Int,
    pinnedCount: Int,
    activeIsPinned: Bool
) -> PreFixCompactLayoutResult {
    guard tabCount > 1 else {
        return PreFixCompactLayoutResult(
            activeAddressWidth: SafariMetrics.Toolbar.addressBarIdealWidth,
            needsScroll: false,
            minRequiredWidth: SafariMetrics.Toolbar.addressBarIdealWidth
        )
    }
    let clampedPinned = max(0, min(pinnedCount, tabCount))
    let unpinned = tabCount - clampedPinned
    let effActivePinned = activeIsPinned && clampedPinned > 0

    // Pre-fix 32272a0~1: `if isActive && !tab.isPinned` omitted SafariAddressBarView when active tab was pinned.
    let activeAddressW: CGFloat = effActivePinned ? 0 : 220
    let inactiveUnpinned = max(0, unpinned - (effActivePinned ? 0 : 1))
    let gaps = CGFloat(max(0, tabCount - 1)) * SafariMetrics.TabBar.tabGap
    let minRequired = 4
        + CGFloat(clampedPinned) * SafariMetrics.TabBar.pinnedTabWidth
        + activeAddressW
        + CGFloat(inactiveUnpinned) * SafariMetrics.TabBar.tabMinWidth
        + gaps

    // Pre-fix 32272a0~1: plain HStack with no overflow ScrollView fallback.
    return PreFixCompactLayoutResult(
        activeAddressWidth: activeAddressW,
        needsScroll: false,
        minRequiredWidth: minRequired
    )
}

// MARK: - Shard_P009_P010

@MainActor
final class Shard_P009_P010: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        registerP009(into: registry)
        registerP010(into: registry)
    }

    // MARK: P009 (BUG-009)

    private static func makeLongDialogMessage(_ prng: inout SplitMix64, trial: Int) -> String {
        let len = trial == 0 ? 5_000 : prng.nextInt(in: 5_000...12_000)
        let includeNewlines = (trial % 2 == 0) || prng.nextBool(probability: 0.5)
        let chunk = includeNewlines
            ? "Alert payload line with unicode 测试内容 and wrapping text.\n"
            : "Alert payload segment with continuous text for wrapping check 0123456789 "
        var msg = String()
        msg.reserveCapacity(len + chunk.count)
        while msg.count < len {
            msg.append(chunk)
        }
        return String(msg.prefix(len))
    }

    private static func makeExtensions(count: Int, prng: inout SplitMix64) -> ([BrowserExtensionInfo], [NativeChromeExtensionAction]) {
        var legacy: [BrowserExtensionInfo] = []
        var native: [NativeChromeExtensionAction] = []
        legacy.reserveCapacity(count)
        native.reserveCapacity(count)
        for i in 0..<count {
            let enabled = prng.nextBool(probability: 0.7)
            let id = "ext.\(i).\(prng.nextASCIIString(minLength: 4, maxLength: 8))"
            let name = "Extension \(i) \(prng.nextASCIIString(minLength: 4, maxLength: 10))"
            let version = "\(prng.nextInt(in: 1...5)).\(prng.nextInt(in: 0...9))"
            legacy.append(BrowserExtensionInfo(
                id: id,
                name: name,
                version: version,
                description: "Test extension \(i)",
                directoryPath: "/tmp/ext_\(i)",
                isEnabled: enabled,
                isLoaded: enabled
            ))
            native.append(NativeChromeExtensionAction(
                id: id,
                name: name,
                version: version,
                description: "Test extension \(i)",
                badgeText: i % 3 == 0 ? "\(i)" : "",
                tooltip: name,
                iconPNGData: nil,
                isEnabled: enabled,
                hasPopup: true,
                isPinned: i < 4
            ))
        }
        return (legacy, native)
    }

    private static func registerP009(into registry: PropertyTestRegistry) {
        let kinds: [BrowserJSDialogKind] = [.alert, .confirm, .prompt, .beforeUnload]

        registry.register(
            bugId: "BUG-009",
            propId: "P009",
            title: "JSDialogSheetView / ExtensionsPopoverView bounded scroll height",
            commit: "32272a0",
            head: { prng, trial in
                let (appState, windowState) = ShardP009P010Fixture.makeContext()
                let kind = kinds[trial % kinds.count]
                let message = makeLongDialogMessage(&prng, trial: trial)
                let request = BrowserJSDialogRequest(
                    tabHandle: BrowserTabHandle(),
                    originURL: "https://example.com/attack",
                    kind: kind,
                    messageText: message,
                    defaultPromptText: "default",
                    completion: { _, _ in }
                )

                let dialogHost = NSHostingView(rootView: JSDialogSheetView(request: request, onDismiss: {}))
                let dialogSize = dialogHost.fittingSize
                try ptkAssert(
                    dialogSize.height > 80 && dialogSize.height <= 450,
                    "JSDialogSheetView height \(dialogSize.height) exceeded bounded sheet limit 450pt (msgLen=\(message.count), kind=\(kind.rawValue))"
                )

                let extCount = trial == 0 ? 40 : prng.nextInt(in: 40...80)
                let (legacyExts, nativeExts) = makeExtensions(count: extCount, prng: &prng)

                if trial % 2 == 0 {
                    windowState.nativeExtensions = nativeExts
                    appState.settingsStore.settings.extensions = []
                } else {
                    windowState.nativeExtensions = []
                    appState.settingsStore.settings.extensions = legacyExts
                }

                let extHost = NSHostingView(rootView: ExtensionsPopoverView(appState: appState, windowState: windowState))
                let extSize = extHost.fittingSize
                try ptkAssert(
                    extSize.height > 80 && extSize.height <= 480,
                    "ExtensionsPopoverView height \(extSize.height) exceeded bounded popover limit 480pt (count=\(extCount), native=\(trial % 2 == 0))"
                )
            },
            prefix: { prng, trial in
                let kind = kinds[trial % kinds.count]
                let message = makeLongDialogMessage(&prng, trial: trial)
                let request = BrowserJSDialogRequest(
                    tabHandle: BrowserTabHandle(),
                    originURL: "https://example.com/attack",
                    kind: kind,
                    messageText: message,
                    defaultPromptText: "default",
                    completion: { _, _ in }
                )

                let dialogHost = NSHostingView(rootView: PreFixUnboundedJSDialogSheetView(request: request))
                let dialogHeight = dialogHost.fittingSize.height
                try ptkAssert(
                    dialogHeight <= 450,
                    "Pre-fix JSDialogSheetView unbounded height \(dialogHeight)pt (> 450pt) pushes buttons off-screen"
                )

                let extCount = trial == 0 ? 40 : prng.nextInt(in: 40...80)
                let (legacyExts, _) = makeExtensions(count: extCount, prng: &prng)
                let extHost = NSHostingView(rootView: PreFixUnboundedExtensionsPopoverView(extensions: legacyExts))
                let extHeight = extHost.fittingSize.height
                try ptkAssert(
                    extHeight <= 480,
                    "Pre-fix ExtensionsPopoverView unbounded height \(extHeight)pt (> 480pt) overflows popover"
                )
            }
        )
    }

    // MARK: P010 (BUG-010)

    private static func makeGeneratedTabs(
        tabCount: Int,
        pinnedCount: Int,
        activeIsPinned: Bool,
        prng: inout SplitMix64
    ) -> (tabs: [TabItem], activeId: UUID) {
        var tabs: [TabItem] = []
        tabs.reserveCapacity(tabCount)
        for i in 0..<tabCount {
            let isPinned = i < pinnedCount
            let tab = TabItem(
                urlString: "https://site\(i).example.com/path/\(prng.nextASCIIString(minLength: 2, maxLength: 6))",
                title: "Tab \(i)",
                isHTTPS: true,
                isPinned: isPinned
            )
            tabs.append(tab)
        }
        let activeIndex: Int
        if activeIsPinned && pinnedCount > 0 {
            activeIndex = prng.nextInt(in: 0..<pinnedCount)
        } else if pinnedCount < tabCount {
            activeIndex = prng.nextInt(in: pinnedCount..<tabCount)
        } else {
            activeIndex = 0
        }
        return (tabs, tabs[activeIndex].id)
    }

    private static func registerP010(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-010",
            propId: "P010",
            title: "Compact pinned active tab inline URL + overflow scroll",
            commit: "32272a0",
            head: { prng, trial in
                let tabCount: Int
                let pinnedCount: Int
                let activeIsPinned: Bool
                let avail: CGFloat

                if trial == 0 {
                    // Explicit pinned-active-tab witness
                    tabCount = 2
                    pinnedCount = 1
                    activeIsPinned = true
                    avail = 900
                } else if trial == 1 {
                    // Explicit many-tab overflow witness
                    tabCount = 28
                    pinnedCount = 3
                    activeIsPinned = prng.nextBool()
                    avail = 720
                } else {
                    tabCount = prng.nextInt(in: 1...40)
                    pinnedCount = prng.nextInt(in: 0...tabCount)
                    activeIsPinned = pinnedCount > 0 ? prng.nextBool(probability: 0.6) : false
                    avail = CGFloat(prng.nextInt(in: 400...2000))
                }

                let estWinW = max(avail + 300, CGFloat(prng.nextInt(in: 640...2400)))
                let isFocused = prng.nextBool()

                let layout = CompactTabWidthMath.compute(
                    availableSpan: avail,
                    estimatedWindowWidth: estWinW,
                    tabCount: tabCount,
                    pinnedCount: pinnedCount,
                    activeIsPinned: activeIsPinned,
                    isFocused: isFocused
                )

                try ptkAssert(
                    layout.trackWidth <= avail + 0.001,
                    "Compact trackWidth \(layout.trackWidth) exceeded availableSpan \(avail)"
                )
                try ptkAssert(
                    layout.activeAddressWidth >= 140.0,
                    "Inline address width \(layout.activeAddressWidth) < 140pt (tabs=\(tabCount), pinned=\(pinnedCount), activeIsPinned=\(activeIsPinned), avail=\(avail))"
                )

                let effPinned = max(0, min(pinnedCount, tabCount))
                let unpinned = tabCount - effPinned
                let effActivePinned = activeIsPinned && effPinned > 0
                let inactiveUnpinned = max(0, unpinned - (effActivePinned ? 0 : 1))
                let pinnedTotal = CGFloat(effPinned) * SafariMetrics.TabBar.pinnedTabWidth
                let minRequiredWithoutScroll = pinnedTotal + 160 + CGFloat(inactiveUnpinned) * 44 + CGFloat(layout.dividerCount)

                if layout.innerWidth > 0 && minRequiredWithoutScroll > layout.innerWidth {
                    try ptkAssert(
                        layout.needsScroll,
                        "Expected needsScroll == true when minRequired=\(minRequiredWithoutScroll) > innerWidth=\(layout.innerWidth)"
                    )
                    try ptkAssert(
                        layout.isInactiveIconOnly,
                        "Expected compact overflow scroll mode to use icon-only inactive tabs"
                    )
                }

                if !layout.needsScroll {
                    let rowSum = pinnedTotal
                        + layout.activeAddressWidth
                        + CGFloat(inactiveUnpinned) * layout.inactiveRegularWidth
                        + CGFloat(layout.dividerCount)
                    try ptkAssert(
                        rowSum <= layout.innerWidth + 0.001,
                        "Non-scrolling compact row sum \(rowSum) exceeded innerWidth \(layout.innerWidth)"
                    )
                }

                // Exercise real SwiftUI SafariCompactTabStripView inside NSHostingView on key shapes
                if trial < 16 || trial % 5 == 0 {
                    let (appState, windowState) = ShardP009P010Fixture.makeContext()
                    let (tabs, activeId) = makeGeneratedTabs(
                        tabCount: tabCount,
                        pinnedCount: pinnedCount,
                        activeIsPinned: activeIsPinned,
                        prng: &prng
                    )
                    windowState.tabs = tabs
                    windowState.activeTabId = activeId
                    windowState.isAddressBarFocused = isFocused
                    windowState.selectedTabGroupId = nil

                    let strip = SafariCompactTabStripView(appState: appState, windowState: windowState)
                        .frame(width: avail)
                    let host = NSHostingView(rootView: strip)
                    host.frame = NSRect(x: 0, y: 0, width: avail, height: SafariMetrics.TabBar.compactTrackHeight)
                    host.layoutSubtreeIfNeeded()
                    let fit = host.fittingSize
                    try ptkAssert(
                        fit.width <= avail + 0.5,
                        "SafariCompactTabStripView fitting width \(fit.width) overflowed avail \(avail)"
                    )
                    try ptkAssert(
                        fit.height <= SafariMetrics.TabBar.compactTrackHeight + 0.5,
                        "SafariCompactTabStripView fitting height \(fit.height) exceeded track height \(SafariMetrics.TabBar.compactTrackHeight)"
                    )
                }
            },
            prefix: { prng, trial in
                let tabCount = trial == 0 ? 2 : prng.nextInt(in: 2...40)
                let pinnedCount = trial == 0 ? 1 : prng.nextInt(in: 1...tabCount)
                let activeIsPinned = trial == 0 ? true : prng.nextBool(probability: 0.6)
                let avail = CGFloat(trial == 0 ? 900 : prng.nextInt(in: 400...1400))

                let pre = preFixCompactLayout(
                    availableSpan: avail,
                    tabCount: tabCount,
                    pinnedCount: pinnedCount,
                    activeIsPinned: activeIsPinned
                )

                try ptkAssert(
                    pre.activeAddressWidth >= 140.0,
                    "Pre-fix compact strip omitted inline SafariAddressBarView when active tab was pinned (activeAddressWidth=\(pre.activeAddressWidth))"
                )
                try ptkAssert(
                    pre.needsScroll || pre.minRequiredWidth <= avail,
                    "Pre-fix compact strip overflowed track width (\(pre.minRequiredWidth) > \(avail)) with no scroll fallback"
                )
            }
        )
    }
}
