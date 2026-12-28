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
                                .strokeBorder(SafariColors.focusRing, lineWidth: 2)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(.top, SafariMetrics.Toolbar.height + SafariMetrics.TabOverview.searchFieldTopInset - 2.5)
                .padding(.trailing, SafariMetrics.TabOverview.searchFieldRightInset + 4)
                .padding(.bottom, 33.5)

                // Tab Grid
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: SafariMetrics.TabOverview.gridSpacing) {
                        ForEach(filteredTabs) { tab in
                            TabOverviewCard(
                                appState: appState,
                                windowState: windowState,
                                tab: tab,
                                onSelect: {
                                    withAnimation(SafariAnimation.tabOverview) {
                                        appState.selectTab(tab.id, in: windowState)
                                        windowState.isTabOverviewVisible = false
                                    }
                                },
                                onClose: {
                                    withAnimation(SafariAnimation.tabSwitch) {
                                        appState.closeTab(tab.id, in: windowState)
                                    }
                                }
                            )
                        }

                        // New Tab `+` Card (matching 07-tab-overview.png muted rounded rectangle)
                        if searchText.isEmpty {
                            Button {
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
                            }
                            .buttonStyle(.plain)
                            .help("新建标签页")
                            .onHover { hovering in
                                withAnimation(SafariAnimation.hover) {
                                    isHoveringNewTabCard = hovering
                                }
                            }
                        }
                    }
                    .padding(.horizontal, SafariMetrics.TabOverview.gridHorizontalPadding)
                    .padding(.bottom, 40)
                }
            }
        }
        .onExitCommand {
            dismiss()
        }
    }

    private func dismiss() {
        withAnimation(SafariAnimation.tabOverview) {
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

            // Preview body
            ZStack {
                Color(nsColor: .textBackgroundColor)

                if tab.isStartPage {
                    Color(nsColor: .textBackgroundColor)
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
                    isHovering ? Color.accentColor.opacity(0.65) : SafariColors.capsuleBorder.opacity(0.6),
                    lineWidth: isHovering ? 1.5 : 0.5
                )
        }
        .shadow(color: .black.opacity(isHovering ? 0.12 : 0.04), radius: isHovering ? 8 : 3, x: 0, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: SafariMetrics.TabOverview.cardCornerRadius, style: .continuous))
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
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
