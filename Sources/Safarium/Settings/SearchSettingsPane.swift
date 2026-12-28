import SwiftUI

// MARK: - SearchSettingsPane (搜索 — Exact 0.0pt Row Parity with docs/safari-ref/active/13-settings-search.png)

public struct SearchSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    @State private var isQuickSearchSheetPresented = false

    // Exact coordinates from active/13-settings-search.png (836x354pt, divY=87pt):
    // label right x=358, gap=10 -> controls start at exact x=368, popup width=126
    private static let labelWidth: CGFloat = 358

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Group 1 (y=108..154): Search Engine + Use for Private Browsing checkbox
            VStack(alignment: .leading, spacing: 6) {
                SafariSettingsRow("搜索引擎", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: SearchEngineKind.allCases.map { .item(id: $0, title: $0.displayName) },
                        selectedID: settingsStore.settings.searchEngine
                    ) { selected in
                        settingsStore.settings.searchEngine = selected
                        if settingsStore.settings.useSearchEngineInPrivate {
                            settingsStore.settings.privateSearchEngine = selected
                        }
                    }
                    .frame(width: 126, height: 24)
                }

                SafariSettingsRow("", labelWidth: Self.labelWidth, alignment: .top) {
                    Toggle("同时用于无痕浏览", isOn: $settingsStore.settings.useSearchEngineInPrivate)
                        .toggleStyle(.checkbox)
                }
            }

            // Group 2 (y=176..200): Private Browsing Search Engine
            SafariSettingsRow("无痕浏览搜索引擎", labelWidth: Self.labelWidth, alignment: .center) {
                NativeSafariPopUpButton(
                    entries: SearchEngineKind.allCases.map { .item(id: $0, title: $0.displayName) },
                    selectedID: settingsStore.settings.useSearchEngineInPrivate
                        ? settingsStore.settings.searchEngine
                        : settingsStore.settings.privateSearchEngine,
                    isEnabled: !settingsStore.settings.useSearchEngineInPrivate
                ) { selected in
                    settingsStore.settings.privateSearchEngine = selected
                }
                .frame(width: 126, height: 24)
            }

            // Group 3 (y=222..334): Smart Search Field (5 native checkboxes + 管理网站…)
            SafariSettingsRow("智能搜索栏", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Toggle("包括搜索引擎建议", isOn: $settingsStore.settings.includeSearchEngineSuggestions)
                        .toggleStyle(.checkbox)

                    Toggle("包括 Safarium 建议", isOn: $settingsStore.settings.includeSafariSuggestions)
                        .toggleStyle(.checkbox)

                    HStack(spacing: 10) {
                        Toggle("启用快速网站搜索", isOn: $settingsStore.settings.enableQuickWebsiteSearch)
                            .toggleStyle(.checkbox)

                        Button("管理网站…") {
                            isQuickSearchSheetPresented = true
                        }
                    }

                    Toggle("在后台预加载“最佳搜索结果”", isOn: $settingsStore.settings.preloadTopHitInBackground)
                        .toggleStyle(.checkbox)

                    Toggle("显示起始页", isOn: $settingsStore.settings.showStartPageInSearchField)
                        .toggleStyle(.checkbox)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 21)
        .padding(.trailing, 24)
        .alert("快速网站搜索", isPresented: $isQuickSearchSheetPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text("在智能搜索栏中输入网站名称及关键词（例如“wikipedia 量子力学”）即可快速在目标站点内搜索。")
        }
    }
}
