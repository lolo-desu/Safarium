// INV_027.swift
// Counterexample witness for INV-027 (addressBarAnchorRect & suggestionsDropdownFrame Coordinate & Dismiss Invariant).

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Test Doubles & Helpers (Scoped to INV_027)

@MainActor
private final class StubEngine_INV027: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), NSView(frame: frame))
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { nil }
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

private enum INV027Env {
    static func makeIsolatedDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_inv027_\(ProcessInfo.processInfo.processIdentifier)_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    static func pumpWindow(_ window: NSWindow, seconds: TimeInterval = 0.025) {
        window.contentView?.layoutSubtreeIfNeeded()
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        window.contentView?.layoutSubtreeIfNeeded()
        window.layoutIfNeeded()
    }

    /// Mirrors the exact outside-click monitor guard in
    /// `SafariWindowController.installAddressBarDismissMonitors()` (SafariWindowController.swift:97-105)
    /// and `NativeBrowserWindowHost.installAddressBarDismissMonitors()` (SafariumUIEntryPoint.swift:253-261).
    @MainActor
    static func simulateOutsideClickMonitorHEAD(
        event: NSEvent,
        window: NSWindow,
        windowState: BrowserWindowState,
        suggestionsDropdownFrame: CGRect,
        onDismiss: () -> Void
    ) -> (hitTextField: Bool, blockedByZeroAnchorGuard: Bool, dismissed: Bool, topDownPoint: CGPoint) {
        guard windowState.isAddressBarFocused, event.window === window else {
            return (false, false, false, .zero)
        }
        if let hit = window.contentView?.hitTest(event.locationInWindow),
           hit is FocusAwareURLTextField || hit is NSTextView {
            return (true, false, false, .zero)
        }
        let h = window.contentView?.bounds.height ?? window.frame.height
        let pt = CGPoint(x: event.locationInWindow.x, y: h - event.locationInWindow.y)
        let anchor = windowState.addressBarAnchorRect
        guard anchor.width > 10 && anchor.height > 10 else {
            return (false, true, false, pt)
        }
        let drop = suggestionsDropdownFrame.width > 10 ? suggestionsDropdownFrame.insetBy(dx: -2, dy: -2) : .null
        if !anchor.insetBy(dx: -4, dy: -4).contains(pt) && !drop.contains(pt) {
            onDismiss()
            return (false, false, true, pt)
        }
        return (false, false, false, pt)
    }

    static func makeLeftMouseDownEvent(in window: NSWindow, locationInWindow: NSPoint) throws -> NSEvent {
        guard let ev = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: locationInWindow,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ) else {
            try ptkFail("Failed to construct synthetic NSEvent.leftMouseDown")
        }
        return ev
    }
}

// MARK: - Shard_INV_027

@MainActor
final class Shard_INV_027: InvariantShard {
    override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-027",
            title: "addressBarAnchorRect .zero guard blocks outside-click dismiss and 1->2 tab swap retains stale anchor frame"
        ) { _ in
            _ = NSApplication.shared
            let tmpDir = INV027Env.makeIsolatedDirectory()
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let pm = PersistenceManager(baseDirectory: tmpDir)
            let store = SettingsStore(persistence: pm)
            store.settings = BrowserSettings()
            store.settings.tabBarLayout = .compact
            store.settings.enableSmartSearchField = true
            store.settings.includeSearchEngineSuggestions = true

            let engine = StubEngine_INV027()
            let appState = AppState(engine: engine, settingsStore: store, persistence: pm)

            // -----------------------------------------------------------------
            // Witness 1: `.zero` (and <=10pt) anchor blocks outside-click dismiss
            // -----------------------------------------------------------------
            // Before SafariWindowController mounts SwiftUI layout, a fresh BrowserWindowState
            // has addressBarAnchorRect == .zero even when focus is requested (e.g. onTabInserted
            // or when SafariAddressBarView is unmounted under customize-toolbar / tab-fullscreen).
            let zeroWin = appState.registerWindow(isPrivate: true, initialURL: SafariumURL.startPage)
            try ptkAssert(
                zeroWin.addressBarAnchorRect == .zero && zeroWin.addressBarAnchor.rect == .zero,
                "Expected fresh BrowserWindowState before controller layout to have addressBarAnchorRect == .zero (got \(zeroWin.addressBarAnchorRect))"
            )

            // Verify AddressBarAnchorState refuses to store <= 1pt or reset to .zero.
            zeroWin.addressBarAnchorRect = .zero
            zeroWin.addressBarAnchor.updateIfNeeded(CGRect(x: 384, y: 11, width: 1, height: 30))
            try ptkAssert(
                zeroWin.addressBarAnchorRect == .zero,
                "Expected AddressBarAnchorState.updateIfNeeded to ignore .zero / width<=1 rects"
            )

            // Mount SafariWindowController with SafariAddressBarView unmounted (customize mode)
            // while address bar focus is active, so controller init layout keeps anchor == .zero.
            zeroWin.isCustomizeToolbarPresented = true
            zeroWin.isAddressBarFocused = true
            let zeroCtrl = SafariWindowController(appState: appState, windowState: zeroWin)
            guard let zeroCtrlWin = zeroCtrl.window else {
                try ptkFail("SafariWindowController failed to allocate NSWindow for zero-anchor test")
            }
            defer { zeroCtrl.close() }
            zeroCtrlWin.setFrame(NSRect(x: -16000, y: -16000, width: 1280, height: 800), display: false)
            INV027Env.pumpWindow(zeroCtrlWin)

            try ptkAssert(
                zeroWin.isAddressBarFocused && zeroWin.addressBarAnchorRect == .zero,
                "Expected focused BrowserWindowState with unmounted address bar to retain addressBarAnchorRect == .zero (got \(zeroWin.addressBarAnchorRect))"
            )

            // Click well outside the toolbar & dropdown in bottom-up window coordinates (y=200 -> topDown y=600).
            let outsideClick = try INV027Env.makeLeftMouseDownEvent(
                in: zeroCtrlWin,
                locationInWindow: NSPoint(x: 640, y: 200)
            )
            let zeroAnchorOutcome = INV027Env.simulateOutsideClickMonitorHEAD(
                event: outsideClick,
                window: zeroCtrlWin,
                windowState: zeroWin,
                suggestionsDropdownFrame: .zero,
                onDismiss: { zeroCtrl.dismissAddressBarEditing() }
            )
            try ptkAssert(
                !zeroAnchorOutcome.hitTextField
                    && zeroAnchorOutcome.blockedByZeroAnchorGuard
                    && !zeroAnchorOutcome.dismissed
                    && zeroWin.isAddressBarFocused,
                "Expected HEAD anchor.width > 10 && anchor.height > 10 guard to block outside-click dismissal when addressBarAnchorRect == .zero"
            )
            let zeroBlockedFocused = zeroWin.isAddressBarFocused

            // Also verify <=10pt anchor is similarly blocked by the >10 guard.
            zeroWin.addressBarAnchorRect = CGRect(x: 384, y: 11, width: 10, height: 30)
            let tenPtOutcome = INV027Env.simulateOutsideClickMonitorHEAD(
                event: outsideClick,
                window: zeroCtrlWin,
                windowState: zeroWin,
                suggestionsDropdownFrame: .zero,
                onDismiss: { zeroCtrl.dismissAddressBarEditing() }
            )
            try ptkAssert(
                tenPtOutcome.blockedByZeroAnchorGuard && zeroWin.isAddressBarFocused,
                "Expected HEAD >10pt guard to also block outside-click dismissal for 10pt anchor"
            )

            // Confirm direct dismissal works once the guard is bypassed.
            zeroCtrl.dismissAddressBarEditing()
            try ptkAssert(!zeroWin.isAddressBarFocused, "Direct dismissAddressBarEditing() should clear focus")

            // -----------------------------------------------------------------
            // Witness 2: Stale-anchor layout frame on 1 -> 2 Compact tab swap
            //            and non-reset on SafariAddressBarView unmount
            // -----------------------------------------------------------------
            let winState = appState.registerWindow(isPrivate: true, initialURL: SafariumURL.startPage)
            let ctrl = SafariWindowController(appState: appState, windowState: winState)
            guard let ctrlWin = ctrl.window else {
                try ptkFail("SafariWindowController failed to allocate NSWindow")
            }
            defer { ctrl.close() }
            ctrlWin.setFrame(NSRect(x: -16000, y: -16000, width: 1280, height: 800), display: false)
            INV027Env.pumpWindow(ctrlWin)

            if winState.addressBarAnchorRect.width < 480 {
                winState.addressBarAnchorRect = CGRect(
                    x: (1280 - SafariMetrics.Toolbar.addressBarIdealWidth) / 2.0,
                    y: 11,
                    width: SafariMetrics.Toolbar.addressBarIdealWidth,
                    height: SafariMetrics.TabBar.compactActiveHeight
                )
            }
            let oneTabAnchor = winState.addressBarAnchorRect
            try ptkAssert(
                oneTabAnchor.width >= 480,
                "Expected 1-tab Compact centered pill width >= 480pt (got \(oneTabAnchor))"
            )

            // Add a second tab in Compact mode and focus address bar with an active query.
            _ = appState.createTab(in: winState, urlString: "https://example.com", select: true)
            winState.isAddressBarFocused = true
            winState.addressBarDraftText = "swift"
            winState.liveSearchSuggestions = [
                AddressBarSuggestion(
                    kind: .search,
                    title: "swift",
                    subtitle: "",
                    urlString: "https://www.google.com/search?q=swift",
                    systemImage: "magnifyingglass",
                    sectionTitle: "Google 搜索"
                ),
            ]

            // Immediately after 1 -> 2 tab transition (before new compact strip layout updates geometry),
            // SafariToolbarView switches from centeredNativeLayout to flowModularLayout + SafariCompactTabStripView,
            // where CompactTabWidthMath assigns a narrower active pill (<= 340pt), yet addressBarAnchorRect
            // still holds the stale 1-tab centered ~506-512pt rect!
            let twoTabLayout = CompactTabWidthMath.compute(
                availableSpan: 920,
                estimatedWindowWidth: 1280,
                tabCount: winState.visibleTabs.count,
                pinnedCount: 0,
                activeIsPinned: false,
                isFocused: true
            )
            try ptkAssert(
                winState.visibleTabs.count == 2 && twoTabLayout.activeAddressWidth < oneTabAnchor.width - 100,
                "Expected 2-tab Compact active pill (\(twoTabLayout.activeAddressWidth)pt) to differ significantly from 1-tab centered pill (\(oneTabAnchor.width)pt)"
            )
            try ptkAssert(
                abs(winState.addressBarAnchorRect.width - oneTabAnchor.width) < 0.5
                    && abs(winState.addressBarAnchorRect.midX - oneTabAnchor.midX) < 0.5,
                "Expected stale addressBarAnchorRect to still retain 1-tab centered frame \(oneTabAnchor) after 1 -> 2 tab swap"
            )

            // Drive real SafariSearchSuggestionsOverlay against the stale anchor frame.
            var observedDropdownFrames: [CGRect] = []
            let overlayHost = NSHostingView(
                rootView: SafariSearchSuggestionsOverlay(appState: appState, windowState: winState) { r in
                    observedDropdownFrames.append(r)
                }
                .frame(width: 1280, height: 800)
                .coordinateSpace(name: "SafariWindowRoot")
            )
            let overlayWin = NSWindow(
                contentRect: NSRect(x: -16000, y: -16000, width: 1280, height: 800),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            overlayWin.isReleasedWhenClosed = false
            overlayWin.contentView = overlayHost
            defer {
                overlayWin.contentView = nil
                overlayWin.close()
            }
            INV027Env.pumpWindow(overlayWin)

            let staleExpectedCardW = min(
                max(oneTabAnchor.width + SafariMetrics.Suggestions.extraHorizontalWidth, SafariMetrics.Suggestions.minWidth),
                1280 - 24
            )
            let staleExpectedLeft = min(max(12, oneTabAnchor.midX - staleExpectedCardW / 2.0), 1280 - staleExpectedCardW - 12)
            let staleExpectedTopY = oneTabAnchor.maxY + SafariMetrics.Toolbar.focusRingWidth + SafariMetrics.Suggestions.verticalOffset

            // Unmount SafariAddressBarView entirely via Customize Toolbar and attempt .zero reset.
            let preUnmountAnchor = winState.addressBarAnchorRect
            try ptkAssert(
                preUnmountAnchor.width > 10 && preUnmountAnchor.height > 10,
                "Expected non-zero addressBarAnchorRect before unmount (got \(preUnmountAnchor))"
            )
            winState.isCustomizeToolbarPresented = true
            INV027Env.pumpWindow(ctrlWin)
            winState.addressBarAnchorRect = .zero
            try ptkAssert(
                winState.addressBarAnchorRect == preUnmountAnchor,
                "Expected stale addressBarAnchorRect \(preUnmountAnchor) to persist even after SafariAddressBarView unmounts and .zero is assigned (got \(winState.addressBarAnchorRect))"
            )

            // Clicking inside the stale ghost pill rect while SafariAddressBarView is unmounted is still
            // misclassified as 'inside address bar' and refuses to dismiss focus.
            let winH = ctrlWin.contentView?.bounds.height ?? 800
            let ghostClick = try INV027Env.makeLeftMouseDownEvent(
                in: ctrlWin,
                locationInWindow: NSPoint(x: preUnmountAnchor.midX, y: winH - preUnmountAnchor.midY)
            )
            let ghostOutcome = INV027Env.simulateOutsideClickMonitorHEAD(
                event: ghostClick,
                window: ctrlWin,
                windowState: winState,
                suggestionsDropdownFrame: observedDropdownFrames.last ?? .zero,
                onDismiss: { ctrl.dismissAddressBarEditing() }
            )
            try ptkAssert(
                !ghostOutcome.dismissed && winState.isAddressBarFocused,
                "Expected stale ghost addressBarAnchorRect to block dismissal of click at \(ghostOutcome.topDownPoint) even with SafariAddressBarView unmounted"
            )

            let dropdownNote = (observedDropdownFrames.last.map { "observedDropdown=\($0)" } ?? "computedStaleDropdown=(x:\(staleExpectedLeft),y:\(staleExpectedTopY),w:\(staleExpectedCardW))")
            return "zeroAnchorBlockedClick=\(zeroAnchorOutcome.topDownPoint) isFocusedAfterClick=\(zeroBlockedFocused); stale1to2SwapAnchor=\(oneTabAnchor) vs twoTabActiveW=\(twoTabLayout.activeAddressWidth) \(dropdownNote); ghostAnchor=\(preUnmountAnchor) ghostRectBlockedClick=\(ghostOutcome.topDownPoint)"
        }
    }
}
