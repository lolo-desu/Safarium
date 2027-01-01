import AppKit
import SwiftUI

public struct ExtensionsSettingsPane: View {
    @ObservedObject var settingsStore: SettingsStore; @Environment(\.controlActiveState) private var controlActiveState
    @State private var selectedExtensionId: String? = nil; @State private var feedbackMessage: String? = nil
    private static let heroBadges: [(symbol: String, color: Color, size: CGFloat, z: Double)] = [
        ("moon.fill", .purple, 52, 0), ("character.book.closed.fill", .pink, 62, 0), ("shield.lefthalf.filled", .red, 74, 2), ("puzzlepiece.extension.fill", SafariColors.controlAccent, 62, 1), ("sparkles", .orange, 52, 0)
    ]

    public init(settingsStore: SettingsStore) { self.settingsStore = settingsStore }
    private var selectedExtension: BrowserExtensionInfo? { selectedExtensionId.flatMap { id in settingsStore.settings.extensions.first { $0.id == id } } }

    public var body: some View {
        let exts = settingsStore.settings.extensions, addSelected = selectedExtension == nil, active = controlActiveState != .inactive
        let selFill = active ? SafariColors.controlAccent : Color.primary.opacity(0.12), selFG: Color = active ? .white : SafariColors.primaryText
        VStack(spacing: 0) {
            SettingsSplitPane {
                Button { if addSelected { addUnpackedExtensionFolder() } else { selectedExtensionId = nil } } label: {
                    HStack(spacing: 8) { Image(systemName: "puzzlepiece.extension.fill").font(.system(size: 16, weight: .medium)); Text("添加扩展").font(.system(size: 13, weight: .medium)); Spacer() }
                        .foregroundStyle(addSelected ? selFG : SafariColors.primaryText).padding(.leading, 36).padding(.trailing, 12).frame(maxWidth: .infinity).frame(height: 40).background(addSelected ? selFill : .clear).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
                if exts.isEmpty {
                    VStack(alignment: .leading) { Text("已安装").font(.system(size: 11)).foregroundStyle(SafariColors.secondaryText).padding(.horizontal, 12).padding(.top, 10); Spacer() }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已安装").font(.system(size: 11)).foregroundStyle(SafariColors.secondaryText).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
                            ForEach(exts) { ext in
                                let sel = selectedExtension?.id == ext.id
                                HStack(spacing: 8) {
                                    Toggle("", isOn: Binding(get: { ext.isEnabled }, set: { _ in settingsStore.toggleExtension(id: ext.id) })).toggleStyle(.checkbox).labelsHidden()
                                    extensionBadge(ext.name, size: 26, radius: 6, iconSize: 13, weight: .semibold)
                                    Text(ext.name).font(.system(size: 13)).foregroundStyle(sel ? selFG : SafariColors.primaryText).lineLimit(1); Spacer(minLength: 2)
                                }.padding(.horizontal, 10).padding(.vertical, 6).background(sel ? selFill : .clear).contentShape(Rectangle()).onTapGesture { selectedExtensionId = ext.id }
                            }
                        }.padding(.bottom, 8)
                    }.clipped()
                }
            } detail: {
                if let ext = selectedExtension { extensionDetailView(ext) } else { emptyExtensionsHeroView }
                if let feedbackMessage { Divider(); HStack(spacing: 8) { SettingsFootnote(feedbackMessage).lineLimit(1); Spacer(); Button("好") { self.feedbackMessage = nil }.buttonStyle(.link).font(SafariTypography.settingsFootnote) }.padding(.horizontal, 14).padding(.vertical, 7) }
            }
            HStack { if !exts.isEmpty { Button("重新加载扩展") { settingsStore.reloadExtensions(); feedbackMessage = "已通知 Chromium 重新加载已启用的扩展。" } }; Spacer() }.frame(height: 49).padding(.horizontal, 20)
        }
    }

    private func extensionBadge(_ name: String, size: CGFloat, radius: CGFloat, iconSize: CGFloat, weight: Font.Weight) -> some View {
        ZStack { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(StartPageColorHelper.deterministicColor(for: name)); Image(systemName: SafariSymbols.extensions).font(.system(size: iconSize, weight: weight)).foregroundStyle(.white) }.frame(width: size, height: size)
    }

    private func extensionDetailView(_ ext: BrowserExtensionInfo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                extensionBadge(ext.name, size: 48, radius: 10, iconSize: 22, weight: .medium)
                VStack(alignment: .leading, spacing: 3) { Text(ext.name).font(.system(size: 15, weight: .semibold)); Text("版本 \(ext.version) · \(ext.isEnabled ? "已启用" : "已停用")").font(.system(size: 12)).foregroundStyle(SafariColors.secondaryText) }; Spacer()
            }
            if !ext.description.isEmpty { Text(ext.description).font(SafariTypography.settingsLabel).foregroundStyle(SafariColors.primaryText) }
            VStack(alignment: .leading, spacing: 4) { Text("扩展目录：").font(.system(size: 11, weight: .medium)).foregroundStyle(SafariColors.secondaryText); Text(ext.directoryPath).font(.system(size: 11, design: .monospaced)).foregroundStyle(SafariColors.secondaryText).textSelection(.enabled) }
            HStack(spacing: 10) {
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: ext.directoryPath)]) }
                Button("移除扩展", role: .destructive) { settingsStore.removeExtension(id: ext.id); if selectedExtensionId == ext.id { selectedExtensionId = nil } }
            }.padding(.top, 4); Spacer()
        }.padding(20)
    }

    private var emptyExtensionsHeroView: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 92)
            HStack(spacing: -8) {
                ForEach(Self.heroBadges.indices, id: \.self) { i in let b = Self.heroBadges[i]; ZStack { RoundedRectangle(cornerRadius: b.size * 0.24, style: .continuous).fill(b.color.gradient).shadow(color: .black.opacity(0.14), radius: 5, y: 2); Image(systemName: b.symbol).font(.system(size: b.size * 0.44, weight: .semibold)).foregroundStyle(.white) }.frame(width: b.size, height: b.size).zIndex(b.z) }
            }.frame(height: 114); Spacer().frame(height: 54)
            Text("通过可查找折扣、屏蔽广告等功能的已解压 Chrome 扩展提升 Safarium 浏览体验。")
                .font(.system(size: 13)).foregroundStyle(SafariColors.secondaryText).multilineTextAlignment(.leading).lineLimit(nil).fixedSize(horizontal: false, vertical: true).lineSpacing(4).frame(width: 280, alignment: .topLeading)
            Spacer().frame(height: 42); Button { addUnpackedExtensionFolder() } label: { Label("浏览扩展", systemImage: "puzzlepiece.extension") }.frame(height: 28); Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func addUnpackedExtensionFolder() {
        let p = NSOpenPanel(); p.title = "选择已解压的 Chrome 扩展文件夹"; p.prompt = "添加扩展"; p.canChooseFiles = false; p.canChooseDirectories = true; p.allowsMultipleSelection = false
        if p.runModal() == .OK, let url = p.url {
            feedbackMessage = FileManager.default.fileExists(atPath: url.appendingPathComponent("manifest.json").path) ? "已添加扩展：\(url.lastPathComponent)" : "该目录未检测到 manifest.json，已登记路径供 Chromium 尝试加载。"
            if let added = settingsStore.addUnpackedExtension(at: url) { selectedExtensionId = added.id }
        }
    }
}
