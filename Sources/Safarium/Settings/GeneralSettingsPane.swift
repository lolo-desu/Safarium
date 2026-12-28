import AppKit
import SwiftUI

// MARK: - GeneralSettingsPane (通用)

public struct GeneralSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    private var canUseCurrentPageAsHomepage: Bool {
        guard let url = appState.primaryWindow?.activeTab?.urlString else { return false }
        return !SafariumURL.isStartPage(url) && url != SafariumURL.blankPage
    }

    private var displayDownloadFolderName: String {
        let path = settingsStore.settings.downloadsFolderPath
        let url = URL(fileURLWithPath: path)
        return url.lastPathComponent.isEmpty ? path : url.lastPathComponent
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                SafariSettingsRow("新建窗口时打开") {
                    Picker("", selection: $settingsStore.settings.newWindowOpensWith) {
                        ForEach(NewWindowOpenBehavior.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }

                SafariSettingsRow("新建标签页时打开") {
                    Picker("", selection: $settingsStore.settings.newTabOpensWith) {
                        ForEach(NewWindowOpenBehavior.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }

                SafariSettingsRow("主页", alignment: .top) {
                    TextField("https://www.apple.com", text: $settingsStore.settings.homepageURL)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 290)

                    Button("设定为当前页面") {
                        appState.setCurrentPageAsHomepage()
                    }
                    .disabled(!canUseCurrentPageAsHomepage)
                }

                Divider()
                    .padding(.vertical, 4)

                SafariSettingsRow("移除历史记录项") {
                    Picker("", selection: $settingsStore.settings.historyClearInterval) {
                        ForEach(HistoryClearInterval.allCases) { interval in
                            Text(interval.displayName).tag(interval)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }

                SafariSettingsRow("文件下载位置", alignment: .center) {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.accentColor)
                            Text(displayDownloadFolderName)
                                .font(SafariTypography.settingsLabel)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(SafariColors.capsuleTrackBackground)
                        )
                        .help(settingsStore.settings.downloadsFolderPath)

                        Button("选择文件夹…") {
                            chooseDownloadsDirectory()
                        }
                    }
                }

                SafariSettingsRow("", alignment: .top) {
                    Toggle("下载后打开“安全”文件", isOn: $settingsStore.settings.openSafeFilesAfterDownloading)
                        .toggleStyle(.checkbox)

                    Text("“安全”文件包括影片、图片、声音、文本文稿和归档。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 20)
                }
            }
            .padding(SafariMetrics.Settings.contentPadding)
        }
    }

    private func chooseDownloadsDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择默认下载文件夹"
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
