import SwiftUI

// MARK: - TabsSettingsPane (标签页 — with Visual Radio Cards Matching Native Safari 26)

public struct TabsSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // Visual Radio-Card Selector: Separate vs Compact Tab Bar
                SafariSettingsRow("标签页布局", alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: SafariMetrics.Settings.tabLayoutCardSpacing + 6) {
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

                        Text(settingsStore.settings.tabBarLayout.subtitle)
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)

                        Toggle("始终显示标签栏", isOn: $settingsStore.settings.alwaysShowTabBar)
                            .toggleStyle(.checkbox)
                            .padding(.top, 2)

                        Toggle("在标签页中显示网站图标", isOn: $settingsStore.settings.showWebsiteIconsInTabs)
                            .toggleStyle(.checkbox)
                    }
                }

                Divider()
                    .padding(.vertical, 2)

                // Navigation & Keyboard Switching
                SafariSettingsRow("导览", alignment: .top) {
                    Toggle("按住 ⌘ 键点按会在新标签页中打开链接", isOn: $settingsStore.settings.cmdClickOpensInNewTab)
                        .toggleStyle(.checkbox)

                    Toggle("打开新标签页或窗口后，使其成为活跃标签页", isOn: $settingsStore.settings.switchToNewTabImmediately)
                        .toggleStyle(.checkbox)

                    Toggle("使用 ⌘-1 至 ⌘-9 切换标签页", isOn: $settingsStore.settings.enableCmdNumberTabSwitching)
                        .toggleStyle(.checkbox)
                }

                // Classic Safari Shortcut Legend Footer
                VStack(alignment: .leading, spacing: 4) {
                    shortcutLegendRow("⌘-点按：", "在新标签页中打开链接。")
                    shortcutLegendRow("⌘-Shift-点按：", "在新标签页中打开链接，使其成为活跃标签页。")
                    shortcutLegendRow("⌘-Option-点按：", "在新窗口中打开链接。")
                    shortcutLegendRow("⇧⌘\\：", "进入或退出标签页概览网格。")
                }
                .padding(.top, 4)
            }
            .padding(SafariMetrics.Settings.contentPadding)
        }
    }

    private func shortcutLegendRow(_ keys: String, _ desc: String) -> some View {
        HStack(spacing: 12) {
            Text(keys)
                .font(SafariTypography.settingsFootnote)
                .foregroundStyle(SafariColors.secondaryText)
                .frame(width: SafariMetrics.Settings.formLabelWidth, alignment: .trailing)
            Text(desc)
                .font(SafariTypography.settingsFootnote)
                .foregroundStyle(SafariColors.secondaryText)
        }
    }
}

// MARK: - Miniature macOS 26 Safari Window Visual Radio Card (78×56pt)

private struct TabLayoutPreviewCard: View {
    let style: TabBarLayoutStyle
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    // Miniature desktop wallpaper backdrop behind window preview
                    LinearGradient(
                        colors: [
                            Color(red: 0.14, green: 0.36, blue: 0.62),
                            Color(red: 0.24, green: 0.56, blue: 0.78),
                            Color(red: 0.16, green: 0.45, blue: 0.50)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    // Miniature Safari window inset from top-left
                    VStack(spacing: 0) {
                        if style == .separate {
                            // Top toolbar with traffic lights + centered URL pill
                            HStack(spacing: 3) {
                                miniTrafficLights
                                Spacer()
                                Capsule()
                                    .fill(Color.primary.opacity(0.14))
                                    .frame(width: 28, height: 6)
                                Spacer()
                            }
                            .padding(.horizontal, 5)
                            .frame(height: 13)

                            // Separate Tab Bar row below toolbar
                            HStack(spacing: 2) {
                                Capsule()
                                    .fill(Color(nsColor: .windowBackgroundColor))
                                    .frame(height: 6)
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
                                Capsule()
                                    .fill(Color.primary.opacity(0.08))
                                    .frame(height: 6)
                            }
                            .padding(.horizontal, 5)
                            .padding(.bottom, 4)
                        } else {
                            // Compact single-row bar: traffic lights + inline active URL tab + inactive tab
                            HStack(spacing: 3) {
                                miniTrafficLights
                                Capsule()
                                    .fill(Color(nsColor: .windowBackgroundColor))
                                    .frame(width: 24, height: 8)
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
                                Capsule()
                                    .fill(Color.primary.opacity(0.08))
                                    .frame(width: 14, height: 8)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 5)
                            .frame(height: 16)
                        }

                        // Mini page content area
                        Color(nsColor: .controlBackgroundColor)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .padding(.top, 9)
                    .padding(.leading, 8)
                }
                .frame(
                    width: SafariMetrics.Settings.tabLayoutCardWidth,
                    height: SafariMetrics.Settings.tabLayoutCardHeight
                )
                .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabLayoutCardCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabLayoutCardCornerRadius, style: .continuous)
                        .strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.5)
                }
                .padding(2.5)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabLayoutCardCornerRadius + 2.5, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2.5)
                    }
                }

                Text(title)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(SafariColors.primaryText)
            }
        }
        .buttonStyle(.plain)
    }

    private var miniTrafficLights: some View {
        HStack(spacing: 2) {
            Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 3.5, height: 3.5)
            Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 3.5, height: 3.5)
            Circle().fill(Color(red: 0.15, green: 0.79, blue: 0.25)).frame(width: 3.5, height: 3.5)
        }
    }
}
