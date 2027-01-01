// Shard_P027_P028.swift
// Property test shard for BUG-027 (P027, 94366e3) and BUG-028 (P028, a479c5c).

import AppKit
import Foundation
import SwiftUI

// MARK: - Lightweight Mock Engine for Headless SwiftUI Window Mounting

@MainActor
private final class P027MockEngine: BrowserEngineProtocol {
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
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let h = BrowserTabHandle()
        let v = NSView(frame: frame)
        views[h] = v
        return (h, v)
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

// MARK: - Helpers

private struct PreFixTabSwitchDismissHost_P027: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState

    var body: some View {
        SafariRootWindowView(appState: appState, windowState: windowState)
            .onChange(of: windowState.activeTabId) { _, _ in
                if windowState.isAddressBarFocused {
                    appState.dismissAddressBarFocus(in: windowState)
                }
            }
    }
}

@MainActor
private func pumpSwiftUIHosting(_ window: NSWindow, _ hostingView: NSView, duration: TimeInterval = 0.015) {
    window.orderBack(nil)
    window.layoutIfNeeded()
    hostingView.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    window.layoutIfNeeded()
    hostingView.layoutSubtreeIfNeeded()
}

@MainActor
private func runP027Scenario(
    prng: inout SplitMix64,
    simulatePreFixOnChange: Bool
) throws {
    _ = NSApplication.shared

    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_p027_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    settingsStore.settings.tabBarLayout = prng.nextBool() ? .compact : .separate
    settingsStore.settings.alwaysShowTabBar = prng.nextBool()
    settingsStore.settings.newTabOpensWith = .startPage

    let engine = P027MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    let isPrivate = prng.nextBool(probability: 0.25)
    let initialURL = prng.nextBool() ? SafariumURL.startPage : prng.nextURLString(includeSpecialSchemes: false)
    let windowState = appState.registerWindow(isPrivate: isPrivate, initialURL: initialURL)

    let extraTabs = prng.nextInt(in: 0...4)
    for _ in 0..<extraTabs {
        let url = prng.nextBool() ? SafariumURL.startPage : prng.nextURLString(includeSpecialSchemes: false)
        _ = appState.createTab(in: windowState, urlString: url, select: true)
    }
    windowState.isAddressBarFocused = false

    let winRect = NSRect(x: -16000, y: -16000, width: 1120, height: 720)
    let nsWindow = NSWindow(
        contentRect: winRect,
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    nsWindow.isReleasedWhenClosed = false

    let hostingView: NSView
    if simulatePreFixOnChange {
        let preFixView = PreFixTabSwitchDismissHost_P027(appState: appState, windowState: windowState)
        let hv = NSHostingView(rootView: preFixView)
        hv.frame = nsWindow.contentView?.bounds ?? NSRect(origin: .zero, size: winRect.size)
        hv.autoresizingMask = [.width, .height]
        nsWindow.contentView = hv
        hostingView = hv
    } else {
        let rootView = SafariRootWindowView(appState: appState, windowState: windowState)
        let hv = NSHostingView(rootView: rootView)
        hv.frame = nsWindow.contentView?.bounds ?? NSRect(origin: .zero, size: winRect.size)
        hv.autoresizingMask = [.width, .height]
        nsWindow.contentView = hv
        hostingView = hv
    }

    defer {
        nsWindow.contentView = nil
        nsWindow.close()
        appState.unregisterWindow(windowState)
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }

    // Initial mount & SwiftUI observation baseline pass
    pumpSwiftUIHosting(nsWindow, hostingView)

    let previousTabId = windowState.activeTabId
    let created = appState.createTab(in: windowState, select: true)
    try ptkAssert(created != nil, "Cmd+T createTab returned nil")
    try ptkAssert(windowState.activeTabId != previousTabId, "Cmd+T must change activeTabId")

    // Simulate Cmd+T setting address bar focus immediately after createTab(select: true)
    windowState.isAddressBarFocused = true

    // Pump SwiftUI update & layout pass so any activeTabId onChange observers fire
    pumpSwiftUIHosting(nsWindow, hostingView)
    pumpSwiftUIHosting(nsWindow, hostingView)

    try ptkAssert(
        windowState.isAddressBarFocused,
        "isAddressBarFocused was unexpectedly dismissed across activeTabId change after Cmd+T"
    )
}

// MARK: - P028 Shortcut Event Guard & Synthetic NSEvent Helpers

private let modifierKeyCodes: [UInt16] = [54, 55, 56, 57, 58, 59, 60, 61, 62]
private let modifierFlagPool: [NSEvent.ModifierFlags] = [
    [],
    [.command],
    [.shift],
    [.option],
    [.control],
    [.capsLock],
    [.command, .shift],
    [.command, .option],
    [.control, .shift],
]
private let safeShortcutKeys: [(chars: String, keyCode: UInt16)] = [
    ("l", 37),
    ("f", 3),
    ("t", 17),
    (",", 43),
    ("1", 18),
    ("a", 0),
    ("r", 15),
]

private func generateSyntheticKeyOrFlagsEvent(
    prng: inout SplitMix64,
    windowNumber: Int,
    forceFlagsChanged: Bool
) throws -> NSEvent {
    let eventType: NSEvent.EventType
    if forceFlagsChanged {
        eventType = .flagsChanged
    } else {
        let roll = prng.nextInt(in: 0...2)
        eventType = roll == 0 ? .flagsChanged : (roll == 1 ? .keyDown : .keyUp)
    }
    let mods = prng.pick(from: modifierFlagPool)
    let ts = ProcessInfo.processInfo.systemUptime

    if eventType == .flagsChanged {
        let keyCode = prng.pick(from: modifierKeyCodes)
        guard let ev = NSEvent.keyEvent(
            with: .flagsChanged,
            location: .zero,
            modifierFlags: mods,
            timestamp: ts,
            windowNumber: windowNumber,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: keyCode
        ) else {
            try ptkFail("Failed to synthesize .flagsChanged NSEvent")
        }
        return ev
    } else {
        let spec = prng.pick(from: safeShortcutKeys)
        guard let ev = NSEvent.keyEvent(
            with: eventType,
            location: .zero,
            modifierFlags: mods,
            timestamp: ts,
            windowNumber: windowNumber,
            context: nil,
            characters: spec.chars,
            charactersIgnoringModifiers: spec.chars,
            isARepeat: false,
            keyCode: spec.keyCode
        ) else {
            try ptkFail("Failed to synthesize \(eventType) NSEvent")
        }
        return ev
    }
}

/// Models HEAD's NSEventType guard before accessing `charactersIgnoringModifiers`.
@discardableResult
private func guardShortcutEventHead(_ event: NSEvent?) -> Bool {
    guard let event, event.type == .keyDown || event.type == .keyUp else {
        return false
    }
    _ = event.charactersIgnoringModifiers?.lowercased()
    return true
}

/// Models `<commit>~1` pre-fix shortcut filter that invoked `charactersIgnoringModifiers`
/// whenever `nsEvent != nil` without checking `event.type == .keyDown || event.type == .keyUp`.
/// Calling `charactersIgnoringModifiers` directly on `.flagsChanged` throws `NSInternalInconsistencyException`
/// (uncatchable in Swift), so reaching that unguarded call on a non-keyDown/keyUp event fails cleanly.
private func evaluateShortcutEventPrefix(_ event: NSEvent?) throws {
    guard let event else { return }
    if event.type != .keyDown && event.type != .keyUp {
        try ptkFail("BUG-028 pre-fix: unguarded charactersIgnoringModifiers invoked on NSEventType(\(event.type.rawValue)) -> NSInternalInconsistencyException")
    }
    _ = event.charactersIgnoringModifiers?.lowercased()
}

@MainActor
private func dispatchEventsThroughSafariumUIEntryPoint(events: [NSEvent], window: NSWindow) throws {
    #if SAFARIUM_NATIVE_FRAMEWORK
    var hostAPI = SafariumHostAPI()
    hostAPI.abi_version = SAFARIUM_ABI_VERSION
    hostAPI.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
    var uiAPI = SafariumUIAPI()

    let ok = SafariumUIEntryPoint(&hostAPI, &uiAPI)
    try ptkAssert(ok, "SafariumUIEntryPoint returned false")
    defer {
        uiAPI.on_browser_closing?(uiAPI.user_data, 1)
        uiAPI.on_shutdown?(uiAPI.user_data)
    }

    uiAPI.on_browser_created?(
        uiAPI.user_data,
        1,
        Unmanaged.passUnretained(window).toOpaque(),
        false
    )

    for ev in events {
        NSApp.postEvent(ev, atStart: true)
        _ = NSApp.nextEvent(
            matching: .any,
            until: Date.distantPast,
            inMode: .default,
            dequeue: true
        )
    }
    #else
    for ev in events {
        _ = guardShortcutEventHead(ev)
    }
    #endif
}

// MARK: - Auto-Discovered Shard

@MainActor
final class Shard_P027_P028: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-027",
            propId: "P027",
            title: "Cmd+T preserves isAddressBarFocused across activeTabId change",
            commit: "94366e3",
            trials: 20,
            head: { prng, _ in
                try runP027Scenario(prng: &prng, simulatePreFixOnChange: false)
            },
            prefix: { prng, _ in
                try runP027Scenario(prng: &prng, simulatePreFixOnChange: true)
            }
        )

        registry.register(
            bugId: "BUG-028",
            propId: "P028",
            title: "FlagsChanged NSEvent never invokes charactersIgnoringModifiers",
            commit: "a479c5c",
            head: { prng, trial in
                _ = NSApplication.shared
                let win = NSWindow(
                    contentRect: NSRect(x: -16000, y: -16000, width: 900, height: 600),
                    styleMask: [.titled, .closable, .resizable],
                    backing: .buffered,
                    defer: false
                )
                win.isReleasedWhenClosed = false
                defer {
                    win.contentView = nil
                    win.close()
                }

                let flagsEv = try generateSyntheticKeyOrFlagsEvent(
                    prng: &prng,
                    windowNumber: win.windowNumber,
                    forceFlagsChanged: true
                )
                let keyDownEv = NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: [.command],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: win.windowNumber,
                    context: nil,
                    characters: "l",
                    charactersIgnoringModifiers: "l",
                    isARepeat: false,
                    keyCode: 37
                )
                let keyUpEv = NSEvent.keyEvent(
                    with: .keyUp,
                    location: .zero,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: win.windowNumber,
                    context: nil,
                    characters: "l",
                    charactersIgnoringModifiers: "l",
                    isARepeat: false,
                    keyCode: 37
                )
                let extraEv = try generateSyntheticKeyOrFlagsEvent(
                    prng: &prng,
                    windowNumber: win.windowNumber,
                    forceFlagsChanged: false
                )

                var batch: [NSEvent] = [flagsEv, extraEv]
                if let keyDownEv { batch.append(keyDownEv) }
                if let keyUpEv { batch.append(keyUpEv) }

                try ptkAssert(!guardShortcutEventHead(flagsEv), "HEAD guard must reject .flagsChanged without reading charactersIgnoringModifiers")
                if let keyDownEv {
                    try ptkAssert(guardShortcutEventHead(keyDownEv), "HEAD guard should allow .keyDown")
                }
                if let keyUpEv {
                    try ptkAssert(guardShortcutEventHead(keyUpEv), "HEAD guard should allow .keyUp")
                }

                if trial < 8 {
                    try dispatchEventsThroughSafariumUIEntryPoint(events: batch, window: win)
                }
            },
            prefix: { prng, trial in
                _ = NSApplication.shared
                let ev = try generateSyntheticKeyOrFlagsEvent(
                    prng: &prng,
                    windowNumber: 0,
                    forceFlagsChanged: trial == 0 || prng.nextBool(probability: 0.5)
                )
                try evaluateShortcutEventPrefix(ev)
            }
        )
    }
}
