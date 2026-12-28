import AppKit
import SwiftUI

/// Native NSTextField wrapper for Safari's Smart Search / URL Field:
/// automatically selects all text when focused via Cmd+L or click, and handles
/// Return, Escape, Up/Down suggestion navigation cleanly.
struct SafariURLTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var placeholder: String
    var onCommit: (String) -> Void
    var onCancel: () -> Void
    var onMoveSelection: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        field.textColor = .labelColor
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.stringValue = text
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        nsView.placeholderString = placeholder

        if isFocused {
            let isAlreadyFirstResponder = nsView.window?.firstResponder == nsView.currentEditor()
            if !isAlreadyFirstResponder, let window = nsView.window {
                DispatchQueue.main.async {
                    guard self.isFocused, window.firstResponder != nsView.currentEditor() else { return }
                    window.makeFirstResponder(nsView)
                    nsView.currentEditor()?.selectAll(nil)
                }
            }
        } else if nsView.window?.firstResponder == nsView.currentEditor() {
            DispatchQueue.main.async {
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
            if parent.isFocused {
                parent.isFocused = false
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onCommit(parent.text)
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

/// Pixel-accurate macOS 26 Tahoe Unified Liquid Glass Address & Smart Search Pill.
/// Matches native Safari 26 in Start Page (309pt centered pill with left-aligned search prompt),
/// Separate Tab Bar (512pt pill with Page Menu left, centered domain, Reload right),
/// and Compact Tab Bar (elevated active tab pill inside 36pt shared track).
public struct SafariAddressBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var isCompactMode: Bool
    public var onCloseTab: (() -> Void)?

    @State private var isHovering: Bool = false
    @State private var selectedSuggestionIndex: Int = -1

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

    private var intensity: Double {
        appState.settingsStore.settings.glassTranslucencyIntensity
    }

    private var pillHeight: CGFloat {
        isCompactMode ? 32 : SafariMetrics.Toolbar.addressBarHeight
    }

    private var suggestions: [AddressBarSuggestion] {
        guard windowState.isAddressBarFocused,
              appState.settingsStore.settings.includeSearchEngineSuggestions
        else { return [] }
        return appState.suggestions(for: windowState.addressBarDraftText)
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

    public var body: some View {
        ZStack(alignment: .top) {
            capsuleBar
                .zIndex(2)

            if windowState.isAddressBarFocused && !suggestions.isEmpty {
                suggestionsDropdown
                    .offset(y: pillHeight + 6)
                    .zIndex(10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onChange(of: windowState.isAddressBarFocused) { _, focused in
            if focused {
                if let tab = activeTab, !tab.isStartPage {
                    windowState.addressBarDraftText = tab.urlString
                } else {
                    windowState.addressBarDraftText = ""
                }
                selectedSuggestionIndex = -1
            } else {
                selectedSuggestionIndex = -1
            }
        }
    }

    private var capsuleBar: some View {
        HStack(spacing: 4) {
            leadingControls
            centerField
            trailingControls
        }
        .padding(.horizontal, 10)
        .frame(height: pillHeight)
        .modifier(AddressPillGlassModifier(
            isCompactMode: isCompactMode,
            isFocused: windowState.isAddressBarFocused,
            isPrivate: windowState.isPrivate,
            intensity: intensity
        ))
        .overlay(alignment: .bottom) {
            loadingProgressBar
        }
        .clipShape(Capsule())
        .overlay {
            if windowState.isAddressBarFocused {
                Capsule()
                    .strokeBorder(SafariColors.focusRing, lineWidth: SafariMetrics.Toolbar.focusRingWidth)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Capsule())
        .onHover { hovering in
            withAnimation(SafariAnimation.hover) {
                isHovering = hovering
            }
        }
        .onTapGesture {
            if !windowState.isAddressBarFocused {
                windowState.isAddressBarFocused = true
            }
        }
    }

    @ViewBuilder
    private var leadingControls: some View {
        if isCompactMode {
            // Compact active tab: hover close button on far left
            if isHovering, !windowState.isAddressBarFocused, let onCloseTab, windowState.visibleTabs.count > 1 {
                Button(action: onCloseTab) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(SafariColors.capsuleHoverBackground))
                }
                .buttonStyle(.plain)
                .help("关闭标签页")
            } else if !windowState.isAddressBarFocused {
                Color.clear.frame(width: 16, height: 1)
            }
        } else if let tab = activeTab, !tab.isStartPage, !windowState.isAddressBarFocused {
            // Separate mode on webpage: Page Menu / Site Info button on left (matching 05-webpage-separate-tabs.png)
            Button {
                windowState.isSiteInfoPopoverPresented.toggle()
            } label: {
                Image(systemName: tab.isHTTPS ? SafariSymbols.pageMenu : SafariSymbols.insecureWarning)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(tab.isHTTPS ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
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
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.secondary)

                SafariURLTextField(
                    text: $windowState.addressBarDraftText,
                    isFocused: $windowState.isAddressBarFocused,
                    placeholder: "搜索或输入网站名称",
                    onCommit: { raw in
                        commitNavigation(rawInput: raw)
                    },
                    onCancel: {
                        windowState.isAddressBarFocused = false
                    },
                    onMoveSelection: { delta in
                        guard !suggestions.isEmpty else { return }
                        let count = suggestions.count
                        if selectedSuggestionIndex < 0 {
                            selectedSuggestionIndex = delta > 0 ? 0 : count - 1
                        } else {
                            selectedSuggestionIndex = (selectedSuggestionIndex + delta + count) % count
                        }
                    }
                )
                .frame(maxWidth: .infinity)

                if !windowState.addressBarDraftText.isEmpty {
                    Button {
                        windowState.addressBarDraftText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
        } else if isStartPage && !isCompactMode {
            // Native Safari 26 Start Page pill: left-aligned magnifyingglass + placeholder (01-startpage-light.png)
            HStack(spacing: 6) {
                Image(systemName: SafariSymbols.search)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.secondary)
                Text("搜索或输入网站名称")
                    .font(SafariTypography.urlBar)
                    .foregroundStyle(SafariColors.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 2)
            .frame(maxWidth: .infinity)
        } else {
            // Centered domain display (Separate & Compact modes)
            HStack(spacing: 6) {
                Spacer(minLength: 0)

                if let tab = activeTab {
                    if tab.isStartPage {
                        Image(systemName: SafariSymbols.search)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.secondary)
                    } else if isCompactMode {
                        if let favicon = appState.favicon(for: tab.urlString) {
                            Image(nsImage: favicon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 14, height: 14)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        } else {
                            Image(systemName: SafariSymbols.globe)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(unfocusedDisplayText)
                        .font(SafariTypography.urlBar)
                        .foregroundStyle(tab.isStartPage ? SafariColors.secondaryText : SafariColors.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("搜索或输入网站名称")
                        .font(SafariTypography.urlBar)
                        .foregroundStyle(SafariColors.secondaryText)
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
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
                    // Compact active tab puts Page Menu on right (matching 04-webpage-compact-tabs.png)
                    Button {
                        windowState.isSiteInfoPopoverPresented.toggle()
                    } label: {
                        Image(systemName: tab.isLoading ? SafariSymbols.stop : SafariSymbols.pageMenu)
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("网站设置与安全信息")
                    .popover(isPresented: $windowState.isSiteInfoPopoverPresented, arrowEdge: .bottom) {
                        SiteInfoPopoverView(appState: appState, windowState: windowState)
                    }
                } else {
                    // Separate mode puts Reload / Stop on right (matching 05-webpage-separate-tabs.png)
                    Button {
                        appState.reloadOrStop(in: windowState)
                    } label: {
                        Image(systemName: tab.isLoading ? SafariSymbols.stop : SafariSymbols.reload)
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(.secondary)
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
            .frame(height: SafariMetrics.Toolbar.loadingBarHeight)
            .allowsHitTesting(false)
        }
    }

    private var suggestionsDropdown: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                let isSelected = index == selectedSuggestionIndex
                Button {
                    commitSuggestion(suggestion)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: suggestion.systemImage)
                            .font(.system(size: 12.5))
                            .foregroundStyle(isSelected ? .white : .secondary)
                            .frame(width: 20)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(suggestion.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .lineLimit(1)
                            if !suggestion.subtitle.isEmpty {
                                Text(suggestion.subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : SafariColors.secondaryText)
                                    .lineLimit(1)
                            }
                        }

                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering { selectedSuggestionIndex = index }
                }
            }
        }
        .padding(6)
        .frame(minWidth: 309, maxWidth: 540)
        .safariGlassCard(cornerRadius: 14, style: .popover, intensity: intensity)
        .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 10)
    }

    private func commitNavigation(rawInput: String) {
        if selectedSuggestionIndex >= 0, selectedSuggestionIndex < suggestions.count {
            commitSuggestion(suggestions[selectedSuggestionIndex])
            return
        }
        windowState.isAddressBarFocused = false
        appState.navigateActiveTab(to: rawInput, in: windowState)
    }

    private func commitSuggestion(_ suggestion: AddressBarSuggestion) {
        windowState.isAddressBarFocused = false
        appState.navigateActiveTab(to: suggestion.urlString, in: windowState)
    }
}

/// Clean macOS 26 Tahoe Liquid Glass surface for the Address Pill without muddy double-borders.
private struct AddressPillGlassModifier: ViewModifier {
    let isCompactMode: Bool
    let isFocused: Bool
    let isPrivate: Bool
    let intensity: Double

    @ViewBuilder
    func body(content: Content) -> some View {
        if isCompactMode {
            content
                .safariGlass(
                    .activeCapsule,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: false,
                    intensity: intensity
                )
        } else {
            content
                .safariGlass(
                    .regular,
                    in: Capsule(),
                    tint: isPrivate ? SafariColors.privateModeChromeTint : nil,
                    interactive: !isFocused,
                    intensity: intensity
                )
        }
    }
}
