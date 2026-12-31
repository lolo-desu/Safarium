import AppKit
import SwiftUI

// MARK: - Native AppKit NSTextField for Find-in-Page (reliably steals first responder from CEF on Cmd+F)

private final class FocusAwareFindTextField: NSTextField {
    var shouldFocusOnAttach: Bool = false
    var lastHandledFocusRequestID: UUID?
    let mountedAt: Date = Date()

    override var intrinsicContentSize: NSSize {
        let base = super.intrinsicContentSize
        return NSSize(width: NSView.noIntrinsicMetric, height: max(16, base.height))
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
            editor.insertionPointColor = NSColor.controlAccentColor
            if !stringValue.isEmpty {
                editor.selectAll(nil)
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, shouldFocusOnAttach else { return }
        claimFirstResponderAndSelectAll()
        DispatchQueue.main.async { [weak self] in
            guard let self, let win = self.window, win.firstResponder !== self.currentEditor() else { return }
            self.claimFirstResponderAndSelectAll()
        }
    }
}

private struct SafariFindTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var focusRequestID: UUID
    var placeholder: String
    var onSubmit: (_ forward: Bool) -> Void
    var onCancel: () -> Void

    static let font = NSFont.systemFont(ofSize: 12, weight: .regular)

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> FocusAwareFindTextField {
        let field = FocusAwareFindTextField()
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
        field.shouldFocusOnAttach = true
        field.lastHandledFocusRequestID = focusRequestID
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ nsView: FocusAwareFindTextField, context: Context) {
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

        if nsView.lastHandledFocusRequestID != focusRequestID {
            nsView.lastHandledFocusRequestID = focusRequestID
            nsView.shouldFocusOnAttach = true
            DispatchQueue.main.async {
                nsView.claimFirstResponderAndSelectAll()
                if !self.isFocused {
                    self.isFocused = true
                }
            }
        } else if isFocused, nsView.shouldFocusOnAttach, let window = nsView.window {
            if window.firstResponder !== nsView.currentEditor() {
                DispatchQueue.main.async {
                    guard self.isFocused, nsView.window === window else { return }
                    nsView.claimFirstResponderAndSelectAll()
                }
            } else {
                nsView.shouldFocusOnAttach = false
            }
        } else if !isFocused {
            nsView.shouldFocusOnAttach = false
            if nsView.window?.firstResponder === nsView.currentEditor() {
                nsView.abortEditing()
                nsView.window?.makeFirstResponder(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SafariFindTextField

        init(_ parent: SafariFindTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            let value = field.stringValue
            if parent.text != value {
                parent.text = value
            }
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            if let field = obj.object as? NSTextField,
               let editor = field.currentEditor() as? NSTextView
            {
                editor.insertionPointColor = NSColor.controlAccentColor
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
            if let focusField = field as? FocusAwareFindTextField,
               Date().timeIntervalSince(focusField.mountedAt) < 0.15
            {
                return
            }
            guard field.window != nil else { return }
            if parent.isFocused {
                parent.isFocused = false
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let fieldValue = (control as? NSTextField)?.stringValue ?? ""
                let editorValue = textView.string
                let committed = !editorValue.isEmpty ? editorValue : fieldValue
                if parent.text != committed {
                    parent.text = committed
                }
                let isShift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                parent.onSubmit(!isShift)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            return false
        }
    }
}

// MARK: - Safari Find-in-Page Bar (36 pt strip below toolbar/tabs, matching 08-find-in-page.png)

public struct SafariFindBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var isFieldFocused: Bool = true
    @Environment(\.controlActiveState) private var controlActiveState

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var matchCounterText: String {
        guard !windowState.findQuery.isEmpty else { return "" }
        guard let result = windowState.findResult else { return "" }
        if result.matchCount == 0 {
            return "未找到"
        }
        let activeOrdinal = min(result.matchCount, max(1, result.activeMatchOrdinal))
        return "\(activeOrdinal) / \(result.matchCount)"
    }

    private var pillFill: Color {
        SafariColors.capsuleTrackBackground
    }

    public var body: some View {
        let buttonShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let isActiveWindow = controlActiveState != .inactive
        let controlInk: Color = .primary.opacity(isActiveWindow ? 0.90 : 0.55)
        let navEnabledInk: Color = .primary.opacity(isActiveWindow ? 0.85 : 0.50)

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer(minLength: 8)

                // Match mode dropdown (exact 74x22pt r=6pt #E8E8EA button matching active/08-find-in-page.png)
                Menu {
                    Toggle("区分大小写", isOn: $windowState.findMatchCase)
                        .onChange(of: windowState.findMatchCase) { _, _ in
                            appState.performFind(query: windowState.findQuery, forward: true, findNext: false, in: windowState)
                        }
                } label: {
                    Text(windowState.findMatchCase ? "区分大小写" : "包含")
                        .font(.system(size: 12))
                        .foregroundStyle(controlInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.leading, 10)
                        .padding(.trailing, 24)
                        .frame(minWidth: 74, alignment: .leading)
                        .frame(height: 22)
                        .contentShape(buttonShape)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .frame(minWidth: 74)
                .frame(height: 22)
                .overlay(alignment: .trailing) {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(controlInk)
                        .padding(.trailing, 9)
                        .allowsHitTesting(false)
                }
                .background(buttonShape.fill(pillFill))
                .clipShape(buttonShape)

                Spacer().frame(width: 26.5)

                // Search pill field (exact 502x22pt Capsule matching active/08-find-in-page.png)
                HStack(spacing: 6) {
                    Image(systemName: SafariSymbols.search)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)

                    SafariFindTextField(
                        text: $windowState.findQuery,
                        isFocused: $isFieldFocused,
                        focusRequestID: windowState.findBarFocusRequestID,
                        placeholder: "搜索",
                        onSubmit: { forward in
                            appState.performFind(query: windowState.findQuery, forward: forward, findNext: true, in: windowState)
                        },
                        onCancel: {
                            appState.closeFindBar(in: windowState)
                        }
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 17)
                    .onChange(of: windowState.findQuery) { _, newValue in
                        appState.performFind(query: newValue, forward: true, findNext: false, in: windowState)
                    }

                    if !matchCounterText.isEmpty {
                        Text(matchCounterText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    if !windowState.findQuery.isEmpty {
                        Button {
                            windowState.findQuery = ""
                            appState.performFind(query: "", in: windowState)
                            windowState.findBarFocusRequestID = UUID()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary.opacity(0.75))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .frame(
                    minWidth: 240,
                    idealWidth: 502,
                    maxWidth: 502
                )
                .frame(height: 22)
                .background {
                    let showFocusRing = isFieldFocused && !windowState.isAddressBarFocused && isActiveWindow
                    Capsule()
                        .fill(Color(nsColor: .textBackgroundColor))
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    showFocusRing ? SafariColors.focusRing : SafariColors.divider.opacity(0.55),
                                    lineWidth: showFocusRing ? 2.25 : 0.5
                                )
                        }
                }

                Spacer().frame(width: 7)

                // Segmented Prev / Next (exact 39x24pt r=6pt matching active/08-find-in-page.png)
                HStack(spacing: 0) {
                    Button {
                        appState.performFind(query: windowState.findQuery, forward: false, findNext: true, in: windowState)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(windowState.findQuery.isEmpty ? Color.primary.opacity(0.28) : navEnabledInk)
                            .frame(width: 19, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(windowState.findQuery.isEmpty)

                    Divider()
                        .frame(height: 12)
                        .opacity(0.55)

                    Button {
                        appState.performFind(query: windowState.findQuery, forward: true, findNext: true, in: windowState)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(windowState.findQuery.isEmpty ? Color.primary.opacity(0.28) : navEnabledInk)
                            .frame(width: 19, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(windowState.findQuery.isEmpty)
                }
                .frame(width: 39, height: 24)
                .background(buttonShape.fill(pillFill))
                .clipShape(buttonShape)

                Spacer().frame(width: 8)

                // Done button (exact 46x24pt r=6pt matching active/08-find-in-page.png)
                Button {
                    appState.closeFindBar(in: windowState)
                } label: {
                    Text("完成")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(controlInk)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 46)
                        .frame(height: 24)
                        .contentShape(buttonShape)
                }
                .buttonStyle(.plain)
                .background(buttonShape.fill(pillFill))
                .clipShape(buttonShape)

                Spacer(minLength: 8)
            }
            .padding(.top, 7)
            .frame(height: SafariMetrics.Overlays.findBarHeight - 0.5)

            Rectangle()
                .fill(SafariColors.divider.opacity(0.18))
                .frame(height: 0.5)
        }
        .frame(height: SafariMetrics.Overlays.findBarHeight)
        .background {
            if windowState.activeTab?.isStartPage == true {
                SafariColors.toolbarTint
            }
        }
        .onAppear {
            if windowState.isAddressBarFocused {
                appState.dismissAddressBarFocus(in: windowState)
            }
            isFieldFocused = true
        }
        .onChange(of: windowState.findBarFocusRequestID) { _, _ in
            if windowState.isAddressBarFocused {
                appState.dismissAddressBarFocus(in: windowState)
            }
            isFieldFocused = true
        }
        .onChange(of: windowState.isAddressBarFocused) { _, addressFocused in
            if addressFocused {
                isFieldFocused = false
            }
        }
        .onChange(of: isFieldFocused) { _, findFocused in
            if findFocused && windowState.isAddressBarFocused {
                appState.dismissAddressBarFocus(in: windowState)
            }
        }
        .onExitCommand {
            appState.closeFindBar(in: windowState)
        }
    }
}

// MARK: - Downloads Popover (454 pt wide native popover, matching 09-downloads-popover.png)

public struct DownloadsPopoverView: View {
    @ObservedObject public var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header (09-downloads-popover.png: centered "下载", trailing capsule "清除", no header bottom divider)
            ZStack {
                Text("下载")
                    .font(SafariTypography.popoverTitle)

                HStack {
                    Spacer()
                    Button("清除") {
                        appState.clearCompletedDownloads()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .regular))
                    .padding(.horizontal, 11)
                    .frame(minWidth: 46)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                    .disabled(appState.downloads.filter { $0.state != .inProgress }.isEmpty)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if appState.downloads.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: SafariSymbols.downloads)
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("没有下载项目")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 140)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let items = appState.downloads
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            downloadRow(item)
                            if index < items.count - 1 {
                                Divider()
                                    .padding(.leading, 62)
                                    .padding(.trailing, 16)
                                    .opacity(0.45)
                            }
                        }
                    }
                }
                .frame(maxHeight: 340)
                .clipped()
            }
        }
        .frame(width: SafariMetrics.Overlays.downloadsPopoverWidth)
    }

    private func downloadRow(_ item: DownloadItem) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.fullPath))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.filename)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if item.state == .inProgress {
                    ProgressView(value: item.progress)
                        .progressViewStyle(.linear)
                        .tint(SafariColors.controlAccent)
                }

                Text(item.formattedStatus)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if item.state == .inProgress {
                    Button {
                        appState.cancelDownload(id: item.id)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("取消下载")
                } else if item.state == .completed {
                    Button {
                        appState.openDownload(item)
                    } label: {
                        Image(systemName: "arrow.up.forward.circle")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("打开文件")

                    Button {
                        appState.revealDownloadInFinder(item)
                    } label: {
                        Image(systemName: "magnifyingglass.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("在访达中显示")
                } else {
                    Button {
                        appState.revealDownloadInFinder(item)
                    } label: {
                        Image(systemName: "magnifyingglass.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("在访达中显示")
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: SafariMetrics.Overlays.downloadsRowHeight)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if item.state == .completed {
                appState.openDownload(item)
            }
        }
        .contextMenu {
            if item.state == .completed {
                Button("打开") {
                    appState.openDownload(item)
                }
            }
            Button("在访达中显示") {
                appState.revealDownloadInFinder(item)
            }
            if !item.urlString.isEmpty {
                Divider()
                Button("拷贝下载地址") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.urlString, forType: .string)
                }
            }
        }
    }
}

// MARK: - Site Security / Privacy & Page Settings Popover

public struct SiteInfoPopoverView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    private var activeTab: TabItem? {
        windowState.activeTab
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Security header
            HStack(spacing: 10) {
                let isSecure = activeTab?.isHTTPS ?? false
                Image(systemName: isSecure ? "lock.shield.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(isSecure ? SafariColors.privacyShieldGreen : .orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text(activeTab?.displayDomain ?? "当前网页")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)

                    if let cert = activeTab?.certificate, cert.isSecure {
                        Text("连接已加密 · \(cert.issuerName.isEmpty ? "有效 HTTPS 证书" : cert.issuerName)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    } else if activeTab?.isHTTPS == true {
                        Text("HTTPS 安全连接")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("不安全的 HTTP 连接")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                }
            }

            Divider().opacity(0.5)

            // Privacy & Content Blocking
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(
                    get: { appState.settingsStore.settings.blockTrackersAndAds },
                    set: { appState.settingsStore.settings.blockTrackersAndAds = $0 }
                )) {
                    Label("阻止跨站追踪器与广告", systemImage: SafariSymbols.privacyShield)
                        .font(.system(size: 12.5))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(SafariColors.controlAccent)

                Toggle(isOn: Binding(
                    get: { appState.settingsStore.settings.httpsOnlyMode },
                    set: { appState.settingsStore.settings.httpsOnlyMode = $0 }
                )) {
                    Label("仅 HTTPS 安全升级", systemImage: SafariSymbols.secureLock)
                        .font(.system(size: 12.5))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(SafariColors.controlAccent)
            }

            Divider().opacity(0.5)

            // Page Zoom Controls (unified capsule control matching native Safari 26)
            HStack {
                Text("页面缩放")
                    .font(.system(size: 12.5))
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        appState.zoomOut(in: windowState)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 28, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("缩小")

                    Divider()
                        .frame(height: 12)
                        .opacity(0.5)

                    Button {
                        appState.resetZoom(in: windowState)
                    } label: {
                        let pct = Int(((activeTab?.zoomFactor ?? 1.0) * 100).rounded())
                        Text("\(pct)%")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .frame(minWidth: 46)
                            .frame(height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("实际大小")

                    Divider()
                        .frame(height: 12)
                        .opacity(0.5)

                    Button {
                        appState.zoomIn(in: windowState)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 28, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("放大")
                }
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            }

            Divider().opacity(0.5)

            // Quick Actions
            HStack(spacing: 8) {
                Button {
                    windowState.isSiteInfoPopoverPresented = false
                    appState.openDevTools(in: windowState)
                } label: {
                    Label("检查元素", systemImage: SafariSymbols.devTools)
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    windowState.isSiteInfoPopoverPresented = false
                    appState.printActivePage(in: windowState)
                } label: {
                    Label("打印", systemImage: SafariSymbols.print)
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button {
                    windowState.isSiteInfoPopoverPresented = false
                    appState.viewSource(in: windowState)
                } label: {
                    Text("源码")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: SafariMetrics.Overlays.siteInfoPopoverWidth)
    }
}

// MARK: - Extensions Popover

public struct ExtensionsPopoverView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var extensionPopupAnchor: CGRect

    @State private var hoveredExtensionId: String?

    public init(
        appState: AppState,
        windowState: BrowserWindowState,
        extensionPopupAnchor: CGRect = .zero
    ) {
        self.appState = appState
        self.windowState = windowState
        self.extensionPopupAnchor = extensionPopupAnchor
    }

    private var hasNativeExtensions: Bool {
        !windowState.nativeExtensions.isEmpty
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("扩展")
                    .font(SafariTypography.popoverTitle)
                Spacer()
                Button("管理扩展…") {
                    windowState.isExtensionsPopoverPresented = false
                    if hasNativeExtensions {
                        appState.openExtensionsPage(in: windowState)
                    } else {
                        appState.openSettings(pane: .extensions)
                    }
                }
                .buttonStyle(.link)
                .foregroundStyle(SafariColors.linkAccent)
                .font(.system(size: 12))
            }

            Divider().opacity(0.5)

            if hasNativeExtensions {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(windowState.nativeExtensions) { ext in
                            nativeExtensionRow(ext)
                        }
                    }
                }
                .frame(maxHeight: 280)
                .clipped()

                Divider().opacity(0.5)

                HStack(spacing: 8) {
                    Button {
                        windowState.isExtensionsPopoverPresented = false
                        appState.openChromeWebStore(in: windowState)
                    } label: {
                        Label("Chrome 应用商店", systemImage: "bag")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        windowState.isExtensionsPopoverPresented = false
                        appState.openExtensionsPage(in: windowState)
                    } label: {
                        Label("全部扩展", systemImage: "slider.horizontal.3")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if !appState.settingsStore.settings.extensions.isEmpty {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(appState.settingsStore.settings.extensions) { ext in
                            HStack(spacing: 10) {
                                Image(systemName: SafariSymbols.extensions)
                                    .font(.system(size: 15))
                                    .foregroundStyle(ext.isEnabled ? SafariColors.controlAccent : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ext.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .lineLimit(1)
                                    Text("v\(ext.version)")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { ext.isEnabled },
                                    set: { _ in appState.settingsStore.toggleExtension(id: ext.id) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)
                                .tint(SafariColors.controlAccent)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .frame(maxHeight: 280)
                .clipped()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: SafariSymbols.extensions)
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("尚未安装 Chrome 扩展")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("Chrome 应用商店") {
                            windowState.isExtensionsPopoverPresented = false
                            appState.openChromeWebStore(in: windowState)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(SafariColors.controlAccent)
                        .controlSize(.small)

                        Button("管理扩展") {
                            windowState.isExtensionsPopoverPresented = false
                            appState.openExtensionsPage(in: windowState)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
        }
        .padding(14)
        .frame(width: 296)
    }

    private func nativeExtensionRow(_ ext: NativeChromeExtensionAction) -> some View {
        let isHovered = hoveredExtensionId == ext.id
        let resolvedAnchor: CGRect = (extensionPopupAnchor.width > 4 && extensionPopupAnchor.height > 4)
            ? extensionPopupAnchor
            : CGRect(x: 1080, y: 8, width: 36, height: 36)

        return HStack(spacing: 10) {
            Button {
                windowState.isExtensionsPopoverPresented = false
                if ext.isEnabled {
                    windowState.triggerNativeExtensionAction(id: ext.id, anchorInWindow: resolvedAnchor)
                }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        if let icon = appState.extensionIcon(for: ext) {
                            Image(nsImage: icon)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 20, height: 20)
                                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                .opacity(ext.isEnabled ? 1.0 : 0.45)
                        } else {
                            Image(systemName: SafariSymbols.extensions)
                                .font(.system(size: 15))
                                .foregroundStyle(ext.isEnabled ? SafariColors.controlAccent : .secondary)
                        }
                    }
                    .frame(width: 22, height: 22)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(ext.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(ext.isEnabled ? .primary : .secondary)
                                .lineLimit(1)

                            if !ext.badgeText.isEmpty {
                                Text(ext.badgeText)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 0.5)
                                    .background(Capsule().fill(SafariColors.controlAccent))
                            }
                        }

                        if !ext.version.isEmpty || !ext.description.isEmpty {
                            Text(ext.version.isEmpty ? ext.description : "v\(ext.version)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(ext.tooltip.isEmpty ? ext.name : ext.tooltip)

            Toggle("", isOn: Binding(
                get: { ext.isEnabled },
                set: { newValue in
                    appState.setNativeExtensionEnabled(newValue, id: ext.id, in: windowState)
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(SafariColors.controlAccent)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? SafariColors.capsuleHoverBackground : Color.clear)
        }
        .onHover { hovering in
            let next = hovering ? ext.id : (hoveredExtensionId == ext.id ? nil : hoveredExtensionId)
            if hoveredExtensionId != next {
                hoveredExtensionId = next
            }
        }
        .contextMenu {
            if ext.isEnabled {
                Button("打开扩展操作") {
                    windowState.isExtensionsPopoverPresented = false
                    windowState.triggerNativeExtensionAction(id: ext.id, anchorInWindow: resolvedAnchor)
                }
            }
            Button("管理扩展…") {
                windowState.isExtensionsPopoverPresented = false
                appState.openExtensionsPage(in: windowState)
            }
            Divider()
            Button("卸载扩展", role: .destructive) {
                appState.uninstallNativeExtension(id: ext.id, in: windowState)
            }
        }
    }
}

// MARK: - Tab Groups Quick Popover

public struct TabGroupsPopoverView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var newGroupName: String = ""
    @State private var isCreatingGroup: Bool = false
    @State private var hoveredRowId: String?
    @FocusState private var isNewGroupFieldFocused: Bool
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("标签页组")
                .font(SafariTypography.popoverTitle)
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.bottom, 2)

            groupRow(title: "默认标签页", icon: "macwindow", groupId: nil)

            if !appState.tabGroups.isEmpty {
                Divider().opacity(0.4).padding(.vertical, 2)
                ForEach(appState.tabGroups) { group in
                    groupRow(title: group.name, icon: group.iconName, groupId: group.id)
                }
            }

            Divider().opacity(0.4).padding(.vertical, 2)

            if isCreatingGroup {
                HStack(spacing: 6) {
                    TextField("标签页组名称", text: $newGroupName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .focused($isNewGroupFieldFocused)
                        .onSubmit {
                            createGroup()
                        }
                    Button("创建") {
                        createGroup()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SafariColors.controlAccent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .onAppear {
                    isNewGroupFieldFocused = true
                }
            } else {
                Button {
                    isCreatingGroup = true
                } label: {
                    Label("新建标签页组…", systemImage: SafariSymbols.newTabGroup)
                        .font(.system(size: 12.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background {
                            if hoveredRowId == "new-group" {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(SafariColors.capsuleHoverBackground)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredRowId = hovering ? "new-group" : nil
                }
            }
        }
        .padding(8)
        .frame(width: 230)
    }

    private func groupRow(title: String, icon: String, groupId: UUID?) -> some View {
        let rowKey = groupId?.uuidString ?? "default"
        let isSelected = windowState.selectedTabGroupId == groupId
        let isActiveSelection = isSelected && controlActiveState != .inactive
        let isHovered = hoveredRowId == rowKey
        let count = appState.tabsCount(inGroup: groupId, window: windowState)
        return Button {
            appState.selectTabGroup(groupId, in: windowState)
            windowState.isTabGroupsPopoverPresented = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(isActiveSelection ? Color.white : (isSelected ? SafariColors.controlAccent : Color.secondary))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isActiveSelection ? Color.white : Color.primary)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11))
                    .foregroundStyle(isActiveSelection ? Color.white.opacity(0.82) : Color.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                if isActiveSelection {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(SafariColors.menuSelectionFill(colorScheme: colorScheme))
                } else if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(SafariColors.capsuleHoverBackground)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredRowId = hovering ? rowKey : nil
        }
    }

    private func createGroup() {
        let trimmed = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let created = appState.createTabGroup(name: trimmed)
        appState.selectTabGroup(created.id, in: windowState)
        newGroupName = ""
        isCreatingGroup = false
        windowState.isTabGroupsPopoverPresented = false
    }
}

// MARK: - Native-Styled JavaScript Dialog Sheet (alert / confirm / prompt / beforeUnload)

public struct JSDialogSheetView: View {
    public let request: BrowserJSDialogRequest
    public let onDismiss: () -> Void

    @State private var promptInput: String
    @State private var hasResponded: Bool = false
    @FocusState private var isPromptFocused: Bool

    public init(request: BrowserJSDialogRequest, onDismiss: @escaping () -> Void) {
        self.request = request
        self.onDismiss = onDismiss
        self._promptInput = State(initialValue: request.defaultPromptText)
    }

    private var headerTitle: String {
        let host = SafariumURL.displayDomain(for: request.originURL)
        let prefix = host.isEmpty ? "网页" : "“\(host)”"
        switch request.kind {
        case .alert: return "\(prefix) 显示"
        case .confirm: return "\(prefix) 确认"
        case .prompt: return "\(prefix) 提示输入"
        case .beforeUnload: return "离开 \(prefix)？"
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "safari.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(SafariColors.controlAccent)

                VStack(alignment: .leading, spacing: 6) {
                    Text(headerTitle)
                        .font(.system(size: 14, weight: .semibold))
                    ScrollView {
                        Text(request.messageText)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxHeight: 200)
                    .clipped()
                }
            }

            if request.kind == .prompt {
                TextField("请输入内容", text: $promptInput)
                    .textFieldStyle(.roundedBorder)
                    .focused($isPromptFocused)
                    .onSubmit {
                        respond(accepted: true)
                    }
            }

            HStack {
                Spacer()
                if request.kind != .alert {
                    Button("取消") {
                        respond(accepted: false)
                    }
                    .keyboardShortcut(.cancelAction)
                }
                Button(request.kind == .beforeUnload ? "离开页面" : "好") {
                    respond(accepted: true)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(SafariColors.controlAccent)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            if request.kind == .prompt {
                isPromptFocused = true
            }
        }
        .onDisappear {
            if !hasResponded {
                hasResponded = true
                request.completion(false, nil)
            }
        }
    }

    private func respond(accepted: Bool) {
        guard !hasResponded else { return }
        hasResponded = true
        request.completion(accepted, request.kind == .prompt ? promptInput : nil)
        onDismiss()
    }
}

// MARK: - Native-Styled HTTP Auth Sheet

public struct HTTPAuthSheetView: View {
    public let request: BrowserHTTPAuthRequest
    public let onDismiss: () -> Void

    @State private var username: String = ""
    @State private var password: String = ""
    @State private var hasResponded: Bool = false
    @FocusState private var isUsernameFocused: Bool

    public init(request: BrowserHTTPAuthRequest, onDismiss: @escaping () -> Void) {
        self.request = request
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "key.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(SafariColors.controlAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.isProxy ? "代理服务器身份验证" : "登录到 \(request.host)")
                        .font(.system(size: 14, weight: .semibold))
                    Text(request.realm.isEmpty ? "需要用户名和密码才能继续访问（端口 \(request.port)）。" : request.realm)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 8) {
                TextField("用户名", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .focused($isUsernameFocused)
                SecureField("密码", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        submit()
                    }
            }

            HStack {
                Spacer()
                Button("取消") {
                    cancel()
                }
                .keyboardShortcut(.cancelAction)

                Button("登录") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(SafariColors.controlAccent)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            isUsernameFocused = true
        }
        .onDisappear {
            if !hasResponded {
                hasResponded = true
                request.completion(nil, nil)
            }
        }
    }

    private func submit() {
        guard !hasResponded else { return }
        hasResponded = true
        request.completion(username, password)
        onDismiss()
    }

    private func cancel() {
        guard !hasResponded else { return }
        hasResponded = true
        request.completion(nil, nil)
        onDismiss()
    }
}

// MARK: - Bottom-Left Hover URL Status Pill & Transient Toast (100% Pure Native macOS 26 Liquid Glass)

public struct HoverURLStatusPill: View {
    public let urlString: String

    public init(urlString: String) {
        self.urlString = urlString
    }

    public var body: some View {
        Text(urlString)
            .font(SafariTypography.statusPill)
            .foregroundStyle(.primary)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 9)
            .frame(height: SafariMetrics.Overlays.statusPillHeight)
            .safariGlassCard(cornerRadius: SafariMetrics.Overlays.statusPillCornerRadius, style: .regular)
            .frame(maxWidth: 460, alignment: .leading)
            .padding(SafariMetrics.Overlays.statusPillInset)
            .allowsHitTesting(false)
    }
}

public struct SafariToastPill: View {
    public let message: String

    public init(message: String) {
        self.message = message
    }

    public var body: some View {
        Text(message)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .safariGlass(.regular, in: Capsule())
            .allowsHitTesting(false)
    }
}
