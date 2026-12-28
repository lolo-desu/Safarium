import AppKit
import SwiftUI

// MARK: - GeneralSettingsPane (通用 — Aligned with 11-settings-general.png)

public struct GeneralSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    private static let chooseOtherFolderTag = "__SAFARIUM_CHOOSE_OTHER_FOLDER__"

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

    private var downloadsPickerBinding: Binding<String> {
        Binding<String>(
            get: { currentDownloadsPath },
            set: { newValue in
                if newValue == Self.chooseOtherFolderTag {
                    chooseDownloadsDirectory()
                } else {
                    settingsStore.settings.downloadsFolderPath = newValue
                }
            }
        )
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                // Window / Tab / Homepage Group
                VStack(alignment: .leading, spacing: 10) {
                    SafariSettingsRow("新建窗口时打开") {
                        Picker("", selection: $settingsStore.settings.newWindowOpensWith) {
                            ForEach(NewWindowOpenBehavior.allCases) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 210, alignment: .leading)
                    }

                    SafariSettingsRow("新建标签页时打开") {
                        Picker("", selection: $settingsStore.settings.newTabOpensWith) {
                            ForEach(NewWindowOpenBehavior.allCases) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 210, alignment: .leading)
                    }

                    SafariSettingsRow("主页", alignment: .top) {
                        TextField("", text: $settingsStore.settings.homepageURL)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 210)

                        Button("设定为当前页面") {
                            appState.setCurrentPageAsHomepage()
                        }
                        .disabled(!canUseCurrentPageAsHomepage)
                    }
                }

                // History Group
                SafariSettingsRow("移除历史记录项") {
                    Picker("", selection: $settingsStore.settings.historyClearInterval) {
                        ForEach(HistoryClearInterval.allCases) { interval in
                            Text(interval.displayName).tag(interval)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210, alignment: .leading)
                }

                // Downloads Group
                VStack(alignment: .leading, spacing: 10) {
                    SafariSettingsRow("文件下载位置") {
                        Picker("", selection: downloadsPickerBinding) {
                            if currentDownloadsPath != defaultDownloadsPath {
                                Label(displayDownloadFolderName, systemImage: "folder.fill")
                                    .tag(currentDownloadsPath)
                                Divider()
                            }
                            Label("下载", systemImage: "folder.fill")
                                .tag(defaultDownloadsPath)
                            Divider()
                            Text("其他…")
                                .tag(Self.chooseOtherFolderTag)
                        }
                        .labelsHidden()
                        .frame(width: 210, alignment: .leading)
                        .help(currentDownloadsPath)
                    }

                    SafariSettingsRow("", alignment: .top) {
                        Toggle("下载后打开“安全”文件", isOn: $settingsStore.settings.openSafeFilesAfterDownloading)
                            .toggleStyle(.checkbox)

                        Text("“安全”文件包括影片、图片、声音、文本文稿和归档。")
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)
                            .padding(.leading, 20)
                            .frame(maxWidth: 240, alignment: .leading)
                    }
                }
            }
            .padding(.top, 22)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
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
