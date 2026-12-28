import SwiftUI

// MARK: - AdvancedSettingsPane (高级 — Exact X/Y Parity with docs/safari-ref/active/16-settings-advanced.png)

public struct AdvancedSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    // Measured directly from active/16-settings-advanced.png (836x538pt):
    // label right edge x=287, gap=10 -> controls start at exact x=297; popups width=279
    // Row 1 智能搜索栏 y=108..124; Bottom checkbox 显示网页开发者功能 y=499..515 (bottom=23pt)
    private static let labelWidth: CGFloat = 287

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Row 1: Exact 0.0pt X/Y match to active/16-settings-advanced.png (y=108, x=297)
            SafariSettingsRow("智能搜索栏", labelWidth: Self.labelWidth, alignment: .top) {
                Toggle("显示完整网站地址", isOn: $settingsStore.settings.showFullWebsiteAddress)
                    .toggleStyle(.checkbox)
            }

            // Chromium Engine Essential Controls (aligned to exact native x=287/297 & popup width=279)
            SafariSettingsRow("User-Agent", labelWidth: Self.labelWidth, alignment: .top) {
                NativeSafariPopUpButton(
                    entries: UserAgentPreset.allCases.map { .item(id: $0, title: $0.displayName) },
                    selectedID: settingsStore.settings.userAgentPreset
                ) { selected in
                    settingsStore.settings.userAgentPreset = selected
                }
                .frame(width: 279, height: 24)

                if settingsStore.settings.userAgentPreset == .custom {
                    TextField("输入自定义 User-Agent", text: $settingsStore.settings.customUserAgent)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 340)
                }
            }

            SafariSettingsRow("网页渲染", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("使用 macOS 悬浮滚动条", isOn: $settingsStore.settings.useMacOSOverlayScrollbars)
                        .toggleStyle(.checkbox)

                    Toggle("启用 200Hz 平滑滚动", isOn: $settingsStore.settings.enableSmoothScrolling200Hz)
                        .toggleStyle(.checkbox)

                    Toggle("启用硬件 GPU 加速", isOn: $settingsStore.settings.enableHardwareGPU)
                        .toggleStyle(.checkbox)
                }
            }

            Spacer(minLength: 0)

            // Bottom row: Exact 0.0pt X/Y match to active/16-settings-advanced.png (y=499, x=297, bottom=23pt)
            SafariSettingsRow("", labelWidth: Self.labelWidth, alignment: .top) {
                Toggle("显示网页开发者功能", isOn: $settingsStore.settings.showDevelopMenu)
                    .toggleStyle(.checkbox)
            }
        }
        .padding(.top, 21)
        .padding(.bottom, 23)
        .padding(.trailing, 24)
    }
}
