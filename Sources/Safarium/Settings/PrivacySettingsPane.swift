import SwiftUI

// MARK: - PrivacySettingsPane (隐私 — Aligned with 14-settings-privacy.png)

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
            VStack(alignment: .leading, spacing: 18) {
                SafariSettingsRow("网站追踪", alignment: .top) {
                    Toggle("防止跨站追踪", isOn: $settingsStore.settings.blockTrackersAndAds)
                        .toggleStyle(.checkbox)
                }

                SafariSettingsRow("隐藏 IP 地址", alignment: .top) {
                    Toggle("对已知追踪器隐藏 IP 地址", isOn: $settingsStore.settings.hideIPFromTrackers)
                        .toggleStyle(.checkbox)

                    Text("你的 IP 地址可用于确定你的位置等个人信息。若要保护此类信息，Safarium 可对已知跟踪器隐藏你的 IP 地址。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 20)
                        .frame(maxWidth: 360, alignment: .leading)
                }

                SafariSettingsRow("连接安全性", alignment: .top) {
                    Toggle("始终使用安全连接（仅 HTTPS）", isOn: $settingsStore.settings.httpsOnlyMode)
                        .toggleStyle(.checkbox)

                    Toggle("访问欺诈网站时发出警告", isOn: $settingsStore.settings.fraudulentWebsiteWarning)
                        .toggleStyle(.checkbox)
                }

                SafariSettingsRow("网站数据", alignment: .top) {
                    HStack(spacing: 10) {
                        Button("清除缓存与 Cookie…") {
                            isClearCookiesConfirmPresented = true
                        }

                        Button("清除全部浏览数据…") {
                            isClearAllConfirmPresented = true
                        }
                    }

                    if let statusBanner {
                        Text(statusBanner)
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)
                            .padding(.top, 2)
                    }
                }
            }
            .padding(.top, 22)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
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
