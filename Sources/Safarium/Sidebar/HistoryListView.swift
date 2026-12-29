import AppKit
import SwiftUI

// MARK: - HistoryListView

public struct HistoryListView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState

    @Environment(\.colorScheme) private var colorScheme
    @State private var searchQuery: String = ""
    @State private var isClearConfirmPresented: Bool = false

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private struct HistorySection: Identifiable {
        let id: String
        let title: String
        let entries: [HistoryEntry]
    }

    private var groupedSections: [HistorySection] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = q.isEmpty
            ? appState.history
            : appState.history.filter {
                $0.title.lowercased().contains(q)
                    || $0.domain.lowercased().contains(q)
                    || $0.urlString.lowercased().contains(q)
            }

        let calendar = Calendar.current
        var today: [HistoryEntry] = []
        var yesterday: [HistoryEntry] = []
        var earlier: [HistoryEntry] = []

        for entry in filtered {
            if calendar.isDateInToday(entry.visitedAt) {
                today.append(entry)
            } else if calendar.isDateInYesterday(entry.visitedAt) {
                yesterday.append(entry)
            } else {
                earlier.append(entry)
            }
        }

        var sections: [HistorySection] = []
        if !today.isEmpty { sections.append(HistorySection(id: "today", title: "今天", entries: today)) }
        if !yesterday.isEmpty { sections.append(HistorySection(id: "yesterday", title: "昨天", entries: yesterday)) }
        if !earlier.isEmpty { sections.append(HistorySection(id: "earlier", title: "更早", entries: earlier)) }
        return sections
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Unified native 28pt Capsule search pill + Tahoe capsule "清除" button matching BookmarksTreeView
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: SafariSymbols.search)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(SafariColors.secondaryText)
                    TextField("搜索历史记录", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .regular))
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(SafariColors.tertiaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.075))
                )

                Button {
                    isClearConfirmPresented = true
                } label: {
                    Text("清除")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color.primary.opacity(appState.history.isEmpty ? 0.35 : 0.82))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065))
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(appState.history.isEmpty)
            }
            .padding(.horizontal, 13)
            .padding(.top, 5)
            .padding(.bottom, 8)

            ScrollView(.vertical, showsIndicators: true) {
                if groupedSections.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: SafariSymbols.history)
                            .font(.system(size: 24))
                            .foregroundStyle(SafariColors.tertiaryText)
                        Text(searchQuery.isEmpty ? "暂无浏览历史" : "未找到匹配的历史记录")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(SafariColors.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 36)
                } else {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(groupedSections) { section in
                            Text(section.title)
                                .font(SafariTypography.sidebarSectionHeader)
                                .foregroundStyle(SafariColors.secondaryText)
                                .padding(.horizontal, 10)
                                .padding(.top, 10)
                                .padding(.bottom, 4)

                            ForEach(section.entries) { entry in
                                HistoryEntryRow(
                                    entry: entry,
                                    favicon: appState.favicon(for: entry.urlString),
                                    onOpen: {
                                        appState.navigateActiveTab(to: entry.urlString, in: windowState)
                                    },
                                    onOpenNewTab: {
                                        _ = appState.createTab(in: windowState, urlString: entry.urlString, select: true)
                                    },
                                    onCopyURL: {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(entry.urlString, forType: .string)
                                    },
                                    onDelete: {
                                        withAnimation(SafariAnimation.tabSwitch) {
                                            appState.deleteHistoryEntry(id: entry.id)
                                        }
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
            }
            .clipped()
        }
        .confirmationDialog(
            "清除历史记录",
            isPresented: $isClearConfirmPresented,
            titleVisibility: .visible
        ) {
            Button("清除全部历史记录", role: .destructive) {
                appState.clearHistory()
            }
            Button("同时清除缓存与 Cookie", role: .destructive) {
                appState.clearBrowsingData(cache: true, cookies: true, clearHistoryToo: true)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清除历史记录将移除你访问过的网站列表，此操作不可撤销。")
        }
    }
}

private struct HistoryEntryRow: View {
    let entry: HistoryEntry
    let favicon: NSImage?
    let onOpen: () -> Void
    let onOpenNewTab: () -> Void
    let onCopyURL: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        HStack(spacing: 7) {
            Button(action: onOpen) {
                HStack(spacing: 7) {
                    SiteIconBadge(
                        title: entry.title,
                        domain: entry.domain,
                        favicon: favicon,
                        size: 18,
                        cornerRadius: 4
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.title)
                            .font(.system(size: 12))
                            .foregroundStyle(SafariColors.primaryText)
                            .lineLimit(1)
                        Text("\(entry.domain) · \(Self.timeFormatter.string(from: entry.visitedAt))")
                            .font(.system(size: 10))
                            .foregroundStyle(SafariColors.tertiaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isHovered {
                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(SafariColors.secondaryText)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .help("删除记录")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                .fill(isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
        )
        .onHover { hovering in
            if isHovered != hovering { isHovered = hovering }
        }
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新标签页中打开") { onOpenNewTab() }
            Button("拷贝链接") { onCopyURL() }
            Divider()
            Button("从历史记录中删除", role: .destructive) { onDelete() }
        }
    }
}
