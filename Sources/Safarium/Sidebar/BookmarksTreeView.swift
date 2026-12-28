import SwiftUI

// MARK: - BookmarksTreeView

public struct BookmarksTreeView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState

    @State private var searchQuery: String = ""
    @State private var expandedFolderIds: Set<UUID> = []
    @State private var isAddBookmarkPresented: Bool = false
    @State private var addTargetFolderId: UUID? = nil
    @State private var isAddFolderPresented: Bool = false
    @State private var editingBookmark: BookmarkItem? = nil
    @State private var importFeedbackMessage: String? = nil
    @State private var importFeedbackIsError: Bool = false

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Search & Action Controls
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: SafariSymbols.search)
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.secondaryText)
                    TextField("搜索书签", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(SafariColors.tertiaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(SafariColors.capsuleTrackBackground.opacity(0.75))
                )

                HStack(spacing: 4) {
                    Button {
                        addTargetFolderId = nil
                        isAddBookmarkPresented = true
                    } label: {
                        Label("书签", systemImage: "plus")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(SidebarSmallPillButtonStyle())

                    Button {
                        isAddFolderPresented = true
                    } label: {
                        Label("文件夹", systemImage: "folder.badge.plus")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(SidebarSmallPillButtonStyle())

                    Spacer()

                    Menu {
                        Button("从 Safari 导入书签") {
                            handleImportResult(appState.importSafariBookmarks(), source: "Safari")
                        }
                        Button("从 Google Chrome 导入书签") {
                            handleImportResult(appState.importChromeBookmarks(), source: "Chrome")
                        }
                    } label: {
                        Label("导入", systemImage: "square.and.arrow.down")
                            .font(.system(size: 11))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                if let msg = importFeedbackMessage {
                    HStack(spacing: 6) {
                        Image(systemName: importFeedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(importFeedbackIsError ? .orange : SafariColors.privacyShieldGreen)
                        Text(msg)
                            .font(.system(size: 10.5))
                            .foregroundStyle(SafariColors.primaryText)
                            .lineLimit(3)
                        Spacer(minLength: 2)
                        Button {
                            importFeedbackMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(SafariColors.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(SafariColors.capsuleTrackBackground)
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)

            // Bookmarks List / Tree
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 2) {
                    let filtered = filteredBookmarks(appState.bookmarks, query: searchQuery)
                    if filtered.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: SafariSymbols.bookmarks)
                                .font(.system(size: 22))
                                .foregroundStyle(SafariColors.tertiaryText)
                            Text(searchQuery.isEmpty ? "暂无书签" : "未找到匹配的书签")
                                .font(.system(size: 12))
                                .foregroundStyle(SafariColors.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 36)
                    } else {
                        ForEach(filtered) { item in
                            BookmarkNodeView(
                                item: item,
                                depth: 0,
                                forceExpand: !searchQuery.isEmpty,
                                expandedFolderIds: $expandedFolderIds,
                                appState: appState,
                                windowState: windowState,
                                onEdit: { editingBookmark = $0 },
                                onAddIntoFolder: { folderId in
                                    addTargetFolderId = folderId
                                    isAddBookmarkPresented = true
                                }
                            )
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
        .onAppear {
            // Auto-expand the Favorites folder on first open
            if expandedFolderIds.isEmpty, let firstFolder = appState.bookmarks.first(where: \.isFolder) {
                expandedFolderIds.insert(firstFolder.id)
            }
        }
        .sheet(isPresented: $isAddBookmarkPresented) {
            let active = windowState.activeTab
            BookmarkFormSheet(
                title: "添加书签",
                initialName: active?.isStartPage == false ? (active?.displayTitle ?? "") : "",
                initialURL: active?.isStartPage == false ? (active?.urlString ?? "https://") : "https://",
                isFolder: false
            ) { name, url in
                appState.addBookmark(title: name, urlString: url, toFolderId: addTargetFolderId, isFavorite: false)
            }
        }
        .sheet(isPresented: $isAddFolderPresented) {
            BookmarkFormSheet(title: "新建书签文件夹", initialName: "", initialURL: "", isFolder: true) { name, _ in
                appState.addBookmarkFolder(title: name)
            }
        }
        .sheet(item: $editingBookmark) { item in
            BookmarkFormSheet(
                title: item.isFolder ? "重命名文件夹" : "编辑书签",
                initialName: item.title,
                initialURL: item.urlString,
                isFolder: item.isFolder
            ) { name, url in
                appState.updateBookmark(id: item.id, title: name, urlString: url)
            }
        }
    }

    private func filteredBookmarks(_ items: [BookmarkItem], query: String) -> [BookmarkItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return items }
        var result: [BookmarkItem] = []
        for item in items {
            if item.isFolder {
                let matchingChildren = filteredBookmarks(item.children, query: trimmed)
                if !matchingChildren.isEmpty || item.title.lowercased().contains(trimmed) {
                    var copy = item
                    copy.children = matchingChildren.isEmpty ? item.children : matchingChildren
                    result.append(copy)
                }
            } else if item.title.lowercased().contains(trimmed) || item.urlString.lowercased().contains(trimmed) {
                result.append(item)
            }
        }
        return result
    }

    private func handleImportResult(_ result: BookmarkImportResult, source: String) {
        switch result {
        case let .success(count, folder):
            expandedFolderIds.insert(folder.id)
            importFeedbackIsError = false
            importFeedbackMessage = "已成功从 \(source) 导入 \(count) 个书签。"
        case let .empty(message):
            importFeedbackIsError = false
            importFeedbackMessage = message
        case let .failure(message):
            importFeedbackIsError = true
            importFeedbackMessage = message
        }
    }
}

// MARK: - Recursive Bookmark Node Row

private struct BookmarkNodeView: View {
    let item: BookmarkItem
    let depth: Int
    let forceExpand: Bool
    @Binding var expandedFolderIds: Set<UUID>
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let onEdit: (BookmarkItem) -> Void
    let onAddIntoFolder: (UUID) -> Void

    @State private var isHovered = false

    private var isExpanded: Bool {
        forceExpand || expandedFolderIds.contains(item.id)
    }

    var body: some View {
        if item.isFolder {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Button {
                        withAnimation(SafariAnimation.tabSwitch) {
                            if expandedFolderIds.contains(item.id) {
                                expandedFolderIds.remove(item.id)
                            } else {
                                expandedFolderIds.insert(item.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(SafariColors.secondaryText)
                                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                                .frame(width: 12)

                            Image(systemName: item.title == "个人收藏" ? SafariSymbols.favorites : SafariSymbols.bookmarkFolder)
                                .font(.system(size: 13))
                                .foregroundStyle(item.title == "个人收藏" ? .orange : Color.accentColor)
                                .frame(width: 16)

                            Text(item.title)
                                .font(SafariTypography.sidebarRow)
                                .foregroundStyle(SafariColors.primaryText)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text("\(item.children.count)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(SafariColors.tertiaryText)
                                .monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, CGFloat(depth) * 14 + 6)
                .padding(.trailing, 8)
                .frame(height: SafariMetrics.Sidebar.rowHeight)
                .background(
                    RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                        .fill(isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                )
                .onHover { isHovered = $0 }
                .contextMenu {
                    Button("在此文件夹中添加书签…") { onAddIntoFolder(item.id) }
                    Button("重命名文件夹…") { onEdit(item) }
                    Divider()
                    Button("删除文件夹", role: .destructive) {
                        appState.deleteBookmark(id: item.id)
                    }
                }

                if isExpanded {
                    ForEach(item.children) { child in
                        BookmarkNodeView(
                            item: child,
                            depth: depth + 1,
                            forceExpand: forceExpand,
                            expandedFolderIds: $expandedFolderIds,
                            appState: appState,
                            windowState: windowState,
                            onEdit: onEdit,
                            onAddIntoFolder: onAddIntoFolder
                        )
                    }
                }
            }
        } else {
            HStack(spacing: 7) {
                Button {
                    appState.navigateActiveTab(to: item.urlString, in: windowState)
                } label: {
                    HStack(spacing: 7) {
                        SiteIconBadge(
                            title: item.title,
                            domain: item.displayDomain,
                            favicon: appState.favicon(for: item.urlString),
                            size: 16,
                            cornerRadius: 4
                        )

                        Text(item.title)
                            .font(.system(size: 12.5))
                            .foregroundStyle(SafariColors.primaryText)
                            .lineLimit(1)

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isHovered {
                    Button {
                        appState.deleteBookmark(id: item.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(SafariColors.secondaryText)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.plain)
                    .help("删除书签")
                }
            }
            .padding(.leading, CGFloat(depth) * 14 + 18)
            .padding(.trailing, 8)
            .frame(height: 29)
            .background(
                RoundedRectangle(cornerRadius: SafariMetrics.Sidebar.rowCornerRadius, style: .continuous)
                    .fill(isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
            )
            .onHover { isHovered = $0 }
            .contextMenu {
                Button("打开") { appState.navigateActiveTab(to: item.urlString, in: windowState) }
                Button("在新标签页中打开") {
                    _ = appState.createTab(in: windowState, urlString: item.urlString, select: true)
                }
                Divider()
                Button("编辑书签…") { onEdit(item) }
                Button("删除", role: .destructive) { appState.deleteBookmark(id: item.id) }
            }
        }
    }
}

// MARK: - Helpers

struct SidebarSmallPillButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(SafariColors.primaryText)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        configuration.isPressed
                            ? SafariColors.capsuleHoverBackground.opacity(1.5)
                            : (isHovered ? SafariColors.capsuleHoverBackground : SafariColors.capsuleTrackBackground.opacity(0.6))
                    )
            )
            .onHover { isHovered = $0 }
    }
}

private struct BookmarkFormSheet: View {
    let title: String
    let isFolder: Bool
    let onSave: (_ name: String, _ url: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var url: String

    init(
        title: String,
        initialName: String,
        initialURL: String,
        isFolder: Bool,
        onSave: @escaping (_ name: String, _ url: String) -> Void
    ) {
        self.title = title
        self.isFolder = isFolder
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _url = State(initialValue: initialURL)
    }

    private var canSave: Bool {
        let validName = !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isFolder { return validName }
        return validName && !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 8) {
                Text("名称")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField(isFolder ? "文件夹名称" : "书签标题", text: $name)
                    .textFieldStyle(.roundedBorder)

                if !isFolder {
                    Text("网址")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                    TextField("https://example.com", text: $url)
                        .textFieldStyle(.roundedBorder)
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    onSave(
                        name.trimmingCharacters(in: .whitespacesAndNewlines),
                        url.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}
