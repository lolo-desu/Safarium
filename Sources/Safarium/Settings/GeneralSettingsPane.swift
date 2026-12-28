import AppKit
import SwiftUI

// MARK: - GeneralSettingsPane (通用 — Exact X/Y Parity with docs/safari-ref/active/11-settings-general.png)

public struct GeneralSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    private static let chooseOtherFolderTag = "__SAFARIUM_CHOOSE_OTHER_FOLDER__"
    // Measured directly from active/11-settings-general.png (836x509pt):
    // label right edge x=367, gap=10 -> control x=377, width=202 (x=377..579)
    private static let labelWidth: CGFloat = 367
    private static let controlWidth: CGFloat = 202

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
            // Window / Tab / Homepage Group (row pitch 33pt = 24pt control + 9pt gap)
            VStack(alignment: .leading, spacing: 9) {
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
                    TextField("", text: $settingsStore.settings.homepageURL)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: Self.controlWidth)

                    Button("设定为当前页面") {
                        appState.setCurrentPageAsHomepage()
                    }
                    .disabled(!canUseCurrentPageAsHomepage)
                }
            }

            // History Group
            SafariSettingsRow("移除历史记录项", labelWidth: Self.labelWidth, alignment: .center) {
                NativeSafariPopUpButton(
                    entries: HistoryClearInterval.allCases.map { .item(id: $0, title: $0.displayName) },
                    selectedID: settingsStore.settings.historyClearInterval
                ) { selected in
                    settingsStore.settings.historyClearInterval = selected
                }
                .frame(width: Self.controlWidth, height: 24)
            }

            // Downloads Group
            VStack(alignment: .leading, spacing: 14) {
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

                SafariSettingsRow("", labelWidth: Self.labelWidth, alignment: .top) {
                    Toggle("下载后打开“安全”文件", isOn: $settingsStore.settings.openSafeFilesAfterDownloading)
                        .toggleStyle(.checkbox)

                    Text("“安全”文件包括影片、图片、声音、文本文稿和归档。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 20)
                        .frame(maxWidth: 230, alignment: .leading)
                }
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
