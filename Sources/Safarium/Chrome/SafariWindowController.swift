import AppKit
import Combine
import QuartzCore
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
            if superview.clipsToBounds {
                superview.clipsToBounds = false
            }
            if superview.superview?.clipsToBounds == true {
                superview.superview?.clipsToBounds = false
            }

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
            // Never dismiss if the click hit the URL text field or its active field editor
            if let contentView = self.browserWindow.contentView,
               let hitView = contentView.hitTest(event.locationInWindow),
               hitView is FocusAwareURLTextField || hitView is NSTextView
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
        appState.dismissAddressBarFocus(in: windowState)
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
            guard let self else { return }
            self.browserWindow.positionTahoeTrafficLights()
            self.browserWindow.refreshActiveAppearanceIfNeeded()
            if self.windowState.isAddressBarFocused {
                NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: self.browserWindow)
            }
        }
    }

    // MARK: - NSWindowDelegate

    public func windowDidBecomeKey(_ notification: Notification) {
        appState.activeWindowId = windowState.id
        browserWindow.positionTahoeTrafficLights()
        if windowState.isAddressBarFocused {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.windowState.isAddressBarFocused else { return }
                NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: self.browserWindow)
            }
        }
    }

    public func windowDidResignKey(_ notification: Notification) {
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
            if superview.clipsToBounds {
                superview.clipsToBounds = false
            }
            if superview.superview?.clipsToBounds == true {
                superview.superview?.clipsToBounds = false
            }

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

    /// Delegates to `SettingsWindowView.nativeWindowSize(for:)` (single source of truth for all native 836pt Settings panes).
    private static func nativeSize(for pane: SettingsPaneKind) -> NSSize {
        SettingsWindowView.nativeWindowSize(for: pane)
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
        guard abs(win.frame.width - newFrame.width) > 0.5 || abs(win.frame.height - newFrame.height) > 0.5 else {
            return
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                win.animator().setFrame(newFrame, display: true)
            } completionHandler: { [weak win] in
                Task { @MainActor in
                    (win as? SafariSettingsWindow)?.positionSettingsTrafficLights()
                }
            }
        } else {
            win.setFrame(newFrame, display: true, animate: false)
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

    // Lightweight 1-screen GPU-composited horizontal tab-switch slide state
    @State private var slideActiveToken: UUID? = nil
    @State private var outgoingOffsetX: CGFloat = 0
    @State private var incomingOffsetX: CGFloat = 0
    @State private var slideCleanupTask: Task<Void, Never>? = nil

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

    private var isShowingWebpage: Bool {
        !(activeTab?.isStartPage ?? true)
            && !windowState.isTabOverviewVisible
            && !windowState.shouldHideViewportForSeparateFullscreen
    }

    #if SAFARIUM_NATIVE_FRAMEWORK
    /// True once Chromium has committed a real non-newtab URL for the active tab.
    /// While `false` (leaving Start Page before first commit), we paint a clean neutral canvas
    /// so Chrome's underlying New Tab Page can never flash through.
    private var isNativeViewportReady: Bool {
        guard let handle = activeTab?.engineHandle,
              let native = appState.engine as? NativeChromiumEngineAdapter
        else { return true }
        return native.isTabReadyToRevealViewport(handle)
    }
    #endif

    /// Unified window canvas matching native macOS 26 Safari (`active/17-sidebar-white-webpage.png` & `18-sidebar-colored-webpage.png`):
    /// - Start Page & Tab Overview use `SafariColors.startPageBackground` (`#EAEAEA` Light / dark gray Dark).
    /// - Webpages use unified pure `#FFFFFF` (Light) / `#1E1E1E` (Dark) (`NSColor.textBackgroundColor`) seamlessly behind the
    ///   floating sidebar's 7pt insets, the 8pt sidebar-to-webpage breathing gutter, and the 52pt toolbar (zero gray strip or seam!).
    @ViewBuilder
    private var windowCanvasBackground: some View {
        if isShowingWebpage {
            #if SAFARIUM_NATIVE_FRAMEWORK
            if !isNativeViewportReady {
                // Hold crisp neutral webpage canvas until Chromium commits the real URL
                ZStack {
                    Color(nsColor: .textBackgroundColor)
                    if windowState.isPrivate {
                        SafariColors.privateModeChromeTint
                    }
                }
            } else if windowState.isSidebarVisible {
                // In Native Chromium mode, our SwiftUI hosting view overlays Chromium's real
                // RenderWidgetHostViewCocoa. Keep the webpage cutout 100% transparent so Chromium's
                // live webpage renders cleanly underneath while painting the sidebar gutter backdrop.
                HStack(spacing: 0) {
                    ZStack {
                        Color(nsColor: .textBackgroundColor)
                        if windowState.isPrivate {
                            SafariColors.privateModeChromeTint
                        }
                    }
                    .frame(width: SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8)
                    Color.clear
                }
            } else {
                Color.clear
            }
            #else
            ZStack {
                Color(nsColor: .textBackgroundColor)
                if windowState.isPrivate {
                    SafariColors.privateModeChromeTint
                }
            }
            #endif
        } else {
            SafariColors.startPageBackground
        }
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                // Floating macOS 26 Tahoe Liquid Glass Sidebar (SafariSidebarView renders its own 7pt inset & r=18 glass card)
                if windowState.isSidebarVisible && !windowState.isTabFullscreen {
                    SafariSidebarView(appState: appState, windowState: windowState)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                        .zIndex(5)
                }

                // Main Content + Top Liquid Glass Chrome
                ZStack(alignment: .top) {
                    GeometryReader { vpGeo in
                        let vpWidth = vpGeo.size.width
                        ZStack(alignment: .topLeading) {
                            // Live incoming tab viewport (GPU-transformed horizontally during 1-screen tab slide; zero CEF resize!)
                            mainViewport
                                .frame(width: vpGeo.size.width, height: vpGeo.size.height)
                                .offset(x: incomingOffsetX)

                            // Lightweight outgoing tab snapshot overlay sliding out 1 screen width
                            if slideActiveToken != nil,
                               let outgoingImg = windowState.outgoingTabSnapshot
                            {
                                let isOutgoingStart = windowState.outgoingTabWasStartPage
                                let topInset: CGFloat = isOutgoingStart ? 0 : topChromeHeight
                                let leadingGutter: CGFloat = (!isOutgoingStart && windowState.isSidebarVisible) ? 8 : 0
                                Image(nsImage: outgoingImg)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(
                                        width: max(1, vpGeo.size.width - leadingGutter),
                                        height: max(1, vpGeo.size.height - topInset),
                                        alignment: .topLeading
                                    )
                                    .clipped()
                                    .padding(.top, topInset)
                                    .padding(.leading, leadingGutter)
                                    .offset(x: outgoingOffsetX)
                                    .allowsHitTesting(false)
                            }
                        }
                        .frame(width: vpGeo.size.width, height: vpGeo.size.height)
                        .clipped()
                        .onChange(of: windowState.tabSwitchID) { _, newToken in
                            triggerTabSwitchSlide(token: newToken, viewportWidth: vpWidth)
                        }
                        .onChange(of: windowState.isTabOverviewVisible) { _, visible in
                            if visible {
                                slideCleanupTask?.cancel()
                                slideCleanupTask = nil
                                slideActiveToken = nil
                                outgoingOffsetX = 0
                                incomingOffsetX = 0
                                windowState.clearTabSwitchTransition()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Tab Overview Overlay (Shift+Cmd+\) — TabOverviewView owns 100% of native Hero card shrink/expand motion!
                    if windowState.isTabOverviewVisible {
                        TabOverviewView(appState: appState, windowState: windowState)
                            .zIndex(3.5)
                    }

                    // Top Liquid Glass Chrome (Toolbar + optional Separate Tab Bar + optional Find Bar)
                    // - In HTML5 video/content fullscreen (`isTabFullscreen`): completely hidden (`opacity: 0`).
                    // - In Browser Window Fullscreen: always visible, shifting down smoothly by `fullscreenMenuBarRevealOffset`
                    //   when macOS reveals the top menu bar & traffic lights.
                    let showTopChrome = windowState.shouldShowFullscreenToolbar
                    let fullscreenTopShift: CGFloat = (windowState.isWindowFullscreen && !windowState.isTabFullscreen)
                        ? windowState.fullscreenMenuBarRevealOffset
                        : 0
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
                    .offset(y: showTopChrome ? fullscreenTopShift : -(topChromeHeight + 12))
                    .opacity(showTopChrome ? 1.0 : 0.0)
                    .allowsHitTesting(showTopChrome)
                    .animation(.easeInOut(duration: 0.20), value: showTopChrome)
                    .animation(.easeInOut(duration: 0.20), value: fullscreenTopShift)
                    .zIndex(4)

                    // Customize Toolbar Non-Blocking Drawer (leaves top 52pt/90pt toolbar 100% visible, interactive, & droppable!)
                    if windowState.isCustomizeToolbarPresented {
                        ZStack(alignment: .top) {
                            Color.black.opacity(0.14)
                                .onTapGesture {
                                    withAnimation(SafariAnimation.popover) {
                                        windowState.isCustomizeToolbarPresented = false
                                    }
                                }

                            CustomizeToolbarSheet(appState: appState, windowState: windowState)
                                .padding(.top, 10)
                                .padding(.horizontal, 26)
                        }
                        .padding(.top, topChromeHeight)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .zIndex(3.8)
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

                    // Transient Toast Pill & Optional Hold-to-Quit HUD Capsule
                    Group {
                        if let toast = windowState.statusToastMessage {
                            SafariToastPill(message: toast)
                                .padding(.top, topChromeHeight + 12)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                                .zIndex(9)
                        }

                        if windowState.isConfirmQuitHUDVisible {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .stroke(Color.primary.opacity(0.16), lineWidth: 2.2)
                                    Circle()
                                        .trim(from: 0, to: windowState.confirmQuitProgress)
                                        .stroke(SafariColors.controlAccent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                    Image(systemName: "power")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(Color.primary.opacity(0.85))
                                }
                                .frame(width: 22, height: 22)

                                Text("按住 ⌘Q 以退出 Safarium")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Color.primary.opacity(0.92))
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .safariGlass(.regular, in: Capsule())
                            .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 8)
                            .padding(.top, topChromeHeight + 24)
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                            .allowsHitTesting(false)
                            .zIndex(15)
                        }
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
        .background(windowCanvasBackground)
        .ignoresSafeArea(.all)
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

    private func triggerTabSwitchSlide(token: UUID, viewportWidth: CGFloat) {
        #if SAFARIUM_NATIVE_FRAMEWORK
        // Native Chromium 159: instant 200Hz atomic WebContents swap with zero horizontal slide stutter/flicker
        slideCleanupTask?.cancel()
        slideCleanupTask = nil
        slideActiveToken = nil
        outgoingOffsetX = 0
        incomingOffsetX = 0
        windowState.clearTabSwitchTransition()
        return
        #else
        let dir = windowState.tabSwitchDirection
        guard dir != 0,
              !windowState.isTabOverviewVisible,
              windowState.outgoingTabSnapshot != nil,
              viewportWidth > 40
        else {
            slideCleanupTask?.cancel()
            slideCleanupTask = nil
            slideActiveToken = nil
            outgoingOffsetX = 0
            incomingOffsetX = 0
            windowState.clearTabSwitchTransition()
            return
        }

        // Always strictly 1 screen width even when jumping across multiple tabs
        let travel = viewportWidth
        slideCleanupTask?.cancel()
        slideActiveToken = token

        var snapTx = Transaction()
        snapTx.disablesAnimations = true
        withTransaction(snapTx) {
            outgoingOffsetX = 0
            incomingOffsetX = CGFloat(dir) * travel
        }

        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.24)) {
            outgoingOffsetX = -CGFloat(dir) * travel
            incomingOffsetX = 0
        }

        slideCleanupTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled, slideActiveToken == token else { return }
            slideActiveToken = nil
            outgoingOffsetX = 0
            incomingOffsetX = 0
            windowState.clearTabSwitchTransition()
        }
        #endif
    }

    @ViewBuilder
    private var mainViewport: some View {
        if let tab = activeTab, tab.isStartPage {
            // Start Page extends full-bleed behind the translucent Liquid Glass toolbar
            // (StartPageView already applies its own top scroll inset for the 52pt / 90pt chrome).
            StartPageView(appState: appState, windowState: windowState)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let isSeparateFS = activeTab.map { windowState.separateFullscreenTabIds.contains($0.id) } ?? false
            let isFadingOutFS = activeTab.map { windowState.fadingOutSeparateFullscreenTabIds.contains($0.id) } ?? false
            ZStack {
                VStack(spacing: 0) {
                    if !windowState.isTabFullscreen {
                        Color.clear.frame(height: topChromeHeight)
                    }
                    CEFWebViewContainer(
                        tabHandle: activeTab?.engineHandle,
                        engine: appState.engine
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // Unified 8pt breathing gutter between floating sidebar right edge and webpage content
                // (matches native Safari 26 `active/17` & `18` over unified `#FFFFFF`/`#1E1E1E` windowCanvasBackground).
                .padding(.leading, windowState.isSidebarVisible ? 8 : 0)
                .transaction { $0.animation = nil }

                if let tab = activeTab, (isSeparateFS || isFadingOutFS) {
                    let isUnblurred = windowState.unblurredSeparateFullscreenTabIds.contains(tab.id)
                    VStack(spacing: 0) {
                        Color.clear.frame(height: topChromeHeight)
                        SafariSeparateFullscreenPlaceholderView(
                            snapshot: windowState.separateFullscreenSnapshots[tab.id] ?? appState.tabThumbnails[tab.id],
                            isUnblurred: isUnblurred,
                            isFadingOut: !isSeparateFS && isFadingOutFS,
                            onExitFullscreen: {
                                windowState.onSeparateFullscreenAction?("exit", tab.id)
                            }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(isSeparateFS && !isUnblurred)
                }
            }
        }
    }

    @ViewBuilder
    private var topChromeBackdrop: some View {
        if !isShowingWebpage {
            // 100% seamless transparent chrome over Start Page & Tab Overview
            Color.clear
                .allowsHitTesting(false)
        } else {
            // 100% opaque match to `windowCanvasBackground` so sidebar inset, 8pt gutter & toolbar share one seamless surface
            ZStack {
                Color(nsColor: .textBackgroundColor)
                if windowState.isPrivate {
                    SafariColors.privateModeChromeTint
                }
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Native macOS 26 Safari Separate-Space Fullscreen Placeholder (`ref_fs_placeholder.png`)

private struct SafariSeparateFullscreenPlaceholderView: View {
    let snapshot: NSImage?
    let isUnblurred: Bool
    let isFadingOut: Bool
    let onExitFullscreen: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var revealOpacity: Double = 1.0

    var body: some View {
        ZStack {
            // Live webpage snapshot: heavily blurred while in Space 2, crisp unblurred during exit handoff
            if let snapshot {
                GeometryReader { geo in
                    Image(nsImage: snapshot)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        .clipped()
                        .blur(radius: isUnblurred ? 0 : SafariMetrics.Fullscreen.placeholderBlurRadius, opaque: true)
                }
                .background(isUnblurred ? Color(nsColor: .windowBackgroundColor) : Color.clear)
            } else {
                Color(nsColor: .textBackgroundColor)
            }

            if !isUnblurred {
                // Soft frosted veil matching `ref_fs_placeholder.png` (Light 0.56 -> #EDEDED avg / Dark 0.52)
                (colorScheme == .dark
                    ? Color.black.opacity(SafariMetrics.Fullscreen.placeholderVeilDarkOpacity)
                    : Color.white.opacity(SafariMetrics.Fullscreen.placeholderVeilLightOpacity))

                // Single centered muted label ("点按以退出全屏幕", 26pt regular, cy=390pt) — zero icon, zero card, zero button
                Text(SafariMetrics.Fullscreen.placeholderTitle)
                    .font(.system(size: SafariMetrics.Fullscreen.placeholderFontSize, weight: .regular))
                    .foregroundStyle(
                        colorScheme == .dark
                            ? Color.white.opacity(SafariMetrics.Fullscreen.placeholderTextDarkOpacity)
                            : Color.primary.opacity(SafariMetrics.Fullscreen.placeholderTextLightOpacity)
                    )
                    .offset(y: -16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(revealOpacity)
        .contentShape(Rectangle())
        .onTapGesture {
            if !isFadingOut && !isUnblurred {
                onExitFullscreen()
            }
        }
        .onChange(of: isFadingOut) { _, fading in
            if fading {
                withAnimation(.easeOut(duration: 0.06)) {
                    revealOpacity = 0.0
                }
            } else {
                revealOpacity = 1.0
            }
        }
        .onAppear {
            if isFadingOut {
                withAnimation(.easeOut(duration: 0.06)) {
                    revealOpacity = 0.0
                }
            }
        }
    }
}
