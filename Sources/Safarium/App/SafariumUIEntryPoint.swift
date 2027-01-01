#if SAFARIUM_NATIVE_FRAMEWORK
import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
private func topChromeHeight(for win: BrowserWindowState, app: AppState, includeReveal: Bool) -> CGFloat {
    let s = app.settingsStore.settings
    var h = SafariMetrics.Toolbar.height
    if s.tabBarLayout == .separate && (s.alwaysShowTabBar || win.visibleTabs.count > 1) { h += SafariMetrics.TabBar.separateTotalHeight }
    if win.isFindBarVisible { h += SafariMetrics.Overlays.findBarHeight }
    if includeReveal && win.isWindowFullscreen && !win.isTabFullscreen && win.isFullscreenMenuBarRevealed { h += win.fullscreenMenuBarRevealOffset }
    return h
}

private func rectMoved(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.origin.x - b.origin.x) > 0.5 || abs(a.origin.y - b.origin.y) > 0.5 || abs(a.size.width - b.size.width) > 0.5 || abs(a.size.height - b.size.height) > 0.5
}

// MARK: - Transparent Pass-Through Hosting View (Sits ABOVE Chromium's WebContentsViewCocoa)

@MainActor
private final class SafariumOverlayHostingView: NSHostingView<AnyView> {
    weak var windowState: BrowserWindowState?
    weak var appState: AppState?
    var suggestionsFrameProvider: (() -> CGRect)?

    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let win = windowState, let app = appState else { return super.hitTest(point) }
        let showingWebpage = !(win.activeTab?.isStartPage ?? true) && !win.isTabOverviewVisible
            && !win.isCustomizeToolbarPresented && !win.isActiveTabInSeparateFullscreen
            && win.pendingJSDialog == nil && win.pendingHTTPAuth == nil
        guard showingWebpage else { return super.hitTest(point) }
        if win.isTabFullscreen { return nil }

        let localPt = convert(point, from: superview)
        guard bounds.contains(localPt) else { return nil }
        let pt = CGPoint(x: localPt.x, y: isFlipped ? localPt.y : (bounds.height - localPt.y))

        let topH = topChromeHeight(for: win, app: app, includeReveal: true)
        if win.shouldShowFullscreenToolbar, pt.y <= topH { return super.hitTest(point) }
        if win.isSessionRestorePromptVisible || win.pendingMultipleDownloadsHost != nil {
            let leadX: CGFloat = win.isSidebarVisible ? (SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8) : 0
            let centerX = leadX + (bounds.width - leadX) / 2.0
            let promptRect = CGRect(x: centerX - 252, y: topH + 6, width: 504, height: 84)
            if promptRect.contains(pt) { return super.hitTest(point) }
        }
        if win.isSidebarVisible, pt.x <= SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8 { return super.hitTest(point) }
        if win.isAddressBarFocused, let drop = suggestionsFrameProvider?(), drop.width > 10, drop.insetBy(dx: -4, dy: -4).contains(pt) { return super.hitTest(point) }
        return nil
    }
}

// MARK: - Per-Browser Host Controller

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
    private var isConfirmQuitHolding = false
    private var observers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []
    private var lastViewportHiddenState: Bool?

    private static let fsChangedNote = Notification.Name("SafariumFullscreenStateChanged")
    private static let sepFsChangedNote = Notification.Name("SafariumTabSeparateFullscreenChanged")
    private static let sepFsActionNote = Notification.Name("SafariumSeparateFullscreenAction")

    init(browserId: SafariumBrowserId, nsWindow: NSWindow, appState: AppState, windowState: BrowserWindowState, adapter: NativeChromiumEngineAdapter) {
        self.browserId = browserId; self.nsWindow = nsWindow; self.appState = appState; self.windowState = windowState; self.adapter = adapter
        nsWindow.styleMask.insert(.fullSizeContentView); nsWindow.titleVisibility = .hidden; nsWindow.titlebarAppearsTransparent = true
        nsWindow.titlebarSeparatorStyle = .none; nsWindow.isMovableByWindowBackground = false
        nsWindow.minSize = NSSize(width: SafariMetrics.Window.minWidth, height: SafariMetrics.Window.minHeight)

        var frameUpdater: ((CGRect) -> Void)?
        let host = SafariumOverlayHostingView(rootView: AnyView(SafariRootWindowView(appState: appState, windowState: windowState, onSuggestionsFrameChanged: { frameUpdater?($0) })))
        host.windowState = windowState; host.appState = appState; host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor; host.layer?.isOpaque = false
        host.safeAreaRegions = []; host.sizingOptions = []; host.translatesAutoresizingMaskIntoConstraints = true; host.autoresizingMask = [.width, .height]
        if let cv = nsWindow.contentView { host.frame = cv.bounds }
        self.hostingView = host

        host.suggestionsFrameProvider = { [weak self] in self?.suggestionsDropdownFrame ?? .zero }
        frameUpdater = { [weak self] rect in
            guard let self else { return }
            if rect == .zero { if self.suggestionsDropdownFrame != .zero { self.suggestionsDropdownFrame = .zero } }
            else if rectMoved(self.suggestionsDropdownFrame, rect) { self.suggestionsDropdownFrame = rect }
        }
        adapter.hostAPI.attach_ui_view?(browserId, Unmanaged.passUnretained(host).toOpaque())

        windowState.onSeparateFullscreenAction = { [weak self] action, tabUUID in
            guard let self, let win = self.nsWindow else { return }
            let tid = self.windowState.tabs.first(where: { $0.id == tabUUID })?.engineHandle.flatMap { self.adapter.tabId(for: $0) } ?? 0
            NotificationCenter.default.post(name: Self.sepFsActionNote, object: win, userInfo: ["action": action, "tabId": NSNumber(value: tid)])
        }

        installWindowObservers(on: nsWindow); installAddressBarDismissMonitors(); installShortcutKeyMonitor(); installViewportOcclusionObservers()
        DispatchQueue.main.async { [weak self] in self?.positionTahoeTrafficLights() }
    }

    func positionTahoeTrafficLights() {
        guard let win = nsWindow, !TrafficLightLayoutHelper.isRepositioning(win) else { return }
        if windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed { return }
        let cy = windowState.isWindowFullscreen ? SafariMetrics.Fullscreen.trafficLightHoverCenterY : SafariMetrics.TrafficLights.centerY
        TrafficLightLayoutHelper.position(window: win, centerY: cy)
    }

    func handleFocusChanged(isKey: Bool) {
        if isKey {
            appState.activeWindowId = windowState.id; adapter.activeBrowserId = browserId; positionTahoeTrafficLights()
            if windowState.isAddressBarFocused {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.windowState.isAddressBarFocused, let win = self.nsWindow else { return }
                    NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win)
                }
            }
        } else { positionTahoeTrafficLights() }
    }

    func teardown() {
        if let m = mouseEventMonitor { NSEvent.removeMonitor(m); mouseEventMonitor = nil }
        if let m = keyEventMonitor { NSEvent.removeMonitor(m); keyEventMonitor = nil }
        removeFullscreenMenuBarRevealMonitor(); cancelConfirmQuitHold()
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
        windowState.onSeparateFullscreenAction = nil; cancellables.removeAll(); hostingView.removeFromSuperview()
    }

    private func installWindowObservers(on window: NSWindow) {
        let nc = NotificationCenter.default
        let syncNames: Set<Notification.Name> = [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification]
        let allNames: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
            NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification, NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification
        ]
        for name in allNames {
            observers.append(nc.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.positionTahoeTrafficLights()
                    if name == NSWindow.willEnterFullScreenNotification || name == NSWindow.didEnterFullScreenNotification {
                        self.windowState.isWindowFullscreen = true; self.installFullscreenMenuBarRevealMonitorIfNeeded(); self.syncViewportVisibilityAndRect(force: true)
                    } else if name == NSWindow.willExitFullScreenNotification || name == NSWindow.didExitFullScreenNotification {
                        self.windowState.isWindowFullscreen = false; self.windowState.isTabFullscreen = false; self.windowState.isFullscreenToolbarRevealed = false
                        self.windowState.isFullscreenMenuBarRevealed = false; self.windowState.fullscreenMenuBarRevealOffset = 0
                        self.removeFullscreenMenuBarRevealMonitor(); self.syncViewportVisibilityAndRect(force: true)
                    } else if syncNames.contains(name) { self.syncViewportVisibilityAndRect(force: false) }
                }
            })
        }

        observers.append(nc.addObserver(forName: Self.fsChangedNote, object: window, queue: .main) { [weak self] note in
            let isFS = (note.userInfo?["isFullscreen"] as? Bool) ?? false, isTabFS = (note.userInfo?["isTabFullscreen"] as? Bool) ?? false
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.windowState.isWindowFullscreen = isFS; self.windowState.isTabFullscreen = isFS && isTabFS; self.windowState.isFullscreenToolbarRevealed = false
                if isFS && !isTabFS { self.installFullscreenMenuBarRevealMonitorIfNeeded() }
                else { self.windowState.isFullscreenMenuBarRevealed = false; self.windowState.fullscreenMenuBarRevealOffset = 0; self.removeFullscreenMenuBarRevealMonitor() }
                self.syncViewportVisibilityAndRect(force: true)
            }
        })

        observers.append(nc.addObserver(forName: Self.sepFsChangedNote, object: window, queue: .main) { [weak self] note in
            let rawTabId = (note.userInfo?["tabId"] as? NSNumber)?.int64Value ?? 0
            let isActive = (note.userInfo?["active"] as? Bool) ?? false
            let isUnblurred = (note.userInfo?["unblurred"] as? Bool) ?? false
            let revealVP = (note.userInfo?["revealViewport"] as? Bool) ?? false
            let snapData = note.userInfo?["snapshotPNG"] as? Data
            Task { @MainActor [weak self] in
                guard let self else { return }
                if rawTabId == 0 {
                    if !isActive {
                        self.windowState.separateFullscreenTabIds.removeAll(); self.windowState.unblurredSeparateFullscreenTabIds.removeAll()
                        self.windowState.revealViewportSeparateFullscreenTabIds.removeAll(); self.windowState.separateFullscreenSnapshots.removeAll()
                    }
                } else if let handle = self.adapter.handle(forTabId: rawTabId), let tab = self.windowState.tabs.first(where: { $0.engineHandle == handle }) {
                    if isActive {
                        self.windowState.separateFullscreenTabIds.insert(tab.id)
                        if isUnblurred { self.windowState.unblurredSeparateFullscreenTabIds.insert(tab.id) } else { self.windowState.unblurredSeparateFullscreenTabIds.remove(tab.id) }
                        if revealVP { self.windowState.revealViewportSeparateFullscreenTabIds.insert(tab.id) } else { self.windowState.revealViewportSeparateFullscreenTabIds.remove(tab.id) }
                        if let snapData, let img = NSImage(data: snapData) { self.windowState.separateFullscreenSnapshots[tab.id] = img }
                        else if self.windowState.separateFullscreenSnapshots[tab.id] == nil, let cached = self.appState.tabThumbnails[tab.id] { self.windowState.separateFullscreenSnapshots[tab.id] = cached }
                    } else {
                        self.windowState.separateFullscreenTabIds.remove(tab.id); self.windowState.unblurredSeparateFullscreenTabIds.remove(tab.id)
                        self.windowState.revealViewportSeparateFullscreenTabIds.remove(tab.id); self.windowState.separateFullscreenSnapshots.removeValue(forKey: tab.id)
                    }
                }
                self.syncViewportVisibilityAndRect(force: true)
            }
        })

        windowState.onPromptDecision = { [weak self] kind, accept in
            guard let self else { return }
            NotificationCenter.default.post(
                name: Notification.Name("SafariumPromptDecision"),
                object: nil,
                userInfo: ["kind": kind, "browserId": NSNumber(value: self.browserId), "accept": NSNumber(value: accept)]
            )
        }
        observers.append(nc.addObserver(forName: Notification.Name("SafariumPromptRequest"), object: nil, queue: .main) { [weak self] note in
            let bid = (note.userInfo?["browserId"] as? NSNumber)?.uint64Value ?? 0
            let kind = (note.userInfo?["kind"] as? String) ?? ""
            let host = (note.userInfo?["host"] as? String) ?? ""
            Task { @MainActor [weak self] in
                guard let self, bid == self.browserId else { return }
                if kind == "sessionRestore" {
                    withAnimation(SafariAnimation.popover) { self.windowState.isSessionRestorePromptVisible = true }
                } else if kind == "multipleDownloads" {
                    withAnimation(SafariAnimation.popover) { self.windowState.pendingMultipleDownloadsHost = host.isEmpty ? "此网站" : host }
                }
            }
        })

        // Traffic-light lock on NSView.frameDidChangeNotification (BUG-084)
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            guard let btn = window.standardWindowButton(type) else { continue }
            btn.postsFrameChangedNotifications = true
            observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: btn, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let win = self.nsWindow, !TrafficLightLayoutHelper.isRepositioning(win), !self.windowState.isWindowFullscreen else { return }
                    self.positionTahoeTrafficLights()
                }
            })
        }
    }

    private func installFullscreenMenuBarRevealMonitorIfNeeded() {
        guard fullscreenRevealMonitor == nil else { return }
        fullscreenRevealMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            guard let self, let win = self.nsWindow, self.windowState.isWindowFullscreen, !self.windowState.isTabFullscreen else { return event }
            let winH = win.frame.height, menuBarH = SafariMetrics.Fullscreen.toolbarHoverOffsetY
            let mouseY = event.window === win ? event.locationInWindow.y : (NSEvent.mouseLocation.y - win.frame.origin.y)
            let titlebarRevealed = win.contentView?.superview?.subviews.contains {
                NSStringFromClass(type(of: $0)).contains("TitlebarContainer") && !$0.isHidden && $0.frame.height > 4 && $0.frame.minY < winH - 2
            } ?? false

            if mouseY >= winH - 4.0 || titlebarRevealed {
                self.fullscreenRetractTask?.cancel(); self.fullscreenRetractTask = nil
                if !self.windowState.isFullscreenMenuBarRevealed || abs(self.windowState.fullscreenMenuBarRevealOffset - menuBarH) > 0.5 {
                    self.windowState.isFullscreenMenuBarRevealed = true; self.windowState.fullscreenMenuBarRevealOffset = menuBarH; self.scheduleTrafficLightReassert()
                }
            } else if self.windowState.isFullscreenMenuBarRevealed {
                let topH = topChromeHeight(for: self.windowState, app: self.appState, includeReveal: false)
                if mouseY < winH - (menuBarH + topH + 20.0) {
                    if self.fullscreenRetractTask == nil {
                        self.fullscreenRetractTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(250))
                            guard !Task.isCancelled, let self else { return }
                            self.fullscreenRetractTask = nil
                            if self.windowState.isWindowFullscreen && !self.windowState.isTabFullscreen {
                                self.windowState.isFullscreenMenuBarRevealed = false; self.windowState.fullscreenMenuBarRevealOffset = 0
                            }
                        }
                    }
                } else { self.fullscreenRetractTask?.cancel(); self.fullscreenRetractTask = nil }
            }
            return event
        }
    }

    private func removeFullscreenMenuBarRevealMonitor() {
        fullscreenRetractTask?.cancel(); fullscreenRetractTask = nil
        if let m = fullscreenRevealMonitor { NSEvent.removeMonitor(m); fullscreenRevealMonitor = nil }
    }

    private func installAddressBarDismissMonitors() {
        mouseEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let win = self.nsWindow, self.windowState.isAddressBarFocused, event.window === win else { return event }
            if let hit = win.contentView?.hitTest(event.locationInWindow), hit is FocusAwareURLTextField || hit is NSTextView { return event }
            let loc = self.hostingView.convert(event.locationInWindow, from: nil)
            let pt = CGPoint(x: loc.x, y: self.hostingView.isFlipped ? loc.y : (self.hostingView.bounds.height - loc.y))
            let anchor = self.windowState.addressBarAnchorRect
            guard anchor.width > 10 && anchor.height > 10 else { return event }
            let dropHit = self.suggestionsDropdownFrame.width > 10 ? self.suggestionsDropdownFrame.insetBy(dx: -2, dy: -2) : .null
            if !anchor.insetBy(dx: -4, dy: -4).contains(pt) && !dropHit.contains(pt) { self.dismissAddressBarEditing() }
            return event
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .safariumWebViewDidReceiveFocus, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in if let self, self.windowState.isAddressBarFocused { self.dismissAddressBarEditing() } }
        })
        observers.append(nc.addObserver(forName: .safariumReclaimAddressBarFocus, object: nsWindow, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let win = self.nsWindow else { return }
                if self.windowState.isTabOverviewVisible { self.windowState.isTabOverviewVisible = false }
                if !self.windowState.isAddressBarFocused {
                    self.windowState.isAddressBarFocused = true
                    DispatchQueue.main.async { NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win) }
                }
            }
        })
    }

    private func installShortcutKeyMonitor() {
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, let win = self.nsWindow, event.window === win else { return event }
            if event.type == .flagsChanged {
                if self.isConfirmQuitHolding && !event.modifierFlags.contains(.command) { self.cancelConfirmQuitHold() }
                return event
            }
            if event.type == .keyUp {
                if (event.charactersIgnoringModifiers?.lowercased() ?? "") == "q" && self.isConfirmQuitHolding { self.cancelConfirmQuitHold(); return nil }
                return event
            }
            guard event.type == .keyDown else { return event }
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if mods == [.command] {
                switch key {
                case "q": guard self.appState.settingsStore.settings.confirmBeforeQuitting else { return event }
                    if !self.isConfirmQuitHolding { self.beginConfirmQuitHold() }; return nil
                case "l": self.windowState.isTabOverviewVisible = false; self.windowState.isAddressBarFocused = true
                    NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win); return nil
                case "f": if self.windowState.activeTab?.isStartPage != true && !self.windowState.isTabOverviewVisible {
                        self.windowState.isFindBarVisible = true; self.windowState.findBarFocusRequestID = UUID()
                    }; return nil
                case ",": self.appState.openSettings(); return nil
                default: if let n = Int(key), (1...9).contains(n) { self.appState.selectTabByNumber(n, in: self.windowState); return nil }
                }
            } else if mods == [.command, .shift] {
                if key == "l" { self.windowState.isSidebarVisible.toggle(); return nil }
                if key == "\\" || key == "|" {
                    self.appState.toggleTabOverview(in: self.windowState); return nil
                }
            }
            return event
        }
    }

    private func beginConfirmQuitHold() {
        cancelConfirmQuitHold(); isConfirmQuitHolding = true; windowState.confirmQuitProgress = 0; windowState.isConfirmQuitHUDVisible = true
        let start = CACurrentMediaTime()
        confirmQuitHoldTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isConfirmQuitHolding else { return }
                let p = min(1.0, max(0.0, (CACurrentMediaTime() - start) / 0.70))
                self.windowState.confirmQuitProgress = p
                if p >= 1.0 { self.isConfirmQuitHolding = false; self.windowState.isConfirmQuitHUDVisible = false; NSApp.terminate(nil); return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func cancelConfirmQuitHold() {
        confirmQuitHoldTask?.cancel(); confirmQuitHoldTask = nil
        if isConfirmQuitHolding { isConfirmQuitHolding = false }
        if windowState.isConfirmQuitHUDVisible { windowState.isConfirmQuitHUDVisible = false }
        if windowState.confirmQuitProgress != 0 { windowState.confirmQuitProgress = 0 }
    }

    private func dismissAddressBarEditing() {
        guard windowState.isAddressBarFocused else { return }
        appState.dismissAddressBarFocus(in: windowState); suggestionsDropdownFrame = .zero
        if let win = nsWindow, let first = win.firstResponder, first is NSTextView || first is NSTextField { win.makeFirstResponder(nil) }
    }

    func computeViewportRect() -> CGRect {
        let cb = nsWindow?.contentView?.bounds ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        if windowState.isTabFullscreen { return CGRect(x: 0, y: 0, width: max(1, cb.width), height: max(1, cb.height)) }
        let topH = topChromeHeight(for: windowState, app: appState, includeReveal: true)
        let leftX: CGFloat = windowState.isSidebarVisible ? (SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8) : 0
        return CGRect(x: leftX, y: topH, width: max(1, cb.width - leftX), height: max(1, cb.height - topH))
    }

    private func scheduleTrafficLightReassert() {
        positionTahoeTrafficLights()
        DispatchQueue.main.async { [weak self] in self?.positionTahoeTrafficLights() }
    }

    func syncViewportVisibilityAndRect(force: Bool = false, overrideTabOverviewVisible: Bool? = nil, overrideRevealForTabOverview: Bool? = nil) {
        let tab = windowState.activeTab, ready = tab?.engineHandle.map { adapter.isTabReadyToRevealViewport($0) } ?? false
        let ovVisible = overrideTabOverviewVisible ?? windowState.isTabOverviewVisible
        let ovReveal = overrideRevealForTabOverview ?? windowState.revealViewportForTabOverview
        let tabOverviewHidesViewport = ovVisible && !ovReveal
        let hide = (tab?.isStartPage ?? true) || !ready || tabOverviewHidesViewport || windowState.isCustomizeToolbarPresented || windowState.shouldHideViewportForSeparateFullscreen
        let changed = (lastViewportHiddenState != hide); lastViewportHiddenState = hide
        if hide { adapter.setViewportForceHidden(true, for: browserId) }
        else {
            adapter.setViewportForceHidden(false, for: browserId)
            let useComp = windowState.isTabFullscreen || (windowState.isWindowFullscreen && windowState.isFullscreenMenuBarRevealed)
            let rect = useComp ? computeViewportRect() : (adapter.currentAnchorViewportRect(for: browserId) ?? computeViewportRect())
            adapter.pushFallbackViewportRect(rect, visible: true, for: browserId, force: force && changed)
        }
        if changed || force { scheduleTrafficLightReassert() }
    }

    private func installViewportOcclusionObservers() {
        let forceSync: () -> Void = { [weak self] in self?.syncViewportVisibilityAndRect(force: true) }
        let softSync: () -> Void = { [weak self] in self?.syncViewportVisibilityAndRect(force: false) }
        windowState.$isTabOverviewVisible.removeDuplicates().sink { [weak self] v in
            self?.syncViewportVisibilityAndRect(force: false, overrideTabOverviewVisible: v)
        }.store(in: &cancellables)
        windowState.$revealViewportForTabOverview.removeDuplicates().sink { [weak self] v in
            self?.syncViewportVisibilityAndRect(force: v, overrideRevealForTabOverview: v)
        }.store(in: &cancellables)
        windowState.$isCustomizeToolbarPresented.removeDuplicates().sink { [weak self] p in self?.syncViewportVisibilityAndRect(force: !p) }.store(in: &cancellables)
        for p in [
            windowState.$isSidebarVisible.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$isFindBarVisible.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$tabs.map { _ in () }.eraseToAnyPublisher(),
            appState.settingsStore.$settings.map { _ in () }.eraseToAnyPublisher()
        ] { p.sink { _ in softSync() }.store(in: &cancellables) }
        for p in [
            windowState.$isWindowFullscreen.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$isTabFullscreen.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$isFullscreenMenuBarRevealed.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$fullscreenMenuBarRevealOffset.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$separateFullscreenTabIds.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$revealViewportSeparateFullscreenTabIds.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            windowState.$activeTabId.removeDuplicates().map { _ in () }.eraseToAnyPublisher()
        ] { p.sink { _ in forceSync() }.store(in: &cancellables) }
        softSync()
    }
}

// MARK: - Singleton Native UI Coordinator

@MainActor
private final class SafariumNativeUIController: NSObject {
    static var shared: SafariumNativeUIController?
    let settingsStore: SettingsStore
    let adapter: NativeChromiumEngineAdapter
    let appState: AppState
    private var hostsByBrowserId: [SafariumBrowserId: NativeBrowserWindowHost] = [:]
    private var browserIdByWindowId: [UUID: SafariumBrowserId] = [:]
    private var settingsWindowController: SettingsWindowController?
    private var terminateObserver: NSObjectProtocol?
    private let manageExtensionsMenuTag = 0x53414645

    @objc private func handleManageExtensionsMenuAction(_ sender: Any?) { appState.openExtensionsPage() }

    private func installManageExtensionsMenuItemIfNeeded() {
        guard let sub = NSApp.mainMenu?.items.first?.submenu, sub.item(withTag: manageExtensionsMenuTag) == nil,
              !sub.items.contains(where: { $0.title == "管理扩展..." || $0.title == "管理扩展…" || $0.title == "Manage Extensions..." }) else { return }
        let item = NSMenuItem(title: "管理扩展...", action: #selector(handleManageExtensionsMenuAction(_:)), keyEquivalent: "")
        item.target = self; item.tag = manageExtensionsMenuTag
        sub.insertItem(item, at: sub.items.firstIndex(where: { $0.keyEquivalent == "," }).map { $0 + 1 } ?? min(2, sub.items.count))
    }

    init(hostAPI: SafariumHostAPI) {
        let store = SettingsStore(), eng = NativeChromiumEngineAdapter(hostAPI: hostAPI), state = AppState(engine: eng, settingsStore: store)
        self.settingsStore = store; self.adapter = eng; self.appState = state
        super.init()
        store.applyAppAppearance(); try? eng.initialize(configuration: store.makeEngineConfiguration())

        terminateObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            PersistenceManager.shared.flushSync()
        }

        state.onOpenNewWindow = { [weak self, weak state] isPrivate, initialURL in
            if let self {
                if let createWin = self.adapter.hostAPI.create_browser_window {
                    let bId = (initialURL?.isEmpty == false)
                        ? (initialURL ?? "").withCString { createWin(isPrivate, $0) }
                        : createWin(isPrivate, nil)
                    if let existing = self.hostsByBrowserId[bId] { return existing.windowState }
                }
                return self.appState.registerWindow(isPrivate: isPrivate, initialURL: initialURL)
            }
            return (state ?? AppState(engine: eng, settingsStore: store)).registerWindow(isPrivate: isPrivate, initialURL: initialURL)
        }
        state.onOpenSettingsWindow = { [weak self] pane in
            guard let self else { return }
            if self.settingsWindowController == nil { self.settingsWindowController = SettingsWindowController(appState: self.appState) }
            self.settingsWindowController?.show(pane: pane)
        }
        state.onWindowShouldClose = { [weak self] winId in
            guard let self, let bId = self.browserIdByWindowId[winId] else { return }
            self.adapter.hostAPI.close_browser_window?(bId)
        }
        eng.onExtensionsUpdated = { [weak self] bId, actions in
            guard let self else { return }
            if let host = self.hostsByBrowserId[bId] ?? self.hostsByBrowserId.values.first { self.appState.updateNativeExtensions(actions, for: host.windowState) }
            else { self.appState.nativeExtensions = actions }
        }
        eng.onActiveWebpageNavigation = { [weak self] bId in self?.hostsByBrowserId[bId]?.syncViewportVisibilityAndRect(force: true) }
        state.onTriggerNativeExtensionAction = { [weak self] winId, extId, anchor in
            guard let self, let bId = self.browserIdByWindowId[winId] else { return }
            self.adapter.triggerExtensionAction(browserId: bId, extensionId: extId, anchorRectInWindowTopLeft: Self.clampAnchorRect(anchor, in: self.hostsByBrowserId[bId]?.nsWindow))
        }
        state.onOpenChromeWebStore = { [weak self] winId in
            guard let self, let bId = self.browserIdByWindowId[winId] else { return }; self.adapter.openChromeWebStore(in: bId)
        }
        state.onOpenExtensionsPage = { [weak self] winId in
            guard let self, let bId = self.browserIdByWindowId[winId] else { return }; self.adapter.openExtensionsPage(in: bId)
        }
        state.onSetNativeExtensionEnabled = { [weak self] winId, extId, enabled in
            guard let self, let bId = self.browserIdByWindowId[winId] else { return }; self.adapter.setExtensionEnabled(enabled, extensionId: extId, in: bId)
        }
        state.onUninstallNativeExtension = { [weak self] winId, extId in
            guard let self, let bId = self.browserIdByWindowId[winId] else { return }; self.adapter.uninstallExtension(extensionId: extId, in: bId)
        }
    }

    private static func clampAnchorRect(_ r: CGRect, in win: NSWindow?) -> CGRect {
        let cb = win?.contentView?.bounds ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        if r.width <= 1 || r.height <= 1 { return CGRect(x: max(16, cb.width - 180), y: 8, width: 36, height: 36) }
        return CGRect(x: max(0, min(r.origin.x, max(0, cb.width - r.width))), y: max(0, min(r.origin.y, max(0, cb.height - r.height))), width: r.width, height: r.height)
    }

    func onEngineReady(_ info: SafariumEngineInfo) { adapter.handleEngineReady(info) }

    func onBrowserCreated(browserId: SafariumBrowserId, nsWindow: NSWindow, isPrivate: Bool) {
        guard hostsByBrowserId[browserId] == nil else { return }
        adapter.activeBrowserId = browserId
        let winState = BrowserWindowState(isPrivate: isPrivate, appState: appState)
        appState.windows.append(winState); appState.activeWindowId = winState.id; browserIdByWindowId[winState.id] = browserId
        hostsByBrowserId[browserId] = NativeBrowserWindowHost(browserId: browserId, nsWindow: nsWindow, appState: appState, windowState: winState, adapter: adapter)
        adapter.refreshExtensions(for: browserId); installManageExtensionsMenuItemIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.installManageExtensionsMenuItemIfNeeded() }
    }

    func onBrowserClosing(browserId: SafariumBrowserId) {
        guard let host = hostsByBrowserId.removeValue(forKey: browserId) else { return }
        browserIdByWindowId.removeValue(forKey: host.windowState.id); adapter.activeHostTabIdByBrowser.removeValue(forKey: browserId)
        host.teardown(); appState.unregisterWindow(host.windowState)
        if adapter.activeBrowserId == browserId { adapter.activeBrowserId = hostsByBrowserId.keys.first ?? 0 }
    }

    func onBrowserFocusChanged(browserId: SafariumBrowserId, isKey: Bool) { hostsByBrowserId[browserId]?.handleFocusChanged(isKey: isKey) }

    func onTabInserted(browserId: SafariumBrowserId, tabId: SafariumTabId, index: Int, isActive: Bool, isPinned: Bool, initialURL: String) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState; adapter.isSyncingFromHost = true; defer { adapter.isSyncingFromHost = false }
        let displayURL = NativeChromiumEngineAdapter.isNativeNewTabURL(initialURL) ? SafariumURL.startPage : initialURL
        let reg = adapter.registerHostTab(browserId: browserId, tabId: tabId, initialURL: displayURL)
        if isActive { adapter.activeHostTabIdByBrowser[browserId] = tabId }
        if adapter.isCreatingEngineTabFromSwift { return }
        if let idx = win.tabs.firstIndex(where: { $0.engineHandle == reg.handle }) {
            appState.registerNativeEngineHandle(reg.handle, windowId: win.id, tabId: win.tabs[idx].id); win.tabs[idx].isPinned = isPinned
            if isActive { win.activeTabId = win.tabs[idx].id; win.selectedTabGroupId = win.tabs[idx].groupId }
            return
        }
        let tab = TabItem(engineHandle: reg.handle, urlString: displayURL, title: SafariumURL.isStartPage(displayURL) ? "起始页" : "", isPinned: isPinned, isPrivate: win.isPrivate, groupId: win.selectedTabGroupId)
        win.tabs.insert(tab, at: max(0, min(index, win.tabs.count))); appState.registerNativeEngineHandle(reg.handle, windowId: win.id, tabId: tab.id)
        if isActive || win.activeTabId == nil {
            win.activeTabId = tab.id
            if SafariumURL.isStartPage(displayURL) && win.tabs.count == 1 {
                win.isAddressBarFocused = true; adapter.setViewportForceHidden(true, for: browserId)
            } else if !SafariumURL.isStartPage(displayURL) {
                adapter.setViewportForceHidden(false, for: browserId)
                if let b = host.nsWindow?.contentView?.bounds, b.width > 10, b.height > 60 {
                    let topH = SafariMetrics.Toolbar.height
                    adapter.pushFallbackViewportRect(CGRect(x: 0, y: topH, width: b.width, height: max(1, b.height - topH)), visible: true, for: browserId)
                }
            }
        }
    }

    func onTabActivated(browserId: SafariumBrowserId, oldTabId: SafariumTabId, newTabId: SafariumTabId, newIndex: Int) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState; adapter.activeHostTabIdByBrowser[browserId] = newTabId
        adapter.isSyncingFromHost = true; defer { adapter.isSyncingFromHost = false }
        if let handle = adapter.handle(forTabId: newTabId), let tab = win.tabs.first(where: { $0.engineHandle == handle }) {
            win.activeTabId = tab.id
            if win.selectedTabGroupId != tab.groupId { win.selectedTabGroupId = tab.groupId }
            if tab.isStartPage { adapter.setViewportForceHidden(true, for: browserId) }
            else { adapter.showTab(handle); host.syncViewportVisibilityAndRect(force: true) }
        }
    }

    func onTabMoved(browserId: SafariumBrowserId, tabId: SafariumTabId, fromIndex: Int, toIndex: Int) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState; guard fromIndex >= 0, fromIndex < win.tabs.count else { return }
        let item = win.tabs.remove(at: fromIndex); win.tabs.insert(item, at: max(0, min(toIndex, win.tabs.count)))
    }

    func onTabRemoved(browserId: SafariumBrowserId, tabId: SafariumTabId, oldIndex: Int) {
        guard let host = hostsByBrowserId[browserId] else { return }
        let win = host.windowState; adapter.isSyncingFromHost = true; defer { adapter.isSyncingFromHost = false }
        if let handle = adapter.unregisterHostTab(tabId: tabId) {
            appState.unregisterNativeEngineHandle(handle)
            if let idx = win.tabs.firstIndex(where: { $0.engineHandle == handle }) {
                let removedId = win.tabs[idx].id, visPos = win.visibleTabs.firstIndex(where: { $0.id == removedId }) ?? 0
                appState.setThumbnail(nil, for: removedId)
                win.separateFullscreenTabIds.remove(removedId); win.unblurredSeparateFullscreenTabIds.remove(removedId)
                win.revealViewportSeparateFullscreenTabIds.remove(removedId); win.separateFullscreenSnapshots.removeValue(forKey: removedId)
                win.tabs.remove(at: idx)
                if win.activeTabId == removedId || win.activeTabId == nil {
                    let remVis = win.visibleTabs
                    win.activeTabId = !remVis.isEmpty ? remVis[min(visPos, remVis.count - 1)].id : (win.tabs.isEmpty ? nil : win.tabs[min(idx, win.tabs.count - 1)].id)
                    win.selectedTabGroupId = win.activeTab?.groupId
                }
            }
        }
    }

    func onTabPinnedChanged(browserId: SafariumBrowserId, tabId: SafariumTabId, isPinned: Bool) {
        guard let host = hostsByBrowserId[browserId], let handle = adapter.handle(forTabId: tabId),
              let idx = host.windowState.tabs.firstIndex(where: { $0.engineHandle == handle }) else { return }
        host.windowState.tabs[idx].isPinned = isPinned
    }

    func onShutdown() {
        PersistenceManager.shared.flushSync()
        if let obs = terminateObserver { NotificationCenter.default.removeObserver(obs); terminateObserver = nil }
        hostsByBrowserId.values.forEach { $0.teardown() }; hostsByBrowserId.removeAll(); browserIdByWindowId.removeAll()
        settingsWindowController?.close(); settingsWindowController = nil; adapter.shutdown(); Self.shared = nil
    }
}

// MARK: - Exported C ABI Entry Point

private func cStr(_ p: UnsafePointer<CChar>?) -> String { p.map { String(cString: $0) } ?? "" }
private func unwrapCtrl(_ ptr: UnsafeMutableRawPointer) -> SafariumNativeUIController { Unmanaged<SafariumNativeUIController>.fromOpaque(ptr).takeUnretainedValue() }

@_cdecl("SafariumUIEntryPoint")
public func SafariumUIEntryPoint(_ hostAPIPtr: UnsafePointer<SafariumHostAPI>?, _ outUIAPIPtr: UnsafeMutablePointer<SafariumUIAPI>?) -> Bool {
    guard let hostAPIPtr, let outUIAPIPtr else { NSLog("[SafariumUI] SafariumUIEntryPoint rejected: NULL hostAPI or outUIAPI pointer"); return false }
    let hostAPI = hostAPIPtr.pointee
    return MainActor.assumeIsolated {
        guard NativeChromiumEngineAdapter.validateHostABI(hostAPI) else {
            NSLog("[SafariumUI] ABI mismatch: version=%u (expected %u) size=%u (expected %zu)", hostAPI.abi_version, SAFARIUM_ABI_VERSION, hostAPI.struct_size, MemoryLayout<SafariumHostAPI>.size)
            return false
        }
        let ctrl = SafariumNativeUIController(hostAPI: hostAPI); SafariumNativeUIController.shared = ctrl
        var api = SafariumUIAPI(); api.abi_version = SAFARIUM_ABI_VERSION; api.struct_size = UInt32(MemoryLayout<SafariumUIAPI>.size); api.user_data = Unmanaged.passUnretained(ctrl).toOpaque()
        api.on_engine_ready = { ud, p in if let ud, let p { MainActor.assumeIsolated { unwrapCtrl(ud).onEngineReady(p.pointee) } } }
        api.on_browser_created = { ud, b, w, priv in if let ud, let w { let nw = Unmanaged<NSWindow>.fromOpaque(w).takeUnretainedValue(); MainActor.assumeIsolated { unwrapCtrl(ud).onBrowserCreated(browserId: b, nsWindow: nw, isPrivate: priv) } } }
        api.on_browser_closing = { ud, b in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).onBrowserClosing(browserId: b) } } }
        api.on_browser_focus_changed = { ud, b, k in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).onBrowserFocusChanged(browserId: b, isKey: k) } } }
        api.on_tab_inserted = { ud, b, t, i, act, pin, u in if let ud { let s = cStr(u); MainActor.assumeIsolated { unwrapCtrl(ud).onTabInserted(browserId: b, tabId: t, index: Int(i), isActive: act, isPinned: pin, initialURL: s) } } }
        api.on_tab_activated = { ud, b, o, n, i in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).onTabActivated(browserId: b, oldTabId: o, newTabId: n, newIndex: Int(i)) } } }
        api.on_tab_moved = { ud, b, t, f, to in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).onTabMoved(browserId: b, tabId: t, fromIndex: Int(f), toIndex: Int(to)) } } }
        api.on_tab_removed = { ud, b, t, i in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).onTabRemoved(browserId: b, tabId: t, oldIndex: Int(i)) } } }
        api.on_tab_pinned_changed = { ud, b, t, pin in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).onTabPinnedChanged(browserId: b, tabId: t, isPinned: pin) } } }
        api.on_tab_navigation_state_changed = { ud, b, s in if let ud, let s { MainActor.assumeIsolated { unwrapCtrl(ud).adapter.handleTabNavigationStateChanged(browserId: b, state: s.pointee) } } }
        api.on_tab_favicon_updated = { ud, _, t, f, bytes, len in if let ud { let fav = f.map { String(cString: $0) }; let d = (bytes != nil && len > 0) ? Data(bytes: bytes!, count: len) : nil; MainActor.assumeIsolated { unwrapCtrl(ud).adapter.handleTabFaviconUpdated(tabId: t, faviconURL: fav, pngData: d) } } }
        api.on_tab_hover_url = { ud, _, t, u in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).adapter.handleTabHoverURL(tabId: t, url: u.map { String(cString: $0) }) } } }
        api.on_tab_web_contents_focused = { ud, _, t in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).adapter.handleTabWebContentsFocused(tabId: t) } } }
        api.on_find_result = { ud, _, t, a, m, fin in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).adapter.handleFindResult(tabId: t, activeMatch: Int(a), matchCount: Int(m), isFinal: fin) } } }
        api.on_extensions_changed = { ud, b, ptr, cnt in
            guard let ud else { return }
            var actions: [NativeChromeExtensionAction] = []
            if let ptr, cnt > 0 {
                actions.reserveCapacity(cnt)
                for it in UnsafeBufferPointer(start: ptr, count: cnt) {
                    let png = (it.icon_png_bytes != nil && it.icon_png_len > 0) ? Data(bytes: it.icon_png_bytes!, count: it.icon_png_len) : nil
                    actions.append(NativeChromeExtensionAction(id: cStr(it.id), name: cStr(it.name), version: cStr(it.version), description: cStr(it.description), badgeText: cStr(it.badge_text), badgeBackgroundRGBA: it.badge_bg_rgba, tooltip: cStr(it.tooltip), iconPNGData: png, isEnabled: it.is_enabled, hasPopup: it.has_popup, isPinned: it.is_pinned))
                }
            }
            MainActor.assumeIsolated { unwrapCtrl(ud).adapter.handleExtensionsChanged(browserId: b, items: actions) }
        }
        api.on_download_updated = { ud, p in if let ud, let p { MainActor.assumeIsolated { unwrapCtrl(ud).adapter.handleDownloadUpdated(p.pointee) } } }
        api.on_shutdown = { ud in if let ud { MainActor.assumeIsolated { unwrapCtrl(ud).onShutdown() } } }
        outUIAPIPtr.pointee = api
        return true
    }
}
#endif
