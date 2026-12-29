import AppKit
import SwiftUI

// MARK: - SettingsWindowView (Authentic macOS 26 Tahoe Safari Preferences — 11 Native Tabs, 836pt Exact Geometry)

public struct SettingsWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    @Environment(\.controlActiveState) private var controlActiveState
    @Namespace private var tabSelectionNamespace
    @State private var isHelpAlertPresented: Bool = false

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    private var titleForeground: Color {
        SafariColors.primaryText.opacity(controlActiveState == .inactive ? 0.28 : 0.64)
    }

    /// Exact native macOS 26.7.5 Safari Settings dimensions measured from `docs/safari-ref/active/11..16`.
    public static func nativeWindowSize(for pane: SettingsPaneKind) -> NSSize {
        NSSize(width: SafariMetrics.Settings.windowWidth, height: pane.nativeWindowHeight)
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top 28pt centered titlebar strip (active rgb(108,108,108) / inactive rgb(197,197,197) matching active/11..16)
            Text(appState.selectedSettingsPane.displayName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(titleForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 28)

            // Centered 11-icon native macOS 26 Liquid Glass SF Symbol tab strip:
            // 11 × 56.2pt pitch = 618.2pt -> cx = 137.0..699.0pt (0.0pt locked to active/11..16)
            // 28 - 1 + 55 + 5 = 87.0pt -> hairline Divider lands at exact native y = 87.0pt
            settingsToolbarStrip
                .padding(.top, -1)
                .padding(.bottom, 5)

            Divider()

            // Active Settings Pane with clean 0.18s opacity crossfade
            ZStack(alignment: .bottomTrailing) {
                ZStack(alignment: .top) {
                    activePaneView
                        .id(appState.selectedSettingsPane)
                        .transition(.opacity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .animation(.easeInOut(duration: 0.18), value: appState.selectedSettingsPane)

                // Genuine AppKit macOS 26 circular "?" help button (center at right=32pt, bottom=32pt -> 0.2pt locked)
                NativeSafariHelpButton {
                    isHelpAlertPresented = true
                }
                .frame(width: 24, height: 24)
                .padding(.trailing, 20)
                .padding(.bottom, 20)
                .help("Safarium 设置帮助")
            }
        }
        .frame(width: SafariMetrics.Settings.windowWidth)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.all)
        .alert("Safarium \(appState.selectedSettingsPane.displayName)设置", isPresented: $isHelpAlertPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(helpMessage(for: appState.selectedSettingsPane))
        }
    }

    @ViewBuilder
    private var activePaneView: some View {
        switch appState.selectedSettingsPane {
        case .general:
            GeneralSettingsPane(appState: appState, settingsStore: settingsStore)
        case .tabs:
            TabsSettingsPane(settingsStore: settingsStore)
        case .autoFill:
            AutoFillSettingsPane(settingsStore: settingsStore)
        case .passwords:
            PasswordsSettingsPane()
        case .search:
            SearchSettingsPane(settingsStore: settingsStore)
        case .security:
            SecuritySettingsPane(settingsStore: settingsStore)
        case .privacy:
            PrivacySettingsPane(appState: appState, settingsStore: settingsStore)
        case .websites:
            WebsitesSettingsPane(settingsStore: settingsStore)
        case .profiles:
            ProfilesSettingsPane(appState: appState)
        case .extensions:
            ExtensionsSettingsPane(settingsStore: settingsStore)
        case .advanced:
            AdvancedSettingsPane(appState: appState, settingsStore: settingsStore)
        }
    }

    private var settingsToolbarStrip: some View {
        SafariGlassContainer(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(SettingsPaneKind.allCases) { pane in
                    SettingsToolbarTabButton(
                        pane: pane,
                        isSelected: appState.selectedSettingsPane == pane,
                        namespace: tabSelectionNamespace
                    ) {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                            appState.selectedSettingsPane = pane
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 55)
    }

    private func helpMessage(for pane: SettingsPaneKind) -> String {
        switch pane {
        case .general:
            return "配置启动行为、新建窗口与标签页、主页、历史记录与文件下载位置。"
        case .tabs:
            return "切换标签页布局并配置标签页快捷键与链接打开方式。"
        case .autoFill:
            return "管理网页表单的联系人、用户名与密码、信用卡及自动填充偏好。"
        case .passwords:
            return "在 macOS “密码”应用中安全管理已保存的网站账号与通行密钥。"
        case .search:
            return "选择默认与无痕浏览搜索引擎，并控制智能搜索栏建议与预加载。"
        case .security:
            return "配置欺诈网站警告、仅 HTTPS 安全连接及网页 JavaScript 启用状态。"
        case .privacy:
            return "启用跨站追踪阻止、隐藏 IP 地址及管理网站缓存与 Cookie 数据。"
        case .websites:
            return "按类别配置网站权限与页面显示偏好。"
        case .profiles:
            return "使用不同用户场景将工作与个人浏览的历史记录、标签页组及扩展分开。"
        case .extensions:
            return "管理已解压的 Chrome 扩展（Manifest V3 / V2），随时启用、停用或重新加载。"
        case .advanced:
            return "配置完整网址显示、无障碍选项、隐私保护、默认编码、代理及网页开发者功能。"
        }
    }
}

// MARK: - Native macOS 26 Gliding Liquid Glass Selected Tab Button (56.2pt Exact Uniform Pitch)

private struct SettingsToolbarTabButton: View {
    let pane: SettingsPaneKind
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private static let selectedCardCornerRadius: CGFloat = 14
    private static let selectedTabGlassID = "settingsSelectedTab"

    private var isWindowActive: Bool {
        controlActiveState != .inactive
    }

    private var iconForeground: Color {
        if isSelected {
            return isWindowActive ? Color.accentColor : SafariColors.primaryText.opacity(0.64)
        }
        return SafariColors.primaryText.opacity(isWindowActive ? 0.54 : 0.36)
    }

    private var labelForeground: Color {
        if isSelected {
            return isWindowActive ? Color.accentColor : SafariColors.primaryText.opacity(0.68)
        }
        return SafariColors.primaryText.opacity(isWindowActive ? 0.56 : 0.32)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.selectedCardCornerRadius, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isSelected {
                    selectedTabCard
                        .matchedGeometryEffect(id: Self.selectedTabGlassID, in: namespace)
                } else if isHovered {
                    cardShape
                        .fill(SafariColors.capsuleHoverBackground)
                        .frame(width: 55, height: 53)
                }

                VStack(spacing: 2.5) {
                    Image(systemName: pane.systemImage)
                        .font(.system(size: 21, weight: .light))
                        .foregroundStyle(iconForeground)
                        .frame(height: 25)

                    Text(pane.displayName)
                        .font(SafariTypography.settingsTabLabel)
                        .foregroundStyle(labelForeground)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(width: 55, height: 53)
            }
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .frame(width: 56.2, height: 54)
    }

    @ViewBuilder
    private var selectedTabCard: some View {
        if #available(macOS 26.0, *) {
            if isWindowActive {
                // Active macOS 26 Tahoe elevated pure-white floating Liquid Glass card matching active/11..12
                cardShape
                    .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.white)
                    .glassEffect(
                        .regular.tint(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.75)),
                        in: cardShape
                    )
                    .glassEffectID(Self.selectedTabGlassID, in: namespace)
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.085),
                        radius: 9,
                        x: 0,
                        y: 3
                    )
                    .frame(width: 55, height: 53)
            } else {
                // Inactive macOS 26 subtle soft-gray selected card matching inactive/11..16
                cardShape
                    .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.045))
                    .glassEffect(.identity, in: cardShape)
                    .glassEffectID(Self.selectedTabGlassID, in: namespace)
                    .frame(width: 55, height: 53)
            }
        } else {
            cardShape
                .fill(isWindowActive ? SafariColors.settingsSelectedTabBackground : SafariColors.capsuleHoverBackground)
                .shadow(
                    color: Color.black.opacity(isWindowActive ? (colorScheme == .dark ? 0.26 : 0.085) : 0),
                    radius: 8,
                    x: 0,
                    y: 2.5
                )
                .frame(width: 55, height: 53)
        }
    }
}

// MARK: - Native AppKit Fixed-Width NSPopUpButton (Matches 11-settings-general.png Uniform Columns)

enum SafariPopUpEntry<ID: Hashable> {
    case item(id: ID, title: String, icon: NSImage? = nil)
    case separator
}

struct NativeSafariPopUpButton<ID: Hashable>: NSViewRepresentable {
    let entries: [SafariPopUpEntry<ID>]
    let selectedID: ID
    var isEnabled: Bool = true
    let onSelect: (ID) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.controlSize = .regular
        button.font = .systemFont(ofSize: 13)
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectionChanged(_:))
        rebuildMenu(on: button, coordinator: context.coordinator)
        return button
    }

    func updateNSView(_ nsView: NSPopUpButton, context: Context) {
        context.coordinator.onSelect = onSelect
        nsView.isEnabled = isEnabled
        rebuildMenu(on: nsView, coordinator: context.coordinator)
    }

    private func rebuildMenu(on button: NSPopUpButton, coordinator: Coordinator) {
        let menu = NSMenu()
        var idsByIndex: [Int: ID] = [:]
        var selectedIndex = -1

        for entry in entries {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case .item(let id, let title, let icon):
                let idx = menu.items.count
                let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                if let icon {
                    icon.size = NSSize(width: 16, height: 16)
                    menuItem.image = icon
                }
                menu.addItem(menuItem)
                idsByIndex[idx] = id
                if id == selectedID {
                    selectedIndex = idx
                }
            }
        }

        coordinator.idsByIndex = idsByIndex
        button.menu = menu
        if selectedIndex >= 0 {
            button.selectItem(at: selectedIndex)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var onSelect: (ID) -> Void
        var idsByIndex: [Int: ID] = [:]

        init(onSelect: @escaping (ID) -> Void) {
            self.onSelect = onSelect
        }

        @objc func selectionChanged(_ sender: NSPopUpButton) {
            let idx = sender.indexOfSelectedItem
            if let id = idsByIndex[idx] {
                onSelect(id)
            }
        }
    }
}

// MARK: - Native AppKit macOS 26 Circular Help Button

private struct NativeSafariHelpButton: NSViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.clicked))
        button.bezelStyle = .helpButton
        button.setButtonType(.momentaryPushIn)
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.action = action
    }

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func clicked() { action() }
    }
}

// MARK: - Shared Safari Settings Form Row Layout (Per-Pane Exact Native Column Width)

struct SafariSettingsRow<Content: View>: View {
    let label: String
    let labelWidth: CGFloat
    let columnGap: CGFloat
    let alignment: VerticalAlignment
    @ViewBuilder let content: () -> Content

    init(
        _ label: String,
        labelWidth: CGFloat = 356,
        columnGap: CGFloat = 10,
        alignment: VerticalAlignment = .firstTextBaseline,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.label = label
        self.labelWidth = labelWidth
        self.columnGap = columnGap
        self.alignment = alignment
        self.content = content
    }

    var body: some View {
        HStack(alignment: alignment, spacing: columnGap) {
            Text(label.isEmpty ? "" : "\(label)：")
                .font(SafariTypography.settingsLabel)
                .foregroundStyle(SafariColors.primaryText)
                .frame(width: labelWidth, alignment: .trailing)

            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
