import SwiftUI

public struct ReadingListView: View {
    public enum FilterMode: String, CaseIterable, Identifiable { case all = "全部", unread = "未读"; public var id: String { rawValue } }
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @State private var filter: FilterMode = .all
    @State private var searchText = ""

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    private var filteredItems: [ReadingListItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return appState.readingList.filter { item in
            (filter == .all || !item.isRead) && (q.isEmpty || item.title.range(of: q, options: .caseInsensitive) != nil
                || item.domain.range(of: q, options: .caseInsensitive) != nil || item.summary.range(of: q, options: .caseInsensitive) != nil)
        }
    }

    private var canAddCurrentPage: Bool { windowState.activeTab.map { !$0.isStartPage && $0.urlString != SafariumURL.blankPage } ?? false }

    public var body: some View {
        let items = filteredItems
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    CapsuleSearchField("搜索阅读列表", text: $searchText)
                    CircularHeaderButton("plus", symbolSize: 12.5, weight: .medium, isEnabled: canAddCurrentPage) { appState.addCurrentPageToReadingList(in: windowState) }.help("将当前页面添加到阅读列表")
                }
                HStack(spacing: 2) {
                    readingFilterPill(mode: .all, title: "全部 (\(appState.readingList.count))")
                    readingFilterPill(mode: .unread, title: "未读 (\(appState.readingList.count { !$0.isRead }))")
                }.padding(2).background(Capsule().fill(SafariColors.dyn(0x000000, 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.09)))
            }.padding(.horizontal, 13).padding(.top, 5).padding(.bottom, 8)
            ScrollView(.vertical, showsIndicators: true) {
                if items.isEmpty {
                    SidebarListEmptyState(systemImage: SafariSymbols.readingList, title: filter == .unread ? "没有未读项目" : "阅读列表为空", subtitle: "浏览文章时点击右上角 + 即可保存稍后阅读。")
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { ReadingListRow(item: $0, appState: appState, windowState: windowState); Divider().opacity(0.45).padding(.horizontal, 8) }
                    }.padding(.horizontal, 8).padding(.vertical, 4)
                }
            }.clipped()
        }
    }

    private func readingFilterPill(mode: FilterMode, title: String) -> some View {
        let isSelected = filter == mode
        return Button { withAnimation(SafariAnimation.hover) { filter = mode } } label: {
            Text(title).font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? SafariColors.primaryText : SafariColors.secondaryText)
                .frame(maxWidth: .infinity).frame(height: 22)
                .background(Capsule().fill(isSelected ? SafariColors.dyn(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.92, darkAlpha: 0.16) : .clear))
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}

private struct ReadingListRow: View {
    let item: ReadingListItem, appState: AppState, windowState: BrowserWindowState
    @State private var isHovered = false
    private func open() { appState.navigateActiveTab(to: item.urlString, in: windowState); if !item.isRead { appState.toggleReadingListRead(id: item.id) } }
    private func toggleRead() { appState.toggleReadingListRead(id: item.id) }
    private func remove() { withAnimation(SafariAnimation.tabSwitch) { appState.removeReadingListItem(id: item.id) } }

    var body: some View {
        HoverActionRow {
            HStack(alignment: .top, spacing: 4) {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .top, spacing: 7) {
                            SiteIconBadge(title: item.title, domain: item.domain, favicon: appState.favicon(for: item.urlString), size: 20, cornerRadius: 5)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    if !item.isRead { Circle().fill(SafariColors.controlAccent).frame(width: 6, height: 6) }
                                    Text(item.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(SafariColors.primaryText).lineLimit(2)
                                }
                                Text(item.domain).font(.system(size: 10.5)).foregroundStyle(SafariColors.tertiaryText).lineLimit(1)
                            }
                            Spacer(minLength: 2)
                        }
                        if !item.summary.isEmpty {
                            Text(item.summary).font(.system(size: 11)).foregroundStyle(SafariColors.secondaryText).lineLimit(2).padding(.leading, 27)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if isHovered {
                    HStack(spacing: 3) {
                        Button(action: toggleRead) {
                            Image(systemName: item.isRead ? "circle" : "checkmark.circle").font(.system(size: 11)).foregroundStyle(SafariColors.secondaryText).frame(width: 18, height: 18).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(item.isRead ? "标为未读" : "标为已读")
                        Button(action: remove) {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(SafariColors.secondaryText).frame(width: 18, height: 18).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("移除")
                    }
                }
            }.padding(.vertical, 8)
        }
        .onHover { if isHovered != $0 { isHovered = $0 } }
        .contextMenu {
            Button("打开", action: open); Button("在新标签页中打开") { _ = appState.createTab(in: windowState, urlString: item.urlString, select: true) }
            Divider(); Button(item.isRead ? "标为未读" : "标为已读", action: toggleRead); Button("移除", role: .destructive, action: remove)
        }
    }
}
