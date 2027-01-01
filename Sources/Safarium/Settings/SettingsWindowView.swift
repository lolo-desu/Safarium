import AppKit
import SwiftUI

public struct SettingsWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    @Environment(\.controlActiveState) private var controlActiveState
    @Namespace private var tabSelectionNamespace
    @State private var isHelpAlertPresented = false

    private static let helpMessages: [SettingsPaneKind: String] = [
        .general: "配置启动行为、新建窗口与标签页、主页、历史记录与文件下载位置。", .tabs: "切换标签页布局并配置标签页快捷键与链接打开方式。",
        .autoFill: "管理网页表单的联系人、用户名与密码、信用卡及自动填充偏好。", .passwords: "在 macOS “密码”应用中安全管理已保存的网站账号与通行密钥。",
        .search: "选择默认与无痕浏览搜索引擎，并控制智能搜索栏建议与预加载。", .security: "配置欺诈网站警告、仅 HTTPS 安全连接及网页 JavaScript 启用状态。",
        .privacy: "启用跨站追踪阻止、隐藏 IP 地址及管理网站缓存与 Cookie 数据。", .websites: "按类别配置网站权限与页面显示偏好。",
        .profiles: "使用不同用户场景将工作与个人浏览的历史记录、标签页组及扩展分开。", .extensions: "管理已解压的 Chrome 扩展（Manifest V3 / V2），随时启用、停用或重新加载。",
        .advanced: "配置完整网址显示、无障碍选项、隐私保护、默认编码、代理及网页开发者功能。"
    ]

    public init(appState: AppState, settingsStore: SettingsStore) { self.appState = appState; self.settingsStore = settingsStore }
    public static func nativeWindowSize(for pane: SettingsPaneKind) -> NSSize { NSSize(width: SafariMetrics.Settings.windowWidth, height: pane.nativeWindowHeight) }

    public var body: some View {
        let pane = appState.selectedSettingsPane
        VStack(spacing: 0) {
            Text(pane.displayName).font(.system(size: 13, weight: .bold))
                .foregroundStyle(SafariColors.primaryText.opacity(controlActiveState == .inactive ? 0.28 : 0.64)).frame(maxWidth: .infinity).frame(height: 28)
            HStack(spacing: 0) {
                ForEach(SettingsPaneKind.allCases) { item in
                    SettingsToolbarTabButton(pane: item, isSelected: pane == item, namespace: tabSelectionNamespace) {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) { appState.selectedSettingsPane = item }
                    }
                }
            }.frame(maxWidth: .infinity).frame(height: 55).padding(.top, -1).padding(.bottom, 5)
            Divider()
            ZStack(alignment: .bottomTrailing) {
                ZStack(alignment: .top) { activePaneView(for: pane).id(pane).transition(.opacity) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).animation(.easeInOut(duration: 0.18), value: pane)
                NativeSafariHelpButton { isHelpAlertPresented = true }.frame(width: 24, height: 24).padding(.trailing, 20).padding(.bottom, 20).help("Safarium 设置帮助")
            }
        }
        .frame(width: SafariMetrics.Settings.windowWidth).frame(maxHeight: .infinity).background(Color(nsColor: .windowBackgroundColor)).ignoresSafeArea(.all)
        .alert("Safarium \(pane.displayName)设置", isPresented: $isHelpAlertPresented) { Button("好", role: .cancel) {} } message: { Text(Self.helpMessages[pane] ?? "") }
    }

    @ViewBuilder private func activePaneView(for pane: SettingsPaneKind) -> some View {
        switch pane {
        case .general: GeneralSettingsPane(appState: appState, settingsStore: settingsStore)
        case .tabs: TabsSettingsPane(appState: appState, settingsStore: settingsStore)
        case .autoFill: AutoFillSettingsPane(settingsStore: settingsStore)
        case .passwords: PasswordsSettingsPane()
        case .search: SearchSettingsPane(settingsStore: settingsStore)
        case .security: SecuritySettingsPane(settingsStore: settingsStore)
        case .privacy: PrivacySettingsPane(appState: appState, settingsStore: settingsStore)
        case .websites: WebsitesSettingsPane(settingsStore: settingsStore)
        case .profiles: ProfilesSettingsPane(appState: appState)
        case .extensions: ExtensionsSettingsPane(settingsStore: settingsStore)
        case .advanced: AdvancedSettingsPane(appState: appState, settingsStore: settingsStore)
        }
    }
}

private struct SettingsToolbarTabButton: View {
    let pane: SettingsPaneKind, isSelected: Bool, namespace: Namespace.ID, action: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState; @Environment(\.colorScheme) private var colorScheme; @State private var isHovered = false
    var body: some View {
        let active = controlActiveState != .inactive, shape = RoundedRectangle(cornerRadius: 14, style: .continuous), dark = colorScheme == .dark
        let fg: (Bool) -> Color = { isSelected ? (active ? SafariColors.controlAccent : SafariColors.primaryText.opacity($0 ? 0.64 : 0.68)) : SafariColors.primaryText.opacity(active ? ($0 ? 0.54 : 0.56) : ($0 ? 0.36 : 0.32)) }
        Button(action: action) {
            VStack(spacing: 2.5) {
                Image(systemName: pane.systemImage).font(.system(size: 21, weight: .light)).foregroundStyle(fg(true)).frame(height: 25)
                Text(pane.displayName).font(SafariTypography.settingsTabLabel).foregroundStyle(fg(false)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }.frame(width: 55, height: 50).background {
                if isSelected {
                    shape.fill(active ? (dark ? Color.white.opacity(0.14) : .white) : (dark ? Color.white.opacity(0.10) : Color.black.opacity(0.045)))
                        .shadow(color: active ? Color.black.opacity(dark ? 0.28 : 0.085) : .clear, radius: 8, x: 0, y: 2).matchedGeometryEffect(id: "settingsSelectedTab", in: namespace)
                } else if isHovered { shape.fill(SafariColors.capsuleHoverBackground) }
            }.contentShape(shape)
        }.buttonStyle(.plain).onHover { if isHovered != $0 { isHovered = $0 } }.frame(width: 56.2, height: 54)
    }
}

private struct NativeSafariHelpButton: NSViewRepresentable {
    let action: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(action: action) }
    func makeNSView(context: Context) -> NSButton { let b = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.clicked)); b.bezelStyle = .helpButton; b.setButtonType(.momentaryPushIn); return b }
    func updateNSView(_ nsView: NSButton, context: Context) { context.coordinator.action = action }
    @MainActor final class Coordinator: NSObject { var action: () -> Void; init(action: @escaping () -> Void) { self.action = action }; @objc func clicked() { action() } }
}

struct SettingsFootnote: View { let text: String; init(_ text: String) { self.text = text }; var body: some View { Text(text).font(SafariTypography.settingsFootnote).foregroundStyle(SafariColors.secondaryText).lineLimit(nil).fixedSize(horizontal: false, vertical: true) } }
struct SettingsCheckboxes: View { let spacing: CGFloat, items: [(String, Binding<Bool>)]; init(spacing: CGFloat = 8, _ items: [(String, Binding<Bool>)]) { self.spacing = spacing; self.items = items }; var body: some View { VStack(alignment: .leading, spacing: spacing) { ForEach(items.indices, id: \.self) { Toggle(items[$0].0, isOn: items[$0].1).toggleStyle(.checkbox) } } } }
struct SettingsSplitPane<Sidebar: View, Detail: View>: View { @ViewBuilder let sidebar: () -> Sidebar; @ViewBuilder let detail: () -> Detail; var body: some View { HStack(spacing: 11) { SafariSettingsCard { sidebar() }.frame(width: 204).frame(maxHeight: .infinity); SafariSettingsCard { detail() }.frame(maxWidth: .infinity, maxHeight: .infinity) }.padding(.top, 21).padding(.horizontal, 20) } }
