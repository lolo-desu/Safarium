import SwiftUI

// MARK: - SearchSettingsPane (搜索 — Aligned with 13-settings-search.png)

public struct SearchSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                SafariSettingsRow("搜索引擎", alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: SearchEngineKind.allCases.map { .item(id: $0, title: $0.displayName) },
                        selectedID: settingsStore.settings.searchEngine
                    ) { selected in
                        settingsStore.settings.searchEngine = selected
                    }
                    .frame(width: 170, height: 24)
                }

                SafariSettingsRow("智能搜索栏", alignment: .top) {
                    Toggle("包括搜索引擎建议", isOn: $settingsStore.settings.includeSearchEngineSuggestions)
                        .toggleStyle(.checkbox)

                    Text("无痕浏览使用设备端信息提供搜索建议，不会与服务提供商共享数据。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 20)
                        .frame(maxWidth: 260, alignment: .leading)
                        .padding(.bottom, 2)

                    Toggle("包括智能搜索栏建议", isOn: $settingsStore.settings.enableSmartSearchField)
                        .toggleStyle(.checkbox)

                    Toggle("在后台预加载“最佳搜索结果”", isOn: $settingsStore.settings.preloadTopHitInBackground)
                        .toggleStyle(.checkbox)
                }
            }
            .padding(.top, 22)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
    }
}
