import SwiftUI

// MARK: - SearchSettingsPane (搜索 — Exact X/Y Parity with docs/safari-ref/active/13-settings-search.png)

public struct SearchSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore

    // Measured directly from active/13-settings-search.png (836x354pt):
    // label right edge x=358, gap=10 -> controls start at exact x=368, popup width=126
    private static let labelWidth: CGFloat = 358

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            SafariSettingsRow("搜索引擎", labelWidth: Self.labelWidth, alignment: .center) {
                NativeSafariPopUpButton(
                    entries: SearchEngineKind.allCases.map { .item(id: $0, title: $0.displayName) },
                    selectedID: settingsStore.settings.searchEngine
                ) { selected in
                    settingsStore.settings.searchEngine = selected
                }
                .frame(width: 126, height: 24)
            }

            SafariSettingsRow("智能搜索栏", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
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

            Spacer(minLength: 0)
        }
        .padding(.top, 21)
        .padding(.trailing, 24)
    }
}
