import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Separate Tab Bar (38 pt below toolbar, 32 pt recessed capsule track)

public struct SafariSeparateTabBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID?

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var intensity: Double {
        appState.settingsStore.settings.glassTranslucencyIntensity
    }

    public var body: some View {
        let tabs = windowState.visibleTabs
        HStack(spacing: SafariMetrics.TabBar.tabGap) {
            ForEach(tabs) { tab in
                let isActive = tab.id == windowState.activeTabId
                SafariTabCellView(
                    appState: appState,
                    windowState: windowState,
                    tab: tab,
                    isActive: isActive,
                    isCompactTrack: false,
                    canClose: tabs.count > 1 || !tab.isStartPage
                )
                .onDrag {
                    draggedTabId = tab.id
                    return NSItemProvider(object: tab.id.uuidString as NSString)
                }
                .onDrop(of: [UTType.text], delegate: TabReorderDropDelegate(
                    targetTabId: tab.id,
                    draggedTabId: $draggedTabId,
                    appState: appState,
                    windowState: windowState
                ))
            }
        }
        .padding(2)
        .frame(height: SafariMetrics.TabBar.separateTrackHeight)
        .safariGlass(
            .capsuleTrack,
            in: Capsule(),
            tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil,
            interactive: false,
            intensity: intensity
        )
        .padding(.horizontal, SafariMetrics.TabBar.separateHorizontalInset)
        .padding(.bottom, SafariMetrics.TabBar.separateBottomPadding)
        .frame(height: SafariMetrics.TabBar.separateTotalHeight)
    }
}

// MARK: - Compact Tab Strip (36 pt inline track inside 52 pt toolbar; active tab = Address Bar)

public struct SafariCompactTabStripView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var draggedTabId: UUID?

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var intensity: Double {
        appState.settingsStore.settings.glassTranslucencyIntensity
    }

    public var body: some View {
        let tabs = windowState.visibleTabs
            if tabs.count <= 1 {
            // Native Safari 26 single-tab compact look: centered 309pt URL pill
            SafariAddressBarView(
                appState: appState,
                windowState: windowState,
                isCompactMode: false
            )
            .frame(width: (windowState.activeTab?.isStartPage ?? true) ? 309 : SafariMetrics.Toolbar.addressBarIdealWidth)
        } else {
            HStack(spacing: SafariMetrics.TabBar.tabGap) {
                ForEach(tabs) { tab in
                    let isActive = tab.id == windowState.activeTabId
                    if isActive && !tab.isPinned {
                        SafariAddressBarView(
                            appState: appState,
                            windowState: windowState,
                            isCompactMode: true,
                            onCloseTab: {
                                appState.closeTab(tab.id, in: windowState)
                            }
                        )
                        .frame(minWidth: 220, idealWidth: 320, maxWidth: 480)
                        .contextMenu {
                            tabContextMenu(for: tab)
                        }
                        .onDrag {
                            draggedTabId = tab.id
                            return NSItemProvider(object: tab.id.uuidString as NSString)
                        }
                        .onDrop(of: [UTType.text], delegate: TabReorderDropDelegate(
                            targetTabId: tab.id,
                            draggedTabId: $draggedTabId,
                            appState: appState,
                            windowState: windowState
                        ))
                    } else {
                        SafariTabCellView(
                            appState: appState,
                            windowState: windowState,
                            tab: tab,
                            isActive: isActive,
                            isCompactTrack: true,
                            canClose: true
                        )
                        .onDrag {
                            draggedTabId = tab.id
                            return NSItemProvider(object: tab.id.uuidString as NSString)
                        }
                        .onDrop(of: [UTType.text], delegate: TabReorderDropDelegate(
                            targetTabId: tab.id,
                            draggedTabId: $draggedTabId,
                            appState: appState,
                            windowState: windowState
                        ))
                    }
                }
            }
            .padding(2)
            .frame(height: SafariMetrics.TabBar.compactTrackHeight)
            .safariGlass(
                .capsuleTrack,
                in: Capsule(),
                tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil,
                interactive: false,
                intensity: intensity
            )
        }
    }

    @ViewBuilder
    private func tabContextMenu(for tab: TabItem) -> some View {
        TabContextMenuItems(appState: appState, windowState: windowState, tab: tab)
    }
}

// MARK: - Single Tab Cell

private struct SafariTabCellView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem
    let isActive: Bool
    let isCompactTrack: Bool
    let canClose: Bool

    @State private var isHovering: Bool = false

    private var intensity: Double {
        appState.settingsStore.settings.glassTranslucencyIntensity
    }

    var body: some View {
        Button {
            withAnimation(SafariAnimation.tabSwitch) {
                appState.selectTab(tab.id, in: windowState)
            }
        } label: {
            if tab.isPinned {
                pinnedContent
            } else {
                regularContent
            }
        }
        .buttonStyle(.plain)
        .frame(
            minWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : SafariMetrics.TabBar.tabMinWidth,
            maxWidth: tab.isPinned ? SafariMetrics.TabBar.pinnedTabWidth : .infinity
        )
        .frame(maxHeight: .infinity)
        .background {
            if isActive {
                Capsule()
                    .fill(SafariColors.activeCapsuleBackground)
                    .overlay {
                        Capsule()
                            .strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.06), radius: 2, x: 0, y: 1)
            } else if isHovering {
                Capsule()
                    .fill(SafariColors.capsuleHoverBackground)
            }
        }
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
        }
        .contextMenu {
            TabContextMenuItems(appState: appState, windowState: windowState, tab: tab)
        }
    }

    private var pinnedContent: some View {
        ZStack {
            tabFavicon
            if tab.isAudioPlaying || tab.isMuted {
                Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying)
                    .font(.system(size: 8))
                    .foregroundStyle(Color.accentColor)
                    .offset(x: 9, y: -6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var regularContent: some View {
        ZStack {
            // Centered favicon + title matching native Safari 26
            HStack(spacing: 6) {
                if appState.settingsStore.settings.showWebsiteIconsInTabs {
                    tabFavicon
                }
                Text(tab.displayTitle)
                    .font(isActive ? SafariTypography.tabTitleActive : SafariTypography.tabTitle)
                    .foregroundStyle(isActive ? Color.primary.opacity(0.85) : SafariColors.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 24)

            // Leading close button on hover & trailing audio badge
            HStack {
                if isHovering && canClose {
                    Button {
                        withAnimation(SafariAnimation.tabSwitch) {
                            appState.closeTab(tab.id, in: windowState)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(
                                width: SafariMetrics.TabBar.closeButtonSize,
                                height: SafariMetrics.TabBar.closeButtonSize
                            )
                            .background(Circle().fill(SafariColors.capsuleHoverBackground))
                    }
                    .buttonStyle(.plain)
                    .help("关闭标签页")
                }

                Spacer()

                if tab.isAudioPlaying || tab.isMuted {
                    Button {
                        appState.toggleMuteTab(tab.id, in: windowState)
                    } label: {
                        Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying)
                            .font(.system(size: 10.5))
                            .foregroundStyle(tab.isMuted ? .secondary : Color.accentColor)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help(tab.isMuted ? "取消静音" : "将标签页静音")
                } else if tab.isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.7)
                }
            }
            .padding(.horizontal, 8)
        }
    }

    @ViewBuilder
    private var tabFavicon: some View {
        if tab.isStartPage {
            Image(systemName: "safari")
                .font(.system(size: 12.5))
                .foregroundStyle(isActive ? Color.accentColor : SafariColors.secondaryText)
                .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
        } else if let img = appState.favicon(for: tab.urlString) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
                .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.TabBar.faviconCornerRadius, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: SafariMetrics.TabBar.faviconCornerRadius, style: .continuous)
                    .fill(Color.secondary.opacity(0.18))
                Text(String(tab.displayDomain.prefix(1)).uppercased())
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(width: SafariMetrics.TabBar.faviconSize, height: SafariMetrics.TabBar.faviconSize)
        }
    }
}

// MARK: - Shared Tab Context Menu

private struct TabContextMenuItems: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem

    var body: some View {
        Button(tab.isPinned ? "取消固定标签页" : "固定标签页") {
            appState.togglePinTab(tab.id, in: windowState)
        }

        Button("复制标签页") {
            appState.duplicateTab(tab.id, in: windowState)
        }

        if !tab.isStartPage {
            Button(tab.isMuted ? "取消静音标签页" : "将标签页静音") {
                appState.toggleMuteTab(tab.id, in: windowState)
            }

            Button("重新加载标签页") {
                if let handle = tab.engineHandle {
                    appState.engine.reload(handle, ignoreCache: false)
                }
            }
        }

        Divider()

        Menu("移至标签页组") {
            Button("默认标签页") {
                appState.moveTab(tab.id, toGroup: nil, in: windowState)
            }
            if !appState.tabGroups.isEmpty {
                Divider()
                ForEach(appState.tabGroups) { group in
                    Button(group.name) {
                        appState.moveTab(tab.id, toGroup: group.id, in: windowState)
                    }
                }
            }
        }

        Divider()

        Button("关闭标签页") {
            appState.closeTab(tab.id, in: windowState)
        }

        Button("关闭其他标签页") {
            appState.closeOtherTabs(except: tab.id, in: windowState)
        }
        .disabled(windowState.visibleTabs.count <= 1)
    }
}

// MARK: - Drag-to-Reorder Delegate

private struct TabReorderDropDelegate: DropDelegate {
    let targetTabId: UUID
    @Binding var draggedTabId: UUID?
    let appState: AppState
    let windowState: BrowserWindowState

    func dropEntered(info: DropInfo) {
        guard let draggedTabId, draggedTabId != targetTabId else { return }
        withAnimation(SafariAnimation.tabSwitch) {
            appState.reorderTab(draggedTabId, before: targetTabId, in: windowState)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedTabId = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
