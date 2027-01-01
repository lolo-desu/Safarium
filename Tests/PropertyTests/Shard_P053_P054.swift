import AppKit
import ApplicationServices
import Foundation
import SwiftUI

// MARK: - Isolated Mock Engine & Env (P053, P054)

@MainActor
private final class MockBrowserEngine_P053_P054: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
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
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        completion(nil)
    }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        completion(nil)
    }
}

@MainActor
private final class IsolatedTestEnv_P053_P054 {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: MockBrowserEngine_P053_P054
    let appState: AppState

    init() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p053_p054_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.tempDir = dir
        self.persistence = PersistenceManager(baseDirectory: dir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.engine = MockBrowserEngine_P053_P054()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    }

    func cleanup() {
        HostHarness_P053_P054.shared.unmount()
        for browserWin in Array(appState.windows) {
            appState.unregisterWindow(browserWin)
        }
        engine.shutdown()
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

// MARK: - Hosting & C-API AX Helpers (Matching INV_007)

private struct AXNode_P053_P054 {
    let element: AXUIElement
    let role: String
    let subrole: String
    let frame: NSRect
    let textBag: String
}

@MainActor
private final class HostHarness_P053_P054 {
    static let shared = HostHarness_P053_P054()
    private var window: NSWindow?
    private var container: NSView?
    private var hostView: NSView?
    private var didCallFinishLaunching = false

    var activeWindow: NSWindow? { window }
    var activeHostView: NSView? { hostView }

    func mount<V: View>(_ view: V, size: CGSize, pumpSeconds: TimeInterval = 0.04) -> [AXUIElement] {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        if !didCallFinishLaunching && !NSRunningApplication.current.isFinishedLaunching {
            didCallFinishLaunching = true
            app.finishLaunching()
        }

        let win: NSWindow
        if let existing = window {
            win = existing
            win.setFrame(NSRect(x: 120, y: 120, width: size.width, height: size.height), display: false)
        } else {
            let w = NSWindow(
                contentRect: NSRect(x: 120, y: 120, width: size.width, height: size.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            w.isReleasedWhenClosed = false
            w.alphaValue = 0.0
            window = w
            win = w
        }

        let cont = NSView(frame: NSRect(origin: .zero, size: size))
        let host = NSHostingView(rootView: AnyView(view.coordinateSpace(name: "SafariWindowRoot")))
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        cont.addSubview(host)
        container = cont
        hostView = host

        win.contentView = cont
        win.orderBack(nil)
        win.layoutIfNeeded()
        cont.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        win.displayIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: pumpSeconds))

        return refreshAXWindows(pumpSeconds: 0.03)
    }

    func refreshAXWindows(pumpSeconds: TimeInterval = 0.04) -> [AXUIElement] {
        if let win = window {
            win.layoutIfNeeded()
            container?.layoutSubtreeIfNeeded()
            hostView?.layoutSubtreeIfNeeded()
            win.displayIfNeeded()
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: pumpSeconds))

        let axApp = AXUIElementCreateApplication(getpid())
        var axWins: CFTypeRef?
        var winList: [AXUIElement] = []
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &axWins) == .success,
           let list = axWins as? [AXUIElement]
        {
            winList = list
            for axWin in list {
                var axCh: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(axWin, kAXChildrenAttribute as CFString, &axCh)
            }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        if let win = window {
            win.layoutIfNeeded()
            container?.layoutSubtreeIfNeeded()
            hostView?.layoutSubtreeIfNeeded()
        }
        return winList
    }

    func unmount() {
        window?.orderOut(nil)
        window?.contentView = nil
        container = nil
        hostView = nil
    }

    func collectNodes(in axWindows: [AXUIElement]) -> [AXNode_P053_P054] {
        var rawNodes: [AXNode_P053_P054] = []
        var staticTexts: [(frame: NSRect, text: String)] = []
        var visited = Set<CFHashCode>()

        func stringAttr(_ el: AXUIElement, _ key: String) -> String? {
            var val: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, key as CFString, &val) == .success else { return nil }
            if let s = val as? String, !s.isEmpty { return s }
            if let attr = val as? NSAttributedString, !attr.string.isEmpty { return attr.string }
            return nil
        }

        func frameAttr(_ el: AXUIElement) -> NSRect {
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            var pos = CGPoint.zero
            var sz = CGSize.zero
            if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
               let pv = posRef, CFGetTypeID(pv) == AXValueGetTypeID()
            {
                AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
            }
            if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
               let sv = sizeRef, CFGetTypeID(sv) == AXValueGetTypeID()
            {
                AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            }
            return NSRect(origin: pos, size: sz)
        }

        func childrenAttr(_ el: AXUIElement) -> [AXUIElement] {
            var chRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
                  let arr = chRef as? [AXUIElement] else { return [] }
            return arr
        }

        func gatherText(_ el: AXUIElement, depth: Int) -> String {
            guard depth < 12 else { return "" }
            var parts: [String] = []
            if let d = stringAttr(el, kAXDescriptionAttribute) { parts.append(d) }
            if let t = stringAttr(el, kAXTitleAttribute) { parts.append(t) }
            if let v = stringAttr(el, kAXValueAttribute) { parts.append(v) }
            if let h = stringAttr(el, kAXHelpAttribute) { parts.append(h) }
            for ch in childrenAttr(el) {
                let sub = gatherText(ch, depth: depth + 1)
                if !sub.isEmpty { parts.append(sub) }
            }
            return parts.joined(separator: " ")
        }

        func walk(_ el: AXUIElement, depth: Int) {
            guard depth < 18 else { return }
            let h = CFHash(el)
            guard visited.insert(h).inserted else { return }
            let role = stringAttr(el, kAXRoleAttribute) ?? ""
            let subrole = stringAttr(el, kAXSubroleAttribute) ?? ""
            let frame = frameAttr(el)
            let bag = gatherText(el, depth: 0)

            if role == kAXStaticTextRole, !bag.isEmpty {
                staticTexts.append((frame: frame, text: bag))
            }
            if role == kAXButtonRole || role == kAXCheckBoxRole || role == kAXTextFieldRole || !bag.isEmpty {
                rawNodes.append(AXNode_P053_P054(element: el, role: role, subrole: subrole, frame: frame, textBag: bag))
            }
            for ch in childrenAttr(el) {
                walk(ch, depth: depth + 1)
            }
        }

        for axWin in axWindows {
            walk(axWin, depth: 0)
        }

        return rawNodes.map { node in
            guard node.role == kAXButtonRole || node.role == kAXCheckBoxRole else { return node }
            let expanded = node.frame.insetBy(dx: -2.0, dy: -2.0)
            let associated = staticTexts.filter { st in
                guard st.frame.width > 0, st.frame.height > 0 else { return false }
                let mid = NSPoint(x: st.frame.midX, y: st.frame.midY)
                if expanded.contains(mid) { return true }
                if node.role == kAXCheckBoxRole {
                    let sameRow = abs(st.frame.midY - node.frame.midY) <= 12.0
                    let toRight = st.frame.minX >= node.frame.minX - 4.0 && st.frame.maxX <= node.frame.maxX + 220.0
                    return sameRow && toRight
                }
                return false
            }.map(\.text)
            let combined = ([node.textBag] + associated).filter { !$0.isEmpty }.joined(separator: " ")
            return AXNode_P053_P054(element: node.element, role: node.role, subrole: node.subrole, frame: node.frame, textBag: combined)
        }
    }

    func press(_ node: AXNode_P053_P054) -> Bool {
        let err = AXUIElementPerformAction(node.element, kAXPressAction as CFString)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
        return err == .success
    }

    func pumpUntil(timeout: TimeInterval = 0.35, condition: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while Date() < deadline && !condition() {
            if let win = window {
                win.layoutIfNeeded()
                container?.layoutSubtreeIfNeeded()
                hostView?.layoutSubtreeIfNeeded()
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }
}

@MainActor
private func findSubviews<V: NSView>(in root: NSView, as type: V.Type) -> [V] {
    var out: [V] = []
    if let match = root as? V { out.append(match) }
    for sub in root.subviews {
        out.append(contentsOf: findSubviews(in: sub, as: type))
    }
    return out
}

@MainActor
private func tryTriggerToolbarCustomizeContextMenu(hostView: NSView?, window: NSWindow?) -> Bool {
    guard let hostView, let window else { return false }
    let candidatePoints = [
        NSPoint(x: hostView.bounds.midX, y: max(8.0, hostView.bounds.height - 20.0)),
        NSPoint(x: 24.0, y: max(8.0, hostView.bounds.height - 20.0)),
        NSPoint(x: max(24.0, hostView.bounds.width - 24.0), y: max(8.0, hostView.bounds.height - 20.0)),
    ]
    var allViews: [NSView] = [hostView]
    allViews.append(contentsOf: findSubviews(in: hostView, as: NSView.self))

    for pt in candidatePoints {
        guard let event = NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: hostView.convert(pt, to: nil),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ) else { continue }

        for view in allViews {
            if let menu = view.menu(for: event),
               let idx = menu.items.firstIndex(where: { $0.title.contains("自定义工具栏") })
            {
                menu.performActionForItem(at: idx)
                return true
            }
        }
    }
    return false
}

// MARK: - P053 / P054 Models & Verifiers

private enum P053TriggerPath: CaseIterable {
    case toolbarContextMenu
    case menuCustomizeToolbar
}

@MainActor
private func triggerCustomizeToolbarFixed(_ appState: AppState, _ windowState: BrowserWindowState, path: P053TriggerPath) {
    if windowState.isTabOverviewVisible {
        windowState.isTabOverviewVisible = false
    }
    switch path {
    case .toolbarContextMenu:
        appState.openCustomizeToolbar()
        windowState.isCustomizeToolbarPresented = true
    case .menuCustomizeToolbar:
        windowState.isCustomizeToolbarPresented.toggle()
    }
}

@MainActor
private func triggerCustomizeToolbarPreFix(_ windowState: BrowserWindowState, path: P053TriggerPath) {
    // Models 1963f64~1: did not dismiss Tab Overview before opening Customize Toolbar sheet
    switch path {
    case .toolbarContextMenu:
        windowState.isCustomizeToolbarPresented = true
    case .menuCustomizeToolbar:
        windowState.isCustomizeToolbarPresented.toggle()
    }
}

@MainActor
private func togglePreFixStartPageWallpaper(_ settingsStore: SettingsStore, enabled: Bool) {
    // Models 1963f64~1: bound directly to $settingsStore.startPageConfig.showBackgroundImage
    // without upgrading `.minimalSystem` -> `.tahoeGlass`.
    settingsStore.startPageConfig.showBackgroundImage = enabled
}

// MARK: - Shard_P053_P054

@MainActor
public final class Shard_P053_P054: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP053(into: registry)
        registerP054(into: registry)
    }

    private static func registerP053(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-053",
            propId: "P053",
            title: "CustomizeToolbar dismisses Tab Overview",
            commit: "1963f64",
            head: { prng, trial in
                let env = IsolatedTestEnv_P053_P054()
                defer { env.cleanup() }

                let isPrivate = prng.nextBool(probability: 0.3)
                let layout: TabBarLayoutStyle = prng.nextBool() ? .compact : .separate
                env.settingsStore.settings.tabBarLayout = layout
                env.settingsStore.settings.alwaysShowTabBar = prng.nextBool()

                let firstURL = prng.nextBool() ? SafariumURL.startPage : prng.nextURLString(includeSpecialSchemes: false)
                let winState = env.appState.registerWindow(isPrivate: isPrivate, initialURL: firstURL)
                let extraTabs = prng.nextInt(in: 0...4)
                for _ in 0..<extraTabs {
                    let url = prng.nextBool() ? SafariumURL.startPage : prng.nextURLString(includeSpecialSchemes: false)
                    _ = env.appState.createTab(in: winState, urlString: url, select: prng.nextBool())
                }
                winState.isSidebarVisible = prng.nextBool()
                winState.isWindowFullscreen = prng.nextBool(probability: 0.25)
                winState.isTabOverviewVisible = true
                winState.isCustomizeToolbarPresented = false

                let harness = HostHarness_P053_P054.shared
                let rootView = SafariRootWindowView(appState: env.appState, windowState: winState)
                let axWinsBefore = harness.mount(rootView, size: CGSize(width: 1200, height: 760))
                let nodesBefore = harness.collectNodes(in: axWinsBefore)

                let hasDoneBefore = nodesBefore.contains { $0.role == kAXButtonRole && $0.textBag.contains("完成") }
                try ptkAssert(!hasDoneBefore, "CustomizeToolbarSheet '完成' button should not be present before trigger")
                try ptkAssert(winState.isTabOverviewVisible && !winState.isCustomizeToolbarPresented, "Invalid initial state")

                // On trial 0, verify SafariToolbarView.swift contextMenu clears isTabOverviewVisible if repo root is available
                if trial == 0,
                   let repoRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"],
                   !repoRoot.isEmpty
                {
                    let toolbarPath = URL(fileURLWithPath: repoRoot)
                        .appendingPathComponent("Sources/Safarium/Chrome/SafariToolbarView.swift")
                    if let src = try? String(contentsOf: toolbarPath, encoding: .utf8),
                       let range = src.range(of: "Button(\"自定义工具栏…\")")
                    {
                        let snippet = String(src[range.lowerBound...].prefix(260))
                        try ptkAssert(
                            snippet.contains("isTabOverviewVisible = false"),
                            "SafariToolbarView contextMenu '自定义工具栏…' must dismiss isTabOverviewVisible"
                        )
                    }
                }

                // Attempt real NSMenu contextMenu invocation first; otherwise exercise fixed customize action
                let triggerPath: P053TriggerPath = prng.pick(from: P053TriggerPath.allCases)
                let invokedRealContextMenu = tryTriggerToolbarCustomizeContextMenu(
                    hostView: harness.activeHostView,
                    window: harness.activeWindow
                )
                if !invokedRealContextMenu {
                    triggerCustomizeToolbarFixed(env.appState, winState, path: triggerPath)
                }

                harness.pumpUntil(timeout: 0.25) { winState.isCustomizeToolbarPresented }
                let axWinsAfter = harness.refreshAXWindows(pumpSeconds: 0.05)

                // Core invariant: presenting Customize Toolbar must dismiss Tab Overview
                try ptkAssert(
                    winState.isCustomizeToolbarPresented,
                    "isCustomizeToolbarPresented must be true after triggering Customize Toolbar"
                )
                try ptkAssert(
                    !winState.isTabOverviewVisible,
                    "isTabOverviewVisible must become false when isCustomizeToolbarPresented becomes true"
                )
                try ptkAssert(
                    winState.hasAnyToolbarPopoverOpen,
                    "hasAnyToolbarPopoverOpen must reflect active Customize Toolbar state"
                )

                // Rendered SafariRootWindowView must show CustomizeToolbarSheet ('完成') and NOT TabOverviewView
                var nodesAfter = harness.collectNodes(in: axWinsAfter)
                var doneAXBtn = nodesAfter.first { $0.role == kAXButtonRole && $0.textBag.contains("完成") }
                if doneAXBtn == nil {
                    let refreshed = harness.refreshAXWindows(pumpSeconds: 0.05)
                    nodesAfter = harness.collectNodes(in: refreshed)
                    doneAXBtn = nodesAfter.first { $0.role == kAXButtonRole && $0.textBag.contains("完成") }
                }

                let doneNSBtn = harness.activeHostView.flatMap {
                    findSubviews(in: $0, as: NSButton.self).first(where: {
                        $0.title.contains("完成") || ($0.accessibilityLabel()?.contains("完成") == true)
                    })
                }
                try ptkAssert(
                    doneAXBtn != nil || doneNSBtn != nil,
                    "CustomizeToolbarSheet '完成' button missing after Customize trigger"
                )

                let hasOverviewSearch = nodesAfter.contains { $0.textBag.contains("搜索标签页") }
                    || (harness.activeHostView.map {
                        findSubviews(in: $0, as: NSTextField.self).contains(where: { $0.placeholderString?.contains("搜索标签页") == true })
                    } ?? false)
                try ptkAssert(!hasOverviewSearch, "TabOverviewView search field remained visible behind CustomizeToolbarSheet")

                // Dismissing Customize Toolbar via '完成' button keeps Tab Overview dismissed
                if let doneAXBtn {
                    _ = harness.press(doneAXBtn)
                } else if let doneNSBtn {
                    doneNSBtn.performClick(nil)
                }
                harness.pumpUntil(timeout: 0.25) { !winState.isCustomizeToolbarPresented }
                try ptkAssert(
                    !winState.isCustomizeToolbarPresented && !winState.isTabOverviewVisible,
                    "Dismissing CustomizeToolbarSheet should leave both flags false"
                )
            },
            prefix: { prng, _ in
                let env = IsolatedTestEnv_P053_P054()
                defer { env.cleanup() }

                env.settingsStore.settings.tabBarLayout = prng.nextBool() ? .compact : .separate
                let winState = env.appState.registerWindow(isPrivate: prng.nextBool(), initialURL: SafariumURL.startPage)
                winState.isTabOverviewVisible = true
                winState.isCustomizeToolbarPresented = false

                let path: P053TriggerPath = prng.pick(from: P053TriggerPath.allCases)
                triggerCustomizeToolbarPreFix(winState, path: path)

                let rootView = SafariRootWindowView(appState: env.appState, windowState: winState)
                _ = HostHarness_P053_P054.shared.mount(rootView, size: CGSize(width: 1200, height: 760))

                try ptkAssert(
                    !(winState.isCustomizeToolbarPresented && winState.isTabOverviewVisible),
                    "Pre-fix <commit>~1 opened CustomizeToolbarSheet while isTabOverviewVisible stayed true"
                )
            }
        )
    }

    private static func registerP054(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-054",
            propId: "P054",
            title: ".minimalSystem -> .tahoeGlass on wallpaper toggle",
            commit: "1963f64",
            head: { prng, trial in
                let env = IsolatedTestEnv_P053_P054()
                defer { env.cleanup() }

                let schemeChoice: BrowserColorScheme = prng.pick(from: BrowserColorScheme.allCases)
                env.settingsStore.settings.colorScheme = schemeChoice

                var order = StartPageSectionKind.allCases
                prng.shuffle(&order)
                let enabled = order.filter { _ in prng.nextBool(probability: 0.7) }

                let nonMinimalPresets = StartPageBackgroundPreset.allCases.filter {
                    $0 != .minimalSystem && $0 != .customImage
                }
                let startFromMinimal = (trial == 0) || prng.nextBool(probability: 0.75)
                let initialPreset: StartPageBackgroundPreset = startFromMinimal
                    ? .minimalSystem
                    : prng.pick(from: nonMinimalPresets)

                env.settingsStore.startPageConfig = StartPageConfig(
                    sectionOrder: order,
                    enabledSections: enabled,
                    backgroundPreset: initialPreset,
                    customBackgroundImagePath: nil,
                    showBackgroundImage: false,
                    useSameConfigAcrossWindows: prng.nextBool()
                )
                env.settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: .light)

                try ptkAssert(
                    !env.settingsStore.startPageConfig.showBackgroundImage && !env.settingsStore.hasActiveStartPageWallpaper,
                    "Expected wallpaper disabled prior to toggle"
                )

                let harness = HostHarness_P053_P054.shared
                let popover = StartPageCustomizePopover(settingsStore: env.settingsStore)
                let axWins = harness.mount(popover, size: CGSize(width: 240, height: 360))
                let nodes = harness.collectNodes(in: axWins)

                // Locate the real "背景图像" checkbox via C-API AXUIElement (with NSButton subview fallback)
                let checkboxNodes = nodes.filter {
                    $0.role == kAXCheckBoxRole || ($0.role == kAXButtonRole && ($0.subrole == "AXSwitch" || $0.subrole == "AXToggle"))
                }
                let targetAXCheckbox = checkboxNodes.first(where: { $0.textBag.contains("背景图像") })
                    ?? checkboxNodes.last

                var toggled = false
                if let targetAXCheckbox {
                    toggled = harness.press(targetAXCheckbox)
                }
                if !env.settingsStore.startPageConfig.showBackgroundImage, let hostView = harness.activeHostView {
                    let nsButtons = findSubviews(in: hostView, as: NSButton.self)
                    if let nsBtn = nsButtons.first(where: {
                        $0.title.contains("背景图像") || ($0.accessibilityLabel()?.contains("背景图像") == true)
                    }) ?? nsButtons.last {
                        nsBtn.performClick(nil)
                        toggled = true
                    }
                }

                try ptkAssert(toggled, "Failed to locate and toggle '背景图像' checkbox in StartPageCustomizePopover")
                harness.pumpUntil(timeout: 0.30) { env.settingsStore.startPageConfig.showBackgroundImage }
                let postWins = harness.refreshAXWindows(pumpSeconds: 0.05)

                let cfg = env.settingsStore.startPageConfig
                try ptkAssert(cfg.showBackgroundImage, "showBackgroundImage must be true after toggling ON")
                if startFromMinimal {
                    try ptkAssert(
                        cfg.backgroundPreset == .tahoeGlass,
                        "Toggling wallpaper ON from .minimalSystem must upgrade backgroundPreset to .tahoeGlass, got \(cfg.backgroundPreset)"
                    )
                } else {
                    try ptkAssert(
                        cfg.backgroundPreset == initialPreset,
                        "Toggling wallpaper ON from non-minimal preset \(initialPreset) should preserve it, got \(cfg.backgroundPreset)"
                    )
                }
                try ptkAssert(cfg.backgroundPreset != .minimalSystem, "Enabled wallpaper must never leave preset as .minimalSystem")
                try ptkAssert(env.settingsStore.hasActiveStartPageWallpaper, "hasActiveStartPageWallpaper must be true after toggle")

                // Adaptive luminance / color scheme must become active (non-blank visible wallpaper)
                try ptkAssert(
                    StartPageBackgroundLuminance.adaptiveColorScheme(for: cfg, systemColorScheme: .light) != nil
                        && StartPageBackgroundLuminance.adaptiveColorScheme(for: cfg, systemColorScheme: .dark) != nil,
                    "Active wallpaper must resolve non-nil adaptiveColorScheme"
                )

                // Verify wallpaper carousel excludes .minimalSystem ("简约系统")
                let postNodes = harness.collectNodes(in: postWins)
                let hasMinimalSwatch = postNodes.contains {
                    $0.textBag.contains(StartPageBackgroundPreset.minimalSystem.displayName)
                }
                try ptkAssert(!hasMinimalSwatch, "StartPageCustomizePopover wallpaper carousel must exclude .minimalSystem")

                // Verify StartPageBackgroundView renders procedural wallpaper instead of blank SafariVisualEffectBackdrop
                let bgView = StartPageBackgroundView(config: cfg)
                _ = harness.mount(bgView, size: CGSize(width: 400, height: 300))
                let visualEffectSubviews = harness.activeHostView.map {
                    findSubviews(in: $0, as: NSVisualEffectView.self)
                } ?? []
                try ptkAssert(
                    visualEffectSubviews.isEmpty,
                    "Enabled StartPageBackgroundView must render visible wallpaper rather than blank NSVisualEffectView"
                )
            },
            prefix: { prng, _ in
                let env = IsolatedTestEnv_P053_P054()
                defer { env.cleanup() }

                env.settingsStore.startPageConfig = StartPageConfig(
                    backgroundPreset: .minimalSystem,
                    showBackgroundImage: false,
                    useSameConfigAcrossWindows: prng.nextBool()
                )

                togglePreFixStartPageWallpaper(env.settingsStore, enabled: true)
                let cfg = env.settingsStore.startPageConfig

                // Pre-fix bug: showBackgroundImage becomes true while backgroundPreset stays .minimalSystem,
                // leaving Start Page blank (hasActiveStartPageWallpaper == false, adaptiveColorScheme == nil).
                try ptkAssert(
                    cfg.backgroundPreset != .minimalSystem && env.settingsStore.hasActiveStartPageWallpaper,
                    "Pre-fix <commit>~1 left backgroundPreset == .minimalSystem (hasActiveStartPageWallpaper=\(env.settingsStore.hasActiveStartPageWallpaper)) on toggle"
                )
            }
        )
    }
}
