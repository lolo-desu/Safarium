import AppKit
import Combine
import SwiftUI

// MARK: - Display Placement Helper (Supports SAFARIUM_LAUNCH_DISPLAY=secondary)

public enum SafariumWindowPlacement {
    public static var prefersSecondaryDisplay: Bool {
        ProcessInfo.processInfo.environment["SAFARIUM_LAUNCH_DISPLAY"]?.lowercased() == "secondary"
    }

    public static func targetScreen() -> NSScreen? {
        if prefersSecondaryDisplay {
            // Secondary display in dual-monitor setup (x >= 2048 or any non-primary screen)
            if let rightScreen = NSScreen.screens.first(where: { $0.frame.origin.x >= 2048 }) {
                return rightScreen
            }
            if let nonMain = NSScreen.screens.first(where: { $0 != NSScreen.main && $0.frame.origin != .zero }) {
                return nonMain
            }
            if NSScreen.screens.count > 1 {
                return NSScreen.screens[1]
            }
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    public static func centeredFrame(size: NSSize, cascadeIndex: Int = 0) -> NSRect {
        guard let screen = targetScreen() else {
            return NSRect(x: 120, y: 120, width: size.width, height: size.height)
        }
        let visible = screen.visibleFrame
        let clampedW = min(size.width, max(SafariMetrics.Window.minWidth, visible.width - 28))
        let clampedH = min(size.height, max(SafariMetrics.Window.minHeight, visible.height - 28))
        let offset = CGFloat(cascadeIndex % 6) * 24.0
        let x = visible.origin.x + floor((visible.width - clampedW) / 2.0) + offset
        let y = visible.origin.y + floor((visible.height - clampedH) / 2.0) - offset
        return NSRect(x: x, y: max(visible.origin.y + 8, y), width: clampedW, height: clampedH)
    }
}

// MARK: - Custom NSWindow with Pixel-Exact macOS 26 Tahoe Traffic Lights

public final class SafariBrowserWindow: NSWindow {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    public override var isKeyWindow: Bool {
        AppState.forceActiveAppearance ? true : super.isKeyWindow
    }

    public override var isMainWindow: Bool {
        AppState.forceActiveAppearance ? true : super.isMainWindow
    }

    public func refreshActiveAppearanceIfNeeded() {
        guard AppState.forceActiveAppearance else { return }
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(type)?.needsDisplay = true
        }
        viewsNeedDisplay = true
        displayIfNeeded()
    }

    public func positionTahoeTrafficLights() {
        let buttons: [(NSWindow.ButtonType, CGFloat)] = [
            (.closeButton, SafariMetrics.Window.trafficLightOriginX),
            (.miniaturizeButton, SafariMetrics.Window.trafficLightOriginX + SafariMetrics.Window.trafficLightSpacing),
            (.zoomButton, SafariMetrics.Window.trafficLightOriginX + SafariMetrics.Window.trafficLightSpacing * 2)
        ]

        let targetCenterYFromTop = SafariMetrics.Window.trafficLightCenterY
        let winHeight = frame.height

        for (type, originX) in buttons {
            guard let btn = standardWindowButton(type), let superview = btn.superview else { continue }
            superview.clipsToBounds = false
            superview.superview?.clipsToBounds = false

            let btnSize = btn.frame.size
            // Align button's visual center cleanly with cy = 26.0 pt and x = 18/41/64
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

    public override func layoutIfNeeded() {
        super.layoutIfNeeded()
        positionTahoeTrafficLights()
    }

    public override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        positionTahoeTrafficLights()
    }

    public override func becomeKey() {
        super.becomeKey()
        positionTahoeTrafficLights()
    }

    public override func resignKey() {
        super.resignKey()
        positionTahoeTrafficLights()
    }
}

// MARK: - SafariWindowController

@MainActor
public final class SafariWindowController: NSWindowController, NSWindowDelegate {
    public let appState: AppState
    public let windowState: BrowserWindowState
    private let browserWindow: SafariBrowserWindow
    private var suggestionsDropdownFrame: CGRect = .zero
    private var mouseEventMonitor: Any?
    private var cefFocusObserver: NSObjectProtocol?

    public init(appState: AppState, windowState: BrowserWindowState, cascadeIndex: Int = 0) {
        self.appState = appState
        self.windowState = windowState

        let defaultSize = NSSize(
            width: SafariumWindowPlacement.prefersSecondaryDisplay ? 1250 : SafariMetrics.Window.defaultWidth,
            height: SafariumWindowPlacement.prefersSecondaryDisplay ? 760 : SafariMetrics.Window.defaultHeight
        )
        let frame = SafariumWindowPlacement.centeredFrame(size: defaultSize, cascadeIndex: cascadeIndex)

        let window = SafariBrowserWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // Explicitly apply global frame after init so AppKit does not clamp secondary-display windows onto primary screen
        window.setFrame(frame, display: false)
        window.minSize = NSSize(width: SafariMetrics.Window.minWidth, height: SafariMetrics.Window.minHeight)
        window.title = windowState.isPrivate ? "Safarium — 无痕浏览" : "Safarium"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.collectionBehavior = [.fullScreenPrimary, .managed]

        self.browserWindow = window
        super.init(window: window)

        let rootView = SafariRootWindowView(
            appState: appState,
            windowState: windowState,
            onSuggestionsFrameChanged: { [weak self] rect in
                self?.suggestionsDropdownFrame = rect
            }
        )
        .modifier(ForceActiveAppearanceModifier())
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.safeAreaRegions = []
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView
        window.delegate = self

        installAddressBarDismissMonitors()

        // Match native macOS 26 Safari (`active/01`, `02`): a fresh Start Page window defaults to
        // focused Smart Search pill with Tahoe blue focus ring and blinking caret.
        if windowState.activeTab?.isStartPage == true, windowState.visibleTabs.count <= 1 {
            windowState.isAddressBarFocused = true
        }

        DispatchQueue.main.async { [weak window] in
            window?.positionTahoeTrafficLights()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func installAddressBarDismissMonitors() {
        // Click ANYWHERE outside the address pill & suggestions overlay immediately cancels editing
        mouseEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self,
                  self.windowState.isAddressBarFocused,
                  event.window === self.browserWindow
            else {
                return event
            }
            // Never dismiss if the click hit the URL text field, its field editor, or the pill click catcher
            if let contentView = self.browserWindow.contentView,
               let hitView = contentView.hitTest(event.locationInWindow),
               hitView is FocusAwareURLTextField || hitView is NSTextView || hitView is AddressPillClickNSView
            {
                return event
            }

            let contentHeight = self.browserWindow.contentView?.bounds.height ?? self.browserWindow.frame.height
            let ptInRoot = CGPoint(
                x: event.locationInWindow.x,
                y: contentHeight - event.locationInWindow.y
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

        // CEF webpage focus notification (`@cef-core` #119) also immediately exits address bar editing
        cefFocusObserver = NotificationCenter.default.addObserver(
            forName: .safariumWebViewDidReceiveFocus,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.windowState.isAddressBarFocused else { return }
                self.dismissAddressBarEditing()
            }
        }
    }

    private func removeAddressBarDismissMonitors() {
        if let monitor = mouseEventMonitor {
            NSEvent.removeMonitor(monitor)
            mouseEventMonitor = nil
        }
        if let observer = cefFocusObserver {
            NotificationCenter.default.removeObserver(observer)
            cefFocusObserver = nil
        }
    }

    public func dismissAddressBarEditing() {
        guard windowState.isAddressBarFocused else { return }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.90)) {
            appState.dismissAddressBarFocus(in: windowState)
        }
        suggestionsDropdownFrame = .zero
        if let first = browserWindow.firstResponder, first is NSTextView || first is NSTextField {
            browserWindow.makeFirstResponder(nil)
        }
    }

    public func presentWindow() {
        if SafariumWindowPlacement.prefersSecondaryDisplay,
           let target = SafariumWindowPlacement.targetScreen(),
           !target.frame.intersects(browserWindow.frame)
        {
            let targetFrame = SafariumWindowPlacement.centeredFrame(size: browserWindow.frame.size)
            browserWindow.setFrame(targetFrame, display: true)
        }
        browserWindow.positionTahoeTrafficLights()
        if SafariumWindowPlacement.prefersSecondaryDisplay {
            // Do NOT steal focus from user's primary display apps during automated secondary-display testing
            browserWindow.orderFront(nil)
        } else {
            browserWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        DispatchQueue.main.async { [weak self] in
            self?.browserWindow.positionTahoeTrafficLights()
            self?.browserWindow.refreshActiveAppearanceIfNeeded()
        }
    }

    // MARK: - NSWindowDelegate

    public func windowDidBecomeKey(_ notification: Notification) {
        appState.activeWindowId = windowState.id
        browserWindow.positionTahoeTrafficLights()
    }

    public func windowDidResignKey(_ notification: Notification) {
        browserWindow.positionTahoeTrafficLights()
    }

    public func windowDidUpdate(_ notification: Notification) {
        browserWindow.positionTahoeTrafficLights()
    }

    public func windowDidResize(_ notification: Notification) {
        browserWindow.positionTahoeTrafficLights()
    }

    public func windowDidEndLiveResize(_ notification: Notification) {
        browserWindow.positionTahoeTrafficLights()
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
        browserWindow.positionTahoeTrafficLights()
    }

    public func windowWillClose(_ notification: Notification) {
        removeAddressBarDismissMonitors()
        appState.unregisterWindow(windowState)
    }
}

// MARK: - SettingsWindowController (Cmd+,)

private final class SafariSettingsWindow: NSWindow {
    override var isKeyWindow: Bool {
        AppState.forceActiveAppearance ? true : super.isKeyWindow
    }

    override var isMainWindow: Bool {
        AppState.forceActiveAppearance ? true : super.isMainWindow
    }

    /// Aligns Settings window traffic lights with native macOS 26 Safari Settings (`12-settings-tabs.png`):
    /// x = 8 / 28 / 48 pt (20 pt step), y = 8 pt from top (center cy = 15.0 pt).
    func positionSettingsTrafficLights() {
        let buttons: [(NSWindow.ButtonType, CGFloat)] = [
            (.closeButton, 8.0),
            (.miniaturizeButton, 28.0),
            (.zoomButton, 48.0)
        ]
        let targetCenterYFromTop: CGFloat = 15.0
        let winHeight = frame.height

        for (type, originX) in buttons {
            guard let btn = standardWindowButton(type), let superview = btn.superview else { continue }
            superview.clipsToBounds = false
            superview.superview?.clipsToBounds = false

            let btnSize = btn.frame.size
            let targetCenterX = originX + 7.0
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

    override func layoutIfNeeded() {
        super.layoutIfNeeded()
        positionSettingsTrafficLights()
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        positionSettingsTrafficLights()
    }

    override func becomeKey() {
        super.becomeKey()
        positionSettingsTrafficLights()
    }

    override func resignKey() {
        super.resignKey()
        positionSettingsTrafficLights()
    }

    func refreshActiveAppearanceIfNeeded() {
        guard AppState.forceActiveAppearance else { return }
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(type)?.needsDisplay = true
        }
        viewsNeedDisplay = true
        displayIfNeeded()
    }
}

private struct ForceActiveAppearanceModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if AppState.forceActiveAppearance {
            content.environment(\.controlActiveState, .active)
        } else {
            content
        }
    }
}

@MainActor
public final class SettingsWindowController: NSWindowController {
    private let appState: AppState
    private var paneCancellable: AnyCancellable?

    /// Exact native macOS 26 Safari Settings pane heights measured from `docs/safari-ref/active/11..16` (all `836 pt` wide).
    private static func nativeSize(for pane: SettingsPaneKind) -> NSSize {
        let width = SafariMetrics.Settings.nativeWindowWidth // 836 pt
        let height: CGFloat = switch pane {
        case .general: 509
        case .tabs: 465
        case .search: 354
        case .privacy: 340
        case .extensions: 600
        case .advanced: 538
        }
        return NSSize(width: width, height: height)
    }

    public init(appState: AppState) {
        self.appState = appState
        let size = Self.nativeSize(for: appState.selectedSettingsPane)
        let frame = SafariumWindowPlacement.centeredFrame(size: size)

        let window = SafariSettingsWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.setFrame(frame, display: false)
        window.title = "设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true

        let view = SettingsWindowView(appState: appState, settingsStore: appState.settingsStore)
            .modifier(ForceActiveAppearanceModifier())
        let hostingView = NSHostingView(rootView: view)
        hostingView.safeAreaRegions = []
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView

        super.init(window: window)

        paneCancellable = appState.$selectedSettingsPane
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] pane in
                self?.resizeForPane(pane, animated: true)
            }

        DispatchQueue.main.async { [weak window] in
            window?.positionSettingsTrafficLights()
        }
    }

    private func resizeForPane(_ pane: SettingsPaneKind, animated: Bool) {
        guard let win = window else { return }
        let target = Self.nativeSize(for: pane)
        var newFrame = win.frame
        let topY = newFrame.maxY
        newFrame.size = target
        newFrame.origin.y = topY - target.height
        if abs(win.frame.width - newFrame.width) > 0.5 || abs(win.frame.height - newFrame.height) > 0.5 {
            win.setFrame(newFrame, display: true, animate: animated)
            (win as? SafariSettingsWindow)?.positionSettingsTrafficLights()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func show(pane: SettingsPaneKind? = nil) {
        if let pane {
            appState.selectedSettingsPane = pane
        }
        resizeForPane(appState.selectedSettingsPane, animated: false)
        if SafariumWindowPlacement.prefersSecondaryDisplay,
           let win = window,
           let target = SafariumWindowPlacement.targetScreen(),
           !target.frame.intersects(win.frame)
        {
            let targetFrame = SafariumWindowPlacement.centeredFrame(size: win.frame.size)
            win.setFrame(targetFrame, display: true)
        }
        (window as? SafariSettingsWindow)?.positionSettingsTrafficLights()
        if SafariumWindowPlacement.prefersSecondaryDisplay {
            window?.orderFront(nil)
            (window as? SafariSettingsWindow)?.refreshActiveAppearanceIfNeeded()
        } else {
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        DispatchQueue.main.async { [weak self] in
            (self?.window as? SafariSettingsWindow)?.positionSettingsTrafficLights()
        }
    }
}

// MARK: - Root SwiftUI Window Composition

public struct SafariRootWindowView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var onSuggestionsFrameChanged: (CGRect) -> Void

    public init(
        appState: AppState,
        windowState: BrowserWindowState,
        onSuggestionsFrameChanged: @escaping (CGRect) -> Void = { _ in }
    ) {
        self.appState = appState
        self.windowState = windowState
        self.onSuggestionsFrameChanged = onSuggestionsFrameChanged
    }

    private var settings: BrowserSettings {
        appState.settingsStore.settings
    }

    private var activeTab: TabItem? {
        windowState.activeTab
    }

    private var showSeparateTabBar: Bool {
        guard settings.tabBarLayout == .separate else { return false }
        return settings.alwaysShowTabBar || windowState.visibleTabs.count > 1
    }

    private var topChromeHeight: CGFloat {
        var h = SafariMetrics.Toolbar.height
        if showSeparateTabBar {
            h += SafariMetrics.TabBar.separateTotalHeight
        }
        if windowState.isFindBarVisible {
            h += SafariMetrics.Overlays.findBarHeight
        }
        return h
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                // Floating macOS 26 Tahoe Liquid Glass Sidebar (SafariSidebarView renders its own 7pt inset & r=18 glass card)
                if windowState.isSidebarVisible {
                    SafariSidebarView(appState: appState, windowState: windowState)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                        .zIndex(5)
                }

                // Main Content + Top Liquid Glass Chrome
                ZStack(alignment: .top) {
                    mainViewport
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Tab Overview Overlay (Shift+Cmd+\) — extends full-bleed behind 52pt toolbar so no scrollbar peeks at y=0..52
                    if windowState.isTabOverviewVisible {
                        TabOverviewView(appState: appState, windowState: windowState)
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                            .zIndex(3.5)
                    }

                    // Top Liquid Glass Chrome (Toolbar + optional Separate Tab Bar + optional Find Bar)
                    VStack(spacing: 0) {
                        SafariToolbarView(appState: appState, windowState: windowState)

                        if showSeparateTabBar && !windowState.isTabOverviewVisible {
                            SafariSeparateTabBarView(appState: appState, windowState: windowState)
                        }

                        if windowState.isFindBarVisible && !windowState.isTabOverviewVisible {
                            SafariFindBarView(appState: appState, windowState: windowState)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .background {
                        topChromeBackdrop
                    }
                    .zIndex(4)

                    // Customize Toolbar Modular Sheet (flush at y=52pt, 26pt L/R inset, matching 10-customize-toolbar-sheet.png)
                    if windowState.isCustomizeToolbarPresented {
                        ZStack(alignment: .top) {
                            Color.black.opacity(0.18)
                                .ignoresSafeArea()
                                .onTapGesture {
                                    withAnimation(SafariAnimation.popover) {
                                        windowState.isCustomizeToolbarPresented = false
                                    }
                                }

                            CustomizeToolbarSheet(appState: appState, windowState: windowState)
                                .padding(.top, showSeparateTabBar
                                    ? (SafariMetrics.Toolbar.height + SafariMetrics.TabBar.separateTotalHeight)
                                    : SafariMetrics.Toolbar.height)
                                .padding(.horizontal, 26)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .zIndex(8)
                    }

                    // Bottom-left Hover URL Status Pill
                    if let hoverURL = windowState.hoverURL, !hoverURL.isEmpty, !windowState.isTabOverviewVisible {
                        VStack {
                            Spacer()
                            HStack {
                                HoverURLStatusPill(urlString: hoverURL)
                                Spacer()
                            }
                        }
                        .zIndex(7)
                    }

                    // Transient Toast Pill
                    if let toast = windowState.statusToastMessage {
                        SafariToastPill(message: toast)
                            .padding(.top, topChromeHeight + 12)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .zIndex(9)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // Window-level Floating Search Suggestions Popover (always above CEF & 0.0pt toolbar displacement!)
            SafariSearchSuggestionsOverlay(
                appState: appState,
                windowState: windowState,
                onDropdownFrameChanged: onSuggestionsFrameChanged
            )
            .zIndex(12)
        }
        .coordinateSpace(name: "SafariWindowRoot")
        .background(SafariColors.startPageBackground)
        .ignoresSafeArea(.all)
        .onChange(of: windowState.activeTabId) { _, _ in
            if windowState.isAddressBarFocused {
                appState.dismissAddressBarFocus(in: windowState)
            }
        }
        .animation(SafariAnimation.sidebarToggle, value: windowState.isSidebarVisible)
        .animation(SafariAnimation.tabSwitch, value: showSeparateTabBar)
        .animation(SafariAnimation.popover, value: windowState.isFindBarVisible)
        .sheet(item: $windowState.pendingJSDialog) { request in
            JSDialogSheetView(request: request) {
                windowState.pendingJSDialog = nil
            }
        }
        .sheet(item: $windowState.pendingHTTPAuth) { request in
            HTTPAuthSheetView(request: request) {
                windowState.pendingHTTPAuth = nil
            }
        }
    }

    @ViewBuilder
    private var mainViewport: some View {
        if let tab = activeTab, tab.isStartPage {
            // Start Page extends full-bleed behind the translucent Liquid Glass toolbar
            // (StartPageView already applies its own top scroll inset for the 52pt / 90pt chrome).
            StartPageView(appState: appState, windowState: windowState)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                Color.clear.frame(height: topChromeHeight)
                CEFWebViewContainer(
                    tabHandle: activeTab?.engineHandle,
                    engine: appState.engine
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .transaction { $0.animation = nil }
        }
    }

    @ViewBuilder
    private var topChromeBackdrop: some View {
        let isOnStartPage = (activeTab?.isStartPage ?? true) || windowState.isTabOverviewVisible
        if isOnStartPage {
            // 100% seamless transparent chrome over Start Page & Tab Overview
            Color.clear
                .allowsHitTesting(false)
        } else {
            ZStack {
                Color(nsColor: .textBackgroundColor)
                    .opacity(0.96)
                if windowState.isPrivate {
                    SafariColors.privateModeChromeTint
                }
            }
            .allowsHitTesting(false)
        }
    }
}
