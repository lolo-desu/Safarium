import AppKit
import SwiftUI

// MARK: - AutoFillSettingsPane (自动填充)

public struct AutoFillSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    private static let labelWidth: CGFloat = 290

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SafariSettingsRow("自动填充网页表单", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("使用通讯录中的信息", isOn: $settingsStore.settings.autoFillContacts)
                        .toggleStyle(.checkbox)

                    Toggle("用户名和密码", isOn: $settingsStore.settings.autoFillUsernamesAndPasswords)
                        .toggleStyle(.checkbox)

                    Toggle("信用卡", isOn: $settingsStore.settings.autoFillCreditCards)
                        .toggleStyle(.checkbox)

                    Toggle("其他表单", isOn: $settingsStore.settings.autoFillOtherForms)
                        .toggleStyle(.checkbox)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 24)
        .padding(.trailing, 24)
    }
}

// MARK: - PasswordsSettingsPane (密码)

public struct PasswordsSettingsPane: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(systemName: "key.fill")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(SafariColors.secondaryText)

            Text("在“密码”应用中管理已保存的网站密码与通行密钥。")
                .font(SafariTypography.settingsLabel)
                .foregroundStyle(SafariColors.primaryText)

            Button("打开“密码”设置…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Passwords-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - SecuritySettingsPane (安全性)

public struct SecuritySettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    private static let labelWidth: CGFloat = 280

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SafariSettingsRow("欺诈性网站", labelWidth: Self.labelWidth, alignment: .top) {
                Toggle("访问欺诈性网站时发出警告", isOn: $settingsStore.settings.fraudulentWebsiteWarning)
                    .toggleStyle(.checkbox)
            }

            SafariSettingsRow("网页内容", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("启用 JavaScript", isOn: $settingsStore.settings.enableJavaScript)
                        .toggleStyle(.checkbox)

                    Toggle("始终使用安全连接（仅 HTTPS）", isOn: $settingsStore.settings.httpsOnlyMode)
                        .toggleStyle(.checkbox)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 24)
        .padding(.trailing, 24)
    }
}

// MARK: - WebsitesSettingsPane (网站)

public struct WebsitesSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var selectedCategory: String = "弹出式窗口"

    private let categories = ["阅读器", "内容拦截器", "自动播放", "页面缩放", "摄像头", "麦克风", "位置", "通知", "下载", "弹出式窗口"]

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        HStack(spacing: 11) {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("通用")
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .padding(.bottom, 4)

                    ForEach(categories, id: \.self) { category in
                        let isSelected = selectedCategory == category
                        let isActive = controlActiveState != .inactive
                        HStack {
                            Text(category)
                                .font(.system(size: 13))
                                .foregroundStyle(isSelected && isActive ? .white : SafariColors.primaryText)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(isSelected ? (isActive ? SafariColors.controlAccent : Color.primary.opacity(0.12)) : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedCategory = category
                        }
                    }
                }
            }
            .clipped()
            .frame(width: 204)
            .frame(maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay {
                Rectangle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }

            VStack(spacing: 10) {
                Spacer()
                Text("当前没有为“\(selectedCategory)”配置特定网站规则。")
                    .font(SafariTypography.settingsLabel)
                    .foregroundStyle(SafariColors.secondaryText)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay {
                Rectangle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }
        }
        .padding(.top, 21)
        .padding(.horizontal, 20)
        .padding(.bottom, 49)
    }
}

// MARK: - ProfilesSettingsPane (用户场景)

public struct ProfilesSettingsPane: View {
    @ObservedObject var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(systemName: "person.2.fill")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(SafariColors.secondaryText)

            Text("使用用户场景将“工作”和“个人”等浏览主题分开。")
                .font(SafariTypography.settingsLabel)
                .foregroundStyle(SafariColors.primaryText)

            Text("每个用户场景可拥有独立的历史记录、标签页组和个人收藏。")
                .font(SafariTypography.settingsFootnote)
                .foregroundStyle(SafariColors.secondaryText)

            Button("开始使用用户场景") {
                _ = appState.createTabGroup(name: "工作")
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
