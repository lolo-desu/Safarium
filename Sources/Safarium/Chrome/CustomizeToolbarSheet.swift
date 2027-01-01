import SwiftUI
import UniformTypeIdentifiers

public struct CustomizeToolbarSheet: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isRemovalDropTargeted = false

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    private let paletteRows: [[ToolbarItemKind]] = [
        [.sidebar, .tabGroups, .backForward, .extensions, .share, .newTab, .tabOverview],
        [.downloads, .bookmarks, .readingList, .history, .privacyReport, .autoFill, .zoom],
        [.printPage, .privateMode, .devTools, .space, .flexibleSpace, .addressBar]
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("将喜爱的项目拖移到工具栏…").font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                Spacer()
                if isRemovalDropTargeted {
                    Label("松开以从工具栏移除", systemImage: "trash").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.red)
                        .padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(Color.red.opacity(0.12))).transition(.opacity)
                } else {
                    Text("可拖移至顶部工具栏排序，拖回此处移除，或点击快速添加").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }.padding(.top, 18).padding(.horizontal, 24)

            VStack(alignment: .leading, spacing: 18) {
                ForEach(Array(paletteRows.enumerated()), id: \.offset) { rowIdx, row in
                    HStack(alignment: .top, spacing: rowIdx == 2 ? 16 : 0) {
                        ForEach(row) { kind in
                            paletteTile(kind: kind).frame(minWidth: kind == .addressBar ? 220 : 72, maxWidth: rowIdx == 2 ? (kind == .addressBar ? 260 : 96) : .infinity)
                        }
                        if rowIdx == 2 { Spacer(minLength: 0) }
                    }
                }
            }.padding(.top, 20).padding(.horizontal, 24)

            Spacer(minLength: 14)

            VStack(alignment: .leading, spacing: 10) {
                Text("…或者将默认集合拖移到工具栏。").font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                defaultSetTray
            }.padding(.horizontal, 24)

            Divider().opacity(0.45).padding(.top, 14).padding(.horizontal, 24)

            HStack {
                Spacer()
                Button { withAnimation(SafariAnimation.popover) { windowState.isCustomizeToolbarPresented = false } } label: {
                    Text("完成").frame(minWidth: 50)
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(SafariColors.controlAccent).controlSize(.regular)
            }.padding(.top, 13).padding(.bottom, 15).padding(.horizontal, 24)
        }
        .frame(maxWidth: 986).frame(height: 492)
        .safariGlassCard(cornerRadius: SafariMetrics.Overlays.customizeSheetCornerRadius, style: .popover, tint: colorScheme == .light ? Color.white.opacity(0.72) : nil)
        .overlay { if isRemovalDropTargeted { RoundedRectangle(cornerRadius: SafariMetrics.Overlays.customizeSheetCornerRadius, style: .continuous).strokeBorder(Color.red.opacity(0.55), lineWidth: 2).allowsHitTesting(false) } }
        .onDrop(of: [.plainText], delegate: CustomizeDrawerRemoveDropDelegate(isTargeted: $isRemovalDropTargeted) { id in
            withAnimation(SafariAnimation.tabSwitch) { appState.settingsStore.removeToolbarItem(id: id) }
        })
        .onExitCommand { withAnimation(SafariAnimation.popover) { windowState.isCustomizeToolbarPresented = false } }
    }

    private var defaultSetTray: some View {
        Button { withAnimation(SafariAnimation.tabSwitch) { appState.settingsStore.resetToolbarToDefault() } } label: {
            HStack(alignment: .top, spacing: 10) {
                defaultTrayItem(.sidebar); Divider().frame(height: 22).padding(.top, 5).opacity(0.45)
                defaultTrayItem(.tabGroups); defaultTrayItem(.backForward); defaultTrayItem(.flexibleSpace)
                Spacer(minLength: 4); defaultTrayItem(.addressBar); Spacer(minLength: 4)
                defaultTrayItem(.flexibleSpace); defaultTrayItem(.downloads); defaultTrayItem(.share); defaultTrayItem(.newTab); defaultTrayItem(.tabOverview)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity).frame(height: 74)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.045)))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain).help("拖移到工具栏或点击以恢复 Safari 默认工具栏")
        .onDrag { NSItemProvider(object: "safarium-toolbar:default" as NSString) }
    }

    private func defaultTrayItem(_ kind: ToolbarItemKind) -> some View {
        VStack(spacing: 6) {
            toolbarItemGlyph(kind: kind, elevated: true)
            Text(kind.displayName).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }

    private func paletteTile(kind: ToolbarItemKind) -> some View {
        let isPresent = appState.settingsStore.settings.toolbarConfig.contains(kind), isDimmed = isPresent && !kind.allowsMultipleInstances
        return CustomizePaletteTileButton(
            kind: kind, isDimmed: isDimmed, isDisabled: kind.isRequired,
            helpText: kind.isRequired ? "智能搜索栏为工具栏必需项目" : (isDimmed ? "拖移到工具栏以重新定位，或点击移除" : "拖移到顶部工具栏，或点击添加")
        ) {
            withAnimation(SafariAnimation.tabSwitch) {
                if kind.allowsMultipleInstances || !isPresent { appState.settingsStore.addToolbarItem(kind) }
                else if !kind.isRequired { appState.settingsStore.removeToolbarItem(kind: kind) }
            }
        } icon: { toolbarItemGlyph(kind: kind, elevated: false) }
        .onDrag { NSItemProvider(object: "safarium-toolbar:add:\(kind.rawValue)" as NSString) }
    }

    @ViewBuilder
    private func toolbarItemGlyph(kind: ToolbarItemKind, elevated: Bool) -> some View {
        let ink = Color.primary.opacity(controlActiveState != .inactive ? 0.88 : 0.55)
        let fill: Color = elevated ? Color(nsColor: .controlBackgroundColor) : Color.primary.opacity(0.065)
        switch kind {
        case .backForward:
            HStack(spacing: 14) { Image(systemName: SafariSymbols.back); Image(systemName: SafariSymbols.forward) }
                .font(.system(size: 13)).foregroundStyle(ink).frame(width: 68, height: 32).background(Capsule().fill(fill))
        case .zoom:
            HStack(spacing: 10) { Image(systemName: "minus.magnifyingglass"); Image(systemName: "plus.magnifyingglass") }
                .font(.system(size: 12.5)).foregroundStyle(ink).frame(width: 64, height: 32).background(Capsule().fill(fill))
        case .tabGroups:
            HStack(spacing: 4) { Text("标签页组").font(.system(size: 11.5)); Image(systemName: SafariSymbols.tabGroupChevron).font(.system(size: 9, weight: .medium)) }
                .foregroundStyle(ink).padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(fill))
        case .addressBar:
            HStack(spacing: 6) {
                Image(systemName: SafariSymbols.search).font(.system(size: 11.5)).foregroundStyle(.secondary)
                Text("搜索或输入网站名称").font(.system(size: 12)).foregroundStyle(elevated ? ink : .secondary).lineLimit(1)
            }.padding(.horizontal, 16).frame(minWidth: elevated ? 168 : 200, idealWidth: elevated ? 228 : 230, maxWidth: elevated ? 268 : 250).frame(height: 32).background(Capsule().fill(fill))
        case .flexibleSpace, .space:
            Image(systemName: kind.systemImage).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: kind == .flexibleSpace ? 44 : 28, height: 28)
                .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.secondary.opacity(0.55), style: StrokeStyle(lineWidth: 0.9, dash: [3, 2])) }
                .frame(height: 32)
        default:
            Image(systemName: kind.systemImage).font(.system(size: 14.5)).foregroundStyle(ink).frame(width: 34, height: 32).background(Circle().fill(fill))
        }
    }
}

private struct CustomizePaletteTileButton<Icon: View>: View {
    let kind: ToolbarItemKind, isDimmed: Bool, isDisabled: Bool, helpText: String, action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @State private var isHovering = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                icon().scaleEffect(isHovering && !isDisabled ? 1.05 : 1.0).animation(SafariAnimation.hover, value: isHovering)
                Text(kind.displayName).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.85)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }.opacity(isDimmed ? 0.42 : 1.0).padding(.vertical, 2).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(isDisabled).help(helpText).onHover { if isHovering != $0 { isHovering = $0 } }
    }
}

private struct CustomizeDrawerRemoveDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let onRemoveEntryId: @MainActor (UUID) -> Void
    func dropEntered(info: DropInfo) { if !isTargeted { isTargeted = true } }
    func dropExited(info: DropInfo) { if isTargeted { isTargeted = false } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        let remove = onRemoveEntryId
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let str = object as? String, str.hasPrefix("safarium-toolbar:move:"),
                  let uuid = UUID(uuidString: String(str.dropFirst("safarium-toolbar:move:".count))) else { return }
            Task { @MainActor in remove(uuid) }
        }
        return true
    }
}
