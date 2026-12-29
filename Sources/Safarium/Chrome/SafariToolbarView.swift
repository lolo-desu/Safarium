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

/// Retains the active `NSSharingServicePicker` and injects Safari's native custom share actions
/// (`拷贝链接`, `添加书签`, `添加到阅读列表`) alongside macOS system sharing services without ever
/// overwriting the clipboard unless the user explicitly clicks `拷贝链接`.
@MainActor
private final class SafariSharingCoordinator: NSObject, NSSharingServicePickerDelegate {
    private var activePicker: NSSharingServicePicker?
    private var shareURLString: String = ""
    private var onCopyLink: (() -> Void)?
    private var onAddBookmark: (() -> Void)?
    private var onAddToReadingList: (() -> Void)?

    func present(
        url: URL,
        urlString: String,
        relativeTo anchorView: NSView,
        onCopyLink: @escaping () -> Void,
        onAddBookmark: @escaping () -> Void,
        onAddToReadingList: @escaping () -> Void
    ) {
        self.shareURLString = urlString
        self.onCopyLink = onCopyLink
        self.onAddBookmark = onAddBookmark
        self.onAddToReadingList = onAddToReadingList

        let picker = NSSharingServicePicker(items: [url])
        picker.delegate = self
        self.activePicker = picker

        // Anchor directly beneath the Share toolbar button regardless of flippedness
        let edge: NSRectEdge = anchorView.isFlipped ? .maxY : .minY
        picker.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: edge)
    }

    nonisolated func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        sharingServicesForItems items: [Any],
        proposedSharingServices proposedServices: [NSSharingService]
    ) -> [NSSharingService] {
        var custom: [NSSharingService] = []

        let copyIcon = NSImage(systemSymbolName: "link", accessibilityDescription: "拷贝链接") ?? NSImage()
        let copyService = NSSharingService(title: "拷贝链接", image: copyIcon, alternateImage: nil) { [weak self] in
            Task { @MainActor in self?.onCopyLink?() }
        }
        custom.append(copyService)

        let bookmarkIcon = NSImage(systemSymbolName: "book", accessibilityDescription: "添加书签") ?? NSImage()
        let bookmarkService = NSSharingService(title: "添加书签", image: bookmarkIcon, alternateImage: nil) { [weak self] in
            Task { @MainActor in self?.onAddBookmark?() }
        }
        custom.append(bookmarkService)

        let rlIcon = NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: "添加到阅读列表") ?? NSImage()
        let rlService = NSSharingService(title: "添加到阅读列表", image: rlIcon, alternateImage: nil) { [weak self] in
            Task { @MainActor in self?.onAddToReadingList?() }
        }
        custom.append(rlService)

        // Filter out macOS's built-in "Add to Reading List" service so our Safarium Reading List action isn't duplicated
        var excludedTitles: Set<String> = [
            "添加到阅读列表",
            "添加到“阅读列表”",
            "加入阅读列表",
            "Add to Reading List",
        ]
        if let builtInReadingList = NSSharingService(named: .addToSafariReadingList) {
            excludedTitles.insert(builtInReadingList.title)
            excludedTitles.insert(builtInReadingList.menuItemTitle)
        }
        let filteredProposed = proposedServices.filter { service in
            !excludedTitles.contains(service.title) && !excludedTitles.contains(service.menuItemTitle)
        }

        return custom + filteredProposed
    }

    nonisolated func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        didChoose service: NSSharingService?
    ) {
        Task { @MainActor [weak self] in
            self?.activePicker = nil
        }
    }
}

/// Non-interactive anchor `NSView` attached directly behind the Share toolbar button so
/// `NSSharingServicePicker` opens cleanly right beneath the Share icon.
private final class ShareAnchorBox: ObservableObject {
    weak var view: NSView?
}

private struct ShareAnchorView: NSViewRepresentable {
    let box: ShareAnchorBox

    final class PassThroughAnchorNSView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> PassThroughAnchorNSView {
        let v = PassThroughAnchorNSView()
        box.view = v
        return v
    }

    func updateNSView(_ nsView: PassThroughAnchorNSView, context: Context) {
        box.view = nsView
    }
}

/// Pixel-accurate macOS 26 Tahoe 52pt Modular Liquid Glass Toolbar.
/// Matches native Safari 26 exact capsule geometry, centered URL pill alignment (window-centered on Start Page
/// and Separate mode!), pure `.glassEffect(.regular, in: Capsule())` capsules, and full modular customization.
public struct SafariToolbarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var shareAnchorBox = ShareAnchorBox()
    @State private var sharingCoordinator = SafariSharingCoordinator()

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var settings: BrowserSettings {
        appState.settingsStore.settings
    }

    private var activeTab: TabItem? {
        windowState.activeTab
    }

    private var canGoBack: Bool {
        activeTab?.effectiveCanGoBack ?? false
    }

    private var canGoForward: Bool {
        (activeTab?.canGoForward ?? false) || (activeTab?.isStartPage == true && activeTab?.engineHandle != nil)
    }

    /// Native macOS 26 Safari Compact mode collapses `[< | >]` to a single `36×36pt` circular Back `<` capsule
    /// on ANY webpage tab (including single-tab!) whenever there is no forward history (`!canGoForward`),
    /// smoothly expanding back to paired `[< | >]` when forward history exists (`canGoForward == true`),
    /// on a fresh single-tab Start Page (`active/01`, `02`), or in Separate tab bar mode (`active/05`).
    private var usesCompactSingleBackButton: Bool {
        settings.tabBarLayout == .compact && !canGoForward && !isSingleStartPage
    }

    private var isSingleStartPage: Bool {
        (activeTab?.isStartPage ?? true)
            && windowState.visibleTabs.count <= 1
            && !canGoBack
            && !canGoForward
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
            // Match native macOS 26 Safari: hide Extensions capsule when no extensions are installed
            if entry.kind == .extensions && settings.extensions.isEmpty && !windowState.isCustomizeToolbarPresented {
                continue
            }
            // Match native macOS 26 Safari (`active/01`, `02`, `04`, `05`): auto-hide Downloads button when list is empty
            if entry.kind == .downloads
                && appState.downloads.isEmpty
                && !windowState.isDownloadsPopoverPresented
                && !windowState.isCustomizeToolbarPresented
            {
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
        // Exact native macOS 26 Safari active Start Page (`active/01`, `02`) & Separate (`active/05`) pill width = 512 pt
        SafariMetrics.Toolbar.addressBarIdealWidth
    }

    public var body: some View {
        GeometryReader { proxy in
            let availableWidth = proxy.size.width
            ZStack {
                SafariWindowDragBackground()

                if shouldCenterAddressBarInWindow,
                   let centeredWidth = computedCenteredAddressBarWidth(for: availableWidth)
                {
                    centeredNativeLayout(addressBarWidth: centeredWidth)
                } else {
                    flowModularLayout
                }
            }
        }
        .frame(height: SafariMetrics.Toolbar.height)
        .contextMenu {
            Button("自定义工具栏…") {
                windowState.isCustomizeToolbarPresented = true
            }
        }
    }

    /// Computes exact width of each toolbar segment so the centered address bar never collides with
    /// left or right capsules at narrow widths (`800pt`) or when the `242pt` floating sidebar is open.
    private func estimatedWidth(of segment: ToolbarSegment) -> CGFloat {
        switch segment {
        case .flexibleSpace, .addressBar:
            return 0
        case .backForward:
            return usesCompactSingleBackButton ? SafariMetrics.Toolbar.capsuleHeight : SafariMetrics.Toolbar.navPillWidth
        case .buttonCapsule(_, let entries):
            let isSidebarGroup = entries.count == 2
                && entries.contains(where: { $0.kind == .sidebar })
                && entries.contains(where: { $0.kind == .tabGroups })
            if isSidebarGroup { return SafariMetrics.Toolbar.sidebarGroupWidth }
            if entries.count == 1 && entries[0].kind == .extensions { return 36 }
            let itemsW = entries.reduce(CGFloat(0)) { sum, entry in
                switch entry.kind {
                case .sidebar: return sum + 36
                case .tabGroups: return sum + 22
                case .extensions: return sum + 28
                case .downloads: return sum + 36
                case .share: return sum + 34
                case .newTab: return sum + 38
                case .tabOverview: return sum + 35
                default: return sum + SafariMetrics.Toolbar.compactActionItemWidth
                }
            }
            return itemsW + 8
        }
    }

    private func computedCenteredAddressBarWidth(for totalWidth: CGFloat) -> CGFloat? {
        guard let addrIndex = segments.firstIndex(where: {
            if case .addressBar = $0 { return true }
            return false
        }) else { return nil }

        let leftSegments = segments[..<addrIndex].filter {
            if case .flexibleSpace = $0 { return false }
            return true
        }
        let rightSegments = segments[(addrIndex + 1)...].filter {
            if case .flexibleSpace = $0 { return false }
            return true
        }

        let spacing = SafariMetrics.Toolbar.groupSpacing
        let edgePad = SafariMetrics.Toolbar.horizontalEdgePadding

        var leftOccupied: CGFloat = windowState.isSidebarVisible
            ? edgePad
            : SafariMetrics.Window.trafficLightReservedWidth
        for (idx, seg) in leftSegments.enumerated() {
            leftOccupied += estimatedWidth(of: seg)
            if idx + 1 < leftSegments.count {
                leftOccupied += spacing
            }
        }

        var rightOccupied: CGFloat = edgePad
        for (idx, seg) in rightSegments.enumerated() {
            rightOccupied += estimatedWidth(of: seg)
            if idx + 1 < rightSegments.count {
                rightOccupied += spacing
            }
        }

        let clearance: CGFloat = 12
        let symmetricMargin = max(leftOccupied, rightOccupied) + clearance
        let maxCenteredWidth = totalWidth - 2 * symmetricMargin

        if maxCenteredWidth >= idealAddressBarWidth {
            return idealAddressBarWidth
        }
        if maxCenteredWidth >= SafariMetrics.Toolbar.addressBarMinWidth {
            return floor(maxCenteredWidth)
        }
        // Too narrow for symmetrical centering without colliding with side capsules -> fall back to flowModularLayout
        return nil
    }

    // MARK: - Window-Centered Layout (Exact Native macOS 26 Safari Alignment)

    private func centeredNativeLayout(addressBarWidth: CGFloat) -> some View {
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

        return SafariGlassContainer(spacing: SafariMetrics.Toolbar.groupSpacing) {
            ZStack {
                // Left and right floating glass capsule groups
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

                // Dead-center Unified Address / Search Pill (centered in the viewport just like Safari 26!)
                if settings.tabBarLayout == .compact {
                    // Single-tab Compact outer track capsule (`36pt`, `r=18pt`, `3.0pt` concentric gap around `30pt` pill — Photo A!)
                    // Zero outer frame size jump when focusing/unfocusing on Start Page or single webpage!
                    let trackFill = colorScheme == .dark
                        ? Color.white.opacity(0.085)
                        : Color.black.opacity(0.058)
                    let edgePad = SafariMetrics.TabBar.compactTrackEdgeInset

                    SafariAddressBarView(
                        appState: appState,
                        windowState: windowState,
                        isCompactMode: true
                    )
                    .frame(height: SafariMetrics.TabBar.compactActiveHeight)
                    .padding(edgePad)
                    .frame(width: addressBarWidth, height: SafariMetrics.TabBar.compactTrackHeight)
                    .background {
                        ZStack {
                            Capsule()
                                .fill(trackFill)
                            if windowState.isPrivate {
                                Capsule()
                                    .fill(SafariColors.privateModeChromeTint.opacity(0.28))
                            }
                        }
                        .shadow(
                            color: Color.black.opacity(colorScheme == .dark ? 0.18 : 0.04),
                            radius: 6,
                            x: 0,
                            y: 1.5
                        )
                        .allowsHitTesting(false)
                    }
                } else {
                    SafariAddressBarView(
                        appState: appState,
                        windowState: windowState,
                        isCompactMode: false
                    )
                    .frame(width: addressBarWidth)
                }
            }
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
                // Allow flanking spacers to center 2–3 tab Compact tracks gracefully (Fig 4),
                // while compressing cleanly to 2pt when 4+ tabs request full width.
                Spacer(minLength: 2)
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
                    minWidth: 140,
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

    // MARK: - Paired Back / Forward Capsule (36pt circular in Compact when !canForward, 73pt paired otherwise)

    private var backForwardCapsule: some View {
        let canBack = canGoBack
        let canForward = canGoForward

        return Group {
            if usesCompactSingleBackButton {
                Button {
                    appState.goBack(in: windowState)
                } label: {
                    Image(systemName: SafariSymbols.back)
                        .font(.system(size: SafariMetrics.ToolbarIcons.navChevronSize, weight: .medium))
                        .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: canBack, colorScheme: colorScheme))
                        .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canBack)
                .help("后退 (⌘[)")
                .contextMenu {
                    historyMenuContent(forward: false)
                }
                .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
                .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate))
            } else {
                HStack(spacing: 0) {
                    Button {
                        appState.goBack(in: windowState)
                    } label: {
                        Image(systemName: SafariSymbols.back)
                            .font(.system(size: SafariMetrics.ToolbarIcons.navChevronSize, weight: .medium))
                            .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: canBack, colorScheme: colorScheme))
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
                        .fill(SafariColors.divider.opacity(isActiveWindow ? 0.36 : 0.22))
                        .frame(width: 0.75, height: 15)

                    Button {
                        appState.goForward(in: windowState)
                    } label: {
                        Image(systemName: SafariSymbols.forward)
                            .font(.system(size: SafariMetrics.ToolbarIcons.navChevronSize, weight: .medium))
                            .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: canForward, colorScheme: colorScheme))
                            .offset(x: -2.0)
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
                .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate))
            }
        }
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
        // Left [Sidebar|v] (`68pt`, x=92..160): leading=6, sidebar=36 (cx=24.0), tabGroups=22 (cx=53.0), trailing=4 -> pitch=29.0pt (4x verified 0.0-0.5pt)
        // Right [Share|+|Overview] (`115pt`, x=1127..1242): leading=4, share=34 (+0.5x/-1.5y optical), newTab=38, overview=35, trailing=4 -> 0.0pt locked at 4x!
        let leadingPad: CGFloat = isSidebarGroup ? 6 : 4
        let trailingPad: CGFloat = isSidebarGroup ? 4 : 4

        return HStack(spacing: 0) {
            ForEach(entries) { entry in
                toolbarButton(for: entry.kind)
            }
        }
        .padding(.leading, leadingPad)
        .padding(.trailing, trailingPad)
        .frame(width: isSidebarGroup ? SafariMetrics.Toolbar.sidebarGroupWidth : nil, height: SafariMetrics.Toolbar.capsuleHeight)
        .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate))
    }

    @ViewBuilder
    private func toolbarButton(for kind: ToolbarItemKind) -> some View {
        switch kind {
        case .sidebar:
            ToolbarIconButton(
                systemImage: SafariSymbols.sidebar,
                width: 36,
                iconSize: SafariMetrics.ToolbarIcons.sidebarSize,
                iconWeight: .medium,
                help: "显示/隐藏边栏 (⇧⌘L)"
            ) {
                withAnimation(SafariAnimation.sidebarToggle) {
                    windowState.isSidebarVisible.toggle()
                }
            }

        case .tabGroups:
            Button {
                windowState.isTabGroupsPopoverPresented.toggle()
            } label: {
                Image(systemName: SafariSymbols.tabGroupChevron)
                    .font(.system(size: SafariMetrics.ToolbarIcons.tabGroupChevronSize, weight: .semibold))
                    .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: colorScheme))
                    .frame(width: 22, height: SafariMetrics.Toolbar.capsuleHeight)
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
                            .frame(width: 22, height: 22)
                        Circle()
                            .trim(from: 0, to: CGFloat(progress))
                            .stroke(SafariColors.controlAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 22, height: 22)
                    }
                    Image(systemName: SafariSymbols.downloads)
                        .font(.system(size: 16.5, weight: .medium))
                        .foregroundStyle(
                            appState.activeDownloadsProgress != nil
                                ? SafariColors.controlAccent
                                : SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: colorScheme)
                        )
                }
                .frame(width: 36, height: SafariMetrics.Toolbar.capsuleHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("显示下载")
            .popover(isPresented: $windowState.isDownloadsPopoverPresented, arrowEdge: .bottom) {
                DownloadsPopoverView(appState: appState)
            }

        case .share:
            let canShare = !(activeTab?.isStartPage ?? true)
            ToolbarIconButton(
                systemImage: SafariSymbols.share,
                width: 34,
                iconSize: 16.5,
                iconWeight: .medium,
                iconOffset: CGSize(width: 0.5, height: -1.5),
                isEnabled: canShare,
                help: "共享当前页面"
            ) {
                shareActivePage()
            }
            .background(ShareAnchorView(box: shareAnchorBox))

        case .newTab:
            ToolbarIconButton(
                systemImage: SafariSymbols.newTab,
                width: 38,
                iconSize: 17.0,
                iconWeight: .medium,
                help: "新建标签页 (⌘T)"
            ) {
                withAnimation(SafariAnimation.tabSwitch) {
                    _ = appState.createTab(in: windowState, select: true)
                }
            }

        case .tabOverview:
            ToolbarIconButton(
                systemImage: SafariSymbols.tabOverview,
                width: 35,
                iconSize: 16.5,
                iconWeight: .medium,
                isActive: windowState.isTabOverviewVisible,
                help: "显示标签页概览 (⇧⌘\\)"
            ) {
                if !windowState.isTabOverviewVisible {
                    appState.captureActiveTabThumbnail(in: windowState)
                }
                // Let TabOverviewView's Hero card geometry animation drive enter/exit motion cleanly
                windowState.isTabOverviewVisible.toggle()
            }

        case .extensions:
            Button {
                windowState.isExtensionsPopoverPresented.toggle()
            } label: {
                Image(systemName: SafariSymbols.extensions)
                    .font(.system(size: 16.0, weight: .medium))
                    .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: colorScheme))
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
        guard let tab = activeTab, !tab.isStartPage, let url = URL(string: tab.urlString) else { return }
        guard let anchorView = shareAnchorBox.view ?? NSApp.keyWindow?.contentView else { return }

        let urlString = tab.urlString
        let pageTitle = tab.displayTitle

        sharingCoordinator.present(
            url: url,
            urlString: urlString,
            relativeTo: anchorView,
            onCopyLink: {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(urlString, forType: .string)
                windowState.showToast("已拷贝链接")
            },
            onAddBookmark: {
                appState.addBookmark(title: pageTitle, urlString: urlString)
                windowState.showToast("已添加到书签")
            },
            onAddToReadingList: {
                appState.addCurrentPageToReadingList(in: windowState)
            }
        )
    }
}

private struct PureTahoeGlassCapsule: ViewModifier {
    let isPrivate: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        content
            .safariGlass(
                .regular,
                in: Capsule(),
                tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                interactive: true
            )
    }
}

private struct ToolbarIconButton: View {
    let systemImage: String
    var width: CGFloat = SafariMetrics.Toolbar.compactActionItemWidth
    var iconSize: CGFloat = SafariMetrics.ToolbarIcons.actionSize
    var iconWeight: Font.Weight = .medium
    var iconOffset: CGSize = .zero
    var isActive: Bool = false
    var isEnabled: Bool = true
    let help: String
    let action: () -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: iconWeight))
                .foregroundStyle(
                    isActive
                        ? (isActiveWindow ? SafariColors.controlAccent : SafariColors.toolbarIcon(isActiveWindow: false, isEnabled: true, colorScheme: colorScheme))
                        : SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: isEnabled, colorScheme: colorScheme)
                )
                .offset(iconOffset)
                .frame(width: width, height: 28)
                .background {
                    if (isHovering && isEnabled) || isActive {
                        Capsule()
                            .fill(SafariColors.capsuleHoverBackground)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(help)
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
        }
    }
}
