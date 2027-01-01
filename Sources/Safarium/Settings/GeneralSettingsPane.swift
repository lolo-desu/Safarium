import AppKit
import SwiftUI

public struct GeneralSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    private static let chooseOtherTag = "__SAFARIUM_CHOOSE_OTHER_FOLDER__", lw: CGFloat = 367, cw: CGFloat = 202
    private static let launchOpts = ["新窗口", "新无痕浏览窗口", "上一次会话中的所有窗口"].map { (id: $0, title: $0) }
    private static let removeDownloadsOpts = ["一天以后", "退出 Safarium 时", "下载成功时", "手动"].map { (id: $0, title: $0) }

    public init(appState: AppState, settingsStore: SettingsStore) { self.appState = appState; self.settingsStore = settingsStore }
    private var defaultDownloadsPath: String { BrowserEngineConfiguration.defaultDownloadsDirectory.path }
    private var currentDownloadsPath: String { settingsStore.settings.downloadsFolderPath }
    private var canUseCurrentPageAsHomepage: Bool { guard let u = appState.primaryWindow?.activeTab?.urlString else { return false }; return !SafariumURL.isStartPage(u) && u != SafariumURL.blankPage }
    private func folderIcon(_ path: String) -> NSImage { let i = (NSWorkspace.shared.icon(forFile: path).copy() as? NSImage) ?? NSWorkspace.shared.icon(forFile: path); i.size = NSSize(width: 16, height: 16); return i }
    private var downloadsOptions: [SafariPopUpOption<String>] {
        let custom: [SafariPopUpOption<String>] = currentDownloadsPath != defaultDownloadsPath ? [.item(currentDownloadsPath, URL(fileURLWithPath: currentDownloadsPath).lastPathComponent.nilIfEmpty ?? currentDownloadsPath, icon: folderIcon(currentDownloadsPath)), .separator] : []
        return custom + [.item(defaultDownloadsPath, "下载", icon: folderIcon(defaultDownloadsPath)), .separator, .item(Self.chooseOtherTag, "其他…")]
    }

    public var body: some View {
        let s = $settingsStore.settings
        let star = NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        star?.isTemplate = true
        return VStack(alignment: .leading, spacing: 23) {
            VStack(alignment: .leading, spacing: 9) {
                SafariPopUpRow("启动 Safarium 时打开", labelWidth: Self.lw, controlWidth: Self.cw, items: Self.launchOpts, selection: s.startupOpensWith)
                SafariPopUpRow("新建窗口时打开", labelWidth: Self.lw, controlWidth: Self.cw, items: NewWindowOpenBehavior.allCases.map { ($0, $0.displayName) }, selection: s.newWindowOpensWith)
                SafariPopUpRow("新建标签页时打开", labelWidth: Self.lw, controlWidth: Self.cw, items: NewWindowOpenBehavior.allCases.map { ($0, $0.displayName) }, selection: s.newTabOpensWith)
                SafariSettingRow("主页", labelWidth: Self.lw, alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("", text: s.homepageURL).textFieldStyle(.roundedBorder).frame(width: Self.cw, height: 24)
                        Button("设定为当前页面") { appState.setCurrentPageAsHomepage() }.frame(height: 24).disabled(!canUseCurrentPageAsHomepage)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                SafariPopUpRow("移除历史记录项", labelWidth: Self.lw, controlWidth: Self.cw, items: HistoryClearInterval.allCases.map { ($0, $0.displayName) }, selection: s.historyClearInterval)
                SafariPopUpRow("起始页个人收藏", labelWidth: Self.lw, controlWidth: Self.cw, options: ["个人收藏", "书签菜单"].map { .item($0, $0, icon: star) }, selection: settingsStore.settings.favoritesFolderName) { settingsStore.settings.favoritesFolderName = $0 }
            }
            VStack(alignment: .leading, spacing: 9) {
                SafariPopUpRow("文件下载位置", labelWidth: Self.lw, controlWidth: Self.cw, options: downloadsOptions, selection: currentDownloadsPath) {
                    if $0 == Self.chooseOtherTag { chooseDownloadsDirectory() } else { settingsStore.settings.downloadsFolderPath = $0 }
                }.help(currentDownloadsPath)
                SafariPopUpRow("移除下载列表项", labelWidth: Self.lw, controlWidth: Self.cw, items: Self.removeDownloadsOpts, selection: s.removeDownloadsInterval)
                SafariSettingRow("", labelWidth: Self.lw, alignment: .top) {
                    VStack(alignment: .leading, spacing: 7) {
                        Toggle("下载后打开“安全”文件", isOn: s.openSafeFilesAfterDownloading).toggleStyle(.checkbox)
                        SettingsFootnote("“安全”文件包括影片、图片、声音、文本文稿和归档。").padding(.leading, 18).frame(maxWidth: 235, alignment: .leading)
                        Toggle("退出前需要按住 ⌘Q", isOn: s.confirmBeforeQuitting).toggleStyle(.checkbox).padding(.top, 4)
                    }
                }.padding(.top, 5)
            }
            Spacer(minLength: 0)
        }.padding(.top, 21).padding(.trailing, 24)
    }

    private func chooseDownloadsDirectory() {
        let p = NSOpenPanel(); p.title = "选择文件下载位置"; p.prompt = "选择"; p.canChooseFiles = false; p.canChooseDirectories = true; p.allowsMultipleSelection = false; p.directoryURL = settingsStore.settings.downloadsDirectoryURL
        if p.runModal() == .OK, let url = p.url { settingsStore.settings.downloadsFolderPath = url.path }
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }
