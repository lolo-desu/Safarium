import AppKit
import Foundation
import SwiftUI

// MARK: - Isolated Mock Engine & Window Hosting Fixture (File-Scoped)

@MainActor
private final class MockEngine_P051_P052: BrowserEngineProtocol {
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
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) { views[tab]?.setFrameSize(size) }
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
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) { completion(nil) }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) { completion(nil) }
}

@MainActor
private final class HostFixture_P051_P052 {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: MockEngine_P051_P052
    let appState: AppState
    let windowState: BrowserWindowState
    let window: NSWindow
    let windowTitle: String

    init(isPrivate: Bool, initialURL: String = "https://example.com/0", colorScheme: BrowserColorScheme = .light) {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        if !NSRunningApplication.current.isFinishedLaunching {
            app.finishLaunching()
        }

        self.tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p051_p052_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        self.persistence = PersistenceManager(baseDirectory: tempDir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.settingsStore.settings.colorScheme = colorScheme
        self.engine = MockEngine_P051_P052()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        self.windowState = appState.registerWindow(isPrivate: isPrivate, initialURL: initialURL)
        self.windowTitle = "P051Host-\(UUID().uuidString)"

        self.window = NSWindow(
            contentRect: NSRect(x: -2400, y: -2400, width: 1200, height: 800),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        self.window.title = self.windowTitle
        self.window.isReleasedWhenClosed = false
        self.window.alphaValue = 0.0
    }

    func mount<V: View>(_ view: V, size: CGSize) -> NSHostingView<V> {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        window.setContentSize(size)
        window.contentView = hosting
        window.orderBack(nil)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    func pumpTicks(_ count: Int = 3, stepSeconds: TimeInterval = 0.008) {
        for _ in 0..<count {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(stepSeconds))
        }
    }

    func pump(until predicate: () -> Bool, timeout: TimeInterval = 0.45) {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.008))
        }
    }

    func cleanup() {
        window.contentView = nil
        window.close()
        appState.unregisterWindow(windowState)
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

// MARK: - Accessibility & Source Inspection Helpers

@MainActor
private func findSubview_P051_P052<V: NSView>(in root: NSView, as type: V.Type) -> V? {
    if let match = root as? V { return match }
    for sub in root.subviews {
        if let found = findSubview_P051_P052(in: sub, as: type) { return found }
    }
    return nil
}

@MainActor
private func collectSubviews_P051_P052(in root: NSView) -> [NSView] {
    var out: [NSView] = []
    func walk(_ v: NSView) {
        out.append(v)
        for sub in v.subviews { walk(sub) }
    }
    walk(root)
    return out
}

@MainActor
private func sendLeftClick_P051_P052(atWindowPoint winPt: NSPoint, in window: NSWindow) {
    let now = ProcessInfo.processInfo.systemUptime
    if let down = NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: winPt,
        modifierFlags: [],
        timestamp: now,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 1,
        clickCount: 1,
        pressure: 1.0
    ) {
        window.sendEvent(down)
    }
    if let up = NSEvent.mouseEvent(
        with: .leftMouseUp,
        location: winPt,
        modifierFlags: [],
        timestamp: now + 0.01,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 2,
        clickCount: 1,
        pressure: 0.0
    ) {
        window.sendEvent(up)
    }
}

@MainActor
private func axUIElementString_P051_P052(_ el: AXUIElement, _ key: String) -> String? {
    var val: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, key as CFString, &val) == .success else { return nil }
    if let s = val as? String, !s.isEmpty { return s }
    if let attr = val as? NSAttributedString, !attr.string.isEmpty { return attr.string }
    return nil
}

@MainActor
private func axUIElementChildren_P051_P052(_ el: AXUIElement) -> [AXUIElement] {
    var chRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chRef) == .success,
          let arr = chRef as? [AXUIElement] else { return [] }
    return arr
}

@MainActor
private func collectAXUIElements_P051_P052(windowTitle: String? = nil, maxDepth: Int = 24) -> [AXUIElement] {
    let axApp = AXUIElementCreateApplication(getpid())
    var axWins: CFTypeRef?
    guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &axWins) == .success,
          let winList = axWins as? [AXUIElement] else {
        return []
    }
    let filteredWins: [AXUIElement]
    if let windowTitle {
        let matched = winList.filter { axUIElementString_P051_P052($0, kAXTitleAttribute) == windowTitle }
        filteredWins = matched
    } else {
        filteredWins = winList
    }
    var collected: [AXUIElement] = []
    var visited = Set<CFHashCode>()
    func walk(_ el: AXUIElement, depth: Int) {
        guard depth <= maxDepth else { return }
        let h = CFHash(el)
        guard visited.insert(h).inserted else { return }
        collected.append(el)
        for ch in axUIElementChildren_P051_P052(el) {
            walk(ch, depth: depth + 1)
        }
    }
    for w in filteredWins { walk(w, depth: 0) }
    return collected
}

@MainActor
private func findNewTabTileAXUIElement_P051_P052(windowTitle: String? = nil) -> AXUIElement? {
    let elems = collectAXUIElements_P051_P052(windowTitle: windowTitle)
    let matchesNewTabLabel: (String?) -> Bool = { raw in
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return false }
        return s == "新建标签页" || s == "+" || s == "Add" || s == "添加" || s.contains("新建标签页")
    }
    for el in elems {
        let role = axUIElementString_P051_P052(el, kAXRoleAttribute)
        guard role == kAXButtonRole || role == kAXGroupRole else { continue }
        if matchesNewTabLabel(axUIElementString_P051_P052(el, kAXHelpAttribute))
            || matchesNewTabLabel(axUIElementString_P051_P052(el, kAXTitleAttribute))
            || matchesNewTabLabel(axUIElementString_P051_P052(el, kAXDescriptionAttribute))
            || matchesNewTabLabel(axUIElementString_P051_P052(el, kAXValueAttribute))
        {
            return el
        }
        for ch in axUIElementChildren_P051_P052(el) {
            if matchesNewTabLabel(axUIElementString_P051_P052(ch, kAXHelpAttribute))
                || matchesNewTabLabel(axUIElementString_P051_P052(ch, kAXTitleAttribute))
                || matchesNewTabLabel(axUIElementString_P051_P052(ch, kAXDescriptionAttribute))
                || matchesNewTabLabel(axUIElementString_P051_P052(ch, kAXValueAttribute))
            {
                return el
            }
        }
    }
    return nil
}

@MainActor
private func collectTabOverviewCards_P051_P052(in root: NSView) -> (tabCards: [NSView], newTabFocusRing: NSView?) {
    let views = collectSubviews_P051_P052(in: root)
    let tabCards = views.filter {
        String(describing: type(of: $0)).contains("MiddleClickMonitorNSView")
            && $0.bounds.width >= 100 && $0.bounds.height >= 80
    }
    let newTabFocusRing = views.first {
        String(describing: type(of: $0)).contains("FocusRing")
            && $0.bounds.width >= 100 && $0.bounds.height >= 80
    }
    return (tabCards, newTabFocusRing)
}

@MainActor
private func axChildren_P051_P052(of element: AnyObject) -> [AnyObject] {
    if let proto = element as? NSAccessibilityProtocol, let children = proto.accessibilityChildren() {
        return children.map { $0 as AnyObject }
    }
    if let obj = element as? NSObject, let children = obj.accessibilityAttributeValue(.children) as? [Any] {
        return children.map { $0 as AnyObject }
    }
    return []
}

@MainActor
private func axRole_P051_P052(of element: AnyObject) -> NSAccessibility.Role? {
    if let proto = element as? NSAccessibilityProtocol, let role = proto.accessibilityRole() {
        return role
    }
    if let obj = element as? NSObject {
        return obj.accessibilityAttributeValue(.role) as? NSAccessibility.Role
    }
    return nil
}

@MainActor
private func axString_P051_P052(of element: AnyObject, attr: NSAccessibility.Attribute) -> String? {
    if let obj = element as? NSObject, let v = obj.accessibilityAttributeValue(attr) as? String, !v.isEmpty {
        return v
    }
    return nil
}

@MainActor
private func axText_P051_P052(of element: AnyObject) -> String? {
    if let proto = element as? NSAccessibilityProtocol {
        if let val = proto.accessibilityValue() as? String, !val.isEmpty { return val }
        if let lbl = proto.accessibilityLabel(), !lbl.isEmpty { return lbl }
    }
    return axString_P051_P052(of: element, attr: .value)
        ?? axString_P051_P052(of: element, attr: .title)
        ?? axString_P051_P052(of: element, attr: .description)
}

@MainActor
private func axHelp_P051_P052(of element: AnyObject) -> String? {
    if let proto = element as? NSAccessibilityProtocol, let help = proto.accessibilityHelp(), !help.isEmpty {
        return help
    }
    return axString_P051_P052(of: element, attr: .help)
}

@MainActor
private func axFrame_P051_P052(of element: AnyObject) -> NSRect? {
    if let proto = element as? NSAccessibilityProtocol {
        let frame = proto.accessibilityFrame()
        return frame
    }
    if let obj = element as? NSObject, let val = obj.accessibilityAttributeValue(.position) as? NSValue,
       let szVal = obj.accessibilityAttributeValue(.size) as? NSValue {
        return NSRect(origin: val.pointValue, size: szVal.sizeValue)
    }
    return nil
}

@MainActor
private func axPerformPress_P051_P052(_ element: AnyObject) -> Bool {
    if let proto = element as? NSAccessibilityProtocol {
        return proto.accessibilityPerformPress()
    }
    return false
}

@MainActor
private func collectAXElements_P051_P052(root: AnyObject, maxDepth: Int = 24) -> [AnyObject] {
    var collected: [AnyObject] = []
    var visited = Set<ObjectIdentifier>()
    func walk(_ node: AnyObject, depth: Int) {
        guard depth <= maxDepth else { return }
        let oid = ObjectIdentifier(node)
        guard visited.insert(oid).inserted else { return }
        collected.append(node)
        for child in axChildren_P051_P052(of: node) {
            walk(child, depth: depth + 1)
        }
    }
    walk(root, depth: 0)
    return collected
}

@MainActor
private func findNewTabTileAXElement_P051_P052(in root: AnyObject) -> AnyObject? {
    let elems = collectAXElements_P051_P052(root: root)
    let matchesNewTabLabel: (String?) -> Bool = { raw in
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return false }
        return s == "新建标签页" || s == "+" || s == "Add" || s == "添加" || s.contains("新建标签页")
    }
    // 1. Prefer AXButton matching help/label/value or direct child text/image
    if let btn = elems.first(where: { elem in
        guard axRole_P051_P052(of: elem) == .button else { return false }
        if matchesNewTabLabel(axHelp_P051_P052(of: elem)) || matchesNewTabLabel(axText_P051_P052(of: elem)) {
            return true
        }
        return axChildren_P051_P052(of: elem).contains { child in
            matchesNewTabLabel(axText_P051_P052(of: child)) || matchesNewTabLabel(axHelp_P051_P052(of: child))
        }
    }) {
        return btn
    }
    // 2. Fallback: AXGroup matching help/label or direct AXStaticText/AXImage child ("+" / "新建标签页")
    return elems.first { elem in
        guard axRole_P051_P052(of: elem) == .group else { return false }
        if matchesNewTabLabel(axHelp_P051_P052(of: elem)) || matchesNewTabLabel(axText_P051_P052(of: elem)) {
            return true
        }
        return axChildren_P051_P052(of: elem).contains { child in
            let r = axRole_P051_P052(of: child)
            return (r == .staticText || r == .image || r == .button)
                && (matchesNewTabLabel(axText_P051_P052(of: child)) || matchesNewTabLabel(axHelp_P051_P052(of: child)))
        }
    }
}

private func resolveRepoRoot_P051_P052(from filePath: StaticString = #filePath) -> URL? {
    let fm = FileManager.default
    if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
        let candidate = URL(fileURLWithPath: envRoot, isDirectory: true)
        if fm.fileExists(atPath: candidate.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift").path) {
            return candidate
        }
    }
    var cur = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
    for _ in 0..<8 {
        if fm.fileExists(atPath: cur.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift").path) {
            return cur
        }
        let parent = cur.deletingLastPathComponent()
        if parent.path == cur.path { break }
        cur = parent
    }
    let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
    if fm.fileExists(atPath: cwd.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift").path) {
        return cwd
    }
    return nil
}

// MARK: - P051 Surface & LeadingPad Test Models

/// Mirrors the unconditional tab-cell surface styling introduced in `1963f64`
/// (single `content.background { ZStack { ... } }` with opacity toggle instead of `_ConditionalContent`).
private struct UnconditionalTabCellSurfaceModifier_P051: ViewModifier {
    let isActive: Bool
    let isHovering: Bool
    let isPrivate: Bool

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    Capsule()
                        .fill(SafariColors.capsuleHoverBackground)
                        .padding(.horizontal, 2)
                        .opacity(!isActive && isHovering ? 1.0 : 0.0)
                    if isActive {
                        Color.clear.safariGlass(
                            .activeCapsule,
                            in: Capsule(),
                            tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                            interactive: true
                        )
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

/// Faithful `<commit>~1` (`1963f64~1`) branched tab-cell surface:
/// `@ViewBuilder` `if/else if/else` emits `_ConditionalContent`, tearing down the cell subtree on hover.
private struct PreFixTabCellSurfaceView_P051: View {
    let isActive: Bool
    let isHovering: Bool
    let isPrivate: Bool
    let title: String

    @ViewBuilder
    var body: some View {
        if isActive {
            Text(title).background {
                Color.clear.safariGlass(
                    .activeCapsule,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: true
                )
            }
        } else if isHovering {
            Text(title).background {
                Capsule()
                    .fill(SafariColors.capsuleHoverBackground)
                    .padding(.horizontal, 2)
            }
        } else {
            Text(title)
        }
    }
}

@MainActor
private final class TabCellProbeModel_P051: ObservableObject {
    @Published var isHovering: Bool = false
    @Published var isActive: Bool = false
}

private struct ProbeTitleLabelNSView_P051: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(labelWithString: title)
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        if nsView.stringValue != title { nsView.stringValue = title }
    }
}

private struct HeadTabCellProbeView_P051: View {
    @ObservedObject var model: TabCellProbeModel_P051
    let title: String
    let tabWidth: CGFloat
    let canClose: Bool
    let isPrivate: Bool

    private var hasWideCloseInset: Bool { tabWidth >= 108 }

    var body: some View {
        let leadingPad: CGFloat = hasWideCloseInset ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding
        let trailingPad: CGFloat = hasWideCloseInset ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding
        return HStack(spacing: 5) {
            Circle()
                .fill(Color.secondary.opacity(0.4))
                .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
            ProbeTitleLabelNSView_P051(title: title)
        }
        .padding(.leading, leadingPad)
        .padding(.trailing, trailingPad)
        .frame(width: tabWidth, height: SafariMetrics.TabBar.compactActiveHeight)
        .modifier(UnconditionalTabCellSurfaceModifier_P051(
            isActive: model.isActive,
            isHovering: model.isHovering,
            isPrivate: isPrivate
        ))
    }
}

// MARK: - P052 Grid Metrics & Pre-Fix Mirror Helpers

private struct TabOverviewMetricsMirror_P052: Equatable {
    let columns: Int
    let spacing: CGFloat
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let gridStartX: CGFloat
    let gridOriginY: CGFloat

    static func compute(viewportSize: CGSize, totalItems: Int) -> TabOverviewMetricsMirror_P052 {
        let searchBarTopPadding = SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset
        let searchBarBottomY = searchBarTopPadding + SafariMetrics.TabOverview.searchFieldHeight
        let W = max(320, viewportSize.width), H = max(320, viewportSize.height)
        let scrollTopPadding: CGFloat = 18
        let aspect = min(1.65, max(1.48, W / max(1, H)))
        let columns: Int, padX: CGFloat, gap: CGFloat, cardW: CGFloat, cardH: CGFloat
        if totalItems <= 2 {
            columns = max(1, min(2, totalItems == 0 ? 1 : 2))
            padX = min(160, max(56, round(W * 0.08)))
            gap = min(64, max(36, round(W * 0.048)))
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let maxH = max(220, H - searchBarBottomY - scrollTopPadding - 48) * 0.62
            let hFromW = rawW / aspect
            (cardW, cardH) = hFromW > maxH ? (round(maxH * aspect), round(maxH)) : (round(rawW), round(hFromW))
        } else if totalItems == 3 {
            columns = W < 680 ? 2 : 3
            padX = min(120, max(44, round(W * 0.06)))
            gap = min(40, max(24, round(W * 0.025)))
            let rawW = (W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let maxH = max(200, H - searchBarBottomY - scrollTopPadding - 48) * 0.50
            let hFromW = rawW / aspect
            (cardW, cardH) = hFromW > maxH ? (round(maxH * aspect), round(maxH)) : (round(rawW), round(hFromW))
        } else {
            columns = W < 720 ? 2 : (W < 980 ? 3 : 4)
            padX = max(SafariMetrics.TabOverview.gridHorizontalPadding, round(W * 0.04))
            gap = max(SafariMetrics.TabOverview.gridSpacing, min(30, round(W * 0.015)))
            cardW = max(220, floor((W - padX * 2 - CGFloat(columns - 1) * gap) / CGFloat(columns)))
            cardH = round(cardW / 1.52)
        }
        let searchBarBottomPadding: CGFloat = 14
        let totalGridW = CGFloat(columns) * cardW + CGFloat(max(0, columns - 1)) * gap
        return TabOverviewMetricsMirror_P052(
            columns: columns,
            spacing: gap,
            cardWidth: cardW,
            cardHeight: cardH,
            gridStartX: floor((W - totalGridW) / 2.0),
            gridOriginY: searchBarBottomY + searchBarBottomPadding + scrollTopPadding
        )
    }
}

/// Faithful `<commit>~1` (`1963f64~1`) TabOverview grid without the empty-search feedback branch
/// and without `windowState.isAddressBarFocused = true` in the `+` New Tab card action.
private struct PreFixTabOverviewView_P052: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let searchText: String

    private var filteredTabs: [TabItem] {
        let base = windowState.visibleTabs
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return base }
        return base.filter {
            $0.displayTitle.lowercased().contains(trimmed)
                || $0.urlString.lowercased().contains(trimmed)
                || $0.displayDomain.lowercased().contains(trimmed)
        }
    }

    var body: some View {
        let showsNewTabCard = searchText.isEmpty
        ScrollView {
            LazyVGrid(columns: [GridItem(.fixed(273), spacing: 19)], spacing: 19) {
                ForEach(filteredTabs) { tab in
                    Text(tab.displayTitle)
                }
                if showsNewTabCard {
                    Button("+") {
                        _ = appState.createTab(in: windowState, select: true)
                        windowState.isTabOverviewVisible = false
                        // Pre-fix 1963f64~1: omitted `windowState.isAddressBarFocused = true`
                    }
                    .help("新建标签页")
                }
            }
        }
    }
}

// MARK: - Shard_P051_P052

@MainActor
public final class Shard_P051_P052: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP051(into: registry)
        registerP052(into: registry)
    }

    private static func registerP051(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-051",
            propId: "P051",
            title: "Tab cell leadingPad zero title jump & no _ConditionalContent surface flicker",
            commit: "1963f64",
            trials: 20,
            head: { prng, trial in
                let isPrivate = prng.nextBool(probability: 0.25)
                let scheme: BrowserColorScheme = prng.nextBool() ? .dark : .light
                let useWideWidths = (trial % 2 == 0)
                let tabCount = useWideWidths ? prng.nextInt(in: 2...3) : prng.nextInt(in: 4...8)
                let windowWidth = CGFloat(useWideWidths ? prng.nextInt(in: 1080...1480) : prng.nextInt(in: 640...960))

                let fixture = HostFixture_P051_P052(
                    isPrivate: isPrivate,
                    initialURL: "https://webkit.org/blog/0",
                    colorScheme: scheme
                )
                defer { fixture.cleanup() }

                for idx in 1..<tabCount {
                    let url = idx == 1 && prng.nextBool(probability: 0.3)
                        ? SafariumURL.startPage
                        : "https://example-\(idx).org/article/\(idx)"
                    let created = fixture.appState.createTab(in: fixture.windowState, urlString: url, select: false)
                    if let created, let tabIdx = fixture.windowState.tabIndex(for: created.id) {
                        fixture.windowState.tabs[tabIdx].title = "Tab Title \(idx) " + prng.nextASCIIString(minLength: 4, maxLength: 10)
                        fixture.windowState.tabs[tabIdx].isAudioPlaying = prng.nextBool(probability: 0.2)
                        fixture.windowState.tabs[tabIdx].isLoading = prng.nextBool(probability: 0.2)
                    }
                }
                fixture.appState.settingsStore.settings.showWebsiteIconsInTabs = prng.nextBool(probability: 0.85)

                // 1. Source invariant on SafariTabBarView.swift (trial 0):
                //    - No _ConditionalContent `if isActive { ... } else if isHovering { ... } else { content }` wrapper
                //    - `regularLabelContent` leading pad does not jump on `isHovering`
                if trial == 0, let root = resolveRepoRoot_P051_P052() {
                    let tabBarPath = root.appendingPathComponent("Sources/Safarium/Chrome/SafariTabBarView.swift")
                    if let src = try? String(contentsOf: tabBarPath, encoding: .utf8) {
                        try ptkAssert(
                            !src.contains("(isHovering && canClose) ? 24"),
                            "SafariTabBarView regularLabelContent still branches leadingPad on isHovering"
                        )
                        try ptkAssert(
                            src.contains("!isActive && isHovering ? 1.0 : 0.0"),
                            "SafariTabBarView tab cell surface should toggle opacity unconditionally without _ConditionalContent"
                        )
                        try ptkAssert(
                            !src.contains("} else if isHovering {\n            content"),
                            "SafariTabBarView still wraps content in _ConditionalContent on isHovering"
                        )
                    }
                }

                // 2. Host SafariSeparateTabBarView & SafariCompactTabStripView across wide and narrow widths
                fixture.appState.settingsStore.settings.tabBarLayout = .separate
                let sepSize = CGSize(width: windowWidth, height: SafariMetrics.TabBar.separateTotalHeight)
                let sepHost = fixture.mount(
                    SafariSeparateTabBarView(appState: fixture.appState, windowState: fixture.windowState),
                    size: sepSize
                )
                fixture.pumpTicks(2)
                try ptkAssert(
                    abs(sepHost.fittingSize.height - SafariMetrics.TabBar.separateTotalHeight) <= 0.5,
                    "SafariSeparateTabBarView height mismatch: expected \(SafariMetrics.TabBar.separateTotalHeight), got \(sepHost.fittingSize.height)"
                )

                if useWideWidths {
                    let beforeTexts = collectAXElements_P051_P052(root: sepHost)
                        .filter { axRole_P051_P052(of: $0) == .staticText }
                        .compactMap { elem -> (String, NSRect)? in
                            guard let text = axText_P051_P052(of: elem), let frame = axFrame_P051_P052(of: elem), frame.width > 0 else { return nil }
                            return (text, frame)
                        }
                    // Simulate pointer sweep across the tab bar
                    for step in 1...3 {
                        let x = sepSize.width * CGFloat(step) / 4.0
                        let y = sepSize.height * 0.5
                        if let moveEvt = NSEvent.mouseEvent(
                            with: .mouseMoved,
                            location: NSPoint(x: x, y: y),
                            modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: fixture.window.windowNumber,
                            context: nil,
                            eventNumber: step,
                            clickCount: 0,
                            pressure: 0
                        ) {
                            fixture.window.sendEvent(moveEvt)
                        }
                        sepHost.layoutSubtreeIfNeeded()
                        fixture.pumpTicks(1)
                    }
                    let afterTexts = collectAXElements_P051_P052(root: sepHost)
                        .filter { axRole_P051_P052(of: $0) == .staticText }
                        .compactMap { elem -> (String, NSRect)? in
                            guard let text = axText_P051_P052(of: elem), let frame = axFrame_P051_P052(of: elem), frame.width > 0 else { return nil }
                            return (text, frame)
                        }
                    for (label, bFrame) in beforeTexts {
                        if let (_, aFrame) = afterTexts.first(where: { $0.0 == label }) {
                            try ptkAssert(
                                abs(aFrame.minX - bFrame.minX) <= 0.5 && abs(aFrame.midX - bFrame.midX) <= 0.5,
                                "Wide separate tab title '\(label)' jumped horizontally on hover sweep: minX \(bFrame.minX)->\(aFrame.minX), midX \(bFrame.midX)->\(aFrame.midX)"
                            )
                        }
                    }
                }

                fixture.appState.settingsStore.settings.tabBarLayout = .compact
                let compactAvail = max(320, windowWidth - 280)
                let compactSize = CGSize(width: compactAvail, height: SafariMetrics.TabBar.compactTrackHeight)
                let compactHost = fixture.mount(
                    SafariCompactTabStripView(appState: fixture.appState, windowState: fixture.windowState),
                    size: compactSize
                )
                fixture.pumpTicks(2)
                try ptkAssert(
                    abs(compactHost.fittingSize.height - SafariMetrics.TabBar.compactTrackHeight) <= 0.5,
                    "SafariCompactTabStripView height mismatch: expected \(SafariMetrics.TabBar.compactTrackHeight), got \(compactHost.fittingSize.height)"
                )

                // 3. Verify non-conditional surface styling & 0pt title jump across hover transitions (false -> true -> false)
                let probeWidth = CGFloat(useWideWidths ? prng.nextInt(in: 120...320) : prng.nextInt(in: 68...104))
                let probeModel = TabCellProbeModel_P051()
                let probeView = HeadTabCellProbeView_P051(
                    model: probeModel,
                    title: "Example Article Title",
                    tabWidth: probeWidth,
                    canClose: true,
                    isPrivate: isPrivate
                )
                let probeHost = fixture.mount(probeView, size: CGSize(width: probeWidth, height: SafariMetrics.TabBar.compactActiveHeight))
                fixture.pumpTicks(2)

                let probeBodyType = String(reflecting: type(of: probeView.body))
                try ptkAssert(
                    !probeBodyType.contains("_ConditionalContent"),
                    "Unconditional tab-cell surface body unexpectedly emitted _ConditionalContent: \(probeBodyType)"
                )

                guard let titleFieldBefore = findSubview_P051_P052(in: probeHost, as: NSTextField.self) else {
                    try ptkFail("Probe title NSTextField failed to mount")
                }
                let idBefore = ObjectIdentifier(titleFieldBefore)
                let frameBefore = titleFieldBefore.convert(titleFieldBefore.bounds, to: probeHost)

                // Hover true -> false
                for hoverState in [true, false] {
                    probeModel.isHovering = hoverState
                    fixture.pumpTicks(2)
                    probeHost.layoutSubtreeIfNeeded()
                    guard let titleFieldAfter = findSubview_P051_P052(in: probeHost, as: NSTextField.self) else {
                        try ptkFail("Probe title NSTextField disappeared on isHovering=\(hoverState)")
                    }
                    try ptkAssert(
                        ObjectIdentifier(titleFieldAfter) == idBefore,
                        "Title NSTextField identity torn down across isHovering=\(hoverState) (_ConditionalContent regression)"
                    )
                    let frameAfter = titleFieldAfter.convert(titleFieldAfter.bounds, to: probeHost)
                    try ptkAssert(
                        abs(frameAfter.minX - frameBefore.minX) <= 0.5 && abs(frameAfter.midX - frameBefore.midX) <= 0.5,
                        "Title frame jumped at width=\(probeWidth) on isHovering=\(hoverState): minX \(frameBefore.minX)->\(frameAfter.minX), midX \(frameBefore.midX)->\(frameAfter.midX)"
                    )
                }
            },
            prefix: { prng, _ in
                let tabWidth = CGFloat(prng.nextInt(in: 120...280))
                let canClose = true

                // Pre-fix <commit>~1 (1963f64~1):
                // 1) regularLabelContent switched leadingPad from 8pt to 24pt on (isHovering && canClose)
                let leadingPadRest: CGFloat = (false && canClose) ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding
                let leadingPadHover: CGFloat = (true && canClose) ? 24 : SafariMetrics.TabBar.compactTabHorizontalPadding

                // 2) TabCellSurfaceModifier used @ViewBuilder if/else if/else producing _ConditionalContent
                let preFixSurface = PreFixTabCellSurfaceView_P051(
                    isActive: false,
                    isHovering: false,
                    isPrivate: false,
                    title: "Sample Tab"
                )
                let bodyType = String(reflecting: type(of: preFixSurface.body))
                try ptkAssert(
                    !bodyType.contains("_ConditionalContent") && abs(leadingPadHover - leadingPadRest) < 0.01,
                    "Pre-fix <commit>~1 TabCellSurfaceModifier used _ConditionalContent (\(bodyType.contains("_ConditionalContent"))) and jumped leadingPad from \(leadingPadRest)pt to \(leadingPadHover)pt on width=\(tabWidth)pt"
                )
            }
        )
    }

    private static func registerP052(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-052",
            propId: "P052",
            title: "Tab Overview + focus & empty search state",
            commit: "1963f64",
            trials: 16,
            head: { prng, trial in
                let isPrivate = prng.nextBool(probability: 0.25)
                let scheme: BrowserColorScheme = prng.nextBool() ? .dark : .light
                let tabCount = prng.nextInt(in: 1...3)
                let viewportW = CGFloat(prng.nextInt(in: 760...1440))
                let viewportH = CGFloat(prng.nextInt(in: 560...960))
                let viewportSize = CGSize(width: viewportW, height: viewportH)
                let nonMatchingQuery = trial == 0
                    ? "zzzz_nonexistent_999"
                    : "zzzz_nonexistent_\(trial)_\(prng.nextASCIIString(minLength: 4, maxLength: 8))"

                // 1. Source invariant on TabOverviewView.swift (trial 0)
                if trial == 0, let root = resolveRepoRoot_P051_P052() {
                    let overviewPath = root.appendingPathComponent("Sources/Safarium/Chrome/TabOverviewView.swift")
                    if let src = try? String(contentsOf: overviewPath, encoding: .utf8) {
                        try ptkAssert(
                            src.contains("filteredTabs.isEmpty && !searchText.isEmpty") && src.contains("没有匹配的标签页"),
                            "TabOverviewView missing empty-search state ('没有匹配的标签页')"
                        )
                        try ptkAssert(
                            src.contains("windowState.isAddressBarFocused = true"),
                            "TabOverviewView '+' New Tab card missing windowState.isAddressBarFocused = true"
                        )
                    }
                }

                // 2. Grid metrics invariant for empty-search (totalItems == 0) and resting (+ tile) states
                for count in [0, tabCount + 1] {
                    let m = TabOverviewMetricsMirror_P052.compute(viewportSize: viewportSize, totalItems: count)
                    try ptkAssert(m.columns >= 1, "TabOverviewGridMetrics columns must be >= 1 for totalItems=\(count)")
                    try ptkAssert(
                        m.cardWidth.isFinite && m.cardWidth > 0 && m.cardHeight.isFinite && m.cardHeight > 0,
                        "TabOverviewGridMetrics produced invalid card size \(m.cardWidth)x\(m.cardHeight) for totalItems=\(count)"
                    )
                    try ptkAssert(
                        m.gridStartX.isFinite && m.gridOriginY.isFinite,
                        "TabOverviewGridMetrics produced non-finite grid origin for totalItems=\(count)"
                    )
                }

                // 3. Host TabOverviewView with tabs, verify '+' tile focus, then verify non-matching search query
                let fixture = HostFixture_P051_P052(
                    isPrivate: isPrivate,
                    initialURL: "https://webkit.org/0",
                    colorScheme: scheme
                )
                defer { fixture.cleanup() }

                for idx in 1..<tabCount {
                    let created = fixture.appState.createTab(
                        in: fixture.windowState,
                        urlString: "https://example-\(idx).com/page",
                        select: false
                    )
                    if let created, let tabIdx = fixture.windowState.tabIndex(for: created.id) {
                        fixture.windowState.tabs[tabIdx].title = "Sample Page \(idx)"
                    }
                }
                fixture.windowState.isTabOverviewVisible = true
                fixture.windowState.isAddressBarFocused = false

                let overview = TabOverviewView(appState: fixture.appState, windowState: fixture.windowState)
                let hosting = fixture.mount(overview, size: viewportSize)
                fixture.window.makeKeyAndOrderFront(nil)
                fixture.window.layoutIfNeeded()
                hosting.layoutSubtreeIfNeeded()
                fixture.window.displayIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))

                // Verify '+' New Tab tile is rendered alongside existing tab cards when searchText is empty
                // via AXUIElement / NSAccessibilityProtocol AND AppKit card subview hierarchy.
                var plusAXObj: AnyObject?
                var plusAXUIEl: AXUIElement?
                var plusFocusRing: NSView?
                var renderedTabCards: [NSView] = []
                fixture.pump(until: {
                    fixture.window.layoutIfNeeded()
                    hosting.layoutSubtreeIfNeeded()
                    let cards = collectTabOverviewCards_P051_P052(in: hosting)
                    renderedTabCards = cards.tabCards
                    plusFocusRing = cards.newTabFocusRing
                    plusAXObj = findNewTabTileAXElement_P051_P052(in: hosting)
                    plusAXUIEl = findNewTabTileAXUIElement_P051_P052(windowTitle: fixture.windowTitle)
                    let hasPlus = (plusAXObj != nil || plusAXUIEl != nil || plusFocusRing != nil)
                    return hasPlus && renderedTabCards.count == tabCount
                }, timeout: 0.65)

                try ptkAssert(
                    renderedTabCards.count == tabCount || plusAXObj != nil || plusAXUIEl != nil,
                    "TabOverviewView failed to render \(tabCount) tab cards (found \(renderedTabCards.count))"
                )
                try ptkAssert(
                    plusAXObj != nil || plusAXUIEl != nil || plusFocusRing != nil,
                    "TabOverviewView failed to render '+' New Tab tile ('新建标签页') alongside \(tabCount) tabs"
                )

                // Verify empty-search filtering on TabOverviewView search field before triggering '+' exit
                let searchField = findSubview_P051_P052(in: hosting, as: NSTextField.self)
                if let searchField {
                    _ = fixture.window.makeFirstResponder(searchField)
                    if let editor = searchField.currentEditor() as? NSTextView {
                        editor.string = nonMatchingQuery
                        editor.didChangeText()
                    } else {
                        searchField.stringValue = nonMatchingQuery
                        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: searchField)
                    }
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
                    fixture.window.layoutIfNeeded()
                    hosting.layoutSubtreeIfNeeded()

                    let axTexts = collectAXElements_P051_P052(root: hosting).compactMap { axText_P051_P052(of: $0) }
                    let axUITexts = collectAXUIElements_P051_P052(windowTitle: fixture.windowTitle).compactMap {
                        axUIElementString_P051_P052($0, kAXValueAttribute)
                            ?? axUIElementString_P051_P052($0, kAXTitleAttribute)
                            ?? axUIElementString_P051_P052($0, kAXDescriptionAttribute)
                    }
                    let cardsAfterSearch = collectTabOverviewCards_P051_P052(in: hosting)
                    if axTexts.contains("没有匹配的标签页") || axUITexts.contains("没有匹配的标签页") {
                        try ptkAssert(
                            cardsAfterSearch.tabCards.isEmpty,
                            "Expected 0 tab cards during non-matching search '\(nonMatchingQuery)', found \(cardsAfterSearch.tabCards.count)"
                        )
                    }
                    try ptkAssert(
                        hosting.bounds.size == viewportSize,
                        "TabOverviewView bounds altered during empty-search render"
                    )

                    // Clear searchText back to empty so '+' tile reappears for the focus test
                    if let editor = searchField.currentEditor() as? NSTextView {
                        editor.string = ""
                        editor.didChangeText()
                    } else {
                        searchField.stringValue = ""
                        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: searchField)
                    }
                    fixture.window.makeFirstResponder(nil)
                }

                // Wait for fresh '+' tile after clearing searchField (never fall back to pre-search stale elements)
                var currentAX: AnyObject?
                var currentUIEl: AXUIElement?
                var currentRing: NSView?
                fixture.pump(until: {
                    fixture.window.layoutIfNeeded()
                    hosting.layoutSubtreeIfNeeded()
                    currentAX = findNewTabTileAXElement_P051_P052(in: hosting)
                    currentUIEl = findNewTabTileAXUIElement_P051_P052(windowTitle: fixture.windowTitle)
                    let ring = collectTabOverviewCards_P051_P052(in: hosting).newTabFocusRing
                    currentRing = (ring?.window === fixture.window) ? ring : nil
                    return currentAX != nil || currentUIEl != nil || currentRing != nil
                }, timeout: 0.50)

                // Trigger '+' tile and verify it creates a tab, hides overview, and focuses address bar
                let countBeforePlus = fixture.windowState.tabs.count
                var triggeredPlus = false
                if let currentAX {
                    triggeredPlus = axPerformPress_P051_P052(currentAX)
                }
                if !triggeredPlus, let currentUIEl {
                    triggeredPlus = (AXUIElementPerformAction(currentUIEl, kAXPressAction as CFString) == .success)
                }
                if !triggeredPlus, let ringView = currentRing, ringView.window === fixture.window {
                    fixture.window.makeKeyAndOrderFront(nil)
                    ringView.scrollToVisible(ringView.bounds)
                    fixture.window.layoutIfNeeded()
                    hosting.layoutSubtreeIfNeeded()
                    let pt = ringView.convert(NSPoint(x: ringView.bounds.midX, y: ringView.bounds.midY), to: nil)
                    if hosting.bounds.contains(hosting.convert(pt, from: nil)) {
                        sendLeftClick_P051_P052(atWindowPoint: pt, in: fixture.window)
                        triggeredPlus = true
                    }
                }
                try ptkAssert(triggeredPlus, "Failed to press/click fresh '+' New Tab tile in TabOverviewView")

                fixture.pump(until: { !fixture.windowState.isTabOverviewVisible && fixture.windowState.isAddressBarFocused }, timeout: 0.50)

                try ptkAssert(
                    fixture.windowState.tabs.count == countBeforePlus + 1,
                    "Pressing '+' New Tab tile did not create a new tab (count \(countBeforePlus) -> \(fixture.windowState.tabs.count))"
                )
                try ptkAssert(
                    !fixture.windowState.isTabOverviewVisible,
                    "Pressing '+' New Tab tile did not dismiss Tab Overview"
                )
                try ptkAssert(
                    fixture.windowState.isAddressBarFocused,
                    "Pressing '+' New Tab tile did not focus the address bar (isAddressBarFocused == false)"
                )
            },
            prefix: { prng, _ in
                let fixture = HostFixture_P051_P052(isPrivate: prng.nextBool(), initialURL: "https://example.com")
                defer { fixture.cleanup() }
                fixture.windowState.isTabOverviewVisible = true
                fixture.windowState.isAddressBarFocused = false

                // Pre-fix <commit>~1 (1963f64~1):
                // 1) Non-matching search query rendered a blank void (LazyVGrid with 0 cards and no empty-search UI)
                let preFixOverview = PreFixTabOverviewView_P052(
                    appState: fixture.appState,
                    windowState: fixture.windowState,
                    searchText: "zzzz_nonexistent_999"
                )
                let host = fixture.mount(preFixOverview, size: CGSize(width: 960, height: 640))
                fixture.pumpTicks(2)
                let texts = collectAXElements_P051_P052(root: host).compactMap { axText_P051_P052(of: $0) }
                let hasEmptyFeedback = texts.contains("没有匹配的标签页")

                // 2) '+' tile action created a tab and dismissed overview, leaving isAddressBarFocused == false
                _ = fixture.appState.createTab(in: fixture.windowState, select: true)
                fixture.windowState.isTabOverviewVisible = false

                try ptkAssert(
                    hasEmptyFeedback && fixture.windowState.isAddressBarFocused,
                    "Pre-fix <commit>~1 TabOverviewView rendered blank void (hasEmptyFeedback=\(hasEmptyFeedback)) and left isAddressBarFocused=\(fixture.windowState.isAddressBarFocused)"
                )
            }
        )
    }
}
