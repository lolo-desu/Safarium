import SwiftUI

// MARK: - AdvancedSettingsPane (高级 — Aligned with 16-settings-advanced.png)

public struct AdvancedSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                // Row 1: Exact match to 16-settings-advanced.png top row
                SafariSettingsRow("智能搜索栏", alignment: .top) {
                    Toggle("显示完整网站地址", isOn: $settingsStore.settings.showFullWebsiteAddress)
                        .toggleStyle(.checkbox)
                }

                // Chromium Engine Essential Controls (native Safari Preferences style)
                SafariSettingsRow("User-Agent", alignment: .top) {
                    NativeSafariPopUpButton(
                        entries: UserAgentPreset.allCases.map { .item(id: $0, title: $0.displayName) },
                        selectedID: settingsStore.settings.userAgentPreset
                    ) { selected in
                        settingsStore.settings.userAgentPreset = selected
                    }
                    .frame(width: 218, height: 24)

                    if settingsStore.settings.userAgentPreset == .custom {
                        TextField("输入自定义 User-Agent", text: $settingsStore.settings.customUserAgent)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 340)
                    }
                }

                SafariSettingsRow("网页渲染", alignment: .top) {
                    Toggle("使用 macOS 悬浮滚动条", isOn: $settingsStore.settings.useMacOSOverlayScrollbars)
                        .toggleStyle(.checkbox)

                    Toggle("启用 200Hz 平滑滚动", isOn: $settingsStore.settings.enableSmoothScrolling200Hz)
                        .toggleStyle(.checkbox)

                    Toggle("启用硬件 GPU 加速", isOn: $settingsStore.settings.enableHardwareGPU)
                        .toggleStyle(.checkbox)
                }

                // Bottom row: Exact match to 16-settings-advanced.png bottom checkbox
                SafariSettingsRow("", alignment: .top) {
                    Toggle("显示网页开发者功能", isOn: $settingsStore.settings.showDevelopMenu)
                        .toggleStyle(.checkbox)
                }
            }
            .padding(.top, 22)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
    }
}
