import AppKit
import Combine
import SwiftUI

/// Main AppKit entry point ensuring `SafariumApplication` (implementing CEF's `CefAppProtocol`)
/// is always the active NSApplication subclass, with full native macOS Safari menus & shortcuts.
@main
@MainActor
public enum SafariumMain {
    public static func main() {
        let app = SafariumApplication.shared
        let delegate = SafariumAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

@MainActor
public final class SafariumAppDelegate: NSObject, NSApplicationDelegate {
    public private(set) var appState: AppState!
    private var windowControllers: [UUID: SafariWindowController] = [:]
    private var settingsWindowController: SettingsWindowController?
    private var developMenuItem: NSMenuItem?
    private var cancellables: Set<AnyCancellable> = []
    private var windowCounter: Int = 0

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let settingsStore = SettingsStore()
        settingsStore.applyAppAppearance()

        let engine = CEFEngineAdapter.shared
        do {
            try engine.initialize(configuration: settingsStore.makeEngineConfiguration())
        } catch {
            NSLog("[Safarium] CEF initialization warning: %@", error.localizedDescription)
        }

        let state = AppState(engine: engine, settingsStore: settingsStore)
        self.appState = state

        state.onOpenNewWindow = { [weak self] isPrivate, initialURL in
            guard let self else {
                return state.registerWindow(isPrivate: isPrivate, initialURL: initialURL)
            }
            return self.openNewWindow(isPrivate: isPrivate, initialURL: initialURL)
        }

        state.onOpenSettingsWindow = { [weak self] pane in
            self?.openSettingsWindow(pane: pane)
        }

        state.onWindowShouldClose = { [weak self] windowId in
            self?.windowControllers[windowId]?.close()
            self?.windowControllers.removeValue(forKey: windowId)
        }

        buildMainMenu()

        settingsStore.$settings
            .map(\.showDevelopMenu)
            .removeDuplicates()
            .sink { [weak self] show in
                self?.developMenuItem?.isHidden = !show
            }
            .store(in: &cancellables)

        // Optional initial URL via environment variable for quick verification
        let envURL = ProcessInfo.processInfo.environment["SAFARIUM_INITIAL_URL"]
        _ = openNewWindow(isPrivate: false, initialURL: envURL)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            _ = openNewWindow(isPrivate: false, initialURL: nil)
        }
        return true
    }

    public func applicationWillTerminate(_ notification: Notification) {
        for controller in windowControllers.values {
            controller.window?.delegate = nil
            controller.close()
        }
        windowControllers.removeAll()
        CEFEngineAdapter.shared.shutdown()
    }

    // MARK: - Window Management

    @discardableResult
    public func openNewWindow(isPrivate: Bool, initialURL: String?) -> BrowserWindowState {
        let winState = appState.registerWindow(isPrivate: isPrivate, initialURL: initialURL)
        let controller = SafariWindowController(
            appState: appState,
            windowState: winState,
            cascadeIndex: windowCounter
        )
        windowCounter += 1
        windowControllers[winState.id] = controller
        controller.presentWindow()
        return winState
    }

    public func openSettingsWindow(pane: SettingsPaneKind = .general) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(appState: appState)
        }
        settingsWindowController?.show(pane: pane)
    }

    private var currentWindowState: BrowserWindowState? {
        appState?.primaryWindow
    }

    // MARK: - Native Safari Menu Bar & Keyboard Shortcuts

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // 1. Safarium App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Safarium")
        appMenu.addItem(withTitle: "关于 Safarium", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "设置…", action: #selector(menuOpenSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Safarium", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Safarium", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. File Menu (文件)
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        addItem(to: fileMenu, title: "新建窗口", action: #selector(menuNewWindow(_:)), key: "n")
        addItem(to: fileMenu, title: "新建无痕浏览窗口", action: #selector(menuNewPrivateWindow(_:)), key: "n", modifiers: [.command, .shift])
        addItem(to: fileMenu, title: "新建标签页", action: #selector(menuNewTab(_:)), key: "t")
        addItem(to: fileMenu, title: "重新打开上次关闭的标签页", action: #selector(menuReopenClosedTab(_:)), key: "t", modifiers: [.command, .shift])
        fileMenu.addItem(.separator())
        addItem(to: fileMenu, title: "打开位置…", action: #selector(menuFocusAddressBar(_:)), key: "l")
        addItem(to: fileMenu, title: "关闭标签页", action: #selector(menuCloseTab(_:)), key: "w")
        addItem(to: fileMenu, title: "关闭窗口", action: #selector(menuCloseWindow(_:)), key: "w", modifiers: [.command, .shift])
        fileMenu.addItem(.separator())
        addItem(to: fileMenu, title: "打印…", action: #selector(menuPrint(_:)), key: "p")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. Edit Menu (编辑)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        addItem(to: editMenu, title: "在页面中查找…", action: #selector(menuFindInPage(_:)), key: "f")
        addItem(to: editMenu, title: "查找下一个", action: #selector(menuFindNext(_:)), key: "g")
        addItem(to: editMenu, title: "查找上一个", action: #selector(menuFindPrev(_:)), key: "g", modifiers: [.command, .shift])
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 4. View Menu (显示)
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "显示")
        addItem(to: viewMenu, title: "显示/隐藏边栏", action: #selector(menuToggleSidebar(_:)), key: "l", modifiers: [.command, .shift])
        addItem(to: viewMenu, title: "显示下载", action: #selector(menuToggleDownloads(_:)), key: "l", modifiers: [.command, .option])
        addItem(to: viewMenu, title: "显示标签页概览", action: #selector(menuToggleTabOverview(_:)), key: "\\", modifiers: [.command, .shift])
        addItem(to: viewMenu, title: "自定义工具栏…", action: #selector(menuCustomizeToolbar(_:)), key: "")
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "重新加载页面", action: #selector(menuReload(_:)), key: "r")
        addItem(to: viewMenu, title: "强制重新加载（忽略缓存）", action: #selector(menuHardReload(_:)), key: "r", modifiers: [.command, .shift])
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "放大", action: #selector(menuZoomIn(_:)), key: "=")
        addItem(to: viewMenu, title: "缩小", action: #selector(menuZoomOut(_:)), key: "-")
        addItem(to: viewMenu, title: "实际大小", action: #selector(menuResetZoom(_:)), key: "0")
        viewMenu.addItem(.separator())
        let fullScreen = NSMenuItem(title: "进入全屏幕", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreen)
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 5. History Menu (历史记录)
        let historyMenuItem = NSMenuItem()
        let historyMenu = NSMenu(title: "历史记录")
        addItem(to: historyMenu, title: "后退", action: #selector(menuGoBack(_:)), key: "[")
        addItem(to: historyMenu, title: "前进", action: #selector(menuGoForward(_:)), key: "]")
        historyMenu.addItem(.separator())
        addItem(to: historyMenu, title: "显示全部历史记录", action: #selector(menuShowHistory(_:)), key: "y")
        addItem(to: historyMenu, title: "清除历史记录…", action: #selector(menuClearHistory(_:)), key: "")
        historyMenuItem.submenu = historyMenu
        mainMenu.addItem(historyMenuItem)

        // 6. Bookmarks Menu (书签)
        let bookmarksMenuItem = NSMenuItem()
        let bookmarksMenu = NSMenu(title: "书签")
        addItem(to: bookmarksMenu, title: "添加到个人收藏", action: #selector(menuBookmarkPage(_:)), key: "d")
        addItem(to: bookmarksMenu, title: "添加到阅读列表", action: #selector(menuAddToReadingList(_:)), key: "d", modifiers: [.command, .shift])
        bookmarksMenu.addItem(.separator())
        addItem(to: bookmarksMenu, title: "显示书签", action: #selector(menuShowBookmarks(_:)), key: "b", modifiers: [.command, .option])
        bookmarksMenuItem.submenu = bookmarksMenu
        mainMenu.addItem(bookmarksMenuItem)

        // 7. Develop Menu (开发)
        let developMenuItem = NSMenuItem()
        let developMenu = NSMenu(title: "开发")
        addItem(to: developMenu, title: "显示网页检查器 (DevTools)", action: #selector(menuOpenDevTools(_:)), key: "i", modifiers: [.command, .option])
        addItem(to: developMenu, title: "显示页面源代码", action: #selector(menuViewSource(_:)), key: "u", modifiers: [.command, .option])
        developMenuItem.submenu = developMenu
        developMenuItem.isHidden = !(appState?.settingsStore.settings.showDevelopMenu ?? true)
        self.developMenuItem = developMenuItem
        mainMenu.addItem(developMenuItem)

        // 8. Window Menu (窗口)
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        addItem(to: windowMenu, title: "显示下一个标签页", action: #selector(menuNextTab(_:)), key: "]", modifiers: [.command, .shift])
        addItem(to: windowMenu, title: "显示上一个标签页", action: #selector(menuPrevTab(_:)), key: "[", modifiers: [.command, .shift])
        addItem(to: windowMenu, title: "切换到下一个标签页 (Ctrl+Tab)", action: #selector(menuNextTab(_:)), key: "\t", modifiers: [.control])
        addItem(to: windowMenu, title: "切换到上一个标签页 (Ctrl+Shift+Tab)", action: #selector(menuPrevTab(_:)), key: "\t", modifiers: [.control, .shift])
        windowMenu.addItem(.separator())
        for i in 1...9 {
            let item = NSMenuItem(title: i == 9 ? "选择最后一个标签页" : "选择标签页 \(i)", action: #selector(menuSelectTabNumber(_:)), keyEquivalent: "\(i)")
            item.tag = i
            item.target = self
            windowMenu.addItem(item)
        }
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func addItem(
        to menu: NSMenu,
        title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = [.command]
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        menu.addItem(item)
    }

    // MARK: - Menu Actions

    @objc private func menuOpenSettings(_ sender: Any?) {
        openSettingsWindow(pane: appState.selectedSettingsPane)
    }

    @objc private func menuNewWindow(_ sender: Any?) {
        _ = openNewWindow(isPrivate: false, initialURL: nil)
    }

    @objc private func menuNewPrivateWindow(_ sender: Any?) {
        _ = openNewWindow(isPrivate: true, initialURL: nil)
    }

    @objc private func menuNewTab(_ sender: Any?) {
        guard let win = currentWindowState else {
            _ = openNewWindow(isPrivate: false, initialURL: nil)
            return
        }
        _ = appState.createTab(in: win, select: true)
        win.isAddressBarFocused = true
    }

    @objc private func menuReopenClosedTab(_ sender: Any?) {
        appState.reopenLastClosedTab(in: currentWindowState)
    }

    @objc private func menuFocusAddressBar(_ sender: Any?) {
        currentWindowState?.isAddressBarFocused = true
    }

    @objc private func menuCloseTab(_ sender: Any?) {
        guard let win = currentWindowState, let tabId = win.activeTabId else { return }
        appState.closeTab(tabId, in: win)
    }

    @objc private func menuCloseWindow(_ sender: Any?) {
        if let keyWindow = NSApp.keyWindow {
            keyWindow.performClose(nil)
        } else if let win = currentWindowState, let controller = windowControllers[win.id] {
            controller.window?.performClose(nil)
        }
    }

    @objc private func menuPrint(_ sender: Any?) {
        appState.printActivePage(in: currentWindowState)
    }

    @objc private func menuFindInPage(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        win.isFindBarVisible = true
    }

    @objc private func menuFindNext(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        if !win.isFindBarVisible {
            win.isFindBarVisible = true
        } else {
            appState.performFind(query: win.findQuery, forward: true, findNext: true, in: win)
        }
    }

    @objc private func menuFindPrev(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        if !win.isFindBarVisible {
            win.isFindBarVisible = true
        } else {
            appState.performFind(query: win.findQuery, forward: false, findNext: true, in: win)
        }
    }

    @objc private func menuToggleSidebar(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.sidebarToggle) {
            win.isSidebarVisible.toggle()
        }
    }

    @objc private func menuToggleDownloads(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.popover) {
            win.isDownloadsPopoverPresented.toggle()
        }
    }

    @objc private func menuToggleTabOverview(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        if !win.isTabOverviewVisible {
            appState.captureActiveTabThumbnail(in: win)
        }
        withAnimation(SafariAnimation.tabOverview) {
            win.isTabOverviewVisible.toggle()
        }
    }

    @objc private func menuCustomizeToolbar(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.popover) {
            win.isCustomizeToolbarPresented.toggle()
        }
    }

    @objc private func menuReload(_ sender: Any?) {
        appState.reloadOrStop(in: currentWindowState, ignoreCache: false)
    }

    @objc private func menuHardReload(_ sender: Any?) {
        appState.reloadOrStop(in: currentWindowState, ignoreCache: true)
    }

    @objc private func menuZoomIn(_ sender: Any?) {
        appState.zoomIn(in: currentWindowState)
    }

    @objc private func menuZoomOut(_ sender: Any?) {
        appState.zoomOut(in: currentWindowState)
    }

    @objc private func menuResetZoom(_ sender: Any?) {
        appState.resetZoom(in: currentWindowState)
    }

    @objc private func menuGoBack(_ sender: Any?) {
        appState.goBack(in: currentWindowState)
    }

    @objc private func menuGoForward(_ sender: Any?) {
        appState.goForward(in: currentWindowState)
    }

    @objc private func menuShowHistory(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.sidebarToggle) {
            win.sidebarSection = .history
            win.isSidebarVisible = true
        }
    }

    @objc private func menuClearHistory(_ sender: Any?) {
        appState.clearHistory()
        currentWindowState?.showToast("已清除历史记录")
    }

    @objc private func menuBookmarkPage(_ sender: Any?) {
        appState.bookmarkCurrentPage(in: currentWindowState, isFavorite: true)
    }

    @objc private func menuAddToReadingList(_ sender: Any?) {
        appState.addCurrentPageToReadingList(in: currentWindowState)
    }

    @objc private func menuShowBookmarks(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.sidebarToggle) {
            win.sidebarSection = .bookmarks
            win.isSidebarVisible = true
        }
    }

    @objc private func menuOpenDevTools(_ sender: Any?) {
        appState.openDevTools(in: currentWindowState)
    }

    @objc private func menuViewSource(_ sender: Any?) {
        appState.viewSource(in: currentWindowState)
    }

    @objc private func menuNextTab(_ sender: Any?) {
        appState.cycleTab(delta: 1, in: currentWindowState)
    }

    @objc private func menuPrevTab(_ sender: Any?) {
        appState.cycleTab(delta: -1, in: currentWindowState)
    }

    @objc private func menuSelectTabNumber(_ sender: NSMenuItem) {
        appState.selectTabByNumber(sender.tag, in: currentWindowState)
    }
}
