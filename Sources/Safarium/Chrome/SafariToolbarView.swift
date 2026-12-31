import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
        relativeTo rect: NSRect,
        of anchorView: NSView,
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
        picker.show(relativeTo: rect, of: anchorView, preferredEdge: edge)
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

/// Retains callbacks and presents a genuine native macOS 26 system `NSMenu` beneath the
/// `[Sidebar | v]` chevron button (matching `docs/safari-ref/active/19-tabgroups-dropdown-menu.png`).
@MainActor
private final class SafariTabGroupsMenuCoordinator: NSObject {
    private final class ActionBox: NSObject {
        let handler: @MainActor () -> Void
        init(_ handler: @escaping @MainActor () -> Void) { self.handler = handler }
    }

    func present(
        appState: AppState,
        windowState: BrowserWindowState,
        buttonFrameInRoot: CGRect,
        in contentView: NSView
    ) {
        let menu = NSMenu(title: "标签页组")
        menu.autoenablesItems = false

        let ungroupedTabs = windowState.tabs.filter { $0.groupId == nil }
        let isOnlyStartPage = ungroupedTabs.count <= 1 && (ungroupedTabs.first?.isStartPage ?? true)
        let ungroupedTitle = isOnlyStartPage ? "起始页" : "\(ungroupedTabs.count)个标签页"

        let ungroupedItem = makeMenuItem(title: ungroupedTitle, systemImage: nil) {
            appState.selectTabGroup(nil, in: windowState)
        }
        ungroupedItem.state = windowState.selectedTabGroupId == nil ? .on : .off
        menu.addItem(ungroupedItem)

        for group in appState.tabGroups {
            let groupId = group.id
            let item = makeMenuItem(title: group.name, systemImage: nil) {
                appState.selectTabGroup(groupId, in: windowState)
            }
            item.state = windowState.selectedTabGroupId == groupId ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let targetWindow = contentView.window
        let newEmptyItem = makeMenuItem(title: "新建空标签页组", systemImage: nil) { [weak self, weak targetWindow] in
            self?.promptAndCreateTabGroup(
                title: "新建空标签页组",
                defaultName: "未命名",
                moveUngroupedTabs: false,
                appState: appState,
                windowState: windowState,
                window: targetWindow ?? NSApp.keyWindow
            )
        }
        menu.addItem(newEmptyItem)

        if !isOnlyStartPage {
            let moveTitle = "将\(ungroupedTabs.count)个标签页创建为新标签页组"
            let moveItem = makeMenuItem(title: moveTitle, systemImage: "plus.square.on.square") { [weak self, weak targetWindow] in
                self?.promptAndCreateTabGroup(
                    title: moveTitle,
                    defaultName: "未命名",
                    moveUngroupedTabs: true,
                    appState: appState,
                    windowState: windowState,
                    window: targetWindow ?? NSApp.keyWindow
                )
            }
            menu.addItem(moveItem)
        }

        // Convert top-left `SafariWindowRoot` button rect cleanly into `contentView` coordinates
        // (100% immune to macOS 26 `.glassEffect()` NSView portal detaching & non-flipped contentView!)
        let rect = (buttonFrameInRoot.width > 4 && buttonFrameInRoot.height > 4)
            ? buttonFrameInRoot
            : CGRect(x: 134, y: 8, width: 22, height: 36)
        let menuX = rect.minX - 4
        let topFromWindowTop = rect.maxY + 4
        let menuY: CGFloat = contentView.isFlipped
            ? topFromWindowTop
            : (contentView.bounds.height - topFromWindowTop)
        menu.popUp(positioning: nil, at: NSPoint(x: menuX, y: menuY), in: contentView)
    }

    private func makeMenuItem(
        title: String,
        systemImage: String?,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(handleMenuItem(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ActionBox(action)
        if let systemImage, let img = NSImage(systemSymbolName: systemImage, accessibilityDescription: title) {
            img.isTemplate = true
            item.image = img
        }
        return item
    }

    @objc private func handleMenuItem(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? ActionBox else { return }
        box.handler()
    }

    private func promptAndCreateTabGroup(
        title: String,
        defaultName: String,
        moveUngroupedTabs: Bool,
        appState: AppState,
        windowState: BrowserWindowState,
        window: NSWindow?
    ) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "输入新标签页组的名称："
        alert.addButton(withTitle: "创建")
        alert.addButton(withTitle: "取消")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        input.placeholderString = defaultName
        input.stringValue = ""
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            let trimmed = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let groupName = trimmed.isEmpty ? defaultName : trimmed
            let group = appState.createTabGroup(name: groupName)
            if moveUngroupedTabs {
                for idx in windowState.tabs.indices where windowState.tabs[idx].groupId == nil {
                    windowState.tabs[idx].groupId = group.id
                }
            }
            appState.selectTabGroup(group.id, in: windowState)
        }

        if let window {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }
}

/// Non-interactive anchor `NSView` & non-`@Published` button frame cache attached behind toolbar buttons
/// (`Share`, `TabGroups`) so native `NSSharingServicePicker` and `NSMenu` open right beneath the icon
/// with ZERO SwiftUI re-renders when button geometry updates during animations or window resizes.
private final class ToolbarAnchorBox: ObservableObject {
    weak var view: NSView?
    var tabGroupsButtonFrame: CGRect = .zero
    var shareButtonFrame: CGRect = .zero
    var extensionsButtonFrame: CGRect = .zero
    var extensionActionFrames: [String: CGRect] = [:]

    private static func rectChanged(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) > 0.5
            || abs(lhs.origin.y - rhs.origin.y) > 0.5
            || abs(lhs.size.width - rhs.size.width) > 0.5
            || abs(lhs.size.height - rhs.size.height) > 0.5
    }

    func updateTabGroupsFrame(_ newRect: CGRect) {
        guard newRect.width > 4, newRect.height > 4 else { return }
        if Self.rectChanged(tabGroupsButtonFrame, newRect) {
            tabGroupsButtonFrame = newRect
        }
    }

    func updateShareFrame(_ newRect: CGRect) {
        guard newRect.width > 4, newRect.height > 4 else { return }
        if Self.rectChanged(shareButtonFrame, newRect) {
            shareButtonFrame = newRect
        }
    }

    func updateExtensionsButtonFrame(_ newRect: CGRect) {
        guard newRect.width > 4, newRect.height > 4 else { return }
        if Self.rectChanged(extensionsButtonFrame, newRect) {
            extensionsButtonFrame = newRect
        }
    }

    func updateExtensionActionFrame(_ newRect: CGRect, for extensionId: String) {
        guard newRect.width > 4, newRect.height > 4 else { return }
        if let existing = extensionActionFrames[extensionId], !Self.rectChanged(existing, newRect) {
            return
        }
        extensionActionFrames[extensionId] = newRect
    }
}

private struct ToolbarAnchorView: NSViewRepresentable {
    let box: ToolbarAnchorBox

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

    @StateObject private var toolbarRootAnchorBox = ToolbarAnchorBox()
    @State private var sharingCoordinator = SafariSharingCoordinator()
    @State private var tabGroupsMenuCoordinator = SafariTabGroupsMenuCoordinator()
    @State private var activeDropTargetEntryId: UUID? = nil
    @State private var isDropTargetAtEnd: Bool = false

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
        if windowState.isTabOverviewVisible { return false }
        return activeTab?.effectiveCanGoBack ?? false
    }

    private var canGoForward: Bool {
        if windowState.isTabOverviewVisible { return false }
        #if SAFARIUM_NATIVE_FRAMEWORK
        return activeTab?.canGoForward ?? false
        #else
        return (activeTab?.canGoForward ?? false) || (activeTab?.isStartPage == true && activeTab?.engineHandle != nil)
        #endif
    }

    /// Native macOS 26 Safari Compact mode collapses `[< | >]` to a single `36×36pt` circular Back `<` capsule
    /// on ANY webpage tab (including single-tab!) whenever there is no forward history (`!canGoForward`),
    /// smoothly expanding back to paired `[< | >]` when forward history exists (`canGoForward == true`),
    /// on a fresh single-tab Start Page (`active/01`, `02`), in Tab Overview (`07`), or in Separate tab bar mode (`active/05`).
    private var usesCompactSingleBackButton: Bool {
        !windowState.isTabOverviewVisible && settings.tabBarLayout == .compact && !canGoForward && !isSingleStartPage
    }

    private var isSingleStartPage: Bool {
        (activeTab?.isStartPage ?? true)
            && windowState.visibleTabs.count <= 1
            && !canGoBack
            && !canGoForward
    }

    private enum ToolbarSegment: Identifiable {
        case flexibleSpace(UUID)
        case fixedSpace(UUID)
        case addressBar(UUID)
        case backForward(UUID)
        case pinnedExtensions
        case extensionsPopoverButton(UUID)
        case buttonCapsule(id: String, entries: [ToolbarItemEntry])

        var id: String {
            switch self {
            case .flexibleSpace(let id): return "sp-\(id.uuidString)"
            case .fixedSpace(let id): return "fsp-\(id.uuidString)"
            case .addressBar(let id): return "addr-\(id.uuidString)"
            case .backForward(let id): return "nav-\(id.uuidString)"
            case .pinnedExtensions: return "pinned-ext"
            case .extensionsPopoverButton(let id): return "ext-\(id.uuidString)"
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

        let hasPinnedNative = !windowState.pinnedNativeExtensions.isEmpty
        var insertedPinnedNative = false

        for entry in settings.toolbarConfig.items {
            // When floating sidebar is open, sidebar & tabGroups live inside the sidebar's top header
            if windowState.isSidebarVisible && (entry.kind == .sidebar || entry.kind == .tabGroups) {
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
            case .space:
                flushPending()
                result.append(.fixedSpace(entry.id))
            case .addressBar:
                flushPending()
                result.append(.addressBar(entry.id))
            case .backForward:
                flushPending()
                result.append(.backForward(entry.id))
                // Show explicitly pinned native Chrome extension icons right after Back/Forward
                // (default is empty -> 0.00pt diff; puzzle button is strictly opt-in via Customize Toolbar!).
                if hasPinnedNative && !insertedPinnedNative {
                    result.append(.pinnedExtensions)
                    insertedPinnedNative = true
                }
            case .extensions:
                // Optional Extensions puzzle button (ONLY shown when user adds `扩展` via Customize Toolbar)
                flushPending()
                result.append(.extensionsPopoverButton(entry.id))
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
        if hasPinnedNative && !insertedPinnedNative {
            result.append(.pinnedExtensions)
        }
        return result
    }

    /// True when the address bar is centered between flexible spaces (native Safari layout),
    /// enabling exact window-center alignment just like macOS 26 Safari (`01-startpage-light.png` & `05-webpage-separate-tabs.png`).
    private var shouldCenterAddressBarInWindow: Bool {
        if windowState.isTabOverviewVisible {
            return true
        }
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

    private var effectiveToolbarColorScheme: ColorScheme {
        if (activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible,
           let adaptive = appState.settingsStore.adaptiveBackgroundColorScheme
        {
            return adaptive
        }
        return colorScheme
    }

    public var body: some View {
        GeometryReader { proxy in
            let availableWidth = proxy.size.width
            ZStack {
                SafariWindowDragBackground()

                if windowState.isCustomizeToolbarPresented {
                    customizeDropToolbarLayout
                } else if shouldCenterAddressBarInWindow,
                          let centeredWidth = computedCenteredAddressBarWidth(for: availableWidth)
                {
                    centeredNativeLayout(addressBarWidth: centeredWidth)
                } else {
                    flowModularLayout
                }
            }
            .background(ToolbarAnchorView(box: toolbarRootAnchorBox))
        }
        .frame(height: SafariMetrics.Toolbar.height)
        .environment(\.colorScheme, effectiveToolbarColorScheme)
        .contextMenu {
            Button("自定义工具栏…") {
                if windowState.isTabOverviewVisible {
                    windowState.isTabOverviewVisible = false
                }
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
        case .fixedSpace:
            return 24
        case .backForward:
            let base = usesCompactSingleBackButton ? SafariMetrics.Toolbar.capsuleHeight : SafariMetrics.Toolbar.navPillWidth
            let extraGap: CGFloat = windowState.isSidebarVisible ? 0 : max(0, SafariMetrics.ToolbarIcons.leftToNavCapsuleGap - SafariMetrics.Toolbar.groupSpacing)
            return base + extraGap
        case .pinnedExtensions:
            let pinnedCount = windowState.pinnedNativeExtensions.count
            guard pinnedCount > 0 else { return 0 }
            let gap = SafariMetrics.Toolbar.groupSpacing
            return CGFloat(pinnedCount) * SafariMetrics.Toolbar.capsuleHeight + CGFloat(max(0, pinnedCount - 1)) * gap
        case .extensionsPopoverButton:
            return SafariMetrics.Toolbar.capsuleHeight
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
                case .newTab: return sum + 36
                case .tabOverview: return sum + 36
                default: return sum + SafariMetrics.Toolbar.compactActionItemWidth
                }
            }
            return itemsW + 6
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

        let isFullscreenIdle = windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed
        let leadingPad = (isFullscreenIdle && !windowState.isSidebarVisible)
            ? SafariMetrics.Fullscreen.idleLeadingPadding
            : edgePad
        let hideTrafficLightSpacer = windowState.isSidebarVisible || isFullscreenIdle
        var leftOccupied: CGFloat = hideTrafficLightSpacer
            ? leadingPad
            : SafariMetrics.Fullscreen.hoverLeadingPadding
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

        let isFullscreenIdle = windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed
        let leadingEdgePad = (isFullscreenIdle && !windowState.isSidebarVisible)
            ? SafariMetrics.Fullscreen.idleLeadingPadding
            : SafariMetrics.Toolbar.horizontalEdgePadding

        return SafariGlassContainer(spacing: SafariMetrics.Toolbar.groupSpacing) {
            ZStack {
                // Left and right floating glass capsule groups
                HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
                    if !windowState.isSidebarVisible && !isFullscreenIdle {
                        // Traffic lights occupy x=0..92pt; HStack already has 8pt leading padding -> 76pt slot + 8pt spacing
                        if windowState.isWindowFullscreen && windowState.isFullscreenMenuBarRevealed {
                            FullscreenTrafficLightsView()
                                .frame(width: SafariMetrics.Fullscreen.hoverLeadingPadding - leadingEdgePad - SafariMetrics.Toolbar.groupSpacing, height: SafariMetrics.Toolbar.height, alignment: .leading)
                        } else {
                            Color.clear
                                .frame(width: SafariMetrics.Fullscreen.hoverLeadingPadding - leadingEdgePad - SafariMetrics.Toolbar.groupSpacing, height: 1)
                        }
                    }

                    ForEach(leftSegments) { segment in
                        renderSegment(segment)
                    }

                    Spacer(minLength: 12)

                    ForEach(rightSegments) { segment in
                        renderSegment(segment)
                    }
                }
                .padding(.leading, leadingEdgePad)
                .padding(.trailing, SafariMetrics.Toolbar.horizontalEdgePadding)
                .animation(.easeInOut(duration: 0.20), value: windowState.isFullscreenMenuBarRevealed)

                // Dead-center Unified Address / Search Pill (centered in the viewport just like Safari 26!)
                if windowState.isTabOverviewVisible {
                    // Match native macOS 26 Safari Tab Overview (`docs/safari-ref/active/07-tab-overview.png`):
                    // clean centered `512×36pt` glass placeholder pill instead of the Compact tab strip.
                    HStack(spacing: 6) {
                        Image(systemName: SafariSymbols.search)
                            .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                            .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                        Text("搜索或输入网站名称")
                            .font(SafariTypography.urlBar)
                            .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                    }
                    .frame(width: addressBarWidth, height: SafariMetrics.Toolbar.addressBarHeight)
                    .safariGlass(
                        .activeCapsule,
                        in: Capsule(),
                        tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil,
                        interactive: false
                    )
                    .allowsHitTesting(false)
                } else if settings.tabBarLayout == .compact {
                    // Single-tab Compact outer track capsule (`36pt`, `r=18pt`, `3.0pt` concentric gap around `30pt` pill — Photo A!)
                    // Zero outer frame size jump when focusing/unfocusing on Start Page or single webpage!
                    let trackFill = effectiveToolbarColorScheme == .dark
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
                            color: Color.black.opacity(effectiveToolbarColorScheme == .dark ? 0.18 : 0.04),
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
        // In Compact multi-tab mode, `SafariCompactTabStripView` already expands to `.infinity` and centers
        // 2-3 tab tracks internally; skipping `.flexibleSpace` avoids an extra 10pt double-gap on L/R edges!
        let displaySegments: [ToolbarSegment] = (settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1)
            ? segments.filter {
                if case .flexibleSpace = $0 { return false }
                return true
            }
            : segments

        let isFullscreenIdle = windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed
        let leadingEdgePad = (isFullscreenIdle && !windowState.isSidebarVisible)
            ? SafariMetrics.Fullscreen.idleLeadingPadding
            : SafariMetrics.Toolbar.horizontalEdgePadding

        return SafariGlassContainer(spacing: SafariMetrics.Toolbar.groupSpacing) {
            HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
                if !windowState.isSidebarVisible && !isFullscreenIdle {
                    if windowState.isWindowFullscreen && windowState.isFullscreenMenuBarRevealed {
                        FullscreenTrafficLightsView()
                            .frame(width: SafariMetrics.Fullscreen.hoverLeadingPadding - leadingEdgePad - SafariMetrics.Toolbar.groupSpacing, height: SafariMetrics.Toolbar.height, alignment: .leading)
                    } else {
                        Color.clear
                            .frame(width: SafariMetrics.Fullscreen.hoverLeadingPadding - leadingEdgePad - SafariMetrics.Toolbar.groupSpacing, height: 1)
                    }
                }

                ForEach(displaySegments) { segment in
                    renderSegment(segment)
                }
            }
            .padding(.leading, leadingEdgePad)
            .padding(.trailing, SafariMetrics.Toolbar.horizontalEdgePadding)
            .animation(.easeInOut(duration: 0.20), value: windowState.isFullscreenMenuBarRevealed)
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

        case .fixedSpace:
            Color.clear
                .frame(width: 24, height: 1)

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

        case .pinnedExtensions:
            pinnedNativeExtensionsView

        case .extensionsPopoverButton:
            extensionsPopoverButtonView

        case .buttonCapsule(_, let entries):
            actionCapsule(entries: entries)
        }
    }

    // MARK: - Live Drag-and-Drop Customize Mode Toolbar (Native macOS NSToolbar Experience)

    private var customizeDropToolbarLayout: some View {
        let items = settings.toolbarConfig.items

        return SafariGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                if !windowState.isSidebarVisible && (!windowState.isWindowFullscreen || windowState.isFullscreenMenuBarRevealed) {
                    Color.clear
                        .frame(width: SafariMetrics.Window.trafficLightReservedWidth - SafariMetrics.Toolbar.horizontalEdgePadding - 6, height: 1)
                }

                ForEach(items) { entry in
                    HStack(spacing: 0) {
                        if activeDropTargetEntryId == entry.id {
                            toolbarDropInsertionBar
                        }
                        customizeToolbarEntryView(entry)
                    }
                    .onDrop(
                        of: [.plainText],
                        delegate: SafariToolbarDropDelegate(
                            targetEntryId: entry.id,
                            activeDropTargetEntryId: $activeDropTargetEntryId,
                            isDropTargetAtEnd: $isDropTargetAtEnd,
                            onPerformPayload: handleToolbarDropPayload
                        )
                    )
                }

                // Trailing drop zone for appending items to the right end of the toolbar
                ZStack(alignment: .leading) {
                    if isDropTargetAtEnd {
                        toolbarDropInsertionBar
                    }
                    Color.clear
                        .frame(minWidth: 18, maxWidth: 44, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .onDrop(
                    of: [.plainText],
                    delegate: SafariToolbarDropDelegate(
                        targetEntryId: nil,
                        activeDropTargetEntryId: $activeDropTargetEntryId,
                        isDropTargetAtEnd: $isDropTargetAtEnd,
                        onPerformPayload: handleToolbarDropPayload
                    )
                )
            }
            .padding(.horizontal, SafariMetrics.Toolbar.horizontalEdgePadding)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    SafariColors.controlAccent.opacity(0.45),
                    style: StrokeStyle(lineWidth: 1.25, dash: [5, 4])
                )
                .padding(.leading, (windowState.isSidebarVisible || (windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed)) ? 4 : SafariMetrics.Window.trafficLightReservedWidth - 4)
                .padding(.trailing, 4)
                .padding(.vertical, 3)
                .allowsHitTesting(false)
        }
    }

    private var toolbarDropInsertionBar: some View {
        Capsule()
            .fill(SafariColors.controlAccent)
            .frame(width: 2.5, height: 30)
            .padding(.trailing, 4)
            .transition(.opacity)
    }

    @ViewBuilder
    private func customizeToolbarEntryView(_ entry: ToolbarItemEntry) -> some View {
        let baseView = Group {
            switch entry.kind {
            case .flexibleSpace:
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left.and.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("弹性空间")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                .contentShape(Rectangle())

            case .space:
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    .contentShape(Rectangle())

            case .addressBar:
                HStack(spacing: 6) {
                    Image(systemName: SafariSymbols.search)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Text("搜索或输入网站名称")
                        .font(SafariTypography.urlBar)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .frame(minWidth: 180, idealWidth: 320, maxWidth: 420)
                .frame(height: SafariMetrics.Toolbar.capsuleHeight)
                .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate))
                .layoutPriority(1)

            case .backForward:
                HStack(spacing: 12) {
                    Image(systemName: SafariSymbols.back)
                    Image(systemName: SafariSymbols.forward)
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 68, height: SafariMetrics.Toolbar.capsuleHeight)
                .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate))

            default:
                Image(systemName: entry.kind.systemImage)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
                    .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate))
            }
        }

        CustomizeToolbarDraggableItem(
            entry: entry,
            canRemove: !entry.kind.isRequired,
            onRemove: {
                withAnimation(SafariAnimation.tabSwitch) {
                    appState.settingsStore.removeToolbarItem(id: entry.id)
                }
            }
        ) {
            baseView
        }
    }

    private func handleToolbarDropPayload(_ payload: String, before targetEntryId: UUID?) {
        withAnimation(SafariAnimation.tabSwitch) {
            if payload == "safarium-toolbar:default" || payload == "toolbar-default" {
                appState.settingsStore.resetToolbarToDefault()
            } else if payload.hasPrefix("safarium-toolbar:add:") {
                let raw = String(payload.dropFirst("safarium-toolbar:add:".count))
                if let kind = ToolbarItemKind(rawValue: raw) {
                    appState.settingsStore.dropToolbarKind(kind, before: targetEntryId)
                }
            } else if payload.hasPrefix("toolbar-kind:") {
                let raw = String(payload.dropFirst("toolbar-kind:".count))
                if let kind = ToolbarItemKind(rawValue: raw) {
                    appState.settingsStore.dropToolbarKind(kind, before: targetEntryId)
                }
            } else if payload.hasPrefix("safarium-toolbar:move:") {
                let raw = String(payload.dropFirst("safarium-toolbar:move:".count))
                if let uuid = UUID(uuidString: raw) {
                    appState.settingsStore.moveToolbarItem(id: uuid, before: targetEntryId)
                }
            }
        }
    }

    // MARK: - Explicitly Pinned Native Chrome Extensions (0.00pt Diff When None Pinned)

    private var pinnedNativeExtensionsView: some View {
        let pinned = windowState.pinnedNativeExtensions
        let isDisabled = windowState.isTabOverviewVisible

        return HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
            ForEach(pinned) { action in
                NativeExtensionToolbarButton(
                    action: action,
                    icon: appState.extensionIcon(for: action),
                    isPrivate: windowState.isPrivate,
                    isDisabled: isDisabled,
                    anchorBox: toolbarRootAnchorBox
                ) { anchorRect in
                    appState.dismissAddressBarFocus(in: windowState)
                    windowState.triggerNativeExtensionAction(id: action.id, anchorInWindow: anchorRect)
                }
            }
        }
    }

    // MARK: - Optional Extensions Puzzle Button (Shown ONLY When User Adds `扩展` via Customize Toolbar)

    private var extensionsPopoverButtonView: some View {
        let isDisabled = windowState.isTabOverviewVisible

        return Button {
            windowState.isExtensionsPopoverPresented.toggle()
        } label: {
            Image(systemName: SafariSymbols.extensions)
                .font(.system(size: 16.0, weight: .medium))
                .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: !isDisabled, colorScheme: effectiveToolbarColorScheme))
                .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help("扩展")
        .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
        .modifier(PureTahoeGlassCapsule(isPrivate: windowState.isPrivate))
        .background {
            GeometryReader { geo in
                let frame = geo.frame(in: .named("SafariWindowRoot"))
                Color.clear
                    .onAppear {
                        toolbarRootAnchorBox.updateExtensionsButtonFrame(frame)
                    }
                    .onChange(of: frame) { _, newFrame in
                        toolbarRootAnchorBox.updateExtensionsButtonFrame(newFrame)
                    }
            }
            .transaction { $0.animation = nil }
        }
        .popover(isPresented: $windowState.isExtensionsPopoverPresented, arrowEdge: .bottom) {
            ExtensionsPopoverView(
                appState: appState,
                windowState: windowState,
                extensionPopupAnchor: toolbarRootAnchorBox.extensionsButtonFrame
            )
        }
    }

    // MARK: - Paired Back / Forward Capsule (36pt circular in Compact when !canForward, 73pt paired otherwise)

    private var backForwardCapsule: some View {
        let canBack = canGoBack
        let canForward = canGoForward
        let extraLeadingGap: CGFloat = windowState.isSidebarVisible
            ? 0
            : max(0, SafariMetrics.ToolbarIcons.leftToNavCapsuleGap - SafariMetrics.Toolbar.groupSpacing)

        return Group {
            if usesCompactSingleBackButton {
                Button {
                    appState.goBack(in: windowState)
                } label: {
                    Image(systemName: SafariSymbols.back)
                        .font(.system(size: SafariMetrics.ToolbarIcons.navChevronSize, weight: .medium))
                        .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: canBack, colorScheme: effectiveToolbarColorScheme))
                        .offset(x: -0.7, y: -0.3)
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
                            .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: canBack, colorScheme: effectiveToolbarColorScheme))
                            .offset(x: 0.7, y: 0)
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
                            .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: canForward, colorScheme: effectiveToolbarColorScheme))
                            .offset(x: -1.3, y: 0)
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
        .padding(.leading, extraLeadingGap)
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
        // Left [Sidebar|v] (`68pt`, x=92..160): leading=6, sidebar=36 (cx=115.6, cy=25.6), tabGroups=22 (cx=144.2, cy=26.0), trailing=4 -> 0.0pt locked!
        // Right [Share|+|Overview] (`112pt`, x=1130..1242): leading=2.5, share=34 (1148.8, 25.0), newTab=36 (1184.0, 25.5), overview=36 (1220.5, 25.5), trailing=3.5 -> 0.0pt locked!
        let leadingPad: CGFloat = isSidebarGroup ? 6 : 2.5
        let trailingPad: CGFloat = isSidebarGroup ? 4 : 3.5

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
                iconOffset: CGSize(width: -0.2, height: -0.6),
                help: "显示/隐藏边栏 (⇧⌘L)"
            ) {
                withAnimation(SafariAnimation.sidebarToggle) {
                    windowState.isSidebarVisible.toggle()
                }
            }

        case .tabGroups:
            Button {
                presentTabGroupsMenu()
            } label: {
                Image(systemName: SafariSymbols.tabGroupChevron)
                    .font(.system(size: 10.0, weight: .semibold))
                    .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: effectiveToolbarColorScheme))
                    .offset(x: -0.8, y: 0)
                    .frame(width: 22, height: SafariMetrics.Toolbar.capsuleHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("标签页组")
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("SafariWindowRoot"))
                    Color.clear
                        .onAppear {
                            toolbarRootAnchorBox.updateTabGroupsFrame(frame)
                        }
                        .onChange(of: frame) { _, newFrame in
                            toolbarRootAnchorBox.updateTabGroupsFrame(newFrame)
                        }
                }
                .transaction { $0.animation = nil }
            }
            .onChange(of: windowState.isTabGroupsPopoverPresented) { _, presented in
                if presented {
                    windowState.isTabGroupsPopoverPresented = false
                    presentTabGroupsMenu()
                }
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
                                : SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: effectiveToolbarColorScheme)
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
            let canShare = !windowState.isTabOverviewVisible && !(activeTab?.isStartPage ?? true)
            ToolbarIconButton(
                systemImage: SafariSymbols.share,
                width: 34,
                iconSize: 17.0,
                iconWeight: .medium,
                iconOffset: CGSize(width: -0.7, height: -1.5),
                isEnabled: canShare,
                help: "共享当前页面"
            ) {
                shareActivePage()
            }
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("SafariWindowRoot"))
                    Color.clear
                        .onAppear {
                            toolbarRootAnchorBox.updateShareFrame(frame)
                        }
                        .onChange(of: frame) { _, newFrame in
                            toolbarRootAnchorBox.updateShareFrame(newFrame)
                        }
                }
                .transaction { $0.animation = nil }
            }

        case .newTab:
            ToolbarIconButton(
                systemImage: SafariSymbols.newTab,
                width: 36,
                iconSize: 17.0,
                iconWeight: .medium,
                iconOffset: CGSize(width: -0.5, height: -0.3),
                help: "新建标签页 (⌘T)"
            ) {
                if windowState.isTabOverviewVisible {
                    windowState.isTabOverviewVisible = false
                }
                withAnimation(SafariAnimation.tabSwitch) {
                    _ = appState.createTab(in: windowState, select: true)
                }
                windowState.isAddressBarFocused = true
                DispatchQueue.main.async {
                    if let win = resolvedToolbarContentView()?.window {
                        NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win)
                    }
                }
            }

        case .tabOverview:
            ToolbarIconButton(
                systemImage: SafariSymbols.tabOverview,
                width: 36,
                iconSize: 16.5,
                iconWeight: .medium,
                iconOffset: CGSize(width: 0.0, height: -0.5),
                isActive: windowState.isTabOverviewVisible,
                help: "显示标签页概览 (⇧⌘\\)"
            ) {
                if !windowState.isTabOverviewVisible {
                    appState.dismissAddressBarFocus(in: windowState)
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
                    .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: effectiveToolbarColorScheme))
                    .frame(width: 28, height: SafariMetrics.Toolbar.capsuleHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("扩展")
            .popover(isPresented: $windowState.isExtensionsPopoverPresented, arrowEdge: .bottom) {
                ExtensionsPopoverView(
                    appState: appState,
                    windowState: windowState,
                    extensionPopupAnchor: toolbarRootAnchorBox.extensionsButtonFrame
                )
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

        case .history:
            ToolbarIconButton(systemImage: "clock", help: "显示历史记录 (⌘Y)") {
                withAnimation(SafariAnimation.sidebarToggle) {
                    windowState.sidebarSection = .history
                    windowState.isSidebarVisible = true
                }
            }

        case .privacyReport:
            ToolbarIconButton(systemImage: "shield.lefthalf.filled", help: "隐私报告") {
                if let tab = activeTab, !tab.isStartPage {
                    windowState.isSiteInfoPopoverPresented.toggle()
                } else {
                    appState.openSettings(pane: .privacy)
                }
            }

        case .autoFill:
            ToolbarIconButton(systemImage: "person.text.rectangle", help: "自动填充设置") {
                appState.openSettings(pane: .autoFill)
            }

        case .zoom:
            let canZoom = !(activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible
            HStack(spacing: 0) {
                ToolbarIconButton(
                    systemImage: "minus.magnifyingglass",
                    width: 30,
                    iconSize: 14.5,
                    isEnabled: canZoom,
                    help: "缩小 (⌘-)"
                ) {
                    appState.zoomOut(in: windowState)
                }
                ToolbarIconButton(
                    systemImage: "plus.magnifyingglass",
                    width: 30,
                    iconSize: 14.5,
                    isEnabled: canZoom,
                    help: "放大 (⌘+)"
                ) {
                    appState.zoomIn(in: windowState)
                }
            }
            .contextMenu {
                Button("实际大小 (⌘0)") {
                    appState.resetZoom(in: windowState)
                }
            }

        case .printPage:
            let canPrint = !(activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible
            ToolbarIconButton(
                systemImage: "printer",
                isEnabled: canPrint,
                help: "打印当前页面 (⌘P)"
            ) {
                appState.printActivePage(in: windowState)
            }

        case .privateMode:
            ToolbarIconButton(systemImage: "hand.raised", help: "新建隐私浏览窗口 (⇧⌘N)") {
                _ = appState.onOpenNewWindow?(true, nil)
            }

        case .devTools:
            ToolbarIconButton(systemImage: SafariSymbols.devTools, help: "显示网页检查器 (⌥⌘I)") {
                appState.openDevTools(in: windowState)
            }

        case .backForward, .addressBar, .flexibleSpace, .space:
            EmptyView()
        }
    }

    private func resolvedToolbarContentView() -> NSView? {
        if let win = toolbarRootAnchorBox.view?.window, let cv = win.contentView {
            return cv
        }
        if let cv = NSApp.keyWindow?.contentView {
            return cv
        }
        return NSApp.windows.first(where: { $0 is SafariBrowserWindow })?.contentView
    }

    private func presentTabGroupsMenu() {
        guard let contentView = resolvedToolbarContentView() else { return }
        tabGroupsMenuCoordinator.present(
            appState: appState,
            windowState: windowState,
            buttonFrameInRoot: toolbarRootAnchorBox.tabGroupsButtonFrame,
            in: contentView
        )
    }

    private func shareActivePage() {
        guard let tab = activeTab, !tab.isStartPage, let url = URL(string: tab.urlString) else { return }
        guard let contentView = resolvedToolbarContentView() else { return }

        let fallbackX = max(12, contentView.bounds.width - 118)
        let cachedShareFrame = toolbarRootAnchorBox.shareButtonFrame
        let rect = (cachedShareFrame.width > 4 && cachedShareFrame.height > 4)
            ? cachedShareFrame
            : CGRect(x: fallbackX, y: 8, width: 34, height: 36)
        let rectInContent = NSRect(
            x: rect.minX,
            y: contentView.isFlipped ? rect.minY : (contentView.bounds.height - rect.maxY),
            width: rect.width,
            height: rect.height
        )

        let urlString = tab.urlString
        let pageTitle = tab.displayTitle

        sharingCoordinator.present(
            url: url,
            urlString: urlString,
            relativeTo: rectInContent,
            of: contentView,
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

/// Wraps each live toolbar entry during Customize Toolbar mode so it can be dragged to reorder,
/// dragged down onto the drawer to remove, or clicked on its hover `×` badge to remove.
private struct CustomizeToolbarDraggableItem<Content: View>: View {
    let entry: ToolbarItemEntry
    let canRemove: Bool
    let onRemove: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var isHovering: Bool = false

    var body: some View {
        content()
            .overlay(alignment: .topTrailing) {
                if canRemove && isHovering {
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.secondary.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 4, y: -4)
                    .help("从工具栏移除\(entry.kind.displayName)")
                }
            }
            .onHover { hovering in
                if isHovering != hovering {
                    isHovering = hovering
                }
            }
            .onDrag {
                NSItemProvider(object: "safarium-toolbar:move:\(entry.id.uuidString)" as NSString)
            }
            .help(canRemove ? "拖移以重新排列，或拖出工具栏以移除" : "拖移以重新排列")
    }
}

/// Handles drop targeting & payload decoding on each live top-toolbar slot during Customize Toolbar mode.
private struct SafariToolbarDropDelegate: DropDelegate {
    let targetEntryId: UUID?
    @Binding var activeDropTargetEntryId: UUID?
    @Binding var isDropTargetAtEnd: Bool
    let onPerformPayload: @MainActor (String, UUID?) -> Void

    func dropEntered(info: DropInfo) {
        if let targetEntryId {
            activeDropTargetEntryId = targetEntryId
            isDropTargetAtEnd = false
        } else {
            activeDropTargetEntryId = nil
            isDropTargetAtEnd = true
        }
    }

    func dropExited(info: DropInfo) {
        if targetEntryId == activeDropTargetEntryId {
            activeDropTargetEntryId = nil
        }
        if targetEntryId == nil {
            isDropTargetAtEnd = false
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        activeDropTargetEntryId = nil
        isDropTargetAtEnd = false

        let providers = info.itemProviders(for: [.plainText])
        guard let provider = providers.first else { return false }
        let capturedTarget = targetEntryId
        let callback = onPerformPayload
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let str = object as? String else { return }
            Task { @MainActor in
                callback(str, capturedTarget)
            }
        }
        return true
    }
}

/// Circular macOS 26 Tahoe Liquid Glass toolbar button for a pinned native Chrome extension action
/// (`chrome.action`), displaying its pre-decoded PNG icon, optional badge pill, tooltip, and exact
/// non-`@Published` `"SafariWindowRoot"` frame anchor for native `chrome.action` popups.
private struct NativeExtensionToolbarButton: View {
    let action: NativeChromeExtensionAction
    let icon: NSImage?
    let isPrivate: Bool
    let isDisabled: Bool
    let anchorBox: ToolbarAnchorBox
    let onTrigger: (CGRect) -> Void

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var resolvedBadgeColor: Color {
        let rgba = action.badgeBackgroundRGBA
        guard rgba != 0 else { return SafariColors.controlAccent }
        let r = Double((rgba >> 24) & 0xFF) / 255.0
        let g = Double((rgba >> 16) & 0xFF) / 255.0
        let b = Double((rgba >> 8) & 0xFF) / 255.0
        let a = Double(rgba & 0xFF) / 255.0
        return a > 0.01 ? Color(.sRGB, red: r, green: g, blue: b, opacity: a) : SafariColors.controlAccent
    }

    var body: some View {
        let tooltip = action.tooltip.isEmpty ? action.name : action.tooltip
        Button {
            let fallback = CGRect(x: 1080, y: 8, width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
            let anchorRect = anchorBox.extensionActionFrames[action.id] ?? fallback
            onTrigger(anchorRect)
        } label: {
            ZStack {
                if isHovering && !isDisabled {
                    Circle()
                        .fill(SafariColors.capsuleHoverBackground)
                        .padding(4)
                }

                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .opacity(isDisabled ? 0.35 : (isActiveWindow ? 1.0 : 0.65))
                } else {
                    Image(systemName: SafariSymbols.extensions)
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: !isDisabled, colorScheme: colorScheme))
                }

                if !action.badgeText.isEmpty {
                    Text(action.badgeText)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(resolvedBadgeColor)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(3)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(tooltip)
        .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight)
        .modifier(PureTahoeGlassCapsule(isPrivate: isPrivate))
        .background {
            GeometryReader { geo in
                let frame = geo.frame(in: .named("SafariWindowRoot"))
                Color.clear
                    .onAppear {
                        anchorBox.updateExtensionActionFrame(frame, for: action.id)
                    }
                    .onChange(of: frame) { _, newFrame in
                        anchorBox.updateExtensionActionFrame(newFrame, for: action.id)
                    }
            }
            .transaction { $0.animation = nil }
        }
        .onHover { hovering in
            if isHovering != hovering {
                withAnimation(SafariAnimation.hover) {
                    isHovering = hovering
                }
            }
        }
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
            if isHovering != hovering {
                withAnimation(SafariAnimation.hover) {
                    isHovering = hovering
                }
            }
        }
    }
}

// MARK: - Pixel-Exact Native macOS 26 Browser Fullscreen Traffic Lights (`ref_04_browser_fs_top_hover.png`)

/// Renders the 3 native macOS 26 Tahoe traffic light buttons inside the toolbar's leading slot
/// during Browser Window Fullscreen top-edge hover (when AppKit detaches standard window buttons
/// into `NSToolbarFullScreenWindow`). Exact coordinates: `cx = 25.8 / 48.8 / 71.8 pt`, `cy = 55.8 pt`, `14×14 pt`.
private struct FullscreenTrafficLightsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHoveringCluster: Bool = false

    private static let buttonSize: CGFloat = 14.0
    private static let buttonSpacing: CGFloat = 9.0 // 14 + 9 = 23.0pt center-to-center

    var body: some View {
        HStack(spacing: Self.buttonSpacing) {
            // Close (Red #FF5C5F)
            Button {
                NSApp.keyWindow?.performClose(nil)
            } label: {
                ZStack {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.361, blue: 0.373))
                    Circle()
                        .strokeBorder(Color(red: 0.878, green: 0.267, blue: 0.278), lineWidth: 0.5)
                    if isHoveringCluster {
                        Image(systemName: "xmark")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(Color(red: 0.32, green: 0.04, blue: 0.04))
                    }
                }
                .frame(width: Self.buttonSize, height: Self.buttonSize)
            }
            .buttonStyle(.plain)
            .help("关闭窗口")

            // Minimize (Disabled Gray in macOS Fullscreen, matching ref_04 #D5D5D5)
            ZStack {
                Circle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.20) : Color(red: 0.835, green: 0.835, blue: 0.835))
                Circle()
                    .strokeBorder(Color.black.opacity(colorScheme == .dark ? 0.18 : 0.08), lineWidth: 0.5)
            }
            .frame(width: Self.buttonSize, height: Self.buttonSize)

            // Exit Fullscreen (Green #28C840)
            Button {
                NSApp.keyWindow?.toggleFullScreen(nil)
            } label: {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.157, green: 0.784, blue: 0.251))
                    Circle()
                        .strokeBorder(Color(red: 0.102, green: 0.671, blue: 0.161), lineWidth: 0.5)
                    if isHoveringCluster {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 6.5, weight: .bold))
                            .foregroundStyle(Color(red: 0.02, green: 0.28, blue: 0.06))
                    }
                }
                .frame(width: Self.buttonSize, height: Self.buttonSize)
            }
            .buttonStyle(.plain)
            .help("退出全屏")
        }
        // Slot starts at window x = 8.0pt; +10.8pt puts Close origin at x = 18.8pt -> cx = 25.8 / 48.8 / 71.8pt
        .padding(.leading, 10.8)
        .offset(y: -0.2)
        .onHover { hovering in
            if isHoveringCluster != hovering {
                isHoveringCluster = hovering
            }
        }
    }
}
