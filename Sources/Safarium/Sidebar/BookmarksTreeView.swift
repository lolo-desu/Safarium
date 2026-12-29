import SwiftUI

// MARK: - BookmarksTreeView (1:1 Native macOS 26 Tahoe Safari Drill-Down Bookmarks Sidebar)
// Matched pixel-for-pixel to `docs/safari-ref/active/20-sidebar-bookmarks.png` & `21-sidebar-bookmarks-favorites.png`.

public struct BookmarksTreeView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    private let onBackToRoot: (() -> Void)?

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    /// Drill-down folder navigation stack (empty = `书签` root, non-empty = drilled folder like `个人收藏`).
    @State private var folderPath: [UUID] = []
    @State private var isShowingTabGroupFavorites: Bool = false
    @State private var searchQuery: String = ""

    @State private var isAddBookmarkPresented: Bool = false
    @State private var addTargetFolderId: UUID? = nil
    @State private var isAddFolderPresented: Bool = false
    @State private var editingBookmark: BookmarkItem? = nil
    @State private var importFeedbackMessage: String? = nil
    @State private var importFeedbackIsError: Bool = false

    public init(
        appState: AppState,
        windowState: BrowserWindowState,
        onBackToRoot: (() -> Void)? = nil
    ) {
        self.appState = appState
        self.windowState = windowState
        self.onBackToRoot = onBackToRoot
    }

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var currentFolder: BookmarkItem? {
        guard let targetId = folderPath.last else { return nil }
        return findFolder(id: targetId, in: appState.bookmarks)
    }

    private var headerTitle: String {
        if isShowingTabGroupFavorites {
            return "标签页组个人收藏"
        }
        return currentFolder?.title ?? "书签"
    }

    private var searchPlaceholder: String {
        if isShowingTabGroupFavorites {
            return "搜索“标签页组个人收藏”"
        }
        if let folder = currentFolder {
            return "搜索“\(folder.title)”"
        }
        return "搜索书签"
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 1. Native macOS 26 Header (`y = 52..80pt`, h = 28pt): circular `<` + title + circular `•••`
            bookmarksHeader

            // 2. Native Capsule Search Pill (`y = 95..122pt`, h = 28pt + 6pt clean bottom margin before scroll clip)
            searchFieldPill
                .padding(.horizontal, 13)
                .padding(.top, 15)
                .padding(.bottom, 6)

            // Optional brief import toast banner (auto-dismissible)
            if let msg = importFeedbackMessage {
                HStack(spacing: 6) {
                    Image(systemName: importFeedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(importFeedbackIsError ? .orange : SafariColors.privacyShieldGreen)
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.primaryText)
                        .lineLimit(2)
                    Spacer(minLength: 2)
                    Button {
                        importFeedbackMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(SafariColors.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                )
                .padding(.horizontal, 13)
                .padding(.top, 8)
            }

            // 3. Content List (Root folders OR Drilled-in 80pt native cards OR Search results)
            ScrollView(.vertical, showsIndicators: true) {
                let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

                if !trimmedQuery.isEmpty {
                    searchResultsContent(query: trimmedQuery)
                } else if isShowingTabGroupFavorites {
                    tabGroupFavoritesContent
                } else if let folder = currentFolder {
                    folderDetailContent(folder: folder)
                } else {
                    rootFoldersContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(SafariAnimation.sidebarToggle, value: folderPath)
            .animation(SafariAnimation.sidebarToggle, value: isShowingTabGroupFavorites)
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

    // MARK: - Native Header (`20-sidebar-bookmarks.png`: y=52..80pt, 28×28 circular `<` & `•••`)

    private var bookmarksHeader: some View {
        let circleFill = Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065)
        let iconInk = Color.primary.opacity(isActiveWindow ? 0.78 : 0.42)

        return HStack(spacing: 10) {
            Button {
                navigateBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(iconInk)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(circleFill))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(folderPath.isEmpty && !isShowingTabGroupFavorites ? "返回边栏" : "返回上一级")

            Text(headerTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.92 : 0.58))
                .lineLimit(1)

            Spacer(minLength: 4)

            Menu {
                Button("添加书签…") {
                    addTargetFolderId = currentFolder?.id
                    isAddBookmarkPresented = true
                }
                Button("新建文件夹…") {
                    isAddFolderPresented = true
                }
                if let folder = currentFolder {
                    Divider()
                    Button("重命名“\(folder.title)”…") {
                        editingBookmark = folder
                    }
                }
                Divider()
                Button("从 Safari 导入书签") {
                    handleImportResult(appState.importSafariBookmarks(), source: "Safari")
                }
                Button("从 Google Chrome 导入书签") {
                    handleImportResult(appState.importChromeBookmarks(), source: "Chrome")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(iconInk)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(circleFill))
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("更多书签操作")
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
    }

    // MARK: - Native Capsule Search Pill (`20-sidebar-bookmarks.png`: y=95..122pt, h=28pt)

    private var searchFieldPill: some View {
        HStack(spacing: 6) {
            Image(systemName: SafariSymbols.search)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(SafariColors.secondaryText)

            TextField(searchPlaceholder, text: $searchQuery)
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
    }

    // MARK: - Root Level (`20-sidebar-bookmarks.png`: 32pt drill-down folder rows starting at y=143pt)

    private var rootFoldersContent: some View {
        let folders = appState.bookmarks.filter(\.isFolder)
        let topLevelLinks = appState.bookmarks.filter { !$0.isFolder }
        let favoritesFolder = folders.first(where: { $0.title == "个人收藏" })
        let otherFolders = folders.filter { $0.id != favoritesFolder?.id }

        return VStack(alignment: .leading, spacing: 0) {
            // 1. "个人收藏" folder row (exact match to `20-sidebar-bookmarks.png` Row 1: y=143..175, cy=159pt)
            if let fav = favoritesFolder {
                NativeBookmarkFolderRow(
                    symbol: "star.fill",
                    title: fav.title,
                    count: fav.children.count
                ) {
                    withAnimation(SafariAnimation.sidebarToggle) {
                        searchQuery = ""
                        folderPath = [fav.id]
                    }
                }
                .contextMenu {
                    Button("打开") { folderPath = [fav.id] }
                    Button("在此文件夹中添加书签…") {
                        addTargetFolderId = fav.id
                        isAddBookmarkPresented = true
                    }
                }
            }

            // 2. "标签页组个人收藏" native row (exact match to `20-sidebar-bookmarks.png` Row 2: y=175..207, cy=191pt)
            NativeBookmarkFolderRow(
                symbol: "square.on.square",
                title: "标签页组个人收藏",
                count: 0
            ) {
                withAnimation(SafariAnimation.sidebarToggle) {
                    searchQuery = ""
                    isShowingTabGroupFavorites = true
                }
            }

            // 3. Any additional user folders (same native 32pt drill-down style)
            ForEach(otherFolders) { folder in
                NativeBookmarkFolderRow(
                    symbol: "folder.fill",
                    title: folder.title,
                    count: folder.children.count
                ) {
                    withAnimation(SafariAnimation.sidebarToggle) {
                        searchQuery = ""
                        folderPath = [folder.id]
                    }
                }
                .contextMenu {
                    Button("打开") { folderPath = [folder.id] }
                    Button("在此文件夹中添加书签…") {
                        addTargetFolderId = folder.id
                        isAddBookmarkPresented = true
                    }
                    Button("重命名文件夹…") { editingBookmark = folder }
                    Divider()
                    Button("删除文件夹", role: .destructive) {
                        appState.deleteBookmark(id: folder.id)
                    }
                }
            }

            // 4. Any loose top-level bookmarks (if present)
            if !topLevelLinks.isEmpty {
                ForEach(topLevelLinks) { item in
                    NativeBookmarkDetailRow(
                        item: item,
                        favicon: appState.favicon(for: item.urlString),
                        onOpen: { appState.navigateActiveTab(to: item.urlString, in: windowState) },
                        onOpenNewTab: { _ = appState.createTab(in: windowState, urlString: item.urlString, select: true) },
                        onEdit: { editingBookmark = item },
                        onDelete: { appState.deleteBookmark(id: item.id) }
                    )
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .padding(.bottom, 14)
    }

    // MARK: - Folder Detail Level (`21-sidebar-bookmarks-favorites.png`: 80pt generous cards!)

    private func folderDetailContent(folder: BookmarkItem) -> some View {
        let subfolders = folder.children.filter(\.isFolder)
        let bookmarks = folder.children.filter { !$0.isFolder }

        return LazyVStack(alignment: .leading, spacing: 0) {
            if subfolders.isEmpty && bookmarks.isEmpty {
                emptyBookmarksState(title: "“\(folder.title)”为空", subtitle: "点击右上角 ••• 可添加书签或文件夹。")
            } else {
                ForEach(subfolders) { sub in
                    NativeBookmarkFolderRow(
                        symbol: "folder.fill",
                        title: sub.title,
                        count: sub.children.count
                    ) {
                        withAnimation(SafariAnimation.sidebarToggle) {
                            searchQuery = ""
                            folderPath.append(sub.id)
                        }
                    }
                    .contextMenu {
                        Button("打开") { folderPath.append(sub.id) }
                        Button("在此文件夹中添加书签…") {
                            addTargetFolderId = sub.id
                            isAddBookmarkPresented = true
                        }
                        Button("重命名文件夹…") { editingBookmark = sub }
                        Divider()
                        Button("删除文件夹", role: .destructive) {
                            appState.deleteBookmark(id: sub.id)
                        }
                    }
                }

                ForEach(bookmarks) { item in
                    NativeBookmarkDetailRow(
                        item: item,
                        favicon: appState.favicon(for: item.urlString),
                        onOpen: { appState.navigateActiveTab(to: item.urlString, in: windowState) },
                        onOpenNewTab: { _ = appState.createTab(in: windowState, urlString: item.urlString, select: true) },
                        onEdit: { editingBookmark = item },
                        onDelete: { appState.deleteBookmark(id: item.id) }
                    )
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 0)
        .padding(.bottom, 16)
    }

    // MARK: - Tab Group Favorites Empty State

    private var tabGroupFavoritesContent: some View {
        emptyBookmarksState(
            title: "暂无标签页组个人收藏",
            subtitle: "你在标签页组中收藏的网站会显示在这里。"
        )
    }

    // MARK: - Recursive Search Results (using native 80pt bookmark cards)

    private func searchResultsContent(query: String) -> some View {
        let scope = currentFolder?.children ?? appState.bookmarks
        let matches = flattenMatchingBookmarks(scope, query: query.lowercased())

        return LazyVStack(alignment: .leading, spacing: 0) {
            if matches.isEmpty {
                emptyBookmarksState(title: "未找到匹配的书签", subtitle: "尝试输入其他关键词或域名。")
            } else {
                ForEach(matches) { item in
                    NativeBookmarkDetailRow(
                        item: item,
                        favicon: appState.favicon(for: item.urlString),
                        onOpen: { appState.navigateActiveTab(to: item.urlString, in: windowState) },
                        onOpenNewTab: { _ = appState.createTab(in: windowState, urlString: item.urlString, select: true) },
                        onEdit: { editingBookmark = item },
                        onDelete: { appState.deleteBookmark(id: item.id) }
                    )
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 0)
        .padding(.bottom, 16)
    }

    private func emptyBookmarksState(title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: SafariSymbols.bookmarks)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(SafariColors.tertiaryText)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(SafariColors.secondaryText)
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(SafariColors.tertiaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
    }

    // MARK: - Navigation & Tree Helpers

    private func navigateBack() {
        searchQuery = ""
        if isShowingTabGroupFavorites {
            withAnimation(SafariAnimation.sidebarToggle) {
                isShowingTabGroupFavorites = false
            }
            return
        }
        if !folderPath.isEmpty {
            withAnimation(SafariAnimation.sidebarToggle) {
                _ = folderPath.removeLast()
            }
            return
        }
        if let onBackToRoot {
            onBackToRoot()
        } else {
            withAnimation(SafariAnimation.sidebarToggle) {
                windowState.sidebarSection = .tabGroups
            }
        }
    }

    private func findFolder(id: UUID, in items: [BookmarkItem]) -> BookmarkItem? {
        for item in items where item.isFolder {
            if item.id == id { return item }
            if let found = findFolder(id: id, in: item.children) {
                return found
            }
        }
        return nil
    }

    private func flattenMatchingBookmarks(_ items: [BookmarkItem], query: String) -> [BookmarkItem] {
        var result: [BookmarkItem] = []
        for item in items {
            if item.isFolder {
                result.append(contentsOf: flattenMatchingBookmarks(item.children, query: query))
            } else if item.title.lowercased().contains(query)
                || item.urlString.lowercased().contains(query)
                || item.displayDomain.lowercased().contains(query)
            {
                result.append(item)
            }
        }
        return result
    }

    private func handleImportResult(_ result: BookmarkImportResult, source: String) {
        switch result {
        case let .success(count, folder):
            importFeedbackIsError = false
            importFeedbackMessage = "已成功从 \(source) 导入 \(count) 个书签。"
            withAnimation(SafariAnimation.sidebarToggle) {
                isShowingTabGroupFavorites = false
                folderPath = [folder.id]
            }
        case let .empty(message):
            importFeedbackIsError = false
            importFeedbackMessage = message
        case let .failure(message):
            importFeedbackIsError = true
            importFeedbackMessage = message
        }
    }
}

// MARK: - Native macOS 26 Folder Drill-Down Row (`20-sidebar-bookmarks.png`: h=32pt)

private struct NativeBookmarkFolderRow: View {
    let symbol: String
    let title: String
    let count: Int
    let action: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(SafariColors.controlAccent.opacity(colorScheme == .dark ? 0.20 : 0.14))
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isActiveWindow ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.6))
                }
                .frame(width: 20, height: 20)

                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.92 : 0.65))
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("\(count)")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(SafariColors.secondaryText)
                    .monospacedDigit()

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(SafariColors.tertiaryText)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .animation(SafariAnimation.hover, value: isHovered)
        .onHover { hovering in
            if isHovered != hovering { isHovered = hovering }
        }
    }
}

// MARK: - Native macOS 26 Bookmark Item Row (`21-sidebar-bookmarks-favorites.png`: h=80pt)

private struct NativeBookmarkDetailRow: View {
    let item: BookmarkItem
    let favicon: NSImage?
    let onOpen: () -> Void
    let onOpenNewTab: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var domainMonogram: String {
        let domain = item.displayDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ch = domain.first {
            return String(ch).uppercased()
        }
        return String(item.title.prefix(1)).uppercased()
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                // Large 36×36pt rounded-square icon (`21-sidebar-bookmarks-favorites.png`: x=24, r=8pt)
                SiteIconBadge(
                    title: item.title,
                    domain: item.displayDomain,
                    favicon: favicon,
                    size: 36,
                    cornerRadius: 8
                )
                .opacity(isActiveWindow ? 1.0 : 0.78)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.92 : 0.65))
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        // Mini 14×14pt favicon / gray letter badge matching `21-sidebar-bookmarks-favorites.png`
                        if let favicon {
                            Image(nsImage: favicon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 14, height: 14)
                                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.42))
                                Text(domainMonogram)
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 14, height: 14)
                        }

                        Text(item.displayDomain)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(SafariColors.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 80)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .animation(SafariAnimation.hover, value: isHovered)
        .onHover { hovering in
            if isHovered != hovering { isHovered = hovering }
        }
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新标签页中打开") { onOpenNewTab() }
            Divider()
            Button("编辑书签…") { onEdit() }
            Button("删除", role: .destructive) { onDelete() }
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
            .onHover { hovering in
                if isHovered != hovering { isHovered = hovering }
            }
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
