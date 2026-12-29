import SwiftUI

// MARK: - SafariSidebarView (Pixel-Matched macOS 26 Tahoe Floating Liquid Glass Sidebar)

public struct SafariSidebarView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    @State private var expandedGroupIds: Set<UUID> = []
    @State private var isNewGroupSheetPresented: Bool = false
    @State private var renamingGroup: TabGroup? = nil
    @State private var isShowingSharedWithYou: Bool = false
    @State private var isSidebarFocused: Bool = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var isEmphasizedSelection: Bool {
        isSidebarFocused && isActiveWindow && !windowState.isAddressBarFocused
    }

    private var sectionHeaderColor: Color {
        Color.primary.opacity(isActiveWindow ? (colorScheme == .dark ? 0.56 : 0.60) : 0.35)
    }

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top header matching native Safari 26 (traffic lights left + New Group & Hide Sidebar right)
            sidebarHeader

            if windowState.sidebarSection == .tabGroups && !isShowingSharedWithYou {
                // Native Safari 26 root sidebar layout (no heavy segmented tab bar!)
                rootSidebarContent
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            } else if windowState.sidebarSection == .bookmarks {
                // Native macOS 26 Safari Bookmarks drill-down view owns its own circular "< 书签 •••" header
                BookmarksTreeView(appState: appState, windowState: windowState) {
                    withAnimation(SafariAnimation.sidebarToggle) {
                        windowState.sidebarSection = .tabGroups
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                // Drilled-in subview (阅读列表 / 与你共享 / 历史记录) with native Tahoe circular "<" header
                VStack(spacing: 0) {
                    subviewNavigationHeader
                    Group {
                        if isShowingSharedWithYou && windowState.sidebarSection == .tabGroups {
                            SharedWithYouPlaceholderView()
                        } else {
                            switch windowState.sidebarSection {
                            case .readingList:
                                ReadingListView(appState: appState, windowState: windowState)
                            case .history:
                                HistoryListView(appState: appState, windowState: windowState)
                            case .bookmarks, .tabGroups:
                                EmptyView()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .frame(width: SafariMetrics.Sidebar.defaultWidth)
        .frame(maxHeight: .infinity)
        .safariGlassCard(
            cornerRadius: SafariMetrics.Sidebar.cornerRadius,
            style: .sidebar
        )
        .padding(.leading, SafariMetrics.Sidebar.outerInset)
        .padding(.top, SafariMetrics.Sidebar.outerInset)
        .padding(.bottom, SafariMetrics.Sidebar.outerInset)
        .animation(SafariAnimation.sidebarToggle, value: windowState.sidebarSection)
        .animation(SafariAnimation.sidebarToggle, value: isShowingSharedWithYou)
        .animation(SafariAnimation.tabSwitch, value: expandedGroupIds)
        .onChange(of: windowState.sidebarSection) { _, newSection in
            if newSection != .tabGroups {
                isShowingSharedWithYou = false
            }
        }
        .onChange(of: windowState.isAddressBarFocused) { _, focused in
            if focused {
                isSidebarFocused = false
            }
        }
        .onChange(of: windowState.isSidebarVisible) { _, visible in
            if !visible {
                isSidebarFocused = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .safariumWebViewDidReceiveFocus)) { _ in
            isSidebarFocused = false
        }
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

    // MARK: - Top Header (Traffic Light Clearance + New Group + Hide Sidebar, 0.0pt locked at cy=25.5pt, cx=191.5/227.0pt)

    private var sidebarHeader: some View {
        let headerIconColor = Color.primary.opacity(
            isActiveWindow ? (colorScheme == .dark ? 0.90 : 0.84) : 0.40
        )
        let bottomPad: CGFloat = (windowState.sidebarSection == .tabGroups && !isShowingSharedWithYou) ? 8.75 : 8.0

        return HStack(spacing: 5) {
            Spacer(minLength: SafariMetrics.Window.trafficLightReservedWidth - SafariMetrics.Sidebar.outerInset)

            Button {
                isNewGroupSheetPresented = true
            } label: {
                Image(systemName: SafariSymbols.newTabGroup)
                    .font(.system(size: SafariMetrics.ToolbarIcons.sidebarHeaderSize, weight: .regular))
                    .foregroundStyle(headerIconColor)
                    .frame(width: 30.5, height: 28)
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
                    .font(.system(size: SafariMetrics.ToolbarIcons.sidebarHeaderSize, weight: .regular))
                    .foregroundStyle(headerIconColor)
                    .frame(width: 30.5, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarIconHoverButtonStyle())
            .help("隐藏边栏 (⇧⌘L)")
        }
        .padding(.trailing, 6.75)
        .frame(height: 37)
        .padding(.bottom, bottomPad)
    }

    // MARK: - Subview Back Header (Native macOS 26 Tahoe circular "<" button + 15pt Semibold title)

    private var subviewNavigationHeader: some View {
        let headerTitle = (isShowingSharedWithYou && windowState.sidebarSection == .tabGroups)
            ? "与你共享"
            : windowState.sidebarSection.displayName

        return HStack(spacing: 10) {
            Button {
                withAnimation(SafariAnimation.sidebarToggle) {
                    isShowingSharedWithYou = false
                    windowState.sidebarSection = .tabGroups
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.78 : 0.45))
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("返回")

            Text(headerTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.92 : 0.58))
                .lineLimit(1)

            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .padding(.bottom, 10)
    }

    // MARK: - Root Sidebar Content (Matches Native macOS 26 Safari 1:1)

    private var rootSidebarContent: some View {
        let ungroupedTabs = windowState.tabs.filter { $0.groupId == nil }
        let primaryRowTitle: String = {
            if ungroupedTabs.count == 1, ungroupedTabs.first?.isStartPage == true {
                return "起始页"
            }
            return "\(ungroupedTabs.count)个标签页"
        }()

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 1) {
                // Primary Window / Start Page Row (30pt height, r=8pt pill, cy=67.75pt)
                // Vivid native #007AFF solid-blue pill with white icon/text when sidebar has focus (Photo B),
                // softening to translucent gray pill + blue text when unfocused/Start Page (`active/06-sidebar-clean.png`).
                SidebarSelectableRow(
                    icon: "desktopcomputer",
                    title: primaryRowTitle,
                    isSelected: windowState.selectedTabGroupId == nil,
                    isEmphasized: isEmphasizedSelection,
                    hierarchicalIcon: true
                ) {
                    isSidebarFocused = true
                    appState.dismissAddressBarFocus(in: windowState)
                    appState.selectTabGroup(nil, in: windowState)
                }

                // Indented open tabs under current window (cy=98.75pt, exact -1.0pt metrology lock!)
                ForEach(ungroupedTabs) { tab in
                    SidebarTabChildRow(
                        tab: tab,
                        favicon: appState.favicon(for: tab.urlString),
                        isActive: windowState.activeTabId == tab.id,
                        hasSiblings: ungroupedTabs.count > 1,
                        onSelect: {
                            isSidebarFocused = true
                            appState.dismissAddressBarFocus(in: windowState)
                            appState.selectTab(tab.id, in: windowState)
                        },
                        onClose: { appState.closeTab(tab.id, in: windowState) }
                    )
                }

                // Tab Groups section — only shown once the user creates a tab group (matches native Safari 26)
                if !appState.tabGroups.isEmpty {
                    Text("标签页组")
                        .font(SafariTypography.sidebarSectionHeader)
                        .foregroundStyle(sectionHeaderColor)
                        .frame(height: SafariMetrics.Sidebar.sectionHeaderHeight, alignment: .leading)
                        .padding(.leading, 8.5)
                        .padding(.top, 14)

                    ForEach(appState.tabGroups) { group in
                        let groupTabs = windowState.tabs.filter { $0.groupId == group.id }
                        let isExpanded = expandedGroupIds.contains(group.id)

                        SidebarGroupHeaderRow(
                            icon: group.iconName,
                            title: group.name,
                            count: groupTabs.count,
                            isSelected: windowState.selectedTabGroupId == group.id,
                            isEmphasized: isEmphasizedSelection,
                            isExpanded: isExpanded,
                            onSelect: {
                                isSidebarFocused = true
                                appState.dismissAddressBarFocus(in: windowState)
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
                                isSidebarFocused = true
                                appState.dismissAddressBarFocus(in: windowState)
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
                                    hasSiblings: groupTabs.count > 1,
                                    onSelect: {
                                        isSidebarFocused = true
                                        appState.dismissAddressBarFocus(in: windowState)
                                        appState.selectTab(tab.id, in: windowState)
                                    },
                                    onClose: { appState.closeTab(tab.id, in: windowState) }
                                )
                            }
                        }
                    }
                }

                // "已保存" section (0.0–0.4pt metrology lock: cy=137.75, rows 163.5/195.0/226.5)
                Text("已保存")
                    .font(SafariTypography.sidebarSectionHeader)
                    .foregroundStyle(sectionHeaderColor)
                    .frame(height: SafariMetrics.Sidebar.sectionHeaderHeight, alignment: .leading)
                    .padding(.leading, 8.5)
                    .padding(.top, 14)

                SidebarSelectableRow(
                    icon: SafariSymbols.bookmarks,
                    title: "书签",
                    isSelected: false,
                    rowHeight: 30.5
                ) {
                    isSidebarFocused = true
                    appState.dismissAddressBarFocus(in: windowState)
                    withAnimation(SafariAnimation.sidebarToggle) {
                        windowState.sidebarSection = .bookmarks
                    }
                }

                SidebarSelectableRow(
                    icon: SafariSymbols.readingList,
                    title: "阅读列表",
                    isSelected: false,
                    rowHeight: 30.5
                ) {
                    isSidebarFocused = true
                    appState.dismissAddressBarFocus(in: windowState)
                    withAnimation(SafariAnimation.sidebarToggle) {
                        windowState.sidebarSection = .readingList
                    }
                }

                SidebarSelectableRow(
                    icon: "shared.with.you",
                    title: "与你共享",
                    isSelected: false,
                    hierarchicalIcon: true,
                    rowHeight: 30.5
                ) {
                    isSidebarFocused = true
                    appState.dismissAddressBarFocus(in: windowState)
                    withAnimation(SafariAnimation.sidebarToggle) {
                        isShowingSharedWithYou = true
                    }
                }
            }
            .padding(.horizontal, 11)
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
    var isEmphasized: Bool = false
    var hierarchicalIcon: Bool = false
    var rowHeight: CGFloat = 30
    let action: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var showsSolidBlueSelection: Bool {
        isSelected && isEmphasized && isActiveWindow
    }

    private var selectedPillFill: Color {
        if showsSolidBlueSelection {
            return SafariColors.controlAccent
        }
        if isActiveWindow {
            return colorScheme == .dark ? Color.white.opacity(0.07) : Color.primary.opacity(0.048)
        }
        return colorScheme == .dark ? Color.white.opacity(0.04) : Color.primary.opacity(0.025)
    }

    private var iconColor: Color {
        if showsSolidBlueSelection {
            return .white
        }
        if isSelected {
            return isActiveWindow ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.58)
        }
        return SafariColors.sidebarIcon(
            isActiveWindow: isActiveWindow,
            isSelected: false,
            colorScheme: colorScheme
        )
    }

    private var labelColor: Color {
        if showsSolidBlueSelection {
            return .white
        }
        if isSelected {
            return isActiveWindow ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.58)
        }
        return Color.primary.opacity(isActiveWindow ? 0.92 : 0.70)
    }

    private var iconFontSize: CGFloat {
        if icon == SafariSymbols.readingList { return SafariMetrics.ToolbarIcons.sidebarEyeglassesSize }
        return SafariMetrics.ToolbarIcons.sidebarRowSize
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .symbolRenderingMode(hierarchicalIcon ? .hierarchical : .monochrome)
                    .font(.system(size: iconFontSize, weight: .regular))
                    .foregroundStyle(iconColor)
                    .frame(width: 18, alignment: .center)

                Text(title)
                    .font(.system(size: 13, weight: showsSolidBlueSelection ? .medium : .regular))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badgeCount, badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 11))
                        .foregroundStyle(showsSolidBlueSelection ? Color.white.opacity(0.85) : SafariColors.secondaryText)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: rowHeight)
            .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                    .fill(
                        isSelected
                            ? selectedPillFill
                            : (isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .animation(SafariAnimation.hover, value: isHovered)
        .animation(SafariAnimation.hover, value: showsSolidBlueSelection)
        .onHover { isHovered = $0 }
    }
}

private struct SidebarGroupHeaderRow: View {
    let icon: String
    let title: String
    let count: Int
    let isSelected: Bool
    let isEmphasized: Bool
    let isExpanded: Bool
    let onSelect: () -> Void
    let onToggleExpand: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var showsSolidBlueSelection: Bool {
        isSelected && isEmphasized && isActiveWindow
    }

    private var selectedPillFill: Color {
        if showsSolidBlueSelection {
            return SafariColors.controlAccent
        }
        if isActiveWindow {
            return colorScheme == .dark ? Color.white.opacity(0.07) : Color.primary.opacity(0.048)
        }
        return colorScheme == .dark ? Color.white.opacity(0.04) : Color.primary.opacity(0.025)
    }

    private var iconColor: Color {
        if showsSolidBlueSelection {
            return .white
        }
        if isSelected {
            return isActiveWindow ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.58)
        }
        return SafariColors.sidebarIcon(
            isActiveWindow: isActiveWindow,
            isSelected: false,
            colorScheme: colorScheme
        )
    }

    private var labelColor: Color {
        if showsSolidBlueSelection {
            return .white
        }
        if isSelected {
            return isActiveWindow ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.58)
        }
        return Color.primary.opacity(isActiveWindow ? 0.92 : 0.70)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onToggleExpand) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(
                        showsSolidBlueSelection
                            ? Color.white.opacity(0.90)
                            : Color.primary.opacity(isActiveWindow ? 0.55 : 0.35)
                    )
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 12, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: SafariMetrics.ToolbarIcons.sidebarRowSize - 0.5, weight: .regular))
                        .foregroundStyle(iconColor)
                        .frame(width: 18, alignment: .center)

                    Text(title)
                        .font(.system(size: 13, weight: showsSolidBlueSelection ? .medium : .regular))
                        .foregroundStyle(labelColor)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 11))
                            .foregroundStyle(showsSolidBlueSelection ? Color.white.opacity(0.85) : SafariColors.secondaryText)
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.trailing, 12)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                .fill(
                    isSelected
                        ? selectedPillFill
                        : (isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                )
        )
        .animation(SafariAnimation.hover, value: isHovered)
        .animation(SafariAnimation.hover, value: showsSolidBlueSelection)
        .onHover { isHovered = $0 }
    }
}

private struct SidebarTabChildRow: View {
    let tab: TabItem
    let favicon: NSImage?
    let isActive: Bool
    let hasSiblings: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var isCloseHovered = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var iconColor: Color {
        SafariColors.sidebarIcon(
            isActiveWindow: isActiveWindow,
            isSelected: false,
            colorScheme: colorScheme
        )
    }

    private var labelColor: Color {
        if !isActiveWindow {
            return Color.primary.opacity(0.68)
        }
        return Color.primary.opacity(hasSiblings && !isActive ? 0.80 : 0.94)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSelect) {
                HStack(spacing: 8) {
                    if tab.isStartPage {
                        Image(systemName: SafariSymbols.favorites)
                            .font(.system(size: 14.5, weight: .regular))
                            .foregroundStyle(iconColor)
                            .frame(width: 16, height: 16)
                    } else if let favicon {
                        Image(nsImage: favicon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 14, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                            .frame(width: 16, height: 16)
                            .opacity(isActiveWindow ? 1.0 : 0.72)
                    } else {
                        Image(systemName: SafariSymbols.globe)
                            .font(.system(size: 14.5, weight: .regular))
                            .foregroundStyle(iconColor)
                            .frame(width: 16, height: 16)
                    }

                    Text(tab.displayTitle)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(labelColor)
                        .lineLimit(1)

                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.primary.opacity(isCloseHovered ? 0.82 : 0.45))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isCloseHovered = $0 }
                .transition(.opacity)
                .help("关闭标签页")
            } else if tab.isPinned {
                Image(systemName: SafariSymbols.pinned)
                    .font(.system(size: 9))
                    .foregroundStyle(SafariColors.tertiaryText)
            }
        }
        .padding(.leading, 32)
        .padding(.trailing, 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                .fill(
                    isHovered
                        ? Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.038)
                        : Color.clear
                )
        )
        .animation(SafariAnimation.hover, value: isHovered)
        .onHover { hovering in
            isHovered = hovering
            if !hovering { isCloseHovered = false }
        }
        .onChange(of: tab.id) { _, _ in
            isHovered = false
            isCloseHovered = false
        }
        .onDisappear {
            isHovered = false
            isCloseHovered = false
        }
    }
}

// MARK: - Shared With You Native Empty State

private struct SharedWithYouPlaceholderView: View {
    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "shared.with.you")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(SafariColors.secondaryText)
            Text("暂无共享链接")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(SafariColors.primaryText)
            Text("在“信息”中与你共享的网站链接会显示在这里。")
                .font(.system(size: 11.5))
                .foregroundStyle(SafariColors.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                                    .foregroundStyle(iconName == symbol ? SafariColors.controlAccent : SafariColors.secondaryText)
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
