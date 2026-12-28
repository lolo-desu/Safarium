import SwiftUI

// MARK: - PrivacySettingsPane (隐私 — Exact X/Y Parity with docs/safari-ref/active/14-settings-privacy.png)

public struct PrivacySettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    @State private var isClearCookiesConfirmPresented: Bool = false
    @State private var isClearAllConfirmPresented: Bool = false
    @State private var statusBanner: String? = nil

    // Measured directly from active/14-settings-privacy.png (836x340pt):
    // label right edge x=266, gap=9 -> controls start at exact x=275
    // row Ys: 网站追踪 y=108, 隐藏IP y=144 (+footnote y=170..195), 网站数据 y=216, 连接安全性 y=260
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

                    Text("你的 IP 地址可用于确定你的位置等个人信息。为了保护此类信息，Safarium 可对已知跟踪器隐藏你的 IP 地址。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 19)
                        .frame(maxWidth: 365, alignment: .leading)
                }
            }

            SafariSettingsRow("网站数据", labelWidth: Self.labelWidth, columnGap: Self.columnGap, alignment: .center) {
                HStack(spacing: 10) {
                    Button("清除缓存与 Cookie…") {
                        isClearCookiesConfirmPresented = true
                    }

                    Button("清除全部浏览数据…") {
                        isClearAllConfirmPresented = true
                    }

                    if let statusBanner {
                        Text(statusBanner)
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)
                    }
                }
            }

            SafariSettingsRow("连接安全性", labelWidth: Self.labelWidth, columnGap: Self.columnGap, alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("始终使用安全连接（仅 HTTPS）", isOn: $settingsStore.settings.httpsOnlyMode)
                        .toggleStyle(.checkbox)

                    Toggle("访问欺诈网站时发出警告", isOn: $settingsStore.settings.fraudulentWebsiteWarning)
                        .toggleStyle(.checkbox)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 21)
        .padding(.trailing, 24)
        .alert("清除缓存与 Cookie？", isPresented: $isClearCookiesConfirmPresented) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: false) {
                    statusBanner = "已清除网页缓存与 Cookie。"
                }
            }
        } message: {
            Text("清除 Cookie 可能会使已登录的网站退出登录，但不会删除你的书签与历史记录。")
        }
        .alert("清除全部浏览数据？", isPresented: $isClearAllConfirmPresented) {
            Button("取消", role: .cancel) {}
            Button("全部清除", role: .destructive) {
                appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: true) {
                    statusBanner = "已清除缓存、Cookie 与全部浏览历史。"
                }
            }
        } message: {
            Text("此操作将同时清除所有浏览历史记录、缓存文件和 Cookie，且不可撤销。")
        }
    }
}
