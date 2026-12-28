import AppKit
import SwiftUI

// MARK: - SettingsWindowView (Authentic macOS 26 Tahoe Safari Preferences)

public struct SettingsWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    @State private var isHelpAlertPresented: Bool = false

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top 28pt centered titlebar strip + 55pt toolbar tab strip + 4pt bottom pad = 87pt (exact match to Safari 26)
            Text(appState.selectedSettingsPane.displayName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(SafariColors.primaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 28)

            // Centered native macOS 26 Liquid Glass SF Symbol tab strip
            settingsToolbarStrip
                .padding(.horizontal, 16)
                .padding(.bottom, 4)

            Divider()

            // Active Settings Pane
            ZStack(alignment: .bottomTrailing) {
                Group {
                    switch appState.selectedSettingsPane {
                    case .general:
                        GeneralSettingsPane(appState: appState, settingsStore: settingsStore)
                    case .tabs:
                        TabsSettingsPane(settingsStore: settingsStore)
                    case .search:
                        SearchSettingsPane(settingsStore: settingsStore)
                    case .privacy:
                        PrivacySettingsPane(appState: appState, settingsStore: settingsStore)
                    case .extensions:
                        ExtensionsSettingsPane(settingsStore: settingsStore)
                    case .advanced:
                        AdvancedSettingsPane(appState: appState, settingsStore: settingsStore)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                // Genuine AppKit macOS 26 circular "?" help button in bottom-right
                NativeSafariHelpButton {
                    isHelpAlertPresented = true
                }
                .frame(width: 24, height: 24)
                .padding(.trailing, 16)
                .padding(.bottom, 14)
                .help("Safarium 设置帮助")
            }
        }
        .frame(minWidth: SafariMetrics.Settings.windowWidth, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.all)
        .alert("Safarium \(appState.selectedSettingsPane.displayName)设置", isPresented: $isHelpAlertPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(helpMessage(for: appState.selectedSettingsPane))
        }
    }

    private var settingsToolbarStrip: some View {
        SafariGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(SettingsPaneKind.allCases) { pane in
                    SettingsToolbarTabButton(
                        pane: pane,
                        isSelected: appState.selectedSettingsPane == pane
                    ) {
                        withAnimation(SafariAnimation.hover) {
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
            return "配置新建窗口与标签页行为、默认主页、历史记录保留期限以及文件下载位置。"
        case .tabs:
            return "切换单独或紧凑标签页布局，并配置标签页快捷键与链接打开方式。"
        case .search:
            return "选择默认搜索引擎，并控制智能搜索栏建议与最佳搜索结果预加载。"
        case .privacy:
            return "启用跨站追踪阻止、隐藏 IP、仅 HTTPS 连接以及清理网站缓存与 Cookie。"
        case .extensions:
            return "管理已解压的 Chrome 扩展（Manifest V3 / V2），随时启用、停用或重新加载。"
        case .advanced:
            return "配置智能搜索栏完整网址显示、User-Agent、网页渲染及开发者菜单功能。"
        }
    }
}

// MARK: - Native macOS 26 Liquid Glass Selected Tab Button

private struct SettingsToolbarTabButton: View {
    let pane: SettingsPaneKind
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var iconName: String {
        switch pane {
        case .general: return SafariSymbols.settingsGeneral
        case .tabs: return SafariSymbols.settingsTabs
        case .search: return SafariSymbols.settingsSearch
        case .privacy: return SafariSymbols.settingsPrivacy
        case .extensions: return SafariSymbols.settingsExtensions
        case .advanced: return SafariSymbols.settingsAdvanced
        }
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabButtonCornerRadius, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            tabContent
                .modifier(SelectedTabGlassModifier(isSelected: isSelected, isHovered: isHovered, shape: cardShape))
                .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private var tabContent: some View {
        VStack(spacing: 3) {
            Image(systemName: iconName)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(isSelected ? Color.accentColor : SafariColors.primaryText.opacity(0.55))
                .frame(height: 24)

            Text(pane.displayName)
                .font(SafariTypography.settingsTabLabel)
                .foregroundStyle(isSelected ? Color.accentColor : SafariColors.primaryText.opacity(0.62))
                .lineLimit(1)
        }
        .frame(width: 62, height: 52)
    }
}

private struct SelectedTabGlassModifier: ViewModifier {
    let isSelected: Bool
    let isHovered: Bool
    let shape: RoundedRectangle

    @ViewBuilder
    func body(content: Content) -> some View {
        if isSelected {
            content.safariGlass(.regular, in: shape)
        } else if isHovered {
            content.background(SafariColors.capsuleHoverBackground, in: shape)
        } else {
            content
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

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func clicked() { action() }
    }
}

// MARK: - Shared Safari Settings Form Row Layout

struct SafariSettingsRow<Content: View>: View {
    let label: String
    let alignment: VerticalAlignment
    @ViewBuilder let content: () -> Content

    init(
        _ label: String,
        alignment: VerticalAlignment = .firstTextBaseline,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.label = label
        self.alignment = alignment
        self.content = content
    }

    var body: some View {
        HStack(alignment: alignment, spacing: 10) {
            Text(label.isEmpty ? "" : "\(label)：")
                .font(SafariTypography.settingsLabel)
                .foregroundStyle(SafariColors.primaryText)
                .frame(width: 210, alignment: .trailing)

            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
