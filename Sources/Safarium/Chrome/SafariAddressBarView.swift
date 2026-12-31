import AppKit
import SwiftUI

extension Notification.Name {
    /// Posted by `SafariWindowController` (on `windowDidBecomeKey`) and `SafariToolbarView` (after `1→2` tab swap)
    /// so `FocusAwareURLTextField` reliably claims AppKit first responder with a blinking caret.
    static let safariumReclaimAddressBarFocus = Notification.Name("SafariumReclaimAddressBarFocus")
}

// MARK: - Native NSTextField Wrapper for Safari Smart Search Field

/// NSTextField subclass that immediately claims first responder (and selects existing URL text)
/// as soon as SwiftUI finishes attaching it to its NSWindow, so `Cmd+L`, `Cmd+T`, toolbar `+`,
/// fresh launch, or a single click on the unfocused URL pill never drops focus or the first keystroke.
final class FocusAwareURLTextField: NSTextField {
    var shouldFocusOnAttach: Bool = false
    let mountedAt: Date = Date()
    private var reclaimObserver: NSObjectProtocol?

    deinit {
        if let observer = reclaimObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func claimFirstResponderAndSelectAll() {
        guard let win = window else {
            shouldFocusOnAttach = true
            return
        }
        shouldFocusOnAttach = false
        if win.firstResponder !== currentEditor() {
            win.makeFirstResponder(self)
        }
        if let editor = currentEditor() as? NSTextView {
            editor.insertionPointColor = NSColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 1.0)
            if !stringValue.isEmpty {
                editor.selectAll(nil)
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer = reclaimObserver {
            NotificationCenter.default.removeObserver(observer)
            reclaimObserver = nil
        }
        guard let win = window else { return }

        reclaimObserver = NotificationCenter.default.addObserver(
            forName: .safariumReclaimAddressBarFocus,
            object: win,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.window === win else { return }
                self.claimFirstResponderAndSelectAll()
            }
        }

        guard shouldFocusOnAttach else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil, self.shouldFocusOnAttach else { return }
            self.claimFirstResponderAndSelectAll()
        }
        // Second settle tick guards against 1→2 tab view swap (`centeredNativeLayout` -> `flowModularLayout`)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, let win = self.window, self.shouldFocusOnAttach || win.firstResponder !== self.currentEditor() else { return }
            if let coord = self.delegate as? SafariURLTextField.Coordinator, coord.parent.isFocused {
                self.claimFirstResponderAndSelectAll()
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
    var activeTabId: UUID?
    var placeholder: String
    var onCommit: (String) -> Void
    var onCancel: () -> Void
    var onMoveSelection: (Int) -> Void

    static let font = NSFont.systemFont(ofSize: 13.0, weight: .regular)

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
        let editor = nsView.currentEditor() as? NSTextView
        let hasMarkedText = editor?.hasMarkedText() ?? false
        let currentText = editor?.string ?? nsView.stringValue
        if !hasMarkedText && currentText != text {
            nsView.stringValue = text
        }
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }

        if isFocused {
            if let window = nsView.window {
                if window.firstResponder !== nsView.currentEditor() {
                    nsView.shouldFocusOnAttach = true
                    DispatchQueue.main.async {
                        guard self.isFocused, nsView.window === window else { return }
                        nsView.claimFirstResponderAndSelectAll()
                    }
                } else {
                    nsView.shouldFocusOnAttach = false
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
            if let field = obj.object as? NSTextField,
               let editor = field.currentEditor() as? NSTextView
            {
                editor.insertionPointColor = NSColor(srgbRed: 0.0, green: 0.478, blue: 1.0, alpha: 1.0)
            }
            if !parent.isFocused {
                parent.isFocused = true
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
            // Guard against transient detach/layout notifications immediately after mount
            if let focusField = field as? FocusAwareURLTextField,
               Date().timeIntervalSince(focusField.mountedAt) < 0.18
            {
                return
            }
            let tabIdAtEnd = parent.activeTabId
            // Defer one runloop tick so `1→2` tab layout swaps (`centeredNativeLayout` -> `flowModularLayout`)
            // or tab creation (`Cmd+T` / toolbar `+`) do not clobber `isFocused = false` on the outgoing field!
            DispatchQueue.main.async { [weak self, weak field] in
                guard let self, let field else { return }
                // If this text field was unmounted/detached during a layout swap, NEVER clear focus
                guard field.window != nil, field.superview != nil else { return }
                // If active tab changed (e.g. `Cmd+T` or `+`), NEVER clear the new tab's focus
                guard self.parent.activeTabId == tabIdAtEnd else { return }
                // If another URL text field already claimed first responder, keep focus active
                if let firstResp = field.window?.firstResponder {
                    if firstResp is FocusAwareURLTextField { return }
                    if let tv = firstResp as? NSTextView, (tv.delegate as AnyObject) is FocusAwareURLTextField { return }
                }
                if self.parent.isFocused {
                    self.parent.isFocused = false
                }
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
        isCompactMode
            ? SafariMetrics.TabBar.compactActiveHeight
            : SafariMetrics.Toolbar.addressBarHeight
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

    private var hasStartPageWallpaper: Bool {
        isStartPage && appState.settingsStore.hasActiveStartPageWallpaper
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
                .transaction { $0.animation = nil }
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
        .padding(.leading, windowState.isAddressBarFocused ? 11 : (isCompactMode ? 8 : 6))
        .padding(.trailing, windowState.isAddressBarFocused ? 11 : (isCompactMode ? 8.5 : 6))
        .frame(height: pillHeight)
        .clipShape(Capsule())
        .overlay {
            loadingProgressBar
        }
        .modifier(AddressPillGlassModifier(
            isCompactMode: isCompactMode,
            isStartPage: isStartPage,
            hasStartPageWallpaper: hasStartPageWallpaper,
            isFocused: windowState.isAddressBarFocused,
            isPrivate: windowState.isPrivate,
            colorScheme: colorScheme
        ))
        .overlay {
            // Single flat, zero-blur native macOS 26 `3.5pt` outer keyboard focus ring (`NSColor.keyboardFocusIndicatorColor`)
            // strictly bound to the pill's own capsule geometry with synchronized opacity (zero independent animation / pre-jump).
            Capsule()
                .stroke(
                    SafariColors.focusRing,
                    lineWidth: SafariMetrics.Toolbar.focusRingWidth
                )
                .padding(-SafariMetrics.Toolbar.focusRingWidth / 2)
                .opacity(showActiveFocusRing ? 1.0 : 0.0)
                .allowsHitTesting(false)
        }
        .contentShape(Capsule())
        .onHover { hovering in
            if isHovering != hovering {
                withAnimation(SafariAnimation.hover) {
                    isHovering = hovering
                }
            }
        }
    }

    private func activateAddressBarFocus() {
        if !windowState.isAddressBarFocused {
            windowState.isAddressBarFocused = true
        }
    }

    private func isNeutralOrSecureURL(_ urlString: String, isHTTPS: Bool) -> Bool {
        if isHTTPS { return true }
        guard let url = URL(string: urlString) else { return true }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "file" || scheme == "about" || scheme == "safarium" {
            return true
        }
        let host = url.host?.lowercased() ?? ""
        return host == "localhost"
            || host == "127.0.0.1"
            || host == "::1"
            || host == "[::1]"
            || host.hasSuffix(".local")
    }

    @ViewBuilder
    private var leadingControls: some View {
        if windowState.isAddressBarFocused {
            EmptyView()
        } else if isCompactMode, windowState.visibleTabs.count > 1 {
            // Compact multi-tab active pill: hover close button on far left
            if isHovering, let onCloseTab {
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
        } else if !isCompactMode, let tab = activeTab, !tab.isStartPage {
            // Separate mode on webpage: native macOS 26 Page Menu / Site Info button on left
            // Treat loopback hosts (`localhost`, `127.0.0.1`, `::1`) as local/neutral (not insecure orange ⚠)
            let isNeutralOrSecure = isNeutralOrSecureURL(tab.urlString, isHTTPS: tab.isHTTPS)
            Button {
                windowState.isSiteInfoPopoverPresented.toggle()
            } label: {
                Image(systemName: isNeutralOrSecure ? "list.bullet.below.rectangle" : SafariSymbols.insecureWarning)
                    .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                    .foregroundStyle(isNeutralOrSecure ? AnyShapeStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow)) : AnyShapeStyle(.orange))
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

                SafariURLTextField(
                    text: $windowState.addressBarDraftText,
                    isFocused: $windowState.isAddressBarFocused,
                    activeTabId: windowState.activeTabId,
                    placeholder: "搜索或输入网站名称",
                    onCommit: { raw in
                        commitNavigation(rawInput: raw)
                    },
                    onCancel: {
                        appState.dismissAddressBarFocus(in: windowState)
                        NSApp.keyWindow?.makeFirstResponder(nil)
                    },
                    onMoveSelection: { delta in
                        moveSelection(delta: delta)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: 20, alignment: .leading)
                .overlay(alignment: .leading) {
                    // Native Safari 26 inline suffix right after caret: `123|— 搜索“谷歌”`
                    // Measured in a non-animated overlay so `SafariURLTextField` never suffers a 2-pass GeometryReader layout jump.
                    if let hint = inlineSearchHintSuffix {
                        GeometryReader { fieldGeo in
                            let typedWidth = ceil((windowState.addressBarDraftText as NSString)
                                .size(withAttributes: [.font: SafariURLTextField.font]).width)
                            let hintWidth = ceil((hint as NSString)
                                .size(withAttributes: [.font: SafariURLTextField.font]).width)
                            let suffixOffset = typedWidth + 4
                            if suffixOffset + hintWidth + 12 < fieldGeo.size.width {
                                Text(hint)
                                    .font(.system(size: 13.0, weight: .regular))
                                    .foregroundStyle(Color.primary.opacity(0.46))
                                    .lineLimit(1)
                                    .padding(.leading, suffixOffset)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            }
                        }
                        .allowsHitTesting(false)
                        .transaction { $0.animation = nil }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .transition(.identity)
        } else {
            // Pure SwiftUI Button exposes genuine AXButton and passes full-capsule hit-testing
            // over SafariWindowDragBackground without NSViewRepresentable glass portal interference!
            Button {
                activateAddressBarFocus()
            } label: {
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
                .background(Color.primary.opacity(0.0001))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("地址和搜索栏")
            .transition(.identity)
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
                            .foregroundStyle(tab.isMuted ? .secondary : SafariColors.controlAccent)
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
                                .frame(width: 20, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("停止加载")
                    } else {
                        // Compact active tab puts Page Menu on right (`13.5pt` center from pill right edge -> 0.0pt vs active/04)
                        Button {
                            windowState.isSiteInfoPopoverPresented.toggle()
                        } label: {
                            Image(systemName: "list.bullet.below.rectangle")
                                .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                                .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow))
                                .frame(width: 20, height: 22)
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
    @ObservedObject private var anchor: AddressBarAnchorState
    public var onDropdownFrameChanged: (CGRect) -> Void

    @Environment(\.colorScheme) private var colorScheme

    public init(
        appState: AppState,
        windowState: BrowserWindowState,
        onDropdownFrameChanged: @escaping (CGRect) -> Void = { _ in }
    ) {
        self.appState = appState
        self.windowState = windowState
        self._anchor = ObservedObject(wrappedValue: windowState.addressBarAnchor)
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
            let pill = anchor.rect
            if windowState.isAddressBarFocused,
               !flatItems.isEmpty,
               pill.width > 40,
               winGeo.size.width > 120
            {
                let idealCardWidth = max(pill.width + SafariMetrics.Suggestions.extraHorizontalWidth, SafariMetrics.Suggestions.minWidth)
                let cardWidth = min(idealCardWidth, winGeo.size.width - 24)
                let rawLeft = pill.midX - cardWidth / 2.0
                let clampedLeft = min(max(12, rawLeft), max(12, winGeo.size.width - cardWidth - 12))
                // Anchor exact `verticalOffset` (4.5pt) cleanly below the outer edge of the 3.5pt blue focus ring
                let topY = pill.maxY + SafariMetrics.Toolbar.focusRingWidth + SafariMetrics.Suggestions.verticalOffset
                let maxCardHeight = min(SafariMetrics.Suggestions.maxHeight, max(180, winGeo.size.height - topY - 16))
                let needsScroll = estimatedSuggestionsHeight(for: currentSections) > maxCardHeight

                Group {
                    if needsScroll {
                        ScrollView(.vertical, showsIndicators: false) {
                            suggestionCardContent(sections: currentSections, flatItems: flatItems)
                        }
                        .frame(height: maxCardHeight)
                    } else {
                        suggestionCardContent(sections: currentSections, flatItems: flatItems)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(width: cardWidth)
                .clipShape(RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .continuous))
                .safariGlassCard(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .popover)
                    .overlay {
                        RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .continuous)
                            .strokeBorder(
                                Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10),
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
            } else {
                Color.clear
                    .frame(width: 0, height: 0)
                    .onAppear { onDropdownFrameChanged(.zero) }
            }
        }
    }

    private func estimatedSuggestionsHeight(for sections: [AddressBarSuggestionSection]) -> CGFloat {
        var total: CGFloat = 10
        for (secIdx, section) in sections.enumerated() {
            if secIdx > 0 {
                total += 9
            }
            total += (secIdx == 0 ? SafariMetrics.Suggestions.sectionHeaderTopPadding : 4) + 16 + 5
            for item in section.items {
                total += item.subtitle.isEmpty
                    ? SafariMetrics.Suggestions.rowHeightSingle
                    : SafariMetrics.Suggestions.rowHeightDouble
            }
        }
        return total
    }

    private func suggestionCardContent(
        sections: [AddressBarSuggestionSection],
        flatItems: [AddressBarSuggestion]
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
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
                    .padding(.bottom, 5)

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
            HStack(spacing: 10) {
                // 28×28pt icon slot (`6.0pt` from selected blue bar left = `16.5pt` from popover left).
                // Matches native macOS 26 Safari (`media_1798472340084_10870c2a.jpg`): unselected rows show
                // a soft rounded-square badge (`r=6.5pt`); selected blue row renders a bare crisp white glyph
                // with ZERO translucent square box behind it!
                ZStack {
                    if !isSelected {
                        RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.badgeCornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    }
                    if (item.kind == .bookmark || item.kind == .history || item.kind == .topHit),
                       let fav = appState.favicon(for: item.urlString)
                    {
                        Image(nsImage: fav)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 17, height: 17)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    } else {
                        Image(systemName: item.systemImage)
                            .font(.system(size: isSelected ? 14.5 : 13.5, weight: .regular))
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
                            .foregroundStyle(isSelected ? Color.white.opacity(0.86) : Color.primary.opacity(0.52))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 8)
            }
            .padding(.leading, SafariMetrics.Suggestions.iconFromSelectedLeft)
            .padding(.trailing, 10)
            .frame(height: item.subtitle.isEmpty ? SafariMetrics.Suggestions.rowHeightSingle : SafariMetrics.Suggestions.rowHeightDouble)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.rowCornerRadius, style: .continuous)
                        .fill(SafariColors.suggestionSelectionFill(colorScheme: colorScheme))
                }
            }
            .padding(.horizontal, SafariMetrics.Suggestions.rowHorizontalInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering, flatIndex >= 0, windowState.selectedSuggestionIndex != flatIndex {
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

/// Pure native macOS 26 Tahoe Liquid Glass surface for Address Pill.
/// Uses ONE unconditional modifier call (never `_ConditionalContent` if/else) so toggling
/// `isFocused` NEVER tears down or recreates `capsuleBar` / `FocusAwareURLTextField`!
private struct AddressPillGlassModifier: ViewModifier {
    let isCompactMode: Bool
    let isStartPage: Bool
    let hasStartPageWallpaper: Bool
    let isFocused: Bool
    let isPrivate: Bool
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        let style: SafariGlassSurfaceStyle = (isFocused || isCompactMode || isStartPage)
            ? .activeCapsule
            : .regular
        let resolvedTint: Color? = if isPrivate {
            SafariColors.privateModeChromeTint
        } else if hasStartPageWallpaper {
            // Pure transparent native macOS 26 `.glassEffect()` over Start Page wallpaper (zero opaque white/gray fill)
            nil
        } else if isFocused {
            colorScheme == .dark
                ? Color(nsColor: NSColor(srgbRed: 0.20, green: 0.21, blue: 0.23, alpha: 0.88))
                : Color.white.opacity(0.95)
        } else {
            nil
        }
        content
            .safariGlass(
                style,
                in: Capsule(),
                tint: resolvedTint,
                interactive: false
            )
    }
}
