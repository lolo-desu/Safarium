import SwiftUI
import UniformTypeIdentifiers

/// Pixel-accurate macOS 26 Tahoe "自定义工具栏…" Customization Sheet (`10-customize-toolbar-sheet.png`).
/// Pure native Liquid Glass sheet (`1198×472pt`, `r=22pt`) with zero invented non-Safari chrome:
/// - Single header: "将喜爱的项目拖入工具栏…"
/// - 2-row palette of authentic Safari toolbar controls (dimmed when already present, click to add/remove, drag to place)
/// - Default-set tray ("…或者将默认的一组拖入工具栏。") with icons & labels, click/drag to restore Safari defaults
/// - Bottom hairline divider + native "完成" pill button.
public struct CustomizeToolbarSheet: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var config: ToolbarConfig {
        appState.settingsStore.settings.toolbarConfig
    }

    private let primaryPaletteRow: [ToolbarItemKind] = [
        .backForward,
        .sidebar,
        .tabGroups,
        .share,
        .newTab,
        .tabOverview,
        .downloads,
        .extensions
    ]

    private let secondaryPaletteRow: [ToolbarItemKind] = [
        .addressBar,
        .bookmarks,
        .readingList,
        .privateMode,
        .devTools,
        .flexibleSpace
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Native Safari sheet title (y = 20pt matching active/10-customize-toolbar-sheet.png)
            Text("将喜爱的项目拖入工具栏…")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.top, 20)
                .padding(.horizontal, 26)

            // Palette Rows (matching active/10-customize-toolbar-sheet.png 8-col layout)
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(primaryPaletteRow) { kind in
                        paletteTile(kind: kind)
                            .frame(maxWidth: .infinity)
                    }
                }

                HStack(alignment: .top, spacing: 18) {
                    ForEach(secondaryPaletteRow) { kind in
                        paletteTile(kind: kind)
                            .frame(minWidth: kind == .addressBar ? 240 : 72)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
            }
            .padding(.top, 26)
            .padding(.horizontal, 26)

            Spacer(minLength: 16)

            // Default-Set Preview Tray (y = 286pt title, y = 316..394pt tray matching active/10-customize-toolbar-sheet.png)
            VStack(alignment: .leading, spacing: 14) {
                Text("…或者将默认的一组拖入工具栏。")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                defaultSetTray
            }
            .padding(.horizontal, 26)

            // Native Footer (divider at y = 410pt, 72x24pt Done button at y = 428..452pt, 27pt from right edge)
            Divider()
                .opacity(0.45)
                .padding(.top, 16)
                .padding(.horizontal, 26)

            HStack {
                Spacer()
                doneButton
            }
            .padding(.top, 17)
            .padding(.bottom, 18)
            .padding(.horizontal, 27)
        }
        .frame(maxWidth: 986)
        .frame(height: SafariMetrics.Overlays.customizeSheetHeight)
        .safariGlassCard(
            cornerRadius: SafariMetrics.Overlays.customizeSheetCornerRadius,
            style: .popover,
            tint: colorScheme == .light ? Color.white.opacity(0.65) : nil
        )
        .onExitCommand {
            withAnimation(SafariAnimation.popover) {
                windowState.isCustomizeToolbarPresented = false
            }
        }
    }

    // MARK: - Default-Set Tray

    private var defaultSetTray: some View {
        Button {
            withAnimation(SafariAnimation.tabSwitch) {
                appState.settingsStore.resetToolbarToDefault()
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                defaultTrayItem(kind: .sidebar)
                Divider()
                    .frame(height: 22)
                    .padding(.top, 5)
                    .opacity(0.45)
                defaultTrayItem(kind: .tabGroups)
                defaultTrayItem(kind: .backForward)
                defaultTrayItem(kind: .flexibleSpace)

                Spacer(minLength: 4)

                defaultTrayItem(kind: .addressBar)

                Spacer(minLength: 4)

                defaultTrayItem(kind: .flexibleSpace)
                defaultTrayItem(kind: .downloads)
                defaultTrayItem(kind: .share)
                defaultTrayItem(kind: .newTab)
                defaultTrayItem(kind: .tabOverview)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .frame(height: 78)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("点击将 Safari 默认工具栏组合应用到工具栏")
        .onDrag {
            NSItemProvider(object: "toolbar-default" as NSString)
        }
    }

    private func defaultTrayItem(kind: ToolbarItemKind) -> some View {
        VStack(spacing: 7) {
            toolbarItemGlyph(kind: kind, elevated: true)
            Text(kind.displayName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    // MARK: - Palette Tile

    private func paletteTile(kind: ToolbarItemKind) -> some View {
        let isPresent = config.contains(kind)
        let isDimmed = isPresent && !kind.allowsMultipleInstances

        return CustomizePaletteTileButton(
            kind: kind,
            isDimmed: isDimmed,
            isDisabled: kind.isRequired,
            helpText: kind.isRequired
                ? "智能搜索栏为工具栏必需项目"
                : (isDimmed ? "点击从工具栏移除" : "点击添加到工具栏")
        ) {
            withAnimation(SafariAnimation.tabSwitch) {
                if kind.allowsMultipleInstances {
                    appState.settingsStore.addToolbarItem(kind)
                } else if isPresent && !kind.isRequired {
                    appState.settingsStore.removeToolbarItem(kind: kind)
                } else if !isPresent {
                    appState.settingsStore.addToolbarItem(kind)
                }
            }
        } icon: {
            toolbarItemGlyph(kind: kind, elevated: false)
        }
        .onDrag {
            NSItemProvider(object: "toolbar-kind:\(kind.rawValue)" as NSString)
        }
    }

    // MARK: - Authentic Safari Toolbar Item Previews

    @ViewBuilder
    private func toolbarItemGlyph(kind: ToolbarItemKind, elevated: Bool) -> some View {
        let isActiveWindow = controlActiveState != .inactive
        let inkOpacity: Double = isActiveWindow ? 0.88 : 0.55
        let fill: Color = elevated
            ? Color(nsColor: .controlBackgroundColor)
            : Color.primary.opacity(0.065)

        switch kind {
        case .backForward:
            HStack(spacing: 14) {
                Image(systemName: SafariSymbols.back)
                Image(systemName: SafariSymbols.forward)
            }
            .font(.system(size: 13, weight: .regular))
            .foregroundStyle(.primary.opacity(inkOpacity))
            .frame(width: 68, height: 32)
            .background(Capsule().fill(fill))

        case .tabGroups:
            HStack(spacing: 4) {
                Text("标签页组")
                    .font(.system(size: 11.5))
                Image(systemName: SafariSymbols.tabGroupChevron)
                    .font(.system(size: 9, weight: .medium))
            }
            .foregroundStyle(.primary.opacity(inkOpacity))
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(fill))

        case .addressBar:
            HStack(spacing: 6) {
                Image(systemName: SafariSymbols.search)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text("搜索或输入网站名称")
                    .font(.system(size: 12))
                    .foregroundStyle(elevated ? Color.primary.opacity(inkOpacity) : Color.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(minWidth: elevated ? 176 : 210, idealWidth: elevated ? 248 : 240, maxWidth: elevated ? 286 : 260)
            .frame(height: 32)
            .background(Capsule().fill(fill))

        case .flexibleSpace:
            Image(systemName: kind.systemImage)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 28)
                .overlay {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.55), lineWidth: 0.75)
                }
                .frame(height: 32)

        default:
            Image(systemName: kind.systemImage)
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(.primary.opacity(inkOpacity))
                .frame(width: 34, height: 32)
                .background(Circle().fill(fill))
        }
    }

    // MARK: - Native Done Button (active #007AFF blue / inactive light gray matching active/10-customize-toolbar-sheet.png)

    private var doneButton: some View {
        Button {
            withAnimation(SafariAnimation.popover) {
                windowState.isCustomizeToolbarPresented = false
            }
        } label: {
            Text("完成")
                .frame(minWidth: 50)
        }
        .keyboardShortcut(.defaultAction)
        .buttonStyle(.borderedProminent)
        .tint(SafariColors.controlAccent)
        .controlSize(.regular)
    }
}

private struct CustomizePaletteTileButton<Icon: View>: View {
    let kind: ToolbarItemKind
    let isDimmed: Bool
    let isDisabled: Bool
    let helpText: String
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    @State private var isHovering: Bool = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                icon()
                    .scaleEffect(isHovering && !isDisabled ? 1.04 : 1.0)
                    .animation(SafariAnimation.hover, value: isHovering)

                Text(kind.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .opacity(isDimmed ? 0.38 : 1.0)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(helpText)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
