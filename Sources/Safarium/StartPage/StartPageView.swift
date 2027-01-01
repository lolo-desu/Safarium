import AppKit
import SwiftUI

public struct StartPageView: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @ObservedObject var settingsStore: SettingsStore

    @State private var isCustomizePopoverPresented = false
    @State private var isAddFavoriteSheetPresented = false
    @State private var editingFavorite: BookmarkItem?
    @State private var isPrivacyDetailsSheetPresented = false
    @State private var showAllFavorites = false
    @State private var showAllReadingList = false

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState; self.windowState = windowState; self.settingsStore = appState.settingsStore
    }

    private var hasCustomWallpaper: Bool { settingsStore.startPageConfig.showBackgroundImage && settingsStore.startPageConfig.backgroundPreset != .minimalSystem }
    private var effectiveForegroundColorScheme: ColorScheme { settingsStore.adaptiveBackgroundColorScheme ?? colorScheme }
    private var chromeHeaderHeight: CGFloat {
        let sep = settingsStore.settings.tabBarLayout == .separate && (settingsStore.settings.alwaysShowTabBar || windowState.visibleTabs.count > 1)
        return SafariMetrics.Toolbar.height + (sep ? SafariMetrics.TabBar.separateTotalHeight : 0) + (windowState.isFindBarVisible ? SafariMetrics.Overlays.findBarHeight : 0)
    }

    private static let sectionTitleFont = Font.system(size: 22, weight: .bold)
    private static let privacyOuterActiveFill = SafariColors.dyn(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.06)
    private static let privacyOuterInactiveFill = SafariColors.dyn(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.75, darkAlpha: 0.15)
    private static let privacyInnerDefaultFill = SafariColors.dyn(0xF2F2F2, 0x000000)
    private var privacyOuterFill: Color { controlActiveState != .inactive ? Self.privacyOuterActiveFill : Self.privacyOuterInactiveFill }
    private var privacyInnerFill: Color { hasCustomWallpaper ? (effectiveForegroundColorScheme == .dark ? Color.black.opacity(0.56) : Color.white.opacity(0.76)) : Self.privacyInnerDefaultFill }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            StartPageBackgroundView(config: settingsStore.startPageConfig)

            GeometryReader { proxy in
                let sidebarExtra = windowState.isSidebarVisible ? SafariMetrics.Sidebar.outerInset : 0
                let usableW = max(320, proxy.size.width - sidebarExtra)
                let hPad = usableW >= (SafariMetrics.StartPage.maxContentWidth + SafariMetrics.StartPage.horizontalPadding * 2) ? SafariMetrics.StartPage.horizontalPadding : max(20, min(SafariMetrics.StartPage.horizontalPadding, usableW * 0.05))
                let contentW = min(SafariMetrics.StartPage.maxContentWidth, max(280, usableW - hPad * 2))

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: SafariMetrics.StartPage.sectionSpacing) {
                        if windowState.isPrivate { privateBrowsingHeader }
                        ForEach(settingsStore.startPageConfig.visibleOrderedSections) { sectionView(for: $0, contentWidth: contentW) }
                        if settingsStore.startPageConfig.visibleOrderedSections.isEmpty { emptyStartPageHint }
                    }
                    .frame(width: contentW, alignment: .leading).padding(.horizontal, hPad)
                    .padding(.top, SafariMetrics.StartPage.topPadding).padding(.bottom, SafariMetrics.StartPage.bottomPadding)
                    .frame(maxWidth: .infinity).padding(.leading, sidebarExtra)
                }.clipped()
            }.padding(.top, chromeHeaderHeight).environment(\.colorScheme, effectiveForegroundColorScheme)

            editStartPageButton.environment(\.colorScheme, effectiveForegroundColorScheme)
                .padding(.trailing, SafariMetrics.StartPage.editButtonInset).padding(.bottom, SafariMetrics.StartPage.editButtonInset)

            if isCustomizePopoverPresented {
                Color.clear.contentShape(Rectangle()).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onTapGesture { withAnimation(SafariAnimation.popover) { isCustomizePopoverPresented = false } }
                StartPageCustomizePopover(settingsStore: settingsStore)
                    .safariGlass(.popover, in: RoundedRectangle(cornerRadius: 18, style: .continuous), tint: colorScheme == .dark ? nil : Color.white.opacity(0.65))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.14), radius: 18, x: 0, y: 6)
                    .padding(.trailing, 15).padding(.bottom, SafariMetrics.StartPage.editButtonInset + SafariMetrics.StartPage.editButtonHeight + 10)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
                    .onExitCommand { withAnimation(SafariAnimation.popover) { isCustomizePopoverPresented = false } }
            }
        }
        .onAppear { settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: colorScheme) }
        .onChange(of: colorScheme) { _, s in settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: s) }
        .sheet(isPresented: $isAddFavoriteSheetPresented) {
            FavoriteEditorSheet(mode: .add, initialTitle: "", initialURL: "https://", initialColorHex: "#007AFF") { appState.addFavorite(title: $0, urlString: $1, iconColorHex: $2) }
        }
        .sheet(item: $editingFavorite) { item in
            FavoriteEditorSheet(mode: .edit, initialTitle: item.title, initialURL: item.urlString, initialColorHex: item.iconColorHex ?? "#007AFF") { t, u, _ in appState.updateBookmark(id: item.id, title: t, urlString: u) }
        }
        .sheet(isPresented: $isPrivacyDetailsSheetPresented) { PrivacyReportDetailSheet(appState: appState, settingsStore: settingsStore) }
    }

    private var privateBrowsingHeader: some View {
        HStack(spacing: 14) {
            Image(systemName: "hand.raised.fill").font(.system(size: 24)).foregroundStyle(.purple)
            VStack(alignment: .leading, spacing: 3) {
                Text("已启用无痕浏览").font(.system(size: 16, weight: .semibold)).foregroundStyle(SafariColors.primaryText)
                Text("Safarium 不会记录你访问过的网页、搜索历史记录或自动填充信息。").font(SafariTypography.popoverBody).foregroundStyle(SafariColors.secondaryText)
            }
            Spacer()
        }.padding(16).startPageCardSurface(fill: privacyOuterFill, useGlass: hasCustomWallpaper, cornerRadius: SafariMetrics.StartPage.privacyCardCornerRadius)
    }

    @ViewBuilder
    private func sectionView(for section: StartPageSectionKind, contentWidth: CGFloat) -> some View {
        switch section {
        case .favorites: favoritesSection(contentWidth: contentWidth)
        case .frequentlyVisited: if !appState.frequentlyVisitedSites.isEmpty { frequentlyVisitedSection(contentWidth: contentWidth) }
        case .privacyReport: privacyReportSection(contentWidth: contentWidth)
        case .readingList: if !appState.readingList.isEmpty { readingListSection(contentWidth: contentWidth) }
        case .recentlyClosed: if !appState.recentlyClosedTabs.isEmpty { recentlyClosedSection(contentWidth: contentWidth) }
        }
    }

    private func sectionHeader(_ title: String, isExpanded: Binding<Bool>? = nil, showToggle: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Self.sectionTitleFont).foregroundStyle(SafariColors.primaryText)
            Spacer()
            if showToggle, let isExpanded {
                Button(isExpanded.wrappedValue ? "收起" : "全部显示") { withAnimation(SafariAnimation.tabSwitch) { isExpanded.wrappedValue.toggle() } }
                    .buttonStyle(.plain).font(SafariTypography.startPageAction).foregroundStyle(SafariColors.secondaryText)
            }
        }
    }

    private func favoritesSection(contentWidth: CGFloat) -> some View {
        let all = appState.favoriteBookmarks, maxCompact = 16, displayed = showAllFavorites ? all : Array(all.prefix(maxCompact))
        let tileW = SafariMetrics.StartPage.favoriteTileWidth, maxCols = SafariMetrics.StartPage.favoriteMaxColumns
        let cols = contentWidth >= SafariMetrics.StartPage.maxContentWidth - 0.5 ? maxCols : max(3, min(maxCols, Int(floor((contentWidth + 18) / (tileW + 18)))))
        let colSpace: CGFloat = cols > 1 ? (contentWidth - CGFloat(cols) * tileW) / CGFloat(cols - 1) : 0
        return VStack(alignment: .leading, spacing: 16) {
            sectionHeader("个人收藏", isExpanded: $showAllFavorites, showToggle: all.count > maxCompact)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(tileW), spacing: max(12, colSpace), alignment: .top), count: cols), alignment: .leading, spacing: SafariMetrics.StartPage.favoriteRowSpacing) {
                ForEach(displayed) { bm in
                    FavoriteTileView(bookmark: bm, favicon: appState.favicon(for: bm.urlString),
                                     onOpen: { appState.navigateActiveTab(to: bm.urlString, in: windowState) },
                                     onOpenInNewTab: { _ = appState.createTab(in: windowState, urlString: bm.urlString, select: true) },
                                     onEdit: { editingFavorite = bm },
                                     onDelete: { withAnimation(SafariAnimation.tabSwitch) { appState.deleteBookmark(id: bm.id) } })
                }
            }.contextMenu { Button("添加个人收藏…") { isAddFavoriteSheetPresented = true } }
        }
    }

    private func frequentlyVisitedSection(contentWidth: CGFloat) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 14), count: contentWidth >= 560 ? 4 : 2)
        return VStack(alignment: .leading, spacing: 16) {
            sectionHeader("经常访问")
            LazyVGrid(columns: cols, spacing: 14) {
                ForEach(appState.frequentlyVisitedSites) { entry in
                    FrequentlyVisitedCard(entry: entry, favicon: appState.favicon(for: entry.urlString), cardFill: privacyOuterFill, useGlassCard: hasCustomWallpaper,
                                          onOpen: { appState.navigateActiveTab(to: entry.urlString, in: windowState) },
                                          onOpenNewTab: { _ = appState.createTab(in: windowState, urlString: entry.urlString, select: true) },
                                          onRemove: { withAnimation(SafariAnimation.tabSwitch) { appState.deleteHistoryEntry(id: entry.id) } })
                }
            }
        }
    }

    private func privacyReportSection(contentWidth: CGFloat) -> some View {
        let stats = appState.privacyStats, blocked = stats.totalTrackersBlocked, top = stats.topBlockedDomains.first
        let visited = max(Set(appState.history.map(\.domain)).count, 1)
        let pct = blocked == 0 ? 0 : min(100, Int(round(Double(min(stats.blockedByDomain.count, visited)) / Double(visited) * 100)))
        let isCompact = contentWidth < 600, r = SafariMetrics.StartPage.privacyCardCornerRadius
        return VStack(alignment: .leading, spacing: 17) {
            sectionHeader("隐私报告")
            Group {
                if blocked == 0 {
                    let lead: CGFloat = isCompact ? 24 : 40.5
                    VStack(alignment: .leading, spacing: 0) {
                        privacyShieldGlyph.padding(.top, isCompact ? 28 : 45).padding(.leading, isCompact ? 24 : 45)
                        Text(settingsStore.settings.blockTrackersAndAds ? "Safarium 浏览器过去三十天未遭遇任何追踪器。Safarium 浏览器可对已知追踪器隐藏你的 IP 地址。" : "跨站追踪器拦截当前已关闭，可在隐私设置中重新开启。")
                            .font(.system(size: 15)).foregroundStyle(SafariColors.primaryText).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 22).padding(.leading, lead).padding(.trailing, isCompact ? 24 : 72)
                        Spacer(minLength: 16)
                        moreInfoButton.padding(.leading, lead).padding(.bottom, 21.5)
                    }.frame(maxWidth: .infinity, minHeight: isCompact ? 220 : 260, maxHeight: isCompact ? .infinity : 260, alignment: .topLeading)
                } else if isCompact {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .center, spacing: 14) { privacyShieldGlyph; VStack(alignment: .leading, spacing: 6) { privacyStatusText(14.5); moreInfoButton } }
                        privacyMetricsColumn(blockedCount: blocked, sitesContactedPercent: pct, topDomain: top)
                    }.padding(SafariMetrics.StartPage.privacyCardPadding).frame(maxWidth: .infinity, alignment: .topLeading)
                } else {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 0) {
                            privacyShieldGlyph.padding(.top, 20).padding(.leading, 24)
                            privacyStatusText(14.5).lineSpacing(2).padding(.top, 24).padding(.leading, 24).padding(.trailing, 8)
                            Spacer(minLength: 16); moreInfoButton.padding(.leading, 24).padding(.bottom, 4)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        privacyMetricsColumn(blockedCount: blocked, sitesContactedPercent: pct, topDomain: top).frame(width: 340, alignment: .leading)
                    }.padding(SafariMetrics.StartPage.privacyCardPadding).frame(minHeight: 278)
                }
            }
            .startPageCardSurface(fill: privacyOuterFill, useGlass: hasCustomWallpaper, cornerRadius: r)
            .contentShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .onTapGesture { isPrivacyDetailsSheetPresented = true }
        }
    }

    private func privacyStatusText(_ size: CGFloat) -> some View {
        Text(settingsStore.settings.blockTrackersAndAds ? "Safarium 浏览器会阻止追踪器剖析你的信息。" : "跨站追踪器拦截当前已关闭，可在隐私设置中重新开启。")
            .font(.system(size: size)).foregroundStyle(SafariColors.primaryText).fixedSize(horizontal: false, vertical: true)
    }

    private var moreInfoButton: some View {
        Button("更多内容") { isPrivacyDetailsSheetPresented = true }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(SafariColors.linkAccent)
    }

    private func privacyMetricsColumn(blockedCount: Int, sitesContactedPercent: Int, topDomain: (domain: String, count: Int)?) -> some View {
        let subR = SafariMetrics.StartPage.privacySubCardCornerRadius
        return VStack(alignment: .leading, spacing: 10) {
            Text("过去 30 天").font(.system(size: 12)).foregroundStyle(SafariColors.secondaryText).padding(.leading, 8)
            VStack(spacing: 15) {
                HStack(spacing: 15) {
                    privacyMetricSubCard("被阻止剖析你信息的追踪器", "\(blockedCount)")
                    privacyMetricSubCard("联系过追踪器的网站", "\(sitesContactedPercent)%")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("最常联系的追踪器").font(.system(size: 11.5)).foregroundStyle(SafariColors.secondaryText)
                    if let top = topDomain {
                        Text("已阻止 \(top.domain) 共 \(top.count) 次跨站剖析你的信息").font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(SafariColors.primaryText).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading).padding(14).background(RoundedRectangle(cornerRadius: subR, style: .continuous).fill(privacyInnerFill))
            }
        }
    }

    private var privacyShieldGlyph: some View {
        Image(systemName: "shield.lefthalf.filled").font(.system(size: 42))
            .foregroundStyle(LinearGradient(colors: [Color(red: 0.27, green: 0.84, blue: 0.25), Color(red: 0.12, green: 0.76, blue: 0.20)], startPoint: .top, endPoint: .bottom))
            .frame(width: 41, height: 45, alignment: .leading)
    }

    private func privacyMetricSubCard(_ caption: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption).font(SafariTypography.privacyMetricCaption).foregroundStyle(SafariColors.secondaryText).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value).font(.system(size: 21, weight: .bold)).foregroundStyle(SafariColors.primaryText).monospacedDigit()
        }.frame(maxWidth: .infinity, minHeight: 95, maxHeight: 95, alignment: .topLeading).padding(14)
            .background(RoundedRectangle(cornerRadius: SafariMetrics.StartPage.privacySubCardCornerRadius, style: .continuous).fill(privacyInnerFill))
    }

    private func readingListSection(contentWidth: CGFloat) -> some View {
        let all = appState.readingList, items = showAllReadingList ? all : Array(all.prefix(4))
        let cols = Array(repeating: GridItem(.flexible(), spacing: 14), count: contentWidth >= 520 ? 2 : 1)
        return VStack(alignment: .leading, spacing: 16) {
            sectionHeader("阅读列表", isExpanded: $showAllReadingList, showToggle: all.count > 4)
            LazyVGrid(columns: cols, spacing: 14) {
                ForEach(items) { item in
                    StartPageReadingListCard(item: item, favicon: appState.favicon(for: item.urlString), cardFill: privacyOuterFill, useGlassCard: hasCustomWallpaper,
                                             onOpen: { appState.navigateActiveTab(to: item.urlString, in: windowState) },
                                             onToggleRead: { appState.toggleReadingListRead(id: item.id) },
                                             onRemove: { withAnimation(SafariAnimation.tabSwitch) { appState.removeReadingListItem(id: item.id) } })
                }
            }
        }
    }

    private func recentlyClosedSection(contentWidth: CGFloat) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: contentWidth >= 520 ? 2 : 1)
        return VStack(alignment: .leading, spacing: 16) {
            sectionHeader("最近关闭的标签页")
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(Array(appState.recentlyClosedTabs.prefix(6))) { rec in
                    RecentlyClosedRowCard(record: rec, favicon: appState.favicon(for: rec.urlString), cardFill: privacyOuterFill, useGlassCard: hasCustomWallpaper) {
                        appState.reopenClosedTab(rec, in: windowState)
                    }
                }
            }
        }
    }

    private var emptyStartPageHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles").font(.system(size: 28)).foregroundStyle(SafariColors.secondaryText)
            Text("点击右下角“编辑”以启用起始页版块").font(SafariTypography.popoverTitle).foregroundStyle(SafariColors.secondaryText)
        }.frame(maxWidth: .infinity).padding(.vertical, 80)
    }

    private var editStartPageButton: some View {
        let isActive = controlActiveState != .inactive
        return Button { withAnimation(SafariAnimation.popover) { isCustomizePopoverPresented.toggle() } } label: {
            Text("编辑").font(.system(size: 12.5, weight: isActive ? .medium : .regular)).foregroundStyle(isActive ? Color.white : Color.primary.opacity(0.62))
                .frame(width: SafariMetrics.StartPage.editButtonWidth, height: SafariMetrics.StartPage.editButtonHeight)
                .safariGlass(.regular, in: Capsule(), tint: isActive ? Color(red: 0.42, green: 0.42, blue: 0.45) : nil, interactive: true)
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}

private struct FavoriteTileView: View {
    let bookmark: BookmarkItem; let favicon: NSImage?; let onOpen, onOpenInNewTab, onEdit, onDelete: () -> Void
    @State private var isHovered = false
    private var tileBaseColor: Color { StartPageColorHelper.color(fromHex: bookmark.iconColorHex) ?? StartPageColorHelper.deterministicColor(for: bookmark.displayDomain) }
    var body: some View {
        let iconSize = SafariMetrics.StartPage.favoriteIconSize, r = SafariMetrics.StartPage.favoriteIconCornerRadius
        Button(action: onOpen) {
            VStack(spacing: 7) {
                ZStack {
                    if let favicon {
                        let appearance = StartPageColorHelper.faviconAppearance(for: favicon)
                        RoundedRectangle(cornerRadius: r, style: .continuous).fill(StartPageColorHelper.faviconBackingColor(for: favicon))
                        if appearance.isFullBleed {
                            Image(nsImage: favicon).resizable().interpolation(.high).aspectRatio(contentMode: .fill).frame(width: iconSize, height: iconSize).clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
                        } else {
                            Image(nsImage: favicon).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: 44, height: 44)
                        }
                    } else {
                        RoundedRectangle(cornerRadius: r, style: .continuous).fill(tileBaseColor)
                        Text(bookmark.monogram).font(.system(size: 34)).foregroundStyle(.white)
                    }
                }.frame(width: iconSize, height: iconSize)
                    .shadow(color: .black.opacity(isHovered ? 0.16 : 0.08), radius: isHovered ? 5 : 2, x: 0, y: isHovered ? 2.5 : 1)
                    .animation(SafariAnimation.hover, value: isHovered)
                Text(bookmark.title).font(SafariTypography.favoriteLabel).foregroundStyle(SafariColors.primaryText)
                    .multilineTextAlignment(.center).lineLimit(2).frame(width: SafariMetrics.StartPage.favoriteTileWidth, alignment: .top)
            }.frame(width: SafariMetrics.StartPage.favoriteTileWidth, height: SafariMetrics.StartPage.favoriteTileTotalHeight, alignment: .top).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { if isHovered != $0 { isHovered = $0 } }
            .contextMenu {
                Button("打开") { onOpen() }; Button("在新标签页中打开") { onOpenInNewTab() }
                Divider(); Button("编辑个人收藏…") { onEdit() }; Button("删除", role: .destructive) { onDelete() }
            }
    }
}

private struct FrequentlyVisitedCard: View {
    let entry: HistoryEntry; let favicon: NSImage?; let cardFill: Color; let useGlassCard: Bool; let onOpen, onOpenNewTab, onRemove: () -> Void
    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                SiteIconBadge(title: entry.title, domain: entry.domain, favicon: favicon, size: 28, cornerRadius: 7)
                Text(entry.title).font(.system(size: 12, weight: .medium)).foregroundStyle(SafariColors.primaryText).lineLimit(1)
                Text(entry.domain).font(.system(size: 11)).foregroundStyle(SafariColors.secondaryText).lineLimit(1)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).startPageCardSurface(fill: cardFill, useGlass: useGlassCard, cornerRadius: 14)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(.plain).contextMenu {
            Button("打开") { onOpen() }; Button("在新标签页中打开") { onOpenNewTab() }; Divider(); Button("删除", role: .destructive) { onRemove() }
        }
    }
}

private struct StartPageReadingListCard: View {
    let item: ReadingListItem; let favicon: NSImage?; let cardFill: Color; let useGlassCard: Bool; let onOpen, onToggleRead, onRemove: () -> Void
    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                SiteIconBadge(title: item.title, domain: item.domain, favicon: favicon, size: 36, cornerRadius: 9)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(SafariColors.primaryText).lineLimit(1)
                    if !item.summary.isEmpty { Text(item.summary).font(.system(size: 11.5)).foregroundStyle(SafariColors.secondaryText).lineLimit(2) }
                    Text(item.domain).font(.system(size: 11)).foregroundStyle(SafariColors.tertiaryText).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).startPageCardSurface(fill: cardFill, useGlass: useGlassCard, cornerRadius: 14)
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(.plain).contextMenu {
            Button("打开") { onOpen() }; Button(item.isRead ? "标为未读" : "标为已读") { onToggleRead() }; Divider(); Button("从阅读列表中移除", role: .destructive) { onRemove() }
        }
    }
}

private struct RecentlyClosedRowCard: View {
    let record: ClosedTabRecord; let favicon: NSImage?; let cardFill: Color; let useGlassCard: Bool; let onReopen: () -> Void
    private static let relativeFormatter: RelativeDateTimeFormatter = { let f = RelativeDateTimeFormatter(); f.unitsStyle = .short; return f }()
    var body: some View {
        Button(action: onReopen) {
            HStack(spacing: 10) {
                SiteIconBadge(title: record.title, domain: record.displayDomain, favicon: favicon, size: 26, cornerRadius: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(SafariColors.primaryText).lineLimit(1)
                    Text("\(record.displayDomain) · \(Self.relativeFormatter.localizedString(for: record.closedAt, relativeTo: Date()))").font(.system(size: 11)).foregroundStyle(SafariColors.secondaryText).lineLimit(1)
                }
                Spacer()
            }.padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                .startPageCardSurface(fill: cardFill, useGlass: useGlassCard, cornerRadius: 12).contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }.buttonStyle(.plain)
    }
}

struct SiteIconBadge: View {
    let title, domain: String; let favicon: NSImage?; let size, cornerRadius: CGFloat
    private var monogram: String { (title.trimmingCharacters(in: .whitespacesAndNewlines).first ?? domain.first).map { String($0).uppercased() } ?? "S" }
    var body: some View {
        ZStack {
            if let favicon {
                let appearance = StartPageColorHelper.faviconAppearance(for: favicon)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(StartPageColorHelper.faviconBackingColor(for: favicon))
                if appearance.isFullBleed { Image(nsImage: favicon).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
                else { Image(nsImage: favicon).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(size * 0.14) }
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(StartPageColorHelper.deterministicColor(for: domain))
                Text(monogram).font(.system(size: size * 0.46, weight: .semibold, design: .rounded)).foregroundStyle(.white)
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct FavoriteEditorSheet: View {
    enum Mode { case add, edit }
    let mode: Mode; let onSave: (_ title: String, _ url: String, _ colorHex: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String; @State private var urlString: String; @State private var selectedColorHex: String
    init(mode: Mode, initialTitle: String, initialURL: String, initialColorHex: String, onSave: @escaping (_ title: String, _ url: String, _ colorHex: String) -> Void) {
        self.mode = mode; self.onSave = onSave; _title = State(initialValue: initialTitle); _urlString = State(initialValue: initialURL); _selectedColorHex = State(initialValue: initialColorHex)
    }
    private var canSubmit: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(mode == .add ? "添加个人收藏" : "编辑个人收藏").font(.system(size: 15, weight: .semibold))
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) { Text("名称").font(.system(size: 12)).foregroundStyle(.secondary); TextField("例如：Apple", text: $title).textFieldStyle(.roundedBorder) }
                VStack(alignment: .leading, spacing: 4) { Text("网址").font(.system(size: 12)).foregroundStyle(.secondary); TextField("https://www.apple.com", text: $urlString).textFieldStyle(.roundedBorder) }
                if mode == .add {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("图标底色").font(.system(size: 12)).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            ForEach(StartPageColorHelper.presetSwatches, id: \.hex) { sw in
                                Button { selectedColorHex = sw.hex } label: {
                                    Circle().fill(StartPageColorHelper.color(fromHex: sw.hex) ?? SafariColors.controlAccent).frame(width: 22, height: 22)
                                        .overlay { if selectedColorHex == sw.hex { Circle().strokeBorder(Color.white, lineWidth: 2).padding(2) } }.contentShape(Circle())
                                }.buttonStyle(.plain).help(sw.name)
                            }
                        }
                    }
                }
            }
            HStack {
                Spacer(); Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(mode == .add ? "添加" : "保存") {
                    onSave(title.trimmingCharacters(in: .whitespacesAndNewlines), urlString.trimmingCharacters(in: .whitespacesAndNewlines), selectedColorHex); dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!canSubmit)
            }
        }.padding(20).frame(width: 380)
    }
}

private struct PrivacyReportDetailSheet: View {
    @ObservedObject var appState: AppState; @ObservedObject var settingsStore: SettingsStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: SafariSymbols.privacyShield).font(.system(size: 28)).foregroundStyle(SafariColors.privacyShieldGreen)
                VStack(alignment: .leading, spacing: 2) {
                    Text("隐私报告").font(.system(size: 16, weight: .semibold))
                    Text("已阻止 \(appState.privacyStats.totalTrackersBlocked) 次追踪请求，覆盖 \(appState.privacyStats.blockedByDomain.count) 个追踪域名").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(); Toggle("拦截追踪器", isOn: $settingsStore.settings.blockTrackersAndAds).toggleStyle(.switch)
            }
            Divider()
            if appState.privacyStats.topBlockedDomains.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.shield").font(.system(size: 32)).foregroundStyle(SafariColors.privacyShieldGreen)
                    Text("目前尚未拦截到跨站追踪器").font(.system(size: 13, weight: .medium))
                    Text("浏览网页时，内置 Chromium 请求过滤器会自动拦截已知追踪器与广告域名并在此汇总。").font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Text("最常拦截的追踪域名").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(appState.privacyStats.topBlockedDomains, id: \.domain) { item in
                            HStack {
                                Image(systemName: "hand.raised.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                                Text(item.domain).font(.system(size: 12.5, weight: .medium)); Spacer()
                                Text("\(item.count) 次").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                            }.padding(.horizontal, 10).padding(.vertical, 7).background(SafariColors.capsuleTrackBackground, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }.frame(maxHeight: 220).clipped()
            }
            HStack {
                if appState.privacyStats.totalTrackersBlocked > 0 { Button("重置统计") { appState.privacyStats = PrivacyStats() } }
                Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 460)
    }
}

private extension View {
    @ViewBuilder
    func startPageCardSurface(fill: Color, useGlass: Bool, cornerRadius: CGFloat) -> some View {
        if useGlass { safariGlassCard(cornerRadius: cornerRadius, style: .popover) }
        else { background { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fill) } }
    }
}
