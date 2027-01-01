import AppKit
import ApplicationServices
import Foundation
import SwiftUI

// MARK: - Isolated Mock Engine for Property Test Shards (BUG-011, BUG-012)

@MainActor
private final class ShardP011P012MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "MockEngine",
        chromiumVersion: "159.0",
        cefVersion: "MockCEF",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )

    var activeHandles: Set<BrowserTabHandle> = []
    var destroyedHandles: [BrowserTabHandle] = []
    var viewsByHandle: [BrowserTabHandle: NSView] = [:]
    var windowContainersByHandle: [BrowserTabHandle: NSView] = [:]
    var simulatePreFixDoCloseWithoutDetach: Bool = false
    var parentWindowDestroyedByPreFixDoClose: Bool = false
    var onPreFixDestroyParentContainer: ((NSView) -> Void)?

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {
        activeHandles.removeAll()
        viewsByHandle.removeAll()
        windowContainersByHandle.removeAll()
    }

    func attachHandle(_ handle: BrowserTabHandle, to container: NSView) {
        windowContainersByHandle[handle] = container
        if let view = viewsByHandle[handle], view.superview !== container {
            container.addSubview(view)
        }
    }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        activeHandles.insert(handle)
        viewsByHandle[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        destroyedHandles.append(tab)
        activeHandles.remove(tab)
        guard let view = viewsByHandle[tab] else { return }

        if simulatePreFixDoCloseWithoutDetach {
            // Pre-fix d7623fd~1: CloseBrowser(true) -> DoClose() returns false while
            // cefView/hostView is STILL attached to parent NSWindow's contentView,
            // causing CEF to invoke performClose: on the parent NSWindow.
            if let parentContainer = view.superview {
                parentWindowDestroyedByPreFixDoClose = true
                onPreFixDestroyParentContainer?(parentContainer)
            }
            return
        }

        // Post-fix d7623fd: detach hostView/cefView before CloseBrowser(true) / DoClose.
        view.removeFromSuperview()
        windowContainersByHandle.removeValue(forKey: tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? { viewsByHandle[tab] }
    func showTab(_ tab: BrowserTabHandle) {
        guard let view = viewsByHandle[tab] else { return }
        view.isHidden = false
        if let container = windowContainersByHandle[tab], view.superview !== container {
            container.addSubview(view)
        }
    }
    func hideTab(_ tab: BrowserTabHandle) { viewsByHandle[tab]?.isHidden = true }
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) { viewsByHandle[tab]?.setFrameSize(size) }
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
private func makeTempPersistenceDir(tag: String) -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_\(tag)_\(ProcessInfo.processInfo.processIdentifier)_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

// MARK: - BUG-011 Live NSWindow + NSHostingView + AXUIElement Harness

@MainActor
private final class ToolbarAXTestHarness {
    static let shared = ToolbarAXTestHarness()
    private var window: NSWindow?
    private var didFinishLaunching = false

    func mountAndMeasure(
        appState: AppState,
        windowState: BrowserWindowState,
        width: CGFloat
    ) -> (addressBarRect: CGRect, externalToolbarButtonRects: [CGRect], axWindowWidth: CGFloat) {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        if !didFinishLaunching && !NSRunningApplication.current.isFinishedLaunching {
            didFinishLaunching = true
            app.finishLaunching()
        }

        let winHeight: CGFloat = 120
        let uniqueTitle = "Safarium_P011_\(UUID().uuidString)"
        let win: NSWindow
        if let existing = window {
            win = existing
            win.title = uniqueTitle
            win.setFrame(NSRect(x: 120, y: 120, width: width, height: winHeight), display: false)
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: 120, y: 120, width: width, height: winHeight),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.title = uniqueTitle
            w.isReleasedWhenClosed = false
            w.alphaValue = 0.01
            w.ignoresMouseEvents = true
            window = w
            win = w
        }

        windowState.addressBarAnchor.rect = .zero
        let rootView = VStack(spacing: 0) {
            SafariToolbarView(appState: appState, windowState: windowState)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: winHeight)
        .coordinateSpace(name: "SafariWindowRoot")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: winHeight))
        let host = NSHostingView(rootView: rootView)
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.frame = container.bounds
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        win.contentView = container
        win.orderBack(nil)

        var axButtons: [CGRect] = []
        var axWinWidth: CGFloat = width

        for attempt in 0..<12 {
            win.layoutIfNeeded()
            container.layoutSubtreeIfNeeded()
            host.layoutSubtreeIfNeeded()
            win.displayIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: attempt == 0 ? 0.025 : 0.012))

            let (buttons, measuredWinW) = readAXToolbarButtons(windowTitle: uniqueTitle)
            axButtons = buttons.map(\.frame)
            if measuredWinW > 0 { axWinWidth = measuredWinW }
            if windowState.addressBarAnchorRect.width > 10, !buttons.isEmpty {
                let addrOwnedLabels = ["地址和搜索栏", "网站设置与安全信息", "取消静音", "将标签页静音", "停止加载", "重新加载此页面"]
                let external = buttons.compactMap { item -> CGRect? in
                    guard item.frame.minY < SafariMetrics.Toolbar.height + 4.0 else { return nil }
                    if addrOwnedLabels.contains(where: { item.label.contains($0) }) { return nil }
                    return item.frame
                }
                return (windowState.addressBarAnchorRect, external, axWinWidth)
            }
        }

        return (windowState.addressBarAnchorRect, axButtons.filter { $0.minY < SafariMetrics.Toolbar.height + 4.0 }, axWinWidth)
    }

    func unmount() {
        window?.orderOut(nil)
        window?.contentView = nil
    }

    private func readAXToolbarButtons(windowTitle: String) -> (buttons: [(frame: CGRect, label: String)], windowWidth: CGFloat) {
        let axApp = AXUIElementCreateApplication(getpid())
        var winsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
              let axWins = winsRef as? [AXUIElement] else {
            return ([], 0)
        }

        func stringAttr(_ el: AXUIElement, _ key: String) -> String? {
            var val: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, key as CFString, &val) == .success else { return nil }
            if let s = val as? String, !s.isEmpty { return s }
            if let attr = val as? NSAttributedString, !attr.string.isEmpty { return attr.string }
            return nil
        }

        func frameAttr(_ el: AXUIElement) -> CGRect {
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            var pos = CGPoint.zero
            var sz = CGSize.zero
            if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
               let pv = posRef, CFGetTypeID(pv) == AXValueGetTypeID() {
                AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
            }
            if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
               let sv = sizeRef, CFGetTypeID(sv) == AXValueGetTypeID() {
                AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            }
            return CGRect(origin: pos, size: sz)
        }

        func childrenAttr(_ el: AXUIElement) -> [AXUIElement] {
            var chRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
                  let arr = chRef as? [AXUIElement] else { return [] }
            return arr
        }

        guard let targetWin = axWins.first(where: { stringAttr($0, kAXTitleAttribute) == windowTitle }) else {
            return ([], 0)
        }

        let winFrame = frameAttr(targetWin)
        var visited = Set<CFHashCode>()
        var buttons: [(frame: CGRect, label: String)] = []

        func gatherLabel(_ el: AXUIElement, depth: Int) -> String {
            guard depth < 6 else { return "" }
            var parts: [String] = []
            if let d = stringAttr(el, kAXDescriptionAttribute) { parts.append(d) }
            if let t = stringAttr(el, kAXTitleAttribute) { parts.append(t) }
            if let h = stringAttr(el, kAXHelpAttribute) { parts.append(h) }
            for ch in childrenAttr(el) {
                let s = gatherLabel(ch, depth: depth + 1)
                if !s.isEmpty { parts.append(s) }
            }
            return parts.joined(separator: " ")
        }

        func walk(_ el: AXUIElement, depth: Int) {
            guard depth < 18 else { return }
            let h = CFHash(el)
            guard visited.insert(h).inserted else { return }

            let role = stringAttr(el, kAXRoleAttribute) ?? ""
            let f = frameAttr(el)
            if role == kAXButtonRole, f.width > 1, f.height > 1 {
                let rel = CGRect(
                    x: f.minX - winFrame.minX,
                    y: f.minY - winFrame.minY,
                    width: f.width,
                    height: f.height
                )
                buttons.append((frame: rel, label: gatherLabel(el, depth: 0)))
            }
            for ch in childrenAttr(el) {
                walk(ch, depth: depth + 1)
            }
        }

        walk(targetWin, depth: 0)
        return (buttons, winFrame.width)
    }
}

// MARK: - BUG-011 Geometry Helpers (Matching SafariToolbarView.swift)

private enum ToolbarEvalSegment {
    case flexibleSpace
    case fixedSpace
    case addressBar
    case backForward
    case pinnedExtensions
    case extensionsPopoverButton
    case buttonCapsule([ToolbarItemEntry])

    var isFlexibleSpace: Bool {
        if case .flexibleSpace = self { return true }
        return false
    }

    var isAddressBar: Bool {
        if case .addressBar = self { return true }
        return false
    }
}

private let p011CapsuleItemWidths: [ToolbarItemKind: CGFloat] = [
    .sidebar: 36,
    .tabGroups: 22,
    .extensions: 28,
    .downloads: 36,
    .share: 34,
    .newTab: 36,
    .tabOverview: 36
]

private struct ToolbarNarrowWidthSample: Sendable {
    var windowWidth: Int
    var isSidebarVisible: Bool
    var isWindowFullscreen: Bool
    var isFullscreenMenuBarRevealed: Bool
    var tabBarLayout: TabBarLayoutStyle
    var visibleTabCount: Int
    var isStartPage: Bool
    var canGoBack: Bool
    var canGoForward: Bool
    var isTabOverviewVisible: Bool
    var hasDownloads: Bool
    var pinnedExtensionCount: Int
    var extraLeftKinds: [ToolbarItemKind]
    var extraRightKinds: [ToolbarItemKind]
}

@MainActor
private func buildToolbarConfig(from sample: ToolbarNarrowWidthSample) -> ToolbarConfig {
    var items: [ToolbarItemEntry] = [
        ToolbarItemEntry(kind: .sidebar),
        ToolbarItemEntry(kind: .tabGroups),
        ToolbarItemEntry(kind: .backForward)
    ]
    for kind in sample.extraLeftKinds {
        items.append(ToolbarItemEntry(kind: kind))
    }
    items.append(ToolbarItemEntry(kind: .flexibleSpace))
    items.append(ToolbarItemEntry(kind: .addressBar))
    items.append(ToolbarItemEntry(kind: .flexibleSpace))
    for kind in sample.extraRightKinds {
        items.append(ToolbarItemEntry(kind: kind))
    }
    items.append(ToolbarItemEntry(kind: .downloads))
    items.append(ToolbarItemEntry(kind: .share))
    items.append(ToolbarItemEntry(kind: .newTab))
    items.append(ToolbarItemEntry(kind: .tabOverview))
    return ToolbarConfig(items: items, showIconLabels: false)
}

@MainActor
private func configureToolbarState(
    sample: ToolbarNarrowWidthSample,
    appState: AppState,
    windowState: BrowserWindowState
) {
    appState.settingsStore.settings.tabBarLayout = sample.tabBarLayout
    appState.settingsStore.settings.toolbarConfig = buildToolbarConfig(from: sample)

    if sample.hasDownloads {
        appState.downloads = [
            DownloadItem(
                id: 1,
                urlString: "https://example.com/archive.zip",
                filename: "archive.zip",
                fullPath: "/tmp/archive.zip",
                totalBytes: 1024,
                receivedBytes: 512,
                percentComplete: 50,
                state: .inProgress
            )
        ]
    } else {
        appState.downloads = []
    }

    windowState.isSidebarVisible = sample.isSidebarVisible
    windowState.isWindowFullscreen = sample.isWindowFullscreen
    windowState.isFullscreenMenuBarRevealed = sample.isFullscreenMenuBarRevealed
    windowState.isTabOverviewVisible = sample.isTabOverviewVisible

    var exts: [NativeChromeExtensionAction] = []
    for i in 0..<sample.pinnedExtensionCount {
        exts.append(NativeChromeExtensionAction(
            id: "ext-\(i)",
            name: "Ext \(i)",
            isEnabled: true,
            isPinned: true
        ))
    }
    windowState.nativeExtensions = exts

    var tabs: [TabItem] = []
    for i in 0..<max(1, sample.visibleTabCount) {
        let isFirst = (i == 0)
        let url = (isFirst && sample.isStartPage) ? SafariumURL.startPage : "https://example\(i).com"
        tabs.append(TabItem(
            urlString: url,
            title: isFirst && sample.isStartPage ? "起始页" : "Example \(i)",
            canGoBack: isFirst ? sample.canGoBack : false,
            canGoForward: isFirst ? sample.canGoForward : false
        ))
    }
    windowState.tabs = tabs
    windowState.activeTabId = tabs.first?.id
}

@MainActor
private func evaluateHeadToolbarGeometry(
    appState: AppState,
    windowState: BrowserWindowState,
    totalWidth: CGFloat
) -> (shouldCenter: Bool, centeredWidth: CGFloat?, maxCenteredWidth: CGFloat, leftOccupied: CGFloat, rightOccupied: CGFloat) {
    let settings = appState.settingsStore.settings
    let activeTab = windowState.activeTab
    let canGoBack = !windowState.isTabOverviewVisible && (activeTab?.effectiveCanGoBack ?? false)
    let canGoForward = !windowState.isTabOverviewVisible && (activeTab?.canGoForward ?? false)
    let isSingleStartPage = (activeTab?.isStartPage ?? true) && windowState.visibleTabs.count <= 1 && !canGoBack && !canGoForward
    let usesCompactSingleBackButton = !windowState.isTabOverviewVisible && settings.tabBarLayout == .compact && !canGoForward && !isSingleStartPage

    var segments: [ToolbarEvalSegment] = []
    var pending: [ToolbarItemEntry] = []
    func flush() {
        guard !pending.isEmpty else { return }
        segments.append(.buttonCapsule(pending))
        pending.removeAll()
    }

    let hasPinned = !windowState.pinnedNativeExtensions.isEmpty
    var insertedPinned = false
    for entry in settings.toolbarConfig.items {
        if windowState.isSidebarVisible && (entry.kind == .sidebar || entry.kind == .tabGroups) { continue }
        if entry.kind == .downloads && appState.downloads.isEmpty && !windowState.isDownloadsPopoverPresented && !windowState.isCustomizeToolbarPresented { continue }
        switch entry.kind {
        case .flexibleSpace:
            flush(); segments.append(.flexibleSpace)
        case .space:
            flush(); segments.append(.fixedSpace)
        case .addressBar:
            flush(); segments.append(.addressBar)
        case .backForward:
            flush(); segments.append(.backForward)
            if hasPinned && !insertedPinned { segments.append(.pinnedExtensions); insertedPinned = true }
        case .extensions:
            flush(); segments.append(.extensionsPopoverButton)
        default:
            let isLead = (entry.kind == .sidebar || entry.kind == .tabGroups)
            if !pending.isEmpty && isLead != pending.contains(where: { $0.kind == .sidebar || $0.kind == .tabGroups }) { flush() }
            pending.append(entry)
        }
    }
    flush()
    if hasPinned && !insertedPinned { segments.append(.pinnedExtensions) }

    func estimatedWidth(_ segment: ToolbarEvalSegment) -> CGFloat {
        switch segment {
        case .flexibleSpace, .addressBar:
            return 0
        case .fixedSpace:
            return 24
        case .backForward:
            return (usesCompactSingleBackButton ? SafariMetrics.Toolbar.capsuleHeight : SafariMetrics.Toolbar.navPillWidth)
                + (windowState.isSidebarVisible ? 0 : max(0, SafariMetrics.ToolbarIcons.leftToNavCapsuleGap - SafariMetrics.Toolbar.groupSpacing))
        case .pinnedExtensions:
            let n = windowState.pinnedNativeExtensions.count
            return n > 0 ? CGFloat(n) * SafariMetrics.Toolbar.capsuleHeight + CGFloat(n - 1) * SafariMetrics.Toolbar.groupSpacing : 0
        case .extensionsPopoverButton:
            return SafariMetrics.Toolbar.capsuleHeight
        case .buttonCapsule(let entries):
            if entries.count == 2 && entries.contains(where: { $0.kind == .sidebar }) && entries.contains(where: { $0.kind == .tabGroups }) {
                return SafariMetrics.Toolbar.sidebarGroupWidth
            }
            if entries.count == 1 && entries[0].kind == .extensions { return 36 }
            return entries.reduce(6) { $0 + (p011CapsuleItemWidths[$1.kind] ?? SafariMetrics.Toolbar.compactActionItemWidth) }
        }
    }

    let shouldCenter: Bool = {
        if windowState.isTabOverviewVisible { return true }
        if settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1 { return false }
        guard let idx = segments.firstIndex(where: \.isAddressBar) else { return false }
        return idx > 0 && segments[idx - 1].isFlexibleSpace && idx + 1 < segments.count && segments[idx + 1].isFlexibleSpace
    }()

    guard let addrIndex = segments.firstIndex(where: \.isAddressBar) else {
        return (false, nil, 0, 0, 0)
    }
    let leftSegs = segments[..<addrIndex].filter { !$0.isFlexibleSpace }
    let rightSegs = segments[(addrIndex + 1)...].filter { !$0.isFlexibleSpace }
    let sp = SafariMetrics.Toolbar.groupSpacing
    let ep = SafariMetrics.Toolbar.horizontalEdgePadding
    let isIdle = windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed
    let leadPad = (isIdle && !windowState.isSidebarVisible) ? SafariMetrics.Fullscreen.idleLeadingPadding : ep
    let leftOcc = ((windowState.isSidebarVisible || isIdle) ? leadPad : SafariMetrics.Fullscreen.hoverLeadingPadding)
        + leftSegs.enumerated().reduce(CGFloat(0)) { $0 + estimatedWidth($1.element) + ($1.offset + 1 < leftSegs.count ? sp : 0) }
    let rightOcc = ep + rightSegs.enumerated().reduce(CGFloat(0)) { $0 + estimatedWidth($1.element) + ($1.offset + 1 < rightSegs.count ? sp : 0) }
    let maxC = totalWidth - 2 * (max(leftOcc, rightOcc) + 12)
    let ideal = SafariMetrics.Toolbar.addressBarIdealWidth
    let centeredW: CGFloat? = maxC >= ideal ? ideal : (maxC >= SafariMetrics.Toolbar.addressBarMinWidth ? floor(maxC) : nil)
    return (shouldCenter, centeredW, maxC, leftOcc, rightOcc)
}

@MainActor
private func evaluatePreFixToolbarGeometry(
    appState: AppState,
    windowState: BrowserWindowState
) -> (shouldCenter: Bool, fixedCenterWidth: CGFloat, leftOccupied: CGFloat, rightOccupied: CGFloat) {
    // Mirrors commit 32272a0~1 SafariToolbarView:
    // - No computedCenteredAddressBarWidth clamping or flow fallback
    // - Hardcodes idealAddressBarWidth = isSingleStartPage ? 309 : 512 inside ZStack
    // - Hides .backForward when isSingleStartPage
    let settings = appState.settingsStore.settings
    let activeTab = windowState.activeTab
    let isSingleStartPage = (activeTab?.isStartPage ?? true)
        && windowState.visibleTabs.count <= 1
        && !(activeTab?.effectiveCanGoBack ?? false)
        && !(activeTab?.canGoForward ?? false)

    var segments: [ToolbarEvalSegment] = []
    var pending: [ToolbarItemEntry] = []
    func flush() {
        guard !pending.isEmpty else { return }
        segments.append(.buttonCapsule(pending))
        pending.removeAll()
    }

    for entry in settings.toolbarConfig.items {
        if windowState.isSidebarVisible && (entry.kind == .sidebar || entry.kind == .tabGroups) { continue }
        if entry.kind == .backForward && isSingleStartPage { continue }
        switch entry.kind {
        case .flexibleSpace:
            flush(); segments.append(.flexibleSpace)
        case .space:
            flush(); segments.append(.fixedSpace)
        case .addressBar:
            flush(); segments.append(.addressBar)
        case .backForward:
            flush(); segments.append(.backForward)
        case .extensions:
            flush(); segments.append(.buttonCapsule([entry]))
        default:
            let isLead = (entry.kind == .sidebar || entry.kind == .tabGroups)
            if !pending.isEmpty && isLead != pending.contains(where: { $0.kind == .sidebar || $0.kind == .tabGroups }) { flush() }
            pending.append(entry)
        }
    }
    flush()

    let shouldCenter: Bool = {
        if settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1 { return false }
        guard let idx = segments.firstIndex(where: \.isAddressBar) else { return false }
        return idx > 0 && segments[idx - 1].isFlexibleSpace && idx + 1 < segments.count && segments[idx + 1].isFlexibleSpace
    }()

    func estimatedPreFixWidth(_ segment: ToolbarEvalSegment) -> CGFloat {
        switch segment {
        case .flexibleSpace, .addressBar: return 0
        case .fixedSpace: return 24
        case .backForward: return SafariMetrics.Toolbar.navPillWidth
        case .pinnedExtensions, .extensionsPopoverButton: return SafariMetrics.Toolbar.capsuleHeight
        case .buttonCapsule(let entries):
            if entries.count == 2 && entries.contains(where: { $0.kind == .sidebar }) && entries.contains(where: { $0.kind == .tabGroups }) {
                return SafariMetrics.Toolbar.sidebarGroupWidth
            }
            if entries.count == 1 && entries[0].kind == .extensions { return 36 }
            return entries.reduce(6) { $0 + (p011CapsuleItemWidths[$1.kind] ?? SafariMetrics.Toolbar.compactActionItemWidth) }
        }
    }

    guard let addrIndex = segments.firstIndex(where: \.isAddressBar) else {
        return (false, 0, 0, 0)
    }
    let leftSegs = segments[..<addrIndex].filter { !$0.isFlexibleSpace }
    let rightSegs = segments[(addrIndex + 1)...].filter { !$0.isFlexibleSpace }
    let sp = SafariMetrics.Toolbar.groupSpacing
    let ep = SafariMetrics.Toolbar.horizontalEdgePadding
    let leftPad = windowState.isSidebarVisible ? ep : SafariMetrics.Window.trafficLightReservedWidth
    let leftOcc = leftPad + leftSegs.enumerated().reduce(CGFloat(0)) { $0 + estimatedPreFixWidth($1.element) + ($1.offset + 1 < leftSegs.count ? sp : 0) }
    let rightOcc = ep + rightSegs.enumerated().reduce(CGFloat(0)) { $0 + estimatedPreFixWidth($1.element) + ($1.offset + 1 < rightSegs.count ? sp : 0) }
    let fixedW: CGFloat = isSingleStartPage ? 309 : SafariMetrics.Toolbar.addressBarIdealWidth
    return (shouldCenter, fixedW, leftOcc, rightOcc)
}

// MARK: - BUG-012 Sequence Models

private struct TabSeedSpec: Sendable {
    var isStartPage: Bool
    var isPinned: Bool
    var inGroup: Bool
}

private struct TabCloseOp: Sendable {
    var windowIndexHint: Int
    var tabIndexHint: Int
}

private struct TabCloseSequenceSample: Sendable {
    var initialWindowCount: Int
    var windowTabSpecs: [[TabSeedSpec]]
    var closeOps: [TabCloseOp]
}

// MARK: - Property Test Shard P011 + P012

@MainActor
public final class Shard_P011_P012: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP011(into: registry)
        registerP012(into: registry)
    }

    // MARK: - BUG-011 / P011: Toolbar address bar narrow-width non-collision

    private static func registerP011(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-011",
            propId: "P011",
            title: "Toolbar address bar narrow-width non-collision",
            commit: "32272a0",
            generate: { prng, trial in
                let width: Int = switch trial {
                case 0: 760
                case 1: 640
                case 2: 840
                default: prng.nextInt(in: 640...1280)
                }
                let isStartPage = trial == 0 ? false : prng.nextBool(probability: 0.35)
                let isSidebarVisible = trial == 0 ? false : prng.nextBool(probability: 0.35)
                let isFullscreen = prng.nextBool(probability: 0.2)
                let isMenuRevealed = isFullscreen ? prng.nextBool(probability: 0.5) : true
                let tabBarLayout: TabBarLayoutStyle = (trial <= 2 || prng.nextBool(probability: 0.6)) ? .separate : .compact
                let visibleTabs = (tabBarLayout == .compact && prng.nextBool(probability: 0.45)) ? prng.nextInt(in: 2...3) : 1
                let isTabOverview = false
                let hasDownloads = prng.nextBool(probability: 0.4)
                let pinnedExt = prng.nextInt(in: 0...2)

                let leftPool: [ToolbarItemKind] = [.bookmarks, .history]
                let rightPool: [ToolbarItemKind] = [.extensions, .readingList, .devTools]
                var extraLeft: [ToolbarItemKind] = []
                for k in leftPool where prng.nextBool(probability: 0.25) { extraLeft.append(k) }
                var extraRight: [ToolbarItemKind] = []
                for k in rightPool where prng.nextBool(probability: 0.30) { extraRight.append(k) }

                return ToolbarNarrowWidthSample(
                    windowWidth: width,
                    isSidebarVisible: isSidebarVisible,
                    isWindowFullscreen: isFullscreen,
                    isFullscreenMenuBarRevealed: isMenuRevealed,
                    tabBarLayout: tabBarLayout,
                    visibleTabCount: visibleTabs,
                    isStartPage: isStartPage,
                    canGoBack: !isStartPage && prng.nextBool(probability: 0.5),
                    canGoForward: !isStartPage && prng.nextBool(probability: 0.3),
                    isTabOverviewVisible: isTabOverview,
                    hasDownloads: hasDownloads,
                    pinnedExtensionCount: pinnedExt,
                    extraLeftKinds: extraLeft,
                    extraRightKinds: extraRight
                )
            },
            shrink: { s in
                var out: [ToolbarNarrowWidthSample] = []
                for w in Shrink.int(s.windowWidth - 640).map({ $0 + 640 }) where w >= 640 && w <= 1280 {
                    var c = s; c.windowWidth = w; out.append(c)
                }
                if !s.extraLeftKinds.isEmpty {
                    var c = s; c.extraLeftKinds = []; out.append(c)
                }
                if !s.extraRightKinds.isEmpty {
                    var c = s; c.extraRightKinds = []; out.append(c)
                }
                if s.pinnedExtensionCount > 0 {
                    var c = s; c.pinnedExtensionCount = 0; out.append(c)
                }
                if s.hasDownloads {
                    var c = s; c.hasDownloads = false; out.append(c)
                }
                if s.isSidebarVisible {
                    var c = s; c.isSidebarVisible = false; out.append(c)
                }
                if s.isStartPage {
                    var c = s; c.isStartPage = false; out.append(c)
                }
                if s.tabBarLayout == .compact {
                    var c = s; c.tabBarLayout = .separate; c.visibleTabCount = 1; out.append(c)
                }
                return out
            },
            describe: { s in
                "width=\(s.windowWidth), layout=\(s.tabBarLayout.rawValue), tabs=\(s.visibleTabCount), sidebar=\(s.isSidebarVisible), startPage=\(s.isStartPage), pinnedExt=\(s.pinnedExtensionCount), extraL=\(s.extraLeftKinds.map(\.rawValue)), extraR=\(s.extraRightKinds.map(\.rawValue))"
            },
            head: { sample in
                let tmpDir = makeTempPersistenceDir(tag: "p011_head")
                let persistence = PersistenceManager(baseDirectory: tmpDir)
                defer {
                    ToolbarAXTestHarness.shared.unmount()
                    persistence.flushSync()
                    try? FileManager.default.removeItem(at: tmpDir)
                }
                let engine = ShardP011P012MockEngine()
                let settingsStore = SettingsStore(persistence: persistence)
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
                let windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                configureToolbarState(sample: sample, appState: appState, windowState: windowState)

                let totalWidth = CGFloat(sample.windowWidth)
                let measured = ToolbarAXTestHarness.shared.mountAndMeasure(
                    appState: appState,
                    windowState: windowState,
                    width: totalWidth
                )
                let addrRect = measured.addressBarRect

                try ptkAssert(
                    addrRect.width > 10 && addrRect.height > 10,
                    "Mounted SafariToolbarView failed to lay out SafariAddressBarView (addrRect=\(addrRect)) at width=\(sample.windowWidth)"
                )
                try ptkAssert(
                    addrRect.minX >= -0.5 && addrRect.maxX <= totalWidth + 0.5,
                    "Laid-out address bar \(addrRect) escaped window bounds 0...\(totalWidth)"
                )
                try ptkAssert(
                    !measured.externalToolbarButtonRects.isEmpty,
                    "AXUIElementCreateApplication(getpid()) found no toolbar capsule buttons at width=\(sample.windowWidth)"
                )

                // Assert real laid-out addressBarAnchorRect does not overlap ANY AX toolbar capsule / button frame
                for btnRect in measured.externalToolbarButtonRects {
                    let xOverlap = min(btnRect.maxX, addrRect.maxX) - max(btnRect.minX, addrRect.minX)
                    try ptkAssert(
                        xOverlap <= 0.5,
                        "Laid-out address bar \(addrRect) overlaps AX toolbar button \(btnRect) by \(xOverlap)pt at width=\(sample.windowWidth)"
                    )
                }

                // Verify centered clamping vs flow-layout fallback against laid-out geometry
                let eval = evaluateHeadToolbarGeometry(appState: appState, windowState: windowState, totalWidth: totalWidth)
                if eval.shouldCenter {
                    if let centeredW = eval.centeredWidth {
                        let inset = (sample.tabBarLayout == .compact) ? (SafariMetrics.TabBar.compactTrackEdgeInset * 2.0) : 0.0
                        let expectedW = centeredW - inset
                        try ptkAssert(
                            abs(addrRect.width - expectedW) <= 2.5,
                            "Centered address bar width \(addrRect.width) did not clamp to expected \(expectedW) at width=\(sample.windowWidth)"
                        )
                        try ptkAssert(
                            addrRect.width >= SafariMetrics.Toolbar.addressBarMinWidth - inset - 1.5,
                            "Centered address bar width \(addrRect.width) dropped below minWidth \(SafariMetrics.Toolbar.addressBarMinWidth - inset)"
                        )
                        try ptkAssert(
                            abs(addrRect.midX - totalWidth / 2.0) <= 2.5,
                            "Centered address bar midX=\(addrRect.midX) is not centered in width=\(totalWidth)"
                        )
                    } else {
                        try ptkAssert(
                            eval.maxCenteredWidth < SafariMetrics.Toolbar.addressBarMinWidth,
                            "Expected flow fallback only when maxCenteredWidth (\(eval.maxCenteredWidth)) < minWidth (\(SafariMetrics.Toolbar.addressBarMinWidth))"
                        )
                        // In flowModularLayout, SafariToolbarView must not force centered idealWidth 512pt over capsules
                        try ptkAssert(
                            addrRect.width < SafariMetrics.Toolbar.addressBarIdealWidth - 1.0,
                            "Flow-layout fallback at narrow width=\(sample.windowWidth) should shrink below idealWidth \(SafariMetrics.Toolbar.addressBarIdealWidth) (got \(addrRect.width))"
                        )
                    }
                }
            },
            prefix: { sample in
                let tmpDir = makeTempPersistenceDir(tag: "p011_prefix")
                let persistence = PersistenceManager(baseDirectory: tmpDir)
                defer {
                    persistence.flushSync()
                    try? FileManager.default.removeItem(at: tmpDir)
                }
                let engine = ShardP011P012MockEngine()
                let settingsStore = SettingsStore(persistence: persistence)
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
                let windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)
                configureToolbarState(sample: sample, appState: appState, windowState: windowState)

                let totalWidth = CGFloat(sample.windowWidth)
                let pre = evaluatePreFixToolbarGeometry(appState: appState, windowState: windowState)
                if pre.shouldCenter {
                    let centerMinX = (totalWidth - pre.fixedCenterWidth) / 2.0
                    let centerMaxX = (totalWidth + pre.fixedCenterWidth) / 2.0
                    let rightStartX = totalWidth - pre.rightOccupied
                    try ptkAssert(
                        centerMinX >= pre.leftOccupied + 12.0 - 0.001,
                        "Pre-fix fixed-center address bar (width=\(pre.fixedCenterWidth)) overlaps left capsules at windowWidth=\(sample.windowWidth): centerMinX=\(centerMinX) < leftOccupied+12=\(pre.leftOccupied + 12.0)"
                    )
                    try ptkAssert(
                        centerMaxX <= rightStartX - 12.0 + 0.001,
                        "Pre-fix fixed-center address bar (width=\(pre.fixedCenterWidth)) overlaps right capsules at windowWidth=\(sample.windowWidth): centerMaxX=\(centerMaxX) > rightStartX-12=\(rightStartX - 12.0)"
                    )
                }
            }
        )
    }

    // MARK: - BUG-012 / P012: Single-tab close preserves window & cleans handle

    private static func registerP012(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-012",
            propId: "P012",
            title: "Single-tab close preserves window & cleans handle",
            commit: "d7623fd",
            generate: { prng, trial in
                let winCount = trial == 0 ? 1 : prng.nextInt(in: 1...3)
                var winSpecs: [[TabSeedSpec]] = []
                for wIdx in 0..<winCount {
                    let tabCount = (trial == 0) ? 1 : prng.nextInt(in: 1...5)
                    var specs: [TabSeedSpec] = []
                    for tIdx in 0..<tabCount {
                        // Ensure at least one web tab (engineHandle != nil) in window 0
                        let isStart = (wIdx == 0 && tIdx == 0) ? false : prng.nextBool(probability: 0.25)
                        let isPinned = !isStart && prng.nextBool(probability: 0.2)
                        let inGroup = !isPinned && prng.nextBool(probability: 0.2)
                        specs.append(TabSeedSpec(isStartPage: isStart, isPinned: isPinned, inGroup: inGroup))
                    }
                    winSpecs.append(specs)
                }
                let opCount = trial == 0 ? 1 : prng.nextInt(in: 1...10)
                var ops: [TabCloseOp] = []
                for _ in 0..<opCount {
                    ops.append(TabCloseOp(
                        windowIndexHint: prng.nextInt(in: 0...10),
                        tabIndexHint: prng.nextInt(in: 0...10)
                    ))
                }
                return TabCloseSequenceSample(
                    initialWindowCount: winCount,
                    windowTabSpecs: winSpecs,
                    closeOps: ops
                )
            },
            shrink: { s in
                var out: [TabCloseSequenceSample] = []
                if s.closeOps.count > 1 {
                    var c = s
                    c.closeOps = Array(s.closeOps.prefix(max(1, s.closeOps.count / 2)))
                    out.append(c)
                }
                if s.windowTabSpecs.count > 1 {
                    var c = s
                    c.initialWindowCount = 1
                    c.windowTabSpecs = [s.windowTabSpecs[0]]
                    out.append(c)
                }
                if let first = s.windowTabSpecs.first, first.count > 1 {
                    var c = s
                    c.windowTabSpecs[0] = [first[0]]
                    out.append(c)
                }
                return out
            },
            describe: { s in
                "windows=\(s.initialWindowCount), tabsPerWindow=\(s.windowTabSpecs.map(\.count)), ops=\(s.closeOps.count)"
            },
            head: { sample in
                let tmpDir = makeTempPersistenceDir(tag: "p012_head")
                let persistence = PersistenceManager(baseDirectory: tmpDir)
                defer {
                    persistence.flushSync()
                    try? FileManager.default.removeItem(at: tmpDir)
                }
                let engine = ShardP011P012MockEngine()
                let settingsStore = SettingsStore(persistence: persistence)
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
                let group = appState.createTabGroup(name: "Work")

                var windowContainers: [UUID: NSView] = [:]
                var closedSingleWindowViolation = false

                appState.onWindowShouldClose = { [weak appState] winId in
                    guard let appState else { return }
                    if appState.windows.count <= 1 {
                        closedSingleWindowViolation = true
                        return
                    }
                    if let target = appState.windows.first(where: { $0.id == winId }) {
                        windowContainers.removeValue(forKey: winId)
                        appState.unregisterWindow(target)
                    }
                }

                for (wIdx, specs) in sample.windowTabSpecs.enumerated() {
                    let firstURL = specs[0].isStartPage ? SafariumURL.startPage : "https://example.com/w\(wIdx)/t0"
                    let win = appState.registerWindow(isPrivate: false, initialURL: firstURL)
                    let container = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
                    windowContainers[win.id] = container
                    if let h0 = win.tabs.first?.engineHandle {
                        engine.attachHandle(h0, to: container)
                    }
                    if specs[0].isPinned, let tid = win.tabs.first?.id {
                        appState.togglePinTab(tid, in: win)
                    }
                    for (tIdx, spec) in specs.enumerated() where tIdx > 0 {
                        let url = spec.isStartPage ? SafariumURL.startPage : "https://example.com/w\(wIdx)/t\(tIdx)"
                        let tab = appState.createTab(
                            in: win,
                            urlString: url,
                            groupId: spec.inGroup ? group.id : nil,
                            select: true
                        )
                        if let tab {
                            if let h = tab.engineHandle {
                                engine.attachHandle(h, to: container)
                            }
                            if spec.isPinned {
                                appState.togglePinTab(tab.id, in: win)
                            }
                        }
                    }
                }

                for op in sample.closeOps {
                    try ptkAssert(!appState.windows.isEmpty, "Windows list must never be empty")
                    let win = appState.windows[op.windowIndexHint % appState.windows.count]
                    try ptkAssert(!win.tabs.isEmpty, "Every open window must have at least 1 tab before close")

                    let tab = win.tabs[op.tabIndexHint % win.tabs.count]
                    let wasSingleWindow = (appState.windows.count == 1)
                    let wasLastTabInWindow = (win.tabs.count == 1)
                    let closingHandle = tab.engineHandle
                    let siblingHandles = win.tabs.filter { $0.id != tab.id }.compactMap(\.engineHandle)
                    let otherWindowHandles = appState.windows
                        .filter { $0.id != win.id }
                        .flatMap(\.tabs)
                        .compactMap(\.engineHandle)

                    appState.closeTab(tab.id, in: win)

                    try ptkAssert(!closedSingleWindowViolation, "onWindowShouldClose must never fire when windows.count == 1")
                    try ptkAssert(appState.windows.count >= 1, "AppState must preserve at least 1 open window")

                    if let closingHandle {
                        try ptkAssert(!engine.activeHandles.contains(closingHandle), "Closed tab handle must be removed from activeHandles")
                        try ptkAssert(engine.destroyedHandles.contains(closingHandle), "Closed tab handle must be destroyed via engine.destroyTab")
                        try ptkAssert(engine.view(for: closingHandle)?.superview == nil, "Closed tab hostView must be detached from parent NSView")
                    }

                    if wasSingleWindow {
                        try ptkAssert(appState.windows.count == 1, "Single window must remain open after closeTab")
                        try ptkAssert(appState.windows[0].id == win.id, "Single window identity must remain unchanged")
                        try ptkAssert(!win.tabs.isEmpty, "Single window must never drop to 0 tabs")
                        try ptkAssert(win.activeTabId != nil, "Single window must have an activeTabId")
                        if wasLastTabInWindow {
                            try ptkAssert(win.tabs.count == 1 && win.tabs[0].isStartPage, "Closing last tab in single window must replace with start page")
                        }
                    } else if wasLastTabInWindow {
                        try ptkAssert(!appState.windows.contains(where: { $0.id == win.id }), "Closing last tab in multi-window should close that window")
                    }

                    for sh in siblingHandles {
                        try ptkAssert(engine.activeHandles.contains(sh), "Sibling tab handle in same window must stay active")
                    }
                    for oh in otherWindowHandles {
                        try ptkAssert(engine.activeHandles.contains(oh), "Other window tab handle must stay active")
                    }
                }

                #if SAFARIUM_NATIVE_FRAMEWORK
                // Also verify NativeChromiumEngineAdapter handle + view cleanup on destroyTab
                let nativeAdapter = NativeChromiumEngineAdapter(hostAPI: SafariumHostAPI())
                let hostContainer = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
                let reg1 = nativeAdapter.registerHostTab(browserId: 1, tabId: 101, initialURL: "https://example.com/1")
                let reg2 = nativeAdapter.registerHostTab(browserId: 1, tabId: 102, initialURL: "https://example.com/2")
                hostContainer.addSubview(reg1.view)
                hostContainer.addSubview(reg2.view)
                reg1.view.removeFromSuperview()
                nativeAdapter.destroyTab(reg1.handle)
                try ptkAssert(nativeAdapter.tabId(for: reg1.handle) == nil, "NativeChromiumEngineAdapter must clear handleToTabId on destroyTab")
                try ptkAssert(nativeAdapter.handle(forTabId: 101) == nil, "NativeChromiumEngineAdapter must clear tabIdToHandle on destroyTab")
                try ptkAssert(nativeAdapter.view(for: reg1.handle) == nil, "NativeChromiumEngineAdapter must release anchor view on destroyTab")
                try ptkAssert(nativeAdapter.currentState(for: reg1.handle) == nil, "NativeChromiumEngineAdapter must clear tabStates on destroyTab")
                try ptkAssert(nativeAdapter.tabId(for: reg2.handle) == 102, "Sibling native tab handle must stay registered")
                #endif
            },
            prefix: { sample in
                let tmpDir = makeTempPersistenceDir(tag: "p012_prefix")
                let persistence = PersistenceManager(baseDirectory: tmpDir)
                defer {
                    persistence.flushSync()
                    try? FileManager.default.removeItem(at: tmpDir)
                }
                let engine = ShardP011P012MockEngine()
                engine.simulatePreFixDoCloseWithoutDetach = true
                let settingsStore = SettingsStore(persistence: persistence)
                let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)

                var windowContainers: [UUID: NSView] = [:]
                engine.onPreFixDestroyParentContainer = { [weak appState] parentContainer in
                    guard let appState else { return }
                    if let victim = windowContainers.first(where: { $0.value === parentContainer })?.key {
                        // Pre-fix CEF DoClose returning false with attached hostView invokes
                        // [SafariBrowserWindow performClose:], tearing down the entire window!
                        appState.windows.removeAll { $0.id == victim }
                        windowContainers.removeValue(forKey: victim)
                    }
                }

                for (wIdx, specs) in sample.windowTabSpecs.enumerated() {
                    let firstURL = specs[0].isStartPage ? SafariumURL.startPage : "https://example.com/w\(wIdx)/t0"
                    let win = appState.registerWindow(isPrivate: false, initialURL: firstURL)
                    let container = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
                    windowContainers[win.id] = container
                    if let h0 = win.tabs.first?.engineHandle {
                        engine.attachHandle(h0, to: container)
                    }
                    for (tIdx, spec) in specs.enumerated() where tIdx > 0 {
                        let url = spec.isStartPage ? SafariumURL.startPage : "https://example.com/w\(wIdx)/t\(tIdx)"
                        if let tab = appState.createTab(in: win, urlString: url, select: true), let h = tab.engineHandle {
                            engine.attachHandle(h, to: container)
                        }
                    }
                }

                // Trigger close on the first web tab (with an active engine handle & attached hostView)
                let targetWin = appState.windows[0]
                let webTab = targetWin.tabs.first(where: { $0.engineHandle != nil }) ?? targetWin.tabs[0]
                let closingHandle = webTab.engineHandle
                appState.closeTab(webTab.id, in: targetWin)

                if let closingHandle {
                    try ptkAssert(
                        engine.view(for: closingHandle)?.superview == nil,
                        "Pre-fix DoClose failed to detach hostView before CloseBrowser/DoClose"
                    )
                }
                try ptkAssert(
                    !engine.parentWindowDestroyedByPreFixDoClose,
                    "Pre-fix DoClose destroyed parent NSWindow instead of preserving single window / remaining tabs"
                )
                try ptkAssert(
                    appState.windows.count >= 1,
                    "Pre-fix DoClose closed the last remaining browser window"
                )
            }
        )
    }
}
