import SwiftUI

/// Pixel-accurate macOS 26 Tahoe Tab Overview Grid (`Shift+Cmd+\`) matching `07-tab-overview.png`:
/// Clean Start Page backdrop, top-right 182x26pt "搜索标签页" pill, 273x180pt rounded cards
/// with 24pt header (`×` left + centered bold title), and flat `+` New Tab card.
public struct TabOverviewView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @Environment(\.controlActiveState) private var controlActiveState
    @State private var searchText: String = ""
    @State private var isHoveringNewTabCard: Bool = false
    @State private var hasAppeared: Bool = false
    @State private var zoomingTabId: UUID? = nil
    @State private var isDismissing: Bool = false
    @FocusState private var isSearchFocused: Bool

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var filteredTabs: [TabItem] {
        let base = windowState.visibleTabs
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return base }
        return base.filter { tab in
            tab.displayTitle.lowercased().contains(trimmed)
                || tab.urlString.lowercased().contains(trimmed)
                || tab.displayDomain.lowercased().contains(trimmed)
        }
    }

    private let gridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: SafariMetrics.TabOverview.cardWidth, maximum: SafariMetrics.TabOverview.cardWidth), spacing: SafariMetrics.TabOverview.gridSpacing)
    ]

    public var body: some View {
        ZStack(alignment: .top) {
            SafariColors.startPageBackground
                .ignoresSafeArea()
                .onTapGesture {
                    dismiss()
                }

            VStack(spacing: 0) {
                // Top-right Search Tabs pill (matching exact native Safari 182x26pt @ right=9, top=6)
                HStack {
                    Spacer()

                    HStack(spacing: 3.5) {
                        Image(systemName: SafariSymbols.search)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: controlActiveState != .inactive))
                        TextField("搜索标签页", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .focused($isSearchFocused)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 8)
                    .frame(
                        width: SafariMetrics.TabOverview.searchFieldWidth,
                        height: SafariMetrics.TabOverview.searchFieldHeight
                    )
                    .safariGlass(
                        .activeCapsule,
                        in: Capsule(),
                        tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil,
                        interactive: !isSearchFocused
                    )
                    .overlay {
                        if isSearchFocused && controlActiveState != .inactive {
                            Capsule()
                                .stroke(SafariColors.focusRing, lineWidth: SafariMetrics.Toolbar.focusRingWidth)
                                .padding(-SafariMetrics.Toolbar.focusRingWidth / 2)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(.top, SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset - 2.5)
                .padding(.trailing, SafariMetrics.TabOverview.searchFieldRightInset + 4)
                .padding(.bottom, 33.5)
                .opacity(hasAppeared && zoomingTabId == nil ? 1.0 : 0.0)
                .offset(y: hasAppeared ? 0 : -6)

                // Tab Grid with native Safari spring zoom-out entry & selected-card zoom-in exit
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: SafariMetrics.TabOverview.gridSpacing) {
                        ForEach(filteredTabs) { tab in
                            let isThisZooming = zoomingTabId == tab.id
                            let isAnotherZooming = zoomingTabId != nil && !isThisZooming
                            TabOverviewCard(
                                appState: appState,
                                windowState: windowState,
                                tab: tab,
                                isZoomingIn: isThisZooming,
                                isReceding: isAnotherZooming,
                                onSelect: {
                                    selectTabWithZoom(tab)
                                },
                                onClose: {
                                    withAnimation(SafariAnimation.tabSwitch) {
                                        appState.closeTab(tab.id, in: windowState)
                                    }
                                }
                            )
                            .zIndex(isThisZooming ? 10 : 1)
                        }

                        // New Tab `+` Card (matching 07-tab-overview.png muted rounded rectangle)
                        if searchText.isEmpty {
                            Button {
                                guard !isDismissing else { return }
                                isDismissing = true
                                withAnimation(SafariAnimation.tabOverview) {
                                    _ = appState.createTab(in: windowState, select: true)
                                    windowState.isTabOverviewVisible = false
                                }
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
                                        .fill(Color.primary.opacity(isHoveringNewTabCard ? 0.19 : 0.14))
                                    Image(systemName: "plus")
                                        .font(.system(size: 36, weight: .light))
                                        .foregroundStyle(Color.primary.opacity(0.58))
                                }
                                .frame(
                                    width: SafariMetrics.TabOverview.cardWidth,
                                    height: SafariMetrics.TabOverview.cardHeight
                                )
                                .scaleEffect(isHoveringNewTabCard ? 1.018 : 1.0)
                                .offset(y: isHoveringNewTabCard ? -2 : 0)
                            }
                            .buttonStyle(.plain)
                            .help("新建标签页")
                            .opacity(zoomingTabId == nil ? 1.0 : 0.25)
                            .scaleEffect(zoomingTabId == nil ? 1.0 : 0.96)
                            .onHover { hovering in
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                    isHoveringNewTabCard = hovering
                                }
                            }
                        }
                    }
                    .padding(.horizontal, SafariMetrics.TabOverview.gridHorizontalPadding)
                    .padding(.bottom, 40)
                    .scaleEffect(hasAppeared ? 1.0 : 1.07)
                    .opacity(hasAppeared ? 1.0 : 0.0)
                }
            }
        }
        .onAppear {
            appState.captureActiveTabThumbnail(in: windowState)
            hasAppeared = false
            zoomingTabId = nil
            isDismissing = false
            withAnimation(SafariAnimation.tabOverview) {
                hasAppeared = true
            }
        }
        .onExitCommand {
            dismiss()
        }
    }

    private func selectTabWithZoom(_ tab: TabItem) {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            zoomingTabId = tab.id
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) {
            withAnimation(SafariAnimation.tabOverview) {
                appState.selectTab(tab.id, in: windowState)
                windowState.isTabOverviewVisible = false
            }
        }
    }

    private func dismiss() {
        guard !isDismissing else { return }
        isDismissing = true
        withAnimation(.spring(response: 0.22, dampingFraction: 0.90)) {
            hasAppeared = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            windowState.isTabOverviewVisible = false
        }
    }
}

private struct TabOverviewCard: View {
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    let tab: TabItem
    let isZoomingIn: Bool
    let isReceding: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovering: Bool = false
    @State private var isHoveringClose: Bool = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    var body: some View {
        VStack(spacing: 0) {
            // 24pt clean header: `×` on far left, centered favicon/star + bold 12pt title (matching active/07-tab-overview.png)
            ZStack {
                HStack(spacing: 5) {
                    cardHeaderIcon
                    Text(tab.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.88 : 0.52))
                        .lineLimit(1)
                }
                .padding(.horizontal, 28)

                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(
                                isActiveWindow
                                    ? Color.primary.opacity(isHoveringClose ? 0.88 : 0.56)
                                    : Color.primary.opacity(0.35)
                            )
                            .frame(
                                width: SafariMetrics.TabOverview.closeButtonSize,
                                height: SafariMetrics.TabOverview.closeButtonSize
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 4)
                    .onHover { hovering in
                        isHoveringClose = hovering
                    }

                    Spacer()
                }
            }
            .frame(height: SafariMetrics.TabOverview.cardHeaderHeight)
            .background(Color(nsColor: .textBackgroundColor))

            // Preview body: live captured webpage thumbnail, miniature Start Page preview, or clean domain fallback
            ZStack {
                Color(nsColor: .textBackgroundColor)

                if tab.isStartPage {
                    startPageMiniPreview
                } else if let thumbnail = appState.thumbnail(for: tab.id) {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(
                            width: SafariMetrics.TabOverview.cardWidth,
                            height: SafariMetrics.TabOverview.cardHeight - SafariMetrics.TabOverview.cardHeaderHeight,
                            alignment: .top
                        )
                        .clipped()
                } else {
                    VStack(spacing: 8) {
                        if let img = appState.favicon(for: tab.urlString) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 28, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            Image(systemName: SafariSymbols.globe)
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(.tertiary)
                        }

                        Text(tab.displayDomain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(
            width: SafariMetrics.TabOverview.cardWidth,
            height: SafariMetrics.TabOverview.cardHeight
        )
        .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous)
                .strokeBorder(
                    isZoomingIn
                        ? SafariColors.focusRing
                        : (isHovering ? Color.accentColor.opacity(0.65) : SafariColors.capsuleBorder.opacity(0.6)),
                    lineWidth: isZoomingIn ? 2 : (isHovering ? 1.5 : 0.5)
                )
        }
        .shadow(
            color: .black.opacity(isZoomingIn ? 0.22 : (isHovering ? 0.14 : 0.05)),
            radius: isZoomingIn ? 18 : (isHovering ? 12 : 3),
            x: 0,
            y: isZoomingIn ? 8 : (isHovering ? 5 : 1.5)
        )
        .scaleEffect(isZoomingIn ? 1.07 : (isReceding ? 0.96 : (isHovering ? 1.022 : 1.0)))
        .offset(y: isHovering && !isZoomingIn && !isReceding ? -2 : 0)
        .opacity(isReceding ? 0.28 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
        .onHover { hovering in
            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                isHovering = hovering
            }
        }
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button("复制标签页") {
                appState.duplicateTab(tab.id, in: windowState)
            }
            Divider()
            Button("关闭标签页") {
                onClose()
            }
            Button("关闭其他标签页") {
                appState.closeOtherTabs(except: tab.id, in: windowState)
            }
            .disabled(windowState.visibleTabs.count <= 1)
        }
    }

    /// Crisp scaled miniature Start Page preview matching `active/07-tab-overview.png` Card 1.
    private var startPageMiniPreview: some View {
        let favs = Array(appState.favoriteBookmarks.prefix(16))
        return ZStack {
            SafariColors.startPageBackground

            VStack(alignment: .leading, spacing: 8) {
                if !favs.isEmpty {
                    let cols = Array(repeating: GridItem(.fixed(15), spacing: 5), count: 8)
                    LazyVGrid(columns: cols, spacing: 6) {
                        ForEach(favs) { fav in
                            miniFavoriteTile(for: fav)
                        }
                    }
                }

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(SafariColors.privacyCardBackground)
                    .frame(height: 36)
                    .overlay(alignment: .leading) {
                        Image(systemName: SafariSymbols.privacyShield)
                            .font(.system(size: 10))
                            .foregroundStyle(SafariColors.privacyShieldGreen)
                            .padding(.leading, 8)
                    }
            }
            .frame(width: 155)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private func miniFavoriteTile(for fav: BookmarkItem) -> some View {
        if let img = appState.favicon(for: fav.urlString) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 15, height: 15)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(StartPageColorHelper.color(fromHex: fav.iconColorHex) ?? StartPageColorHelper.deterministicColor(for: fav.urlString))
                Text(String(fav.title.prefix(1)).uppercased())
                    .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: 15, height: 15)
        }
    }

    @ViewBuilder
    private var cardHeaderIcon: some View {
        if tab.isStartPage {
            Image(systemName: SafariSymbols.favorites)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(Color.primary.opacity(isActiveWindow ? 0.68 : 0.40))
        } else if let img = appState.favicon(for: tab.urlString) {
            let appearance = StartPageColorHelper.faviconAppearance(for: img)
            let needsLightChip = colorScheme == .dark && !appearance.isFullBleed && !appearance.needsDarkBacking
            if needsLightChip {
                ZStack {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.white)
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(1)
                }
                .frame(width: 14, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .opacity(isActiveWindow ? 1.0 : 0.55)
            } else {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 14, height: 14)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .opacity(isActiveWindow ? 1.0 : 0.55)
            }
        }
    }
}
