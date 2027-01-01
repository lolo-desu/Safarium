import SwiftUI

public struct BookmarksTreeView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    private let onBackToRoot: (() -> Void)?
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    @State private var folderPath: [UUID] = []
    @State private var isShowingTabGroupFavorites = false; @State private var isAddBookmarkPresented = false; @State private var isAddFolderPresented = false; @State private var importFeedbackIsError = false
    @State private var searchQuery = ""
    @State private var addTargetFolderId: UUID?
    @State private var editingBookmark: BookmarkItem?
    @State private var importFeedbackMessage: String?

    public init(appState: AppState, windowState: BrowserWindowState, onBackToRoot: (() -> Void)? = nil) {
        self.appState = appState; self.windowState = windowState; self.onBackToRoot = onBackToRoot
    }

    private var isActiveWindow: Bool { controlActiveState != .inactive }
    private var currentFolder: BookmarkItem? {
        guard let id = folderPath.last, let item = appState.bookmark(for: id), item.isFolder else { return nil }
        return item
    }
    private var headerTitle: String { isShowingTabGroupFavorites ? "标签页组个人收藏" : (currentFolder?.title ?? "书签") }
    private var searchPlaceholder: String {
        isShowingTabGroupFavorites ? "搜索“标签页组个人收藏”" : (currentFolder.map { "搜索“\($0.title)”" } ?? "搜索书签")
    }

    public var body: some View {
        VStack(spacing: 0) {
            bookmarksHeader
            CapsuleSearchField(searchPlaceholder, text: $searchQuery).padding(.horizontal, 13).padding(.top, 15).padding(.bottom, 6)
            if let msg = importFeedbackMessage { importToast(msg) }
            ScrollView(.vertical, showsIndicators: true) {
                let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                if !q.isEmpty { searchResultsContent(query: q) }
                else if isShowingTabGroupFavorites { emptyState("暂无标签页组个人收藏", "你在标签页组中收藏的网站会显示在这里。") }
                else if let folder = currentFolder { folderDetailContent(folder: folder) }
                else { rootFoldersContent }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            .animation(SafariAnimation.sidebarToggle, value: folderPath)
            .animation(SafariAnimation.sidebarToggle, value: isShowingTabGroupFavorites)
        }
        .onAppear { pruneFolderPath() }
        .onChange(of: appState.bookmarks) { _, _ in pruneFolderPath() }
        .sheet(isPresented: $isAddBookmarkPresented) {
            let active = windowState.activeTab, hasURL = active?.isStartPage == false
            BookmarkFormSheet(title: "添加书签", initialName: hasURL ? (active?.displayTitle ?? "") : "", initialURL: hasURL ? (active?.urlString ?? "https://") : "https://", isFolder: false) {
                appState.addBookmark(title: $0, urlString: $1, toFolderId: addTargetFolderId, isFavorite: false)
            }
        }
        .sheet(isPresented: $isAddFolderPresented) {
            BookmarkFormSheet(title: "新建书签文件夹", initialName: "", initialURL: "", isFolder: true) { name, _ in appState.addBookmarkFolder(title: name) }
        }
        .sheet(item: $editingBookmark) { item in
            BookmarkFormSheet(title: item.isFolder ? "重命名文件夹" : "编辑书签", initialName: item.title, initialURL: item.urlString, isFolder: item.isFolder) {
                appState.updateBookmark(id: item.id, title: $0, urlString: $1)
            }
        }
    }

    private func emptyState(_ title: String, _ subtitle: String) -> some View { SidebarListEmptyState(systemImage: SafariSymbols.bookmarks, title: title, subtitle: subtitle, iconSize: 26, topPadding: 48) }

    private func importToast(_ msg: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: importFeedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(importFeedbackIsError ? .orange : SafariColors.privacyShieldGreen)
            Text(msg).font(.system(size: 11)).foregroundStyle(SafariColors.primaryText).lineLimit(2)
            Spacer(minLength: 2)
            Button { importFeedbackMessage = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(SafariColors.secondaryText) }.buttonStyle(.plain)
        }.padding(.horizontal, 10).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))).padding(.horizontal, 13).padding(.top, 8)
    }

    private var bookmarksHeader: some View {
        HStack(spacing: 10) {
            CircularHeaderButton("chevron.left") { navigateBack() }.help(folderPath.isEmpty && !isShowingTabGroupFavorites ? "返回边栏" : "返回上一级")
            Text(headerTitle).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.92 : 0.58)).lineLimit(1)
            Spacer(minLength: 4)
            Menu {
                Button("添加书签…") { addTargetFolderId = currentFolder?.id; isAddBookmarkPresented = true }
                Button("新建文件夹…") { isAddFolderPresented = true }
                if let folder = currentFolder { Divider(); Button("重命名“\(folder.title)”…") { editingBookmark = folder } }
                Divider()
                Button("从 Safari 导入书签") { handleImportResult(appState.importSafariBookmarks(), source: "Safari") }
                Button("从 Google Chrome 导入书签") { handleImportResult(appState.importChromeBookmarks(), source: "Chrome") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.78 : 0.42))
                    .frame(width: 28, height: 28).background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.065))).contentShape(Circle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("更多书签操作")
        }.padding(.horizontal, 12).frame(height: 28)
    }

    private var rootFoldersContent: some View {
        let folders = appState.bookmarks.filter(\.isFolder), topLinks = appState.bookmarks.filter { !$0.isFolder }
        let favorites = folders.first(where: { $0.title == "个人收藏" }), others = folders.filter { $0.id != favorites?.id }
        return VStack(alignment: .leading, spacing: 0) {
            if let fav = favorites { folderRow(fav, symbol: "star.fill", canModify: false, push: false) }
            NativeBookmarkFolderRow(symbol: "square.on.square", title: "标签页组个人收藏", count: 0) {
                withAnimation(SafariAnimation.sidebarToggle) { searchQuery = ""; isShowingTabGroupFavorites = true }
            }
            ForEach(others) { folderRow($0, push: false) }
            if !topLinks.isEmpty { bookmarkRows(topLinks) }
        }.padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 14)
    }

    private func folderDetailContent(folder: BookmarkItem) -> some View {
        let subfolders = folder.children.filter(\.isFolder), bookmarks = folder.children.filter { !$0.isFolder }
        return LazyVStack(alignment: .leading, spacing: 0) {
            if subfolders.isEmpty && bookmarks.isEmpty { emptyState("“\(folder.title)”为空", "点击右上角 ••• 可添加书签或文件夹。") }
            else { ForEach(subfolders) { folderRow($0, push: true) }; bookmarkRows(bookmarks) }
        }.padding(.horizontal, 10).padding(.bottom, 16)
    }
    private func searchResultsContent(query: String) -> some View {
        let matches = flattenMatchingBookmarks(currentFolder?.children ?? appState.bookmarks, query: query.lowercased())
        return LazyVStack(alignment: .leading, spacing: 0) {
            if matches.isEmpty { emptyState("未找到匹配的书签", "尝试输入其他关键词或域名。") } else { bookmarkRows(matches) }
        }.padding(.horizontal, 10).padding(.bottom, 16)
    }

    @ViewBuilder
    private func folderRow(_ folder: BookmarkItem, symbol: String = "folder.fill", canModify: Bool = true, push: Bool) -> some View {
        let open = { withAnimation(SafariAnimation.sidebarToggle) { searchQuery = ""; if push { folderPath.append(folder.id) } else { folderPath = [folder.id] } } }
        NativeBookmarkFolderRow(symbol: symbol, title: folder.title, count: folder.children.count, action: open).contextMenu {
            Button("打开", action: open)
            Button("在此文件夹中添加书签…") { addTargetFolderId = folder.id; isAddBookmarkPresented = true }
            if canModify { Button("重命名文件夹…") { editingBookmark = folder }; Divider(); Button("删除文件夹", role: .destructive) { appState.deleteBookmark(id: folder.id) } }
        }
    }

    private func bookmarkRows(_ items: [BookmarkItem]) -> some View {
        ForEach(items) { item in
            NativeBookmarkDetailRow(item: item, favicon: appState.favicon(for: item.urlString),
                onOpen: { appState.navigateActiveTab(to: item.urlString, in: windowState) },
                onOpenNewTab: { _ = appState.createTab(in: windowState, urlString: item.urlString, select: true) },
                onEdit: { editingBookmark = item }, onDelete: { appState.deleteBookmark(id: item.id) })
        }
    }

    private func pruneFolderPath() { let valid = Array(folderPath.prefix(while: { appState.bookmark(for: $0)?.isFolder == true })); if valid != folderPath { folderPath = valid } }

    private func navigateBack() {
        searchQuery = ""; pruneFolderPath()
        if isShowingTabGroupFavorites { withAnimation(SafariAnimation.sidebarToggle) { isShowingTabGroupFavorites = false } }
        else if !folderPath.isEmpty { withAnimation(SafariAnimation.sidebarToggle) { _ = folderPath.removeLast() } }
        else if let onBackToRoot { onBackToRoot() }
        else { withAnimation(SafariAnimation.sidebarToggle) { windowState.sidebarSection = .tabGroups } }
    }

    private func flattenMatchingBookmarks(_ items: [BookmarkItem], query: String) -> [BookmarkItem] {
        items.flatMap { item -> [BookmarkItem] in
            if item.isFolder { return flattenMatchingBookmarks(item.children, query: query) }
            return (item.title.lowercased().contains(query) || item.urlString.lowercased().contains(query) || item.displayDomain.lowercased().contains(query)) ? [item] : []
        }
    }

    private func handleImportResult(_ result: BookmarkImportResult, source: String) {
        switch result {
        case let .success(count, folder):
            importFeedbackIsError = false; importFeedbackMessage = "已成功从 \(source) 导入 \(count) 个书签。"
            withAnimation(SafariAnimation.sidebarToggle) { isShowingTabGroupFavorites = false; folderPath = [folder.id] }
        case let .empty(m): importFeedbackIsError = false; importFeedbackMessage = m
        case let .failure(m): importFeedbackIsError = true; importFeedbackMessage = m
        }
    }
}

private struct NativeBookmarkFolderRow: View {
    let symbol: String, title: String, count: Int, action: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        let active = controlActiveState != .inactive
        HoverActionRow(cornerRadius: 8, horizontalPadding: 8, height: 32, action: action) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(SafariColors.controlAccent.opacity(colorScheme == .dark ? 0.20 : 0.14))
                    Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(active ? SafariColors.controlAccent : SafariColors.controlAccent.opacity(0.6))
                }.frame(width: 20, height: 20)
                Text(title).font(.system(size: 13)).foregroundStyle(Color.primary.opacity(active ? 0.92 : 0.65)).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 12)).foregroundStyle(SafariColors.secondaryText).monospacedDigit()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(SafariColors.tertiaryText)
            }
        }
    }
}

private struct NativeBookmarkDetailRow: View {
    let item: BookmarkItem, favicon: NSImage?, onOpen: () -> Void, onOpenNewTab: () -> Void, onEdit: () -> Void, onDelete: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    private var domainMonogram: String {
        let d = item.displayDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        return (d.first ?? item.title.first).map { String($0).uppercased() } ?? ""
    }
    var body: some View {
        let active = controlActiveState != .inactive
        HoverActionRow(cornerRadius: 10, horizontalPadding: 7, height: 80, action: onOpen) {
            HStack(spacing: 10) {
                SiteIconBadge(title: item.title, domain: item.displayDomain, favicon: favicon, size: 36, cornerRadius: 8).opacity(active ? 1.0 : 0.78)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.primary.opacity(active ? 0.92 : 0.65)).lineLimit(1)
                    HStack(spacing: 5) {
                        if let favicon { Image(nsImage: favicon).resizable().aspectRatio(contentMode: .fit).frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous)) }
                        else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.primary.opacity(colorScheme == .dark ? 0.28 : 0.42))
                                Text(domainMonogram).font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white)
                            }.frame(width: 14, height: 14)
                        }
                        Text(item.displayDomain).font(.system(size: 12)).foregroundStyle(SafariColors.secondaryText).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
            }
        }.contextMenu {
            Button("打开", action: onOpen); Button("在新标签页中打开", action: onOpenNewTab); Divider()
            Button("编辑书签…", action: onEdit); Button("删除", role: .destructive, action: onDelete)
        }
    }
}

private struct BookmarkFormSheet: View {
    let title: String, isFolder: Bool, onSave: (_ name: String, _ url: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String; @State private var url: String
    init(title: String, initialName: String, initialURL: String, isFolder: Bool, onSave: @escaping (_ name: String, _ url: String) -> Void) {
        self.title = title; self.isFolder = isFolder; self.onSave = onSave; _name = State(initialValue: initialName); _url = State(initialValue: initialURL)
    }
    private var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (isFolder || !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text("名称").font(.system(size: 12)).foregroundStyle(.secondary)
            TextField(isFolder ? "文件夹名称" : "书签标题", text: $name).textFieldStyle(.roundedBorder)
            if !isFolder {
                Text("网址").font(.system(size: 12)).foregroundStyle(.secondary)
                TextField("https://example.com", text: $url).textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer(); Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { onSave(name.trimmingCharacters(in: .whitespacesAndNewlines), url.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }.keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }.padding(20).frame(width: 360)
    }
}
