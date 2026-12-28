import SwiftUI

// MARK: - SafariSidebarView (Pixel-Matched macOS 26 Tahoe Floating Liquid Glass Sidebar)

public struct SafariSidebarView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @ObservedObject var settingsStore: SettingsStore

    @State private var expandedGroupIds: Set<UUID> = []
    @State private var isUngroupedExpanded: Bool = true
    @State private var isNewGroupSheetPresented: Bool = false
    @State private var renamingGroup: TabGroup? = nil
    @State private var isTabGroupsHeaderHovered: Bool = false

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
        self.settingsStore = appState.settingsStore
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top 52pt header matching `06-sidebar-clean.png` (traffic lights left + New Group & Hide Sidebar right)
            sidebarHeader

            if windowState.sidebarSection == .tabGroups {
                // Native Safari 26 root sidebar layout (no heavy segmented tab bar!)
                rootSidebarContent
            } else {
                // Drilled-in subview (书签 / 阅读列表 / 历史记录) with crisp native "< 返回" header
                subviewNavigationHeader
                Group {
                    switch windowState.sidebarSection {
                    case .bookmarks:
                        BookmarksTreeView(appState: appState, windowState: windowState)
                    case .readingList:
                        ReadingListView(appState: appState, windowState: windowState)
                    case .history:
                        HistoryListView(appState: appState, windowState: windowState)
                    case .tabGroups:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: SafariMetrics.Sidebar.defaultWidth)
        .frame(maxHeight: .infinity)
        .safariGlassCard(
            cornerRadius: SafariMetrics.Sidebar.cornerRadius,
            style: .sidebar,
            intensity: settingsStore.settings.glassTranslucencyIntensity
        )
        .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
        .padding(.leading, SafariMetrics.Sidebar.outerInset)
        .padding(.top, SafariMetrics.Sidebar.outerInset)
        .padding(.bottom, SafariMetrics.Sidebar.outerInset)
        .animation(SafariAnimation.tabSwitch, value: windowState.sidebarSection)
        .sheet(isPresented: $isNewGroupSheetPresented) {
            TabGroupEditorSheet(mode: .create, initialName: "", initialIcon: "square.on.square") { name, icon in
                let created = appState.createTabGroup(name: name, iconName: icon)
                expandedGroupIds.insert(created.id)
                appState.selectTabGroup(created.id, in: windowState)
            }
        }
        .sheet(item: $renamingGroup) { group in
            TabGroupEditorSheet(mode: .rename, initialName: group.name, initialIcon: group.iconName) { name, _ in
                appState.renameTabGroup(id: group.id, to: name)
            }
        }
    }

    // MARK: - Top 52pt Header (Traffic Light Clearance + New Group + Hide Sidebar)

    private var sidebarHeader: some View {
        HStack(spacing: 2) {
            Spacer(minLength: SafariMetrics.Window.trafficLightReservedWidth - SafariMetrics.Sidebar.outerInset)

            Button {
                isNewGroupSheetPresented = true
            } label: {
                Image(systemName: SafariSymbols.newTabGroup)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Color.primary.opacity(0.65))
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarIconHoverButtonStyle())
            .help("新建标签页组")

            Button {
                withAnimation(SafariAnimation.sidebarToggle) {
                    windowState.isSidebarVisible = false
                }
            } label: {
                Image(systemName: SafariSymbols.sidebar)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Color.primary.opacity(0.65))
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarIconHoverButtonStyle())
            .help("隐藏边栏 (⇧⌘L)")
        }
        .padding(.trailing, 8)
        .frame(height: 38)
        .padding(.bottom, 8)
    }

    // MARK: - Subview Back Header (when viewing Bookmarks / Reading List / History)

    private var subviewNavigationHeader: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(SafariAnimation.tabSwitch) {
                    windowState.sidebarSection = .tabGroups
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                    Text(windowState.sidebarSection.displayName)
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(SafariColors.primaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .buttonStyle(SidebarIconHoverButtonStyle())

            Spacer()

            // Quick icons to jump between Bookmarks / Reading List / History
            HStack(spacing: 2) {
                ForEach([SidebarSection.bookmarks, .readingList, .history]) { sec in
                    Button {
                        withAnimation(SafariAnimation.tabSwitch) {
                            windowState.sidebarSection = sec
                        }
                    } label: {
                        Image(systemName: sec.systemImage)
                            .font(.system(size: 12))
                            .foregroundStyle(windowState.sidebarSection == sec ? Color.accentColor : SafariColors.secondaryText)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(SidebarIconHoverButtonStyle())
                    .help(sec.displayName)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }

    // MARK: - Root Sidebar Content (Matches `06-sidebar-clean.png` 1:1)

    private var rootSidebarContent: some View {
        let ungroupedTabs = windowState.tabs.filter { $0.groupId == nil }
        let isStartActive = windowState.activeTab?.isStartPage == true && windowState.selectedTabGroupId == nil

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 2) {
                // Primary Window / Start Page Row (matches native Safari 26 blue-highlighted top row)
                SidebarSelectableRow(
                    icon: "macwindow",
                    title: ungroupedTabs.count <= 1 ? "起始页" : "\(ungroupedTabs.count) 个标签页",
                    isSelected: windowState.selectedTabGroupId == nil
                ) {
                    appState.selectTabGroup(nil, in: windowState)
                }

                // Indented open tabs under current window (matches indented "☆ 起始页" in `06-sidebar-clean.png`)
                ForEach(ungroupedTabs) { tab in
                    SidebarTabChildRow(
                        tab: tab,
                        favicon: appState.favicon(for: tab.urlString),
                        isActive: windowState.activeTabId == tab.id && !isStartActive,
                        onSelect: { appState.selectTab(tab.id, in: windowState) },
                        onClose: { appState.closeTab(tab.id, in: windowState) }
                    )
                }

                // Tab Groups section
                HStack {
                    Text("标签页组")
                        .font(SafariTypography.sidebarSectionHeader)
                        .foregroundStyle(SafariColors.secondaryText)
                    Spacer()
                    Button {
                        isNewGroupSheetPresented = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(SafariColors.secondaryText)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(SidebarIconHoverButtonStyle())
                    .opacity(isTabGroupsHeaderHovered ? 1.0 : 0.55)
                    .help("新建标签页组")
                }
                .padding(.horizontal, 10)
                .padding(.top, SafariMetrics.Sidebar.sectionTopSpacing)
                .padding(.bottom, 3)
                .onHover { isTabGroupsHeaderHovered = $0 }

                ForEach(appState.tabGroups) { group in
                    let groupTabs = windowState.tabs.filter { $0.groupId == group.id }
                    let isExpanded = expandedGroupIds.contains(group.id)

                    SidebarGroupHeaderRow(
                        icon: group.iconName,
                        title: group.name,
                        count: groupTabs.count,
                        isSelected: windowState.selectedTabGroupId == group.id,
                        isExpanded: isExpanded,
                        onSelect: {
                            appState.selectTabGroup(group.id, in: windowState)
                            expandedGroupIds.insert(group.id)
                        },
                        onToggleExpand: {
                            withAnimation(SafariAnimation.tabSwitch) {
                                if isExpanded {
                                    expandedGroupIds.remove(group.id)
                                } else {
                                    expandedGroupIds.insert(group.id)
                                }
                            }
                        }
                    )
                    .contextMenu {
                        Button("切换到此组") {
                            appState.selectTabGroup(group.id, in: windowState)
                        }
                        Button("在此组中新建标签页") {
                            _ = appState.createTab(in: windowState, groupId: group.id, select: true)
                            expandedGroupIds.insert(group.id)
                        }
                        Divider()
                        Button("重命名…") { renamingGroup = group }
                        Button("删除标签页组", role: .destructive) {
                            appState.deleteTabGroup(id: group.id)
                        }
                    }

                    if isExpanded {
                        ForEach(groupTabs) { tab in
                            SidebarTabChildRow(
                                tab: tab,
                                favicon: appState.favicon(for: tab.urlString),
                                isActive: windowState.activeTabId == tab.id,
                                onSelect: { appState.selectTab(tab.id, in: windowState) },
                                onClose: { appState.closeTab(tab.id, in: windowState) }
                            )
                        }
                    }
                }

                // "已保存" section — matches `06-sidebar-clean.png` verbatim!
                Text("已保存")
                    .font(SafariTypography.sidebarSectionHeader)
                    .foregroundStyle(SafariColors.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.top, SafariMetrics.Sidebar.sectionTopSpacing)
                    .padding(.bottom, 3)

                SidebarSelectableRow(
                    icon: SafariSymbols.bookmarks,
                    title: "书签",
                    isSelected: false
                ) {
                    withAnimation(SafariAnimation.tabSwitch) {
                        windowState.sidebarSection = .bookmarks
                    }
                }

                SidebarSelectableRow(
                    icon: SafariSymbols.readingList,
                    title: "阅读列表",
                    isSelected: false
                ) {
                    withAnimation(SafariAnimation.tabSwitch) {
                        windowState.sidebarSection = .readingList
                    }
                }

                SidebarSelectableRow(
                    icon: SafariSymbols.history,
                    title: "历史记录",
                    isSelected: false
                ) {
                    withAnimation(SafariAnimation.tabSwitch) {
                        windowState.sidebarSection = .history
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 12)
        }
    }
}

// MARK: - Reusable Sidebar Row Styles

struct SidebarIconHoverButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? SafariColors.capsuleHoverBackground.opacity(1.6)
                            : (isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                    )
            )
            .onHover { isHovered = $0 }
    }
}

struct SidebarSelectableRow: View {
    let icon: String
    let title: String
    var badgeCount: Int? = nil
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: SafariMetrics.Sidebar.iconSize - 1, weight: .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : SafariColors.secondaryText)
                    .frame(width: 18, alignment: .center)

                Text(title)
                    .font(isSelected ? SafariTypography.sidebarRowSelected : SafariTypography.sidebarRow)
                    .foregroundStyle(isSelected ? Color.accentColor : SafariColors.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badgeCount, badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.secondaryText)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, SafariMetrics.Sidebar.rowHorizontalPadding)
            .frame(height: SafariMetrics.Sidebar.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.primary.opacity(0.05)
                            : (isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct SidebarGroupHeaderRow: View {
    let icon: String
    let title: String
    let count: Int
    let isSelected: Bool
    let isExpanded: Bool
    let onSelect: () -> Void
    let onToggleExpand: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onToggleExpand) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(SafariColors.secondaryText)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 14, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onSelect) {
                HStack(spacing: 7) {
                    Image(systemName: icon)
                        .font(.system(size: 13.5))
                        .foregroundStyle(isSelected ? Color.accentColor : SafariColors.secondaryText)
                        .frame(width: 16, alignment: .center)

                    Text(title)
                        .font(isSelected ? SafariTypography.sidebarRowSelected : SafariTypography.sidebarRow)
                        .foregroundStyle(isSelected ? Color.accentColor : SafariColors.primaryText)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 11))
                            .foregroundStyle(SafariColors.secondaryText)
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .frame(height: SafariMetrics.Sidebar.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                .fill(
                    isSelected
                        ? Color.primary.opacity(0.05)
                        : (isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                )
        )
        .onHover { isHovered = $0 }
    }
}

private struct SidebarTabChildRow: View {
    let tab: TabItem
    let favicon: NSImage?
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 7) {
            Button(action: onSelect) {
                HStack(spacing: 7) {
                    if tab.isStartPage {
                        Image(systemName: SafariSymbols.favorites)
                            .font(.system(size: 12))
                            .foregroundStyle(SafariColors.secondaryText)
                            .frame(width: 16, height: 16)
                    } else if let favicon {
                        Image(nsImage: favicon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 14, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    } else {
                        Image(systemName: SafariSymbols.globe)
                            .font(.system(size: 12))
                            .foregroundStyle(SafariColors.secondaryText)
                            .frame(width: 16, height: 16)
                    }

                    Text(tab.displayTitle)
                        .font(.system(size: 12.5, weight: isActive ? .medium : .regular))
                        .foregroundStyle(isActive ? Color.accentColor : SafariColors.primaryText)
                        .lineLimit(1)

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(SafariColors.secondaryText)
                        .frame(width: 16, height: 16)
                        .background(SafariColors.capsuleHoverBackground, in: Circle())
                }
                .buttonStyle(.plain)
                .help("关闭标签页")
            } else if tab.isPinned {
                Image(systemName: SafariSymbols.pinned)
                    .font(.system(size: 9))
                    .foregroundStyle(SafariColors.tertiaryText)
            }
        }
        .padding(.leading, 22)
        .padding(.trailing, 8)
        .frame(height: 29)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    isActive
                        ? Color.primary.opacity(0.05)
                        : (isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                )
        )
        .onHover { isHovered = $0 }
    }
}

// MARK: - Create / Rename Tab Group Sheet

private struct TabGroupEditorSheet: View {
    enum Mode { case create, rename }

    let mode: Mode
    let onSave: (_ name: String, _ iconName: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var iconName: String

    private let iconChoices = [
        "square.on.square", "hammer", "sparkles", "book", "briefcase",
        "globe", "star", "flame", "music.note", "gamecontroller"
    ]

    init(
        mode: Mode,
        initialName: String,
        initialIcon: String,
        onSave: @escaping (_ name: String, _ iconName: String) -> Void
    ) {
        self.mode = mode
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _iconName = State(initialValue: initialIcon)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(mode == .create ? "新建标签页组" : "重命名标签页组")
                .font(.system(size: 15, weight: .semibold))

            TextField("标签页组名称", text: $name)
                .textFieldStyle(.roundedBorder)

            if mode == .create {
                VStack(alignment: .leading, spacing: 6) {
                    Text("图标")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(iconChoices, id: \.self) { symbol in
                            Button {
                                iconName = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.system(size: 14))
                                    .foregroundStyle(iconName == symbol ? Color.accentColor : SafariColors.secondaryText)
                                    .frame(width: 28, height: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7)
                                            .fill(iconName == symbol ? SafariColors.sidebarSelectedRow : SafariColors.capsuleTrackBackground)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(mode == .create ? "创建" : "保存") {
                    onSave(name, iconName)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 370)
    }
}
