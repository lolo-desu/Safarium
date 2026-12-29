import SwiftUI

// MARK: - ReadingListView

public struct ReadingListView: View {
    public enum FilterMode: String, CaseIterable, Identifiable {
        case all = "全部"
        case unread = "未读"
        public var id: String { rawValue }
    }

    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState

    @State private var filter: FilterMode = .all
    @State private var searchText: String = ""

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var filteredItems: [ReadingListItem] {
        let base = filter == .unread
            ? appState.readingList.filter { !$0.isRead }
            : appState.readingList
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.lowercased().contains(q)
                || $0.domain.lowercased().contains(q)
                || $0.summary.lowercased().contains(q)
        }
    }

    private var canAddCurrentPage: Bool {
        guard let tab = windowState.activeTab else { return false }
        return !tab.isStartPage && tab.urlString != SafariumURL.blankPage
    }

    public var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Picker("", selection: $filter) {
                    Text("全部 (\(appState.readingList.count))").tag(FilterMode.all)
                    Text("未读 (\(appState.readingList.filter { !$0.isRead }.count))").tag(FilterMode.unread)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: SafariSymbols.search)
                            .font(.system(size: 11))
                            .foregroundStyle(SafariColors.secondaryText)
                        TextField("过滤阅读列表", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(SafariColors.capsuleTrackBackground.opacity(0.75))
                    )

                    Button {
                        appState.addCurrentPageToReadingList(in: windowState)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(SidebarSmallPillButtonStyle())
                    .disabled(!canAddCurrentPage)
                    .opacity(canAddCurrentPage ? 1.0 : 0.4)
                    .help("将当前页面添加到阅读列表")
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)

            ScrollView(.vertical, showsIndicators: true) {
                if filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: SafariSymbols.readingList)
                            .font(.system(size: 24))
                            .foregroundStyle(SafariColors.tertiaryText)
                        Text(filter == .unread ? "没有未读项目" : "阅读列表为空")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(SafariColors.secondaryText)
                        Text("浏览文章时点击右上角 + 即可保存稍后阅读。")
                            .font(.system(size: 11))
                            .foregroundStyle(SafariColors.tertiaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 36)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredItems) { item in
                            ReadingListRow(
                                item: item,
                                favicon: appState.favicon(for: item.urlString),
                                onOpen: {
                                    appState.navigateActiveTab(to: item.urlString, in: windowState)
                                    if !item.isRead {
                                        appState.toggleReadingListRead(id: item.id)
                                    }
                                },
                                onOpenNewTab: {
                                    _ = appState.createTab(in: windowState, urlString: item.urlString, select: true)
                                },
                                onToggleRead: {
                                    appState.toggleReadingListRead(id: item.id)
                                },
                                onRemove: {
                                    withAnimation(SafariAnimation.tabSwitch) {
                                        appState.removeReadingListItem(id: item.id)
                                    }
                                }
                            )
                            Divider()
                                .opacity(0.45)
                                .padding(.horizontal, 8)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

private struct ReadingListRow: View {
    let item: ReadingListItem
    let favicon: NSImage?
    let onOpen: () -> Void
    let onOpenNewTab: () -> Void
    let onToggleRead: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top, spacing: 7) {
                    SiteIconBadge(
                        title: item.title,
                        domain: item.domain,
                        favicon: favicon,
                        size: 20,
                        cornerRadius: 5
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            if !item.isRead {
                                Circle()
                                    .fill(SafariColors.controlAccent)
                                    .frame(width: 6, height: 6)
                            }
                            Text(item.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(SafariColors.primaryText)
                                .lineLimit(2)
                        }

                        Text(item.domain)
                            .font(.system(size: 10.5))
                            .foregroundStyle(SafariColors.tertiaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    if isHovered {
                        HStack(spacing: 3) {
                            Button(action: onToggleRead) {
                                Image(systemName: item.isRead ? "circle" : "checkmark.circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(SafariColors.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help(item.isRead ? "标为未读" : "标为已读")

                            Button(action: onRemove) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(SafariColors.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("移除")
                        }
                    }
                }

                if !item.summary.isEmpty {
                    Text(item.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.secondaryText)
                        .lineLimit(2)
                        .padding(.leading, 27)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                    .fill(isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新标签页中打开") { onOpenNewTab() }
            Divider()
            Button(item.isRead ? "标为未读" : "标为已读") { onToggleRead() }
            Button("移除", role: .destructive) { onRemove() }
        }
    }
}
