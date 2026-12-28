import AppKit
import SwiftUI

// MARK: - StartPageView (Pixel-Matched to Native macOS 26 Tahoe Safari Start Page)

public struct StartPageView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @ObservedObject var settingsStore: SettingsStore

    @State private var isCustomizePopoverPresented = false
    @State private var isAddFavoriteSheetPresented = false
    @State private var editingFavorite: BookmarkItem? = nil
    @State private var isPrivacyDetailsSheetPresented = false
    @State private var showAllFavorites = false
    @State private var isFavoritesHeaderHovered = false

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
        self.settingsStore = appState.settingsStore
    }

    private var hasCustomWallpaper: Bool {
        settingsStore.startPageConfig.showBackgroundImage && settingsStore.startPageConfig.backgroundPreset != .minimalSystem
    }

    private var chromeHeaderHeight: CGFloat {
        let showSeparate = settingsStore.settings.tabBarLayout == .separate
            && (settingsStore.settings.alwaysShowTabBar || windowState.visibleTabs.count > 1)
        return showSeparate
            ? (SafariMetrics.Toolbar.height + SafariMetrics.TabBar.separateTotalHeight)
            : SafariMetrics.Toolbar.height
    }

    /// Measured directly from native macOS 26 Safari `01-startpage-light.png`:
    /// '个人收藏' starts at y = 119.5pt (52pt toolbar + 64pt top clearance = 116pt).
    private var topChromeClearance: CGFloat {
        chromeHeaderHeight + SafariMetrics.StartPage.topPadding
    }

    /// Exact measured Privacy Report card surface from `01-startpage-light.png` & `02-startpage-dark.png`:
    /// Light: #F9F9F9 (249,249,249), Dark: #575757 (87,87,87) — or translucent when custom wallpaper is active.
    private var privacyOuterFill: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if hasCustomWallpaper {
                return isDark
                    ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.14)
                    : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.74)
            }
            return isDark
                ? NSColor(srgbRed: 87.0 / 255.0, green: 87.0 / 255.0, blue: 87.0 / 255.0, alpha: 1.0)
                : NSColor(srgbRed: 249.0 / 255.0, green: 249.0 / 255.0, blue: 249.0 / 255.0, alpha: 1.0)
        })
    }

    /// Exact measured Privacy Report inner sub-card surface:
    /// Light: #F2F2F2 (242,242,242), Dark: #000000 (0,0,0).
    private var privacyInnerFill: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if hasCustomWallpaper {
                return isDark
                    ? NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.62)
                    : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 0.86)
            }
            return isDark
                ? NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
                : NSColor(srgbRed: 242.0 / 255.0, green: 242.0 / 255.0, blue: 242.0 / 255.0, alpha: 1.0)
        })
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // Layer 1: Full-bleed background (native #EAEAEA / #313031 or chosen wallpaper)
            StartPageBackgroundView(config: settingsStore.startPageConfig)

            // Layer 2: Centered 728pt Safari 26 Start Page content
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: SafariMetrics.StartPage.sectionSpacing) {
                    if windowState.isPrivate {
                        privateBrowsingHeader
                    }

                    ForEach(settingsStore.startPageConfig.visibleOrderedSections) { section in
                        sectionView(for: section)
                    }

                    if settingsStore.startPageConfig.visibleOrderedSections.isEmpty {
                        emptyStartPageHint
                    }
                }
                .frame(width: SafariMetrics.StartPage.maxContentWidth, alignment: .leading)
                .padding(.horizontal, SafariMetrics.StartPage.horizontalPadding)
                .padding(.top, topChromeClearance)
                .padding(.bottom, SafariMetrics.StartPage.bottomPadding)
                .frame(maxWidth: .infinity)
            }
            .contentMargins(.top, chromeHeaderHeight, for: .scrollIndicators)

            // Layer 3: Bottom-right native Safari 26 "编辑" pill button (56×24pt, inset 19pt)
            editStartPageButton
                .padding(.trailing, SafariMetrics.StartPage.editButtonInset)
                .padding(.bottom, SafariMetrics.StartPage.editButtonInset)
        }
        .sheet(isPresented: $isAddFavoriteSheetPresented) {
            FavoriteEditorSheet(
                mode: .add,
                initialTitle: "",
                initialURL: "https://",
                initialColorHex: "#007AFF"
            ) { title, url, colorHex in
                appState.addFavorite(title: title, urlString: url, iconColorHex: colorHex)
            }
        }
        .sheet(item: $editingFavorite) { item in
            FavoriteEditorSheet(
                mode: .edit,
                initialTitle: item.title,
                initialURL: item.urlString,
                initialColorHex: item.iconColorHex ?? "#007AFF"
            ) { title, url, _ in
                appState.updateBookmark(id: item.id, title: title, urlString: url)
            }
        }
        .sheet(isPresented: $isPrivacyDetailsSheetPresented) {
            PrivacyReportDetailSheet(appState: appState, settingsStore: settingsStore)
        }
    }

    // MARK: - Private Browsing Banner

    private var privateBrowsingHeader: some View {
        HStack(spacing: 14) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 24))
                .foregroundStyle(.purple)
            VStack(alignment: .leading, spacing: 3) {
                Text("已启用无痕浏览")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(SafariColors.primaryText)
                Text("Safarium 不会记录你访问过的网页、搜索历史记录或自动填充信息。")
                    .font(SafariTypography.popoverBody)
                    .foregroundStyle(SafariColors.secondaryText)
            }
            Spacer()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous)
                .fill(privacyOuterFill)
        )
    }

    // MARK: - Section Router

    @ViewBuilder
    private func sectionView(for section: StartPageSectionKind) -> some View {
        switch section {
        case .favorites:
            favoritesSection
        case .frequentlyVisited:
            if !appState.frequentlyVisitedSites.isEmpty {
                frequentlyVisitedSection
            }
        case .privacyReport:
            privacyReportSection
        case .readingList:
            if !appState.readingList.isEmpty {
                readingListSection
            }
        case .recentlyClosed:
            if !appState.recentlyClosedTabs.isEmpty {
                recentlyClosedSection
            }
        }
    }

    // MARK: - 1. 个人收藏 (Favorites — Exact 8-Column 72×72pt Squircle Grid)

    private var favoritesSection: some View {
        let allFavorites = appState.favoriteBookmarks
        let maxCompactCount = 16 // 2 full rows of 8 matching native Safari 26
        let displayed = showAllFavorites ? allFavorites : Array(allFavorites.prefix(maxCompactCount))

        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 8) {
                Text("个人收藏")
                    .font(SafariTypography.startPageSectionTitle)
                    .foregroundStyle(SafariColors.primaryText)

                Button {
                    isAddFavoriteSheetPresented = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SafariColors.secondaryText)
                        .frame(width: 20, height: 20)
                        .background(
                            Circle().fill(isFavoritesHeaderHovered ? SafariColors.capsuleHoverBackground : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .opacity(isFavoritesHeaderHovered || allFavorites.isEmpty ? 1.0 : 0.0)
                .help("添加个人收藏")

                Spacer()

                if allFavorites.count > maxCompactCount {
                    Button(showAllFavorites ? "收起" : "全部显示") {
                        withAnimation(SafariAnimation.tabSwitch) {
                            showAllFavorites.toggle()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(SafariTypography.startPageAction)
                    .foregroundStyle(SafariColors.secondaryText)
                }
            }
            .onHover { isFavoritesHeaderHovered = $0 }

            let columns = Array(
                repeating: GridItem(
                    .fixed(SafariMetrics.StartPage.favoriteTileWidth),
                    spacing: SafariMetrics.StartPage.favoriteColumnSpacing,
                    alignment: .top
                ),
                count: SafariMetrics.StartPage.favoriteMaxColumns
            )

            LazyVGrid(columns: columns, alignment: .leading, spacing: SafariMetrics.StartPage.favoriteRowSpacing) {
                ForEach(displayed) { bookmark in
                    FavoriteTileView(
                        bookmark: bookmark,
                        favicon: appState.favicon(for: bookmark.urlString),
                        onOpen: {
                            appState.navigateActiveTab(to: bookmark.urlString, in: windowState)
                        },
                        onOpenInNewTab: {
                            _ = appState.createTab(in: windowState, urlString: bookmark.urlString, select: true)
                        },
                        onEdit: {
                            editingFavorite = bookmark
                        },
                        onDelete: {
                            withAnimation(SafariAnimation.tabSwitch) {
                                appState.deleteBookmark(id: bookmark.id)
                            }
                        }
                    )
                }
            }
            .contextMenu {
                Button("添加个人收藏…") {
                    isAddFavoriteSheetPresented = true
                }
            }
        }
    }

    // MARK: - 2. 经常访问 (Frequently Visited)

    private var frequentlyVisitedSection: some View {
        let frequent = appState.frequentlyVisitedSites

        return VStack(alignment: .leading, spacing: SafariMetrics.StartPage.sectionHeaderBottomSpacing) {
            Text("经常访问")
                .font(SafariTypography.startPageSectionTitle)
                .foregroundStyle(SafariColors.primaryText)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4),
                spacing: 14
            ) {
                ForEach(frequent) { entry in
                    FrequentlyVisitedCard(
                        entry: entry,
                        favicon: appState.favicon(for: entry.urlString),
                        cardFill: privacyOuterFill,
                        onOpen: {
                            appState.navigateActiveTab(to: entry.urlString, in: windowState)
                        },
                        onOpenNewTab: {
                            _ = appState.createTab(in: windowState, urlString: entry.urlString, select: true)
                        },
                        onRemove: {
                            withAnimation(SafariAnimation.tabSwitch) {
                                appState.deleteHistoryEntry(id: entry.id)
                            }
                        }
                    )
                }
            }
        }
    }

    // MARK: - 3. 隐私报告 (Privacy Report — Pixel-Matched 728×278pt Card)

    private var privacyReportSection: some View {
        let stats = appState.privacyStats
        let blockedCount = stats.totalTrackersBlocked
        let uniqueTrackerDomains = stats.blockedByDomain.count
        let topDomain = stats.topBlockedDomains.first
        let visitedSitesCount = max(Set(appState.history.map(\.domain)).count, 1)
        let sitesContactedPercent = blockedCount == 0
            ? 0
            : min(100, Int(round(Double(min(uniqueTrackerDomains, visitedSitesCount)) / Double(visitedSitesCount) * 100.0)))

        return VStack(alignment: .leading, spacing: SafariMetrics.StartPage.sectionHeaderBottomSpacing) {
            Text("隐私报告")
                .font(SafariTypography.startPageSectionTitle)
                .foregroundStyle(SafariColors.primaryText)

            HStack(alignment: .top, spacing: 24) {
                // Left summary column (matches native Safari 26 shield + summary + blue "更多内容")
                VStack(alignment: .leading, spacing: 14) {
                    // Pixel-clean split two-tone green/white shield matching native Safari 26
                    Image(systemName: "shield.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(
                            LinearGradient(
                                stops: [
                                    .init(color: Color(red: 0.20, green: 0.80, blue: 0.34), location: 0.0),
                                    .init(color: Color(red: 0.16, green: 0.74, blue: 0.30), location: 0.498),
                                    .init(color: Color(red: 0.96, green: 0.97, blue: 0.98), location: 0.502),
                                    .init(color: Color(red: 0.86, green: 0.88, blue: 0.90), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                        .frame(width: 44, height: 46, alignment: .leading)
                        .padding(.top, 8)
                        .padding(.leading, 14)

                    Text(
                        settingsStore.settings.blockTrackersAndAds
                            ? "Safarium 浏览器会阻止追踪器剖析你的信息。"
                            : "跨站追踪器拦截当前已关闭，可在隐私设置中重新开启。"
                    )
                    .font(SafariTypography.privacyBody)
                    .foregroundStyle(SafariColors.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 14)

                    Spacer(minLength: 12)

                    Button("更多内容") {
                        isPrivacyDetailsSheetPresented = true
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.accentColor)
                    .padding(.leading, 14)
                    .padding(.bottom, 4)
                }
                .frame(width: 268, alignment: .leading)

                // Right metrics column ("过去 30 天" + 2 side-by-side cards + 1 bottom top-tracker card)
                VStack(alignment: .leading, spacing: 12) {
                    Text("过去 30 天")
                        .font(SafariTypography.privacyMetricCaption)
                        .foregroundStyle(SafariColors.secondaryText)
                        .padding(.leading, 4)

                    HStack(spacing: 12) {
                        privacyMetricSubCard(
                            caption: "被阻止剖析你信息的追踪器",
                            value: "\(blockedCount)"
                        )

                        privacyMetricSubCard(
                            caption: "联系过追踪器的网站",
                            value: blockedCount > 0 ? "\(sitesContactedPercent)%" : "0%"
                        )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("最常联系的追踪器")
                            .font(SafariTypography.privacyMetricCaption)
                            .foregroundStyle(SafariColors.secondaryText)

                        if let top = topDomain {
                            Text("已阻止 \(top.domain) 共 \(top.count) 次跨站剖析你的信息")
                                .font(SafariTypography.privacyHighlight)
                                .foregroundStyle(SafariColors.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("暂未拦截到追踪器，浏览网页时将由内置拦截引擎实时统计。")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(SafariColors.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                    .padding(SafariMetrics.StartPage.privacySubCardPadding)
                    .background(
                        RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacySubCardCornerRadius, style: .continuous)
                            .fill(privacyInnerFill)
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .padding(SafariMetrics.StartPage.privacyCardPadding)
            .frame(minHeight: 274)
            .background(
                RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous)
                    .fill(privacyOuterFill)
            )
            .background {
                if hasCustomWallpaper {
                    RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                }
            }
        }
    }

    private func privacyMetricSubCard(caption: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(caption)
                .font(SafariTypography.privacyMetricCaption)
                .foregroundStyle(SafariColors.secondaryText)
                .lineLimit(2)
                .frame(height: 28, alignment: .topLeading)

            Text(value)
                .font(SafariTypography.privacyMetricValue)
                .foregroundStyle(SafariColors.primaryText)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .padding(SafariMetrics.StartPage.privacySubCardPadding)
        .background(
            RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacySubCardCornerRadius, style: .continuous)
                .fill(privacyInnerFill)
        )
    }

    // MARK: - 4. 阅读列表 (Reading List)

    private var readingListSection: some View {
        let items = Array(appState.readingList.prefix(4))

        return VStack(alignment: .leading, spacing: SafariMetrics.StartPage.sectionHeaderBottomSpacing) {
            HStack(alignment: .firstTextBaseline) {
                Text("阅读列表")
                    .font(SafariTypography.startPageSectionTitle)
                    .foregroundStyle(SafariColors.primaryText)

                Spacer()

                Button("在边栏中查看") {
                    withAnimation(SafariAnimation.sidebarToggle) {
                        windowState.sidebarSection = .readingList
                        windowState.isSidebarVisible = true
                    }
                }
                .buttonStyle(.plain)
                .font(SafariTypography.startPageAction)
                .foregroundStyle(SafariColors.secondaryText)
            }

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                spacing: 14
            ) {
                ForEach(items) { item in
                    StartPageReadingListCard(
                        item: item,
                        favicon: appState.favicon(for: item.urlString),
                        cardFill: privacyOuterFill,
                        onOpen: {
                            appState.navigateActiveTab(to: item.urlString, in: windowState)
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
                }
            }
        }
    }

    // MARK: - 5. 最近关闭的标签页 (Recently Closed)

    private var recentlyClosedSection: some View {
        let closed = Array(appState.recentlyClosedTabs.prefix(6))

        return VStack(alignment: .leading, spacing: SafariMetrics.StartPage.sectionHeaderBottomSpacing) {
            Text("最近关闭的标签页")
                .font(SafariTypography.startPageSectionTitle)
                .foregroundStyle(SafariColors.primaryText)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 10
            ) {
                ForEach(closed) { record in
                    RecentlyClosedRowCard(
                        record: record,
                        favicon: appState.favicon(for: record.urlString),
                        cardFill: privacyOuterFill
                    ) {
                        appState.reopenClosedTab(record, in: windowState)
                    }
                }
            }
        }
    }

    // MARK: - Empty State & Bottom-Right "编辑" Pill (56×24pt, inset 19pt)

    private var emptyStartPageHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 28))
                .foregroundStyle(SafariColors.secondaryText)
            Text("点击右下角“编辑”以启用起始页版块")
                .font(SafariTypography.popoverTitle)
                .foregroundStyle(SafariColors.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    private var editStartPageButton: some View {
        Button {
            isCustomizePopoverPresented.toggle()
        } label: {
            Text("编辑")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(SafariColors.primaryText)
                .frame(
                    width: SafariMetrics.StartPage.editButtonWidth,
                    height: SafariMetrics.StartPage.editButtonHeight
                )
                .safariGlass(
                    .regular,
                    in: Capsule(),
                    interactive: true,
                    intensity: settingsStore.settings.glassTranslucencyIntensity
                )
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isCustomizePopoverPresented, arrowEdge: .top) {
            StartPageCustomizePopover(settingsStore: settingsStore)
        }
    }
}

// MARK: - Favorite Squircle Tile (72×72pt, r = 16pt)

private struct FavoriteTileView: View {
    let bookmark: BookmarkItem
    let favicon: NSImage?
    let onOpen: () -> Void
    let onOpenInNewTab: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var tileBaseColor: Color {
        StartPageColorHelper.color(fromHex: bookmark.iconColorHex)
            ?? StartPageColorHelper.deterministicColor(for: bookmark.displayDomain)
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Button(action: onOpen) {
                    ZStack {
                        RoundedRectangle(
                            cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius,
                            style: .continuous
                        )
                        .fill(tileBaseColor)

                        if let favicon {
                            Image(nsImage: favicon)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
                            Text(bookmark.monogram)
                                .font(SafariTypography.favoriteMonogram)
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(
                        width: SafariMetrics.StartPage.favoriteIconSize,
                        height: SafariMetrics.StartPage.favoriteIconSize
                    )
                    .shadow(
                        color: .black.opacity(isHovered ? 0.22 : 0.10),
                        radius: isHovered ? 8 : 3,
                        x: 0,
                        y: isHovered ? 4 : 1.5
                    )
                }
                .buttonStyle(.plain)

                if isHovered {
                    HStack(spacing: 3) {
                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 17, height: 17)
                                .background(.ultraThickMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("编辑")

                        Button(action: onDelete) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 17, height: 17)
                                .background(.ultraThickMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("删除")
                    }
                    .padding(4)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }
            .scaleEffect(isHovered ? 1.025 : 1.0)
            .animation(SafariAnimation.hover, value: isHovered)

            Text(bookmark.title)
                .font(SafariTypography.favoriteLabel)
                .foregroundStyle(SafariColors.primaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(width: SafariMetrics.StartPage.favoriteTileWidth, alignment: .top)
        }
        .frame(
            width: SafariMetrics.StartPage.favoriteTileWidth,
            height: SafariMetrics.StartPage.favoriteTileTotalHeight,
            alignment: .top
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新标签页中打开") { onOpenInNewTab() }
            Divider()
            Button("编辑个人收藏…") { onEdit() }
            Button("删除", role: .destructive) { onDelete() }
        }
    }
}

// MARK: - Frequently Visited Card

private struct FrequentlyVisitedCard: View {
    let entry: HistoryEntry
    let favicon: NSImage?
    let cardFill: Color
    let onOpen: () -> Void
    let onOpenNewTab: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SiteIconBadge(
                        title: entry.title,
                        domain: entry.domain,
                        favicon: favicon,
                        size: 28,
                        cornerRadius: 7
                    )

                    Spacer()

                    if isHovered {
                        Button(action: onRemove) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(SafariColors.secondaryText)
                                .frame(width: 18, height: 18)
                                .background(SafariColors.capsuleHoverBackground, in: Circle())
                        }
                        .buttonStyle(.plain)
                    } else if entry.visitCount > 1 {
                        Text("\(entry.visitCount) 次")
                            .font(SafariTypography.badge)
                            .foregroundStyle(SafariColors.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(SafariColors.capsuleTrackBackground, in: Capsule())
                    }
                }

                Text(entry.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SafariColors.primaryText)
                    .lineLimit(1)

                Text(entry.domain)
                    .font(.system(size: 11))
                    .foregroundStyle(SafariColors.secondaryText)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardFill)
            )
            .scaleEffect(isHovered ? 1.015 : 1.0)
            .animation(SafariAnimation.hover, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新标签页中打开") { onOpenNewTab() }
            Divider()
            Button("删除记录", role: .destructive) { onRemove() }
        }
    }
}

// MARK: - Reading List Preview Card

private struct StartPageReadingListCard: View {
    let item: ReadingListItem
    let favicon: NSImage?
    let cardFill: Color
    let onOpen: () -> Void
    let onToggleRead: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                SiteIconBadge(
                    title: item.title,
                    domain: item.domain,
                    favicon: favicon,
                    size: 36,
                    cornerRadius: 9
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if !item.isRead {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 6, height: 6)
                        }
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(SafariColors.primaryText)
                            .lineLimit(1)
                    }

                    if !item.summary.isEmpty {
                        Text(item.summary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(SafariColors.secondaryText)
                            .lineLimit(2)
                    }

                    Text(item.domain)
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.tertiaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardFill)
            )
            .scaleEffect(isHovered ? 1.01 : 1.0)
            .animation(SafariAnimation.hover, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("打开") { onOpen() }
            Button(item.isRead ? "标为未读" : "标为已读") { onToggleRead() }
            Divider()
            Button("从阅读列表中移除", role: .destructive) { onRemove() }
        }
    }
}

// MARK: - Recently Closed Card

private struct RecentlyClosedRowCard: View {
    let record: ClosedTabRecord
    let favicon: NSImage?
    let cardFill: Color
    let onReopen: () -> Void

    @State private var isHovered = false

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    var body: some View {
        Button(action: onReopen) {
            HStack(spacing: 10) {
                SiteIconBadge(
                    title: record.title,
                    domain: record.displayDomain,
                    favicon: favicon,
                    size: 26,
                    cornerRadius: 6
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(SafariColors.primaryText)
                        .lineLimit(1)
                    Text("\(record.displayDomain) · \(Self.relativeFormatter.localizedString(for: record.closedAt, relativeTo: Date()))")
                        .font(.system(size: 11))
                        .foregroundStyle(SafariColors.secondaryText)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 11))
                    .foregroundStyle(SafariColors.secondaryText)
                    .opacity(isHovered ? 1 : 0.45)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(cardFill)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Reusable Site Icon Badge

struct SiteIconBadge: View {
    let title: String
    let domain: String
    let favicon: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat

    private var monogram: String {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = clean.first { return String(first).uppercased() }
        if let first = domain.first { return String(first).uppercased() }
        return "S"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(StartPageColorHelper.deterministicColor(for: domain))

            if let favicon {
                Image(nsImage: favicon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(size * 0.14)
                    .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else {
                Text(monogram)
                    .font(.system(size: size * 0.46, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Add / Edit Favorite Sheet

private struct FavoriteEditorSheet: View {
    enum Mode { case add, edit }

    let mode: Mode
    let onSave: (_ title: String, _ url: String, _ colorHex: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var urlString: String
    @State private var selectedColorHex: String

    init(
        mode: Mode,
        initialTitle: String,
        initialURL: String,
        initialColorHex: String,
        onSave: @escaping (_ title: String, _ url: String, _ colorHex: String) -> Void
    ) {
        self.mode = mode
        self.onSave = onSave
        _title = State(initialValue: initialTitle)
        _urlString = State(initialValue: initialURL)
        _selectedColorHex = State(initialValue: initialColorHex)
    }

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(mode == .add ? "添加个人收藏" : "编辑个人收藏")
                .font(.system(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("名称")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("例如：Apple", text: $title)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("网址")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("https://www.apple.com", text: $urlString)
                        .textFieldStyle(.roundedBorder)
                }

                if mode == .add {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("图标底色")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            ForEach(StartPageColorHelper.presetSwatches, id: \.hex) { swatch in
                                let swatchColor = StartPageColorHelper.color(fromHex: swatch.hex) ?? .accentColor
                                Button {
                                    selectedColorHex = swatch.hex
                                } label: {
                                    Circle()
                                        .fill(swatchColor)
                                        .frame(width: 22, height: 22)
                                        .overlay {
                                            if selectedColorHex == swatch.hex {
                                                Circle()
                                                    .strokeBorder(Color.white, lineWidth: 2)
                                                    .padding(2)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .help(swatch.name)
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(mode == .add ? "添加" : "保存") {
                    onSave(
                        title.trimmingCharacters(in: .whitespacesAndNewlines),
                        urlString.trimmingCharacters(in: .whitespacesAndNewlines),
                        selectedColorHex
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

// MARK: - Privacy Report Details Sheet

private struct PrivacyReportDetailSheet: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: SafariSymbols.privacyShield)
                    .font(.system(size: 28))
                    .foregroundStyle(SafariColors.privacyShieldGreen)

                VStack(alignment: .leading, spacing: 2) {
                    Text("隐私报告")
                        .font(.system(size: 16, weight: .semibold))
                    Text("已阻止 \(appState.privacyStats.totalTrackersBlocked) 次追踪请求，覆盖 \(appState.privacyStats.blockedByDomain.count) 个追踪域名")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("拦截追踪器", isOn: $settingsStore.settings.blockTrackersAndAds)
                    .toggleStyle(.switch)
            }

            Divider()

            if appState.privacyStats.topBlockedDomains.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 32))
                        .foregroundStyle(SafariColors.privacyShieldGreen)
                    Text("目前尚未拦截到跨站追踪器")
                        .font(.system(size: 13, weight: .medium))
                    Text("浏览网页时，内置 Chromium 请求过滤器会自动拦截已知追踪器与广告域名并在此汇总。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Text("最常拦截的追踪域名")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(appState.privacyStats.topBlockedDomains, id: \.domain) { item in
                            HStack {
                                Image(systemName: "hand.raised.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text(item.domain)
                                    .font(.system(size: 12.5, weight: .medium))
                                Spacer()
                                Text("\(item.count) 次")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(SafariColors.capsuleTrackBackground, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            HStack {
                if appState.privacyStats.totalTrackersBlocked > 0 {
                    Button("重置统计") {
                        appState.privacyStats = PrivacyStats()
                    }
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
