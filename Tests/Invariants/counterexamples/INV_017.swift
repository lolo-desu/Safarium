// INV_017.swift
// Counterexample verifier for INV-017 (Focus-Ring Geometry & Unconditional View-Tree Stability)
// against compiled HEAD (SafariAddressBarView & SafariToolbarView in NSHostingView).

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Isolated Engine & Harness

@MainActor
private final class INV017MockEngine: BrowserEngineProtocol {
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

    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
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
private final class INV017HostHarness {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: INV017MockEngine
    let appState: AppState
    let windowState: BrowserWindowState
    let window: NSWindow

    init(layout: TabBarLayoutStyle = .separate, colorScheme: ColorScheme = .light) {
        _ = NSApplication.shared
        self.tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv017_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        self.persistence = PersistenceManager(baseDirectory: tempDir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.settingsStore.settings.colorScheme = (colorScheme == .dark) ? .dark : .light
        self.settingsStore.settings.tabBarLayout = layout
        self.engine = INV017MockEngine()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        self.windowState = appState.registerWindow(isPrivate: false, initialURL: SafariumURL.startPage)

        self.window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: SafariMetrics.Window.defaultWidth, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        self.window.isReleasedWhenClosed = false
        self.window.alphaValue = 0.0
    }

    func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSHostingView<V> {
        let hosting = NSHostingView(rootView: view)
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        window.setContentSize(NSSize(width: width, height: height))
        window.contentView = hosting
        window.orderBack(nil)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        return hosting
    }

    func settleLayout<V: View>(in hosting: NSHostingView<V>) {
        window.orderBack(nil)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
    }

    func pump(until predicate: () -> Bool, timeout: TimeInterval = 0.35) {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
    }

    func pumpTicks(_ count: Int = 4, stepSeconds: TimeInterval = 0.006) {
        for _ in 0..<count {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(stepSeconds))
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

// MARK: - Private View & Geometry Inspection Helpers

@MainActor
private func inv017CollectFields(in root: NSView) -> [FocusAwareURLTextField] {
    var out: [FocusAwareURLTextField] = []
    if let match = root as? FocusAwareURLTextField {
        out.append(match)
    }
    for sub in root.subviews {
        out.append(contentsOf: inv017CollectFields(in: sub))
    }
    return out
}

private struct INV017FocusRingInspection {
    let insets: EdgeInsets
    let lineWidth: CGFloat
    let hasInsetShape: Bool
}

private func inv017FindFocusRingModifier(_ root: Any) -> INV017FocusRingInspection? {
    func extractPaddingInsets(_ value: Any, depth: Int) -> EdgeInsets? {
        guard depth < 8 else { return nil }
        if let ei = value as? EdgeInsets, ei.top < 0 || ei.leading < 0 || ei.bottom < 0 || ei.trailing < 0 {
            return ei
        }
        for child in Mirror(reflecting: value).children {
            if let found = extractPaddingInsets(child.value, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    func inspectStrokedContent(_ value: Any, depth: Int, hasCapsule: inout Bool, hasInset: inout Bool, lineWidth: inout CGFloat?) {
        guard depth < 12 else { return }
        let typeName = String(describing: type(of: value))
        if value is Capsule || typeName.contains("Capsule") {
            hasCapsule = true
        }
        if typeName.contains("Inset") {
            hasInset = true
        }
        if let style = value as? StrokeStyle {
            lineWidth = style.lineWidth
        }
        for child in Mirror(reflecting: value).children {
            inspectStrokedContent(child.value, depth: depth + 1, hasCapsule: &hasCapsule, hasInset: &hasInset, lineWidth: &lineWidth)
        }
    }

    func walk(_ value: Any, depth: Int) -> INV017FocusRingInspection? {
        guard depth < 32 else { return nil }
        let mirror = Mirror(reflecting: value)
        if String(describing: type(of: value)).contains("ModifiedContent") {
            var contentChild: Any?
            var modifierChild: Any?
            for child in mirror.children {
                if child.label == "content" { contentChild = child.value }
                else if child.label == "modifier" { modifierChild = child.value }
            }
            if let mod = modifierChild,
               let content = contentChild,
               String(describing: type(of: mod)).contains("Padding"),
               let ei = extractPaddingInsets(mod, depth: 0) {
                var hasCapsule = false
                var hasInset = false
                var lineWidth: CGFloat? = nil
                inspectStrokedContent(content, depth: 0, hasCapsule: &hasCapsule, hasInset: &hasInset, lineWidth: &lineWidth)
                if hasCapsule, let lw = lineWidth {
                    return INV017FocusRingInspection(insets: ei, lineWidth: lw, hasInsetShape: hasInset)
                }
            }
        }
        for child in mirror.children {
            if let found = walk(child.value, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    return walk(root, depth: 0)
}

// MARK: - Counterexample Checks

@MainActor
private func inv017VerifyFocusRingGeometryCounterexample() throws -> String {
    let harness = INV017HostHarness(layout: .separate, colorScheme: .light)
    defer { harness.cleanup() }

    harness.windowState.isAddressBarFocused = true
    let pillWidth = SafariMetrics.Toolbar.addressBarIdealWidth
    let pillHeight = SafariMetrics.Toolbar.addressBarHeight
    let addressBar = SafariAddressBarView(
        appState: harness.appState,
        windowState: harness.windowState,
        isCompactMode: false
    )
    let hostedView = addressBar
        .frame(width: pillWidth)
        .environment(\.controlActiveState, .key)
        .environment(\.colorScheme, .light)

    let hosting = harness.mount(hostedView, width: 640, height: 64)
    harness.pump {
        hosting.layoutSubtreeIfNeeded()
        return inv017CollectFields(in: hosting).count == 1
    }

    let fields = inv017CollectFields(in: hosting)
    try ptkAssert(fields.count == 1, "Expected 1 FocusAwareURLTextField while focused in NSHostingView, got \(fields.count)")

    guard let ringSpec = inv017FindFocusRingModifier(addressBar.body) else {
        try ptkFail("Could not locate Capsule focus-ring overlay inside SafariAddressBarView.body")
    }

    let expectedHalf = SafariMetrics.Toolbar.focusRingWidth / 2.0
    try ptkAssert(
        abs(ringSpec.lineWidth - SafariMetrics.Toolbar.focusRingWidth) < 0.001,
        "Expected focus ring lineWidth=\(SafariMetrics.Toolbar.focusRingWidth), got \(ringSpec.lineWidth)"
    )
    try ptkAssert(
        !ringSpec.hasInsetShape
            && abs(ringSpec.insets.top - (-expectedHalf)) < 0.001
            && abs(ringSpec.insets.leading - (-expectedHalf)) < 0.001,
        "SafariAddressBarView no longer uses Capsule().stroke(..., lineWidth: 3.5).padding(-1.75): got insets=\(ringSpec.insets), hasInsetShape=\(ringSpec.hasInsetShape)"
    )

    // Compare against SharedUIPrimitives.CapsuleSearchField which uses strokeBorder(...).padding(-focusRingWidth)
    let searchField = CapsuleSearchField(
        "Search",
        text: .constant(""),
        useGlass: true,
        showsFocusRing: true
    )
    let refSpec = inv017FindFocusRingModifier(searchField.body)

    let strokeCapsuleWidth = pillWidth - 2.0 * ringSpec.insets.leading
    let strokeCapsuleHeight = pillHeight - 2.0 * ringSpec.insets.top
    let innerIntrusion = ringSpec.lineWidth / 2.0

    return "geometry: SafariAddressBarView(pill=\(Int(pillWidth))x\(Int(pillHeight))) uses Capsule.stroke(lw=\(ringSpec.lineWidth)).padding(\(ringSpec.insets.top)) => capsuleBounds=\(strokeCapsuleWidth)x\(strokeCapsuleHeight) with \(innerIntrusion)pt inside Capsule vs CapsuleSearchField(padding=\(refSpec?.insets.top ?? 0), inset=\(refSpec?.hasInsetShape ?? false))"
}

@MainActor
private func inv017VerifyFocusToggleTeardownCounterexample() throws -> String {
    let harness = INV017HostHarness(layout: .separate, colorScheme: .light)
    defer { harness.cleanup() }

    harness.windowState.isAddressBarFocused = false
    let addressBar = SafariAddressBarView(
        appState: harness.appState,
        windowState: harness.windowState,
        isCompactMode: false
    )
    .frame(width: SafariMetrics.Toolbar.addressBarIdealWidth)
    .environment(\.controlActiveState, .key)
    .environment(\.colorScheme, .light)

    let hosting = harness.mount(addressBar, width: 640, height: SafariMetrics.Toolbar.height)
    harness.pumpTicks()
    hosting.layoutSubtreeIfNeeded()

    let initialCount = inv017CollectFields(in: hosting).count
    try ptkAssert(
        initialCount == 0,
        "Unfocused SafariAddressBarView unexpectedly retained FocusAwareURLTextField (count=\(initialCount))"
    )

    // Transition 1: unfocused -> focused
    harness.windowState.isAddressBarFocused = true
    harness.settleLayout(in: hosting)
    harness.pump {
        harness.window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return inv017CollectFields(in: hosting).count == 1
    }
    let mounted1 = inv017CollectFields(in: hosting)
    try ptkAssert(mounted1.count == 1, "Expected 1 FocusAwareURLTextField after focus, got \(mounted1.count)")
    let field1 = mounted1[0]
    let id1 = ObjectIdentifier(field1)

    // Transition 2: focused -> unfocused (tears down FocusAwareURLTextField)
    harness.windowState.isAddressBarFocused = false
    harness.settleLayout(in: hosting)
    harness.pump {
        harness.window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return inv017CollectFields(in: hosting).isEmpty && field1.window == nil
    }
    let blurCount = inv017CollectFields(in: hosting).count
    try ptkAssert(
        blurCount == 0 && field1.window == nil && !field1.isDescendant(of: hosting),
        "Expected centerField branch teardown on blur, got count=\(blurCount), window=\(String(describing: field1.window)), isDescendant=\(field1.isDescendant(of: hosting))"
    )

    // Transition 3: unfocused -> focused (recreates a brand-new FocusAwareURLTextField)
    harness.windowState.isAddressBarFocused = true
    harness.settleLayout(in: hosting)
    harness.pump {
        harness.window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return inv017CollectFields(in: hosting).count == 1
    }
    let mounted2 = inv017CollectFields(in: hosting)
    try ptkAssert(mounted2.count == 1, "Expected 1 FocusAwareURLTextField on refocus, got \(mounted2.count)")
    let field2 = mounted2[0]
    let id2 = ObjectIdentifier(field2)
    try ptkAssert(id1 != id2, "Expected recreated FocusAwareURLTextField instance across focus toggle")

    return "focusToggle: unfocusedCount=\(initialCount) -> focus1=\(id1) -> blurCount=\(blurCount)(detached=\(field1.window == nil)) -> focus2=\(id2)"
}

@MainActor
private func inv017VerifyToolbarTabSwapTeardownCounterexample() throws -> String {
    let harness = INV017HostHarness(layout: .compact, colorScheme: .light)
    defer { harness.cleanup() }

    try ptkAssert(harness.windowState.visibleTabs.count == 1, "Expected 1 initial tab")
    harness.windowState.isAddressBarFocused = true

    let toolbar = SafariToolbarView(appState: harness.appState, windowState: harness.windowState)
        .environment(\.controlActiveState, .key)
        .environment(\.colorScheme, .light)

    let hosting = harness.mount(
        toolbar,
        width: SafariMetrics.Window.defaultWidth,
        height: SafariMetrics.Toolbar.height
    )

    harness.pump {
        hosting.layoutSubtreeIfNeeded()
        return inv017CollectFields(in: hosting).count == 1
    }
    let fields1Tab = inv017CollectFields(in: hosting)
    try ptkAssert(fields1Tab.count == 1, "Expected 1 FocusAwareURLTextField in 1-tab Compact SafariToolbarView, got \(fields1Tab.count)")
    let tf1 = fields1Tab[0]
    let id1 = ObjectIdentifier(tf1)

    // 1 -> 2 tab transition while isAddressBarFocused remains continuously true (select: false)
    guard let tab2 = harness.appState.createTab(in: harness.windowState, urlString: "https://webkit.org", select: false) else {
        try ptkFail("Failed to create second tab in Compact SafariToolbarView")
    }
    try ptkAssert(
        harness.windowState.visibleTabs.count == 2 && harness.windowState.isAddressBarFocused,
        "Expected 2 visible tabs with isAddressBarFocused remaining true"
    )

    harness.settleLayout(in: hosting)
    harness.pump {
        harness.window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        let cur = inv017CollectFields(in: hosting)
        return cur.count == 1 && ObjectIdentifier(cur[0]) != id1 && tf1.window == nil
    }
    let fields2Tab = inv017CollectFields(in: hosting)
    try ptkAssert(fields2Tab.count == 1, "Expected 1 FocusAwareURLTextField in 2-tab Compact SafariToolbarView, got \(fields2Tab.count)")
    let tf2 = fields2Tab[0]
    let id2 = ObjectIdentifier(tf2)
    try ptkAssert(
        tf1.window == nil && !tf1.isDescendant(of: hosting) && id2 != id1,
        "1->2 tab swap in Compact SafariToolbarView did not tear down/recreate FocusAwareURLTextField"
    )

    // 2 -> 1 tab transition while isAddressBarFocused remains continuously true
    harness.appState.closeTab(tab2.id, in: harness.windowState)
    try ptkAssert(
        harness.windowState.visibleTabs.count == 1 && harness.windowState.isAddressBarFocused,
        "Expected 1 visible tab with isAddressBarFocused remaining true after closing unselected tab2"
    )

    harness.settleLayout(in: hosting)
    harness.pump {
        harness.window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        let cur = inv017CollectFields(in: hosting)
        return cur.count == 1 && ObjectIdentifier(cur[0]) != id2 && tf2.window == nil
    }
    let fieldsBackTo1 = inv017CollectFields(in: hosting)
    try ptkAssert(fieldsBackTo1.count == 1, "Expected 1 FocusAwareURLTextField after 2->1 swap, got \(fieldsBackTo1.count)")
    let tf3 = fieldsBackTo1[0]
    let id3 = ObjectIdentifier(tf3)
    try ptkAssert(
        tf2.window == nil && !tf2.isDescendant(of: hosting) && id3 != id2,
        "2->1 tab swap in Compact SafariToolbarView did not tear down/recreate FocusAwareURLTextField"
    )

    return "compactToolbar1<->2: tab1=\(id1) -> tab2=\(id2)(tf1Detached=\(tf1.window == nil)) -> tab1Again=\(id3)(tf2Detached=\(tf2.window == nil))"
}

// MARK: - Invariant Shard Registration

@MainActor
public final class Shard_INV_017: InvariantShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-017",
            title: "Focus-Ring Geometry & Unconditional View-Tree Stability"
        ) { _ in
            let w1 = try inv017VerifyFocusRingGeometryCounterexample()
            let w2 = try inv017VerifyFocusToggleTeardownCounterexample()
            let w3 = try inv017VerifyToolbarTabSwapTeardownCounterexample()
            return "\(w1) | \(w2) | \(w3)"
        }
    }
}
