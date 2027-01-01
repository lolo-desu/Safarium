import AppKit
import Combine
import QuartzCore
import SwiftUI

public enum SafariumWindowPlacement {
    public static var prefersSecondaryDisplay: Bool {
        ProcessInfo.processInfo.environment["SAFARIUM_LAUNCH_DISPLAY"]?.lowercased() == "secondary"
    }
    public static func targetScreen() -> NSScreen? {
        if prefersSecondaryDisplay {
            return NSScreen.screens.first(where: { $0.frame.origin.x >= 2048 })
                ?? NSScreen.screens.first(where: { $0 != NSScreen.main && $0.frame.origin != .zero })
                ?? (NSScreen.screens.count > 1 ? NSScreen.screens[1] : nil) ?? NSScreen.main ?? NSScreen.screens.first
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
    public static func centeredFrame(size: NSSize, cascadeIndex: Int = 0) -> NSRect {
        guard let screen = targetScreen() else { return NSRect(x: 120, y: 120, width: size.width, height: size.height) }
        let vis = screen.visibleFrame, off = CGFloat(cascadeIndex % 6) * 24
        let w = min(size.width, max(SafariMetrics.Window.minWidth, vis.width - 28)), h = min(size.height, max(SafariMetrics.Window.minHeight, vis.height - 28))
        return NSRect(x: vis.origin.x + floor((vis.width - w) / 2) + off, y: max(vis.origin.y + 8, vis.origin.y + floor((vis.height - h) / 2) - off), width: w, height: h)
    }
}

private extension NSWindow {
    func safariumRefreshActiveAppearance() {
        guard AppState.forceActiveAppearance else { return }
        for t: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(t)?.needsDisplay = true }
        viewsNeedDisplay = true; displayIfNeeded()
    }
    func safariumInstallHosting<V: View>(_ rootView: V) {
        let hv = NSHostingView(rootView: rootView.modifier(ForceActiveAppearanceModifier()))
        hv.safeAreaRegions = []; hv.sizingOptions = []; hv.translatesAutoresizingMaskIntoConstraints = true; hv.autoresizingMask = [.width, .height]
        contentView = hv
    }
    func safariumEnsureTargetScreenIfSecondary() {
        if SafariumWindowPlacement.prefersSecondaryDisplay, let target = SafariumWindowPlacement.targetScreen(), !target.frame.intersects(frame) {
            setFrame(SafariumWindowPlacement.centeredFrame(size: frame.size), display: true)
        }
    }
}

private struct ForceActiveAppearanceModifier: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if AppState.forceActiveAppearance { content.environment(\.controlActiveState, .active) } else { content }
    }
}

public final class SafariBrowserWindow: NSWindow {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }
    public override var isKeyWindow: Bool { AppState.forceActiveAppearance ? true : super.isKeyWindow }
    public override var isMainWindow: Bool { AppState.forceActiveAppearance ? true : super.isMainWindow }
    public func refreshActiveAppearanceIfNeeded() { safariumRefreshActiveAppearance() }
    public func positionTahoeTrafficLights() { TrafficLightLayoutHelper.position(window: self) }
    public override func layoutIfNeeded() { super.layoutIfNeeded(); positionTahoeTrafficLights() }
    public override func setFrame(_ frameRect: NSRect, display flag: Bool) { super.setFrame(frameRect, display: flag); positionTahoeTrafficLights() }
    public override func becomeKey() { super.becomeKey(); positionTahoeTrafficLights() }
    public override func resignKey() { super.resignKey(); positionTahoeTrafficLights() }
}

@MainActor
public final class SafariWindowController: NSWindowController, NSWindowDelegate {
    public let appState: AppState
    public let windowState: BrowserWindowState
    private let browserWindow: SafariBrowserWindow
    private var suggestionsDropdownFrame: CGRect = .zero
    private var mouseEventMonitor: Any?
    private var cefFocusObserver: NSObjectProtocol?

    public init(appState: AppState, windowState: BrowserWindowState, cascadeIndex: Int = 0) {
        self.appState = appState; self.windowState = windowState
        let size = NSSize(width: SafariumWindowPlacement.prefersSecondaryDisplay ? 1250 : SafariMetrics.Window.defaultWidth, height: SafariumWindowPlacement.prefersSecondaryDisplay ? 760 : SafariMetrics.Window.defaultHeight)
        let frame = SafariumWindowPlacement.centeredFrame(size: size, cascadeIndex: cascadeIndex)
        let win = SafariBrowserWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.setFrame(frame, display: false); win.minSize = NSSize(width: SafariMetrics.Window.minWidth, height: SafariMetrics.Window.minHeight)
        win.title = windowState.isPrivate ? "Safarium — 无痕浏览" : "Safarium"; win.titleVisibility = .hidden; win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none; win.isMovableByWindowBackground = false; win.isReleasedWhenClosed = false
        win.backgroundColor = .windowBackgroundColor; win.collectionBehavior = [.fullScreenPrimary, .managed]
        self.browserWindow = win; super.init(window: win)
        win.safariumInstallHosting(SafariRootWindowView(appState: appState, windowState: windowState) { [weak self] r in
            guard let self else { return }
            if r == .zero { if self.suggestionsDropdownFrame != .zero { self.suggestionsDropdownFrame = .zero } }
            else if abs(self.suggestionsDropdownFrame.origin.x - r.origin.x) > 0.5 || abs(self.suggestionsDropdownFrame.origin.y - r.origin.y) > 0.5
                || abs(self.suggestionsDropdownFrame.size.width - r.size.width) > 0.5 || abs(self.suggestionsDropdownFrame.size.height - r.size.height) > 0.5 {
                self.suggestionsDropdownFrame = r
            }
        })
        win.delegate = self; installAddressBarDismissMonitors()
        if windowState.activeTab?.isStartPage == true, windowState.visibleTabs.count <= 1 { windowState.isAddressBarFocused = true }
        DispatchQueue.main.async { [weak win] in win?.positionTahoeTrafficLights() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func installAddressBarDismissMonitors() {
        mouseEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.windowState.isAddressBarFocused, event.window === self.browserWindow else { return event }
            if let hit = self.browserWindow.contentView?.hitTest(event.locationInWindow), hit is FocusAwareURLTextField || hit is NSTextView { return event }
            let h = self.browserWindow.contentView?.bounds.height ?? self.browserWindow.frame.height
            let pt = CGPoint(x: event.locationInWindow.x, y: h - event.locationInWindow.y), anchor = self.windowState.addressBarAnchorRect
            guard anchor.width > 10 && anchor.height > 10 else { return event }
            let drop = self.suggestionsDropdownFrame.width > 10 ? self.suggestionsDropdownFrame.insetBy(dx: -2, dy: -2) : .null
            if !anchor.insetBy(dx: -4, dy: -4).contains(pt) && !drop.contains(pt) { self.dismissAddressBarEditing() }
            return event
        }
        cefFocusObserver = NotificationCenter.default.addObserver(forName: .safariumWebViewDidReceiveFocus, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in if let self, self.windowState.isAddressBarFocused { self.dismissAddressBarEditing() } }
        }
    }

    public func dismissAddressBarEditing() {
        guard windowState.isAddressBarFocused else { return }
        appState.dismissAddressBarFocus(in: windowState); suggestionsDropdownFrame = .zero
        if let first = browserWindow.firstResponder, first is NSTextView || first is NSTextField { browserWindow.makeFirstResponder(nil) }
    }

    public func presentWindow() {
        browserWindow.safariumEnsureTargetScreenIfSecondary(); browserWindow.positionTahoeTrafficLights()
        if SafariumWindowPlacement.prefersSecondaryDisplay { browserWindow.orderFront(nil) } else { browserWindow.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.browserWindow.positionTahoeTrafficLights(); self.browserWindow.refreshActiveAppearanceIfNeeded()
            if self.windowState.isAddressBarFocused { NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: self.browserWindow) }
        }
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        appState.activeWindowId = windowState.id; browserWindow.positionTahoeTrafficLights()
        if windowState.isAddressBarFocused {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.windowState.isAddressBarFocused else { return }
                NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: self.browserWindow)
            }
        }
    }
    public func windowDidResignKey(_ notification: Notification) { browserWindow.positionTahoeTrafficLights() }
    public func windowDidResize(_ notification: Notification) { browserWindow.positionTahoeTrafficLights() }
    public func windowDidEndLiveResize(_ notification: Notification) { browserWindow.positionTahoeTrafficLights() }
    public func windowDidExitFullScreen(_ notification: Notification) { browserWindow.positionTahoeTrafficLights() }
    public func windowWillClose(_ notification: Notification) {
        if let m = mouseEventMonitor { NSEvent.removeMonitor(m); mouseEventMonitor = nil }
        if let o = cefFocusObserver { NotificationCenter.default.removeObserver(o); cefFocusObserver = nil }
        appState.unregisterWindow(windowState)
    }
}

private final class SafariSettingsWindow: NSWindow {
    override var isKeyWindow: Bool { AppState.forceActiveAppearance ? true : super.isKeyWindow }
    override var isMainWindow: Bool { AppState.forceActiveAppearance ? true : super.isMainWindow }
    func positionSettingsTrafficLights() { TrafficLightLayoutHelper.position(window: self, centerY: 15, leadingX: 7, stepX: 20) }
    override func layoutIfNeeded() { super.layoutIfNeeded(); positionSettingsTrafficLights() }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) { super.setFrame(frameRect, display: flag); positionSettingsTrafficLights() }
    override func becomeKey() { super.becomeKey(); positionSettingsTrafficLights() }
    override func resignKey() { super.resignKey(); positionSettingsTrafficLights() }
}

@MainActor
public final class SettingsWindowController: NSWindowController {
    private let appState: AppState
    private var paneCancellable: AnyCancellable?

    public init(appState: AppState) {
        self.appState = appState
        let frame = SafariumWindowPlacement.centeredFrame(size: SettingsWindowView.nativeWindowSize(for: appState.selectedSettingsPane))
        let win = SafariSettingsWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.setFrame(frame, display: false); win.title = "设置"; win.titleVisibility = .hidden; win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none; win.isReleasedWhenClosed = false; win.isMovableByWindowBackground = true
        win.safariumInstallHosting(SettingsWindowView(appState: appState, settingsStore: appState.settingsStore))
        super.init(window: win)
        paneCancellable = appState.$selectedSettingsPane.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] pane in self?.resizeForPane(pane, animated: true) }
        DispatchQueue.main.async { [weak win] in win?.positionSettingsTrafficLights() }
    }

    private func resizeForPane(_ pane: SettingsPaneKind, animated: Bool) {
        guard let win = window else { return }
        let t = SettingsWindowView.nativeWindowSize(for: pane), newFrame = NSRect(x: win.frame.origin.x, y: win.frame.maxY - t.height, width: t.width, height: t.height)
        guard abs(win.frame.width - newFrame.width) > 0.5 || abs(win.frame.height - newFrame.height) > 0.5 else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.22; $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); win.animator().setFrame(newFrame, display: true) }
                completionHandler: { [weak win] in Task { @MainActor in (win as? SafariSettingsWindow)?.positionSettingsTrafficLights() } }
        } else { win.setFrame(newFrame, display: true, animate: false); (win as? SafariSettingsWindow)?.positionSettingsTrafficLights() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public func show(pane: SettingsPaneKind? = nil) {
        if let pane { appState.selectedSettingsPane = pane }
        resizeForPane(appState.selectedSettingsPane, animated: false); window?.safariumEnsureTargetScreenIfSecondary()
        (window as? SafariSettingsWindow)?.positionSettingsTrafficLights()
        if SafariumWindowPlacement.prefersSecondaryDisplay { window?.orderFront(nil); window?.safariumRefreshActiveAppearance() }
        else { window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
        DispatchQueue.main.async { [weak self] in (self?.window as? SafariSettingsWindow)?.positionSettingsTrafficLights() }
    }
}

public struct SafariRootWindowView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var onSuggestionsFrameChanged: (CGRect) -> Void

    public init(appState: AppState, windowState: BrowserWindowState, onSuggestionsFrameChanged: @escaping (CGRect) -> Void = { _ in }) {
        self.appState = appState; self.windowState = windowState; self.onSuggestionsFrameChanged = onSuggestionsFrameChanged
    }

    private var settings: BrowserSettings { appState.settingsStore.settings }
    private var activeTab: TabItem? { windowState.activeTab }
    private var showSeparateTabBar: Bool { settings.tabBarLayout == .separate && (settings.alwaysShowTabBar || windowState.visibleTabs.count > 1) }
    private var topChromeHeight: CGFloat { SafariMetrics.Toolbar.height + (showSeparateTabBar ? SafariMetrics.TabBar.separateTotalHeight : 0) + (windowState.isFindBarVisible ? SafariMetrics.Overlays.findBarHeight : 0) }
    private var fullscreenRevealShift: CGFloat { (windowState.isWindowFullscreen && !windowState.isTabFullscreen && windowState.isFullscreenMenuBarRevealed) ? windowState.fullscreenMenuBarRevealOffset : 0 }
    private var effectiveTopChromeHeight: CGFloat { topChromeHeight + fullscreenRevealShift }
    private var isWebpageTab: Bool { !(activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible }
    private var isShowingWebpage: Bool { !(activeTab?.isStartPage ?? true) && (!windowState.isTabOverviewVisible || windowState.revealViewportForTabOverview) && !windowState.shouldHideViewportForSeparateFullscreen }

    #if SAFARIUM_NATIVE_FRAMEWORK
    private var isNativeViewportReady: Bool {
        guard let handle = activeTab?.engineHandle, let native = appState.engine as? NativeChromiumEngineAdapter else { return true }
        return native.isTabReadyToRevealViewport(handle)
    }
    #endif

    @ViewBuilder private var webpageSurfaceFill: some View {
        ZStack { Color(nsColor: .textBackgroundColor); if windowState.isPrivate { SafariColors.privateModeChromeTint } }
    }

    @ViewBuilder private var windowCanvasBackground: some View {
        if isShowingWebpage {
            #if SAFARIUM_NATIVE_FRAMEWORK
            if !isNativeViewportReady { webpageSurfaceFill }
            else if windowState.isSidebarVisible { HStack(spacing: 0) { webpageSurfaceFill.frame(width: SafariMetrics.Sidebar.defaultWidth + SafariMetrics.Sidebar.outerInset + 8); Color.clear } }
            else { Color.clear }
            #else
            webpageSurfaceFill
            #endif
        } else if isWebpageTab {
            webpageSurfaceFill
        } else { SafariColors.startPageBackground }
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                if windowState.isSidebarVisible && !windowState.isTabFullscreen {
                    SafariSidebarView(appState: appState, windowState: windowState).transition(.move(edge: .leading).combined(with: .opacity)).zIndex(5)
                }
                ZStack(alignment: .top) {
                    mainViewport.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                        .onChange(of: windowState.tabSwitchID) { _, _ in windowState.clearTabSwitchTransition() }
                        .onChange(of: windowState.isTabOverviewVisible) { _, v in if v { windowState.clearTabSwitchTransition() } }

                    if windowState.isTabOverviewVisible { TabOverviewView(appState: appState, windowState: windowState).zIndex(3.5) }

                    let showTopChrome = windowState.shouldShowFullscreenToolbar
                    VStack(spacing: 0) {
                        SafariToolbarView(appState: appState, windowState: windowState)
                        if showSeparateTabBar && !windowState.isTabOverviewVisible { SafariSeparateTabBarView(appState: appState, windowState: windowState) }
                        if windowState.isFindBarVisible && !windowState.isTabOverviewVisible {
                            SafariFindBarView(appState: appState, windowState: windowState).transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .background { if isWebpageTab { webpageSurfaceFill.padding(.bottom, -1).allowsHitTesting(false) } else { Color.clear.allowsHitTesting(false) } }
                    .offset(y: showTopChrome ? fullscreenRevealShift : -(topChromeHeight + 12))
                    .opacity(showTopChrome ? 1 : 0).allowsHitTesting(showTopChrome)
                    .animation(.easeInOut(duration: 0.20), value: showTopChrome)
                    .animation(.easeInOut(duration: 0.20), value: fullscreenRevealShift).zIndex(4)

                    if windowState.isCustomizeToolbarPresented {
                        ZStack(alignment: .top) {
                            Color.black.opacity(0.14).onTapGesture { withAnimation(SafariAnimation.popover) { windowState.isCustomizeToolbarPresented = false } }
                            CustomizeToolbarSheet(appState: appState, windowState: windowState).padding(.top, 10).padding(.horizontal, 26)
                        }.padding(.top, effectiveTopChromeHeight).transition(.opacity.combined(with: .move(edge: .bottom))).zIndex(3.8)
                    }

                    if let hoverURL = windowState.hoverURL, !hoverURL.isEmpty, !windowState.isTabOverviewVisible {
                        VStack { Spacer(); HStack { HoverURLStatusPill(urlString: hoverURL); Spacer() } }.zIndex(7)
                    }
                    if let toast = windowState.statusToastMessage {
                        SafariToastPill(message: toast).padding(.top, effectiveTopChromeHeight + 12).transition(.opacity.combined(with: .move(edge: .top))).zIndex(9)
                    }
                    if windowState.isSessionRestorePromptVisible {
                        SafariLiquidGlassPromptCard(
                            icon: "arrow.counterclockwise.circle.fill",
                            title: "Safarium 上次未正确关闭",
                            message: "是否恢复上次打开的页面？",
                            cancelTitle: "不恢复",
                            confirmTitle: "恢复页面",
                            onDecision: { accept in
                                withAnimation(SafariAnimation.popover) { windowState.isSessionRestorePromptVisible = false }
                                windowState.onPromptDecision?("sessionRestore", accept)
                            }
                        )
                        .padding(.top, effectiveTopChromeHeight + 14)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .zIndex(14)
                    } else if let dlHost = windowState.pendingMultipleDownloadsHost {
                        SafariLiquidGlassPromptCard(
                            icon: "arrow.down.circle.fill",
                            title: "允许“\(dlHost)”下载多个文件？",
                            message: "此网站正在尝试同时下载多个文件。",
                            cancelTitle: "不允许",
                            confirmTitle: "允许",
                            onDecision: { accept in
                                withAnimation(SafariAnimation.popover) { windowState.pendingMultipleDownloadsHost = nil }
                                windowState.onPromptDecision?("multipleDownloads", accept)
                            }
                        )
                        .padding(.top, effectiveTopChromeHeight + 14)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .zIndex(14)
                    }
                    if windowState.isConfirmQuitHUDVisible {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle().stroke(Color.primary.opacity(0.16), lineWidth: 2.2)
                                Circle().trim(from: 0, to: windowState.confirmQuitProgress).stroke(SafariColors.controlAccent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round)).rotationEffect(.degrees(-90))
                                Image(systemName: "power").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.primary.opacity(0.85))
                            }.frame(width: 22, height: 22)
                            Text("按住 ⌘Q 以退出 Safarium").font(.system(size: 13.5, weight: .medium)).foregroundStyle(Color.primary.opacity(0.92))
                        }
                        .padding(.horizontal, 18).padding(.vertical, 11).safariGlass(.regular, in: Capsule())
                        .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 8).padding(.top, effectiveTopChromeHeight + 24)
                        .transition(.opacity.combined(with: .scale(scale: 0.94))).allowsHitTesting(false).zIndex(15)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            SafariSearchSuggestionsOverlay(appState: appState, windowState: windowState, onDropdownFrameChanged: onSuggestionsFrameChanged).zIndex(12)
        }
        .coordinateSpace(name: "SafariWindowRoot").background(windowCanvasBackground).ignoresSafeArea(.all)
        .animation(SafariAnimation.sidebarToggle, value: windowState.isSidebarVisible)
        .animation(SafariAnimation.tabSwitch, value: showSeparateTabBar)
        .animation(SafariAnimation.popover, value: windowState.isFindBarVisible)
        .sheet(item: $windowState.pendingJSDialog) { JSDialogSheetView(request: $0) { windowState.pendingJSDialog = nil } }
        .sheet(item: $windowState.pendingHTTPAuth) { HTTPAuthSheetView(request: $0) { windowState.pendingHTTPAuth = nil } }
    }

    @ViewBuilder private var mainViewport: some View {
        if let tab = activeTab, tab.isStartPage {
            StartPageView(appState: appState, windowState: windowState).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let isSeparateFS = activeTab.map { windowState.separateFullscreenTabIds.contains($0.id) } ?? false
            ZStack {
                VStack(spacing: 0) {
                    if !windowState.isTabFullscreen { Color.clear.frame(height: effectiveTopChromeHeight) }
                    CEFWebViewContainer(tabHandle: activeTab?.engineHandle, engine: appState.engine).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.padding(.leading, windowState.isSidebarVisible ? 8 : 0).transaction { $0.animation = nil }

                if let tab = activeTab, isSeparateFS {
                    let isUnblurred = windowState.unblurredSeparateFullscreenTabIds.contains(tab.id)
                    VStack(spacing: 0) {
                        Color.clear.frame(height: effectiveTopChromeHeight)
                        SafariSeparateFullscreenPlaceholderView(
                            snapshot: windowState.separateFullscreenSnapshots[tab.id] ?? appState.tabThumbnails[tab.id],
                            isUnblurred: isUnblurred, onExitFullscreen: { windowState.onSeparateFullscreenAction?("exit", tab.id) }
                        )
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(!isUnblurred)
                }
            }
        }
    }
}

private struct SafariSeparateFullscreenPlaceholderView: View {
    let snapshot: NSImage?, isUnblurred: Bool, onExitFullscreen: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        ZStack {
            if let snapshot {
                GeometryReader { geo in
                    Image(nsImage: snapshot).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading).clipped()
                        .blur(radius: isUnblurred ? 0 : SafariMetrics.Fullscreen.placeholderBlurRadius, opaque: true)
                }
            } else { Color(nsColor: .textBackgroundColor) }
            if !isUnblurred {
                colorScheme == .dark ? Color.black.opacity(SafariMetrics.Fullscreen.placeholderVeilDarkOpacity) : Color.white.opacity(SafariMetrics.Fullscreen.placeholderVeilLightOpacity)
                Text(SafariMetrics.Fullscreen.placeholderTitle).font(.system(size: SafariMetrics.Fullscreen.placeholderFontSize, weight: .regular))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(SafariMetrics.Fullscreen.placeholderTextDarkOpacity) : Color.primary.opacity(SafariMetrics.Fullscreen.placeholderTextLightOpacity))
                    .offset(y: -16)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle()).onTapGesture { if !isUnblurred { onExitFullscreen() } }
    }
}

private struct SafariPromptActionButtonStyle: ButtonStyle {
    let isProminent: Bool
    @State private var isHovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: isProminent ? .semibold : .medium))
            .foregroundStyle(isProminent ? Color.white : Color.primary.opacity(isHovering ? 0.96 : 0.85))
            .padding(.horizontal, isProminent ? 14 : 12).padding(.vertical, 6)
            .background {
                if isProminent {
                    Capsule().fill(SafariColors.controlAccent)
                        .brightness(configuration.isPressed ? -0.10 : (isHovering ? 0.08 : 0.0))
                } else {
                    Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.18 : (isHovering ? 0.13 : 0.08)))
                }
            }
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onHover { h in
                isHovering = h
                if h { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
    }
}

private struct SafariLiquidGlassPromptCard: View {
    let icon: String, title: String, message: String, cancelTitle: String, confirmTitle: String
    let onDecision: (Bool) -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(SafariColors.controlAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                Text(message).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 10)
            Button(cancelTitle) { onDecision(false) }
                .buttonStyle(SafariPromptActionButtonStyle(isProminent: false))
            Button(confirmTitle) { onDecision(true) }
                .buttonStyle(SafariPromptActionButtonStyle(isProminent: true))
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .frame(maxWidth: 480)
        .safariGlass(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 20, x: 0, y: 8)
    }
}
