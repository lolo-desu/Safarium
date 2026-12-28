import SwiftUI
import UniformTypeIdentifiers

/// Pixel-accurate macOS 26 Tahoe "自定义工具栏…" Modular Toolbar Customization Sheet.
/// Allows live adding, removing, reordering, drag-reordering, and restoring Safari's default module set.
public struct CustomizeToolbarSheet: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedEntryId: UUID?

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var config: ToolbarConfig {
        appState.settingsStore.settings.toolbarConfig
    }

    private let paletteColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 112, maximum: 136), spacing: 10)
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("将喜爱的项目拖入工具栏…")
                        .font(.system(size: 14, weight: .semibold))
                    Text("点击下方模块添加或切换，在排列条中拖动排序或点击移除（实时生效）")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Live Tab Bar Layout Switcher (never wraps vertically)
                HStack(spacing: 8) {
                    Text("标签栏布局")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)

                    Picker("", selection: Binding(
                        get: { appState.settingsStore.settings.tabBarLayout },
                        set: { appState.settingsStore.settings.tabBarLayout = $0 }
                    )) {
                        Text("单独").tag(TabBarLayoutStyle.separate)
                        Text("紧凑").tag(TabBarLayoutStyle.compact)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 124)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            // Live Current Toolbar Arrangement Strip (reorder / remove)
            VStack(alignment: .leading, spacing: 6) {
                Text("当前工具栏排列（拖动调整顺序）")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(config.items.enumerated()), id: \.element.id) { idx, entry in
                            activeToolbarChip(entry: entry, index: idx)
                                .onDrag {
                                    draggedEntryId = entry.id
                                    return NSItemProvider(object: entry.id.uuidString as NSString)
                                }
                                .onDrop(of: [UTType.text], delegate: ToolbarItemReorderDelegate(
                                    targetId: entry.id,
                                    draggedId: $draggedEntryId,
                                    settingsStore: appState.settingsStore
                                ))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .frame(maxWidth: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(SafariColors.capsuleTrackBackground.opacity(0.75))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.75)
                        }
                }
            }

            // Available Modules Palette (both rows fully visible without clipping)
            VStack(alignment: .leading, spacing: 6) {
                Text("可用工具栏模块（点击添加或切换）")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: paletteColumns, spacing: 8) {
                    ForEach(ToolbarItemKind.allCases) { kind in
                        paletteTile(kind: kind)
                    }
                }
                .padding(.vertical, 2)
            }

            // Safari Default Set Preview Tray
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("…或者将默认的一组应用到工具栏。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复 Safari 默认组合") {
                        withAnimation(SafariAnimation.tabSwitch) {
                            appState.settingsStore.resetToolbarToDefault()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 10) {
                    ForEach(ToolbarConfig.defaultKinds.indices, id: \.self) { i in
                        let kind = ToolbarConfig.defaultKinds[i]
                        if kind == .flexibleSpace {
                            Spacer(minLength: 8)
                        } else if kind == .backForward {
                            HStack(spacing: 6) {
                                Image(systemName: SafariSymbols.back)
                                Divider().frame(height: 11)
                                Image(systemName: SafariSymbols.forward)
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Capsule().fill(SafariColors.activeCapsuleBackground))
                        } else if kind == .addressBar {
                            HStack(spacing: 6) {
                                Image(systemName: SafariSymbols.search)
                                    .font(.system(size: 11))
                                Text("搜索或输入网站名称")
                                    .font(.system(size: 11))
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .frame(height: 28)
                            .background(Capsule().fill(SafariColors.activeCapsuleBackground))
                        } else {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(SafariColors.activeCapsuleBackground))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(SafariColors.capsuleTrackBackground.opacity(0.65))
                }
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onTapGesture {
                    withAnimation(SafariAnimation.tabSwitch) {
                        appState.settingsStore.resetToolbarToDefault()
                    }
                }
            }

            // Footer
            HStack {
                Spacer()
                Button("完成") {
                    withAnimation(SafariAnimation.popover) {
                        windowState.isCustomizeToolbarPresented = false
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(maxWidth: 1198)
        .frame(height: SafariMetrics.Overlays.customizeSheetHeight)
        .safariGlassCard(cornerRadius: SafariMetrics.Overlays.customizeSheetCornerRadius, style: .popover)
        .shadow(color: .black.opacity(0.24), radius: 28, x: 0, y: 14)
        .onExitCommand {
            withAnimation(SafariAnimation.popover) {
                windowState.isCustomizeToolbarPresented = false
            }
        }
    }

    private func activeToolbarChip(entry: ToolbarItemEntry, index: Int) -> some View {
        HStack(spacing: 6) {
            if index > 0 {
                Button {
                    withAnimation(SafariAnimation.tabSwitch) {
                        appState.settingsStore.moveToolbarItem(from: index, to: index - 1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("左移")
            }

            Image(systemName: entry.kind.systemImage)
                .font(.system(size: 12))
                .foregroundStyle(entry.kind == .addressBar ? Color.accentColor : .primary)

            Text(entry.kind.displayName)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)

            if index < config.items.count - 1 {
                Button {
                    withAnimation(SafariAnimation.tabSwitch) {
                        appState.settingsStore.moveToolbarItem(from: index, to: index + 1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("右移")
            }

            if !entry.kind.isRequired {
                Button {
                    withAnimation(SafariAnimation.tabSwitch) {
                        appState.settingsStore.removeToolbarItem(id: entry.id)
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.red.opacity(0.85))
                }
                .buttonStyle(.plain)
                .help("从工具栏移除")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            Capsule()
                .fill(SafariColors.activeCapsuleBackground)
                .overlay(Capsule().strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.6))
        }
    }

    private func paletteTile(kind: ToolbarItemKind) -> some View {
        let isPresent = config.contains(kind)
        return Button {
            withAnimation(SafariAnimation.tabSwitch) {
                if kind.allowsMultipleInstances {
                    appState.settingsStore.addToolbarItem(kind)
                } else if isPresent && !kind.isRequired {
                    appState.settingsStore.removeToolbarItem(kind: kind)
                } else if !isPresent {
                    appState.settingsStore.addToolbarItem(kind)
                }
            }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if kind == .backForward {
                            HStack(spacing: 8) {
                                Image(systemName: SafariSymbols.back)
                                Divider().frame(height: 12)
                                Image(systemName: SafariSymbols.forward)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(Capsule().fill(SafariColors.activeCapsuleBackground))
                        } else if kind == .addressBar {
                            HStack(spacing: 4) {
                                Image(systemName: SafariSymbols.search)
                                    .font(.system(size: 10))
                                Text("地址栏")
                                    .font(.system(size: 10.5))
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(Capsule().fill(SafariColors.activeCapsuleBackground))
                        } else if kind == .flexibleSpace {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 13))
                                .frame(width: 48, height: 34)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                        .foregroundStyle(.secondary)
                                }
                        } else {
                            Image(systemName: kind.systemImage)
                                .font(.system(size: 15))
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(SafariColors.activeCapsuleBackground))
                        }
                    }
                    .overlay {
                        if isPresent && !kind.allowsMultipleInstances {
                            Capsule()
                                .strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 1.5)
                        }
                    }

                    if isPresent && !kind.allowsMultipleInstances {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.accentColor)
                            .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                            .offset(x: 5, y: -4)
                    }
                }

                Text(kind.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(isPresent ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(kind.isRequired ? 0.72 : 1.0)
        .disabled(kind.isRequired)
    }
}

private struct ToolbarItemReorderDelegate: DropDelegate {
    let targetId: UUID
    @Binding var draggedId: UUID?
    let settingsStore: SettingsStore

    func dropEntered(info: DropInfo) {
        guard let draggedId, draggedId != targetId else { return }
        let items = settingsStore.settings.toolbarConfig.items
        guard let from = items.firstIndex(where: { $0.id == draggedId }),
              let to = items.firstIndex(where: { $0.id == targetId })
        else { return }
        withAnimation(SafariAnimation.tabSwitch) {
            settingsStore.moveToolbarItem(from: from, to: to)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedId = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
