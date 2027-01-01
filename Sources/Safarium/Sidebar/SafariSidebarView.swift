import AppKit
import SwiftUI

public struct SafariSidebarView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    @State private var expandedGroupIds: Set<UUID> = []
    @State private var isShowingSharedWithYou = false; @State private var isSidebarFocused = false

    private var isActiveWindow: Bool { controlActiveState != .inactive }
    private var isEmphasizedSelection: Bool { isSidebarFocused && isActiveWindow && !windowState.isAddressBarFocused }
    private var sectionHeaderColor: Color { Color.primary.opacity(isActiveWindow ? (colorScheme == .dark ? 0.56 : 0.60) : 0.35) }

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    public var body: some View {
        VStack(spacing: 0) {
            sidebarHeader
            if windowState.sidebarSection == .tabGroups && !isShowingSharedWithYou {
                rootSidebarContent.transition(.opacity.combined(with: .move(edge: .leading)))
            } else if windowState.sidebarSection == .bookmarks {
                BookmarksTreeView(appState: appState, windowState: windowState) {
                    withAnimation(SafariAnimation.sidebarToggle) { windowState.sidebarSection = .tabGroups }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                VStack(spacing: 0) {
                    subviewNavigationHeader
                    Group {
                        if isShowingSharedWithYou && windowState.sidebarSection == .tabGroups {
                            VStack { Spacer(); SidebarListEmptyState(systemImage: "shared.with.you", title: "暂无共享链接", subtitle: "在“信息”中与你共享的网站链接会显示在这里。", iconSize: 32, topPadding: 0); Spacer() }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        else if windowState.sidebarSection == .readingList { ReadingListView(appState: appState, windowState: windowState) }
                        else if windowState.sidebarSection == .history { HistoryListView(appState: appState, windowState: windowState) }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }.transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .frame(width: SafariMetrics.Sidebar.defaultWidth).frame(maxHeight: .infinity)
        .safariGlassCard(cornerRadius: SafariMetrics.Sidebar.cornerRadius, style: .sidebar)
        .padding(.leading, SafariMetrics.Sidebar.outerInset).padding(.top, SafariMetrics.Sidebar.outerInset).padding(.bottom, SafariMetrics.Sidebar.outerInset)
        .animation(SafariAnimation.sidebarToggle, value: windowState.sidebarSection).animation(SafariAnimation.sidebarToggle, value: isShowingSharedWithYou).animation(SafariAnimation.tabSwitch, value: expandedGroupIds)
        .onChange(of: windowState.sidebarSection) { _, s in if s != .tabGroups { isShowingSharedWithYou = false } }
        .onChange(of: windowState.isAddressBarFocused) { _, f in if f { isSidebarFocused = false } }
        .onChange(of: windowState.isSidebarVisible) { _, v in if !v { isSidebarFocused = false } }
        .onReceive(NotificationCenter.default.publisher(for: .safariumWebViewDidReceiveFocus)) { _ in isSidebarFocused = false }
    }

    private func presentTabGroupAlert(title: String, prompt: String, confirm: String, placeholder: String, initial: String, onConfirm: @escaping (String) -> Void) {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = prompt; alert.addButton(withTitle: confirm); alert.addButton(withTitle: "取消")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); input.placeholderString = placeholder; input.stringValue = initial
        alert.accessoryView = input; alert.window.initialFirstResponder = input
        let finish: (NSApplication.ModalResponse) -> Void = { if $0 == .alertFirstButtonReturn { onConfirm(input.stringValue) } }
        if let w = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }) { alert.beginSheetModal(for: w, completionHandler: finish) }
        else { finish(alert.runModal()) }
    }

    private var sidebarHeader: some View {
        let ink = Color.primary.opacity(isActiveWindow ? (colorScheme == .dark ? 0.90 : 0.84) : 0.40)
        let bottomPad: CGFloat = (windowState.sidebarSection == .tabGroups && !isShowingSharedWithYou) ? 8.75 : 8.0
        return HStack(spacing: 5) {
            Spacer(minLength: SafariMetrics.Window.trafficLightReservedWidth - SafariMetrics.Sidebar.outerInset)
            Button {
                let def = "标签页组 \(appState.tabGroups.count + 1)"
                presentTabGroupAlert(title: "新建标签页组", prompt: "输入新标签页组的名称：", confirm: "创建", placeholder: def, initial: "") {
                    let n = $0.trimmingCharacters(in: .whitespacesAndNewlines), g = appState.createTabGroup(name: n.isEmpty ? def : n)
                    expandedGroupIds.insert(g.id); appState.selectTabGroup(g.id, in: windowState)
                }
            } label: { Image(systemName: SafariSymbols.newTabGroup).font(.system(size: SafariMetrics.ToolbarIcons.sidebarHeaderSize)).foregroundStyle(ink).frame(width: 30.5, height: 28).contentShape(Rectangle()) }.buttonStyle(SidebarIconHoverButtonStyle()).help("新建标签页组")
            Button { withAnimation(SafariAnimation.sidebarToggle) { windowState.isSidebarVisible = false } } label: {
                Image(systemName: SafariSymbols.sidebar).font(.system(size: SafariMetrics.ToolbarIcons.sidebarHeaderSize)).foregroundStyle(ink).frame(width: 30.5, height: 28).contentShape(Rectangle())
            }.buttonStyle(SidebarIconHoverButtonStyle()).help("隐藏边栏 (⇧⌘L)")
        }.padding(.trailing, 6.75).frame(height: 37).padding(.bottom, bottomPad)
    }

    private var subviewNavigationHeader: some View {
        let title = (isShowingSharedWithYou && windowState.sidebarSection == .tabGroups) ? "与你共享" : windowState.sidebarSection.displayName
        return HStack(spacing: 10) {
            CircularHeaderButton("chevron.left") { withAnimation(SafariAnimation.sidebarToggle) { isShowingSharedWithYou = false; windowState.sidebarSection = .tabGroups } }.help("返回")
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.92 : 0.58)).lineLimit(1)
            Spacer()
        }.padding(.horizontal, 12).frame(height: 28).padding(.bottom, 10)
    }

    private var rootSidebarContent: some View {
        let ungrouped = windowState.tabs.filter { $0.groupId == nil }
        let primaryTitle = (ungrouped.count == 1 && ungrouped.first?.isStartPage == true) ? "起始页" : "\(ungrouped.count)个标签页"
        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 1) {
                SidebarSelectableRow(icon: "desktopcomputer", title: primaryTitle, isSelected: windowState.selectedTabGroupId == nil, isEmphasized: isEmphasizedSelection, hierarchicalIcon: true) {
                    isSidebarFocused = true; appState.dismissAddressBarFocus(in: windowState); appState.selectTabGroup(nil, in: windowState)
                }
                childTabRows(ungrouped)
                if !appState.tabGroups.isEmpty {
                    sectionLabel("标签页组")
                    ForEach(appState.tabGroups) { group in
                        let groupTabs = windowState.tabs.filter { $0.groupId == group.id }, isExpanded = expandedGroupIds.contains(group.id)
                        SidebarGroupHeaderRow(
                            icon: group.iconName, title: group.name, count: groupTabs.count,
                            isSelected: windowState.selectedTabGroupId == group.id, isEmphasized: isEmphasizedSelection, isExpanded: isExpanded,
                            onSelect: { isSidebarFocused = true; appState.dismissAddressBarFocus(in: windowState); appState.selectTabGroup(group.id, in: windowState); expandedGroupIds.insert(group.id) },
                            onToggleExpand: { withAnimation(SafariAnimation.tabSwitch) { if isExpanded { expandedGroupIds.remove(group.id) } else { expandedGroupIds.insert(group.id) } } }
                        ).contextMenu {
                            Button("切换到此组") { isSidebarFocused = true; appState.dismissAddressBarFocus(in: windowState); appState.selectTabGroup(group.id, in: windowState) }
                            Button("在此组中新建标签页") { _ = appState.createTab(in: windowState, groupId: group.id, select: true); expandedGroupIds.insert(group.id) }
                            Divider()
                            Button("重命名…") {
                                presentTabGroupAlert(title: "重命名标签页组", prompt: "输入新的标签页组名称：", confirm: "保存", placeholder: group.name, initial: group.name) {
                                    let n = $0.trimmingCharacters(in: .whitespacesAndNewlines); if !n.isEmpty { appState.renameTabGroup(id: group.id, to: n) }
                                }
                            }
                            Button("删除标签页组", role: .destructive) { appState.deleteTabGroup(id: group.id) }
                        }
                        if isExpanded { childTabRows(groupTabs) }
                    }
                }
                sectionLabel("已保存")
                savedRow(SafariSymbols.bookmarks, "书签") { windowState.sidebarSection = .bookmarks }
                savedRow(SafariSymbols.readingList, "阅读列表") { windowState.sidebarSection = .readingList }
                savedRow("shared.with.you", "与你共享", hierarchical: true) { isShowingSharedWithYou = true }
            }.padding(.horizontal, 11).padding(.bottom, 12)
        }.clipped()
    }

    private func savedRow(_ icon: String, _ title: String, hierarchical: Bool = false, _ onOpen: @escaping () -> Void) -> some View {
        SidebarSelectableRow(icon: icon, title: title, isSelected: false, hierarchicalIcon: hierarchical, rowHeight: 30.5) {
            isSidebarFocused = true; appState.dismissAddressBarFocus(in: windowState); withAnimation(SafariAnimation.sidebarToggle, onOpen)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title).font(SafariTypography.sidebarSectionHeader).foregroundStyle(sectionHeaderColor)
            .frame(height: SafariMetrics.Sidebar.sectionHeaderHeight, alignment: .leading).padding(.leading, 8.5).padding(.top, 14)
    }

    private func childTabRows(_ tabs: [TabItem]) -> some View {
        ForEach(tabs) { tab in
            SidebarTabChildRow(tab: tab, favicon: appState.favicon(for: tab.urlString), isActive: windowState.activeTabId == tab.id, hasSiblings: tabs.count > 1,
                onSelect: { isSidebarFocused = true; appState.dismissAddressBarFocus(in: windowState); appState.selectTab(tab.id, in: windowState) },
                onClose: { appState.closeTab(tab.id, in: windowState) }
            ).onMiddleClick { withAnimation(SafariAnimation.tabSwitch) { appState.closeTab(tab.id, in: windowState) } }
        }
    }
}

struct SidebarIconHoverButtonStyle: ButtonStyle {
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(
            configuration.isPressed ? SafariColors.capsuleHoverBackground.opacity(1.6) : (isHovered ? SafariColors.capsuleHoverBackground : .clear)
        )).onHover { if isHovered != $0 { isHovered = $0 } }
    }
}

private struct SidebarSelectionStyle {
    let solidBlue: Bool, pillFill: Color, iconColor: Color, labelColor: Color
    init(isSelected: Bool, isEmphasized: Bool, isActive: Bool, scheme: ColorScheme) {
        solidBlue = isSelected && isEmphasized && isActive
        pillFill = solidBlue ? SafariColors.controlAccent
            : (isActive ? (scheme == .dark ? Color.white.opacity(0.07) : Color.primary.opacity(0.048)) : (scheme == .dark ? Color.white.opacity(0.04) : Color.primary.opacity(0.025)))
        iconColor = solidBlue ? .white
            : (isSelected ? (isActive ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.58)) : SafariColors.sidebarIcon(isActiveWindow: isActive, isSelected: false, colorScheme: scheme))
        labelColor = solidBlue ? .white
            : (isSelected ? (isActive ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.58)) : Color.primary.opacity(isActive ? 0.92 : 0.70))
    }
}

struct SidebarSelectableRow: View {
    let icon: String, title: String; var badgeCount: Int? = nil
    let isSelected: Bool; var isEmphasized = false, hierarchicalIcon = false, rowHeight: CGFloat = 30
    let action: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState; @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let st = SidebarSelectionStyle(isSelected: isSelected, isEmphasized: isEmphasized, isActive: controlActiveState != .inactive, scheme: colorScheme)
        let iconSize = icon == SafariSymbols.readingList ? SafariMetrics.ToolbarIcons.sidebarEyeglassesSize : SafariMetrics.ToolbarIcons.sidebarRowSize
        HoverActionRow(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, horizontalPadding: 12, height: rowHeight, isSelected: isSelected, selectedFill: st.pillFill, action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).symbolRenderingMode(hierarchicalIcon ? .hierarchical : .monochrome).font(.system(size: iconSize)).foregroundStyle(st.iconColor).frame(width: 18)
                Text(title).font(.system(size: 13, weight: st.solidBlue ? .medium : .regular)).foregroundStyle(st.labelColor).lineLimit(1); Spacer(minLength: 4)
                if let badgeCount, badgeCount > 0 { Text("\(badgeCount)").font(.system(size: 11)).foregroundStyle(st.solidBlue ? Color.white.opacity(0.85) : SafariColors.secondaryText).monospacedDigit() }
            }
        }.animation(SafariAnimation.hover, value: st.solidBlue)
    }
}

private struct SidebarGroupHeaderRow: View {
    let icon: String, title: String, count: Int, isSelected: Bool, isEmphasized: Bool, isExpanded: Bool, onSelect: () -> Void, onToggleExpand: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState; @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let active = controlActiveState != .inactive, st = SidebarSelectionStyle(isSelected: isSelected, isEmphasized: isEmphasized, isActive: active, scheme: colorScheme)
        HoverActionRow(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, horizontalPadding: 0, height: 30, isSelected: isSelected, selectedFill: st.pillFill) {
            HStack(spacing: 0) {
                Button(action: onToggleExpand) {
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(st.solidBlue ? Color.white.opacity(0.90) : Color.primary.opacity(active ? 0.55 : 0.35))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0)).frame(width: 12, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button(action: onSelect) {
                    HStack(spacing: 10) {
                        Image(systemName: icon).font(.system(size: SafariMetrics.ToolbarIcons.sidebarRowSize - 0.5)).foregroundStyle(st.iconColor).frame(width: 18)
                        Text(title).font(.system(size: 13, weight: st.solidBlue ? .medium : .regular)).foregroundStyle(st.labelColor).lineLimit(1); Spacer(minLength: 4)
                        if count > 0 { Text("\(count)").font(.system(size: 11)).foregroundStyle(st.solidBlue ? Color.white.opacity(0.85) : SafariColors.secondaryText).monospacedDigit() }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.padding(.trailing, 12)
        }.animation(SafariAnimation.hover, value: st.solidBlue)
    }
}

private struct SidebarTabChildRow: View {
    let tab: TabItem, favicon: NSImage?, isActive: Bool, hasSiblings: Bool, onSelect: () -> Void, onClose: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState; @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false; @State private var isCloseHovered = false
    var body: some View {
        let active = controlActiveState != .inactive, ink = SafariColors.sidebarIcon(isActiveWindow: active, isSelected: false, colorScheme: colorScheme)
        let labelInk = Color.primary.opacity(active ? (hasSiblings && !isActive ? 0.80 : 0.94) : 0.68)
        HStack(spacing: 8) {
            Button(action: onSelect) {
                HStack(spacing: 8) {
                    if tab.isStartPage { Image(systemName: SafariSymbols.favorites).font(.system(size: 14.5)).foregroundStyle(ink).frame(width: 16, height: 16) }
                    else if let favicon { Image(nsImage: favicon).resizable().aspectRatio(contentMode: .fit).frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3)).frame(width: 16, height: 16).opacity(active ? 1.0 : 0.72) }
                    else { Image(systemName: SafariSymbols.globe).font(.system(size: 14.5)).foregroundStyle(ink).frame(width: 16, height: 16) }
                    Text(tab.displayTitle).font(.system(size: 13)).foregroundStyle(labelInk).lineLimit(1); Spacer(minLength: 4)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if isHovered {
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.primary.opacity(isCloseHovered ? 0.82 : 0.45)).frame(width: 16, height: 16).contentShape(Rectangle()) }
                    .buttonStyle(.plain).onHover { if isCloseHovered != $0 { isCloseHovered = $0 } }.transition(.opacity).help("关闭标签页")
            } else if tab.isPinned { Image(systemName: SafariSymbols.pinned).font(.system(size: 9)).foregroundStyle(SafariColors.tertiaryText) }
        }
        .padding(.leading, 32).padding(.trailing, 10).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous).fill(isHovered ? Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.038) : .clear))
        .animation(SafariAnimation.hover, value: isHovered)
        .onHover { h in if isHovered != h { isHovered = h }; if !h && isCloseHovered { isCloseHovered = false } }
        .onChange(of: tab.id) { _, _ in isHovered = false; isCloseHovered = false }
        .onDisappear { isHovered = false; isCloseHovered = false }
    }
}
