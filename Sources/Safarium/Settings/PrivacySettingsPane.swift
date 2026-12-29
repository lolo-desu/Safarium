import SwiftUI

// MARK: - PrivacySettingsPane (隐私 — Exact 0.0pt Row Parity with docs/safari-ref/active/14-settings-privacy.png)

public struct PrivacySettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    @State private var isManageDataAlertPresented: Bool = false
    @State private var isAboutPrivacyPresented: Bool = false
    @State private var statusBanner: String? = nil

    // Exact coordinates from active/14-settings-privacy.png (836x340pt, divY=87pt):
    // label right x=266, gap=9 -> controls start at exact x=275
    // Row Ys: 网站追踪 y=108, 隐藏IP y=144 (+footnote y=170..195), 网站数据 y=216, 无痕浏览 y=260, bottom bar y=296..320
    private static let labelWidth: CGFloat = 266
    private static let columnGap: CGFloat = 9

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SafariSettingsRow("网站追踪", labelWidth: Self.labelWidth, columnGap: Self.columnGap, alignment: .top) {
                Toggle("防止跨站追踪", isOn: $settingsStore.settings.blockTrackersAndAds)
                    .toggleStyle(.checkbox)
            }

            SafariSettingsRow("隐藏 IP 地址", labelWidth: Self.labelWidth, columnGap: Self.columnGap, alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("对追踪器隐藏 IP 地址", isOn: $settingsStore.settings.hideIPFromTrackers)
                        .toggleStyle(.checkbox)

                    Text("你的 IP 地址可用于确定你的位置等个人信息。为了保护此类信息，Safarium 浏览器可对已知跟踪器隐藏你的 IP 地址。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 19)
                        .frame(maxWidth: 348, alignment: .leading)
                }
            }

            SafariSettingsRow("网站数据", labelWidth: Self.labelWidth, columnGap: Self.columnGap, alignment: .center) {
                HStack(spacing: 10) {
                    Button("管理网站数据…") {
                        isManageDataAlertPresented = true
                    }
                    .frame(height: 24)

                    if let statusBanner {
                        Text(statusBanner)
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)
                    }
                }
            }

            SafariSettingsRow("无痕浏览", labelWidth: Self.labelWidth, columnGap: Self.columnGap, alignment: .top) {
                Toggle("需要密码才能查看锁定标签页", isOn: $settingsStore.settings.requirePasswordForLockedPrivateTabs)
                    .toggleStyle(.checkbox)
            }

            Spacer(minLength: 0)

            // Native bottom bar matching active/14-settings-privacy.png (y=296..320, left x=20, right x=604..779)
            HStack {
                Button("高级设置") {
                    appState.selectedSettingsPane = .advanced
                }
                .frame(height: 24)

                Spacer()

                Button("关于 Safarium 浏览器与隐私…") {
                    isAboutPrivacyPresented = true
                }
                .frame(height: 24)
            }
            .padding(.leading, 20)
            .padding(.trailing, 57)
            .padding(.bottom, 20)
        }
        .padding(.top, 21)
        .confirmationDialog("管理网站数据", isPresented: $isManageDataAlertPresented, titleVisibility: .visible) {
            Button("清除缓存与 Cookie", role: .destructive) {
                appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: false) {
                    statusBanner = "已清除网页缓存与 Cookie。"
                }
            }
            Button("清除全部浏览数据", role: .destructive) {
                appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: true) {
                    statusBanner = "已清除缓存、Cookie 与全部浏览历史。"
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清除 Cookie 可能会使已登录的网站退出登录。你可以仅清除缓存与 Cookie，或清除全部浏览历史记录。")
        }
        .alert("关于 Safarium 浏览器与隐私", isPresented: $isAboutPrivacyPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text("Safarium 内置跨站追踪拦截器与仅 HTTPS 升级保护，所有书签、历史与偏好设置均仅保存在你的本地设备中。")
        }
    }
}
