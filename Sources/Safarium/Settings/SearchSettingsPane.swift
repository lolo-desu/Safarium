import SwiftUI

// MARK: - SearchSettingsPane (搜索)

public struct SearchSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                SafariSettingsRow("搜索引擎") {
                    Picker("", selection: $settingsStore.settings.searchEngine) {
                        ForEach(SearchEngineKind.allCases) { engine in
                            Text(engine.displayName).tag(engine)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)

                    Text("在地址栏中输入非网址关键词时，将使用 \(settingsStore.settings.searchEngine.displayName) 搜索。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                }

                Divider()
                    .padding(.vertical, 2)

                SafariSettingsRow("智能搜索栏", alignment: .top) {
                    Toggle("包括搜索引擎建议", isOn: $settingsStore.settings.includeSearchEngineSuggestions)
                        .toggleStyle(.checkbox)

                    Text("无痕浏览模式下仅使用本地设备端匹配，不会向搜索引擎发送输入内容。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 20)
                        .padding(.bottom, 4)

                    Toggle("启用智能搜索栏（书签与历史即时补全）", isOn: $settingsStore.settings.enableSmartSearchField)
                        .toggleStyle(.checkbox)

                    Toggle("在后台预加载“最佳搜索结果”", isOn: $settingsStore.settings.preloadTopHitInBackground)
                        .toggleStyle(.checkbox)
                }
            }
            .padding(SafariMetrics.Settings.contentPadding)
        }
    }
}
