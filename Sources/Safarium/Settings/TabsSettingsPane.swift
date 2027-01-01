import SwiftUI

public struct TabsSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    private static let lw: CGFloat = 356
    private static let openPagesOpts = ["自动", "始终", "从不"].map { (id: $0, title: $0) }
    private static let autoCloseOpts = ["手动", "一天后", "一周后", "一个月后"].map { (id: $0, title: $0) }
    private static let legendRows = [
        ("⌘-点按：", "在新标签页中打开链接。"), ("⌘-Shift-点按：", "在新标签页中打开链接，使其成为活跃标签页。"),
        ("⌘-Option-点按：", "在新窗口中打开链接。"), ("⌘-Option-Shift-点按：", "在新窗口中打开链接，使其成为活跃窗口。")
    ]

    public init(appState: AppState, settingsStore: SettingsStore) { self.appState = appState; self.settingsStore = settingsStore }

    public var body: some View {
        let s = $settingsStore.settings
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                SafariPopUpRow("在标签页（而不是窗口）中打开页面", labelWidth: Self.lw, controlWidth: 119, items: Self.openPagesOpts, selection: s.openPagesInTabsMode)
                SafariPopUpRow("自动关闭标签页", labelWidth: Self.lw, controlWidth: 111, items: Self.autoCloseOpts, selection: s.autoCloseTabsMode)
            }
            VStack(alignment: .leading, spacing: 7) {
                SafariSettingRow("标签页布局", labelWidth: Self.lw, alignment: .center) {
                    if let primaryWindow = appState.primaryWindow {
                        TabsLayoutCardsRow(appState: appState, settingsStore: settingsStore, windowState: primaryWindow)
                    } else {
                        HStack(spacing: 13) {
                            TabLayoutPreviewCard(kind: .separate, title: "单独", isSelected: settingsStore.settings.tabBarLayout == .separate) { withAnimation(SafariAnimation.tabSwitch) { settingsStore.settings.tabBarLayout = .separate } }
                            TabLayoutPreviewCard(kind: .compact, title: "紧凑", isSelected: settingsStore.settings.tabBarLayout == .compact) { withAnimation(SafariAnimation.tabSwitch) { settingsStore.settings.tabBarLayout = .compact } }
                        }
                    }
                }
                SafariSettingRow("", labelWidth: Self.lw, alignment: .top) { SettingsCheckboxes(spacing: 6, [("在工具栏中显示网站颜色", s.showColorInToolbar), ("在标签页中始终显示网站标题", s.alwaysShowWebsiteTitlesInTabs)]) }
            }
            SafariSettingRow("导览", labelWidth: Self.lw, alignment: .top) {
                SettingsCheckboxes(spacing: 6, [("按住 ⌘ 键点按会在新标签页中打开链接", s.cmdClickOpensInNewTab), ("打开新标签页或窗口后，使其成为活跃标签页或窗口", s.switchToNewTabImmediately), ("使用 ⌘-1 至 ⌘-9 切换标签页", s.enableCmdNumberTabSwitching)])
            }
            VStack(alignment: .leading, spacing: 3.5) {
                ForEach(Self.legendRows, id: \.0) { keys, desc in
                    HStack(spacing: 10) {
                        Text(keys).font(SafariTypography.settingsFootnote).foregroundStyle(SafariColors.primaryText.opacity(0.85)).frame(width: Self.lw, alignment: .trailing)
                        Text(desc).font(SafariTypography.settingsFootnote).foregroundStyle(SafariColors.primaryText.opacity(0.85))
                    }
                }
            }.padding(.top, -6)
            Spacer(minLength: 0)
        }.padding(.top, 27).padding(.trailing, 24)
    }
}

private struct TabsLayoutCardsRow: View {
    @ObservedObject var appState: AppState; @ObservedObject var settingsStore: SettingsStore; @ObservedObject var windowState: BrowserWindowState
    var body: some View {
        let isVert = settingsStore.settings.tabBarLayout == .compact && windowState.isSidebarVisible, layout = settingsStore.settings.tabBarLayout
        HStack(spacing: 13) {
            TabLayoutPreviewCard(kind: .separate, title: "单独", isSelected: layout == .separate) {
                withAnimation(SafariAnimation.tabSwitch) { settingsStore.settings.tabBarLayout = .separate; if isVert { appState.windows.forEach { $0.isSidebarVisible = false } } }
            }
            TabLayoutPreviewCard(kind: .compact, title: "紧凑", isSelected: layout == .compact && !windowState.isSidebarVisible) {
                withAnimation(SafariAnimation.tabSwitch) { settingsStore.settings.tabBarLayout = .compact; appState.windows.forEach { $0.isSidebarVisible = false } }
            }
            TabLayoutPreviewCard(kind: .vertical, title: "垂直", isSelected: isVert) {
                withAnimation(SafariAnimation.sidebarToggle) { settingsStore.settings.tabBarLayout = .compact; appState.windows.forEach { $0.isSidebarVisible = true } }
            }.help("垂直侧边栏标签页布局")
        }
    }
}

private enum TabPreviewArtworkKind { case separate, compact, vertical }

private struct TabLayoutPreviewCard: View {
    let kind: TabPreviewArtworkKind, title: String, isSelected: Bool, action: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState
    var body: some View {
        let r = SafariMetrics.Settings.tabLayoutCardCornerRadius
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .bottomTrailing) {
                    LinearGradient(colors: [Color(red: 0.11, green: 0.35, blue: 0.62), Color(red: 0.19, green: 0.51, blue: 0.72), Color(red: 0.14, green: 0.44, blue: 0.49)], startPoint: .top, endPoint: .bottomLeading)
                    miniWindowArtwork.background(Color(nsColor: .controlBackgroundColor).opacity(0.92)).clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, style: .continuous)).padding(.top, 10).padding(.leading, 7)
                }.frame(width: 70, height: 50).clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.5) }.padding(4.5)
                    .overlay { if isSelected { RoundedRectangle(cornerRadius: r + 4.5, style: .continuous).strokeBorder(controlActiveState == .inactive ? SafariColors.primaryText.opacity(0.28) : SafariColors.controlAccent, lineWidth: 2.5) } }
                Text(title).font(.system(size: 12.5)).foregroundStyle(SafariColors.primaryText)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @ViewBuilder private var miniWindowArtwork: some View {
        let canvas = Color(nsColor: .windowBackgroundColor).opacity(0.96).frame(maxWidth: .infinity, maxHeight: .infinity)
        let pill = Capsule().fill(Color(nsColor: .windowBackgroundColor)).shadow(color: .black.opacity(0.06), radius: 0.5, y: 0.5)
        let lights = HStack(spacing: 2) { ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.15, green: 0.79, blue: 0.25)], id: \.self) { Circle().fill($0).frame(width: 3.2, height: 3.2) } }
        switch kind {
        case .separate: VStack(spacing: 0) { HStack(spacing: 3) { lights; pill.frame(height: 6.5) }.padding(.horizontal, 4.5).padding(.top, 3.5).padding(.bottom, 2.5); HStack(spacing: 2) { pill.frame(height: 6.5); Capsule().fill(Color.primary.opacity(0.10)).frame(width: 20, height: 6.5) }.padding(.horizontal, 4.5).padding(.bottom, 3.5); canvas }
        case .compact: VStack(spacing: 0) { HStack(spacing: 3) { lights; pill.frame(height: 7.5); Capsule().fill(Color.primary.opacity(0.10)).frame(width: 13, height: 7.5) }.padding(4.5); canvas }
        case .vertical: HStack(spacing: 0) { VStack(alignment: .leading, spacing: 3) { lights; RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(Color(nsColor: .windowBackgroundColor)).frame(height: 6); Spacer(minLength: 0) }.padding(3.5).frame(width: 22).background(Color.primary.opacity(0.08)); VStack(spacing: 0) { Capsule().fill(Color(nsColor: .windowBackgroundColor)).frame(height: 6.5).padding(4); canvas } }
        }
    }
}
