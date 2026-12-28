import SwiftUI

// MARK: - TabsSettingsPane (标签页 — Exact X/Y Parity with docs/safari-ref/active/12-settings-tabs.png)

public struct TabsSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore

    // Measured directly from active/12-settings-tabs.png (836x465pt):
    // label right edge x=356, gap=10 -> controls start at exact x=366
    private static let labelWidth: CGFloat = 356

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Visual Radio-Card Selector: Separate vs Compact Tab Bar
            VStack(alignment: .leading, spacing: 8) {
                SafariSettingsRow("标签页布局", labelWidth: Self.labelWidth, alignment: .center) {
                    // Center-to-center pitch 92pt matching active/12-settings-tabs.png (card outer 79pt + 13pt gap)
                    HStack(spacing: 13) {
                        TabLayoutPreviewCard(
                            style: .separate,
                            title: "单独",
                            isSelected: settingsStore.settings.tabBarLayout == .separate
                        ) {
                            withAnimation(SafariAnimation.tabSwitch) {
                                settingsStore.settings.tabBarLayout = .separate
                            }
                        }

                        TabLayoutPreviewCard(
                            style: .compact,
                            title: "紧凑",
                            isSelected: settingsStore.settings.tabBarLayout == .compact
                        ) {
                            withAnimation(SafariAnimation.tabSwitch) {
                                settingsStore.settings.tabBarLayout = .compact
                            }
                        }
                    }
                }

                SafariSettingsRow("", labelWidth: Self.labelWidth, alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("始终显示标签栏", isOn: $settingsStore.settings.alwaysShowTabBar)
                            .toggleStyle(.checkbox)

                        Toggle("在标签页中显示网站图标", isOn: $settingsStore.settings.showWebsiteIconsInTabs)
                            .toggleStyle(.checkbox)
                    }
                }
            }

            // Navigation & Keyboard Switching
            SafariSettingsRow("导览", labelWidth: Self.labelWidth, alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("按住 ⌘ 键点按会在新标签页中打开链接", isOn: $settingsStore.settings.cmdClickOpensInNewTab)
                        .toggleStyle(.checkbox)

                    Toggle("打开新标签页或窗口后，使其成为活跃标签页或窗口", isOn: $settingsStore.settings.switchToNewTabImmediately)
                        .toggleStyle(.checkbox)

                    Toggle("使用 ⌘-1 至 ⌘-9 切换标签页", isOn: $settingsStore.settings.enableCmdNumberTabSwitching)
                        .toggleStyle(.checkbox)
                }
            }

            // Native Safari Shortcut Legend Footer (16pt row pitch matching active/12-settings-tabs.png)
            VStack(alignment: .leading, spacing: 4) {
                shortcutLegendRow("⌘-点按：", "在新标签页中打开链接。")
                shortcutLegendRow("⌘-Shift-点按：", "在新标签页中打开链接，使其成为活跃标签页。")
                shortcutLegendRow("⌘-Option-点按：", "在新窗口中打开链接。")
                shortcutLegendRow("⇧⌘\\：", "进入或退出标签页概览。")
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 28)
        .padding(.trailing, 24)
    }

    private func shortcutLegendRow(_ keys: String, _ desc: String) -> some View {
        HStack(spacing: 10) {
            Text(keys)
                .font(SafariTypography.settingsFootnote)
                .foregroundStyle(SafariColors.primaryText.opacity(0.85))
                .frame(width: Self.labelWidth, alignment: .trailing)
            Text(desc)
                .font(SafariTypography.settingsFootnote)
                .foregroundStyle(SafariColors.primaryText.opacity(0.85))
        }
    }
}

// MARK: - Miniature macOS 26 Safari Window Visual Radio Card (70×50pt thumbnail + 2pt gap + 2.5pt ring = 79×59pt)

private struct TabLayoutPreviewCard: View {
    let style: TabBarLayoutStyle
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .bottomTrailing) {
                    // Miniature macOS 26 Tahoe ocean/mountain wallpaper backdrop
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.35, blue: 0.62),
                            Color(red: 0.19, green: 0.51, blue: 0.72),
                            Color(red: 0.14, green: 0.44, blue: 0.49)
                        ],
                        startPoint: .top,
                        endPoint: .bottomLeading
                    )

                    // Miniature Safari window inset from top-left
                    VStack(spacing: 0) {
                        if style == .separate {
                            // Top toolbar: traffic lights + centered pill URL bar
                            HStack(spacing: 3) {
                                miniTrafficLights
                                Capsule()
                                    .fill(Color(nsColor: .windowBackgroundColor))
                                    .frame(height: 6.5)
                                    .shadow(color: .black.opacity(0.06), radius: 0.5, y: 0.5)
                            }
                            .padding(.horizontal, 4.5)
                            .padding(.top, 3.5)
                            .padding(.bottom, 2.5)

                            // Separate Tab Bar row below toolbar
                            HStack(spacing: 2) {
                                Capsule()
                                    .fill(Color(nsColor: .windowBackgroundColor))
                                    .frame(height: 6.5)
                                    .shadow(color: .black.opacity(0.06), radius: 0.5, y: 0.5)
                                Capsule()
                                    .fill(Color.primary.opacity(0.10))
                                    .frame(width: 20, height: 6.5)
                            }
                            .padding(.horizontal, 4.5)
                            .padding(.bottom, 3.5)
                        } else {
                            // Compact single-row toolbar: traffic lights + active URL capsule + inactive tab
                            HStack(spacing: 3) {
                                miniTrafficLights
                                Capsule()
                                    .fill(Color(nsColor: .windowBackgroundColor))
                                    .frame(height: 7.5)
                                    .shadow(color: .black.opacity(0.06), radius: 0.5, y: 0.5)
                                Capsule()
                                    .fill(Color.primary.opacity(0.10))
                                    .frame(width: 13, height: 7.5)
                            }
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 4.5)
                        }

                        // Mini page viewport
                        Color(nsColor: .windowBackgroundColor)
                            .opacity(0.96)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.92))
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 6,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 0,
                            style: .continuous
                        )
                    )
                    .padding(.top, 10)
                    .padding(.leading, 7)
                }
                .frame(width: 70, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabLayoutCardCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabLayoutCardCornerRadius, style: .continuous)
                        .strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.5)
                }
                .padding(4.5)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabLayoutCardCornerRadius + 4.5, style: .continuous)
                            .strokeBorder(
                                controlActiveState == .inactive ? SafariColors.primaryText.opacity(0.28) : Color.accentColor,
                                lineWidth: 2.5
                            )
                    }
                }

                Text(title)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(SafariColors.primaryText)
            }
        }
        .buttonStyle(.plain)
    }

    private var miniTrafficLights: some View {
        HStack(spacing: 2) {
            Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 3.2, height: 3.2)
            Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 3.2, height: 3.2)
            Circle().fill(Color(red: 0.15, green: 0.79, blue: 0.25)).frame(width: 3.2, height: 3.2)
        }
    }
}
