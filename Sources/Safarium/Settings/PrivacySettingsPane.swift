import SwiftUI

// MARK: - PrivacySettingsPane (隐私与安全)

public struct PrivacySettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    @State private var isClearCookiesConfirmPresented: Bool = false
    @State private var isClearAllConfirmPresented: Bool = false
    @State private var statusBanner: String? = nil

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                SafariSettingsRow("网站追踪", alignment: .top) {
                    HStack(spacing: 10) {
                        Toggle("阻止跨站追踪器与广告", isOn: $settingsStore.settings.blockTrackersAndAds)
                            .toggleStyle(.checkbox)

                        if appState.privacyStats.totalTrackersBlocked > 0 {
                            Text("已拦截 \(appState.privacyStats.totalTrackersBlocked) 次")
                                .font(SafariTypography.badge)
                                .foregroundStyle(SafariColors.privacyShieldGreen)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    SafariColors.privacyShieldGreen.opacity(0.14),
                                    in: Capsule()
                                )
                        }
                    }

                    Text("通过内置 Chromium 请求拦截器实时阻断常见第三方统计、追踪像素与广告域名。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 20)
                        .padding(.bottom, 4)

                    Toggle("向已知追踪器隐藏 IP 地址", isOn: $settingsStore.settings.hideIPFromTrackers)
                        .toggleStyle(.checkbox)
                }

                Divider()
                    .padding(.vertical, 2)

                SafariSettingsRow("连接安全性", alignment: .top) {
                    Toggle("仅 HTTPS 模式（自动升级不安全 HTTP 请求）", isOn: $settingsStore.settings.httpsOnlyMode)
                        .toggleStyle(.checkbox)

                    Toggle("访问欺诈或恶意网站时发出警告", isOn: $settingsStore.settings.fraudulentWebsiteWarning)
                        .toggleStyle(.checkbox)
                }

                Divider()
                    .padding(.vertical, 2)

                SafariSettingsRow("Cookie 与网站数据", alignment: .top) {
                    HStack(spacing: 10) {
                        Button("清除缓存与 Cookie…") {
                            isClearCookiesConfirmPresented = true
                        }

                        Button("清除全部浏览数据…") {
                            isClearAllConfirmPresented = true
                        }
                    }

                    Text("本地配置文件保存在 ~/Library/Application Support/Safarium/Profile。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)

                    if let statusBanner {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(SafariColors.privacyShieldGreen)
                            Text(statusBanner)
                                .font(.system(size: 12))
                                .foregroundStyle(SafariColors.primaryText)
                        }
                        .padding(.top, 2)
                    }
                }
            }
            .padding(SafariMetrics.Settings.contentPadding)
        }
        .alert("清除缓存与 Cookie？", isPresented: $isClearCookiesConfirmPresented) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: false) {
                    statusBanner = "已成功清除网页缓存与 Cookie。"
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
