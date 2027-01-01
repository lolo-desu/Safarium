import AppKit
import SwiftUI

public struct AdvancedSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    private static let lw: CGFloat = 287
    private static let fontSizes = [9, 10, 11, 12, 14, 16, 18, 24].map { SafariPopUpOption.item($0, "\($0)") }
    private static let trackingModes = ["在无痕浏览中", "在所有浏览中"].map { SafariPopUpOption.item($0, $0) }
    private static let encodings = ["中文 (GB 18030)", "Unicode (UTF-8)", "西方 (ISO Latin 1)"].map { (id: $0, title: $0) }
    private static let styleSheets = ["未选择", "系统默认"].map { SafariPopUpOption.item($0, $0) }

    public init(appState: AppState, settingsStore: SettingsStore) { self.appState = appState; self.settingsStore = settingsStore }

    public var body: some View {
        let s = $settingsStore.settings
        VStack(alignment: .leading, spacing: 22) {
            SafariSettingRow("智能搜索栏", labelWidth: Self.lw, alignment: .top) { Toggle("显示完整网站地址", isOn: s.showFullWebsiteAddress).toggleStyle(.checkbox) }
            SafariSettingRow("无障碍", labelWidth: Self.lw, alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Toggle("字体大小不得小于", isOn: s.minimumFontSizeEnabled).toggleStyle(.checkbox)
                        SafariPopUpButton(options: Self.fontSizes, selectedID: settingsStore.settings.minimumFontSize, isEnabled: settingsStore.settings.minimumFontSizeEnabled) {
                            settingsStore.settings.minimumFontSize = $0
                        }.frame(width: 54, height: 22)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Toggle("按下 Tab 键以高亮标记网页上的每一项", isOn: s.pressTabHighlightsWebpageItems).toggleStyle(.checkbox)
                        SettingsFootnote("按下 Option-Tab 键高亮标记每一项。").padding(.leading, 18)
                    }
                }
            }
            SafariSettingRow("隐私", labelWidth: Self.lw, alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Toggle("使用高级追踪和指纹记录保护", isOn: s.blockTrackersAndAds).toggleStyle(.checkbox)
                        SafariPopUpButton(options: Self.trackingModes, selectedID: settingsStore.settings.advancedTrackingProtectionMode) {
                            settingsStore.settings.advancedTrackingProtectionMode = $0
                        }.frame(width: 124, height: 24)
                    }
                    SettingsCheckboxes(spacing: 6, [("允许保护隐私的广告效果监测", s.allowPrivacyPreservingAdMeasurement), ("阻止所有 Cookie", s.blockAllCookies)])
                }
            }
            SafariSettingRow("阅读列表", labelWidth: Self.lw, alignment: .top) { Toggle("自动保存文章以便离线阅读", isOn: s.saveReadingListOffline).toggleStyle(.checkbox) }
            SafariPopUpRow("样式表", labelWidth: Self.lw, controlWidth: 279, options: Self.styleSheets, selection: settingsStore.settings.useMacOSOverlayScrollbars ? "未选择" : "系统默认") {
                settingsStore.settings.useMacOSOverlayScrollbars = ($0 == "未选择")
            }
            SafariPopUpRow("默认编码", labelWidth: Self.lw, controlWidth: 279, items: Self.encodings, selection: s.defaultTextEncoding)
            SafariSettingRow("代理", labelWidth: Self.lw, alignment: .center) {
                Button("更改设置…") { if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") { NSWorkspace.shared.open(url) } }.frame(height: 24)
            }
            SafariSettingRow("", labelWidth: Self.lw, alignment: .top) { Toggle("显示网页开发者功能", isOn: s.showDevelopMenu).toggleStyle(.checkbox) }
            Spacer(minLength: 0)
        }.padding(.top, 21).padding(.trailing, 24)
    }
}
