import AppKit
import SwiftUI

// MARK: - StartPageView (Pixel-Matched to Native macOS 26 Tahoe Safari Start Page)

public struct StartPageView: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @ObservedObject var settingsStore: SettingsStore

    @State private var isCustomizePopoverPresented = false
    @State private var isAddFavoriteSheetPresented = false
    @State private var editingFavorite: BookmarkItem? = nil
    @State private var isPrivacyDetailsSheetPresented = false
    @State private var showAllFavorites = false
    @State private var showAllReadingList = false

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
        self.settingsStore = appState.settingsStore
    }

    private var hasCustomWallpaper: Bool {
        settingsStore.startPageConfig.showBackgroundImage && settingsStore.startPageConfig.backgroundPreset != .minimalSystem
    }

    /// Adaptive color scheme for foreground Start Page typography/cards/controls over wallpapers
    /// (white controls over dark images, black controls over bright images, system default when no wallpaper).
    private var effectiveForegroundColorScheme: ColorScheme {
        settingsStore.adaptiveBackgroundColorScheme ?? colorScheme
    }

    private var chromeHeaderHeight: CGFloat {
        let showSeparate = settingsStore.settings.tabBarLayout == .separate
            && (settingsStore.settings.alwaysShowTabBar || windowState.visibleTabs.count > 1)
        var h = SafariMetrics.Toolbar.height
        if showSeparate {
            h += SafariMetrics.TabBar.separateTotalHeight
        }
        if windowState.isFindBarVisible {
            h += SafariMetrics.Overlays.findBarHeight
        }
        return h
    }

    /// Exact native Safari 26 Start Page section title font (measured 82.2×19.4pt vs native 82.5×20.0pt).
    private static let sectionTitleFont = Font.system(size: 22, weight: .bold)

    /// Exact Privacy Report outer card surface compositing over `.underWindowBackground`:
    /// Light: white@75% -> #F6F8F9 Active / #F9F9F9 Inactive;
    /// Dark: white@6% Active -> #47484A / white@15% Inactive -> #535353.
    private var privacyOuterFill: Color {
        let isActive = controlActiveState != .inactive
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isDark {
                return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: isActive ? 0.06 : 0.15)
            }
            return NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.75)
        })
    }

    /// Exact measured Privacy Report inner sub-card surface:
    /// Light: #F2F2F2 (242,242,242), Dark: #000000 (0,0,0).
    private var privacyInnerFill: Color {
        if hasCustomWallpaper {
            return effectiveForegroundColorScheme == .dark
                ? Color.black.opacity(0.56)
                : Color.white.opacity(0.76)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 1.0)
                : NSColor(srgbRed: 242.0 / 255.0, green: 242.0 / 255.0, blue: 242.0 / 255.0, alpha: 1.0)
        })
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // Layer 1: Full-bleed background (native .underWindowBackground vibrancy or chosen wallpaper)
            StartPageBackgroundView(config: settingsStore.startPageConfig)

            // Layer 2: Centered responsive Safari 26 Start Page content (exact 728pt at >=800pt viewport,
            // smoothly responsive down to narrow / sidebar-open windows so nothing ever clips horizontally).
            // ScrollView starts & hard-clips cleanly at exact y = chromeHeaderHeight (52pt Compact / 90pt Separate / +36pt FindBar).
            GeometryReader { proxy in
                let sidebarExtraLeading: CGFloat = windowState.isSidebarVisible ? SafariMetrics.Sidebar.outerInset : 0
                let usableViewportWidth = max(320, proxy.size.width - sidebarExtraLeading)
                let horizontalPad: CGFloat = usableViewportWidth >= (SafariMetrics.StartPage.maxContentWidth + SafariMetrics.StartPage.horizontalPadding * 2)
                    ? SafariMetrics.StartPage.horizontalPadding
                    : max(20, min(SafariMetrics.StartPage.horizontalPadding, usableViewportWidth * 0.05))
                let contentWidth = min(
                    SafariMetrics.StartPage.maxContentWidth,
                    max(280, usableViewportWidth - horizontalPad * 2)
                )

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: SafariMetrics.StartPage.sectionSpacing) {
                        if windowState.isPrivate {
                            privateBrowsingHeader
                        }

                        ForEach(settingsStore.startPageConfig.visibleOrderedSections) { section in
                            sectionView(for: section, contentWidth: contentWidth)
                        }

                        if settingsStore.startPageConfig.visibleOrderedSections.isEmpty {
                            emptyStartPageHint
                        }
                    }
                    .frame(width: contentWidth, alignment: .leading)
                    .padding(.horizontal, horizontalPad)
                    .padding(.top, SafariMetrics.StartPage.topPadding)
                    .padding(.bottom, SafariMetrics.StartPage.bottomPadding)
                    .frame(maxWidth: .infinity)
                    // Match native macOS 26 Safari's 256pt (7+242+7) sidebar leading occupation (`active/06-sidebar-clean.png`):
                    // SafariSidebarView occupies 249pt (7+242), so add 7pt leading clearance when sidebar is open -> exact x0 = 389.0pt!
                    .padding(.leading, sidebarExtraLeading)
                }
                .clipped()
            }
            .padding(.top, chromeHeaderHeight)
            .environment(\.colorScheme, effectiveForegroundColorScheme)

            // Layer 3: Bottom-right native Safari 26 "编辑" pill button (54×28pt, trailing 20pt / bottom 17pt)
            editStartPageButton
                .environment(\.colorScheme, effectiveForegroundColorScheme)
                .padding(.trailing, 20)
                .padding(.bottom, 17)

            // Layer 4: In-window Customize Start Page popover anchored cleanly inside window bounds (`active/03`, x = W-255..W-15)
            if isCustomizePopoverPresented {
                Color.clear
                    .contentShape(Rectangle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onTapGesture {
                        withAnimation(SafariAnimation.popover) {
                            isCustomizePopoverPresented = false
                        }
                    }

                StartPageCustomizePopover(settingsStore: settingsStore)
                    .safariGlass(
                        .popover,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous),
                        tint: colorScheme == .dark ? nil : Color.white.opacity(0.65)
                    )
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14), radius: 18, x: 0, y: 6)
                    .padding(.trailing, 15)
                    .padding(.bottom, 54)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
                    .onExitCommand {
                        withAnimation(SafariAnimation.popover) {
                            isCustomizePopoverPresented = false
                        }
                    }
            }
        }
        .onAppear {
            settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: colorScheme)
        }
        .onChange(of: colorScheme) { _, newScheme in
            settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: newScheme)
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
        .background {
            if !hasCustomWallpaper {
                RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous)
                    .fill(privacyOuterFill)
            }
        }
        .modifier(StartPageWallpaperGlassModifier(
            enabled: hasCustomWallpaper,
            cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius
        ))
    }

    // MARK: - Section Router

    @ViewBuilder
    private func sectionView(for section: StartPageSectionKind, contentWidth: CGFloat) -> some View {
        switch section {
        case .favorites:
            favoritesSection(contentWidth: contentWidth)
        case .frequentlyVisited:
            if !appState.frequentlyVisitedSites.isEmpty {
                frequentlyVisitedSection(contentWidth: contentWidth)
            }
        case .privacyReport:
            privacyReportSection(contentWidth: contentWidth)
        case .readingList:
            if !appState.readingList.isEmpty {
                readingListSection(contentWidth: contentWidth)
            }
        case .recentlyClosed:
            if !appState.recentlyClosedTabs.isEmpty {
                recentlyClosedSection(contentWidth: contentWidth)
            }
        }
    }

    // MARK: - 1. 个人收藏 (Favorites — Exact 8-Column 72×72pt Squircle Grid, Responsive 3..8 Columns)

    private func favoritesSection(contentWidth: CGFloat) -> some View {
        let allFavorites = appState.favoriteBookmarks
        let maxCompactCount = 16 // 2 full rows of 8 matching native Safari 26
        let displayed = showAllFavorites ? allFavorites : Array(allFavorites.prefix(maxCompactCount))
        let tileW = SafariMetrics.StartPage.favoriteTileWidth
        let maxCols = SafariMetrics.StartPage.favoriteMaxColumns
        let columnCount: Int = contentWidth >= SafariMetrics.StartPage.maxContentWidth - 0.5
            ? maxCols
            : max(3, min(maxCols, Int(floor((contentWidth + 18) / (tileW + 18)))))
        let exactColumnSpacing: CGFloat = columnCount > 1
            ? (contentWidth - CGFloat(columnCount) * tileW) / CGFloat(columnCount - 1)
            : 0

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("个人收藏")
                    .font(Self.sectionTitleFont)
                    .foregroundStyle(SafariColors.primaryText)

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

            let columns = Array(
                repeating: GridItem(
                    .fixed(tileW),
                    spacing: max(12, exactColumnSpacing),
                    alignment: .top
                ),
                count: columnCount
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

    private func frequentlyVisitedSection(contentWidth: CGFloat) -> some View {
        let frequent = appState.frequentlyVisitedSites
        let colCount = contentWidth >= 560 ? 4 : 2

        return VStack(alignment: .leading, spacing: 16) {
            Text("经常访问")
                .font(Self.sectionTitleFont)
                .foregroundStyle(SafariColors.primaryText)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: colCount),
                spacing: 14
            ) {
                ForEach(frequent) { entry in
                    FrequentlyVisitedCard(
                        entry: entry,
                        favicon: appState.favicon(for: entry.urlString),
                        cardFill: privacyOuterFill,
                        useGlassCard: hasCustomWallpaper,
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

    // MARK: - 3. 隐私报告 (Privacy Report — Pixel-Matched to Native macOS 26 Safari `active/01` & `02`)

    private func privacyReportSection(contentWidth: CGFloat) -> some View {
        let stats = appState.privacyStats
        let blockedCount = stats.totalTrackersBlocked
        let uniqueTrackerDomains = stats.blockedByDomain.count
        let topDomain = stats.topBlockedDomains.first
        let visitedSitesCount = max(Set(appState.history.map(\.domain)).count, 1)
        let sitesContactedPercent = blockedCount == 0
            ? 0
            : min(100, Int(round(Double(min(uniqueTrackerDomains, visitedSitesCount)) / Double(visitedSitesCount) * 100.0)))
        let isCompactWidth = contentWidth < 600

        return VStack(alignment: .leading, spacing: 17) {
            Text("隐私报告")
                .font(Self.sectionTitleFont)
                .foregroundStyle(SafariColors.primaryText)

            Group {
                if blockedCount == 0 {
                    // Exact native macOS 26 Safari 0-tracker Privacy Report card (`active/01-startpage-light.png` & `active/02-startpage-dark.png`):
                    // 728×260pt clean single-layer card (shield dx=45, dy=45; body dx=40.5, dy=112; link dx=40.5, bottomPad=21.5).
                    let shieldLeading: CGFloat = isCompactWidth ? 24 : 45
                    let textLeading: CGFloat = isCompactWidth ? 24 : 40.5
                    let textTrailing: CGFloat = isCompactWidth ? 24 : 72

                    VStack(alignment: .leading, spacing: 0) {
                        privacyShieldGlyph
                            .padding(.top, isCompactWidth ? 28 : 45)
                            .padding(.leading, shieldLeading)

                        Text(
                            settingsStore.settings.blockTrackersAndAds
                                ? "Safarium 浏览器过去三十天未遭遇任何追踪器。Safarium 浏览器可对已知追踪器隐藏你的 IP 地址。"
                                : "跨站追踪器拦截当前已关闭，可在隐私设置中重新开启。"
                        )
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(SafariColors.primaryText)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 22)
                        .padding(.leading, textLeading)
                        .padding(.trailing, textTrailing)

                        Spacer(minLength: 16)

                        Button("更多内容") {
                            isPrivacyDetailsSheetPresented = true
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(SafariColors.linkAccent)
                        .padding(.leading, textLeading)
                        .padding(.bottom, 21.5)
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: isCompactWidth ? 220 : 260,
                        maxHeight: isCompactWidth ? .infinity : 260,
                        alignment: .topLeading
                    )
                } else if isCompactWidth {
                    // Stacked narrow-window variant so metric sub-cards never overflow or clip
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .center, spacing: 14) {
                            privacyShieldGlyph
                            VStack(alignment: .leading, spacing: 6) {
                                Text(
                                    settingsStore.settings.blockTrackersAndAds
                                        ? "Safarium 浏览器会阻止追踪器剖析你的信息。"
                                        : "跨站追踪器拦截当前已关闭，可在隐私设置中重新开启。"
                                )
                                .font(.system(size: 14.5, weight: .regular))
                                .foregroundStyle(SafariColors.primaryText)
                                .fixedSize(horizontal: false, vertical: true)

                                Button("更多内容") {
                                    isPrivacyDetailsSheetPresented = true
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(SafariColors.linkAccent)
                            }
                        }

                        privacyMetricsColumn(
                            blockedCount: blockedCount,
                            sitesContactedPercent: sitesContactedPercent,
                            topDomain: topDomain
                        )
                    }
                    .padding(SafariMetrics.StartPage.privacyCardPadding)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                } else {
                    // Native macOS 26 Safari active-tracking 2-column Privacy Report card (`01-startpage-light.png`, 728×278pt).
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 0) {
                            privacyShieldGlyph
                                .padding(.top, 20)
                                .padding(.leading, 24)

                            Text(
                                settingsStore.settings.blockTrackersAndAds
                                    ? "Safarium 浏览器会阻止追踪器剖析你的信息。"
                                    : "跨站追踪器拦截当前已关闭，可在隐私设置中重新开启。"
                            )
                            .font(.system(size: 14.5, weight: .regular))
                            .foregroundStyle(SafariColors.primaryText)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 24)
                            .padding(.leading, 24)
                            .padding(.trailing, 8)

                            Spacer(minLength: 16)

                            Button("更多内容") {
                                isPrivacyDetailsSheetPresented = true
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(SafariColors.linkAccent)
                            .padding(.leading, 24)
                            .padding(.bottom, 4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        privacyMetricsColumn(
                            blockedCount: blockedCount,
                            sitesContactedPercent: sitesContactedPercent,
                            topDomain: topDomain
                        )
                        .frame(width: 340, alignment: .leading)
                    }
                    .padding(SafariMetrics.StartPage.privacyCardPadding)
                    .frame(minHeight: 278)
                }
            }
            .background {
                if !hasCustomWallpaper {
                    RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous)
                        .fill(privacyOuterFill)
                }
            }
            .modifier(StartPageWallpaperGlassModifier(
                enabled: hasCustomWallpaper,
                cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius
            ))
            .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius, style: .continuous))
            .onTapGesture {
                isPrivacyDetailsSheetPresented = true
            }
        }
    }

    private func privacyMetricsColumn(
        blockedCount: Int,
        sitesContactedPercent: Int,
        topDomain: (domain: String, count: Int)?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("过去 30 天")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(SafariColors.secondaryText)
                .padding(.leading, 8)

            VStack(spacing: 15) {
                HStack(spacing: 15) {
                    privacyMetricSubCard(
                        caption: "被阻止剖析你信息的追踪器",
                        value: "\(blockedCount)"
                    )

                    privacyMetricSubCard(
                        caption: "联系过追踪器的网站",
                        value: "\(sitesContactedPercent)%"
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("最常联系的追踪器")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(SafariColors.secondaryText)

                    if let top = topDomain {
                        Text("已阻止 \(top.domain) 共 \(top.count) 次跨站剖析你的信息")
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(SafariColors.primaryText)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacySubCardCornerRadius, style: .continuous)
                        .fill(privacyInnerFill)
                )
            }
        }
    }

    /// Exact native Safari 26 green shield with hollow right half (`40.5×45pt`, matches card fill in Light & Dark, Active & Inactive).
    private var privacyShieldGlyph: some View {
        Image(systemName: "shield.lefthalf.filled")
            .font(.system(size: 42, weight: .regular))
            .foregroundStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.27, green: 0.84, blue: 0.25),
                        Color(red: 0.12, green: 0.76, blue: 0.20)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 41, height: 45, alignment: .leading)
    }

    private func privacyMetricSubCard(caption: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption)
                .font(SafariTypography.privacyMetricCaption)
                .foregroundStyle(SafariColors.secondaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Text(value)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(SafariColors.primaryText)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, minHeight: 95, maxHeight: 95, alignment: .topLeading)
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacySubCardCornerRadius, style: .continuous)
                .fill(privacyInnerFill)
        )
    }

    // MARK: - 4. 阅读列表 (Reading List)

    private func readingListSection(contentWidth: CGFloat) -> some View {
        let allItems = appState.readingList
        let items = showAllReadingList ? allItems : Array(allItems.prefix(4))
        let colCount = contentWidth >= 520 ? 2 : 1

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("阅读列表")
                    .font(Self.sectionTitleFont)
                    .foregroundStyle(SafariColors.primaryText)

                Spacer()

                if allItems.count > 4 {
                    Button(showAllReadingList ? "收起" : "全部显示") {
                        withAnimation(SafariAnimation.tabSwitch) {
                            showAllReadingList.toggle()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(SafariTypography.startPageAction)
                    .foregroundStyle(SafariColors.secondaryText)
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: colCount),
                spacing: 14
            ) {
                ForEach(items) { item in
                    StartPageReadingListCard(
                        item: item,
                        favicon: appState.favicon(for: item.urlString),
                        cardFill: privacyOuterFill,
                        useGlassCard: hasCustomWallpaper,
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

    private func recentlyClosedSection(contentWidth: CGFloat) -> some View {
        let closed = Array(appState.recentlyClosedTabs.prefix(6))
        let colCount = contentWidth >= 520 ? 2 : 1

        return VStack(alignment: .leading, spacing: 16) {
            Text("最近关闭的标签页")
                .font(Self.sectionTitleFont)
                .foregroundStyle(SafariColors.primaryText)

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: colCount),
                spacing: 10
            ) {
                ForEach(closed) { record in
                    RecentlyClosedRowCard(
                        record: record,
                        favicon: appState.favicon(for: record.urlString),
                        cardFill: privacyOuterFill,
                        useGlassCard: hasCustomWallpaper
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
        let isActive = controlActiveState != .inactive
        return Button {
            withAnimation(SafariAnimation.popover) {
                isCustomizePopoverPresented.toggle()
            }
        } label: {
            Text("编辑")
                .font(.system(size: 12.5, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.62))
                .frame(width: 54, height: 28)
                .safariGlass(
                    .regular,
                    in: Capsule(),
                    tint: isActive ? Color(red: 0.42, green: 0.42, blue: 0.45) : nil,
                    interactive: true
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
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
        Button(action: onOpen) {
            VStack(spacing: 7) {
                ZStack {
                    if let favicon {
                        let appearance = StartPageColorHelper.faviconAppearance(for: favicon)
                        RoundedRectangle(
                            cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius,
                            style: .continuous
                        )
                        .fill(StartPageColorHelper.faviconBackingColor(for: favicon))

                        if appearance.isFullBleed {
                            Image(nsImage: favicon)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fill)
                                .frame(
                                    width: SafariMetrics.StartPage.favoriteIconSize,
                                    height: SafariMetrics.StartPage.favoriteIconSize
                                )
                                .clipShape(
                                    RoundedRectangle(
                                        cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius,
                                        style: .continuous
                                    )
                                )
                        } else {
                            Image(nsImage: favicon)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 44, height: 44)
                        }
                    } else {
                        RoundedRectangle(
                            cornerRadius: SafariMetrics.StartPage.favoriteIconCornerRadius,
                            style: .continuous
                        )
                        .fill(tileBaseColor)

                        Text(bookmark.monogram)
                            .font(.system(size: 34, weight: .regular))
                            .foregroundStyle(.white)
                    }
                }
                .frame(
                    width: SafariMetrics.StartPage.favoriteIconSize,
                    height: SafariMetrics.StartPage.favoriteIconSize
                )
                .shadow(
                    color: .black.opacity(isHovered ? 0.16 : 0.08),
                    radius: isHovered ? 5 : 2,
                    x: 0,
                    y: isHovered ? 2.5 : 1
                )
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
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
    let useGlassCard: Bool
    let onOpen: () -> Void
    let onOpenNewTab: () -> Void
    let onRemove: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                SiteIconBadge(
                    title: entry.title,
                    domain: entry.domain,
                    favicon: favicon,
                    size: 28,
                    cornerRadius: 7
                )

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
            .background {
                if !useGlassCard {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(cardFill)
                }
            }
            .modifier(StartPageWallpaperGlassModifier(enabled: useGlassCard, cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新标签页中打开") { onOpenNewTab() }
            Divider()
            Button("删除", role: .destructive) { onRemove() }
        }
    }
}

// MARK: - Reading List Preview Card

private struct StartPageReadingListCard: View {
    let item: ReadingListItem
    let favicon: NSImage?
    let cardFill: Color
    let useGlassCard: Bool
    let onOpen: () -> Void
    let onToggleRead: () -> Void
    let onRemove: () -> Void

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
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(SafariColors.primaryText)
                        .lineLimit(1)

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
            .background {
                if !useGlassCard {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(cardFill)
                }
            }
            .modifier(StartPageWallpaperGlassModifier(enabled: useGlassCard, cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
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
    let useGlassCard: Bool
    let onReopen: () -> Void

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
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if !useGlassCard {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(cardFill)
                }
            }
            .modifier(StartPageWallpaperGlassModifier(enabled: useGlassCard, cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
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
            if let favicon {
                let appearance = StartPageColorHelper.faviconAppearance(for: favicon)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(StartPageColorHelper.faviconBackingColor(for: favicon))
                if appearance.isFullBleed {
                    Image(nsImage: favicon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(nsImage: favicon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(size * 0.14)
                }
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(StartPageColorHelper.deterministicColor(for: domain))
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
                                let swatchColor = StartPageColorHelper.color(fromHex: swatch.hex) ?? SafariColors.controlAccent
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
                                        .contentShape(Circle())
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
                .clipped()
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

// MARK: - Native macOS 26 Liquid Glass Helper for Wallpaper-Backed Cards

private struct StartPageWallpaperGlassModifier: ViewModifier {
    let enabled: Bool
    let cornerRadius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.safariGlassCard(cornerRadius: cornerRadius, style: .popover)
        } else {
            content
        }
    }
}
