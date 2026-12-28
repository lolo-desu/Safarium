import SwiftUI

// MARK: - AppearanceSettingsPane (外观与模块化定制)

public struct AppearanceSettingsPane: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    public init(appState: AppState, settingsStore: SettingsStore) {
        self.appState = appState
        self.settingsStore = settingsStore
    }

    private var translucencyPercent: Int {
        Int(round(settingsStore.settings.glassTranslucencyIntensity * 100))
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                SafariSettingsRow("外观模式") {
                    Picker("", selection: $settingsStore.settings.colorScheme) {
                        Text("跟随系统").tag(BrowserColorScheme.system)
                        Text("浅色").tag(BrowserColorScheme.light)
                        Text("深色").tag(BrowserColorScheme.dark)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }

                SafariSettingsRow("液态玻璃通透度", alignment: .top) {
                    HStack(spacing: 12) {
                        Slider(
                            value: $settingsStore.settings.glassTranslucencyIntensity,
                            in: 0.35...1.0,
                            step: 0.01
                        )
                        .frame(width: 220)

                        Text("\(translucencyPercent)%")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SafariColors.secondaryText)
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }

                    // Live Liquid Glass mini preview pill
                    ZStack {
                        LinearGradient(
                            colors: [
                                Color(red: 0.18, green: 0.56, blue: 0.96),
                                Color(red: 0.52, green: 0.34, blue: 0.92),
                                Color(red: 0.20, green: 0.78, blue: 0.68)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )

                        HStack(spacing: 8) {
                            Image(systemName: SafariSymbols.secureLock)
                                .font(.system(size: 10))
                            Text("safarium.apple.com")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(SafariColors.primaryText)
                        .padding(.horizontal, 16)
                        .frame(height: 28)
                        .safariGlass(
                            .activeCapsule,
                            in: Capsule(),
                            intensity: settingsStore.settings.glassTranslucencyIntensity
                        )
                    }
                    .frame(width: 270, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Divider()
                    .padding(.vertical, 2)

                SafariSettingsRow("地址栏与滚动条", alignment: .top) {
                    Toggle("在智能搜索栏中显示完整网站地址", isOn: $settingsStore.settings.showFullWebsiteAddress)
                        .toggleStyle(.checkbox)

                    Toggle("网页启用 macOS 26 悬浮胶囊滚动条", isOn: $settingsStore.settings.useMacOSOverlayScrollbars)
                        .toggleStyle(.checkbox)

                    Text("通过 CSS 注入将 Chromium 默认滚动条替换为原生 macOS 26 细胶囊悬浮样式。")
                        .font(SafariTypography.settingsFootnote)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 20)
                }

                Divider()
                    .padding(.vertical, 2)

                SafariSettingsRow("模块化定制", alignment: .top) {
                    HStack(spacing: 10) {
                        Button("自定义工具栏…") {
                            appState.openCustomizeToolbar()
                        }

                        Button("恢复默认工具栏") {
                            settingsStore.resetToolbarToDefault()
                        }
                    }

                    Button("打开起始页以定制背景与版块") {
                        appState.navigateActiveTab(to: SafariumURL.startPage)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(SafariMetrics.Settings.contentPadding)
        }
    }
}
