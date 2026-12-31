import SwiftUI

// MARK: - TabsSettingsPane (标签页 — Exact 0.0pt Row Parity with docs/safari-ref/active/12-settings-tabs.png)

public struct TabsSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    // Exact coordinates from active/12-settings-tabs.png (836x465pt, divY=87pt):
    // label right x=356, gap=10 -> controls start at exact x=366
    private static let labelWidth: CGFloat = 356
    private static let openPagesOptions = ["自动", "始终", "从不"]
    private static let autoCloseOptions = ["手动", "一天后", "一周后", "一个月后"]

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top 2 native pop-ups (y=114..138 & y=148..172)
            VStack(alignment: .leading, spacing: 10) {
                SafariSettingsRow("在标签页（而不是窗口）中打开页面", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: Self.openPagesOptions.map { .item(id: $0, title: $0) },
                        selectedID: settingsStore.settings.openPagesInTabsMode
                    ) { selected in
                        settingsStore.settings.openPagesInTabsMode = selected
                    }
                    .frame(width: 119, height: 24)
                }

                SafariSettingsRow("自动关闭标签页", labelWidth: Self.labelWidth, alignment: .center) {
                    NativeSafariPopUpButton(
                        entries: Self.autoCloseOptions.map { .item(id: $0, title: $0) },
                        selectedID: settingsStore.settings.autoCloseTabsMode
                    ) { selected in
                        settingsStore.settings.autoCloseTabsMode = selected
                    }
                    .frame(width: 111, height: 24)
                }
            }

            // Visual Radio-Card Selector: 单独 / 紧凑 / 垂直 (y=186..258) + 2 checkboxes (y=265..303)
            VStack(alignment: .leading, spacing: 7) {
                SafariSettingsRow("标签页布局", labelWidth: Self.labelWidth, alignment: .center) {
                    if let primaryWindow = appState.primaryWindow {
                        TabsLayoutCardsRow(
                            appState: appState,
                            settingsStore: settingsStore,
                            windowState: primaryWindow
                        )
                    } else {
                        HStack(spacing: 13) {
                            TabLayoutPreviewCard(
                                kind: .separate,
                                title: "单独",
                                isSelected: settingsStore.settings.tabBarLayout == .separate
                            ) {
                                withAnimation(SafariAnimation.tabSwitch) {
                                    settingsStore.settings.tabBarLayout = .separate
                                }
                            }

                            TabLayoutPreviewCard(
                                kind: .compact,
                                title: "紧凑",
                                isSelected: settingsStore.settings.tabBarLayout == .compact
                            ) {
                                withAnimation(SafariAnimation.tabSwitch) {
                                    settingsStore.settings.tabBarLayout = .compact
                                }
                            }
                        }
                    }
                }

                SafariSettingsRow("", labelWidth: Self.labelWidth, alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("在工具栏中显示网站颜色", isOn: $settingsStore.settings.showColorInToolbar)
                            .toggleStyle(.checkbox)

                        Toggle("在标签页中始终显示网站标题", isOn: $settingsStore.settings.alwaysShowWebsiteTitlesInTabs)
                            .toggleStyle(.checkbox)
                    }
                }
            }

            // Navigation & Keyboard Switching (y=317..377)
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

            // Native Safari Shortcut Legend Footer (y=385, 401, 417, 433)
            VStack(alignment: .leading, spacing: 3.5) {
                shortcutLegendRow("⌘-点按：", "在新标签页中打开链接。")
                shortcutLegendRow("⌘-Shift-点按：", "在新标签页中打开链接，使其成为活跃标签页。")
                shortcutLegendRow("⌘-Option-点按：", "在新窗口中打开链接。")
                shortcutLegendRow("⌘-Option-Shift-点按：", "在新窗口中打开链接，使其成为活跃窗口。")
            }
            .padding(.top, -6)

            Spacer(minLength: 0)
        }
        .padding(.top, 27)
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

// MARK: - Live-Observed Tab Layout Cards Row (单独 / 紧凑 / 垂直)

private struct TabsLayoutCardsRow: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var windowState: BrowserWindowState

    private var isVerticalModeActive: Bool {
        settingsStore.settings.tabBarLayout == .compact && windowState.isSidebarVisible
    }

    var body: some View {
        HStack(spacing: 13) {
            TabLayoutPreviewCard(
                kind: .separate,
                title: "单独",
                isSelected: settingsStore.settings.tabBarLayout == .separate
            ) {
                withAnimation(SafariAnimation.tabSwitch) {
                    let wasVertical = isVerticalModeActive
                    settingsStore.settings.tabBarLayout = .separate
                    if wasVertical {
                        for win in appState.windows {
                            win.isSidebarVisible = false
                        }
                    }
                }
            }

            TabLayoutPreviewCard(
                kind: .compact,
                title: "紧凑",
                isSelected: settingsStore.settings.tabBarLayout == .compact && !windowState.isSidebarVisible
            ) {
                withAnimation(SafariAnimation.tabSwitch) {
                    settingsStore.settings.tabBarLayout = .compact
                    for win in appState.windows {
                        win.isSidebarVisible = false
                    }
                }
            }

            TabLayoutPreviewCard(
                kind: .vertical,
                title: "垂直",
                isSelected: isVerticalModeActive
            ) {
                withAnimation(SafariAnimation.sidebarToggle) {
                    settingsStore.settings.tabBarLayout = .compact
                    for win in appState.windows {
                        win.isSidebarVisible = true
                    }
                }
            }
            .help("垂直侧边栏标签页布局")
        }
    }
}

// MARK: - Miniature macOS 26 Safari Window Visual Radio Card (70×50pt thumbnail + 2pt gap + 2.5pt ring = 79×59pt)

private enum TabPreviewArtworkKind {
    case separate
    case compact
    case vertical
}

private struct TabLayoutPreviewCard: View {
    let kind: TabPreviewArtworkKind
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .bottomTrailing) {
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.35, blue: 0.62),
                            Color(red: 0.19, green: 0.51, blue: 0.72),
                            Color(red: 0.14, green: 0.44, blue: 0.49)
                        ],
                        startPoint: .top,
                        endPoint: .bottomLeading
                    )

                    miniWindowArtwork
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
                                controlActiveState == .inactive ? SafariColors.primaryText.opacity(0.28) : SafariColors.controlAccent,
                                lineWidth: 2.5
                            )
                    }
                }

                Text(title)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(SafariColors.primaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var miniWindowArtwork: some View {
        switch kind {
        case .separate:
            VStack(spacing: 0) {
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

                Color(nsColor: .windowBackgroundColor)
                    .opacity(0.96)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .compact:
            VStack(spacing: 0) {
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

                Color(nsColor: .windowBackgroundColor)
                    .opacity(0.96)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .vertical:
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    miniTrafficLights
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .frame(height: 6)
                    Spacer(minLength: 0)
                }
                .padding(3.5)
                .frame(width: 22)
                .background(Color.primary.opacity(0.08))

                VStack(spacing: 0) {
                    HStack(spacing: 3) {
                        Capsule()
                            .fill(Color(nsColor: .windowBackgroundColor))
                            .frame(height: 6.5)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)

                    Color(nsColor: .windowBackgroundColor)
                        .opacity(0.96)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private var miniTrafficLights: some View {
        HStack(spacing: 2) {
            Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 3.2, height: 3.2)
            Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 3.2, height: 3.2)
            Circle().fill(Color(red: 0.15, green: 0.79, blue: 0.25)).frame(width: 3.2, height: 3.2)
        }
    }
}
