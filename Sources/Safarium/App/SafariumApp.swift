import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Main AppKit entry point ensuring `SafariumApplication` (implementing CEF's `CefAppProtocol`)
/// is always the active NSApplication subclass, with full 1:1 native macOS 26 Safari 9-menu bar & shortcuts.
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
public final class SafariumAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    public private(set) var appState: AppState!
    private var windowControllers: [UUID: SafariWindowController] = [:]
    private var settingsWindowController: SettingsWindowController?
    private var developMenuItem: NSMenuItem?
    private var alwaysShowTabBarMenuItem: NSMenuItem?
    private var tabLayoutMenu: NSMenu?
    private var userAgentMenu: NSMenu?
    private var recentlyClosedMenu: NSMenu?
    private var favoritesSubmenu: NSMenu?
    private var cancellables: Set<AnyCancellable> = []
    private var windowCounter: Int = 0
    private var pendingExternalURLs: [URL] = []
    private var launchTimestamp: Date = Date()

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

        // Optional initial URL via environment variable or external `open -a Safarium <url>` launch
        launchTimestamp = Date()
        if !pendingExternalURLs.isEmpty {
            let urls = pendingExternalURLs
            pendingExternalURLs.removeAll()
            handleExternalURLs(urls)
        } else {
            let envURL = ProcessInfo.processInfo.environment["SAFARIUM_INITIAL_URL"]
            _ = openNewWindow(isPrivate: false, initialURL: envURL)
        }
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if appState == nil {
            pendingExternalURLs.append(contentsOf: urls)
            return
        }
        handleExternalURLs(urls)
    }

    private func handleExternalURLs(_ urls: [URL]) {
        let validStrings = urls.map(\.absoluteString).filter { !$0.isEmpty }
        guard let first = validStrings.first else { return }

        // If macOS delivered `open:` right after launch, reuse the untouched 1-tab Start Page window
        // instead of spawning a second window behind a spurious empty Start Page.
        if appState.windows.count == 1,
           let onlyWin = appState.windows.first,
           onlyWin.tabs.count == 1,
           onlyWin.tabs[0].isStartPage,
           onlyWin.tabs[0].engineHandle == nil,
           Date().timeIntervalSince(launchTimestamp) < 4.0
        {
            appState.navigate(tabId: onlyWin.tabs[0].id, to: first, in: onlyWin)
            for extra in validStrings.dropFirst() {
                _ = appState.createTab(in: onlyWin, urlString: extra, select: true)
            }
            windowControllers[onlyWin.id]?.presentWindow()
            return
        }

        if let activeWin = currentWindowState {
            for urlStr in validStrings {
                _ = appState.createTab(in: activeWin, urlString: urlStr, select: true)
            }
            windowControllers[activeWin.id]?.presentWindow()
        } else {
            let newWin = openNewWindow(isPrivate: false, initialURL: first)
            for extra in validStrings.dropFirst() {
                _ = appState.createTab(in: newWin, urlString: extra, select: true)
            }
        }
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

    // MARK: - 1:1 Native macOS 26 Safari 9-Menu Bar (Matched to safari_menubar_cn.json)

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // 1. Safarium App Menu (Safari浏览器)
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Safarium")
        appMenu.addItem(withTitle: "关于 Safarium", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        addItem(to: appMenu, title: "Safarium 扩展…", action: #selector(menuOpenExtensionsSettings(_:)), key: "")
        appMenu.addItem(.separator())
        addItem(to: appMenu, title: "设置…", action: #selector(menuOpenSettings(_:)), key: ",")
        addItem(to: appMenu, title: "隐私报告…", action: #selector(menuShowStartPage(_:)), key: "")
        appMenu.addItem(.separator())
        addItem(to: appMenu, title: "连接安全性详细信息…", action: #selector(menuShowSiteInfo(_:)), key: "")
        appMenu.addItem(.separator())
        addItem(to: appMenu, title: "清除历史记录…", action: #selector(menuClearHistory(_:)), key: "")
        addItem(to: appMenu, title: "清除历史记录但保留网站数据…", action: #selector(menuClearHistoryKeepData(_:)), key: "")
        appMenu.addItem(.separator())
        let servicesMenuItem = NSMenuItem(title: "服务", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: "服务")
        servicesMenuItem.submenu = servicesMenu
        appMenu.addItem(servicesMenuItem)
        NSApp.servicesMenu = servicesMenu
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
        addItem(to: fileMenu, title: "在末尾新建标签页", action: #selector(menuNewTabAtEnd(_:)), key: "t", modifiers: [.command, .option])
        addItem(to: fileMenu, title: "新建空标签页组", action: #selector(menuNewEmptyTabGroup(_:)), key: "n", modifiers: [.command, .control])
        addItem(to: fileMenu, title: "新建含此标签页的标签页组", action: #selector(menuNewTabGroupWithCurrentTab(_:)), key: "")
        addItem(to: fileMenu, title: "打开文件…", action: #selector(menuOpenFile(_:)), key: "o")
        addItem(to: fileMenu, title: "打开位置…", action: #selector(menuFocusAddressBar(_:)), key: "l")
        fileMenu.addItem(.separator())
        addItem(to: fileMenu, title: "关闭标签页", action: #selector(menuCloseTab(_:)), key: "w")
        addItem(to: fileMenu, title: "关闭窗口", action: #selector(menuCloseWindow(_:)), key: "w", modifiers: [.command, .shift])
        addItem(to: fileMenu, title: "关闭所有窗口", action: #selector(menuCloseAllWindows(_:)), key: "w", modifiers: [.command, .option])
        addItem(to: fileMenu, title: "关闭其他标签页", action: #selector(menuCloseOtherTabs(_:)), key: "")
        fileMenu.addItem(.separator())
        addItem(to: fileMenu, title: "共享…", action: #selector(menuShareCurrentPage(_:)), key: "")
        addItem(to: fileMenu, title: "导出为PDF…", action: #selector(menuPrint(_:)), key: "")
        fileMenu.addItem(.separator())
        addItem(to: fileMenu, title: "从 Safari 导入浏览数据…", action: #selector(menuImportSafariBookmarks(_:)), key: "")
        addItem(to: fileMenu, title: "从 Chrome 导入浏览数据…", action: #selector(menuImportChromeBookmarks(_:)), key: "")
        fileMenu.addItem(.separator())
        addItem(to: fileMenu, title: "打印…", action: #selector(menuPrint(_:)), key: "p")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. Edit Menu (编辑)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pasteMatchItem = NSMenuItem(title: "粘贴并匹配样式", action: #selector(NSTextView.pasteAsPlainText(_:)), keyEquivalent: "v")
        pasteMatchItem.keyEquivalentModifierMask = [.command, .option, .shift]
        editMenu.addItem(pasteMatchItem)
        editMenu.addItem(withTitle: "删除", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())

        // 编辑 -> 查找 submenu
        let findMenuItem = NSMenuItem(title: "查找", action: nil, keyEquivalent: "")
        let findMenu = NSMenu(title: "查找")
        addItem(to: findMenu, title: "搜索网页…", action: #selector(menuFocusAddressBar(_:)), key: "f", modifiers: [.command, .option])
        findMenu.addItem(.separator())
        addItem(to: findMenu, title: "查找…", action: #selector(menuFindInPage(_:)), key: "f")
        addItem(to: findMenu, title: "查找下一个", action: #selector(menuFindNext(_:)), key: "g")
        addItem(to: findMenu, title: "查找上一个", action: #selector(menuFindPrev(_:)), key: "g", modifiers: [.command, .shift])
        findMenu.addItem(.separator())
        addItem(to: findMenu, title: "隐藏查找横幅", action: #selector(menuHideFindBar(_:)), key: "f", modifiers: [.command, .shift])
        findMenuItem.submenu = findMenu
        editMenu.addItem(findMenuItem)

        // 编辑 -> 拼写和语法 submenu
        let spellingItem = NSMenuItem(title: "拼写和语法", action: nil, keyEquivalent: "")
        let spellingMenu = NSMenu(title: "拼写和语法")
        spellingMenu.addItem(withTitle: "显示拼写和语法", action: #selector(NSText.showGuessPanel(_:)), keyEquivalent: ":")
        spellingMenu.addItem(withTitle: "立即检查文稿", action: #selector(NSText.checkSpelling(_:)), keyEquivalent: ";")
        spellingMenu.addItem(.separator())
        spellingMenu.addItem(withTitle: "键入时检查拼写", action: #selector(NSTextView.toggleContinuousSpellChecking(_:)), keyEquivalent: "")
        spellingMenu.addItem(withTitle: "检查拼写和语法", action: #selector(NSTextView.toggleGrammarChecking(_:)), keyEquivalent: "")
        spellingMenu.addItem(withTitle: "自动纠正拼写", action: #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)), keyEquivalent: "")
        spellingItem.submenu = spellingMenu
        editMenu.addItem(spellingItem)

        // 编辑 -> 替换 submenu
        let substItem = NSMenuItem(title: "替换", action: nil, keyEquivalent: "")
        let substMenu = NSMenu(title: "替换")
        substMenu.addItem(withTitle: "显示替换", action: #selector(NSTextView.orderFrontSubstitutionsPanel(_:)), keyEquivalent: "")
        substMenu.addItem(.separator())
        substMenu.addItem(withTitle: "智能拷贝/粘贴", action: #selector(NSTextView.toggleSmartInsertDelete(_:)), keyEquivalent: "")
        substMenu.addItem(withTitle: "智能引号", action: #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)), keyEquivalent: "")
        substMenu.addItem(withTitle: "智能破折号", action: #selector(NSTextView.toggleAutomaticDashSubstitution(_:)), keyEquivalent: "")
        substMenu.addItem(withTitle: "智能链接", action: #selector(NSTextView.toggleAutomaticLinkDetection(_:)), keyEquivalent: "")
        substMenu.addItem(withTitle: "文本替换", action: #selector(NSTextView.toggleAutomaticTextReplacement(_:)), keyEquivalent: "")
        substItem.submenu = substMenu
        editMenu.addItem(substItem)

        // 编辑 -> 转换 submenu
        let transformItem = NSMenuItem(title: "转换", action: nil, keyEquivalent: "")
        let transformMenu = NSMenu(title: "转换")
        transformMenu.addItem(withTitle: "变为大写", action: #selector(NSResponder.uppercaseWord(_:)), keyEquivalent: "")
        transformMenu.addItem(withTitle: "变为小写", action: #selector(NSResponder.lowercaseWord(_:)), keyEquivalent: "")
        transformMenu.addItem(withTitle: "首字母大写", action: #selector(NSResponder.capitalizeWord(_:)), keyEquivalent: "")
        transformItem.submenu = transformMenu
        editMenu.addItem(transformItem)

        // 编辑 -> 语音 submenu
        let speechItem = NSMenuItem(title: "语音", action: nil, keyEquivalent: "")
        let speechMenu = NSMenu(title: "语音")
        speechMenu.addItem(withTitle: "开始朗读", action: #selector(NSTextView.startSpeaking(_:)), keyEquivalent: "")
        speechMenu.addItem(withTitle: "停止朗读", action: #selector(NSTextView.stopSpeaking(_:)), keyEquivalent: "")
        speechItem.submenu = speechMenu
        editMenu.addItem(speechItem)

        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 4. View Menu (显示)
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "显示")
        viewMenu.delegate = self
        addItem(to: viewMenu, title: "自定义工具栏…", action: #selector(menuCustomizeToolbar(_:)), key: "")
        viewMenu.addItem(.separator())
        let alwaysTabBarItem = addItem(to: viewMenu, title: "始终显示标签页栏", action: #selector(menuToggleAlwaysShowTabBar(_:)), key: "")
        self.alwaysShowTabBarMenuItem = alwaysTabBarItem
        let layoutParent = NSMenuItem(title: "标签页布局", action: nil, keyEquivalent: "")
        let layoutMenu = NSMenu(title: "标签页布局")
        layoutMenu.delegate = self
        addItem(to: layoutMenu, title: "单独", action: #selector(menuSetSeparateTabs(_:)), key: "")
        addItem(to: layoutMenu, title: "紧凑", action: #selector(menuSetCompactTabs(_:)), key: "")
        layoutParent.submenu = layoutMenu
        self.tabLayoutMenu = layoutMenu
        viewMenu.addItem(layoutParent)
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "显示边栏", action: #selector(menuToggleSidebar(_:)), key: "l", modifiers: [.command, .shift])
        addItem(to: viewMenu, title: "显示书签边栏", action: #selector(menuShowBookmarks(_:)), key: "1", modifiers: [.command, .control])
        addItem(to: viewMenu, title: "显示阅读列表边栏", action: #selector(menuShowReadingList(_:)), key: "2", modifiers: [.command, .control])
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "显示标签页概览", action: #selector(menuToggleTabOverview(_:)), key: "\\", modifiers: [.command, .shift])
        addItem(to: viewMenu, title: "显示下载项", action: #selector(menuToggleDownloads(_:)), key: "l", modifiers: [.command, .option])
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "停止", action: #selector(menuStopLoading(_:)), key: ".")
        addItem(to: viewMenu, title: "重新加载页面", action: #selector(menuReload(_:)), key: "r")
        addItem(to: viewMenu, title: "从来源重新加载页面", action: #selector(menuHardReload(_:)), key: "r", modifiers: [.command, .option])
        viewMenu.addItem(.separator())
        addItem(to: viewMenu, title: "实际大小", action: #selector(menuResetZoom(_:)), key: "0")
        addItem(to: viewMenu, title: "放大", action: #selector(menuZoomIn(_:)), key: "=")
        addItem(to: viewMenu, title: "缩小", action: #selector(menuZoomOut(_:)), key: "-")
        viewMenu.addItem(.separator())
        let fullScreen = NSMenuItem(title: "进入全屏幕", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreen)
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 5. History Menu (历史记录)
        let historyMenuItem = NSMenuItem()
        let historyMenu = NSMenu(title: "历史记录")
        addItem(to: historyMenu, title: "显示所有历史记录", action: #selector(menuShowHistory(_:)), key: "y")
        historyMenu.addItem(.separator())
        addItem(to: historyMenu, title: "返回", action: #selector(menuGoBack(_:)), key: "[")
        addItem(to: historyMenu, title: "前进", action: #selector(menuGoForward(_:)), key: "]")
        addItem(to: historyMenu, title: "主页", action: #selector(menuGoHome(_:)), key: "h", modifiers: [.command, .shift])
        historyMenu.addItem(.separator())
        let recentlyClosedItem = NSMenuItem(title: "最近关闭", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: "最近关闭")
        recentMenu.delegate = self
        recentlyClosedItem.submenu = recentMenu
        self.recentlyClosedMenu = recentMenu
        historyMenu.addItem(recentlyClosedItem)
        addItem(to: historyMenu, title: "重新打开上次关闭的窗口或标签页", action: #selector(menuReopenClosedTab(_:)), key: "t", modifiers: [.command, .shift])
        historyMenu.addItem(.separator())
        addItem(to: historyMenu, title: "清除历史记录…", action: #selector(menuClearHistory(_:)), key: "")
        addItem(to: historyMenu, title: "清除历史记录但保留网站数据…", action: #selector(menuClearHistoryKeepData(_:)), key: "")
        historyMenuItem.submenu = historyMenu
        mainMenu.addItem(historyMenuItem)

        // 6. Bookmarks Menu (书签)
        let bookmarksMenuItem = NSMenuItem()
        let bookmarksMenu = NSMenu(title: "书签")
        addItem(to: bookmarksMenu, title: "显示起始页", action: #selector(menuShowStartPage(_:)), key: "")
        bookmarksMenu.addItem(.separator())
        addItem(to: bookmarksMenu, title: "显示书签", action: #selector(menuShowBookmarks(_:)), key: "")
        addItem(to: bookmarksMenu, title: "编辑书签", action: #selector(menuShowBookmarks(_:)), key: "b", modifiers: [.command, .option])
        bookmarksMenu.addItem(.separator())
        addItem(to: bookmarksMenu, title: "添加书签…", action: #selector(menuBookmarkPage(_:)), key: "d")
        addItem(to: bookmarksMenu, title: "添加书签文件夹", action: #selector(menuAddBookmarkFolder(_:)), key: "")
        bookmarksMenu.addItem(.separator())
        addItem(to: bookmarksMenu, title: "添加到阅读列表", action: #selector(menuAddToReadingList(_:)), key: "d", modifiers: [.command, .shift])
        bookmarksMenu.addItem(.separator())
        let favSubItem = NSMenuItem(title: "个人收藏", action: nil, keyEquivalent: "")
        let favMenu = NSMenu(title: "个人收藏")
        favMenu.delegate = self
        favSubItem.submenu = favMenu
        self.favoritesSubmenu = favMenu
        bookmarksMenu.addItem(favSubItem)
        bookmarksMenuItem.submenu = bookmarksMenu
        mainMenu.addItem(bookmarksMenuItem)

        // 7. Develop Menu (开发)
        let developMenuItem = NSMenuItem()
        let developMenu = NSMenu(title: "开发")
        let uaItem = NSMenuItem(title: "用户代理", action: nil, keyEquivalent: "")
        let uaMenu = NSMenu(title: "用户代理")
        uaMenu.delegate = self
        for preset in UserAgentPreset.allCases {
            let item = addItem(to: uaMenu, title: preset.displayName, action: #selector(menuSelectUserAgent(_:)), key: "")
            item.representedObject = preset.rawValue
        }
        uaItem.submenu = uaMenu
        self.userAgentMenu = uaMenu
        developMenu.addItem(uaItem)
        developMenu.addItem(.separator())
        addItem(to: developMenu, title: "显示网页检查器", action: #selector(menuOpenDevTools(_:)), key: "i", modifiers: [.command, .option])
        addItem(to: developMenu, title: "显示JavaScript控制台", action: #selector(menuOpenDevTools(_:)), key: "c", modifiers: [.command, .option])
        addItem(to: developMenu, title: "显示页面源文件", action: #selector(menuViewSource(_:)), key: "u", modifiers: [.command, .option])
        developMenu.addItem(.separator())
        addItem(to: developMenu, title: "清空缓存", action: #selector(menuClearCaches(_:)), key: "e", modifiers: [.command, .option])
        developMenu.addItem(.separator())
        addItem(to: developMenu, title: "开发者设置…", action: #selector(menuOpenAdvancedSettings(_:)), key: "")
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
        addItem(to: windowMenu, title: "显示上一个标签页", action: #selector(menuPrevTab(_:)), key: "\t", modifiers: [.control, .shift])
        addItem(to: windowMenu, title: "显示下一个标签页", action: #selector(menuNextTab(_:)), key: "\t", modifiers: [.control])
        addItem(to: windowMenu, title: "切换到上一个标签页", action: #selector(menuPrevTab(_:)), key: "[", modifiers: [.command, .shift])
        addItem(to: windowMenu, title: "切换到下一个标签页", action: #selector(menuNextTab(_:)), key: "]", modifiers: [.command, .shift])
        addItem(to: windowMenu, title: "固定标签页", action: #selector(menuTogglePinTab(_:)), key: "")
        addItem(to: windowMenu, title: "复制标签页", action: #selector(menuDuplicateTab(_:)), key: "")
        addItem(to: windowMenu, title: "将标签页移到新窗口", action: #selector(menuMoveTabToNewWindow(_:)), key: "")
        windowMenu.addItem(.separator())
        addItem(to: windowMenu, title: "静音此标签页", action: #selector(menuToggleMuteTab(_:)), key: "")
        addItem(to: windowMenu, title: "静音其他标签页", action: #selector(menuMuteOtherTabs(_:)), key: "")
        windowMenu.addItem(.separator())
        for i in 1...9 {
            let item = NSMenuItem(title: i == 9 ? "选择最后一个标签页" : "选择标签页 \(i)", action: #selector(menuSelectTabNumber(_:)), keyEquivalent: "\(i)")
            item.tag = i
            item.target = self
            windowMenu.addItem(item)
        }
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        // 9. Help Menu (帮助)
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: "帮助")
        addItem(to: helpMenu, title: "Safarium 帮助", action: #selector(menuShowHelp(_:)), key: "?")
        helpMenu.addItem(.separator())
        helpMenu.addItem(withTitle: "版权声明", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
        NSApp.helpMenu = helpMenu
    }

    @discardableResult
    private func addItem(
        to menu: NSMenu,
        title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        item.target = self
        menu.addItem(item)
        return item
    }

    // MARK: - NSMenuDelegate (Dynamic Checkmarks, Recently Closed & Favorites)

    public func menuNeedsUpdate(_ menu: NSMenu) {
        guard let appState else { return }
        if menu === tabLayoutMenu {
            let layout = appState.settingsStore.settings.tabBarLayout
            for item in menu.items {
                if item.title == "单独" { item.state = (layout == .separate) ? .on : .off }
                if item.title == "紧凑" { item.state = (layout == .compact) ? .on : .off }
            }
        } else if menu === userAgentMenu {
            let current = appState.settingsStore.settings.userAgentPreset.rawValue
            for item in menu.items {
                let raw = item.representedObject as? String
                item.state = (raw == current) ? .on : .off
            }
        } else if menu === recentlyClosedMenu {
            menu.removeAllItems()
            let closed = Array(appState.recentlyClosedTabs.prefix(12))
            if closed.isEmpty {
                let empty = NSMenuItem(title: "无最近关闭的标签页", action: nil, keyEquivalent: "")
                empty.isEnabled = false
                menu.addItem(empty)
            } else {
                for rec in closed {
                    let item = NSMenuItem(title: rec.title, action: #selector(menuReopenSpecificClosedTab(_:)), keyEquivalent: "")
                    item.representedObject = rec.id
                    item.target = self
                    menu.addItem(item)
                }
            }
        } else if menu === favoritesSubmenu {
            menu.removeAllItems()
            let favs = appState.favoriteBookmarks
            if favs.isEmpty {
                let empty = NSMenuItem(title: "文件夹中没有书签", action: nil, keyEquivalent: "")
                empty.isEnabled = false
                menu.addItem(empty)
            } else {
                for bm in favs {
                    let item = NSMenuItem(title: bm.title, action: #selector(menuOpenFavoriteBookmark(_:)), keyEquivalent: "")
                    item.representedObject = bm.urlString
                    item.target = self
                    menu.addItem(item)
                }
            }
        } else {
            alwaysShowTabBarMenuItem?.state = appState.settingsStore.settings.alwaysShowTabBar ? .on : .off
        }
    }

    // MARK: - Menu Actions

    @objc private func menuOpenSettings(_ sender: Any?) {
        openSettingsWindow(pane: appState.selectedSettingsPane)
    }

    @objc private func menuOpenExtensionsSettings(_ sender: Any?) {
        openSettingsWindow(pane: .extensions)
    }

    @objc private func menuOpenAdvancedSettings(_ sender: Any?) {
        openSettingsWindow(pane: .advanced)
    }

    @objc private func menuShowSiteInfo(_ sender: Any?) {
        guard let win = currentWindowState, let tab = win.activeTab, !tab.isStartPage else { return }
        withAnimation(SafariAnimation.popover) {
            win.isSiteInfoPopoverPresented.toggle()
        }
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

    @objc private func menuNewTabAtEnd(_ sender: Any?) {
        menuNewTab(sender)
    }

    @objc private func menuNewEmptyTabGroup(_ sender: Any?) {
        let count = appState.tabGroups.count + 1
        let group = appState.createTabGroup(name: "未命名标签页组 \(count)")
        appState.selectTabGroup(group.id, in: currentWindowState)
        if let win = currentWindowState {
            withAnimation(SafariAnimation.sidebarToggle) {
                win.isSidebarVisible = true
            }
        }
    }

    @objc private func menuNewTabGroupWithCurrentTab(_ sender: Any?) {
        guard let win = currentWindowState, let activeId = win.activeTabId else { return }
        let count = appState.tabGroups.count + 1
        let group = appState.createTabGroup(name: "标签页组 \(count)")
        appState.moveTab(activeId, toGroup: group.id, in: win)
        withAnimation(SafariAnimation.sidebarToggle) {
            win.isSidebarVisible = true
        }
    }

    @objc private func menuOpenFile(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.html, .pdf, .plainText, .image]
        if panel.runModal() == .OK, let url = panel.url {
            appState.navigateActiveTab(to: url.absoluteString, in: currentWindowState)
        }
    }

    @objc private func menuReopenClosedTab(_ sender: Any?) {
        appState.reopenLastClosedTab(in: currentWindowState)
    }

    @objc private func menuReopenSpecificClosedTab(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let rec = appState.recentlyClosedTabs.first(where: { $0.id == id })
        else { return }
        appState.reopenClosedTab(rec, in: currentWindowState)
    }

    @objc private func menuFocusAddressBar(_ sender: Any?) {
        currentWindowState?.isAddressBarFocused = true
    }

    @objc private func menuCloseTab(_ sender: Any?) {
        guard let win = currentWindowState, let tabId = win.activeTabId else { return }
        appState.closeTab(tabId, in: win)
    }

    @objc private func menuCloseOtherTabs(_ sender: Any?) {
        guard let win = currentWindowState, let tabId = win.activeTabId else { return }
        appState.closeOtherTabs(except: tabId, in: win)
    }

    @objc private func menuCloseWindow(_ sender: Any?) {
        if let keyWindow = NSApp.keyWindow {
            keyWindow.performClose(nil)
        } else if let win = currentWindowState, let controller = windowControllers[win.id] {
            controller.window?.performClose(nil)
        }
    }

    @objc private func menuCloseAllWindows(_ sender: Any?) {
        for controller in Array(windowControllers.values) {
            controller.window?.performClose(nil)
        }
    }

    @objc private func menuShareCurrentPage(_ sender: Any?) {
        guard let win = currentWindowState, let tab = win.activeTab, !tab.isStartPage,
              let url = URL(string: tab.urlString)
        else { return }
        let items: [Any] = [url]
        let picker = NSSharingServicePicker(items: items)
        if let contentView = windowControllers[win.id]?.window?.contentView {
            let rect = NSRect(x: contentView.bounds.midX, y: 52, width: 1, height: 1)
            picker.show(relativeTo: rect, of: contentView, preferredEdge: contentView.isFlipped ? .maxY : .minY)
        }
    }

    @objc private func menuImportSafariBookmarks(_ sender: Any?) {
        switch appState.importSafariBookmarks() {
        case let .success(count, _):
            currentWindowState?.showToast("已从 Safari 导入 \(count) 项书签与阅读列表")
        case let .empty(msg), let .failure(msg):
            currentWindowState?.showToast(msg)
        }
    }

    @objc private func menuImportChromeBookmarks(_ sender: Any?) {
        switch appState.importChromeBookmarks() {
        case let .success(count, _):
            currentWindowState?.showToast("已从 Chrome 导入 \(count) 项书签")
        case let .empty(msg), let .failure(msg):
            currentWindowState?.showToast(msg)
        }
    }

    @objc private func menuPrint(_ sender: Any?) {
        appState.printActivePage(in: currentWindowState)
    }

    @objc private func menuFindInPage(_ sender: Any?) {
        guard let win = currentWindowState,
              let tab = win.activeTab,
              !tab.isStartPage,
              !win.isTabOverviewVisible
        else { return }
        win.isAddressBarFocused = false
        win.isFindBarVisible = true
        win.findBarFocusRequestID = UUID()
    }

    @objc private func menuHideFindBar(_ sender: Any?) {
        appState.closeFindBar(in: currentWindowState)
    }

    @objc private func menuFindNext(_ sender: Any?) {
        guard let win = currentWindowState,
              let tab = win.activeTab,
              !tab.isStartPage,
              !win.isTabOverviewVisible
        else { return }
        if !win.isFindBarVisible {
            win.isAddressBarFocused = false
            win.isFindBarVisible = true
            win.findBarFocusRequestID = UUID()
        } else {
            appState.performFind(query: win.findQuery, forward: true, findNext: true, in: win)
        }
    }

    @objc private func menuFindPrev(_ sender: Any?) {
        guard let win = currentWindowState,
              let tab = win.activeTab,
              !tab.isStartPage,
              !win.isTabOverviewVisible
        else { return }
        if !win.isFindBarVisible {
            win.isAddressBarFocused = false
            win.isFindBarVisible = true
            win.findBarFocusRequestID = UUID()
        } else {
            appState.performFind(query: win.findQuery, forward: false, findNext: true, in: win)
        }
    }

    @objc private func menuToggleAlwaysShowTabBar(_ sender: Any?) {
        appState.settingsStore.settings.alwaysShowTabBar.toggle()
    }

    @objc private func menuSetSeparateTabs(_ sender: Any?) {
        appState.settingsStore.settings.tabBarLayout = .separate
    }

    @objc private func menuSetCompactTabs(_ sender: Any?) {
        appState.settingsStore.settings.tabBarLayout = .compact
    }

    @objc private func menuToggleSidebar(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.sidebarToggle) {
            win.isSidebarVisible.toggle()
        }
    }

    @objc private func menuShowReadingList(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.sidebarToggle) {
            win.sidebarSection = .readingList
            win.isSidebarVisible = true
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
        if win.isTabOverviewVisible {
            win.isTabOverviewVisible = false
        }
        withAnimation(SafariAnimation.popover) {
            win.isCustomizeToolbarPresented.toggle()
        }
    }

    @objc private func menuStopLoading(_ sender: Any?) {
        guard let win = currentWindowState,
              let tab = win.activeTab,
              let handle = tab.engineHandle,
              tab.isLoading
        else { return }
        appState.engine.stopLoading(handle)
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

    @objc private func menuGoHome(_ sender: Any?) {
        appState.navigateActiveTab(to: appState.settingsStore.settings.homepageURL, in: currentWindowState)
    }

    @objc private func menuShowStartPage(_ sender: Any?) {
        appState.navigateActiveTab(to: SafariumURL.startPage, in: currentWindowState)
    }

    @objc private func menuShowHistory(_ sender: Any?) {
        guard let win = currentWindowState else { return }
        withAnimation(SafariAnimation.sidebarToggle) {
            win.sidebarSection = .history
            win.isSidebarVisible = true
        }
    }

    @objc private func menuClearHistory(_ sender: Any?) {
        appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: true) { [weak self] in
            self?.currentWindowState?.showToast("已清除历史记录与网站数据")
        }
    }

    @objc private func menuClearHistoryKeepData(_ sender: Any?) {
        appState.clearHistory()
        currentWindowState?.showToast("已清除历史记录（保留网站数据）")
    }

    @objc private func menuClearCaches(_ sender: Any?) {
        appState.clearBrowsingData(cache: true, cookies: false, clearHistoryToo: false) { [weak self] in
            self?.currentWindowState?.showToast("已清空网页缓存")
        }
    }

    @objc private func menuBookmarkPage(_ sender: Any?) {
        appState.bookmarkCurrentPage(in: currentWindowState, isFavorite: true)
    }

    @objc private func menuAddBookmarkFolder(_ sender: Any?) {
        appState.addBookmarkFolder(title: "未命名文件夹")
        currentWindowState?.showToast("已创建书签文件夹")
    }

    @objc private func menuOpenFavoriteBookmark(_ sender: NSMenuItem) {
        guard let urlString = sender.representedObject as? String else { return }
        appState.navigateActiveTab(to: urlString, in: currentWindowState)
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

    @objc private func menuSelectUserAgent(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = UserAgentPreset(rawValue: raw)
        else { return }
        appState.settingsStore.settings.userAgentPreset = preset
        currentWindowState?.showToast("用户代理已切换为 \(preset.displayName)")
    }

    @objc private func menuOpenDevTools(_ sender: Any?) {
        appState.openDevTools(in: currentWindowState)
    }

    @objc private func menuViewSource(_ sender: Any?) {
        appState.viewSource(in: currentWindowState)
    }

    @objc private func menuTogglePinTab(_ sender: Any?) {
        guard let win = currentWindowState, let tabId = win.activeTabId else { return }
        appState.togglePinTab(tabId, in: win)
    }

    @objc private func menuDuplicateTab(_ sender: Any?) {
        guard let win = currentWindowState, let tabId = win.activeTabId else { return }
        appState.duplicateTab(tabId, in: win)
    }

    @objc private func menuMoveTabToNewWindow(_ sender: Any?) {
        guard let win = currentWindowState,
              let tab = win.activeTab,
              win.tabs.count > 1
        else { return }
        let url = tab.urlString
        appState.closeTab(tab.id, in: win)
        _ = openNewWindow(isPrivate: win.isPrivate, initialURL: url)
    }

    @objc private func menuToggleMuteTab(_ sender: Any?) {
        guard let win = currentWindowState, let tabId = win.activeTabId else { return }
        appState.toggleMuteTab(tabId, in: win)
    }

    @objc private func menuMuteOtherTabs(_ sender: Any?) {
        guard let win = currentWindowState, let activeId = win.activeTabId else { return }
        for tab in win.tabs where tab.id != activeId && !tab.isMuted {
            appState.toggleMuteTab(tab.id, in: win)
        }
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

    @objc private func menuShowHelp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Safarium 帮助"
        alert.informativeText = "Safarium 是基于 Chromium Embedded Framework (CEF) 与 macOS 26 原生 Liquid Glass 打造的极速原生浏览器。\n\n常用快捷键：\n• ⌘L 聚焦搜索栏  • ⌘T 新建标签页  • ⇧⌘\\ 标签页概览\n• ⇧⌘L 显示/隐藏边栏  • ⌥⌘I 网页检查器  • ⌘, 设置"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
