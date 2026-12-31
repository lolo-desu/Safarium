import AppKit
import SwiftUI

// MARK: - GeneralSettingsPane (通用 — Exact 0.0pt Row Parity with docs/safari-ref/active/11-settings-general.png)

public struct GeneralSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    private static let chooseOtherFolderTag = "__SAFARIUM_CHOOSE_OTHER_FOLDER__"
    // Exact coordinates from active/11-settings-general.png (836x509pt, divY=87pt):
    // label right x=367, gap=10 -> controls x=377..579 (w=202)
    private static let labelWidth: CGFloat = 367
    private static let controlWidth: CGFloat = 202

    private static let launchOptions = ["新窗口", "新无痕浏览窗口", "上一次会话中的所有窗口"]
    private static let favoritesFolderOptions = ["个人收藏", "书签菜单"]
    private static let removeDownloadsOptions = ["一天以后", "退出 Safarium 时", "下载成功时", "手动"]

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    private var canUseCurrentPageAsHomepage: Bool {
        guard let url = appState.primaryWindow?.activeTab?.urlString else { return false }
        return !SafariumURL.isStartPage(url) && url != SafariumURL.blankPage
    }

    private var defaultDownloadsPath: String {
        BrowserEngineConfiguration.defaultDownloadsDirectory.path
    }

    private var currentDownloadsPath: String {
        settingsStore.settings.downloadsFolderPath
    }

    private var displayDownloadFolderName: String {
        let url = URL(fileURLWithPath: currentDownloadsPath)
        if currentDownloadsPath == defaultDownloadsPath {
            return "下载"
        }
        return url.lastPathComponent.isEmpty ? currentDownloadsPath : url.lastPathComponent
    }

    private func folderIcon(for path: String) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: path)
        let copy = (icon.copy() as? NSImage) ?? icon
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    private func starSymbolIcon() -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let img = NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    private var downloadsEntries: [SafariPopUpEntry<String>] {
        var entries: [SafariPopUpEntry<String>] = []
        if currentDownloadsPath != defaultDownloadsPath {
            entries.append(.item(id: currentDownloadsPath, title: displayDownloadFolderName, icon: folderIcon(for: currentDownloadsPath)))
            entries.append(.separator)
        }
        entries.append(.item(id: defaultDownloadsPath, title: "下载", icon: folderIcon(for: defaultDownloadsPath)))
        entries.append(.separator)
        entries.append(.item(id: Self.chooseOtherFolderTag, title: "其他…", icon: nil))
        return entries
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            // Group 1 (y=108..265): Startup, New Window, New Tab, Homepage + Set Current Page
            VStack(alignment: .leading, spacing: 9) {
                SafariSettingsRow("启动 Safarium 时打开", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: Self.launchOptions.map { .item(id: $0, title: $0) },
                        selectedID: settingsStore.settings.startupOpensWith
                    ) { selected in
                        settingsStore.settings.startupOpensWith = selected
                    }
                    .frame(width: Self.controlWidth, height: 24)
                }

                SafariSettingsRow("新建窗口时打开", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: NewWindowOpenBehavior.allCases.map { .item(id: $0, title: $0.displayName) },
                        selectedID: settingsStore.settings.newWindowOpensWith
                    ) { selected in
                        settingsStore.settings.newWindowOpensWith = selected
                    }
                    .frame(width: Self.controlWidth, height: 24)
                }

                SafariSettingsRow("新建标签页时打开", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: NewWindowOpenBehavior.allCases.map { .item(id: $0, title: $0.displayName) },
                        selectedID: settingsStore.settings.newTabOpensWith
                    ) { selected in
                        settingsStore.settings.newTabOpensWith = selected
                    }
                    .frame(width: Self.controlWidth, height: 24)
                }

                SafariSettingsRow("主页", labelWidth: Self.labelWidth, alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("", text: $settingsStore.settings.homepageURL)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: Self.controlWidth, height: 24)

                        Button("设定为当前页面") {
                            appState.setCurrentPageAsHomepage()
                        }
                        .frame(height: 24)
                        .disabled(!canUseCurrentPageAsHomepage)
                    }
                }
            }

            // Group 2 (y=288..345): History Clear Interval & Start Page Favorites Folder
            VStack(alignment: .leading, spacing: 9) {
                SafariSettingsRow("移除历史记录项", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: HistoryClearInterval.allCases.map { .item(id: $0, title: $0.displayName) },
                        selectedID: settingsStore.settings.historyClearInterval
                    ) { selected in
                        settingsStore.settings.historyClearInterval = selected
                    }
                    .frame(width: Self.controlWidth, height: 24)
                }

                SafariSettingsRow("起始页个人收藏", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: Self.favoritesFolderOptions.map { .item(id: $0, title: $0, icon: starSymbolIcon()) },
                        selectedID: settingsStore.settings.favoritesFolderName
                    ) { selected in
                        settingsStore.settings.favoritesFolderName = selected
                    }
                    .frame(width: Self.controlWidth, height: 24)
                }
            }

            // Group 3 (y=368..487.5): Downloads Location, Remove Downloads List Items, Open Safe Files
            VStack(alignment: .leading, spacing: 9) {
                SafariSettingsRow("文件下载位置", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: downloadsEntries,
                        selectedID: currentDownloadsPath
                    ) { selected in
                        if selected == Self.chooseOtherFolderTag {
                            chooseDownloadsDirectory()
                        } else {
                            settingsStore.settings.downloadsFolderPath = selected
                        }
                    }
                    .frame(width: Self.controlWidth, height: 24)
                    .help(currentDownloadsPath)
                }

                SafariSettingsRow("移除下载列表项", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: Self.removeDownloadsOptions.map { .item(id: $0, title: $0) },
                        selectedID: settingsStore.settings.removeDownloadsInterval
                    ) { selected in
                        settingsStore.settings.removeDownloadsInterval = selected
                    }
                    .frame(width: Self.controlWidth, height: 24)
                }

                SafariSettingsRow("", labelWidth: Self.labelWidth, alignment: .top) {
                    VStack(alignment: .leading, spacing: 7) {
                        Toggle("下载后打开“安全”文件", isOn: $settingsStore.settings.openSafeFilesAfterDownloading)
                            .toggleStyle(.checkbox)

                        Text("“安全”文件包括影片、图片、声音、文本文稿和归档。")
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 18)
                            .frame(maxWidth: 235, alignment: .leading)

                        Toggle("退出前需要按住 ⌘Q", isOn: $settingsStore.settings.confirmBeforeQuitting)
                            .toggleStyle(.checkbox)
                            .padding(.top, 4)
                    }
                }
                .padding(.top, 5)
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 21)
        .padding(.trailing, 24)
    }

    private func chooseDownloadsDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择文件下载位置"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = settingsStore.settings.downloadsDirectoryURL

        if panel.runModal() == .OK, let url = panel.url {
            settingsStore.settings.downloadsFolderPath = url.path
        }
    }
}
