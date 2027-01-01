import AppKit
import SwiftUI

public struct AutoFillSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    public init(settingsStore: SettingsStore) { self.settingsStore = settingsStore }
    public var body: some View {
        let s = $settingsStore.settings
        VStack(alignment: .leading, spacing: 14) {
            SafariSettingRow("自动填充网页表单", labelWidth: 290, alignment: .top) { SettingsCheckboxes(spacing: 10, [("使用通讯录中的信息", s.autoFillContacts), ("用户名和密码", s.autoFillUsernamesAndPasswords), ("信用卡", s.autoFillCreditCards), ("其他表单", s.autoFillOtherForms)]) }; Spacer(minLength: 0)
        }.padding(.top, 24).padding(.trailing, 24)
    }
}

public struct PasswordsSettingsPane: View {
    public init() {}
    public var body: some View {
        SettingsEmptyHeroPane(symbol: "key.fill", title: "在“密码”应用中管理已保存的网站密码与通行密钥。", buttonTitle: "打开“密码”设置…") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Passwords-Settings.extension") { NSWorkspace.shared.open(url) }
        }
    }
}

public struct SecuritySettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    public init(settingsStore: SettingsStore) { self.settingsStore = settingsStore }
    public var body: some View {
        let s = $settingsStore.settings
        VStack(alignment: .leading, spacing: 20) {
            SafariSettingRow("欺诈性网站", labelWidth: 280, alignment: .top) { Toggle("访问欺诈性网站时发出警告", isOn: s.fraudulentWebsiteWarning).toggleStyle(.checkbox) }
            SafariSettingRow("网页内容", labelWidth: 280, alignment: .top) { SettingsCheckboxes(spacing: 8, [("启用 JavaScript", s.enableJavaScript), ("始终使用安全连接（仅 HTTPS）", s.httpsOnlyMode)]) }; Spacer(minLength: 0)
        }.padding(.top, 24).padding(.trailing, 24)
    }
}

public struct WebsitesSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore; @Environment(\.controlActiveState) private var controlActiveState; @State private var selectedCategory = "弹出式窗口"
    private let categories = ["阅读器", "内容拦截器", "自动播放", "页面缩放", "摄像头", "麦克风", "位置", "通知", "下载", "弹出式窗口"]
    public init(settingsStore: SettingsStore) { self.settingsStore = settingsStore }
    public var body: some View {
        let isActive = controlActiveState != .inactive
        SettingsSplitPane {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("通用").font(.system(size: 11)).foregroundStyle(SafariColors.secondaryText).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
                    ForEach(categories, id: \.self) { cat in
                        let sel = selectedCategory == cat
                        HStack { Text(cat).font(.system(size: 13)).foregroundStyle(sel && isActive ? .white : SafariColors.primaryText); Spacer() }
                            .padding(.horizontal, 12).padding(.vertical, 6).background(sel ? (isActive ? SafariColors.controlAccent : Color.primary.opacity(0.12)) : .clear).contentShape(Rectangle()).onTapGesture { selectedCategory = cat }
                    }
                }
            }.clipped()
        } detail: { VStack(spacing: 10) { Spacer(); Text("当前没有为“\(selectedCategory)”配置特定网站规则。").font(SafariTypography.settingsLabel).foregroundStyle(SafariColors.secondaryText); Spacer() }.frame(maxWidth: .infinity, maxHeight: .infinity) }.padding(.bottom, 49)
    }
}

public struct ProfilesSettingsPane: View {
    @ObservedObject var appState: AppState
    public init(appState: AppState) { self.appState = appState }
    public var body: some View { SettingsEmptyHeroPane(symbol: "person.2.fill", title: "使用用户场景将“工作”和“个人”等浏览主题分开。", subtitle: "每个用户场景可拥有独立的历史记录、标签页组和个人收藏。", buttonTitle: "开始使用用户场景") { _ = appState.createTabGroup(name: "工作") } }
}

private struct SettingsEmptyHeroPane: View {
    let symbol: String, title: String; var subtitle: String? = nil; let buttonTitle: String, action: () -> Void
    var body: some View {
        VStack(spacing: 14) { Spacer(); Image(systemName: symbol).font(.system(size: 36, weight: .light)).foregroundStyle(SafariColors.secondaryText); Text(title).font(SafariTypography.settingsLabel).foregroundStyle(SafariColors.primaryText); if let subtitle { SettingsFootnote(subtitle) }; Button(buttonTitle, action: action); Spacer() }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
