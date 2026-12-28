import SwiftUI

// MARK: - AdvancedSettingsPane (高级与开发者)

public struct AdvancedSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    private var canInspectActiveTab: Bool {
        guard let tab = appState.primaryWindow?.activeTab else { return false }
        return !tab.isStartPage && tab.engineHandle != nil
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // Developer Tools
                SafariSettingsRow("开发者工具", alignment: .top) {
                    Toggle("在菜单栏中显示“开发”菜单与网页开发者功能", isOn: $settingsStore.settings.showDevelopMenu)
                        .toggleStyle(.checkbox)

                    HStack(spacing: 10) {
                        Button("打开当前标签页检查器 (⌥⌘I)") {
                            appState.openDevTools()
                        }
                        .disabled(!canInspectActiveTab)

                        Text("快捷键：⌥⌘I / F12")
                            .font(SafariTypography.settingsFootnote)
                            .foregroundStyle(SafariColors.secondaryText)
                    }
                    .padding(.top, 2)
                }

                Divider()
                    .padding(.vertical, 2)

                // User-Agent Presets
                SafariSettingsRow("User-Agent", alignment: .top) {
                    Picker("", selection: $settingsStore.settings.userAgentPreset) {
                        ForEach(UserAgentPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)

                    if settingsStore.settings.userAgentPreset == .custom {
                        TextField("输入自定义 User-Agent 字符串", text: $settingsStore.settings.customUserAgent)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 390)
                    } else if let activeUA = settingsStore.settings.effectiveUserAgent {
                        Text(activeUA)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(SafariColors.secondaryText)
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .frame(width: 390, alignment: .leading)
                    }
                }

                Divider()
                    .padding(.vertical, 2)

                // Smooth 200Hz Scrolling & Hardware GPU Status Readout
                SafariSettingsRow("渲染与硬件加速", alignment: .top) {
                    Toggle("启用 200Hz 高刷新率平滑滚动", isOn: $settingsStore.settings.enableSmoothScrolling200Hz)
                        .toggleStyle(.checkbox)

                    Toggle("启用硬件 GPU 合成与视频硬解", isOn: $settingsStore.settings.enableHardwareGPU)
                        .toggleStyle(.checkbox)

                    // Engine Runtime Diagnostics Card
                    engineCapabilitiesReadoutCard
                        .padding(.top, 6)
                }
            }
            .padding(SafariMetrics.Settings.contentPadding)
        }
    }

    private var engineCapabilitiesReadoutCard: some View {
        let caps = appState.engineCapabilities
        let chromiumVer = caps.chromiumVersion.isEmpty ? "156 (CEF)" : caps.chromiumVersion
        let cefVer = caps.cefVersion.isEmpty ? "156.0" : caps.cefVersion

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(caps.engineName, systemImage: "cpu")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SafariColors.primaryText)
                Spacer()
                Text("Chromium \(chromiumVer)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SafariColors.secondaryText)
            }

            Divider()

            HStack(spacing: 16) {
                statusBadge(
                    label: "硬件 GPU",
                    value: caps.isGPUAccelerated ? "已加速" : "软件回退",
                    active: caps.isGPUAccelerated
                )
                statusBadge(
                    label: "200Hz 平滑滚动",
                    value: caps.isSmoothScroll200HzEnabled ? "已开启" : "已关闭",
                    active: caps.isSmoothScroll200HzEnabled
                )
                statusBadge(
                    label: "CEF 内核",
                    value: cefVer,
                    active: true
                )
            }
        }
        .padding(12)
        .frame(width: 390, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(SafariColors.capsuleTrackBackground.opacity(0.75))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.5)
        }
    }

    private func statusBadge(label: String, value: String, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(SafariColors.secondaryText)
            HStack(spacing: 4) {
                Circle()
                    .fill(active ? SafariColors.privacyShieldGreen : Color.orange)
                    .frame(width: 6, height: 6)
                Text(value)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SafariColors.primaryText)
            }
        }
    }
}
