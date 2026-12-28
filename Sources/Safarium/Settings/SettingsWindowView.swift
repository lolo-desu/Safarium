import SwiftUI

// MARK: - SettingsWindowView (Authentic macOS 26 Tahoe Safari Preferences)

public struct SettingsWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top 32pt centered titlebar strip matching macOS 26 Safari Settings
            Text(appState.selectedSettingsPane.displayName)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(SafariColors.primaryText)
                .frame(maxWidth: .infinity)
                .frame(height: SafariMetrics.Settings.titlebarHeight)
                .background(Color(nsColor: .windowBackgroundColor))

            // Centered NSToolbar-style SF Symbol tab strip matching macOS 26 Safari Settings
            settingsToolbarStrip
                .padding(.horizontal, 16)
                .padding(.top, 0)
                .padding(.bottom, 8)
                .background(Color(nsColor: .windowBackgroundColor))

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
                    case .appearance:
                        AppearanceSettingsPane(appState: appState, settingsStore: settingsStore)
                    case .extensions:
                        ExtensionsSettingsPane(settingsStore: settingsStore)
                    case .advanced:
                        AdvancedSettingsPane(appState: appState, settingsStore: settingsStore)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                // Subtle native Safari 26 circular "?" help badge in bottom-right
                Image(systemName: "questionmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SafariColors.secondaryText)
                    .frame(width: 22, height: 22)
                    .background(SafariColors.capsuleTrackBackground, in: Circle())
                    .padding(14)
                    .help("Safarium 设置帮助")
            }
        }
        .frame(minWidth: SafariMetrics.Settings.windowWidth, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea(.all, edges: .top)
    }

    private var settingsToolbarStrip: some View {
        HStack(spacing: 8) {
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
        .frame(maxWidth: .infinity)
        .frame(height: SafariMetrics.Settings.toolbarHeight)
    }
}

// MARK: - Elevated Tahoe Selected Tab Button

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
        case .appearance: return SafariSymbols.settingsAppearance
        case .extensions: return SafariSymbols.settingsExtensions
        case .advanced: return SafariSymbols.settingsAdvanced
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: iconName)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : SafariColors.secondaryText)
                    .frame(height: 24)

                Text(pane.displayName)
                    .font(SafariTypography.settingsTabLabel)
                    .foregroundStyle(isSelected ? Color.accentColor : SafariColors.secondaryText)
                    .lineLimit(1)
            }
            .frame(
                width: SafariMetrics.Settings.tabButtonWidth + 8,
                height: SafariMetrics.Settings.tabButtonHeight
            )
            .background {
                if isSelected {
                    RoundedRectangle(
                        cornerRadius: SafariMetrics.Settings.tabButtonCornerRadius,
                        style: .continuous
                    )
                    .fill(SafariColors.settingsSelectedTabBackground)
                    .shadow(color: .black.opacity(0.09), radius: 5, x: 0, y: 2)
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: SafariMetrics.Settings.tabButtonCornerRadius,
                            style: .continuous
                        )
                        .strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.5)
                    }
                } else if isHovered {
                    RoundedRectangle(
                        cornerRadius: SafariMetrics.Settings.tabButtonCornerRadius,
                        style: .continuous
                    )
                    .fill(SafariColors.capsuleHoverBackground)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.Settings.tabButtonCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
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
        HStack(alignment: alignment, spacing: SafariMetrics.Settings.formRowSpacing) {
            Text(label.isEmpty ? "" : "\(label)：")
                .font(SafariTypography.settingsLabel)
                .foregroundStyle(SafariColors.primaryText)
                .frame(width: SafariMetrics.Settings.formLabelWidth, alignment: .trailing)

            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
