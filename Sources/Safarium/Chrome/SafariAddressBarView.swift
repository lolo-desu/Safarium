import AppKit
import SwiftUI

// MARK: - Native NSTextField Wrapper for Safari Smart Search Field

/// Non-draggable AppKit view that prevents `SafariWindowDragBackground` or `.onDrag` from stealing
/// clicks inside the address/search capsule, and triggers immediate focus on `mouseDown`.
final class AddressPillClickNSView: NSView {
    var onMouseDownFocus: (() -> Void)?
    var interceptsClicks: Bool = true

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard interceptsClicks else { return nil }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        if interceptsClicks, let onMouseDownFocus {
            onMouseDownFocus()
        } else {
            super.mouseDown(with: event)
        }
    }
}

private struct AddressPillClickCatcher: NSViewRepresentable {
    var interceptsClicks: Bool
    var onFocus: () -> Void

    func makeNSView(context: Context) -> AddressPillClickNSView {
        let view = AddressPillClickNSView()
        view.interceptsClicks = interceptsClicks
        view.onMouseDownFocus = onFocus
        return view
    }

    func updateNSView(_ nsView: AddressPillClickNSView, context: Context) {
        nsView.interceptsClicks = interceptsClicks
        nsView.onMouseDownFocus = onFocus
    }
}

/// Pure drag-blocking shield behind the entire address pill so clicking any edge or padding
/// of the pill never initiates a window drag via `SafariWindowDragBackground`.
private struct AddressPillDragShield: NSViewRepresentable {
    final class ShieldView: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
    }

    func makeNSView(context: Context) -> ShieldView { ShieldView() }
    func updateNSView(_ nsView: ShieldView, context: Context) {}
}

/// NSTextField subclass that immediately claims first responder (and selects existing URL text)
/// the instant SwiftUI attaches it to its NSWindow, so `Cmd+L` or a single click on the unfocused
/// URL pill never drops the first keystroke, paste (`Cmd+V`), `Return`, or `Esc`.
final class FocusAwareURLTextField: NSTextField {
    var shouldFocusOnAttach: Bool = false

    func claimFirstResponderAndSelectAll() {
        guard let win = window else {
            shouldFocusOnAttach = true
            return
        }
        shouldFocusOnAttach = false
        if win.firstResponder !== currentEditor() {
            win.makeFirstResponder(self)
        }
        if !stringValue.isEmpty {
            currentEditor()?.selectAll(nil)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, shouldFocusOnAttach else { return }
        claimFirstResponderAndSelectAll()
        DispatchQueue.main.async { [weak self] in
            guard let self, let win = self.window else { return }
            if win.firstResponder !== self.currentEditor() {
                win.makeFirstResponder(self)
                if !self.stringValue.isEmpty {
                    self.currentEditor()?.selectAll(nil)
                }
            }
        }
    }
}

/// Native NSTextField wrapper for Safari's Smart Search / URL Field:
/// automatically selects all text when focused via Cmd+L or click, syncs AXValue edits on Return,
/// and handles Return, Escape, Up/Down suggestion navigation cleanly.
struct SafariURLTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var placeholder: String
    var onCommit: (String) -> Void
    var onCancel: () -> Void
    var onMoveSelection: (Int) -> Void

    static let font = NSFont.systemFont(ofSize: 13.5, weight: .regular)

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> FocusAwareURLTextField {
        let field = FocusAwareURLTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Self.font
        field.textColor = .labelColor
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.stringValue = text
        field.shouldFocusOnAttach = isFocused
        return field
    }

    func updateNSView(_ nsView: FocusAwareURLTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        nsView.placeholderString = placeholder

        if isFocused {
            if let window = nsView.window {
                nsView.shouldFocusOnAttach = false
                if window.firstResponder !== nsView.currentEditor() {
                    nsView.claimFirstResponderAndSelectAll()
                    DispatchQueue.main.async {
                        guard self.isFocused, window.firstResponder !== nsView.currentEditor() else { return }
                        nsView.claimFirstResponderAndSelectAll()
                    }
                }
            } else {
                nsView.shouldFocusOnAttach = true
            }
        } else {
            nsView.shouldFocusOnAttach = false
            if nsView.window?.firstResponder === nsView.currentEditor() {
                nsView.abortEditing()
                nsView.window?.makeFirstResponder(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SafariURLTextField

        init(_ parent: SafariURLTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            if !parent.isFocused {
                parent.isFocused = true
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            if let field = obj.object as? NSTextField, parent.text != field.stringValue {
                parent.text = field.stringValue
            }
            if parent.isFocused {
                parent.isFocused = false
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let fieldValue = (control as? NSTextField)?.stringValue ?? ""
                let editorValue = textView.string
                let committed: String
                if fieldValue != parent.text && !fieldValue.isEmpty {
                    committed = fieldValue
                } else if editorValue != parent.text {
                    committed = editorValue
                } else {
                    committed = fieldValue.isEmpty ? parent.text : fieldValue
                }
                if parent.text != committed {
                    parent.text = committed
                }
                parent.onCommit(committed)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            if commandSelector == #selector(NSResponder.moveDown(_:)) {
                parent.onMoveSelection(1)
                return true
            }
            if commandSelector == #selector(NSResponder.moveUp(_:)) {
                parent.onMoveSelection(-1)
                return true
            }
            return false
        }
    }
}

// MARK: - Unified Liquid Glass Address & Smart Search Pill (0.0pt Vertical Drift)

/// Pixel-accurate macOS 26 Tahoe Unified Liquid Glass Address & Smart Search Pill.
/// Strictly fixed height (`32pt` Compact / `36pt` Separate & Start Page) — ZERO vertical displacement
/// during focus, typing, or suggestion display. Suggestions render in the window-level floating overlay
/// (`SafariSearchSuggestionsOverlay`) anchored cleanly `6pt` below `windowState.addressBarAnchorRect`.
public struct SafariAddressBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var isCompactMode: Bool
    public var onCloseTab: (() -> Void)?

    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    @State private var isHovering: Bool = false
    @State private var userNavigatedSuggestions: Bool = false

    public init(
        appState: AppState,
        windowState: BrowserWindowState,
        isCompactMode: Bool = false,
        onCloseTab: (() -> Void)? = nil
    ) {
        self.appState = appState
        self.windowState = windowState
        self.isCompactMode = isCompactMode
        self.onCloseTab = onCloseTab
    }

    private var activeTab: TabItem? {
        windowState.activeTab
    }

    private var isStartPage: Bool {
        activeTab?.isStartPage ?? true
    }

    private var pillHeight: CGFloat {
        isCompactMode ? 32 : SafariMetrics.Toolbar.addressBarHeight
    }

    private var isActiveWindow: Bool {
        controlActiveState != .inactive
    }

    private var showActiveFocusRing: Bool {
        windowState.isAddressBarFocused && isActiveWindow
    }

    private var unfocusedDisplayText: String {
        guard let tab = activeTab else { return "搜索或输入网站名称" }
        if tab.isStartPage {
            return "搜索或输入网站名称"
        }
        if appState.settingsStore.settings.showFullWebsiteAddress {
            return tab.urlString
        }
        return tab.displayDomain
    }

    private var inlineSearchHintSuffix: String? {
        guard windowState.isAddressBarFocused else { return nil }
        let trimmed = windowState.addressBarDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, SafariumURL.isSearchQuery(trimmed) else {
            return nil
        }
        return appState.settingsStore.settings.searchEngine.inlineSearchHint
    }

    private var flattenedSuggestions: [AddressBarSuggestion] {
        appState.groupedSuggestions(for: windowState.addressBarDraftText, in: windowState)
            .flatMap(\.items)
    }

    public var body: some View {
        capsuleBar
            .frame(height: pillHeight)
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("SafariWindowRoot"))
                    Color.clear
                        .onAppear {
                            if frame.width > 10 && frame.height > 10 {
                                windowState.addressBarAnchorRect = frame
                            }
                        }
                        .onChange(of: frame) { _, newFrame in
                            if newFrame.width > 10 && newFrame.height > 10 {
                                windowState.addressBarAnchorRect = newFrame
                            }
                        }
                }
            }
            .onChange(of: windowState.activeTabId) { _, _ in
                isHovering = false
            }
            .onChange(of: windowState.isAddressBarFocused) { _, focused in
                userNavigatedSuggestions = false
                if focused {
                    if let tab = activeTab, !tab.isStartPage {
                        windowState.addressBarDraftText = tab.urlString
                    } else {
                        windowState.addressBarDraftText = ""
                    }
                    windowState.selectedSuggestionIndex = 0
                    appState.fetchLiveSearchSuggestions(for: windowState.addressBarDraftText, in: windowState)
                } else {
                    windowState.selectedSuggestionIndex = 0
                    appState.cancelLiveSearchSuggestions(in: windowState)
                }
            }
            .onChange(of: windowState.addressBarDraftText) { _, newText in
                guard windowState.isAddressBarFocused else { return }
                userNavigatedSuggestions = false
                windowState.selectedSuggestionIndex = 0
                appState.fetchLiveSearchSuggestions(for: newText, in: windowState)
            }
            .onChange(of: appState.settingsStore.settings.searchEngine) { _, _ in
                guard windowState.isAddressBarFocused else { return }
                appState.fetchLiveSearchSuggestions(for: windowState.addressBarDraftText, in: windowState)
            }
    }

    private var capsuleBar: some View {
        HStack(spacing: 4) {
            leadingControls
            centerField
            trailingControls
        }
        .padding(.horizontal, windowState.isAddressBarFocused ? 10 : (isCompactMode ? 8 : 6))
        .frame(height: pillHeight)
        .background {
            AddressPillDragShield()
        }
        .modifier(AddressPillGlassModifier(
            isCompactMode: isCompactMode,
            isStartPage: isStartPage,
            isFocused: windowState.isAddressBarFocused,
            isPrivate: windowState.isPrivate,
            colorScheme: colorScheme
        ))
        .overlay {
            loadingProgressBar
        }
        .overlay {
            // Smooth continuous macOS 26 Tahoe blue focus ring (matches media_1798472340084_10870c2a.jpg)
            ZStack {
                Capsule()
                    .stroke(Color.accentColor.opacity(showActiveFocusRing ? 0.24 : 0.0), lineWidth: 5.0)
                Capsule()
                    .strokeBorder(Color.accentColor.opacity(showActiveFocusRing ? 0.72 : 0.0), lineWidth: 2.5)
            }
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.16), value: showActiveFocusRing)
        }
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
        }
        .onTapGesture {
            activateAddressBarFocus()
        }
    }

    private func activateAddressBarFocus() {
        if !windowState.isAddressBarFocused {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                windowState.isAddressBarFocused = true
            }
        }
    }

    @ViewBuilder
    private var leadingControls: some View {
        if windowState.isAddressBarFocused {
            EmptyView()
        } else if isCompactMode {
            // Compact active tab: hover close button on far left
            if isHovering, let onCloseTab, windowState.visibleTabs.count > 1 {
                Button(action: onCloseTab) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(SafariColors.capsuleHoverBackground))
                }
                .buttonStyle(.plain)
                .help("关闭标签页")
            } else {
                Color.clear.frame(width: 16, height: 1)
            }
        } else if let tab = activeTab, !tab.isStartPage {
            // Separate mode on webpage: native macOS 26 Page Menu / Site Info button on left
            Button {
                windowState.isSiteInfoPopoverPresented.toggle()
            } label: {
                Image(systemName: tab.isHTTPS ? "list.bullet.below.rectangle" : SafariSymbols.insecureWarning)
                    .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                    .foregroundStyle(tab.isHTTPS ? AnyShapeStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow)) : AnyShapeStyle(.orange))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("网站设置与安全信息")
            .popover(isPresented: $windowState.isSiteInfoPopoverPresented, arrowEdge: .bottom) {
                SiteInfoPopoverView(appState: appState, windowState: windowState)
            }
        }
    }

    @ViewBuilder
    private var centerField: some View {
        if windowState.isAddressBarFocused {
            HStack(spacing: 6) {
                Image(systemName: SafariSymbols.search)
                    .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                    .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))

                GeometryReader { fieldGeo in
                    ZStack(alignment: .leading) {
                        SafariURLTextField(
                            text: $windowState.addressBarDraftText,
                            isFocused: $windowState.isAddressBarFocused,
                            placeholder: "搜索或输入网站名称",
                            onCommit: { raw in
                                commitNavigation(rawInput: raw)
                            },
                            onCancel: {
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                                    appState.dismissAddressBarFocus(in: windowState)
                                }
                            },
                            onMoveSelection: { delta in
                                moveSelection(delta: delta)
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                        // Native Safari 26 inline suffix right after caret: `123|— 搜索“谷歌”`
                        if let hint = inlineSearchHintSuffix {
                            let typedWidth = ceil((windowState.addressBarDraftText as NSString)
                                .size(withAttributes: [.font: SafariURLTextField.font]).width)
                            let suffixOffset = typedWidth + 4
                            if suffixOffset + 76 < fieldGeo.size.width {
                                Text(hint)
                                    .font(.system(size: 13.5, weight: .regular))
                                    .foregroundStyle(Color.primary.opacity(0.46))
                                    .lineLimit(1)
                                    .padding(.leading, suffixOffset)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 20)
            }
            .frame(maxWidth: .infinity)
            .transition(.opacity)
        } else {
            // Centered search prompt (Start Page) or centered domain display (Separate & Compact modes)
            HStack(spacing: 6) {
                Spacer(minLength: 0)

                if let tab = activeTab {
                    if tab.isStartPage {
                        Image(systemName: SafariSymbols.search)
                            .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                            .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                    } else if isCompactMode {
                        if let favicon = appState.favicon(for: tab.urlString) {
                            Image(nsImage: favicon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 15, height: 15)
                                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                                .opacity(isActiveWindow ? 1.0 : 0.65)
                        } else {
                            Image(systemName: SafariSymbols.globe)
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                        }
                    }

                    Text(unfocusedDisplayText)
                        .font(SafariTypography.urlBar)
                        .foregroundStyle(
                            tab.isStartPage
                                ? SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow)
                                : SafariColors.tabTitleColor(isActiveWindow: isActiveWindow, isActiveTab: true)
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Image(systemName: SafariSymbols.search)
                        .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                        .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                    Text("搜索或输入网站名称")
                        .font(SafariTypography.urlBar)
                        .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .overlay {
                // Native AppKit mouseDown catcher ensures clicking ANY pixel in the unfocused pill
                // immediately expands & focuses on shot #1 without being swallowed by window drag or .onDrag!
                AddressPillClickCatcher(interceptsClicks: !windowState.isAddressBarFocused) {
                    activateAddressBarFocus()
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var trailingControls: some View {
        if let tab = activeTab, !tab.isStartPage, !windowState.isAddressBarFocused {
            HStack(spacing: 2) {
                if tab.isAudioPlaying || tab.isMuted {
                    Button {
                        appState.toggleMuteTab(tab.id, in: windowState)
                    } label: {
                        Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying)
                            .font(.system(size: 11.5))
                            .foregroundStyle(tab.isMuted ? .secondary : Color.accentColor)
                            .frame(width: 20, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help(tab.isMuted ? "取消静音" : "将标签页静音")
                }

                if isCompactMode {
                    if tab.isLoading {
                        Button {
                            appState.reloadOrStop(in: windowState)
                        } label: {
                            Image(systemName: SafariSymbols.stop)
                                .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                                .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("停止加载")
                    } else {
                        // Compact active tab puts Page Menu on right (matching active/04-webpage-compact-tabs.png)
                        Button {
                            windowState.isSiteInfoPopoverPresented.toggle()
                        } label: {
                            Image(systemName: "list.bullet.below.rectangle")
                                .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                                .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("网站设置与安全信息")
                        .popover(isPresented: $windowState.isSiteInfoPopoverPresented, arrowEdge: .bottom) {
                            SiteInfoPopoverView(appState: appState, windowState: windowState)
                        }
                    }
                } else {
                    // Separate mode puts Reload / Stop on right (matching active/05-webpage-separate-tabs.png)
                    Button {
                        appState.reloadOrStop(in: windowState)
                    } label: {
                        Image(systemName: tab.isLoading ? SafariSymbols.stop : SafariSymbols.reload)
                            .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                            .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tab.isLoading ? "停止加载" : "重新加载此页面")
                }
            }
        }
    }

    @ViewBuilder
    private var loadingProgressBar: some View {
        if let tab = activeTab, tab.isLoading && tab.loadingProgress > 0.01 && tab.loadingProgress < 0.995 {
            GeometryReader { geo in
                Rectangle()
                    .fill(SafariColors.loadingBarBlue)
                    .frame(
                        width: max(18, geo.size.width * min(1.0, max(0.06, tab.loadingProgress))),
                        height: SafariMetrics.Toolbar.loadingBarHeight
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .animation(SafariAnimation.loadingBar, value: tab.loadingProgress)
            }
            .clipShape(Capsule())
            .allowsHitTesting(false)
        }
    }

    private func moveSelection(delta: Int) {
        let count = flattenedSuggestions.count
        guard count > 0 else {
            windowState.selectedSuggestionIndex = -1
            return
        }
        userNavigatedSuggestions = true
        let current = windowState.selectedSuggestionIndex
        if current < 0 || current >= count {
            windowState.selectedSuggestionIndex = delta > 0 ? 0 : count - 1
        } else {
            windowState.selectedSuggestionIndex = (current + delta + count) % count
        }
    }

    private func commitNavigation(rawInput: String) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let isExplicitURL = !trimmed.isEmpty && !SafariumURL.isSearchQuery(trimmed)
        let items = flattenedSuggestions
        let idx = windowState.selectedSuggestionIndex
        if idx >= 0, idx < items.count {
            let item = items[idx]
            // Never hijack an explicit URL (`http://...`, `example.com`) to a search suggestion unless user arrowed to it
            let shouldSkipSearchHijack = isExplicitURL && !userNavigatedSuggestions && (item.kind == .search || item.kind == .recentSearch)
            if !shouldSkipSearchHijack {
                if item.kind == .search || item.kind == .recentSearch {
                    appState.recordRecentSearch(item.title)
                }
                appState.dismissAddressBarFocus(in: windowState)
                appState.navigateActiveTab(to: item.urlString, in: windowState)
                return
            }
        }
        appState.dismissAddressBarFocus(in: windowState)
        appState.navigateActiveTab(to: rawInput, in: windowState)
    }
}

// MARK: - Window-Level Floating Search Suggestions Popover (Native macOS 26 Safari Design)

/// Renders strictly at the root window overlay layer (`zIndex = 12`) anchored below `windowState.addressBarAnchorRect`,
/// completely decoupled from toolbar layout (0.0pt vertical shift!) and always above CEF webviews.
/// Matches `media_1798472340084_10870c2a.jpg`: wider rounded Liquid Glass card (`r=20pt`),
/// muted section headers (`谷歌建议` / `书签和历史记录`), `26×26pt` `r=7pt` icon badges,
/// prefix-dark + completion-gray typography, and full-width `r=10pt` Tahoe blue selection row.
public struct SafariSearchSuggestionsOverlay: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var onDropdownFrameChanged: (CGRect) -> Void

    @Environment(\.colorScheme) private var colorScheme

    public init(
        appState: AppState,
        windowState: BrowserWindowState,
        onDropdownFrameChanged: @escaping (CGRect) -> Void = { _ in }
    ) {
        self.appState = appState
        self.windowState = windowState
        self.onDropdownFrameChanged = onDropdownFrameChanged
    }

    private var sections: [AddressBarSuggestionSection] {
        guard windowState.isAddressBarFocused else { return [] }
        return appState.groupedSuggestions(for: windowState.addressBarDraftText, in: windowState)
    }

    public var body: some View {
        let currentSections = sections
        let flatItems = currentSections.flatMap(\.items)

        GeometryReader { winGeo in
            let pill = windowState.addressBarAnchorRect
            if windowState.isAddressBarFocused,
               !flatItems.isEmpty,
               pill.width > 40,
               winGeo.size.width > 120
            {
                let idealCardWidth = max(pill.width + SafariMetrics.Suggestions.extraHorizontalWidth, SafariMetrics.Suggestions.minWidth)
                let cardWidth = min(idealCardWidth, min(690, winGeo.size.width - 24))
                let rawLeft = pill.midX - cardWidth / 2.0
                let clampedLeft = min(max(12, rawLeft), max(12, winGeo.size.width - cardWidth - 12))
                let topY = pill.maxY + SafariMetrics.Suggestions.verticalOffset

                suggestionCardContent(sections: currentSections, flatItems: flatItems)
                    .frame(width: cardWidth)
                    .safariGlassCard(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .popover)
                    .overlay {
                        RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08),
                                lineWidth: 0.5
                            )
                            .allowsHitTesting(false)
                    }
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16), radius: 22, x: 0, y: 10)
                    .background {
                        GeometryReader { cardGeo in
                            let cardRect = cardGeo.frame(in: .named("SafariWindowRoot"))
                            Color.clear
                                .onAppear { onDropdownFrameChanged(cardRect) }
                                .onChange(of: cardRect) { _, newRect in
                                    onDropdownFrameChanged(newRect)
                                }
                                .onDisappear { onDropdownFrameChanged(.zero) }
                        }
                    }
                    .offset(x: clampedLeft, y: topY)
                    .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
            } else {
                Color.clear
                    .frame(width: 0, height: 0)
                    .onAppear { onDropdownFrameChanged(.zero) }
            }
        }
        .animation(.spring(response: 0.20, dampingFraction: 0.88), value: currentSections)
    }

    private func suggestionCardContent(
        sections: [AddressBarSuggestionSection],
        flatItems: [AddressBarSuggestion]
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { secIdx, section in
                if secIdx > 0 {
                    Divider()
                        .opacity(0.35)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                }

                Text(section.title)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color.primary.opacity(0.45))
                    .padding(.leading, SafariMetrics.Suggestions.sectionHeaderLeading)
                    .padding(.top, secIdx == 0 ? SafariMetrics.Suggestions.sectionHeaderTopPadding : 4)
                    .padding(.bottom, 4)

                ForEach(section.items) { item in
                    let flatIdx = flatItems.firstIndex(where: { $0.id == item.id }) ?? -1
                    let isSelected = flatIdx == windowState.selectedSuggestionIndex
                    suggestionRow(item: item, flatIndex: flatIdx, isSelected: isSelected)
                }
            }
        }
        .padding(.bottom, 10)
    }

    private func suggestionRow(item: AddressBarSuggestion, flatIndex: Int, isSelected: Bool) -> some View {
        Button {
            if item.kind == .search || item.kind == .recentSearch {
                appState.recordRecentSearch(item.title)
            }
            appState.dismissAddressBarFocus(in: windowState)
            appState.navigateActiveTab(to: item.urlString, in: windowState)
        } label: {
            HStack(spacing: 12) {
                // 26×26pt rounded-square icon badge (matches native Safari 26 media_1798472340084_10870c2a.jpg)
                ZStack {
                    RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.badgeCornerRadius, style: .continuous)
                        .fill(
                            isSelected
                                ? Color.white.opacity(0.22)
                                : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
                        )
                    if (item.kind == .bookmark || item.kind == .history || item.kind == .topHit),
                       let fav = appState.favicon(for: item.urlString)
                    {
                        Image(nsImage: fav)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 16, height: 16)
                            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                    } else {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.75))
                    }
                }
                .frame(width: SafariMetrics.Suggestions.badgeSize, height: SafariMetrics.Suggestions.badgeSize)

                VStack(alignment: .leading, spacing: 1.5) {
                    formattedTitleText(item.title, query: windowState.addressBarDraftText, isSelected: isSelected)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !item.subtitle.isEmpty {
                        Text(item.subtitle)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.84) : Color.primary.opacity(0.52))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 8)
            }
            .padding(.horizontal, SafariMetrics.Suggestions.rowHorizontalInset)
            .padding(.vertical, item.subtitle.isEmpty ? 6 : 6.5)
            .frame(minHeight: item.subtitle.isEmpty ? SafariMetrics.Suggestions.rowHeightSingle : SafariMetrics.Suggestions.rowHeightDouble)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.rowCornerRadius, style: .continuous)
                        .fill(Color.accentColor)
                }
            }
            .padding(.horizontal, SafariMetrics.Suggestions.rowHorizontalInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering, flatIndex >= 0 {
                windowState.selectedSuggestionIndex = flatIndex
            }
        }
    }

    private func formattedTitleText(_ title: String, query: String, isSelected: Bool) -> Text {
        if isSelected {
            return Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Color.white)
        }

        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty,
           title.lowercased().hasPrefix(trimmedQuery.lowercased()),
           trimmedQuery.count < title.count
        {
            let splitIndex = title.index(title.startIndex, offsetBy: trimmedQuery.count)
            let prefixPart = String(title[..<splitIndex])
            let suffixPart = String(title[splitIndex...])
            let prefixStyled = Text(prefixPart)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Color.primary.opacity(0.92))
            let suffixStyled = Text(suffixPart)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Color.primary.opacity(0.48))
            return Text("\(prefixStyled)\(suffixStyled)")
        }

        return Text(title)
            .font(.system(size: 13.5, weight: .regular))
            .foregroundStyle(Color.primary.opacity(0.90))
    }
}

// MARK: - Pure Native macOS 26 Tahoe Liquid Glass Surface for Address Pill

private struct AddressPillGlassModifier: ViewModifier {
    let isCompactMode: Bool
    let isStartPage: Bool
    let isFocused: Bool
    let isPrivate: Bool
    let colorScheme: ColorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if isFocused {
            // Focused input capsule uses crisp active Tahoe Liquid Glass under the blue focus ring
            content
                .safariGlass(
                    .activeCapsule,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: false
                )
        } else if isCompactMode || isStartPage {
            content
                .safariGlass(
                    .activeCapsule,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: !isCompactMode
                )
        } else {
            content
                .safariGlass(
                    .regular,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: true
                )
        }
    }
}
