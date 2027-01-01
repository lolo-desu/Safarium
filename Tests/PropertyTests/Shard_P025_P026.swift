import AppKit
import ApplicationServices
import Foundation
import SwiftUI

// MARK: - Lightweight In-Memory Browser Engine Mock for Address Bar Tests

@MainActor
private final class MockAddressBarEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    private(set) var isInitialized: Bool = true
    let capabilities = BrowserEngineCapabilities()
    private var tabViews: [BrowserTabHandle: NSView] = [:]
    private var tabStates: [BrowserTabHandle: BrowserNavigationState] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { isInitialized = false }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        let url = initialURL ?? SafariumURL.startPage
        tabViews[handle] = view
        tabStates[handle] = BrowserNavigationState(
            urlString: url,
            title: SafariumURL.isStartPage(url) ? "起始页" : SafariumURL.displayDomain(for: url),
            isHTTPS: url.lowercased().hasPrefix("https://")
        )
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        tabViews.removeValue(forKey: tab)
        tabStates.removeValue(forKey: tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? { tabViews[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) { tabViews[tab]?.setFrameSize(size) }
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        var st = tabStates[tab] ?? BrowserNavigationState()
        st.urlString = urlString
        st.isHTTPS = urlString.lowercased().hasPrefix("https://")
        tabStates[tab] = st
    }
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { tabStates[tab] }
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

// MARK: - Hosting & Accessibility Helpers

@MainActor
private final class AddressBarTestHostWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct PillAXButtonNode {
    let element: AXUIElement
    let frame: NSRect
    let textBag: String
}

@MainActor
private final class AddressBarHostFixture {
    private static var didCallFinishLaunching = false

    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: MockAddressBarEngine
    let appState: AppState
    let windowState: BrowserWindowState
    let window: AddressBarTestHostWindow

    init(isPrivate: Bool, isStartPage: Bool, colorScheme: ColorScheme) {
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited {
            app.setActivationPolicy(.accessory)
        }
        if !Self.didCallFinishLaunching && !NSRunningApplication.current.isFinishedLaunching {
            Self.didCallFinishLaunching = true
            app.finishLaunching()
        }

        self.tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p025_p026_\(UUID().uuidString)", isDirectory: true)
        self.persistence = PersistenceManager(baseDirectory: tempDir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.settingsStore.settings.colorScheme = (colorScheme == .dark) ? .dark : .light
        self.engine = MockAddressBarEngine()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let url = isStartPage ? SafariumURL.startPage : "https://example.com/articles/1"
        self.windowState = appState.registerWindow(isPrivate: isPrivate, initialURL: url)

        let w = AddressBarTestHostWindow(
            contentRect: NSRect(x: 120, y: 120, width: 460, height: 36),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        w.isReleasedWhenClosed = false
        w.alphaValue = 0.0
        w.title = "SafariumPTK_P025_P026_\(UUID().uuidString)"
        self.window = w
    }

    func mount<V: View>(_ view: V, width: CGFloat = 460, height: CGFloat = 36) -> NSHostingView<AnyView> {
        let size = NSSize(width: width, height: height)
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let hosting = NSHostingView(rootView: AnyView(view.coordinateSpace(name: "SafariWindowRoot")))
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        window.title = "SafariumPTK_P025_P026_\(UUID().uuidString)"
        window.setFrame(NSRect(x: 120, y: 120, width: width, height: height), display: false)
        window.contentView = container
        window.orderBack(nil)
        window.layoutIfNeeded()
        container.layoutSubtreeIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        return hosting
    }

    func wakeAXWindows(hosting: NSView) -> [AXUIElement] {
        let axApp = AXUIElementCreateApplication(getpid())
        let expectedTitle = window.title
        var axWins: CFTypeRef?
        var winList: [AXUIElement] = []
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &axWins) == .success,
           let list = axWins as? [AXUIElement] {
            winList = list.filter { axWin in
                var titleRef: CFTypeRef?
                guard AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef) == .success,
                      let title = titleRef as? String else { return false }
                return title == expectedTitle
            }
            for axWin in winList {
                var axCh: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(axWin, kAXChildrenAttribute as CFString, &axCh)
            }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return winList
    }

    func pump(until predicate: () -> Bool, timeout: TimeInterval = 0.4) {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    func pumpTicks(_ count: Int = 3, stepSeconds: TimeInterval = 0.01) {
        for _ in 0..<count {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: stepSeconds))
        }
    }

    func cleanup() {
        window.orderOut(nil)
        window.contentView = nil
        window.close()
        appState.unregisterWindow(windowState)
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

@MainActor
private func findSubview<V: NSView>(in root: NSView, as type: V.Type) -> V? {
    if let match = root as? V { return match }
    for sub in root.subviews {
        if let found = findSubview(in: sub, as: type) { return found }
    }
    return nil
}

@MainActor
private func findAllSubviews<V: NSView>(in root: NSView, as type: V.Type) -> [V] {
    var out: [V] = []
    if let match = root as? V { out.append(match) }
    for sub in root.subviews {
        out.append(contentsOf: findAllSubviews(in: sub, as: type))
    }
    return out
}

@MainActor
private func collectAXButtons(in axWindows: [AXUIElement]) -> [PillAXButtonNode] {
    var rawButtons: [PillAXButtonNode] = []
    var texts: [(frame: NSRect, text: String)] = []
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
           let pv = posRef, CFGetTypeID(pv) == AXValueGetTypeID() {
            AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
        }
        if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
           let sv = sizeRef, CFGetTypeID(sv) == AXValueGetTypeID() {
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
        for ch in childrenAttr(el) {
            let sub = gatherText(ch, depth: depth + 1)
            if !sub.isEmpty { parts.append(sub) }
        }
        return parts.joined(separator: " ")
    }

    func walk(_ el: AXUIElement, depth: Int) {
        guard depth < 16 else { return }
        let h = CFHash(el)
        guard visited.insert(h).inserted else { return }
        let role = stringAttr(el, kAXRoleAttribute) ?? ""
        let frame = frameAttr(el)
        if role == kAXButtonRole, frame.width > 0, frame.height > 0 {
            rawButtons.append(PillAXButtonNode(element: el, frame: frame, textBag: gatherText(el, depth: 0)))
        } else if role == kAXStaticTextRole, frame.width > 0, frame.height > 0 {
            let bag = gatherText(el, depth: 0)
            if !bag.isEmpty {
                texts.append((frame: frame, text: bag))
            }
        }
        for ch in childrenAttr(el) {
            walk(ch, depth: depth + 1)
        }
    }

    for axWin in axWindows {
        walk(axWin, depth: 0)
    }

    return rawButtons.map { btn in
        let expanded = btn.frame.insetBy(dx: -2.0, dy: -2.0)
        let enclosed = texts
            .filter { expanded.contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            .map(\.text)
        let combined = ([btn.textBag] + enclosed).filter { !$0.isEmpty }.joined(separator: " ")
        return PillAXButtonNode(element: btn.element, frame: btn.frame, textBag: combined)
    }
}

@MainActor
private func pressAXButton(_ button: PillAXButtonNode) -> Bool {
    let err = AXUIElementPerformAction(button.element, kAXPressAction as CFString)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
    return err == .success
}

// MARK: - Pre-Fix (<commit>~1: 94366e3~1) Faithful Models for Prefix Verification

/// Reproduces `<commit>~1` `AddressPillGlassModifier` with `@ViewBuilder` `if/else` branches
/// (`_ConditionalContent`), which tears down and recreates the child subtree when branch changes.
private struct PreFixAddressPillGlassModifier: ViewModifier {
    let isCompactMode: Bool
    let isStartPage: Bool
    let isFocused: Bool
    let isPrivate: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isFocused {
            content.safariGlass(
                .activeCapsule,
                in: Capsule(),
                tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                interactive: false
            )
        } else if isCompactMode || isStartPage {
            content.safariGlass(
                .activeCapsule,
                in: Capsule(),
                tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                interactive: !isCompactMode
            )
        } else {
            content.safariGlass(
                .regular,
                in: Capsule(),
                tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                interactive: true
            )
        }
    }
}

/// Reproduces `<commit>~1` text field coordinator without `mountedAt < 0.18` or `window != nil`
/// guards in `controlTextDidEndEditing`.
private struct PreFixURLTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusAwareURLTextField {
        let f = FocusAwareURLTextField()
        f.delegate = context.coordinator
        f.stringValue = text
        f.shouldFocusOnAttach = isFocused
        return f
    }

    func updateNSView(_ nsView: FocusAwareURLTextField, context: Context) {
        context.coordinator.parent = self
        if isFocused, let win = nsView.window, win.firstResponder !== nsView.currentEditor() {
            win.makeFirstResponder(nsView)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PreFixURLTextField
        init(_ parent: PreFixURLTextField) { self.parent = parent }

        func controlTextDidEndEditing(_ obj: Notification) {
            if parent.isFocused {
                parent.isFocused = false
            }
        }
    }
}

@MainActor
private final class PreFixPillModel: ObservableObject {
    @Published var isFocused: Bool = false
    @Published var isStartPage: Bool = false
    @Published var text: String = "https://example.com"
}

private struct PreFixBranchedPillHostView: View {
    @ObservedObject var model: PreFixPillModel
    let isCompactMode: Bool
    let isPrivate: Bool

    var body: some View {
        HStack(spacing: 4) {
            if model.isFocused {
                PreFixURLTextField(text: $model.text, isFocused: $model.isFocused)
                    .frame(maxWidth: .infinity, maxHeight: 20)
            } else {
                Text("example.com")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: isCompactMode ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight)
        .clipShape(Capsule())
        .modifier(PreFixAddressPillGlassModifier(
            isCompactMode: isCompactMode,
            isStartPage: model.isStartPage,
            isFocused: model.isFocused,
            isPrivate: isPrivate
        ))
    }
}

/// Reproduces `<commit>~1` unfocused address pill using `.onTapGesture` over `HStack` +
/// `NSViewRepresentable` click catcher (no pure SwiftUI `Button` -> no `AXButton`).
private struct PreFixOnTapPillView: View {
    @ObservedObject var windowState: BrowserWindowState
    let isCompactMode: Bool

    var body: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            Image(systemName: SafariSymbols.search)
            Text("搜索或输入网站名称")
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: isCompactMode ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            windowState.isAddressBarFocused = true
        }
        .safariGlass(.activeCapsule, in: Capsule(), tint: nil, interactive: true)
    }
}

// MARK: - Property Test Shard: BUG-025 & BUG-026

@MainActor
public final class Shard_P025_P026: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        // P025: AddressPillGlassModifier unconditional glass without _ConditionalContent teardown
        registry.register(
            bugId: "BUG-025",
            propId: "P025",
            title: "AddressPillGlassModifier unconditional glass without _ConditionalContent teardown",
            commit: "94366e3",
            trials: 16,
            head: { prng, _ in
                let isCompactMode = prng.nextBool()
                let isStartPage = prng.nextBool()
                let isPrivate = prng.nextBool()
                let scheme: ColorScheme = prng.nextBool() ? .dark : .light
                let toggleCount = prng.nextInt(in: 2...3)

                let fixture = AddressBarHostFixture(isPrivate: isPrivate, isStartPage: isStartPage, colorScheme: scheme)
                defer { fixture.cleanup() }

                let expectedHeight = isCompactMode
                    ? SafariMetrics.TabBar.compactActiveHeight
                    : SafariMetrics.Toolbar.addressBarHeight

                let view = SafariAddressBarView(
                    appState: fixture.appState,
                    windowState: fixture.windowState,
                    isCompactMode: isCompactMode
                )
                .environment(\.colorScheme, scheme)

                let hosting = fixture.mount(view, width: 460, height: expectedHeight)
                fixture.pump {
                    hosting.layoutSubtreeIfNeeded()
                    return fixture.windowState.addressBarAnchorRect.height > 1.0
                }

                let initialHeight = fixture.windowState.addressBarAnchorRect.height
                try ptkAssert(
                    abs(initialHeight - expectedHeight) <= 1.0,
                    "Expected initial pill height \(expectedHeight), got \(initialHeight)"
                )

                // Toggle isAddressBarFocused across cycles and verify stable layout
                for cycle in 0..<toggleCount {
                    fixture.windowState.isAddressBarFocused = true
                    var mountedField: FocusAwareURLTextField?
                    fixture.pump {
                        hosting.layoutSubtreeIfNeeded()
                        mountedField = findSubview(in: hosting, as: FocusAwareURLTextField.self)
                        return mountedField?.window != nil
                    }

                    guard let field = mountedField else {
                        try ptkFail("Cycle \(cycle): FocusAwareURLTextField failed to mount when isAddressBarFocused = true")
                    }
                    try ptkAssert(
                        field.window === fixture.window && field.superview != nil,
                        "Cycle \(cycle): FocusAwareURLTextField missing window or superview after mount"
                    )
                    let focusedHeight = fixture.windowState.addressBarAnchorRect.height
                    try ptkAssert(
                        abs(focusedHeight - expectedHeight) <= 1.0,
                        "Cycle \(cycle): Pill height shifted during focus (\(focusedHeight) vs \(expectedHeight))"
                    )

                    // Mutate glass modifier inputs (startPage wallpaper & tab URL) while focused:
                    // unconditional AddressPillGlassModifier must NOT swap _ConditionalContent or tear down the field.
                    let fieldIDBefore = ObjectIdentifier(field)
                    fixture.appState.settingsStore.startPageConfig.backgroundPreset = .tahoeGlass
                    fixture.appState.settingsStore.startPageConfig.showBackgroundImage.toggle()
                    if !fixture.windowState.tabs.isEmpty {
                        let currentlyStart = fixture.windowState.tabs[0].isStartPage
                        fixture.windowState.tabs[0].urlString = currentlyStart
                            ? "https://webkit.org/blog"
                            : SafariumURL.startPage
                    }
                    fixture.pumpTicks(3)
                    hosting.layoutSubtreeIfNeeded()

                    let fieldAfter = findSubview(in: hosting, as: FocusAwareURLTextField.self)
                    try ptkAssert(
                        fieldAfter != nil && ObjectIdentifier(fieldAfter!) == fieldIDBefore,
                        "Cycle \(cycle): FocusAwareURLTextField identity changed across glass style update (_ConditionalContent teardown regression)"
                    )

                    // Synthetic controlTextDidEndEditing immediately after mount (< 0.18s) must NOT clear focus
                    NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: field)
                    fixture.pumpTicks(2)
                    try ptkAssert(
                        fixture.windowState.isAddressBarFocused,
                        "Cycle \(cycle): controlTextDidEndEditing within <0.18s of mount cleared isAddressBarFocused"
                    )

                    // Synthetic controlTextDidEndEditing on detached field (window == nil) must NOT clear focus
                    let detachedField = FocusAwareURLTextField()
                    detachedField.delegate = field.delegate
                    NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: detachedField)
                    fixture.pumpTicks(2)
                    try ptkAssert(
                        fixture.windowState.isAddressBarFocused,
                        "Cycle \(cycle): controlTextDidEndEditing on detached field (window == nil) cleared isAddressBarFocused"
                    )

                    fixture.windowState.isAddressBarFocused = false
                    fixture.pump {
                        hosting.layoutSubtreeIfNeeded()
                        return findSubview(in: hosting, as: FocusAwareURLTextField.self) == nil
                    }
                    let unfocusedHeight = fixture.windowState.addressBarAnchorRect.height
                    try ptkAssert(
                        abs(unfocusedHeight - expectedHeight) <= 1.0,
                        "Cycle \(cycle): Pill height shifted after unfocus (\(unfocusedHeight) vs \(expectedHeight))"
                    )
                }
            },
            prefix: { prng, _ in
                let isCompactMode = prng.nextBool()
                let isPrivate = prng.nextBool()
                let scheme: ColorScheme = prng.nextBool() ? .dark : .light

                let fixture = AddressBarHostFixture(isPrivate: isPrivate, isStartPage: false, colorScheme: scheme)
                defer { fixture.cleanup() }

                let model = PreFixPillModel()
                model.isFocused = false
                model.isStartPage = false

                let hostView = PreFixBranchedPillHostView(
                    model: model,
                    isCompactMode: isCompactMode,
                    isPrivate: isPrivate
                )
                .environment(\.colorScheme, scheme)

                let height = isCompactMode ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight
                let hosting = fixture.mount(hostView, width: 460, height: height)
                fixture.pumpTicks(2)

                // Enter focus on <commit>~1 branched modifier
                model.isFocused = true
                var mountedField: FocusAwareURLTextField?
                fixture.pump {
                    hosting.layoutSubtreeIfNeeded()
                    mountedField = findSubview(in: hosting, as: FocusAwareURLTextField.self)
                    return mountedField?.window != nil
                }
                guard let field = mountedField else {
                    try ptkFail("Pre-fix FocusAwareURLTextField failed to mount")
                }

                // In <commit>~1, switching out of focus branch or tearing down fires controlTextDidEndEditing
                // without the < 0.18s / window != nil guards, immediately clearing model.isFocused = false.
                NotificationCenter.default.post(name: NSControl.textDidEndEditingNotification, object: field)
                fixture.pumpTicks(2)

                try ptkAssert(
                    model.isFocused,
                    "Pre-fix <commit>~1 branched .glassEffect / unguarded controlTextDidEndEditing tore down text field responder and cleared isFocused"
                )
            }
        )

        // P026: Pure SwiftUI Button AXButton semantics on address pill
        registry.register(
            bugId: "BUG-026",
            propId: "P026",
            title: "Pure SwiftUI Button AXButton semantics on address pill",
            commit: "94366e3",
            trials: 16,
            head: { prng, _ in
                let isCompactMode = prng.nextBool()
                let isStartPage = prng.nextBool()
                let isPrivate = prng.nextBool()
                let scheme: ColorScheme = prng.nextBool() ? .dark : .light

                let fixture = AddressBarHostFixture(isPrivate: isPrivate, isStartPage: isStartPage, colorScheme: scheme)
                defer { fixture.cleanup() }

                let pillHeight = isCompactMode
                    ? SafariMetrics.TabBar.compactActiveHeight
                    : SafariMetrics.Toolbar.addressBarHeight

                let view = SafariAddressBarView(
                    appState: fixture.appState,
                    windowState: fixture.windowState,
                    isCompactMode: isCompactMode
                )
                .environment(\.colorScheme, scheme)

                let hosting = fixture.mount(view, width: 460, height: pillHeight)
                try ptkAssert(!fixture.windowState.isAddressBarFocused, "Fixture must start unfocused")

                let expectedTexts = ["地址和搜索栏", "搜索或输入网站名称", "example.com"]
                var buttons: [PillAXButtonNode] = []
                var pillAXButton: PillAXButtonNode?
                fixture.pump {
                    let axWins = fixture.wakeAXWindows(hosting: hosting)
                    buttons = collectAXButtons(in: axWins)
                    pillAXButton = buttons.first { btn in
                        expectedTexts.contains(where: { btn.textBag.contains($0) })
                    }
                    return pillAXButton != nil
                }

                guard let axBtn = pillAXButton else {
                    let debugBtns = buttons.map { "\($0.frame):\($0.textBag)" }
                    try ptkFail("Unfocused SafariAddressBarView missing AXButton element for address pill (buttons=\(debugBtns))")
                }

                // Verify hitTest at pill center returns an interactive view within hosting hierarchy (not static nil)
                let centerLocal = NSPoint(x: hosting.bounds.midX, y: hosting.bounds.midY)
                let centerInSuper = hosting.convert(centerLocal, to: hosting.superview)
                let hitView = hosting.hitTest(centerInSuper)
                try ptkAssert(
                    hitView != nil && (hitView === hosting || hitView!.isDescendant(of: hosting)),
                    "hitTest at address pill center returned \(String(describing: hitView)) outside hosting view"
                )
                let allNSViewClasses = findAllSubviews(in: hosting, as: NSView.self).map { String(describing: type(of: $0)) }
                try ptkAssert(
                    !allNSViewClasses.contains(where: { $0.contains("AddressPillClickNSView") }),
                    "Pre-fix AddressPillClickNSView still present in unfocused pill hierarchy"
                )

                // Triggering AXButton press must focus the address bar in 1 action
                let pressed = pressAXButton(axBtn)
                try ptkAssert(pressed, "AXUIElementPerformAction(kAXPressAction) failed on address pill AXButton")
                fixture.pump { fixture.windowState.isAddressBarFocused }
                try ptkAssert(
                    fixture.windowState.isAddressBarFocused,
                    "AXButton press on unfocused SafariAddressBarView did not set isAddressBarFocused = true"
                )
            },
            prefix: { prng, _ in
                let isCompactMode = prng.nextBool()
                let isStartPage = prng.nextBool()
                let isPrivate = prng.nextBool()
                let scheme: ColorScheme = prng.nextBool() ? .dark : .light

                let fixture = AddressBarHostFixture(isPrivate: isPrivate, isStartPage: isStartPage, colorScheme: scheme)
                defer { fixture.cleanup() }

                let pillHeight = isCompactMode
                    ? SafariMetrics.TabBar.compactActiveHeight
                    : SafariMetrics.Toolbar.addressBarHeight

                let preFixView = PreFixOnTapPillView(windowState: fixture.windowState, isCompactMode: isCompactMode)
                    .environment(\.colorScheme, scheme)

                let hosting = fixture.mount(preFixView, width: 460, height: pillHeight)
                let axWins = fixture.wakeAXWindows(hosting: hosting)

                let expectedTexts = ["地址和搜索栏", "搜索或输入网站名称", "example.com"]
                let axButtons = collectAXButtons(in: axWins)
                let pillAXButton = axButtons.first { btn in
                    expectedTexts.contains(where: { btn.textBag.contains($0) })
                }

                try ptkAssert(
                    pillAXButton != nil,
                    "Pre-fix <commit>~1 .onTapGesture unfocused pill lacks AXButton semantics (found \(axButtons.count) AXButtons)"
                )
            }
        )
    }
}
