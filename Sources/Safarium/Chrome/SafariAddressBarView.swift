import AppKit
import SwiftUI

extension Notification.Name { static let safariumReclaimAddressBarFocus = Notification.Name("SafariumReclaimAddressBarFocus") }

extension View {
    func trackRootFrame(_ update: @escaping (CGRect) -> Void) -> some View {
        background { GeometryReader { geo in
            let f = geo.frame(in: .named("SafariWindowRoot"))
            Color.clear.onAppear { update(f) }.onChange(of: f) { _, nf in update(nf) }
        }.transaction { $0.animation = nil } }
    }
}

final class FocusAwareURLTextField: NSTextField {
    var shouldFocusOnAttach = false
    let mountedAt = Date()
    private var reclaimObserver: NSObjectProtocol?
    deinit { if let obs = reclaimObserver { NotificationCenter.default.removeObserver(obs) } }

    func claimFirstResponderAndSelectAll() {
        guard let win = window else { shouldFocusOnAttach = true; return }
        shouldFocusOnAttach = false
        if win.firstResponder !== currentEditor() { win.makeFirstResponder(self) }
        if let ed = currentEditor() as? NSTextView {
            ed.insertionPointColor = NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1)
            if !stringValue.isEmpty { ed.selectAll(nil) }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let obs = reclaimObserver { NotificationCenter.default.removeObserver(obs); reclaimObserver = nil }
        guard let win = window else { return }
        reclaimObserver = NotificationCenter.default.addObserver(forName: .safariumReclaimAddressBarFocus, object: win, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in guard let self, self.window === win else { return }; self.claimFirstResponderAndSelectAll() }
        }
        guard shouldFocusOnAttach else { return }
        DispatchQueue.main.async { [weak self] in guard let self, self.window != nil, self.shouldFocusOnAttach else { return }; self.claimFirstResponderAndSelectAll() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, let win = self.window, self.shouldFocusOnAttach || win.firstResponder !== self.currentEditor(),
                  let coord = self.delegate as? SafariURLTextField.Coordinator, coord.parent.isFocused else { return }
            self.claimFirstResponderAndSelectAll()
        }
    }
}

struct SafariURLTextField: NSViewRepresentable {
    @Binding var text: String; @Binding var isFocused: Bool
    var activeTabId: UUID?; var placeholder: String
    var onCommit: (String) -> Void; var onCancel: () -> Void; var onMoveSelection: (Int) -> Void
    static let font = NSFont.systemFont(ofSize: 13.0, weight: .regular)
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusAwareURLTextField {
        let f = FocusAwareURLTextField()
        f.isBordered = false; f.isBezeled = false; f.drawsBackground = false; f.focusRingType = .none; f.font = Self.font
        f.textColor = .labelColor; f.lineBreakMode = .byTruncatingTail; f.usesSingleLineMode = true
        f.cell?.isScrollable = true; f.cell?.wraps = false; f.placeholderString = placeholder
        f.delegate = context.coordinator; f.stringValue = text; f.shouldFocusOnAttach = isFocused
        return f
    }

    func updateNSView(_ nsView: FocusAwareURLTextField, context: Context) {
        context.coordinator.parent = self
        let editor = nsView.currentEditor() as? NSTextView
        if !(editor?.hasMarkedText() ?? false) && (editor?.string ?? nsView.stringValue) != text { nsView.stringValue = text }
        if nsView.placeholderString != placeholder { nsView.placeholderString = placeholder }
        if isFocused {
            if let win = nsView.window {
                if win.firstResponder !== nsView.currentEditor() {
                    nsView.shouldFocusOnAttach = true
                    DispatchQueue.main.async { guard self.isFocused, nsView.window === win else { return }; nsView.claimFirstResponderAndSelectAll() }
                } else { nsView.shouldFocusOnAttach = false }
            } else { nsView.shouldFocusOnAttach = true }
        } else {
            nsView.shouldFocusOnAttach = false
            if nsView.window?.firstResponder === nsView.currentEditor() { nsView.abortEditing(); nsView.window?.makeFirstResponder(nil) }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SafariURLTextField
        init(_ parent: SafariURLTextField) { self.parent = parent }
        func controlTextDidChange(_ obj: Notification) { if let f = obj.object as? NSTextField { parent.text = f.stringValue } }
        func controlTextDidBeginEditing(_ obj: Notification) {
            if let ed = (obj.object as? NSTextField)?.currentEditor() as? NSTextView { ed.insertionPointColor = NSColor(srgbRed: 0, green: 0.478, blue: 1, alpha: 1) }
            if !parent.isFocused { parent.isFocused = true }
        }
        func controlTextDidEndEditing(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue { parent.text = field.stringValue }
            if let ff = field as? FocusAwareURLTextField, Date().timeIntervalSince(ff.mountedAt) < 0.18 { return }
            let tabId = parent.activeTabId
            DispatchQueue.main.async { [weak self, weak field] in
                guard let self, let field, field.window != nil, field.superview != nil, self.parent.activeTabId == tabId else { return }
                if let resp = field.window?.firstResponder, resp is FocusAwareURLTextField || (resp as? NSTextView)?.delegate is FocusAwareURLTextField { return }
                if self.parent.isFocused { self.parent.isFocused = false }
            }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                let fv = (control as? NSTextField)?.stringValue ?? "", ev = textView.string
                let committed = (fv != parent.text && !fv.isEmpty) ? fv : (ev != parent.text ? ev : (fv.isEmpty ? parent.text : fv))
                if parent.text != committed { parent.text = committed }
                parent.onCommit(committed); return true
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel(); return true
            case #selector(NSResponder.moveDown(_:)): parent.onMoveSelection(1); return true
            case #selector(NSResponder.moveUp(_:)): parent.onMoveSelection(-1); return true
            default: return false
            }
        }
    }
}

public struct SafariAddressBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var isCompactMode: Bool
    public var onCloseTab: (() -> Void)?
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var userNavigatedSuggestions = false

    public init(appState: AppState, windowState: BrowserWindowState, isCompactMode: Bool = false, onCloseTab: (() -> Void)? = nil) {
        self.appState = appState; self.windowState = windowState; self.isCompactMode = isCompactMode; self.onCloseTab = onCloseTab
    }

    private var activeTab: TabItem? { windowState.activeTab }
    private var isStartPage: Bool { activeTab?.isStartPage ?? true }
    private var pillHeight: CGFloat { isCompactMode ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight }
    private var isActiveWindow: Bool { controlActiveState != .inactive }
    private var inlineInk: Color { SafariColors.toolbarInlineIcon(isActiveWindow: isActiveWindow) }
    private var showActiveFocusRing: Bool { windowState.isAddressBarFocused && isActiveWindow }
    private var hasStartPageWallpaper: Bool { isStartPage && appState.settingsStore.hasActiveStartPageWallpaper }
    private var unfocusedDisplayText: String {
        guard let tab = activeTab, !tab.isStartPage else { return "搜索或输入网站名称" }
        return appState.settingsStore.settings.showFullWebsiteAddress ? tab.urlString : tab.displayDomain
    }
    private var inlineSearchHintSuffix: String? {
        guard windowState.isAddressBarFocused else { return nil }
        let trimmed = windowState.addressBarDraftText.trimmingCharacters(in: .whitespacesAndNewlines)
        return (!trimmed.isEmpty && SafariumURL.isSearchQuery(trimmed)) ? appState.settingsStore.settings.searchEngine.inlineSearchHint : nil
    }
    private var flattenedSuggestions: [AddressBarSuggestion] {
        appState.groupedSuggestions(for: windowState.addressBarDraftText, in: windowState).flatMap(\.items)
    }

    public var body: some View {
        capsuleBar.frame(height: pillHeight)
            .trackRootFrame { if $0.width > 10 && $0.height > 10 { windowState.addressBarAnchorRect = $0 } }
            .onChange(of: windowState.activeTabId) { _, _ in isHovering = false }
            .onChange(of: windowState.isAddressBarFocused) { _, focused in
                userNavigatedSuggestions = false; windowState.selectedSuggestionIndex = 0
                if focused { windowState.addressBarDraftText = (activeTab.map { $0.isStartPage ? "" : $0.urlString }) ?? ""; appState.fetchLiveSearchSuggestions(for: windowState.addressBarDraftText, in: windowState) }
                else { appState.cancelLiveSearchSuggestions(in: windowState) }
            }
            .onChange(of: windowState.addressBarDraftText) { _, newText in
                guard windowState.isAddressBarFocused else { return }
                userNavigatedSuggestions = false; windowState.selectedSuggestionIndex = 0; appState.fetchLiveSearchSuggestions(for: newText, in: windowState)
            }
            .onChange(of: appState.settingsStore.settings.searchEngine) { _, _ in
                if windowState.isAddressBarFocused { appState.fetchLiveSearchSuggestions(for: windowState.addressBarDraftText, in: windowState) }
            }
    }

    private var capsuleBar: some View {
        HStack(spacing: 4) { leadingControls; centerField; trailingControls }
            .padding(.leading, windowState.isAddressBarFocused ? 11 : (isCompactMode ? 8 : 6))
            .padding(.trailing, windowState.isAddressBarFocused ? 11 : (isCompactMode ? 8.5 : 6))
            .frame(height: pillHeight).clipShape(Capsule()).overlay { loadingProgressBar }
            .modifier(AddressPillGlassModifier(isCompactMode: isCompactMode, isStartPage: isStartPage, hasStartPageWallpaper: hasStartPageWallpaper, isFocused: windowState.isAddressBarFocused, isPrivate: windowState.isPrivate, colorScheme: colorScheme))
            .overlay { Capsule().stroke(SafariColors.focusRing, lineWidth: SafariMetrics.Toolbar.focusRingWidth).padding(-SafariMetrics.Toolbar.focusRingWidth / 2).opacity(showActiveFocusRing ? 1 : 0).allowsHitTesting(false) }
            .contentShape(Capsule()).onHover { hovering in if isHovering != hovering { withAnimation(SafariAnimation.hover) { isHovering = hovering } } }
    }

    private func isNeutralOrSecureURL(_ urlString: String, isHTTPS: Bool) -> Bool {
        if isHTTPS { return true }
        guard let url = URL(string: urlString) else { return true }
        let scheme = url.scheme?.lowercased() ?? "", host = url.host?.lowercased() ?? ""
        if scheme == "file" || scheme == "about" || scheme == "safarium" { return true }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" || host.hasSuffix(".local")
    }

    private func siteInfoButton(width: CGFloat, height: CGFloat, isNeutral: Bool) -> some View {
        Button { windowState.isSiteInfoPopoverPresented.toggle() } label: {
            Image(systemName: isNeutral ? "list.bullet.below.rectangle" : SafariSymbols.insecureWarning)
                .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize)).foregroundStyle(isNeutral ? AnyShapeStyle(inlineInk) : AnyShapeStyle(.orange))
                .frame(width: width, height: height).contentShape(Rectangle())
        }.buttonStyle(.plain).help("网站设置与安全信息")
        .popover(isPresented: $windowState.isSiteInfoPopoverPresented, arrowEdge: .bottom) { SiteInfoPopoverView(appState: appState, windowState: windowState) }
    }
    private var inlineSearchGlyph: some View { Image(systemName: SafariSymbols.search).font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize)).foregroundStyle(inlineInk) }

    @ViewBuilder private var leadingControls: some View {
        if windowState.isAddressBarFocused { EmptyView() }
        else if isCompactMode, windowState.visibleTabs.count > 1 {
            if isHovering, let onCloseTab {
                Button(action: onCloseTab) { Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.secondary).frame(width: 16, height: 16).background(Circle().fill(SafariColors.capsuleHoverBackground)) }.buttonStyle(.plain).help("关闭标签页")
            } else { Color.clear.frame(width: 16, height: 1) }
        } else if !isCompactMode, let tab = activeTab, !tab.isStartPage {
            siteInfoButton(width: 24, height: 24, isNeutral: isNeutralOrSecureURL(tab.urlString, isHTTPS: tab.isHTTPS))
        }
    }

    @ViewBuilder private var centerField: some View {
        if windowState.isAddressBarFocused {
            HStack(spacing: 6) {
                inlineSearchGlyph
                SafariURLTextField(text: $windowState.addressBarDraftText, isFocused: $windowState.isAddressBarFocused, activeTabId: windowState.activeTabId, placeholder: "搜索或输入网站名称",
                    onCommit: { commitNavigation(rawInput: $0) }, onCancel: { appState.dismissAddressBarFocus(in: windowState); NSApp.keyWindow?.makeFirstResponder(nil) }, onMoveSelection: { moveSelection(delta: $0) }
                ).frame(maxWidth: .infinity, maxHeight: 20, alignment: .leading).overlay(alignment: .leading) {
                    if let hint = inlineSearchHintSuffix {
                        GeometryReader { geo in
                            let typedW = ceil((windowState.addressBarDraftText as NSString).size(withAttributes: [.font: SafariURLTextField.font]).width)
                            let hintW = ceil((hint as NSString).size(withAttributes: [.font: SafariURLTextField.font]).width)
                            if typedW + 4 + hintW + 12 < geo.size.width {
                                Text(hint).font(.system(size: 13.0)).foregroundStyle(Color.primary.opacity(0.46)).lineLimit(1).padding(.leading, typedW + 4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            }
                        }.allowsHitTesting(false).transaction { $0.animation = nil }
                    }
                }
            }.frame(maxWidth: .infinity).transition(.identity)
        } else {
            Button { if !windowState.isAddressBarFocused { windowState.isAddressBarFocused = true } } label: {
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    if let tab = activeTab, !tab.isStartPage {
                        if isCompactMode {
                            if let fav = appState.favicon(for: tab.urlString) { Image(nsImage: fav).resizable().aspectRatio(contentMode: .fit).frame(width: 15, height: 15).clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous)).opacity(isActiveWindow ? 1 : 0.65) }
                            else { Image(systemName: SafariSymbols.globe).font(.system(size: 12.5)).foregroundStyle(inlineInk) }
                        }
                        Text(unfocusedDisplayText).font(SafariTypography.urlBar).foregroundStyle(SafariColors.tabTitleColor(isActiveWindow: isActiveWindow, isActiveTab: true)).lineLimit(1).truncationMode(.tail)
                    } else { inlineSearchGlyph; Text("搜索或输入网站名称").font(SafariTypography.urlBar).foregroundStyle(inlineInk).lineLimit(1).truncationMode(.tail) }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.primary.opacity(0.0001)).contentShape(Capsule())
            }.buttonStyle(.plain).accessibilityLabel("地址和搜索栏").transition(.identity)
        }
    }

    @ViewBuilder
    private var trailingControls: some View {
        if let tab = activeTab, !tab.isStartPage, !windowState.isAddressBarFocused {
            HStack(spacing: 2) {
                if tab.isAudioPlaying || tab.isMuted {
                    Button { appState.toggleMuteTab(tab.id, in: windowState) } label: {
                        Image(systemName: tab.isMuted ? SafariSymbols.audioMuted : SafariSymbols.audioPlaying).font(.system(size: 11.5))
                            .foregroundStyle(tab.isMuted ? .secondary : SafariColors.controlAccent).frame(width: 20, height: 22)
                    }.buttonStyle(.plain).help(tab.isMuted ? "取消静音" : "将标签页静音")
                }
                if isCompactMode && !tab.isLoading { siteInfoButton(width: 20, height: 22, isNeutral: true) }
                else {
                    Button { appState.reloadOrStop(in: windowState) } label: {
                        Image(systemName: tab.isLoading ? SafariSymbols.stop : SafariSymbols.reload).font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize))
                            .foregroundStyle(inlineInk).frame(width: isCompactMode ? 20 : 24, height: isCompactMode ? 22 : 24).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(tab.isLoading ? "停止加载" : "重新加载此页面")
                }
            }
        }
    }

    @ViewBuilder
    private var loadingProgressBar: some View {
        if let tab = activeTab, tab.isLoading && tab.loadingProgress > 0.01 && tab.loadingProgress < 0.995 {
            GeometryReader { geo in
                Rectangle().fill(SafariColors.loadingBarBlue)
                    .frame(width: max(18, geo.size.width * min(1, max(0.06, tab.loadingProgress))), height: SafariMetrics.Toolbar.loadingBarHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).animation(SafariAnimation.loadingBar, value: tab.loadingProgress)
            }.clipShape(Capsule()).allowsHitTesting(false)
        }
    }

    private func moveSelection(delta: Int) {
        let count = flattenedSuggestions.count
        guard count > 0 else { windowState.selectedSuggestionIndex = -1; return }
        userNavigatedSuggestions = true
        let c = windowState.selectedSuggestionIndex
        windowState.selectedSuggestionIndex = (c < 0 || c >= count) ? (delta > 0 ? 0 : count - 1) : ((c + delta + count) % count)
    }

    private func commitNavigation(rawInput: String) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let isExplicitURL = !trimmed.isEmpty && !SafariumURL.isSearchQuery(trimmed)
        let items = flattenedSuggestions, idx = windowState.selectedSuggestionIndex
        if idx >= 0, idx < items.count {
            let item = items[idx]
            if !(isExplicitURL && !userNavigatedSuggestions && (item.kind == .search || item.kind == .recentSearch)) {
                if item.kind == .search || item.kind == .recentSearch { appState.recordRecentSearch(item.title) }
                appState.dismissAddressBarFocus(in: windowState); appState.navigateActiveTab(to: item.urlString, in: windowState); return
            }
        }
        appState.dismissAddressBarFocus(in: windowState); appState.navigateActiveTab(to: rawInput, in: windowState)
    }
}

public struct SafariSearchSuggestionsOverlay: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    @ObservedObject private var anchor: AddressBarAnchorState
    public var onDropdownFrameChanged: (CGRect) -> Void
    @Environment(\.colorScheme) private var colorScheme

    public init(appState: AppState, windowState: BrowserWindowState, onDropdownFrameChanged: @escaping (CGRect) -> Void = { _ in }) {
        self.appState = appState; self.windowState = windowState
        self._anchor = ObservedObject(wrappedValue: windowState.addressBarAnchor); self.onDropdownFrameChanged = onDropdownFrameChanged
    }

    private var sections: [AddressBarSuggestionSection] {
        windowState.isAddressBarFocused ? appState.groupedSuggestions(for: windowState.addressBarDraftText, in: windowState) : []
    }

    public var body: some View {
        let currentSections = sections, flatItems = currentSections.flatMap(\.items)
        GeometryReader { winGeo in
            let pill = anchor.rect
            if windowState.isAddressBarFocused, !flatItems.isEmpty, pill.width > 40, winGeo.size.width > 120 {
                let cardW = min(max(pill.width + SafariMetrics.Suggestions.extraHorizontalWidth, SafariMetrics.Suggestions.minWidth), winGeo.size.width - 24)
                let left = min(max(12, pill.midX - cardW / 2), max(12, winGeo.size.width - cardW - 12))
                let topY = pill.maxY + SafariMetrics.Toolbar.focusRingWidth + SafariMetrics.Suggestions.verticalOffset
                let maxH = min(SafariMetrics.Suggestions.maxHeight, max(180, winGeo.size.height - topY - 16))
                let estH = currentSections.enumerated().reduce(CGFloat(10)) { s, p in
                    s + (p.offset > 0 ? 9 : 0) + (p.offset == 0 ? SafariMetrics.Suggestions.sectionHeaderTopPadding : 4) + 21
                        + p.element.items.reduce(CGFloat(0)) { $0 + ($1.subtitle.isEmpty ? SafariMetrics.Suggestions.rowHeightSingle : SafariMetrics.Suggestions.rowHeightDouble) }
                }
                Group {
                    if estH > maxH { ScrollView(.vertical, showsIndicators: false) { suggestionCardContent(currentSections, flatItems) }.frame(height: maxH) }
                    else { suggestionCardContent(currentSections, flatItems).fixedSize(horizontal: false, vertical: true) }
                }
                .frame(width: cardW).clipShape(RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .continuous))
                .safariGlassCard(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .popover)
                .overlay { RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.cornerRadius, style: .continuous).strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10), lineWidth: 0.5).allowsHitTesting(false) }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16), radius: 22, x: 0, y: 10)
                .trackRootFrame { onDropdownFrameChanged($0) }.onDisappear { onDropdownFrameChanged(.zero) }.offset(x: left, y: topY)
            } else { Color.clear.frame(width: 0, height: 0).onAppear { onDropdownFrameChanged(.zero) } }
        }
    }

    private func suggestionCardContent(_ sections: [AddressBarSuggestionSection], _ flatItems: [AddressBarSuggestion]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { secIdx, section in
                if secIdx > 0 { Divider().opacity(0.35).padding(.horizontal, 16).padding(.vertical, 4) }
                Text(section.title).font(.system(size: 12)).foregroundStyle(Color.primary.opacity(0.45))
                    .padding(.leading, SafariMetrics.Suggestions.sectionHeaderLeading)
                    .padding(.top, secIdx == 0 ? SafariMetrics.Suggestions.sectionHeaderTopPadding : 4).padding(.bottom, 5)
                ForEach(section.items) { item in
                    let idx = flatItems.firstIndex(where: { $0.id == item.id }) ?? -1
                    suggestionRow(item, flatIndex: idx, isSelected: idx == windowState.selectedSuggestionIndex)
                }
            }
        }.padding(.bottom, 10)
    }

    private func suggestionRow(_ item: AddressBarSuggestion, flatIndex: Int, isSelected: Bool) -> some View {
        Button {
            if item.kind == .search || item.kind == .recentSearch { appState.recordRecentSearch(item.title) }
            appState.dismissAddressBarFocus(in: windowState); appState.navigateActiveTab(to: item.urlString, in: windowState)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if !isSelected { RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.badgeCornerRadius, style: .continuous).fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)) }
                    if (item.kind == .bookmark || item.kind == .history || item.kind == .topHit), let fav = appState.favicon(for: item.urlString) {
                        Image(nsImage: fav).resizable().aspectRatio(contentMode: .fit).frame(width: 17, height: 17).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    } else {
                        Image(systemName: item.systemImage).font(.system(size: isSelected ? 14.5 : 13.5)).foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.75))
                    }
                }.frame(width: SafariMetrics.Suggestions.badgeSize, height: SafariMetrics.Suggestions.badgeSize)

                VStack(alignment: .leading, spacing: 1.5) {
                    formattedTitleText(item.title, query: windowState.addressBarDraftText, isSelected: isSelected).lineLimit(1).truncationMode(.tail)
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle).font(.system(size: 11.5)).foregroundStyle(isSelected ? Color.white.opacity(0.86) : Color.primary.opacity(0.52)).lineLimit(1).truncationMode(.tail)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(.leading, SafariMetrics.Suggestions.iconFromSelectedLeft).padding(.trailing, 10)
            .frame(height: item.subtitle.isEmpty ? SafariMetrics.Suggestions.rowHeightSingle : SafariMetrics.Suggestions.rowHeightDouble)
            .background { if isSelected { RoundedRectangle(cornerRadius: SafariMetrics.Suggestions.rowCornerRadius, style: .continuous).fill(SafariColors.suggestionSelectionFill(colorScheme: colorScheme)) } }
            .padding(.horizontal, SafariMetrics.Suggestions.rowHorizontalInset).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .onHover { if $0, flatIndex >= 0, windowState.selectedSuggestionIndex != flatIndex { windowState.selectedSuggestionIndex = flatIndex } }
    }

    private func formattedTitleText(_ title: String, query: String, isSelected: Bool) -> Text {
        if isSelected { return Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Color.white) }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, title.lowercased().hasPrefix(trimmed.lowercased()), trimmed.count < title.count {
            let split = title.index(title.startIndex, offsetBy: trimmed.count)
            let p1 = Text(String(title[..<split])).font(.system(size: 13.5)).foregroundStyle(Color.primary.opacity(0.92))
            let p2 = Text(String(title[split...])).font(.system(size: 13.5)).foregroundStyle(Color.primary.opacity(0.48))
            return Text("\(p1)\(p2)")
        }
        return Text(title).font(.system(size: 13.5)).foregroundStyle(Color.primary.opacity(0.90))
    }
}

private struct AddressPillGlassModifier: ViewModifier {
    let isCompactMode, isStartPage, hasStartPageWallpaper, isFocused, isPrivate: Bool; let colorScheme: ColorScheme
    func body(content: Content) -> some View {
        let style: SafariGlassSurfaceStyle = (isFocused || isCompactMode || isStartPage) ? .activeCapsule : .regular
        let tint: Color? = isPrivate ? SafariColors.privateModeChromeTint : (hasStartPageWallpaper ? nil
            : (isFocused ? (colorScheme == .dark ? Color(nsColor: NSColor(srgbRed: 0.20, green: 0.21, blue: 0.23, alpha: 0.88)) : Color.white.opacity(0.95)) : nil))
        content.safariGlass(style, in: Capsule(), tint: tint, interactive: false)
    }
}
