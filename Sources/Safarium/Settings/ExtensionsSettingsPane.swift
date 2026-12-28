import AppKit
import SwiftUI

// MARK: - ExtensionsSettingsPane (扩展 — Safari Split-Pane Layout for Unpacked Chrome Extensions)

public struct ExtensionsSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    @State private var selectedExtensionId: String? = nil
    @State private var feedbackMessage: String? = nil

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    private var selectedExtension: BrowserExtensionInfo? {
        guard let selectedExtensionId else { return settingsStore.settings.extensions.first }
        return settingsStore.settings.extensions.first(where: { $0.id == selectedExtensionId })
            ?? settingsStore.settings.extensions.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            // Left column: installed unpacked Chrome extensions list (matches native Safari 26)
            VStack(spacing: 0) {
                Button {
                    addUnpackedExtensionFolder()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 15))
                        Text("添加已解压 Chrome 扩展…")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(10)

                Divider()

                if settingsStore.settings.extensions.isEmpty {
                    VStack(spacing: 6) {
                        Text("尚未添加扩展")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SafariColors.secondaryText)
                        Text("选择含 manifest.json 的已解压文件夹")
                            .font(.system(size: 10.5))
                            .foregroundStyle(SafariColors.tertiaryText)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(14)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已安装 (\(settingsStore.settings.extensions.count))")
                                .font(SafariTypography.sidebarSectionHeader)
                                .foregroundStyle(SafariColors.secondaryText)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 4)

                            ForEach(settingsStore.settings.extensions) { ext in
                                extensionListRow(ext)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 10)
                    }
                }

                Divider()

                HStack {
                    Button {
                        settingsStore.reloadExtensions()
                        feedbackMessage = "已通知 Chromium 引擎重新加载所有已启用的扩展。"
                    } label: {
                        Label("重新加载", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.borderless)
                    .disabled(settingsStore.settings.extensions.isEmpty)

                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(width: 230)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            // Right detail view
            VStack(alignment: .leading, spacing: 0) {
                if let ext = selectedExtension {
                    extensionDetailView(ext)
                } else {
                    emptyExtensionsHeroView
                }

                if let feedbackMessage {
                    Divider()
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Text(feedbackMessage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(SafariColors.secondaryText)
                        Spacer()
                        Button("好") {
                            self.feedbackMessage = nil
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    @ViewBuilder
    private func extensionListRow(_ ext: BrowserExtensionInfo) -> some View {
        let isSelected = selectedExtension?.id == ext.id
        let toggleBinding = Binding<Bool>(
            get: { ext.isEnabled },
            set: { _ in settingsStore.toggleExtension(id: ext.id) }
        )

        HStack(spacing: 8) {
            Toggle("", isOn: toggleBinding)
                .toggleStyle(.checkbox)
                .labelsHidden()

            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(StartPageColorHelper.deterministicColor(for: ext.name))
                Image(systemName: SafariSymbols.extensions)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(ext.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(SafariColors.primaryText)
                    .lineLimit(1)
                Text("v\(ext.version)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(SafariColors.secondaryText)
            }

            Spacer(minLength: 2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? SafariColors.sidebarSelectedRow : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedExtensionId = ext.id
        }
    }

    private func extensionDetailView(_ ext: BrowserExtensionInfo) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(StartPageColorHelper.deterministicColor(for: ext.name))
                    Image(systemName: SafariSymbols.extensions)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(ext.name)
                            .font(.system(size: 16, weight: .semibold))
                        Text("v\(ext.version)")
                            .font(.system(size: 12))
                            .foregroundStyle(SafariColors.secondaryText)
                    }

                    HStack(spacing: 6) {
                        Circle()
                            .fill(ext.isEnabled ? SafariColors.privacyShieldGreen : Color.secondary)
                            .frame(width: 7, height: 7)
                        Text(ext.isEnabled ? (ext.isLoaded ? "已启用并加载" : "已启用（重启或重载生效）") : "已停用")
                            .font(.system(size: 12))
                            .foregroundStyle(SafariColors.secondaryText)
                    }
                }

                Spacer()
            }

            if !ext.description.isEmpty {
                Text(ext.description)
                    .font(SafariTypography.settingsLabel)
                    .foregroundStyle(SafariColors.primaryText)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("扩展目录")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SafariColors.secondaryText)
                Text(ext.directoryPath)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(SafariColors.secondaryText)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SafariColors.capsuleTrackBackground, in: RoundedRectangle(cornerRadius: 7))
            }

            HStack(spacing: 10) {
                Button("在访达中显示") {
                    let url = URL(fileURLWithPath: ext.directoryPath)
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }

                Button("重新加载扩展") {
                    settingsStore.reloadExtensions()
                    feedbackMessage = "已触发重新加载“\(ext.name)”。"
                }

                Spacer()

                Button("移除扩展", role: .destructive) {
                    settingsStore.removeExtension(id: ext.id)
                    if selectedExtensionId == ext.id {
                        selectedExtensionId = settingsStore.settings.extensions.first?.id
                    }
                }
            }

            Spacer()
        }
        .padding(22)
    }

    private var emptyExtensionsHeroView: some View {
        VStack(spacing: 14) {
            HStack(spacing: -8) {
                extensionBadgeTile(symbol: "shield.lefthalf.filled", color: .red)
                extensionBadgeTile(symbol: "character.book.closed.fill", color: .pink)
                extensionBadgeTile(symbol: "puzzlepiece.extension.fill", color: .accentColor)
                    .scaleEffect(1.12)
                    .zIndex(1)
                extensionBadgeTile(symbol: "moon.fill", color: .purple)
                extensionBadgeTile(symbol: "sparkles", color: .orange)
            }
            .padding(.bottom, 4)

            Text("通过已解压的 Chrome 扩展增强 Safarium")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(SafariColors.primaryText)

            Text("支持加载标准 Manifest V3 / V2 已解压扩展目录，包括沉浸式翻译、广告拦截与开发者工具扩展。")
                .font(.system(size: 12))
                .foregroundStyle(SafariColors.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)

            Button("添加已解压 Chrome 扩展…") {
                addUnpackedExtensionFolder()
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func extensionBadgeTile(symbol: String, color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.gradient)
                .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 44, height: 44)
    }

    private func addUnpackedExtensionFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择已解压的 Chrome 扩展文件夹"
        panel.prompt = "添加扩展"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            let manifestPath = url.appendingPathComponent("manifest.json").path
            if !FileManager.default.fileExists(atPath: manifestPath) {
                feedbackMessage = "提示：该目录中未检测到 manifest.json，但已登记路径供 Chromium 尝试加载。"
            } else {
                feedbackMessage = "已添加扩展目录：\(url.lastPathComponent)"
            }
            if let added = settingsStore.addUnpackedExtension(at: url) {
                selectedExtensionId = added.id
            }
        }
    }
}
