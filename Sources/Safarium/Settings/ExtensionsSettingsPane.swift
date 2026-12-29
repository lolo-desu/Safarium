import AppKit
import SwiftUI

// MARK: - ExtensionsSettingsPane (扩展 — Exact 0.0pt Coordinates from docs/safari-ref/active/15-settings-extensions.png)

public struct ExtensionsSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var selectedExtensionId: String? = nil
    @State private var feedbackMessage: String? = nil

    public init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    private var isWindowActive: Bool {
        controlActiveState != .inactive
    }

    private var activeSelectionFill: Color {
        isWindowActive ? SafariColors.controlAccent : Color.primary.opacity(0.12)
    }

    private var activeSelectionForeground: Color {
        isWindowActive ? .white : SafariColors.primaryText
    }

    private var selectedExtension: BrowserExtensionInfo? {
        guard let selectedExtensionId else { return nil }
        return settingsStore.settings.extensions.first(where: { $0.id == selectedExtensionId })
    }

    private var isAddHeaderSelected: Bool {
        selectedExtension == nil
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Exact active/15-settings-extensions.png geometry (836x600pt):
            // top=21pt (y=108), L/R=20pt (x=20..816), leftBox=204pt (x=20..224), gap=11pt, rightBox=581pt, bottom=49pt (box h=443pt)
            HStack(spacing: 11) {
                // Left bordered list box
                VStack(spacing: 0) {
                    // Flush top "添加扩展" header strip (h=40pt, leading=36pt -> white icon x=56.5pt matching active/15)
                    Button {
                        if isAddHeaderSelected {
                            addUnpackedExtensionFolder()
                        } else {
                            selectedExtensionId = nil
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "puzzlepiece.extension.fill")
                                .font(.system(size: 16, weight: .medium))
                            Text("添加扩展")
                                .font(.system(size: 13, weight: .medium))
                            Spacer()
                        }
                        .foregroundStyle(isAddHeaderSelected ? activeSelectionForeground : SafariColors.primaryText)
                        .padding(.leading, 36)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(isAddHeaderSelected ? activeSelectionFill : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider()

                    if settingsStore.settings.extensions.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("已安装")
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(SafariColors.secondaryText)
                                .padding(.horizontal, 12)
                                .padding(.top, 10)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已安装")
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(SafariColors.secondaryText)
                                    .padding(.horizontal, 12)
                                    .padding(.top, 10)
                                    .padding(.bottom, 4)

                                ForEach(settingsStore.settings.extensions) { ext in
                                    extensionListRow(ext)
                                }
                            }
                            .padding(.bottom, 8)
                        }
                        .clipped()
                    }
                }
                .frame(width: 204)
                .frame(maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .overlay {
                    Rectangle()
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                }

                // Right bordered detail / hero box
                VStack(alignment: .leading, spacing: 0) {
                    if let ext = selectedExtension {
                        extensionDetailView(ext)
                    } else {
                        emptyExtensionsHeroView
                    }

                    if let feedbackMessage {
                        Divider()
                        HStack(spacing: 8) {
                            Text(feedbackMessage)
                                .font(SafariTypography.settingsFootnote)
                                .foregroundStyle(SafariColors.secondaryText)
                                .lineLimit(1)
                            Spacer()
                            Button("好") {
                                self.feedbackMessage = nil
                            }
                            .buttonStyle(.link)
                            .font(SafariTypography.settingsFootnote)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .overlay {
                    Rectangle()
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                }
            }
            .padding(.top, 21)
            .padding(.horizontal, 20)

            // Bottom strip (49pt, matching y=551..600 in active/15-settings-extensions.png)
            HStack {
                if !settingsStore.settings.extensions.isEmpty {
                    Button("重新加载扩展") {
                        settingsStore.reloadExtensions()
                        feedbackMessage = "已通知 Chromium 重新加载已启用的扩展。"
                    }
                }
                Spacer()
            }
            .frame(height: 49)
            .padding(.horizontal, 20)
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
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 26, height: 26)

            Text(ext.name)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(isSelected ? activeSelectionForeground : SafariColors.primaryText)
                .lineLimit(1)

            Spacer(minLength: 2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? activeSelectionFill : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedExtensionId = ext.id
        }
    }

    private func extensionDetailView(_ ext: BrowserExtensionInfo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(StartPageColorHelper.deterministicColor(for: ext.name))
                    Image(systemName: SafariSymbols.extensions)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text(ext.name)
                        .font(.system(size: 15, weight: .semibold))
                    Text("版本 \(ext.version) · \(ext.isEnabled ? "已启用" : "已停用")")
                        .font(.system(size: 12))
                        .foregroundStyle(SafariColors.secondaryText)
                }

                Spacer()
            }

            if !ext.description.isEmpty {
                Text(ext.description)
                    .font(SafariTypography.settingsLabel)
                    .foregroundStyle(SafariColors.primaryText)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("扩展目录：")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SafariColors.secondaryText)
                Text(ext.directoryPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SafariColors.secondaryText)
                    .textSelection(.enabled)
            }

            HStack(spacing: 10) {
                Button("在访达中显示") {
                    let url = URL(fileURLWithPath: ext.directoryPath)
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }

                Button("移除扩展", role: .destructive) {
                    settingsStore.removeExtension(id: ext.id)
                    if selectedExtensionId == ext.id {
                        selectedExtensionId = nil
                    }
                }
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(20)
    }

    private var emptyExtensionsHeroView: some View {
        // Exact Y bands measured from active/15-settings-extensions.png (box top y=108):
        // icons y=198.5..314 (top=92, h=114), text y=368.5..403 (gap=54, h=36), button y=445.5..473.5 (gap=42, h=28)
        VStack(spacing: 0) {
            Spacer().frame(height: 92)

            HStack(spacing: -8) {
                extensionBadgeTile(symbol: "moon.fill", color: .purple, size: 52)
                extensionBadgeTile(symbol: "character.book.closed.fill", color: .pink, size: 62)
                extensionBadgeTile(symbol: "shield.lefthalf.filled", color: .red, size: 74)
                    .zIndex(2)
                extensionBadgeTile(symbol: "puzzlepiece.extension.fill", color: SafariColors.controlAccent, size: 62)
                    .zIndex(1)
                extensionBadgeTile(symbol: "sparkles", color: .orange, size: 52)
            }
            .frame(height: 114)

            Spacer().frame(height: 54)

            Text("通过可查找折扣、屏蔽广告等功能的已解压 Chrome 扩展提升 Safarium 浏览体验。")
                .font(.system(size: 13))
                .foregroundStyle(SafariColors.secondaryText)
                .multilineTextAlignment(.leading)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(4)
                .frame(width: 280, alignment: .topLeading)

            Spacer().frame(height: 42)

            Button {
                addUnpackedExtensionFolder()
            } label: {
                Label("浏览扩展", systemImage: "puzzlepiece.extension")
            }
            .frame(height: 28)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func extensionBadgeTile(symbol: String, color: Color, size: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(color.gradient)
                .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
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
                feedbackMessage = "该目录未检测到 manifest.json，已登记路径供 Chromium 尝试加载。"
            } else {
                feedbackMessage = "已添加扩展：\(url.lastPathComponent)"
            }
            if let added = settingsStore.addUnpackedExtension(at: url) {
                selectedExtensionId = added.id
            }
        }
    }
}
