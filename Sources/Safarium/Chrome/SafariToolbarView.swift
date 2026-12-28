import AppKit
import SwiftUI

/// Transparent background NSView inside the 52pt toolbar that lets users drag the window
/// or double-click to zoom from any empty toolbar space without intercepting button clicks.
struct SafariWindowDragBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView {
        WindowDragNSView()
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}

    final class WindowDragNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.zoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}

/// Pixel-accurate macOS 26 Tahoe 52pt Modular Liquid Glass Toolbar.
/// Matches native Safari 26 exact capsule geometry, centered URL pill alignment (window-centered on Start Page
/// and Separate mode!), pure `.glassEffect(.regular, in: Capsule())` capsules, and full modular customization.
public struct SafariToolbarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var settings: BrowserSettings {
        appState.settingsStore.settings
    }

    private var intensity: Double {
        settings.glassTranslucencyIntensity
    }

    private var activeTab: TabItem? {
        windowState.activeTab
    }

    private var isSingleStartPage: Bool {
        (activeTab?.isStartPage ?? true)
            && windowState.visibleTabs.count <= 1
            && !(activeTab?.effectiveCanGoBack ?? false)
            && !(activeTab?.canGoForward ?? false)
    }

    private enum ToolbarSegment: Identifiable {
        case flexibleSpace(UUID)
        case addressBar(UUID)
        case backForward(UUID)
        case buttonCapsule(id: String, entries: [ToolbarItemEntry])

        var id: String {
            switch self {
            case .flexibleSpace(let id): return "sp-\(id.uuidString)"
            case .addressBar(let id): return "addr-\(id.uuidString)"
            case .backForward(let id): return "nav-\(id.uuidString)"
            case .buttonCapsule(let id, _): return "cap-\(id)"
            }
        }
    }

    private var segments: [ToolbarSegment] {
        var result: [ToolbarSegment] = []
        var pendingButtons: [ToolbarItemEntry] = []

        func flushPending() {
            guard !pendingButtons.isEmpty else { return }
            let id = pendingButtons.map { $0.id.uuidString }.joined(separator: "-")
            result.append(.buttonCapsule(id: id, entries: pendingButtons))
            pendingButtons.removeAll()
        }

        for entry in settings.toolbarConfig.items {
            // When floating sidebar is open, sidebar & tabGroups live inside the sidebar's top header
            if windowState.isSidebarVisible && (entry.kind == .sidebar || entry.kind == .tabGroups) {
                continue
            }
            // Match native macOS 26 Safari: hide unused Back/Forward pill on clean single-tab Start Page
            if entry.kind == .backForward && isSingleStartPage {
                continue
            }

            switch entry.kind {
            case .flexibleSpace:
                flushPending()
                result.append(.flexibleSpace(entry.id))
            case .addressBar:
                flushPending()
                result.append(.addressBar(entry.id))
            case .backForward:
                flushPending()
                result.append(.backForward(entry.id))
            case .extensions:
                // Keep Extensions in its own dedicated capsule (matching 05-webpage-separate-tabs.png)
                flushPending()
                result.append(.buttonCapsule(id: "ext-\(entry.id.uuidString)", entries: [entry]))
            default:
                let isLeadingSidebarItem = (entry.kind == .sidebar || entry.kind == .tabGroups)
                let pendingHasSidebarItem = pendingButtons.contains { $0.kind == .sidebar || $0.kind == .tabGroups }
                if !pendingButtons.isEmpty && (isLeadingSidebarItem != pendingHasSidebarItem) {
                    flushPending()
                }
                pendingButtons.append(entry)
            }
        }
        flushPending()
        return result
    }

    /// True when the address bar is centered between flexible spaces (native Safari layout),
    /// enabling exact window-center alignment just like macOS 26 Safari (`01-startpage-light.png` & `05-webpage-separate-tabs.png`).
    private var shouldCenterAddressBarInWindow: Bool {
        if settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1 {
            return false
        }
        guard let addrIdx = segments.firstIndex(where: {
            if case .addressBar = $0 { return true }
            return false
        }) else { return false }
        let hasSpaceBefore = addrIdx > 0 && {
            if case .flexibleSpace = segments[addrIdx - 1] { return true }
            return false
        }()
        let hasSpaceAfter = addrIdx + 1 < segments.count && {
            if case .flexibleSpace = segments[addrIdx + 1] { return true }
            return false
        }()
        return hasSpaceBefore && hasSpaceAfter
    }

    private var idealAddressBarWidth: CGFloat {
        if isSingleStartPage {
            // Exact measured native Safari 26 Start Page URL pill width (309 pt)
            return 309
        }
        return SafariMetrics.Toolbar.addressBarIdealWidth
    }

    public var body: some View {
        ZStack {
            SafariWindowDragBackground()

            if shouldCenterAddressBarInWindow {
                centeredNativeLayout
            } else {
                flowModularLayout
            }
        }
        .frame(height: SafariMetrics.Toolbar.height)
        .contextMenu {
            Button("自定义工具栏…") {
                windowState.isCustomizeToolbarPresented = true
            }
            Divider()
            Button {
                appState.settingsStore.settings.tabBarLayout = .separate
            } label: {
                if settings.tabBarLayout == .separate {
                    Label("独立标签栏", systemImage: "checkmark")
                } else {
                    Text("独立标签栏")
                }
            }
            Button {
                appState.settingsStore.settings.tabBarLayout = .compact
            } label: {
                if settings.tabBarLayout == .compact {
                    Label("紧凑标签栏", systemImage: "checkmark")
                } else {
                    Text("紧凑标签栏")
                }
            }
        }
    }

    // MARK: - Window-Centered Layout (Exact Native macOS 26 Safari Alignment)

    private var centeredNativeLayout: some View {
        let addrIndex = segments.firstIndex(where: {
            if case .addressBar = $0 { return true }
            return false
        }) ?? 0
        let leftSegments = segments[..<addrIndex].filter {
            if case .flexibleSpace = $0 { return false }
            return true
        }
        let rightSegments = segments[(addrIndex + 1)...].filter {
            if case .flexibleSpace = $0 { return false }
            return true
        }

        return ZStack {
            // Left and right floating glass capsule groups
            SafariGlassContainer(spacing: SafariMetrics.Toolbar.groupSpacing) {
                HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
                    if !windowState.isSidebarVisible {
                        // Traffic lights occupy x=0..92pt; HStack already has 8pt leading padding -> 84pt clear space
                        Color.clear
                            .frame(width: SafariMetrics.Window.trafficLightReservedWidth - SafariMetrics.Toolbar.horizontalEdgePadding - SafariMetrics.Toolbar.groupSpacing, height: 1)
                    }

                    ForEach(leftSegments) { segment in
                        renderSegment(segment)
                    }

                    Spacer(minLength: 12)

                    ForEach(rightSegments) { segment in
                        renderSegment(segment)
                    }
                }
                .padding(.horizontal, SafariMetrics.Toolbar.horizontalEdgePadding)
            }

            // Dead-center Unified Address / Search Pill (centered in the viewport just like Safari 26!)
            SafariAddressBarView(
                appState: appState,
                windowState: windowState,
                isCompactMode: false
            )
            .frame(width: idealAddressBarWidth)
        }
    }

    // MARK: - Full Modular Flow Layout (Compact Multi-Tab & Custom Rearrangements)

    private var flowModularLayout: some View {
        SafariGlassContainer(spacing: SafariMetrics.Toolbar.groupSpacing) {
            HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
                if !windowState.isSidebarVisible {
                    Color.clear
                        .frame(width: SafariMetrics.Window.trafficLightReservedWidth - SafariMetrics.Toolbar.horizontalEdgePadding - SafariMetrics.Toolbar.groupSpacing, height: 1)
                }

                ForEach(segments) { segment in
                    renderSegment(segment)
                }
            }
            .padding(.horizontal, SafariMetrics.Toolbar.horizontalEdgePadding)
        }
    }

    @ViewBuilder
    private func renderSegment(_ segment: ToolbarSegment) -> some View {
        switch segment {
        case .flexibleSpace:
            if settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1 {
                Spacer(minLength: 2)
                    .frame(maxWidth: 6)
            } else {
                Spacer(minLength: 6)
            }

        case .addressBar:
            if settings.tabBarLayout == .compact {
                SafariCompactTabStripView(appState: appState, windowState: windowState)
                    .layoutPriority(1)
            } else {
                SafariAddressBarView(
                    appState: appState,
                    windowState: windowState,
                    isCompactMode: false
                )
                .frame(
                    minWidth: SafariMetrics.Toolbar.addressBarMinWidth,
                    idealWidth: idealAddressBarWidth,
                    maxWidth: SafariMetrics.Toolbar.addressBarMaxWidth
                )
                .layoutPriority(1)
            }

        case .backForward:
            backForwardCapsule

        case .buttonCapsule(_, let entries):
            actionCapsule(entries: entries)
        }
    }

    // MARK: - Paired Back / Forward Capsule (73 x 36 pt)

    private var backForwardCapsule: some View {
        let canBack = activeTab?.effectiveCanGoBack ?? false
        let canForward = (activeTab?.canGoForward ?? false) || (activeTab?.isStartPage == true && activeTab?.engineHandle != nil)

        return HStack(spacing: 0) {
            Button {
                appState.goBack(in: windowState)
            } label: {
                Image(systemName: SafariSymbols.back)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(canBack ? Color.primary.opacity(0.68) : Color.primary.opacity(0.28))
                    .frame(width: 36, height: SafariMetrics.Toolbar.capsuleHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canBack)
            .help("后退 (⌘[)")
            .contextMenu {
                historyMenuContent(forward: false)
            }

            Rectangle()
                .fill(SafariColors.divider.opacity(0.32))
                .frame(width: 0.75, height: 15)

            Button {
                appState.goForward(in: windowState)
            } label: {
                Image(systemName: SafariSymbols.forward)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(canForward ? Color.primary.opacity(0.68) : Color.primary.opacity(0.28))
                    .frame(width: 36, height: SafariMetrics.Toolbar.capsuleHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canForward)
            .help("前进 (⌘])")
            .contextMenu {
                historyMenuContent(forward: true)
            }
        }
        .frame(width: SafariMetrics.Toolbar.navPillWidth, height: SafariMetrics.Toolbar.capsuleHeight)
        .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate, intensity: intensity))
    }

    @ViewBuilder
    private func historyMenuContent(forward: Bool) -> some View {
        let entries = appState.navigationHistoryEntriesForActiveTab(in: windowState)
        if entries.isEmpty {
            Text(forward ? "无前进历史记录" : "无后退历史记录")
        } else {
            ForEach(entries.prefix(12)) { entry in
                Button(entry.title.isEmpty ? SafariumURL.displayDomain(for: entry.urlString) : entry.title) {
                    appState.navigateActiveTab(to: entry.urlString, in: windowState)
                }
            }
        }
    }

    // MARK: - Grouped Floating Action Capsule

    private func actionCapsule(entries: [ToolbarItemEntry]) -> some View {
        let isSidebarGroup = entries.count == 2
            && entries.contains(where: { $0.kind == .sidebar })
            && entries.contains(where: { $0.kind == .tabGroups })

        return HStack(spacing: isSidebarGroup ? 2 : 1) {
            ForEach(entries) { entry in
                toolbarButton(for: entry.kind)
            }
        }
        .padding(.leading, isSidebarGroup ? 4 : 4)
        .padding(.trailing, isSidebarGroup ? 6 : 4)
        .frame(width: isSidebarGroup ? 75 : nil, height: SafariMetrics.Toolbar.capsuleHeight)
        .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate, intensity: intensity))
    }

    @ViewBuilder
    private func toolbarButton(for kind: ToolbarItemKind) -> some View {
        switch kind {
        case .sidebar:
            ToolbarIconButton(systemImage: SafariSymbols.sidebar, width: 38, help: "显示/隐藏边栏 (⇧⌘L)") {
                withAnimation(SafariAnimation.sidebarToggle) {
                    windowState.isSidebarVisible.toggle()
                }
            }

        case .tabGroups:
            Button {
                windowState.isTabGroupsPopoverPresented.toggle()
            } label: {
                Image(systemName: SafariSymbols.tabGroupChevron)
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(Color.primary.opacity(0.62))
                    .frame(width: 24, height: SafariMetrics.Toolbar.capsuleHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("标签页组")
            .popover(isPresented: $windowState.isTabGroupsPopoverPresented, arrowEdge: .bottom) {
                TabGroupsPopoverView(appState: appState, windowState: windowState)
            }

        case .downloads:
            Button {
                windowState.isDownloadsPopoverPresented.toggle()
            } label: {
                ZStack {
                    if let progress = appState.activeDownloadsProgress {
                        Circle()
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 2)
                            .frame(width: 21, height: 21)
                        Circle()
                            .trim(from: 0, to: CGFloat(progress))
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 21, height: 21)
                    }
                    Image(systemName: SafariSymbols.downloads)
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(appState.activeDownloadsProgress != nil ? Color.accentColor : Color.primary.opacity(0.68))
                }
                .frame(width: SafariMetrics.Toolbar.compactActionItemWidth, height: SafariMetrics.Toolbar.capsuleHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("显示下载")
            .popover(isPresented: $windowState.isDownloadsPopoverPresented, arrowEdge: .bottom) {
                DownloadsPopoverView(appState: appState)
            }

        case .share:
            ToolbarIconButton(systemImage: SafariSymbols.share, help: "共享当前页面") {
                shareActivePage()
            }

        case .newTab:
            ToolbarIconButton(systemImage: SafariSymbols.newTab, help: "新建标签页 (⌘T)") {
                withAnimation(SafariAnimation.tabSwitch) {
                    _ = appState.createTab(in: windowState, select: true)
                }
            }

        case .tabOverview:
            ToolbarIconButton(
                systemImage: SafariSymbols.tabOverview,
                isActive: windowState.isTabOverviewVisible,
                help: "显示标签页概览 (⇧⌘\\)"
            ) {
                withAnimation(SafariAnimation.tabOverview) {
                    windowState.isTabOverviewVisible.toggle()
                }
            }

        case .extensions:
            Button {
                windowState.isExtensionsPopoverPresented.toggle()
            } label: {
                Image(systemName: SafariSymbols.extensions)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(Color.primary.opacity(0.68))
                    .frame(width: 28, height: SafariMetrics.Toolbar.capsuleHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("扩展")
            .popover(isPresented: $windowState.isExtensionsPopoverPresented, arrowEdge: .bottom) {
                ExtensionsPopoverView(appState: appState, windowState: windowState)
            }

        case .bookmarks:
            ToolbarIconButton(systemImage: SafariSymbols.bookmarks, help: "显示书签") {
                withAnimation(SafariAnimation.sidebarToggle) {
                    windowState.sidebarSection = .bookmarks
                    windowState.isSidebarVisible = true
                }
            }

        case .readingList:
            ToolbarIconButton(systemImage: SafariSymbols.readingList, help: "添加到阅读列表") {
                if let tab = activeTab, !tab.isStartPage {
                    appState.addCurrentPageToReadingList(in: windowState)
                } else {
                    withAnimation(SafariAnimation.sidebarToggle) {
                        windowState.sidebarSection = .readingList
                        windowState.isSidebarVisible = true
                    }
                }
            }

        case .privateMode:
            ToolbarIconButton(systemImage: "hand.raised", help: "新建无痕浏览窗口 (⇧⌘N)") {
                _ = appState.onOpenNewWindow?(true, nil)
            }

        case .devTools:
            ToolbarIconButton(systemImage: SafariSymbols.devTools, help: "显示网页检查器 (⌥⌘I)") {
                appState.openDevTools(in: windowState)
            }

        case .backForward, .addressBar, .flexibleSpace:
            EmptyView()
        }
    }

    private func shareActivePage() {
        guard let tab = activeTab else { return }
        let shareText = tab.isStartPage ? "Safarium" : tab.urlString
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(shareText, forType: .string)

        if let url = URL(string: tab.urlString),
           !tab.isStartPage,
           let contentView = NSApp.keyWindow?.contentView
        {
            let picker = NSSharingServicePicker(items: [url])
            let rect = NSRect(x: contentView.bounds.width - 140, y: contentView.bounds.height - 52, width: 1, height: 1)
            picker.show(relativeTo: rect, of: contentView, preferredEdge: .minY)
        } else {
            windowState.showToast("已复制链接到剪贴板")
        }
    }
}

private struct PureTahoeGlassCapsule: ViewModifier {
    let isPrivate: Bool
    let intensity: Double

    @ViewBuilder
    func body(content: Content) -> some View {
        content
            .safariGlass(
                .regular,
                in: Capsule(),
                tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                interactive: true,
                intensity: intensity
            )
    }
}

private struct ToolbarIconButton: View {
    let systemImage: String
    var width: CGFloat = SafariMetrics.Toolbar.compactActionItemWidth
    var isActive: Bool = false
    let help: String
    let action: () -> Void

    @State private var isHovering: Bool = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(isActive ? Color.accentColor : Color.primary.opacity(isHovering ? 0.85 : 0.68))
                .frame(width: width, height: 28)
                .background {
                    if isHovering || isActive {
                        Capsule()
                            .fill(SafariColors.capsuleHoverBackground)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
        }
    }
}
