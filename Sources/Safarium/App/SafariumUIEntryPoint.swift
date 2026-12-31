#if SAFARIUM_NATIVE_FRAMEWORK
import AppKit
import Combine
import Foundation
import SwiftUI

// MARK: - Transparent Pass-Through Hosting View (Sits ABOVE Chromium's WebContentsViewCocoa)

/// Transparent `NSHostingView` subclass that overlays Chromium's real `RenderWidgetHostViewCocoa`:
/// - Renders macOS 26 Tahoe Liquid Glass chrome, floating Sidebar, Suggestions, Start Page,
///   Tab Overview, and Customize Toolbar Sheet on top of live web content.
/// - Passes mouse/scroll/right-click events inside the unobstructed web viewport (`hitTest` -> `nil`)
///   straight through to Chromium underneath while capturing all chrome & overlay interactions.
@MainActor
private final class SafariumOverlayHostingView: NSHostingView<AnyView> {
    weak var windowState: BrowserWindowState?
    weak var appState: AppState?
    var suggestionsFrameProvider: (() -> CGRect)?

    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let winState = windowState, let appState = appState else {
            return super.hitTest(point)
        }

        let isShowingWebpage = !(winState.activeTab?.isStartPage ?? true)
            && !winState.isTabOverviewVisible
            && !winState.isCustomizeToolbarPresented
            && !winState.isActiveTabInSeparateFullscreen
            && winState.pendingJSDialog == nil
            && winState.pendingHTTPAuth == nil

        guard isShowingWebpage else {
            return super.hitTest(point)
        }

        // In HTML5 video/content fullscreen, pass 100% of events straight through to Chromium's player
        if winState.isTabFullscreen {
            return nil
        }

        let localPt = convert(point, from: superview)
        guard bounds.contains(localPt) else {
            return nil
        }

        // Convert to top-left DIP coordinates matching SwiftUI "SafariWindowRoot"
        let topY = isFlipped ? localPt.y : (bounds.height - localPt.y)
        let topLeftPt = CGPoint(x: localPt.x, y: topY)

        // 1. Top Liquid Glass chrome (Toolbar + optional Separate Tab Bar + optional Find Bar)
        // Skip when Browser Fullscreen toolbar is retracted so the top of the webpage stays clickable
        if winState.shouldShowFullscreenToolbar {
            let settings = appState.settingsStore.settings
            let showSeparate = settings.tabBarLayout == .separate
                && (settings.alwaysShowTabBar || winState.visibleTabs.count > 1)
            var topChromeH = SafariMetrics.Toolbar.height
            if showSeparate {
                topChromeH += SafariMetrics.TabBar.separateTotalHeight
            }
            if winState.isFindBarVisible {
                topChromeH += SafariMetrics.Overlays.findBarHeight
            }
            if winState.isWindowFullscreen && !winState.isTabFullscreen {
                topChromeH += winState.fullscreenMenuBarRevealOffset
            }
            if topLeftPt.y <= topChromeH {
                return super.hitTest(point)
            }
        }

        // 2. Floating Liquid Glass Sidebar
        if winState.isSidebarVisible {
            let sidebarRight = SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8
            if topLeftPt.x <= sidebarRight {
                return super.hitTest(point)
            }
        }

        // 3. Floating Search Suggestions Overlay
        if winState.isAddressBarFocused, let dropFrame = suggestionsFrameProvider?(), dropFrame.width > 10 {
            if dropFrame.insetBy(dx: -4, dy: -4).contains(topLeftPt) {
                return super.hitTest(point)
            }
        }

        // 4. Inside unobstructed Chromium webpage viewport -> pass straight through to RenderWidgetHostViewCocoa!
        return nil
    }
}

// MARK: - Per-Browser Host Controller (Mounts Pixel-Locked SwiftUI into Chromium's Real NSWindow)

@MainActor
private final class NativeBrowserWindowHost {
    let browserId: SafariumBrowserId
    weak var nsWindow: NSWindow?
    let windowState: BrowserWindowState
    let appState: AppState
    let adapter: NativeChromiumEngineAdapter
    let hostingView: SafariumOverlayHostingView

    private var suggestionsDropdownFrame: CGRect = .zero
    private var mouseEventMonitor: Any?
    private var keyEventMonitor: Any?
    private var fullscreenRevealMonitor: Any?
    private var fullscreenRetractTask: Task<Void, Never>?
    private var confirmQuitHoldTask: Task<Void, Never>?
    private var isConfirmQuitHolding: Bool = false
    private var focusObserver: NSObjectProtocol?
    private var reclaimFocusObserver: NSObjectProtocol?
    private var fullscreenObserver: NSObjectProtocol?
    private var separateFullscreenObserver: NSObjectProtocol?
    private var windowObservers: [NSObjectProtocol] = []
    private var trafficLightFrameObservers: [NSObjectProtocol] = []
    private var isRepositioningTrafficLights: Bool = false
    private var cancellables: Set<AnyCancellable> = []

    private static let safariumFullscreenStateChanged = Notification.Name("SafariumFullscreenStateChanged")
    private static let safariumTabSeparateFullscreenChanged = Notification.Name("SafariumTabSeparateFullscreenChanged")
    private static let safariumSeparateFullscreenAction = Notification.Name("SafariumSeparateFullscreenAction")

    init(
        browserId: SafariumBrowserId,
        nsWindow: NSWindow,
        appState: AppState,
        windowState: BrowserWindowState,
        adapter: NativeChromiumEngineAdapter
    ) {
        self.browserId = browserId
        self.nsWindow = nsWindow
        self.appState = appState
        self.windowState = windowState
        self.adapter = adapter

        // Style Chromium's real NativeWidgetMac NSWindow to match macOS 26 Tahoe Safari
        nsWindow.styleMask.insert(.fullSizeContentView)
        nsWindow.titleVisibility = .hidden
        nsWindow.titlebarAppearsTransparent = true
        nsWindow.titlebarSeparatorStyle = .none
        nsWindow.isMovableByWindowBackground = false
        nsWindow.minSize = NSSize(width: SafariMetrics.Window.minWidth, height: SafariMetrics.Window.minHeight)

        var frameUpdater: ((CGRect) -> Void)?
        let rootView = SafariRootWindowView(
            appState: appState,
            windowState: windowState,
            onSuggestionsFrameChanged: { rect in
                frameUpdater?(rect)
            }
        )
        let host = SafariumOverlayHostingView(rootView: AnyView(rootView))
        host.windowState = windowState
        host.appState = appState
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.layer?.isOpaque = false
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = true
        host.autoresizingMask = [.width, .height]
        if let contentView = nsWindow.contentView {
            host.frame = contentView.bounds
        }
        self.hostingView = host

        host.suggestionsFrameProvider = { [weak self] in
            self?.suggestionsDropdownFrame ?? .zero
        }

        frameUpdater = { [weak self] rect in
            guard let self else { return }
            if rect == .zero {
                if self.suggestionsDropdownFrame != .zero {
                    self.suggestionsDropdownFrame = .zero
                }
            } else if abs(self.suggestionsDropdownFrame.origin.x - rect.origin.x) > 0.5
                || abs(self.suggestionsDropdownFrame.origin.y - rect.origin.y) > 0.5
                || abs(self.suggestionsDropdownFrame.size.width - rect.size.width) > 0.5
                || abs(self.suggestionsDropdownFrame.size.height - rect.size.height) > 0.5
            {
                self.suggestionsDropdownFrame = rect
            }
        }

        // Ask Chromium to embed our SwiftUI NSHostingView cleanly beneath WebContentsViewCocoa
        let rawView = Unmanaged.passUnretained(host).toOpaque()
        adapter.hostAPI.attach_ui_view?(browserId, rawView)

        windowState.onSeparateFullscreenAction = { [weak self] action, tabUUID in
            guard let self, let win = self.nsWindow else { return }
            let nativeTabId: SafariumTabId
            if let tab = self.windowState.tabs.first(where: { $0.id == tabUUID }),
               let handle = tab.engineHandle,
               let tId = self.adapter.tabId(for: handle)
            {
                nativeTabId = tId
            } else {
                nativeTabId = 0
            }
            NotificationCenter.default.post(
                name: Self.safariumSeparateFullscreenAction,
                object: win,
                userInfo: [
                    "action": action,
                    "tabId": NSNumber(value: nativeTabId)
                ]
            )
        }

        installWindowObservers(on: nsWindow)
        installAddressBarDismissMonitors()
        installShortcutKeyMonitor()
        installViewportOcclusionObservers()

        DispatchQueue.main.async { [weak self] in
            self?.positionTahoeTrafficLights()
        }
    }

    func positionTahoeTrafficLights() {
        guard !isRepositioningTrafficLights, let window = nsWindow else { return }
        if windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed {
            return
        }
        isRepositioningTrafficLights = true
        defer { isRepositioningTrafficLights = false }

        let buttons: [(NSWindow.ButtonType, CGFloat)] = [
            (.closeButton, SafariMetrics.Window.trafficLightOriginX),
            (.miniaturizeButton, SafariMetrics.Window.trafficLightOriginX + SafariMetrics.Window.trafficLightSpacing),
            (.zoomButton, SafariMetrics.Window.trafficLightOriginX + SafariMetrics.Window.trafficLightSpacing * 2)
        ]

        let targetCenterYFromTop: CGFloat = windowState.isWindowFullscreen
            ? SafariMetrics.Fullscreen.trafficLightHoverCenterY
            : SafariMetrics.Window.trafficLightCenterY
        let winHeight = window.frame.height

        for (type, originX) in buttons {
            guard let btn = window.standardWindowButton(type), let superview = btn.superview else { continue }
            if superview.clipsToBounds { superview.clipsToBounds = false }
            if superview.superview?.clipsToBounds == true { superview.superview?.clipsToBounds = false }
            if windowState.isWindowFullscreen && windowState.isFullscreenMenuBarRevealed && btn.isHidden {
                btn.isHidden = false
            }

            let btnSize = btn.frame.size
            let targetCenterX = originX + SafariMetrics.Window.trafficLightHitSize / 2.0
            let winRect = NSRect(
                x: targetCenterX - btnSize.width / 2.0,
                y: (winHeight - targetCenterYFromTop) - btnSize.height / 2.0,
                width: btnSize.width,
                height: btnSize.height
            )
            let localRect = superview.convert(winRect, from: nil)
            if abs(btn.frame.origin.x - localRect.origin.x) > 0.5 || abs(btn.frame.origin.y - localRect.origin.y) > 0.5 {
                btn.setFrameOrigin(localRect.origin)
            }
        }
    }

    func handleFocusChanged(isKey: Bool) {
        if isKey {
            appState.activeWindowId = windowState.id
            adapter.activeBrowserId = browserId
            positionTahoeTrafficLights()
            if windowState.isAddressBarFocused {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.windowState.isAddressBarFocused, let win = self.nsWindow else { return }
                    NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win)
                }
            }
        } else {
            positionTahoeTrafficLights()
        }
    }

    func teardown() {
        if let monitor = mouseEventMonitor {
            NSEvent.removeMonitor(monitor)
            mouseEventMonitor = nil
        }
        if let keyMonitor = keyEventMonitor {
            NSEvent.removeMonitor(keyMonitor)
            keyEventMonitor = nil
        }
        removeFullscreenMenuBarRevealMonitor()
        cancelConfirmQuitHold()
        if let obs = focusObserver {
            NotificationCenter.default.removeObserver(obs)
            focusObserver = nil
        }
        if let reclaimObs = reclaimFocusObserver {
            NotificationCenter.default.removeObserver(reclaimObs)
            reclaimFocusObserver = nil
        }
        if let fsObs = fullscreenObserver {
            NotificationCenter.default.removeObserver(fsObs)
            fullscreenObserver = nil
        }
        if let sepObs = separateFullscreenObserver {
            NotificationCenter.default.removeObserver(sepObs)
            separateFullscreenObserver = nil
        }
        windowState.onSeparateFullscreenAction = nil
        for obs in windowObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        windowObservers.removeAll()
        for obs in trafficLightFrameObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        trafficLightFrameObservers.removeAll()
        cancellables.removeAll()
        hostingView.removeFromSuperview()
    }

    // MARK: - Private Observers

    private func installWindowObservers(on window: NSWindow) {
        let nc = NotificationCenter.default
        let geometryNames: Set<Notification.Name> = [
            NSWindow.didResizeNotification,
            NSWindow.didEndLiveResizeNotification,
            NSWindow.didEnterFullScreenNotification,
            NSWindow.didExitFullScreenNotification
        ]
        let names: [Notification.Name] = [
            NSWindow.didResizeNotification,
            NSWindow.didEndLiveResizeNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willEnterFullScreenNotification,
            NSWindow.didEnterFullScreenNotification,
            NSWindow.willExitFullScreenNotification,
            NSWindow.didExitFullScreenNotification
        ]
        for name in names {
            let shouldSyncViewport = geometryNames.contains(name)
            let token = nc.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.positionTahoeTrafficLights()
                    if name == NSWindow.willEnterFullScreenNotification || name == NSWindow.didEnterFullScreenNotification {
                        self.windowState.isWindowFullscreen = true
                        self.installFullscreenMenuBarRevealMonitorIfNeeded()
                        self.syncViewportVisibilityAndRect(force: true)
                    } else if name == NSWindow.willExitFullScreenNotification || name == NSWindow.didExitFullScreenNotification {
                        self.windowState.isWindowFullscreen = false
                        self.windowState.isTabFullscreen = false
                        self.windowState.isFullscreenToolbarRevealed = false
                        self.windowState.isFullscreenMenuBarRevealed = false
                        self.windowState.fullscreenMenuBarRevealOffset = 0
                        self.removeFullscreenMenuBarRevealMonitor()
                        self.syncViewportVisibilityAndRect(force: true)
                    } else if shouldSyncViewport {
                        self.syncViewportVisibilityAndRect(force: false)
                    }
                }
            }
            windowObservers.append(token)
        }

        // Observe Chromium's FullscreenController (HTML5 video/content fullscreen vs Browser window fullscreen)
        fullscreenObserver = nc.addObserver(
            forName: Self.safariumFullscreenStateChanged,
            object: window,
            queue: .main
        ) { [weak self] note in
            let isFS = (note.userInfo?["isFullscreen"] as? Bool) ?? false
            let isTabFS = (note.userInfo?["isTabFullscreen"] as? Bool) ?? false
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.windowState.isWindowFullscreen = isFS
                self.windowState.isTabFullscreen = isFS && isTabFS
                self.windowState.isFullscreenToolbarRevealed = false
                if isFS && !isTabFS {
                    self.installFullscreenMenuBarRevealMonitorIfNeeded()
                } else {
                    self.windowState.isFullscreenMenuBarRevealed = false
                    self.windowState.fullscreenMenuBarRevealOffset = 0
                    self.removeFullscreenMenuBarRevealMonitor()
                }
                self.syncViewportVisibilityAndRect(force: true)
            }
        }

        // Observe Separate-Space HTML5 Video Fullscreen transfers (Safari-style blurred webpage placeholder)
        separateFullscreenObserver = nc.addObserver(
            forName: Self.safariumTabSeparateFullscreenChanged,
            object: window,
            queue: .main
        ) { [weak self] note in
            let rawTabId = (note.userInfo?["tabId"] as? NSNumber)?.int64Value ?? 0
            let isActive = (note.userInfo?["active"] as? Bool) ?? false
            let isUnblurred = (note.userInfo?["unblurred"] as? Bool) ?? false
            let revealViewport = (note.userInfo?["revealViewport"] as? Bool) ?? false
            let snapshotData = note.userInfo?["snapshotPNG"] as? Data
            Task { @MainActor [weak self] in
                guard let self else { return }
                if rawTabId == 0 {
                    if !isActive {
                        self.windowState.separateFullscreenTabIds.removeAll()
                        self.windowState.unblurredSeparateFullscreenTabIds.removeAll()
                        self.windowState.revealViewportSeparateFullscreenTabIds.removeAll()
                        self.windowState.fadingOutSeparateFullscreenTabIds.removeAll()
                        self.windowState.separateFullscreenSnapshots.removeAll()
                    }
                } else if let handle = self.adapter.handle(forTabId: rawTabId),
                          let tab = self.windowState.tabs.first(where: { $0.engineHandle == handle })
                {
                    if isActive {
                        self.windowState.fadingOutSeparateFullscreenTabIds.remove(tab.id)
                        self.windowState.separateFullscreenTabIds.insert(tab.id)
                        if isUnblurred {
                            self.windowState.unblurredSeparateFullscreenTabIds.insert(tab.id)
                        } else {
                            self.windowState.unblurredSeparateFullscreenTabIds.remove(tab.id)
                        }
                        if revealViewport {
                            self.windowState.revealViewportSeparateFullscreenTabIds.insert(tab.id)
                        } else {
                            self.windowState.revealViewportSeparateFullscreenTabIds.remove(tab.id)
                        }
                        if let data = snapshotData, let img = NSImage(data: data) {
                            self.windowState.separateFullscreenSnapshots[tab.id] = img
                        } else if self.windowState.separateFullscreenSnapshots[tab.id] == nil,
                                  let cached = self.appState.tabThumbnails[tab.id]
                        {
                            self.windowState.separateFullscreenSnapshots[tab.id] = cached
                        }
                    } else {
                        // Instant 0ms swap from crisp unblurred snapshot to already-settled live WebContents (zero white bleed)
                        self.windowState.separateFullscreenTabIds.remove(tab.id)
                        self.windowState.unblurredSeparateFullscreenTabIds.remove(tab.id)
                        self.windowState.revealViewportSeparateFullscreenTabIds.remove(tab.id)
                        self.windowState.fadingOutSeparateFullscreenTabIds.remove(tab.id)
                        self.windowState.separateFullscreenSnapshots.removeValue(forKey: tab.id)
                    }
                } else if !isActive {
                    self.windowState.separateFullscreenTabIds.removeAll()
                    self.windowState.unblurredSeparateFullscreenTabIds.removeAll()
                    self.windowState.revealViewportSeparateFullscreenTabIds.removeAll()
                    self.windowState.fadingOutSeparateFullscreenTabIds.removeAll()
                    self.windowState.separateFullscreenSnapshots.removeAll()
                }
                self.syncViewportVisibilityAndRect(force: true)
            }
        }

        // Bulletproof traffic-light lock: observe NSView.frameDidChangeNotification on the 3 standard
        // window buttons so whenever NSThemeFrame snaps them back to default 28pt top-left on any
        // AppKit layout/popover/focus/titlebar event, we immediately snap them back to Tahoe 52pt center.
        let buttonTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for type in buttonTypes {
            guard let btn = window.standardWindowButton(type) else { continue }
            btn.postsFrameChangedNotifications = true
            let obs = nc.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: btn,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self,
                          !self.isRepositioningTrafficLights,
                          !self.windowState.isWindowFullscreen
                    else { return }
                    self.positionTahoeTrafficLights()
                }
            }
            trafficLightFrameObservers.append(obs)
        }
    }

    /// Tracks macOS fullscreen menu-bar reveal (top-edge cursor + NSTitlebarContainerView)
    /// so our Liquid Glass toolbar smoothly shifts down below the menu bar and reveals the 3 traffic lights.
    private func installFullscreenMenuBarRevealMonitorIfNeeded() {
        guard fullscreenRevealMonitor == nil else { return }
        fullscreenRevealMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            guard let self,
                  let win = self.nsWindow,
                  self.windowState.isWindowFullscreen,
                  !self.windowState.isTabFullscreen
            else {
                return event
            }

            let winHeight = win.frame.height
            let menuBarH = SafariMetrics.Fullscreen.toolbarHoverOffsetY
            let mouseY = event.window === win
                ? event.locationInWindow.y
                : (NSEvent.mouseLocation.y - win.frame.origin.y)

            let titlebarRevealed: Bool = {
                guard let themeFrame = win.contentView?.superview else { return false }
                for sub in themeFrame.subviews {
                    if NSStringFromClass(type(of: sub)).contains("TitlebarContainer") {
                        return !sub.isHidden && sub.frame.height > 4 && sub.frame.minY < winHeight - 2
                    }
                }
                return false
            }()

            if mouseY >= winHeight - 4.0 || titlebarRevealed {
                self.fullscreenRetractTask?.cancel()
                self.fullscreenRetractTask = nil
                if !self.windowState.isFullscreenMenuBarRevealed || abs(self.windowState.fullscreenMenuBarRevealOffset - menuBarH) > 0.5 {
                    self.windowState.isFullscreenMenuBarRevealed = true
                    self.windowState.fullscreenMenuBarRevealOffset = menuBarH
                    self.scheduleTrafficLightReassert()
                }
            } else if self.windowState.isFullscreenMenuBarRevealed {
                let settings = self.appState.settingsStore.settings
                let showSeparate = settings.tabBarLayout == .separate
                    && (settings.alwaysShowTabBar || self.windowState.visibleTabs.count > 1)
                var topChromeH = SafariMetrics.Toolbar.height
                if showSeparate { topChromeH += SafariMetrics.TabBar.separateTotalHeight }
                if self.windowState.isFindBarVisible { topChromeH += SafariMetrics.Overlays.findBarHeight }

                if mouseY < winHeight - (menuBarH + topChromeH + 20.0) {
                    if self.fullscreenRetractTask == nil {
                        self.fullscreenRetractTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(250))
                            guard !Task.isCancelled, let self else { return }
                            self.fullscreenRetractTask = nil
                            if self.windowState.isWindowFullscreen && !self.windowState.isTabFullscreen {
                                self.windowState.isFullscreenMenuBarRevealed = false
                                self.windowState.fullscreenMenuBarRevealOffset = 0
                            }
                        }
                    }
                } else {
                    self.fullscreenRetractTask?.cancel()
                    self.fullscreenRetractTask = nil
                }
            }
            return event
        }
    }

    private func removeFullscreenMenuBarRevealMonitor() {
        fullscreenRetractTask?.cancel()
        fullscreenRetractTask = nil
        if let monitor = fullscreenRevealMonitor {
            NSEvent.removeMonitor(monitor)
            fullscreenRevealMonitor = nil
        }
    }

    private func installAddressBarDismissMonitors() {
        mouseEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self,
                  let window = self.nsWindow,
                  self.windowState.isAddressBarFocused,
                  event.window === window
            else {
                return event
            }
            if let contentView = window.contentView,
               let hitView = contentView.hitTest(event.locationInWindow),
               hitView is FocusAwareURLTextField || hitView is NSTextView
            {
                return event
            }

            let localInHost = self.hostingView.convert(event.locationInWindow, from: nil)
            let hostHeight = self.hostingView.bounds.height
            let ptInRoot = CGPoint(
                x: localInHost.x,
                y: self.hostingView.isFlipped ? localInHost.y : (hostHeight - localInHost.y)
            )
            let anchor = self.windowState.addressBarAnchorRect
            guard anchor.width > 10 && anchor.height > 10 else {
                return event
            }
            let pillHit = anchor.insetBy(dx: -4, dy: -4)
            let dropdownHit = self.suggestionsDropdownFrame.width > 10
                ? self.suggestionsDropdownFrame.insetBy(dx: -2, dy: -2)
                : .null

            if !pillHit.contains(ptInRoot) && !dropdownHit.contains(ptInRoot) {
                self.dismissAddressBarEditing()
            }
            return event
        }

        focusObserver = NotificationCenter.default.addObserver(
            forName: .safariumWebViewDidReceiveFocus,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.windowState.isAddressBarFocused else { return }
                self.dismissAddressBarEditing()
            }
        }

        // Also listen for Chromium's BrowserView::SetFocusToLocationBar posting SafariumReclaimAddressBarFocus
        // (e.g. menu item or Cmd+L accelerator) so unfocused URL pills immediately enter editing & claim caret.
        reclaimFocusObserver = NotificationCenter.default.addObserver(
            forName: .safariumReclaimAddressBarFocus,
            object: nsWindow,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let win = self.nsWindow else { return }
                if self.windowState.isTabOverviewVisible {
                    self.windowState.isTabOverviewVisible = false
                }
                if !self.windowState.isAddressBarFocused {
                    self.windowState.isAddressBarFocused = true
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win)
                    }
                }
            }
        }
    }

    /// Intercepts Safari chrome shortcuts (`Cmd+L`, `Cmd+F`, `Cmd+Shift+L`, `Shift+Cmd+\`, `Cmd+,`)
    /// before Chromium's default menu/accelerator dispatches `IDC_FOCUS_LOCATION` (which would pop up
    /// Chromium's hidden `OmniboxPopupView`).
    private func installShortcutKeyMonitor() {
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, let window = self.nsWindow, event.window === window else {
                return event
            }

            // Release hold-to-quit HUD when Q or Command is released
            if event.type == .keyUp {
                let upKey = event.charactersIgnoringModifiers?.lowercased() ?? ""
                if upKey == "q" && self.isConfirmQuitHolding {
                    self.cancelConfirmQuitHold()
                    return nil
                }
                return event
            }
            if event.type == .flagsChanged {
                if self.isConfirmQuitHolding && !event.modifierFlags.contains(.command) {
                    self.cancelConfirmQuitHold()
                }
                return event
            }

            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // Cmd+Q -> optional native Liquid Glass hold-to-quit HUD (off by default, quits immediately when off)
            if mods == [.command] && key == "q" {
                if self.appState.settingsStore.settings.confirmBeforeQuitting {
                    if !self.isConfirmQuitHolding {
                        self.beginConfirmQuitHold()
                    }
                    return nil
                }
                return event
            }
            // Cmd+L -> focus SafariumUI Address Bar (never Chromium hidden Omnibox)
            if mods == [.command] && key == "l" {
                self.windowState.isTabOverviewVisible = false
                self.windowState.isAddressBarFocused = true
                NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: window)
                return nil
            }
            // Cmd+F -> open & focus SafariumUI Find Bar (on non-StartPage tabs)
            if mods == [.command] && key == "f" {
                if self.windowState.activeTab?.isStartPage != true && !self.windowState.isTabOverviewVisible {
                    self.windowState.isFindBarVisible = true
                    self.windowState.findBarFocusRequestID = UUID()
                }
                return nil
            }
            // Cmd+Shift+L -> toggle Floating Liquid Glass Sidebar
            if mods == [.command, .shift] && key == "l" {
                self.windowState.isSidebarVisible.toggle()
                return nil
            }
            // Shift+Cmd+\ -> toggle Tab Overview
            if mods == [.command, .shift] && (key == "\\" || key == "|") {
                if !self.windowState.isTabOverviewVisible {
                    self.appState.dismissAddressBarFocus(in: self.windowState)
                    self.appState.captureActiveTabThumbnail(in: self.windowState)
                }
                self.windowState.isTabOverviewVisible.toggle()
                return nil
            }
            // Cmd+, -> open Safarium Settings
            if mods == [.command] && key == "," {
                self.appState.openSettings()
                return nil
            }
            // Cmd+1..9 -> switch tab synchronously on both SwiftUI pill & Chromium on the exact same frame
            if mods == [.command], let num = Int(key), (1...9).contains(num) {
                self.appState.selectTabByNumber(num, in: self.windowState)
                return nil
            }
            return event
        }
    }

    private func beginConfirmQuitHold() {
        cancelConfirmQuitHold()
        isConfirmQuitHolding = true
        windowState.confirmQuitProgress = 0.0
        windowState.isConfirmQuitHUDVisible = true

        let duration: TimeInterval = 0.70
        let startTime = CACurrentMediaTime()
        confirmQuitHoldTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isConfirmQuitHolding else { return }
                let elapsed = CACurrentMediaTime() - startTime
                let progress = min(1.0, max(0.0, elapsed / duration))
                self.windowState.confirmQuitProgress = progress
                if progress >= 1.0 {
                    self.isConfirmQuitHolding = false
                    self.windowState.isConfirmQuitHUDVisible = false
                    NSApp.terminate(nil)
                    return
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func cancelConfirmQuitHold() {
        confirmQuitHoldTask?.cancel()
        confirmQuitHoldTask = nil
        if isConfirmQuitHolding {
            isConfirmQuitHolding = false
        }
        if windowState.isConfirmQuitHUDVisible {
            windowState.isConfirmQuitHUDVisible = false
        }
        if windowState.confirmQuitProgress != 0 {
            windowState.confirmQuitProgress = 0
        }
    }

    private func dismissAddressBarEditing() {
        guard windowState.isAddressBarFocused else { return }
        appState.dismissAddressBarFocus(in: windowState)
        suggestionsDropdownFrame = .zero
        if let win = nsWindow, let first = win.firstResponder, first is NSTextView || first is NSTextField {
            win.makeFirstResponder(nil)
        }
    }

    /// Computes exact top-left DIP viewport bounds for Chromium's `ContentsWebView`
    /// from the window's contentView + current Liquid Glass chrome geometry, so navigation
    /// from Start Page (`Cmd+L` + `Return`) immediately shows the webpage without waiting
    /// for SwiftUI to mount `CEFWebViewContainer` or for a resize/sidebar toggle.
    func computeViewportRect() -> CGRect {
        let contentBounds = nsWindow?.contentView?.bounds ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        // HTML5 video/content fullscreen: 100% edge-to-edge full-bleed (0pt top inset, 0pt sidebar offset)
        if windowState.isTabFullscreen {
            return CGRect(x: 0, y: 0, width: max(1, contentBounds.width), height: max(1, contentBounds.height))
        }
        // Both windowed mode and Browser Window Fullscreen keep the toolbar always visible at the top
        let settings = appState.settingsStore.settings
        let showSeparate = settings.tabBarLayout == .separate
            && (settings.alwaysShowTabBar || windowState.visibleTabs.count > 1)
        var topChromeH = SafariMetrics.Toolbar.height
        if showSeparate {
            topChromeH += SafariMetrics.TabBar.separateTotalHeight
        }
        if windowState.isFindBarVisible {
            topChromeH += SafariMetrics.Overlays.findBarHeight
        }
        let leftOffset: CGFloat = windowState.isSidebarVisible
            ? (SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8)
            : 0
        let width = max(1, contentBounds.width - leftOffset)
        let height = max(1, contentBounds.height - topChromeH)
        return CGRect(x: leftOffset, y: topChromeH, width: width, height: height)
    }

    private var lastViewportHiddenState: Bool?

    private func scheduleTrafficLightReassert() {
        positionTahoeTrafficLights()
        DispatchQueue.main.async { [weak self] in
            self?.positionTahoeTrafficLights()
        }
    }

    func syncViewportVisibilityAndRect(force: Bool = false) {
        let activeTab = windowState.activeTab
        let activeIsStartPage = activeTab?.isStartPage ?? true
        let activeTabReady: Bool
        if let handle = activeTab?.engineHandle {
            activeTabReady = adapter.isTabReadyToRevealViewport(handle)
        } else {
            activeTabReady = false
        }
        let shouldHideWebContents = activeIsStartPage
            || !activeTabReady
            || windowState.isTabOverviewVisible
            || windowState.isCustomizeToolbarPresented
            || windowState.shouldHideViewportForSeparateFullscreen
        let visibilityChanged = (lastViewportHiddenState != shouldHideWebContents)
        lastViewportHiddenState = shouldHideWebContents

        if shouldHideWebContents {
            adapter.setViewportForceHidden(true, for: browserId)
        } else {
            adapter.setViewportForceHidden(false, for: browserId)
            let targetRect: CGRect
            if windowState.isTabFullscreen {
                targetRect = computeViewportRect()
            } else {
                targetRect = adapter.currentAnchorViewportRect(for: browserId) ?? computeViewportRect()
            }
            adapter.pushFallbackViewportRect(targetRect, visible: true, for: browserId, force: force)
        }

        // Re-assert Tahoe traffic lights whenever Start Page <-> webpage visibility transitions
        // so NSThemeFrame subview re-ordering can never snap them back to default 28pt top-left.
        if visibilityChanged || force {
            scheduleTrafficLightReassert()
        }
    }

    /// Ensures Chromium's `WebContentsViewCocoa` hides cleanly whenever full-bleed SwiftUI overlays
    /// (Start Page, Tab Overview, Customize Toolbar Sheet) take over the viewport, and immediately
    /// reveals it with exact DIP bounds whenever a webpage becomes active.
    private func installViewportOcclusionObservers() {
        let syncOcclusion = { [weak self] in
            self?.syncViewportVisibilityAndRect(force: false)
        }

        windowState.$isTabOverviewVisible
            .removeDuplicates()
            .sink { [weak self] visible in
                self?.syncViewportVisibilityAndRect(force: !visible)
            }
            .store(in: &cancellables)

        windowState.$isCustomizeToolbarPresented
            .removeDuplicates()
            .sink { [weak self] presented in
                self?.syncViewportVisibilityAndRect(force: !presented)
            }
            .store(in: &cancellables)

        windowState.$isSidebarVisible
            .removeDuplicates()
            .sink { _ in syncOcclusion() }
            .store(in: &cancellables)

        windowState.$isWindowFullscreen
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.syncViewportVisibilityAndRect(force: true)
            }
            .store(in: &cancellables)

        windowState.$isTabFullscreen
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.syncViewportVisibilityAndRect(force: true)
            }
            .store(in: &cancellables)

        windowState.$separateFullscreenTabIds
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.syncViewportVisibilityAndRect(force: true)
            }
            .store(in: &cancellables)

        windowState.$revealViewportSeparateFullscreenTabIds
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.syncViewportVisibilityAndRect(force: true)
            }
            .store(in: &cancellables)

        windowState.$isFindBarVisible
            .removeDuplicates()
            .sink { _ in syncOcclusion() }
            .store(in: &cancellables)

        windowState.$activeTabId
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.syncViewportVisibilityAndRect(force: true)
            }
            .store(in: &cancellables)

        windowState.$tabs
            .sink { _ in syncOcclusion() }
            .store(in: &cancellables)

        appState.settingsStore.$settings
            .sink { _ in syncOcclusion() }
            .store(in: &cancellables)

        syncOcclusion()
    }
}

// MARK: - Singleton Native UI Coordinator (Called by Chromium via SafariumUIAPI)

@MainActor
private final class SafariumNativeUIController: NSObject {
    static var shared: SafariumNativeUIController?

    let settingsStore: SettingsStore
    let adapter: NativeChromiumEngineAdapter
    let appState: AppState

    private var hostsByBrowserId: [SafariumBrowserId: NativeBrowserWindowHost] = [:]
    private var browserIdByWindowId: [UUID: SafariumBrowserId] = [:]
    private var settingsWindowController: SettingsWindowController?
    private let manageExtensionsMenuTag = 0x53414645 // "SAFE"

    @objc private func handleManageExtensionsMenuAction(_ sender: Any?) {
        appState.openExtensionsPage()
    }

    /// Ensures the macOS top menu bar App menu contains `管理扩展...` right below `设置...`
    /// so users can always reach `chrome://extensions` even when no extension icon is pinned.
    private func installManageExtensionsMenuItemIfNeeded() {
        guard let mainMenu = NSApp.mainMenu,
              let appSubmenu = mainMenu.items.first?.submenu
        else { return }
        if appSubmenu.item(withTag: manageExtensionsMenuTag) != nil { return }
        // Avoid duplicating if Chromium's native menu already added it
        if appSubmenu.items.contains(where: { $0.title == "管理扩展..." || $0.title == "管理扩展…" || $0.title == "Manage Extensions..." }) {
            return
        }
        let item = NSMenuItem(
            title: "管理扩展...",
            action: #selector(handleManageExtensionsMenuAction(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.tag = manageExtensionsMenuTag

        // Insert directly below Settings / Preferences (Cmd+,)
        if let settingsIdx = appSubmenu.items.firstIndex(where: { $0.keyEquivalent == "," }) {
            appSubmenu.insertItem(item, at: settingsIdx + 1)
        } else {
            appSubmenu.insertItem(item, at: min(2, appSubmenu.items.count))
        }
    }

    init(hostAPI: SafariumHostAPI) {
        self.settingsStore = SettingsStore()
        self.adapter = NativeChromiumEngineAdapter(hostAPI: hostAPI)
        self.appState = AppState(engine: adapter, settingsStore: settingsStore)
        super.init()

        settingsStore.applyAppAppearance()
        try? adapter.initialize(configuration: settingsStore.makeEngineConfiguration())

        appState.onOpenNewWindow = { [weak self] isPrivate, initialURL in
            guard let self else {
                return AppState(engine: self!.adapter, settingsStore: self!.settingsStore)
                    .registerWindow(isPrivate: isPrivate, initialURL: initialURL)
            }
            if let createWin = self.adapter.hostAPI.create_browser_window {
                let bId: SafariumBrowserId
                if let url = initialURL, !url.isEmpty {
                    bId = url.withCString { createWin(isPrivate, $0) }
                } else {
                    bId = createWin(isPrivate, nil)
                }
                if let existing = self.hostsByBrowserId[bId] {
                    return existing.windowState
                }
            }
            return self.appState.registerWindow(isPrivate: isPrivate, initialURL: initialURL)
        }

        appState.onOpenSettingsWindow = { [weak self] pane in
            guard let self else { return }
            if self.settingsWindowController == nil {
                self.settingsWindowController = SettingsWindowController(appState: self.appState)
            }
            self.settingsWindowController?.show(pane: pane)
        }

        appState.onWindowShouldClose = { [weak self] windowId in
            guard let self, let bId = self.browserIdByWindowId[windowId] else { return }
            self.adapter.hostAPI.close_browser_window?(bId)
        }

        // Push live Chrome ToolbarActionsModel updates into AppState & BrowserWindowState
        adapter.onExtensionsUpdated = { [weak self] browserId, actions in
            guard let self else { return }
            if let host = self.hostsByBrowserId[browserId] {
                self.appState.updateNativeExtensions(actions, for: host.windowState)
            } else if let firstHost = self.hostsByBrowserId.values.first {
                self.appState.updateNativeExtensions(actions, for: firstHost.windowState)
            } else {
                self.appState.nativeExtensions = actions
            }
        }

        // Immediately sync viewport visibility & DIP bounds when a real webpage navigation starts or tab switches
        adapter.onActiveWebpageNavigation = { [weak self] browserId in
            self?.hostsByBrowserId[browserId]?.syncViewportVisibilityAndRect(force: true)
        }

        // Trigger real chrome.action popups anchored directly underneath the clicked SwiftUI toolbar button
        appState.onTriggerNativeExtensionAction = { [weak self] windowId, extensionId, anchorInWindow in
            guard let self, let bId = self.browserIdByWindowId[windowId] else { return }
            let clampedRect = Self.clampAnchorRect(anchorInWindow, in: self.hostsByBrowserId[bId]?.nsWindow)
            self.adapter.triggerExtensionAction(
                browserId: bId,
                extensionId: extensionId,
                anchorRectInWindowTopLeft: clampedRect
            )
        }

        appState.onOpenChromeWebStore = { [weak self] windowId in
            guard let self, let bId = self.browserIdByWindowId[windowId] else { return }
            self.adapter.openChromeWebStore(in: bId)
        }

        appState.onOpenExtensionsPage = { [weak self] windowId in
            guard let self, let bId = self.browserIdByWindowId[windowId] else { return }
            self.adapter.openExtensionsPage(in: bId)
        }

        appState.onSetNativeExtensionEnabled = { [weak self] windowId, extensionId, enabled in
            guard let self, let bId = self.browserIdByWindowId[windowId] else { return }
            self.adapter.setExtensionEnabled(enabled, extensionId: extensionId, in: bId)
        }

        appState.onUninstallNativeExtension = { [weak self] windowId, extensionId in
            guard let self, let bId = self.browserIdByWindowId[windowId] else { return }
            self.adapter.uninstallExtension(extensionId: extensionId, in: bId)
        }
    }

    /// Ensures the SwiftUI `"SafariWindowRoot"` top-left DIP anchor rect is valid and within
    /// Chromium's window content bounds before calling `trigger_extension_action`.
    private static func clampAnchorRect(_ rect: CGRect, in window: NSWindow?) -> CGRect {
        let contentBounds = window?.contentView?.bounds ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        if rect.width <= 1 || rect.height <= 1 {
            // Sensible top-right toolbar fallback if caller passed .zero
            return CGRect(x: max(16, contentBounds.width - 180), y: 8, width: 36, height: 36)
        }
        let x = max(0, min(rect.origin.x, max(0, contentBounds.width - rect.width)))
        let y = max(0, min(rect.origin.y, max(0, contentBounds.height - rect.height)))
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }

    // MARK: - Browser Lifecycle

    func onEngineReady(_ info: SafariumEngineInfo) {
        adapter.handleEngineReady(info)
    }

    func onBrowserCreated(browserId: SafariumBrowserId, nsWindow: NSWindow, isPrivate: Bool) {
        if hostsByBrowserId[browserId] != nil { return }
        adapter.activeBrowserId = browserId

        // Create an empty windowState (tabs will populate cleanly via on_tab_inserted or default Start Page)
        let winState = BrowserWindowState(isPrivate: isPrivate, appState: appState)
        appState.windows.append(winState)
        appState.activeWindowId = winState.id
        browserIdByWindowId[winState.id] = browserId

        let host = NativeBrowserWindowHost(
            browserId: browserId,
            nsWindow: nsWindow,
            appState: appState,
            windowState: winState,
            adapter: adapter
        )
        hostsByBrowserId[browserId] = host
        adapter.refreshExtensions(for: browserId)
        installManageExtensionsMenuItemIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.installManageExtensionsMenuItemIfNeeded()
        }
    }

    func onBrowserClosing(browserId: SafariumBrowserId) {
        guard let host = hostsByBrowserId.removeValue(forKey: browserId) else { return }
        browserIdByWindowId.removeValue(forKey: host.windowState.id)
        adapter.activeHostTabIdByBrowser.removeValue(forKey: browserId)
        host.teardown()
        appState.unregisterWindow(host.windowState)
        if adapter.activeBrowserId == browserId {
            adapter.activeBrowserId = hostsByBrowserId.keys.first ?? 0
        }
    }

    func onBrowserFocusChanged(browserId: SafariumBrowserId, isKey: Bool) {
        hostsByBrowserId[browserId]?.handleFocusChanged(isKey: isKey)
    }

    // MARK: - TabStripModel Sync

    func onTabInserted(
        browserId: SafariumBrowserId,
        tabId: SafariumTabId,
        index: Int,
        isActive: Bool,
        isPinned: Bool,
        initialURL: String
    ) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState

        adapter.isSyncingFromHost = true
        defer { adapter.isSyncingFromHost = false }

        let displayURL: String
        if NativeChromiumEngineAdapter.isNativeNewTabURL(initialURL) {
            displayURL = SafariumURL.startPage
        } else {
            displayURL = initialURL
        }

        let reg = adapter.registerHostTab(browserId: browserId, tabId: tabId, initialURL: displayURL)
        if isActive {
            adapter.activeHostTabIdByBrowser[browserId] = tabId
        }
        // When SwiftUI (`AppState.createTab` or `AppState.navigate` on an engineHandle==nil Start Page tab)
        // initiated `hostAPI.create_tab`, SwiftUI already owns the TabItem slot — never insert a duplicate!
        if adapter.isCreatingEngineTabFromSwift {
            return
        }
        if let existingIdx = win.tabs.firstIndex(where: { $0.engineHandle == reg.handle }) {
            appState.registerNativeEngineHandle(reg.handle, windowId: win.id, tabId: win.tabs[existingIdx].id)
            win.tabs[existingIdx].isPinned = isPinned
            if isActive { win.activeTabId = win.tabs[existingIdx].id }
            return
        }

        let tab = TabItem(
            engineHandle: reg.handle,
            urlString: displayURL,
            title: SafariumURL.isStartPage(displayURL) ? "起始页" : "",
            isPinned: isPinned,
            isPrivate: win.isPrivate
        )
        let clampedIndex = max(0, min(index, win.tabs.count))
        win.tabs.insert(tab, at: clampedIndex)
        appState.registerNativeEngineHandle(reg.handle, windowId: win.id, tabId: tab.id)
        if isActive || win.activeTabId == nil {
            win.activeTabId = tab.id
            if SafariumURL.isStartPage(displayURL) && win.tabs.count == 1 {
                win.isAddressBarFocused = true
                adapter.setViewportForceHidden(true, for: browserId)
            } else if !SafariumURL.isStartPage(displayURL) {
                // Direct URL launch (e.g. CLI URL): immediately unhide & push initial viewport rect
                adapter.setViewportForceHidden(false, for: browserId)
                if let winBounds = host.nsWindow?.contentView?.bounds, winBounds.width > 10, winBounds.height > 60 {
                    let topH = SafariMetrics.Toolbar.height
                    let rect = CGRect(x: 0, y: topH, width: winBounds.width, height: max(1, winBounds.height - topH))
                    adapter.pushFallbackViewportRect(rect, visible: true, for: browserId)
                }
            }
        }
    }

    func onTabActivated(browserId: SafariumBrowserId, oldTabId: SafariumTabId, newTabId: SafariumTabId, newIndex: Int) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState
        adapter.activeHostTabIdByBrowser[browserId] = newTabId

        adapter.isSyncingFromHost = true
        defer { adapter.isSyncingFromHost = false }

        if let handle = adapter.handle(forTabId: newTabId),
           let tab = win.tabs.first(where: { $0.engineHandle == handle })
        {
            win.activeTabId = tab.id
            if tab.isStartPage {
                adapter.setViewportForceHidden(true, for: browserId)
            } else {
                adapter.showTab(handle)
                host.syncViewportVisibilityAndRect(force: true)
            }
        }
    }

    func onTabMoved(browserId: SafariumBrowserId, tabId: SafariumTabId, fromIndex: Int, toIndex: Int) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState
        guard fromIndex >= 0, fromIndex < win.tabs.count else { return }
        let item = win.tabs.remove(at: fromIndex)
        let dest = max(0, min(toIndex, win.tabs.count))
        win.tabs.insert(item, at: dest)
    }

    func onTabRemoved(browserId: SafariumBrowserId, tabId: SafariumTabId, oldIndex: Int) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState

        adapter.isSyncingFromHost = true
        defer { adapter.isSyncingFromHost = false }

        if let handle = adapter.unregisterHostTab(tabId: tabId) {
            appState.unregisterNativeEngineHandle(handle)
            if let idx = win.tabs.firstIndex(where: { $0.engineHandle == handle }) {
                let removedId = win.tabs[idx].id
                win.tabs.remove(at: idx)
                if win.activeTabId == removedId {
                    win.activeTabId = win.tabs.isEmpty ? nil : win.tabs[min(idx, win.tabs.count - 1)].id
                }
            }
        }
    }

    func onTabPinnedChanged(browserId: SafariumBrowserId, tabId: SafariumTabId, isPinned: Bool) {
        guard let host = hostsByBrowserId[browserId],
              let handle = adapter.handle(forTabId: tabId),
              let idx = host.windowState.tabs.firstIndex(where: { $0.engineHandle == handle })
        else { return }
        host.windowState.tabs[idx].isPinned = isPinned
    }

    func onShutdown() {
        for host in hostsByBrowserId.values {
            host.teardown()
        }
        hostsByBrowserId.removeAll()
        browserIdByWindowId.removeAll()
        settingsWindowController?.close()
        settingsWindowController = nil
        adapter.shutdown()
        Self.shared = nil
    }
}

// MARK: - Exported C ABI Entry Point (dlopen + dlsym("SafariumUIEntryPoint"))

@_cdecl("SafariumUIEntryPoint")
public func SafariumUIEntryPoint(
    _ hostAPIPtr: UnsafePointer<SafariumHostAPI>?,
    _ outUIAPIPtr: UnsafeMutablePointer<SafariumUIAPI>?
) -> Bool {
    guard let hostAPIPtr, let outUIAPIPtr else {
        NSLog("[SafariumUI] SafariumUIEntryPoint rejected: NULL hostAPI or outUIAPI pointer")
        return false
    }

    let hostAPI = hostAPIPtr.pointee
    guard hostAPI.abi_version == SAFARIUM_ABI_VERSION else {
        NSLog("[SafariumUI] ABI version mismatch: host=%u expected=%u", hostAPI.abi_version, SAFARIUM_ABI_VERSION)
        return false
    }

    return MainActor.assumeIsolated {
        let controller = SafariumNativeUIController(hostAPI: hostAPI)
        SafariumNativeUIController.shared = controller
        let ctxPtr = Unmanaged.passUnretained(controller).toOpaque()

        var api = SafariumUIAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumUIAPI>.size)
        api.user_data = ctxPtr

        api.on_engine_ready = { userData, infoPtr in
            guard let userData, let infoPtr else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onEngineReady(infoPtr.pointee)
            }
        }

        api.on_browser_created = { userData, browserId, nsWindowPtr, isPrivate in
            guard let userData, let nsWindowPtr else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            let nsWindow = Unmanaged<NSWindow>.fromOpaque(nsWindowPtr).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onBrowserCreated(browserId: browserId, nsWindow: nsWindow, isPrivate: isPrivate)
            }
        }

        api.on_browser_closing = { userData, browserId in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onBrowserClosing(browserId: browserId)
            }
        }

        api.on_browser_focus_changed = { userData, browserId, isKey in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onBrowserFocusChanged(browserId: browserId, isKey: isKey)
            }
        }

        api.on_tab_inserted = { userData, browserId, tabId, index, isActive, isPinned, initialURLPtr in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            let urlStr = initialURLPtr.map { String(cString: $0) } ?? ""
            MainActor.assumeIsolated {
                ctrl.onTabInserted(
                    browserId: browserId,
                    tabId: tabId,
                    index: Int(index),
                    isActive: isActive,
                    isPinned: isPinned,
                    initialURL: urlStr
                )
            }
        }

        api.on_tab_activated = { userData, browserId, oldTabId, newTabId, newIndex in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onTabActivated(browserId: browserId, oldTabId: oldTabId, newTabId: newTabId, newIndex: Int(newIndex))
            }
        }

        api.on_tab_moved = { userData, browserId, tabId, fromIndex, toIndex in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onTabMoved(browserId: browserId, tabId: tabId, fromIndex: Int(fromIndex), toIndex: Int(toIndex))
            }
        }

        api.on_tab_removed = { userData, browserId, tabId, oldIndex in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onTabRemoved(browserId: browserId, tabId: tabId, oldIndex: Int(oldIndex))
            }
        }

        api.on_tab_pinned_changed = { userData, browserId, tabId, isPinned in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onTabPinnedChanged(browserId: browserId, tabId: tabId, isPinned: isPinned)
            }
        }

        api.on_tab_navigation_state_changed = { userData, browserId, statePtr in
            guard let userData, let statePtr else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.adapter.handleTabNavigationStateChanged(browserId: browserId, state: statePtr.pointee)
            }
        }

        api.on_tab_favicon_updated = { userData, _, tabId, faviconURLPtr, pngBytes, pngLen in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            let favURL = faviconURLPtr.map { String(cString: $0) }
            let pngData = (pngBytes != nil && pngLen > 0) ? Data(bytes: pngBytes!, count: pngLen) : nil
            MainActor.assumeIsolated {
                ctrl.adapter.handleTabFaviconUpdated(tabId: tabId, faviconURL: favURL, pngData: pngData)
            }
        }

        api.on_tab_hover_url = { userData, _, tabId, urlPtr in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            let urlStr = urlPtr.map { String(cString: $0) }
            MainActor.assumeIsolated {
                ctrl.adapter.handleTabHoverURL(tabId: tabId, url: urlStr)
            }
        }

        api.on_tab_web_contents_focused = { userData, _, tabId in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.adapter.handleTabWebContentsFocused(tabId: tabId)
            }
        }

        api.on_find_result = { userData, _, tabId, activeMatch, matchCount, isFinal in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.adapter.handleFindResult(
                    tabId: tabId,
                    activeMatch: Int(activeMatch),
                    matchCount: Int(matchCount),
                    isFinal: isFinal
                )
            }
        }

        api.on_extensions_changed = { userData, browserId, itemsPtr, count in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            var actions: [NativeChromeExtensionAction] = []
            if let itemsPtr, count > 0 {
                let buffer = UnsafeBufferPointer(start: itemsPtr, count: count)
                actions.reserveCapacity(count)
                for item in buffer {
                    let pngData = (item.icon_png_bytes != nil && item.icon_png_len > 0)
                        ? Data(bytes: item.icon_png_bytes!, count: item.icon_png_len)
                        : nil
                    actions.append(
                        NativeChromeExtensionAction(
                            id: item.id.map { String(cString: $0) } ?? "",
                            name: item.name.map { String(cString: $0) } ?? "",
                            version: item.version.map { String(cString: $0) } ?? "",
                            description: item.description.map { String(cString: $0) } ?? "",
                            badgeText: item.badge_text.map { String(cString: $0) } ?? "",
                            badgeBackgroundRGBA: item.badge_bg_rgba,
                            tooltip: item.tooltip.map { String(cString: $0) } ?? "",
                            iconPNGData: pngData,
                            isEnabled: item.is_enabled,
                            hasPopup: item.has_popup,
                            isPinned: item.is_pinned
                        )
                    )
                }
            }
            MainActor.assumeIsolated {
                ctrl.adapter.handleExtensionsChanged(browserId: browserId, items: actions)
            }
        }

        api.on_download_updated = { userData, infoPtr in
            guard let userData, let infoPtr else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.adapter.handleDownloadUpdated(infoPtr.pointee)
            }
        }

        api.on_shutdown = { userData in
            guard let userData else { return }
            let ctrl = Unmanaged<SafariumNativeUIController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated {
                ctrl.onShutdown()
            }
        }

        outUIAPIPtr.pointee = api
        return true
    }
}
#endif
