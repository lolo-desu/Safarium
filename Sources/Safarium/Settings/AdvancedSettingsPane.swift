import AppKit
import SwiftUI

// MARK: - AdvancedSettingsPane (高级 — Exact 0.0pt Row Parity with docs/safari-ref/active/16-settings-advanced.png)

public struct AdvancedSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    // Exact coordinates from active/16-settings-advanced.png (836x538pt, divY=87pt):
    // label right x=287, gap=10 -> controls start at exact x=297; popups width=279
    private static let labelWidth: CGFloat = 287
    private static let fontSizes = [9, 10, 11, 12, 14, 16, 18, 24]
    private static let trackingModes = ["在无痕浏览中", "在所有浏览中"]
    private static let encodingOptions = ["中文 (GB 18030)", "Unicode (UTF-8)", "西方 (ISO Latin 1)"]

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    private var styleSheetSelection: String {
        settingsStore.settings.useMacOSOverlayScrollbars ? "未选择" : "系统默认"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Row 1 (y=108..124): Smart Search Field
            SafariSettingsRow("智能搜索栏", labelWidth: Self.labelWidth, alignment: .top) {
                Toggle("显示完整网站地址", isOn: $settingsStore.settings.showFullWebsiteAddress)
                    .toggleStyle(.checkbox)
            }

            // Group 2 (y=150..211): Accessibility
            SafariSettingsRow("无障碍", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Toggle("字体大小不得小于", isOn: $settingsStore.settings.minimumFontSizeEnabled)
                            .toggleStyle(.checkbox)

                        NativeSafariPopUpButton(
                            entries: Self.fontSizes.map { .item(id: $0, title: "\($0)") },
                            selectedID: settingsStore.settings.minimumFontSize,
                            isEnabled: settingsStore.settings.minimumFontSizeEnabled
                        ) { selected in
                            settingsStore.settings.minimumFontSize = selected
                        }
                        .frame(width: 54, height: 22)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Toggle("按下 Tab 键以高亮标记网页上的每一项", isOn: $settingsStore.settings.pressTabHighlightsWebpageItems)
                            .toggleStyle(.checkbox)

                        Text("按下 Option-Tab 键高亮标记每一项。")
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 18)
                    }
                }
            }

            // Group 3 (y=234..302): Privacy
            SafariSettingsRow("隐私", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Toggle("使用高级追踪和指纹记录保护", isOn: $settingsStore.settings.blockTrackersAndAds)
                            .toggleStyle(.checkbox)

                        NativeSafariPopUpButton(
                            entries: Self.trackingModes.map { .item(id: $0, title: $0) },
                            selectedID: settingsStore.settings.advancedTrackingProtectionMode
                        ) { selected in
                            settingsStore.settings.advancedTrackingProtectionMode = selected
                        }
                        .frame(width: 124, height: 24)
                    }

                    Toggle("允许保护隐私的广告效果监测", isOn: $settingsStore.settings.allowPrivacyPreservingAdMeasurement)
                        .toggleStyle(.checkbox)

                    Toggle("阻止所有 Cookie", isOn: $settingsStore.settings.blockAllCookies)
                        .toggleStyle(.checkbox)
                }
            }

            // Group 4 (y=324..340): Reading List
            SafariSettingsRow("阅读列表", labelWidth: Self.labelWidth, alignment: .top) {
                Toggle("自动保存文章以便离线阅读", isOn: $settingsStore.settings.saveReadingListOffline)
                    .toggleStyle(.checkbox)
            }

            // Group 5 (y=362..386): Style Sheet (wired to macOS overlay scrollbar injection)
            SafariSettingsRow("样式表", labelWidth: Self.labelWidth, alignment: .center) {
                NativeSafariPopUpButton(
                    entries: [
                        .item(id: "未选择", title: "未选择"),
                        .item(id: "系统默认", title: "系统默认")
                    ],
                    selectedID: styleSheetSelection
                ) { selected in
                    settingsStore.settings.useMacOSOverlayScrollbars = (selected == "未选择")
                }
                .frame(width: 279, height: 24)
            }

            // Group 6 (y=408..432): Default Encoding
            SafariSettingsRow("默认编码", labelWidth: Self.labelWidth, alignment: .center) {
                NativeSafariPopUpButton(
                    entries: Self.encodingOptions.map { .item(id: $0, title: $0) },
                    selectedID: settingsStore.settings.defaultTextEncoding
                ) { selected in
                    settingsStore.settings.defaultTextEncoding = selected
                }
                .frame(width: 279, height: 24)
            }

            // Group 7 (y=454..478): Proxies
            SafariSettingsRow("代理", labelWidth: Self.labelWidth, alignment: .center) {
                Button("更改设置…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .frame(height: 24)
            }

            // Bottom row (y=499..515): Show features for web developers
            SafariSettingsRow("", labelWidth: Self.labelWidth, alignment: .top) {
                Toggle("显示网页开发者功能", isOn: $settingsStore.settings.showDevelopMenu)
                    .toggleStyle(.checkbox)
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 21)
        .padding(.trailing, 24)
    }
}
