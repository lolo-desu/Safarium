import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SafariWindowDragBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView { WindowDragNSView() }
    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
    final class WindowDragNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) { if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) } }
    }
}

@MainActor
final class SafariSharingCoordinator: NSObject, NSSharingServicePickerDelegate {
    private var activePicker: NSSharingServicePicker?
    private var onCopyLink, onAddBookmark, onAddToReadingList: (() -> Void)?
    override init() { super.init() }

    func present(url: URL, relativeTo rect: NSRect, of anchorView: NSView,
                 onCopyLink: @escaping () -> Void, onAddBookmark: @escaping () -> Void, onAddToReadingList: @escaping () -> Void) {
        self.onCopyLink = onCopyLink; self.onAddBookmark = onAddBookmark; self.onAddToReadingList = onAddToReadingList
        let picker = NSSharingServicePicker(items: [url]); picker.delegate = self; activePicker = picker
        picker.show(relativeTo: rect, of: anchorView, preferredEdge: anchorView.isFlipped ? .maxY : .minY)
    }

    nonisolated func sharingServicePicker(_ picker: NSSharingServicePicker, sharingServicesForItems items: [Any], proposedSharingServices proposed: [NSSharingService]) -> [NSSharingService] {
        let defs: [(String, String, @MainActor (SafariSharingCoordinator) -> (() -> Void)?)] = [
            ("拷贝链接", "link", { $0.onCopyLink }), ("添加书签", "book", { $0.onAddBookmark }), ("添加到阅读列表", "eyeglasses", { $0.onAddToReadingList })
        ]
        let custom = defs.map { title, sym, getter in
            NSSharingService(title: title, image: NSImage(systemSymbolName: sym, accessibilityDescription: title) ?? NSImage(), alternateImage: nil) { [weak self] in
                Task { @MainActor in self.flatMap(getter)?() }
            }
        }
        var excluded: Set<String> = ["添加到阅读列表", "添加到“阅读列表”", "加入阅读列表", "Add to Reading List"]
        if let sysRL = NSSharingService(named: .addToSafariReadingList) { excluded.insert(sysRL.title); excluded.insert(sysRL.menuItemTitle) }
        return custom + proposed.filter { !excluded.contains($0.title) && !excluded.contains($0.menuItemTitle) }
    }

    nonisolated func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        Task { @MainActor [weak self] in self?.activePicker = nil }
    }
}

@MainActor
private final class SafariTabGroupsMenuCoordinator: NSObject {
    private final class ActionBox: NSObject {
        let handler: @MainActor () -> Void; init(_ handler: @escaping @MainActor () -> Void) { self.handler = handler }
    }

    func present(appState: AppState, windowState: BrowserWindowState, buttonFrameInRoot: CGRect, in contentView: NSView) {
        let menu = NSMenu(title: "标签页组"); menu.autoenablesItems = false
        let ungrouped = windowState.tabs.filter { $0.groupId == nil }
        let onlyStart = ungrouped.count <= 1 && (ungrouped.first?.isStartPage ?? true)
        let rootItem = makeMenuItem(onlyStart ? "起始页" : "\(ungrouped.count)个标签页", nil) { appState.selectTabGroup(nil, in: windowState) }
        rootItem.state = windowState.selectedTabGroupId == nil ? .on : .off; menu.addItem(rootItem)
        for g in appState.tabGroups {
            let gid = g.id, item = makeMenuItem(g.name, nil) { appState.selectTabGroup(gid, in: windowState) }
            item.state = windowState.selectedTabGroupId == gid ? .on : .off; menu.addItem(item)
        }
        menu.addItem(.separator())
        let win = contentView.window
        menu.addItem(makeMenuItem("新建空标签页组", nil) { [weak self, weak win] in
            self?.promptAndCreateTabGroup("新建空标签页组", moveUngrouped: false, appState: appState, windowState: windowState, window: win ?? NSApp.keyWindow)
        })
        if !onlyStart {
            let title = "将\(ungrouped.count)个标签页创建为新标签页组"
            menu.addItem(makeMenuItem(title, "plus.square.on.square") { [weak self, weak win] in
                self?.promptAndCreateTabGroup(title, moveUngrouped: true, appState: appState, windowState: windowState, window: win ?? NSApp.keyWindow)
            })
        }
        let rect = (buttonFrameInRoot.width > 4 && buttonFrameInRoot.height > 4) ? buttonFrameInRoot : CGRect(x: 134, y: 8, width: 22, height: 36)
        let topFromTop = rect.maxY + 4
        menu.popUp(positioning: nil, at: NSPoint(x: rect.minX - 4, y: contentView.isFlipped ? topFromTop : (contentView.bounds.height - topFromTop)), in: contentView)
    }

    private func makeMenuItem(_ title: String, _ symbol: String?, action: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(handleMenuItem(_:)), keyEquivalent: "")
        item.target = self; item.representedObject = ActionBox(action)
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) { img.isTemplate = true; item.image = img }
        return item
    }
    @objc private func handleMenuItem(_ sender: NSMenuItem) { (sender.representedObject as? ActionBox)?.handler() }

    private func promptAndCreateTabGroup(_ title: String, moveUngrouped: Bool, appState: AppState, windowState: BrowserWindowState, window: NSWindow?) {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = "输入新标签页组的名称："
        alert.addButton(withTitle: "创建"); alert.addButton(withTitle: "取消")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); input.placeholderString = "未命名"
        alert.accessoryView = input; alert.window.initialFirstResponder = input
        let finish: (NSApplication.ModalResponse) -> Void = { resp in
            guard resp == .alertFirstButtonReturn else { return }
            let t = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), group = appState.createTabGroup(name: t.isEmpty ? "未命名" : t)
            if moveUngrouped { for i in windowState.tabs.indices where windowState.tabs[i].groupId == nil { windowState.tabs[i].groupId = group.id } }
            appState.selectTabGroup(group.id, in: windowState)
        }
        if let window { alert.beginSheetModal(for: window, completionHandler: finish) } else { finish(alert.runModal()) }
    }
}

private final class ToolbarAnchorBox: ObservableObject {
    weak var view: NSView?; private var frames: [String: CGRect] = [:]
    func frame(for key: String) -> CGRect { frames[key] ?? .zero }
    func update(_ r: CGRect, for key: String) {
        guard r.width > 4, r.height > 4 else { return }
        if let c = frames[key], abs(c.origin.x - r.origin.x) <= 0.5, abs(c.origin.y - r.origin.y) <= 0.5, abs(c.size.width - r.size.width) <= 0.5, abs(c.size.height - r.size.height) <= 0.5 { return }
        frames[key] = r
    }
}

private struct ToolbarAnchorView: NSViewRepresentable {
    let box: ToolbarAnchorBox
    final class PassThroughAnchorNSView: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
    func makeNSView(context: Context) -> PassThroughAnchorNSView { let v = PassThroughAnchorNSView(); box.view = v; return v }
    func updateNSView(_ nsView: PassThroughAnchorNSView, context: Context) { box.view = nsView }
}

public struct SafariToolbarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var toolbarRootAnchorBox = ToolbarAnchorBox()
    @State private var sharingCoordinator = SafariSharingCoordinator()
    @State private var tabGroupsMenuCoordinator = SafariTabGroupsMenuCoordinator()
    @State private var activeDropTargetEntryId: UUID? = nil
    @State private var isDropTargetAtEnd = false

    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    private var isActiveWindow: Bool { controlActiveState != .inactive }
    private var settings: BrowserSettings { appState.settingsStore.settings }
    private var activeTab: TabItem? { windowState.activeTab }
    private var canGoBack: Bool { !windowState.isTabOverviewVisible && (activeTab?.effectiveCanGoBack ?? false) }
    private var canGoForward: Bool { !windowState.isTabOverviewVisible && (activeTab?.canGoForward ?? false) }
    private var isSingleStartPage: Bool { (activeTab?.isStartPage ?? true) && windowState.visibleTabs.count <= 1 && !canGoBack && !canGoForward }
    private var usesCompactSingleBackButton: Bool { !windowState.isTabOverviewVisible && settings.tabBarLayout == .compact && !canGoForward && !isSingleStartPage }
    private var idealAddressBarWidth: CGFloat { SafariMetrics.Toolbar.addressBarIdealWidth }
    private var effectiveToolbarColorScheme: ColorScheme {
        ((activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible) ? (appState.settingsStore.adaptiveBackgroundColorScheme ?? colorScheme) : colorScheme
    }

    private enum ToolbarSegment: Identifiable {
        case flexibleSpace(UUID), fixedSpace(UUID), addressBar(UUID), backForward(UUID), pinnedExtensions, extensionsPopoverButton(UUID), buttonCapsule(id: String, entries: [ToolbarItemEntry])
        var id: String {
            switch self {
            case .flexibleSpace(let id): "sp-\(id)"; case .fixedSpace(let id): "fsp-\(id)"; case .addressBar(let id): "addr-\(id)"
            case .backForward(let id): "nav-\(id)"; case .pinnedExtensions: "pinned-ext"; case .extensionsPopoverButton(let id): "ext-\(id)"
            case .buttonCapsule(let id, _): "cap-\(id)"
            }
        }
        var isFlexibleSpace: Bool { if case .flexibleSpace = self { return true }; return false }
        var isAddressBar: Bool { if case .addressBar = self { return true }; return false }
    }

    private var segments: [ToolbarSegment] {
        var result: [ToolbarSegment] = [], pending: [ToolbarItemEntry] = []
        func flush() {
            guard !pending.isEmpty else { return }
            result.append(.buttonCapsule(id: pending.map(\.id.uuidString).joined(separator: "-"), entries: pending)); pending.removeAll()
        }
        let hasPinned = !windowState.pinnedNativeExtensions.isEmpty; var insertedPinned = false
        for entry in settings.toolbarConfig.items {
            if windowState.isSidebarVisible && (entry.kind == .sidebar || entry.kind == .tabGroups) { continue }
            if entry.kind == .downloads && appState.downloads.isEmpty && !windowState.isDownloadsPopoverPresented && !windowState.isCustomizeToolbarPresented { continue }
            switch entry.kind {
            case .flexibleSpace: flush(); result.append(.flexibleSpace(entry.id))
            case .space: flush(); result.append(.fixedSpace(entry.id))
            case .addressBar: flush(); result.append(.addressBar(entry.id))
            case .backForward:
                flush(); result.append(.backForward(entry.id))
                if hasPinned && !insertedPinned { result.append(.pinnedExtensions); insertedPinned = true }
            case .extensions: flush(); result.append(.extensionsPopoverButton(entry.id))
            default:
                let isLead = (entry.kind == .sidebar || entry.kind == .tabGroups)
                if !pending.isEmpty && isLead != pending.contains(where: { $0.kind == .sidebar || $0.kind == .tabGroups }) { flush() }
                pending.append(entry)
            }
        }
        flush(); if hasPinned && !insertedPinned { result.append(.pinnedExtensions) }
        return result
    }

    private var shouldCenterAddressBarInWindow: Bool {
        if windowState.isTabOverviewVisible { return true }
        if settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1 { return false }
        guard let idx = segments.firstIndex(where: \.isAddressBar) else { return false }
        return idx > 0 && segments[idx - 1].isFlexibleSpace && idx + 1 < segments.count && segments[idx + 1].isFlexibleSpace
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack {
                SafariWindowDragBackground()
                if windowState.isCustomizeToolbarPresented { customizeDropToolbarLayout }
                else if shouldCenterAddressBarInWindow, let centeredW = computedCenteredAddressBarWidth(for: proxy.size.width) { centeredNativeLayout(addressBarWidth: centeredW) }
                else { flowModularLayout }
            }.background(ToolbarAnchorView(box: toolbarRootAnchorBox))
        }
        .frame(height: SafariMetrics.Toolbar.height).environment(\.colorScheme, effectiveToolbarColorScheme)
        .contextMenu { Button("自定义工具栏…") { if windowState.isTabOverviewVisible { windowState.isTabOverviewVisible = false }; windowState.isCustomizeToolbarPresented = true } }
    }

    private static let capsuleItemWidths: [ToolbarItemKind: CGFloat] = [
        .sidebar: 36, .tabGroups: 22, .extensions: 28, .downloads: 36, .share: 34, .newTab: 36, .tabOverview: 36
    ]

    private func estimatedWidth(of segment: ToolbarSegment) -> CGFloat {
        switch segment {
        case .flexibleSpace, .addressBar: return 0
        case .fixedSpace: return 24
        case .backForward:
            return (usesCompactSingleBackButton ? SafariMetrics.Toolbar.capsuleHeight : SafariMetrics.Toolbar.navPillWidth)
                + (windowState.isSidebarVisible ? 0 : max(0, SafariMetrics.ToolbarIcons.leftToNavCapsuleGap - SafariMetrics.Toolbar.groupSpacing))
        case .pinnedExtensions:
            let n = windowState.pinnedNativeExtensions.count
            return n > 0 ? CGFloat(n) * SafariMetrics.Toolbar.capsuleHeight + CGFloat(n - 1) * SafariMetrics.Toolbar.groupSpacing : 0
        case .extensionsPopoverButton: return SafariMetrics.Toolbar.capsuleHeight
        case .buttonCapsule(_, let entries):
            if entries.count == 2 && entries.contains(where: { $0.kind == .sidebar }) && entries.contains(where: { $0.kind == .tabGroups }) { return SafariMetrics.Toolbar.sidebarGroupWidth }
            if entries.count == 1 && entries[0].kind == .extensions { return 36 }
            return entries.reduce(6) { $0 + (Self.capsuleItemWidths[$1.kind] ?? SafariMetrics.Toolbar.compactActionItemWidth) }
        }
    }

    private func computedCenteredAddressBarWidth(for totalWidth: CGFloat) -> CGFloat? {
        guard let addrIndex = segments.firstIndex(where: \.isAddressBar) else { return nil }
        let leftSegs = segments[..<addrIndex].filter { !$0.isFlexibleSpace }, rightSegs = segments[(addrIndex + 1)...].filter { !$0.isFlexibleSpace }
        let sp = SafariMetrics.Toolbar.groupSpacing, ep = SafariMetrics.Toolbar.horizontalEdgePadding
        let isIdle = windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed
        let leadPad = (isIdle && !windowState.isSidebarVisible) ? SafariMetrics.Fullscreen.idleLeadingPadding : ep
        let leftOcc = ((windowState.isSidebarVisible || isIdle) ? leadPad : SafariMetrics.Fullscreen.hoverLeadingPadding)
            + leftSegs.enumerated().reduce(CGFloat(0)) { $0 + estimatedWidth(of: $1.element) + ($1.offset + 1 < leftSegs.count ? sp : 0) }
        let rightOcc = ep + rightSegs.enumerated().reduce(CGFloat(0)) { $0 + estimatedWidth(of: $1.element) + ($1.offset + 1 < rightSegs.count ? sp : 0) }
        let maxC = totalWidth - 2 * (max(leftOcc, rightOcc) + 12)
        return maxC >= idealAddressBarWidth ? idealAddressBarWidth : (maxC >= SafariMetrics.Toolbar.addressBarMinWidth ? floor(maxC) : nil)
    }

    private func toolbarRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let isIdle = windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed
        let leadPad = (isIdle && !windowState.isSidebarVisible) ? SafariMetrics.Fullscreen.idleLeadingPadding : SafariMetrics.Toolbar.horizontalEdgePadding
        return HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
            if !windowState.isSidebarVisible && !isIdle {
                let w = SafariMetrics.Fullscreen.hoverLeadingPadding - leadPad - SafariMetrics.Toolbar.groupSpacing
                if windowState.isWindowFullscreen && windowState.isFullscreenMenuBarRevealed { FullscreenTrafficLightsView().frame(width: w, height: SafariMetrics.Toolbar.height, alignment: .leading) }
                else { Color.clear.frame(width: w, height: 1) }
            }
            content()
        }.padding(.leading, leadPad).padding(.trailing, SafariMetrics.Toolbar.horizontalEdgePadding)
        .animation(.easeInOut(duration: 0.20), value: windowState.isFullscreenMenuBarRevealed)
    }

    private func centeredNativeLayout(addressBarWidth: CGFloat) -> some View {
        let addrIdx = segments.firstIndex(where: \.isAddressBar) ?? 0
        let leftSegs = segments[..<addrIdx].filter { !$0.isFlexibleSpace }, rightSegs = segments[(addrIdx + 1)...].filter { !$0.isFlexibleSpace }
        return SafariGlassContainer(spacing: SafariMetrics.Toolbar.groupSpacing) {
            ZStack {
                toolbarRow { ForEach(leftSegs) { renderSegment($0) }; Spacer(minLength: 12); ForEach(rightSegs) { renderSegment($0) } }
                if windowState.isTabOverviewVisible {
                    HStack(spacing: 6) {
                        Image(systemName: SafariSymbols.search).font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize)).foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                        Text("搜索或输入网站名称").font(SafariTypography.urlBar).foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                    }.frame(width: addressBarWidth, height: SafariMetrics.Toolbar.addressBarHeight)
                    .safariGlass(.activeCapsule, in: Capsule(), tint: windowState.isPrivate ? SafariColors.privateModeChromeTint : nil, interactive: false).allowsHitTesting(false)
                } else if settings.tabBarLayout == .compact {
                    let trackFill = effectiveToolbarColorScheme == .dark ? Color.white.opacity(0.085) : Color.black.opacity(0.058)
                    SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: true)
                        .frame(height: SafariMetrics.TabBar.compactActiveHeight).padding(SafariMetrics.TabBar.compactTrackEdgeInset)
                        .frame(width: addressBarWidth, height: SafariMetrics.TabBar.compactTrackHeight)
                        .background {
                            ZStack { Capsule().fill(trackFill); if windowState.isPrivate { Capsule().fill(SafariColors.privateModeChromeTint.opacity(0.28)) } }
                                .shadow(color: Color.black.opacity(effectiveToolbarColorScheme == .dark ? 0.18 : 0.04), radius: 6, x: 0, y: 1.5).allowsHitTesting(false)
                        }
                } else { SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: false).frame(width: addressBarWidth) }
            }
        }
    }

    private var flowModularLayout: some View {
        let displaySegs = (settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1) ? segments.filter { !$0.isFlexibleSpace } : segments
        return SafariGlassContainer(spacing: SafariMetrics.Toolbar.groupSpacing) { toolbarRow { ForEach(displaySegs) { renderSegment($0) } } }
    }

    @ViewBuilder
    private func renderSegment(_ segment: ToolbarSegment) -> some View {
        switch segment {
        case .flexibleSpace: Spacer(minLength: (settings.tabBarLayout == .compact && windowState.visibleTabs.count > 1) ? 2 : 6)
        case .fixedSpace: Color.clear.frame(width: 24, height: 1)
        case .addressBar:
            if settings.tabBarLayout == .compact { SafariCompactTabStripView(appState: appState, windowState: windowState).layoutPriority(1) }
            else { SafariAddressBarView(appState: appState, windowState: windowState, isCompactMode: false).frame(minWidth: 140, idealWidth: idealAddressBarWidth, maxWidth: SafariMetrics.Toolbar.addressBarMaxWidth).layoutPriority(1) }
        case .backForward: backForwardCapsule
        case .pinnedExtensions: pinnedNativeExtensionsView
        case .extensionsPopoverButton: extensionsPopoverButtonView
        case .buttonCapsule(_, let entries): actionCapsule(entries: entries)
        }
    }

    private var customizeDropToolbarLayout: some View {
        let hideSpacer = windowState.isSidebarVisible || (windowState.isWindowFullscreen && !windowState.isFullscreenMenuBarRevealed)
        return SafariGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                if !hideSpacer { Color.clear.frame(width: SafariMetrics.Window.trafficLightReservedWidth - SafariMetrics.Toolbar.horizontalEdgePadding - 6, height: 1) }
                ForEach(settings.toolbarConfig.items) { entry in
                    HStack(spacing: 0) { if activeDropTargetEntryId == entry.id { dropBar }; customizeEntryView(entry) }
                        .onDrop(of: [.plainText], delegate: SafariToolbarDropDelegate(targetEntryId: entry.id, activeDropTargetEntryId: $activeDropTargetEntryId, isDropTargetAtEnd: $isDropTargetAtEnd, onPerformPayload: handleDropPayload))
                }
                ZStack(alignment: .leading) {
                    if isDropTargetAtEnd { dropBar }
                    Color.clear.frame(minWidth: 18, maxWidth: 44, maxHeight: .infinity).contentShape(Rectangle())
                }.onDrop(of: [.plainText], delegate: SafariToolbarDropDelegate(targetEntryId: nil, activeDropTargetEntryId: $activeDropTargetEntryId, isDropTargetAtEnd: $isDropTargetAtEnd, onPerformPayload: handleDropPayload))
            }.padding(.horizontal, SafariMetrics.Toolbar.horizontalEdgePadding)
        }.overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(SafariColors.controlAccent.opacity(0.45), style: StrokeStyle(lineWidth: 1.25, dash: [5, 4]))
                .padding(.leading, hideSpacer ? 4 : SafariMetrics.Window.trafficLightReservedWidth - 4).padding(.trailing, 4).padding(.vertical, 3).allowsHitTesting(false)
        }
    }

    private var dropBar: some View { Capsule().fill(SafariColors.controlAccent).frame(width: 2.5, height: 30).padding(.trailing, 4).transition(.opacity) }

    private func customizeEntryView(_ entry: ToolbarItemEntry) -> some View {
        let base = Group {
            switch entry.kind {
            case .flexibleSpace, .space:
                HStack(spacing: 4) {
                    Image(systemName: entry.kind == .flexibleSpace ? "arrow.left.and.right" : "rectangle.split.2x1").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    if entry.kind == .flexibleSpace { Text("弹性空间").font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1) }
                }.padding(.horizontal, entry.kind == .flexibleSpace ? 8 : 0)
                .frame(minWidth: entry.kind == .flexibleSpace ? 44 : 28, maxWidth: entry.kind == .flexibleSpace ? .infinity : 28, minHeight: 28, maxHeight: 28)
                .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }.contentShape(Rectangle())
            case .addressBar:
                HStack(spacing: 6) {
                    Image(systemName: SafariSymbols.search).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    Text("搜索或输入网站名称").font(SafariTypography.urlBar).foregroundStyle(.secondary).lineLimit(1)
                }.padding(.horizontal, 16).frame(minWidth: 180, idealWidth: 320, maxWidth: 420).frame(height: SafariMetrics.Toolbar.capsuleHeight)
                    .toolbarGlassCapsule(isPrivate: windowState.isPrivate).layoutPriority(1)
            case .backForward:
                HStack(spacing: 12) { Image(systemName: SafariSymbols.back); Image(systemName: SafariSymbols.forward) }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.primary).frame(width: 68, height: SafariMetrics.Toolbar.capsuleHeight).toolbarGlassCapsule(isPrivate: windowState.isPrivate)
            default:
                Image(systemName: entry.kind.systemImage).font(.system(size: 15.5, weight: .medium)).foregroundStyle(.primary)
                    .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight).toolbarGlassCapsule(isPrivate: windowState.isPrivate)
            }
        }
        return CustomizeToolbarDraggableItem(entry: entry, canRemove: !entry.kind.isRequired, onRemove: {
            withAnimation(SafariAnimation.tabSwitch) { appState.settingsStore.removeToolbarItem(id: entry.id) }
        }) { base }
    }

    private func handleDropPayload(_ payload: String, before targetId: UUID?) {
        withAnimation(SafariAnimation.tabSwitch) {
            if payload == "safarium-toolbar:default" || payload == "toolbar-default" { appState.settingsStore.resetToolbarToDefault() }
            else if payload.hasPrefix("safarium-toolbar:add:"), let k = ToolbarItemKind(rawValue: String(payload.dropFirst(21))) { appState.settingsStore.dropToolbarKind(k, before: targetId) }
            else if payload.hasPrefix("toolbar-kind:"), let k = ToolbarItemKind(rawValue: String(payload.dropFirst(13))) { appState.settingsStore.dropToolbarKind(k, before: targetId) }
            else if payload.hasPrefix("safarium-toolbar:move:"), let id = UUID(uuidString: String(payload.dropFirst(22))) { appState.settingsStore.moveToolbarItem(id: id, before: targetId) }
        }
    }

    private var pinnedNativeExtensionsView: some View {
        HStack(spacing: SafariMetrics.Toolbar.groupSpacing) {
            ForEach(windowState.pinnedNativeExtensions) { action in
                NativeExtensionToolbarButton(action: action, icon: appState.extensionIcon(for: action), isPrivate: windowState.isPrivate, isDisabled: windowState.isTabOverviewVisible, anchorBox: toolbarRootAnchorBox) {
                    appState.dismissAddressBarFocus(in: windowState); windowState.triggerNativeExtensionAction(id: action.id, anchorInWindow: $0)
                }
            }
        }
    }

    private var extensionsPopoverButtonView: some View {
        let isDisabled = windowState.isTabOverviewVisible
        return Button { windowState.isExtensionsPopoverPresented.toggle() } label: {
            Image(systemName: SafariSymbols.extensions).font(.system(size: 16.0, weight: .medium))
                .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: !isDisabled, colorScheme: effectiveToolbarColorScheme))
                .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight).contentShape(Circle())
        }.buttonStyle(.plain).disabled(isDisabled).help("扩展")
        .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight).toolbarGlassCapsule(isPrivate: windowState.isPrivate)
        .trackRootFrame { toolbarRootAnchorBox.update($0, for: "extensions") }
        .popover(isPresented: $windowState.isExtensionsPopoverPresented, arrowEdge: .bottom) {
            ExtensionsPopoverView(appState: appState, windowState: windowState, extensionPopupAnchor: toolbarRootAnchorBox.frame(for: "extensions"))
        }
    }

    private var backForwardCapsule: some View {
        let canBack = canGoBack, canFwd = canGoForward
        let extraGap = windowState.isSidebarVisible ? 0 : max(0, SafariMetrics.ToolbarIcons.leftToNavCapsuleGap - SafariMetrics.Toolbar.groupSpacing)
        return Group {
            if usesCompactSingleBackButton {
                Button { appState.goBack(in: windowState) } label: {
                    Image(systemName: SafariSymbols.back).font(.system(size: SafariMetrics.ToolbarIcons.navChevronSize, weight: .medium))
                        .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: canBack, colorScheme: effectiveToolbarColorScheme))
                        .offset(x: -0.7, y: -0.3).frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight).contentShape(Circle())
                }.buttonStyle(.plain).disabled(!canBack).help("后退 (⌘[)").contextMenu { historyMenuContent(forward: false) }
                    .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight).toolbarGlassCapsule(isPrivate: windowState.isPrivate)
            } else {
                HStack(spacing: 0) {
                    navButton(SafariSymbols.back, offsetX: 0.7, enabled: canBack, help: "后退 (⌘[)", forward: false) { appState.goBack(in: windowState) }
                    Rectangle().fill(SafariColors.divider.opacity(isActiveWindow ? 0.36 : 0.22)).frame(width: 0.75, height: 15)
                    navButton(SafariSymbols.forward, offsetX: -1.3, enabled: canFwd, help: "前进 (⌘])", forward: true) { appState.goForward(in: windowState) }
                }.frame(width: SafariMetrics.Toolbar.navPillWidth, height: SafariMetrics.Toolbar.capsuleHeight).toolbarGlassCapsule(isPrivate: windowState.isPrivate)
            }
        }.padding(.leading, extraGap)
    }

    private func navButton(_ symbol: String, offsetX: CGFloat, enabled: Bool, help: String, forward: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: SafariMetrics.ToolbarIcons.navChevronSize, weight: .medium))
                .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: enabled, colorScheme: effectiveToolbarColorScheme))
                .offset(x: offsetX).frame(width: 36, height: SafariMetrics.Toolbar.capsuleHeight).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled).help(help).contextMenu { historyMenuContent(forward: forward) }
    }

    @ViewBuilder
    private func historyMenuContent(forward: Bool) -> some View {
        let entries = appState.navigationHistoryEntriesForActiveTab(in: windowState)
        if entries.isEmpty { Text(forward ? "无前进历史记录" : "无后退历史记录") }
        else { ForEach(entries.prefix(12)) { e in Button(e.title.isEmpty ? SafariumURL.displayDomain(for: e.urlString) : e.title) { appState.navigateActiveTab(to: e.urlString, in: windowState) } } }
    }

    private func actionCapsule(entries: [ToolbarItemEntry]) -> some View {
        let isSidebarGroup = entries.count == 2 && entries.contains(where: { $0.kind == .sidebar }) && entries.contains(where: { $0.kind == .tabGroups })
        return HStack(spacing: 0) { ForEach(entries) { toolbarButton(for: $0.kind) } }
            .padding(.leading, isSidebarGroup ? 6 : 2.5).padding(.trailing, isSidebarGroup ? 4 : 3.5)
            .frame(width: isSidebarGroup ? SafariMetrics.Toolbar.sidebarGroupWidth : nil, height: SafariMetrics.Toolbar.capsuleHeight)
            .toolbarGlassCapsule(isPrivate: windowState.isPrivate)
    }

    private typealias IconSpec = (symbol: String, width: CGFloat, size: CGFloat, offset: CGSize, active: Bool, enabled: Bool, help: String, action: () -> Void)

    private func iconSpec(for kind: ToolbarItemKind) -> IconSpec? {
        let onPage = !(activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible
        let w = SafariMetrics.Toolbar.compactActionItemWidth, sz = SafariMetrics.ToolbarIcons.actionSize
        switch kind {
        case .sidebar: return (SafariSymbols.sidebar, 36, SafariMetrics.ToolbarIcons.sidebarSize, CGSize(width: -0.2, height: -0.6), false, true, "显示/隐藏边栏 (⇧⌘L)", { withAnimation(SafariAnimation.sidebarToggle) { windowState.isSidebarVisible.toggle() } })
        case .share: return (SafariSymbols.share, 34, 17, CGSize(width: -0.7, height: -1.5), false, onPage, "共享当前页面", { shareActivePage() })
        case .newTab: return (SafariSymbols.newTab, 36, 17, CGSize(width: -0.5, height: -0.3), false, true, "新建标签页 (⌘T)", {
            if windowState.isTabOverviewVisible { windowState.isTabOverviewVisible = false }
            withAnimation(SafariAnimation.tabSwitch) { _ = appState.createTab(in: windowState, select: true) }
            windowState.isAddressBarFocused = true
            DispatchQueue.main.async { if let win = resolvedToolbarContentView()?.window { NotificationCenter.default.post(name: .safariumReclaimAddressBarFocus, object: win) } }
        })
        case .tabOverview: return (SafariSymbols.tabOverview, 36, 16.5, CGSize(width: 0, height: -0.5), windowState.isTabOverviewVisible, true, "显示标签页概览 (⇧⌘\\)", {
            if !windowState.isTabOverviewVisible { appState.dismissAddressBarFocus(in: windowState); appState.captureActiveTabThumbnail(in: windowState) }
            windowState.isTabOverviewVisible.toggle()
        })
        case .bookmarks: return (SafariSymbols.bookmarks, w, sz, .zero, false, true, "显示书签", { withAnimation(SafariAnimation.sidebarToggle) { windowState.sidebarSection = .bookmarks; windowState.isSidebarVisible = true } })
        case .readingList: return (SafariSymbols.readingList, w, sz, .zero, false, true, "添加到阅读列表", {
            if let t = activeTab, !t.isStartPage { appState.addCurrentPageToReadingList(in: windowState) } else { withAnimation(SafariAnimation.sidebarToggle) { windowState.sidebarSection = .readingList; windowState.isSidebarVisible = true } }
        })
        case .history: return ("clock", w, sz, .zero, false, true, "显示历史记录 (⌘Y)", { withAnimation(SafariAnimation.sidebarToggle) { windowState.sidebarSection = .history; windowState.isSidebarVisible = true } })
        case .privacyReport: return ("shield.lefthalf.filled", w, sz, .zero, false, true, "隐私报告", { if let t = activeTab, !t.isStartPage { windowState.isSiteInfoPopoverPresented.toggle() } else { appState.openSettings(pane: .privacy) } })
        case .autoFill: return ("person.text.rectangle", w, sz, .zero, false, true, "自动填充设置", { appState.openSettings(pane: .autoFill) })
        case .printPage: return ("printer", w, sz, .zero, false, onPage, "打印当前页面 (⌘P)", { appState.printActivePage(in: windowState) })
        case .privateMode: return ("hand.raised", w, sz, .zero, false, true, "新建隐私浏览窗口 (⇧⌘N)", { _ = appState.onOpenNewWindow?(true, nil) })
        case .devTools: return (SafariSymbols.devTools, w, sz, .zero, false, true, "显示网页检查器 (⌥⌘I)", { appState.openDevTools(in: windowState) })
        default: return nil
        }
    }

    @ViewBuilder
    private func toolbarButton(for kind: ToolbarItemKind) -> some View {
        if let s = iconSpec(for: kind) {
            let btn = ToolbarIconButton(systemImage: s.symbol, width: s.width, iconSize: s.size, iconOffset: s.offset, isActive: s.active, isEnabled: s.enabled, help: s.help, action: s.action)
            if kind == .share { btn.trackRootFrame { toolbarRootAnchorBox.update($0, for: "share") } } else { btn }
        } else {
            switch kind {
            case .tabGroups:
                Button { presentTabGroupsMenu() } label: {
                    Image(systemName: SafariSymbols.tabGroupChevron).font(.system(size: 10.0, weight: .semibold))
                        .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: effectiveToolbarColorScheme))
                        .offset(x: -0.8).frame(width: 22, height: SafariMetrics.Toolbar.capsuleHeight).contentShape(Rectangle())
                }.buttonStyle(.plain).help("标签页组").trackRootFrame { toolbarRootAnchorBox.update($0, for: "tabGroups") }
                    .onChange(of: windowState.isTabGroupsPopoverPresented) { _, p in if p { windowState.isTabGroupsPopoverPresented = false; presentTabGroupsMenu() } }
            case .downloads:
                Button { windowState.isDownloadsPopoverPresented.toggle() } label: {
                    ZStack {
                        if let prog = appState.activeDownloadsProgress {
                            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 2).frame(width: 22, height: 22)
                            Circle().trim(from: 0, to: CGFloat(prog)).stroke(SafariColors.controlAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90)).frame(width: 22, height: 22)
                        }
                        Image(systemName: SafariSymbols.downloads).font(.system(size: 16.5, weight: .medium))
                            .foregroundStyle(appState.activeDownloadsProgress != nil ? SafariColors.controlAccent : SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: effectiveToolbarColorScheme))
                    }.frame(width: 36, height: SafariMetrics.Toolbar.capsuleHeight).contentShape(Rectangle())
                }.buttonStyle(.plain).help("显示下载").popover(isPresented: $windowState.isDownloadsPopoverPresented, arrowEdge: .bottom) { DownloadsPopoverView(appState: appState) }
            case .extensions:
                Button { windowState.isExtensionsPopoverPresented.toggle() } label: {
                    Image(systemName: SafariSymbols.extensions).font(.system(size: 16.0, weight: .medium))
                        .foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: true, colorScheme: effectiveToolbarColorScheme))
                        .frame(width: 28, height: SafariMetrics.Toolbar.capsuleHeight).contentShape(Rectangle())
                }.buttonStyle(.plain).help("扩展").popover(isPresented: $windowState.isExtensionsPopoverPresented, arrowEdge: .bottom) {
                    ExtensionsPopoverView(appState: appState, windowState: windowState, extensionPopupAnchor: toolbarRootAnchorBox.frame(for: "extensions"))
                }
            case .zoom:
                let canZoom = !(activeTab?.isStartPage ?? true) && !windowState.isTabOverviewVisible
                HStack(spacing: 0) {
                    ToolbarIconButton(systemImage: "minus.magnifyingglass", width: 30, iconSize: 14.5, isEnabled: canZoom, help: "缩小 (⌘-)") { appState.zoomOut(in: windowState) }
                    ToolbarIconButton(systemImage: "plus.magnifyingglass", width: 30, iconSize: 14.5, isEnabled: canZoom, help: "放大 (⌘+)") { appState.zoomIn(in: windowState) }
                }.contextMenu { Button("实际大小 (⌘0)") { appState.resetZoom(in: windowState) } }
            default: EmptyView()
            }
        }
    }

    private func resolvedToolbarContentView() -> NSView? {
        toolbarRootAnchorBox.view?.window?.contentView ?? NSApp.keyWindow?.contentView ?? NSApp.windows.first(where: { $0 is SafariBrowserWindow })?.contentView
    }
    private func presentTabGroupsMenu() {
        guard let cv = resolvedToolbarContentView() else { return }
        tabGroupsMenuCoordinator.present(appState: appState, windowState: windowState, buttonFrameInRoot: toolbarRootAnchorBox.frame(for: "tabGroups"), in: cv)
    }
    private func shareActivePage() {
        guard let tab = activeTab, !tab.isStartPage, let url = URL(string: tab.urlString), let cv = resolvedToolbarContentView() else { return }
        let cached = toolbarRootAnchorBox.frame(for: "share")
        let rect = (cached.width > 4 && cached.height > 4) ? cached : CGRect(x: max(12, cv.bounds.width - 118), y: 8, width: 34, height: 36)
        let rectInContent = NSRect(x: rect.minX, y: cv.isFlipped ? rect.minY : (cv.bounds.height - rect.maxY), width: rect.width, height: rect.height)
        let urlString = tab.urlString, pageTitle = tab.displayTitle
        sharingCoordinator.present(url: url, relativeTo: rectInContent, of: cv, onCopyLink: {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(urlString, forType: .string); windowState.showToast("已拷贝链接")
        }, onAddBookmark: {
            appState.addBookmark(title: pageTitle, urlString: urlString); windowState.showToast("已添加到书签")
        }, onAddToReadingList: { appState.addCurrentPageToReadingList(in: windowState) })
    }
}

private extension View {
    func toolbarGlassCapsule(isPrivate: Bool) -> some View { safariGlass(.regular, in: Capsule(), tint: isPrivate ? SafariColors.privateModeChromeTint : nil, interactive: true) }
}

private struct CustomizeToolbarDraggableItem<Content: View>: View {
    let entry: ToolbarItemEntry; let canRemove: Bool; let onRemove: () -> Void; @ViewBuilder let content: () -> Content
    @State private var isHovering = false
    var body: some View {
        content().overlay(alignment: .topTrailing) {
            if canRemove && isHovering {
                Button(action: onRemove) { Image(systemName: "xmark.circle.fill").font(.system(size: 13)).symbolRenderingMode(.palette).foregroundStyle(.white, Color.secondary.opacity(0.9)) }
                    .buttonStyle(.plain).offset(x: 4, y: -4).help("从工具栏移除\(entry.kind.displayName)")
            }
        }.onHover { hovering in if isHovering != hovering { isHovering = hovering } }
        .onDrag { NSItemProvider(object: "safarium-toolbar:move:\(entry.id.uuidString)" as NSString) }
        .help(canRemove ? "拖移以重新排列，或拖出工具栏以移除" : "拖移以重新排列")
    }
}

private struct SafariToolbarDropDelegate: DropDelegate {
    let targetEntryId: UUID?; @Binding var activeDropTargetEntryId: UUID?; @Binding var isDropTargetAtEnd: Bool
    let onPerformPayload: @MainActor (String, UUID?) -> Void
    func dropEntered(info: DropInfo) { activeDropTargetEntryId = targetEntryId; isDropTargetAtEnd = (targetEntryId == nil) }
    func dropExited(info: DropInfo) { if targetEntryId == activeDropTargetEntryId { activeDropTargetEntryId = nil }; if targetEntryId == nil { isDropTargetAtEnd = false } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        activeDropTargetEntryId = nil; isDropTargetAtEnd = false
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        let target = targetEntryId, cb = onPerformPayload
        _ = provider.loadObject(ofClass: NSString.self) { obj, _ in guard let s = obj as? String else { return }; Task { @MainActor in cb(s, target) } }
        return true
    }
}

private struct NativeExtensionToolbarButton: View {
    let action: NativeChromeExtensionAction; let icon: NSImage?; let isPrivate, isDisabled: Bool
    let anchorBox: ToolbarAnchorBox; let onTrigger: (CGRect) -> Void
    @Environment(\.controlActiveState) private var controlActiveState; @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    private var isActiveWindow: Bool { controlActiveState != .inactive }
    private var badgeColor: Color {
        let rgba = action.badgeBackgroundRGBA; guard rgba != 0 else { return SafariColors.controlAccent }
        let a = Double(rgba & 0xFF) / 255.0
        return a > 0.01 ? Color(.sRGB, red: Double((rgba >> 24) & 0xFF) / 255, green: Double((rgba >> 16) & 0xFF) / 255, blue: Double((rgba >> 8) & 0xFF) / 255, opacity: a) : SafariColors.controlAccent
    }
    var body: some View {
        Button {
            let r = anchorBox.frame(for: "ext:\(action.id)")
            onTrigger(r.width > 4 ? r : CGRect(x: 1080, y: 8, width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight))
        } label: {
            ZStack {
                if isHovering && !isDisabled { Circle().fill(SafariColors.capsuleHoverBackground).padding(4) }
                if let icon { Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous)).opacity(isDisabled ? 0.35 : (isActiveWindow ? 1 : 0.65)) }
                else { Image(systemName: SafariSymbols.extensions).font(.system(size: 15.5, weight: .medium)).foregroundStyle(SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: !isDisabled, colorScheme: colorScheme)) }
                if !action.badgeText.isEmpty {
                    Text(action.badgeText).font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 3.5).padding(.vertical, 1).background(Capsule().fill(badgeColor))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(3).allowsHitTesting(false)
                }
            }.frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight).contentShape(Circle())
        }.buttonStyle(.plain).disabled(isDisabled).help(action.tooltip.isEmpty ? action.name : action.tooltip)
        .frame(width: SafariMetrics.Toolbar.capsuleHeight, height: SafariMetrics.Toolbar.capsuleHeight).toolbarGlassCapsule(isPrivate: isPrivate)
        .trackRootFrame { anchorBox.update($0, for: "ext:\(action.id)") }
        .onHover { hovering in if isHovering != hovering { withAnimation(SafariAnimation.hover) { isHovering = hovering } } }
    }
}

private struct ToolbarIconButton: View {
    let systemImage: String; var width: CGFloat = SafariMetrics.Toolbar.compactActionItemWidth; var iconSize: CGFloat = SafariMetrics.ToolbarIcons.actionSize
    var iconWeight: Font.Weight = .medium; var iconOffset: CGSize = .zero; var isActive = false; var isEnabled = true; let help: String; let action: () -> Void
    @Environment(\.controlActiveState) private var controlActiveState; @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    private var isActiveWindow: Bool { controlActiveState != .inactive }
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: iconSize, weight: iconWeight))
                .foregroundStyle(isActive ? (isActiveWindow ? SafariColors.controlAccent : SafariColors.toolbarIcon(isActiveWindow: false, isEnabled: true, colorScheme: colorScheme))
                    : SafariColors.toolbarIcon(isActiveWindow: isActiveWindow, isEnabled: isEnabled, colorScheme: colorScheme))
                .offset(iconOffset).frame(width: width, height: 28).background { if (isHovering && isEnabled) || isActive { Capsule().fill(SafariColors.capsuleHoverBackground) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!isEnabled).help(help).onHover { hovering in if isHovering != hovering { withAnimation(SafariAnimation.hover) { isHovering = hovering } } }
    }
}

private struct FullscreenTrafficLightsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHoveringCluster = false
    private static let buttonSize: CGFloat = 14.0
    var body: some View {
        HStack(spacing: 9.0) {
            tlButton(Color(red: 1, green: 0.361, blue: 0.373), Color(red: 0.878, green: 0.267, blue: 0.278), "xmark", 7.5, Color(red: 0.32, green: 0.04, blue: 0.04), "关闭窗口") { NSApp.keyWindow?.performClose(nil) }
            ZStack { Circle().fill(colorScheme == .dark ? Color.white.opacity(0.20) : Color(red: 0.835, green: 0.835, blue: 0.835)); Circle().strokeBorder(Color.black.opacity(colorScheme == .dark ? 0.18 : 0.08), lineWidth: 0.5) }.frame(width: Self.buttonSize, height: Self.buttonSize)
            tlButton(Color(red: 0.157, green: 0.784, blue: 0.251), Color(red: 0.102, green: 0.671, blue: 0.161), "arrow.down.right.and.arrow.up.left", 6.5, Color(red: 0.02, green: 0.28, blue: 0.06), "退出全屏") { NSApp.keyWindow?.toggleFullScreen(nil) }
        }.padding(.leading, 10.8).offset(y: -0.2).onHover { hovering in if isHoveringCluster != hovering { isHoveringCluster = hovering } }
    }
    private func tlButton(_ fill: Color, _ stroke: Color, _ glyph: String, _ gSize: CGFloat, _ gColor: Color, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { ZStack { Circle().fill(fill); Circle().strokeBorder(stroke, lineWidth: 0.5); if isHoveringCluster { Image(systemName: glyph).font(.system(size: gSize, weight: .bold)).foregroundStyle(gColor) } }.frame(width: Self.buttonSize, height: Self.buttonSize) }.buttonStyle(.plain).help(help)
    }
}
