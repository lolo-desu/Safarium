import SwiftUI

public struct SearchSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    @State private var isQuickSearchSheetPresented = false
    private static let lw: CGFloat = 358

    public init(settingsStore: SettingsStore) { self.settingsStore = settingsStore }
    private var engineOptions: [SafariPopUpOption<SearchEngineKind>] { SearchEngineKind.allCases.map { .item($0, $0.displayName) } }

    public var body: some View {
        let s = $settingsStore.settings
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                SafariPopUpRow("搜索引擎", labelWidth: Self.lw, controlWidth: 126, options: engineOptions, selection: settingsStore.settings.searchEngine) {
                    settingsStore.settings.searchEngine = $0
                    if settingsStore.settings.useSearchEngineInPrivate { settingsStore.settings.privateSearchEngine = $0 }
                }
                SafariSettingRow("", labelWidth: Self.lw, alignment: .top) { Toggle("同时用于无痕浏览", isOn: s.useSearchEngineInPrivate).toggleStyle(.checkbox) }
            }
            SafariPopUpRow("无痕浏览搜索引擎", labelWidth: Self.lw, controlWidth: 126, options: engineOptions, selection: settingsStore.settings.useSearchEngineInPrivate ? settingsStore.settings.searchEngine : settingsStore.settings.privateSearchEngine, isEnabled: !settingsStore.settings.useSearchEngineInPrivate) {
                settingsStore.settings.privateSearchEngine = $0
            }
            SafariSettingRow("智能搜索栏", labelWidth: Self.lw, alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    SettingsCheckboxes(spacing: 7, [("包括搜索引擎建议", s.includeSearchEngineSuggestions), ("包括 Safarium 建议", s.includeSafariSuggestions)])
                    HStack(spacing: 10) {
                        Toggle("启用快速网站搜索", isOn: s.enableQuickWebsiteSearch).toggleStyle(.checkbox)
                        Button("管理网站…") { isQuickSearchSheetPresented = true }
                    }
                    SettingsCheckboxes(spacing: 7, [("在后台预加载“最佳搜索结果”", s.preloadTopHitInBackground), ("显示起始页", s.showStartPageInSearchField)])
                }
            }
            Spacer(minLength: 0)
        }.padding(.top, 21).padding(.trailing, 24)
        .alert("快速网站搜索", isPresented: $isQuickSearchSheetPresented) { Button("好", role: .cancel) {} } message: {
            Text("在智能搜索栏中输入网站名称及关键词（例如“wikipedia 量子力学”）即可快速在目标站点内搜索。")
        }
    }
}
