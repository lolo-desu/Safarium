import AppKit
import SwiftUI

// MARK: - AppKit Find-in-Page Field (BUG-045)

private final class FocusAwareFindTextField: NSTextField {
    var shouldFocusOnAttach = false
    var lastHandledFocusRequestID: UUID?
    let mountedAt = Date()
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: max(16, super.intrinsicContentSize.height)) }
    func claimFirstResponderAndSelectAll() {
        guard let win = window else { shouldFocusOnAttach = true; return }
        shouldFocusOnAttach = false
        if win.firstResponder !== currentEditor() { win.makeFirstResponder(self) }
        if let ed = currentEditor() as? NSTextView { ed.insertionPointColor = .controlAccentColor; if !stringValue.isEmpty { ed.selectAll(nil) } }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); guard window != nil, shouldFocusOnAttach else { return }; claimFirstResponderAndSelectAll()
        DispatchQueue.main.async { [weak self] in guard let self, let win = self.window, win.firstResponder !== self.currentEditor() else { return }; self.claimFirstResponderAndSelectAll() }
    }
}

private struct SafariFindTextField: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var focusRequestID: UUID, placeholder: String, onSubmit: (Bool) -> Void, onCancel: () -> Void
    static let font = NSFont.systemFont(ofSize: 12, weight: .regular)
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> FocusAwareFindTextField {
        let f = FocusAwareFindTextField()
        f.isBordered = false; f.isBezeled = false; f.drawsBackground = false; f.focusRingType = .none; f.font = Self.font; f.textColor = .labelColor
        f.lineBreakMode = .byTruncatingTail; f.usesSingleLineMode = true; f.cell?.isScrollable = true; f.cell?.wraps = false
        f.placeholderString = placeholder; f.delegate = context.coordinator; f.stringValue = text; f.shouldFocusOnAttach = true; f.lastHandledFocusRequestID = focusRequestID
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return f
    }
    func updateNSView(_ v: FocusAwareFindTextField, context: Context) {
        context.coordinator.parent = self
        let ed = v.currentEditor() as? NSTextView
        if !(ed?.hasMarkedText() ?? false), (ed?.string ?? v.stringValue) != text { v.stringValue = text }
        if v.placeholderString != placeholder { v.placeholderString = placeholder }
        if v.lastHandledFocusRequestID != focusRequestID {
            v.lastHandledFocusRequestID = focusRequestID; v.shouldFocusOnAttach = true
            DispatchQueue.main.async { v.claimFirstResponderAndSelectAll(); if !self.isFocused { self.isFocused = true } }
        } else if isFocused, v.shouldFocusOnAttach, let win = v.window {
            if win.firstResponder !== v.currentEditor() { DispatchQueue.main.async { guard self.isFocused, v.window === win else { return }; v.claimFirstResponderAndSelectAll() } }
            else { v.shouldFocusOnAttach = false }
        } else if !isFocused {
            v.shouldFocusOnAttach = false; if v.window?.firstResponder === v.currentEditor() { v.abortEditing(); v.window?.makeFirstResponder(nil) }
        }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SafariFindTextField
        init(_ parent: SafariFindTextField) { self.parent = parent }
        func controlTextDidChange(_ obj: Notification) { if let f = obj.object as? NSTextField, parent.text != f.stringValue { parent.text = f.stringValue } }
        func controlTextDidBeginEditing(_ obj: Notification) {
            if let ed = (obj.object as? NSTextField)?.currentEditor() as? NSTextView { ed.insertionPointColor = .controlAccentColor }
            if !parent.isFocused { parent.isFocused = true }
        }
        func controlTextDidEndEditing(_ obj: Notification) {
            guard let f = obj.object as? NSTextField else { return }
            if parent.text != f.stringValue { parent.text = f.stringValue }
            if let ff = f as? FocusAwareFindTextField, Date().timeIntervalSince(ff.mountedAt) < 0.15 { return }
            if f.window != nil && parent.isFocused { parent.isFocused = false }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            if sel == #selector(NSResponder.insertNewline(_:)) {
                let c = !textView.string.isEmpty ? textView.string : ((control as? NSTextField)?.stringValue ?? "")
                if parent.text != c { parent.text = c }; parent.onSubmit(!(NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false)); return true
            }
            if sel == #selector(NSResponder.cancelOperation(_:)) { parent.onCancel(); return true }; return false
        }
    }
}

// MARK: - Safari Find-in-Page Bar (36pt)

public struct SafariFindBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    @State private var isFieldFocused = true
    @Environment(\.controlActiveState) private var controlActiveState
    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    private var matchCounterText: String {
        guard !windowState.findQuery.isEmpty, let r = windowState.findResult else { return "" }
        return r.matchCount == 0 ? "未找到" : "\(min(r.matchCount, max(1, r.activeMatchOrdinal))) / \(r.matchCount)"
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous), active = controlActiveState != .inactive
        let ink = Color.primary.opacity(active ? 0.90 : 0.55), navInk = Color.primary.opacity(active ? 0.85 : 0.50)
        let fill = SafariColors.capsuleTrackBackground, ring = isFieldFocused && !windowState.isAddressBarFocused && active
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer(minLength: 8)
                Menu {
                    Toggle("区分大小写", isOn: $windowState.findMatchCase).onChange(of: windowState.findMatchCase) { _, _ in appState.performFind(query: windowState.findQuery, forward: true, findNext: false, in: windowState) }
                } label: {
                    Text(windowState.findMatchCase ? "区分大小写" : "包含").font(.system(size: 12)).foregroundStyle(ink).lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false).padding(.leading, 10).padding(.trailing, 24).frame(minWidth: 74, alignment: .leading).frame(height: 22).contentShape(shape)
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().frame(minWidth: 74).frame(height: 22)
                .overlay(alignment: .trailing) { Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(ink).padding(.trailing, 9).allowsHitTesting(false) }
                .background(shape.fill(fill)).clipShape(shape)
                Spacer().frame(width: 26.5)
                HStack(spacing: 6) {
                    Image(systemName: SafariSymbols.search).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    SafariFindTextField(text: $windowState.findQuery, isFocused: $isFieldFocused, focusRequestID: windowState.findBarFocusRequestID, placeholder: "搜索",
                        onSubmit: { appState.performFind(query: windowState.findQuery, forward: $0, findNext: true, in: windowState) }, onCancel: { appState.closeFindBar(in: windowState) }
                    ).frame(maxWidth: .infinity).frame(height: 17).onChange(of: windowState.findQuery) { _, v in appState.performFind(query: v, forward: true, findNext: false, in: windowState) }
                    if !matchCounterText.isEmpty { Text(matchCounterText).font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit().fixedSize(horizontal: true, vertical: false) }
                    if !windowState.findQuery.isEmpty {
                        Button { windowState.findQuery = ""; appState.performFind(query: "", in: windowState); windowState.findBarFocusRequestID = UUID() } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 12.5)).foregroundStyle(.secondary.opacity(0.75))
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 9).frame(minWidth: 240, idealWidth: 502, maxWidth: 502).frame(height: 22)
                .background { Capsule().fill(Color(nsColor: .textBackgroundColor)).overlay { Capsule().strokeBorder(ring ? SafariColors.focusRing : SafariColors.divider.opacity(0.55), lineWidth: ring ? 2.25 : 0.5) } }
                Spacer().frame(width: 7)
                HStack(spacing: 0) {
                    navButton("chevron.left", forward: false, ink: navInk); Divider().frame(height: 12).opacity(0.55); navButton("chevron.right", forward: true, ink: navInk)
                }.frame(width: 39, height: 24).background(shape.fill(fill)).clipShape(shape)
                Spacer().frame(width: 8)
                Button { appState.closeFindBar(in: windowState) } label: {
                    Text("完成").font(.system(size: 12)).foregroundStyle(ink).padding(.horizontal, 10).frame(minWidth: 46).frame(height: 24).contentShape(shape)
                }.buttonStyle(.plain).background(shape.fill(fill)).clipShape(shape)
                Spacer(minLength: 8)
            }.padding(.top, 7).frame(height: SafariMetrics.Overlays.findBarHeight - 0.5)
            Rectangle().fill(SafariColors.divider.opacity(0.18)).frame(height: 0.5)
        }
        .frame(height: SafariMetrics.Overlays.findBarHeight).background { if windowState.activeTab?.isStartPage == true { SafariColors.toolbarTint } }
        .onAppear { if windowState.isAddressBarFocused { appState.dismissAddressBarFocus(in: windowState) }; isFieldFocused = true }
        .onChange(of: windowState.findBarFocusRequestID) { _, _ in if windowState.isAddressBarFocused { appState.dismissAddressBarFocus(in: windowState) }; isFieldFocused = true }
        .onChange(of: windowState.isAddressBarFocused) { _, f in if f { isFieldFocused = false } }
        .onChange(of: isFieldFocused) { _, f in if f && windowState.isAddressBarFocused { appState.dismissAddressBarFocus(in: windowState) } }
        .onExitCommand { appState.closeFindBar(in: windowState) }
    }

    private func navButton(_ icon: String, forward: Bool, ink: Color) -> some View {
        Button { appState.performFind(query: windowState.findQuery, forward: forward, findNext: true, in: windowState) } label: {
            Image(systemName: icon).font(.system(size: 10.5, weight: .medium)).foregroundStyle(windowState.findQuery.isEmpty ? Color.primary.opacity(0.28) : ink).frame(width: 19, height: 24).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(windowState.findQuery.isEmpty)
    }
}

// MARK: - Downloads Popover (454pt, 64pt rows; BUG-009)

public struct DownloadsPopoverView: View {
    @ObservedObject public var appState: AppState
    public init(appState: AppState) { self.appState = appState }
    public var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("下载").font(SafariTypography.popoverTitle)
                HStack {
                    Spacer()
                    Button("清除") { appState.clearCompletedDownloads() }
                        .buttonStyle(.plain).font(.system(size: 12)).padding(.horizontal, 11).frame(minWidth: 46).frame(height: 24)
                        .background(Capsule().fill(Color.primary.opacity(0.08))).disabled(appState.downloads.filter { $0.state != .inProgress }.isEmpty)
                }
            }.padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
            if appState.downloads.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: SafariSymbols.downloads).font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
                    Text("没有下载项目").font(.system(size: 13)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).frame(height: 140)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let items = appState.downloads
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            downloadRow(item)
                            if index < items.count - 1 { Divider().padding(.leading, 62).padding(.trailing, 16).opacity(0.45) }
                        }
                    }
                }.frame(maxHeight: 340).clipped()
            }
        }.frame(width: SafariMetrics.Overlays.downloadsPopoverWidth)
    }
    private func downloadRow(_ item: DownloadItem) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.fullPath)).resizable().aspectRatio(contentMode: .fit).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.filename).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if item.state == .inProgress { ProgressView(value: item.progress).progressViewStyle(.linear).tint(SafariColors.controlAccent) }
                Text(item.formattedStatus).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if item.state == .inProgress { rowIcon("xmark.circle.fill", "取消下载") { appState.cancelDownload(id: item.id) } }
                else {
                    if item.state == .completed { rowIcon("arrow.up.forward.circle", "打开文件") { appState.openDownload(item) } }
                    rowIcon("magnifyingglass.circle.fill", "在访达中显示") { appState.revealDownloadInFinder(item) }
                }
            }
        }.padding(.horizontal, 16).frame(height: SafariMetrics.Overlays.downloadsRowHeight).contentShape(Rectangle())
        .onTapGesture(count: 2) { if item.state == .completed { appState.openDownload(item) } }
        .contextMenu {
            if item.state == .completed { Button("打开") { appState.openDownload(item) } }
            Button("在访达中显示") { appState.revealDownloadInFinder(item) }
            if !item.urlString.isEmpty { Divider(); Button("拷贝下载地址") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.urlString, forType: .string) } }
        }
    }
    private func rowIcon(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(.secondary) }.buttonStyle(.plain).help(help)
    }
}

// MARK: - Site Security / Privacy & Page Settings Popover

public struct SiteInfoPopoverView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }
    private var activeTab: TabItem? { windowState.activeTab }
    public var body: some View {
        let isSecure = activeTab?.isHTTPS ?? false
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: isSecure ? "lock.shield.fill" : "exclamationmark.triangle.fill").font(.system(size: 24)).foregroundStyle(isSecure ? SafariColors.privacyShieldGreen : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeTab?.displayDomain ?? "当前网页").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let cert = activeTab?.certificate, cert.isSecure {
                        Text("连接已加密 · \(cert.issuerName.isEmpty ? "有效 HTTPS 证书" : cert.issuerName)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                    } else { Text(isSecure ? "HTTPS 安全连接" : "不安全的 HTTP 连接").font(.system(size: 11)).foregroundStyle(isSecure ? Color.secondary : Color.orange) }
                }
            }
            Divider().opacity(0.5)
            VStack(alignment: .leading, spacing: 10) {
                settingToggle("阻止跨站追踪器与广告", SafariSymbols.privacyShield, \.blockTrackersAndAds)
                settingToggle("仅 HTTPS 安全升级", SafariSymbols.secureLock, \.httpsOnlyMode)
            }.toggleStyle(.switch).controlSize(.small).tint(SafariColors.controlAccent)
            Divider().opacity(0.5)
            HStack {
                Text("页面缩放").font(.system(size: 12.5)); Spacer()
                HStack(spacing: 0) {
                    zoomBtn("minus", "缩小") { appState.zoomOut(in: windowState) }; Divider().frame(height: 12).opacity(0.5)
                    Button { appState.resetZoom(in: windowState) } label: {
                        Text("\(Int(((activeTab?.zoomFactor ?? 1.0) * 100).rounded()))%").font(.system(size: 12, weight: .medium)).monospacedDigit().frame(minWidth: 46).frame(height: 24).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("实际大小")
                    Divider().frame(height: 12).opacity(0.5); zoomBtn("plus", "放大") { appState.zoomIn(in: windowState) }
                }.background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            Divider().opacity(0.5)
            HStack(spacing: 8) {
                actionBtn("检查元素", SafariSymbols.devTools) { appState.openDevTools(in: windowState) }
                actionBtn("打印", SafariSymbols.print) { appState.printActivePage(in: windowState) }
                Spacer()
                Button("源码") { windowState.isSiteInfoPopoverPresented = false; appState.viewSource(in: windowState) }.font(.system(size: 12)).buttonStyle(.bordered).controlSize(.small)
            }
        }.padding(16).frame(width: SafariMetrics.Overlays.siteInfoPopoverWidth)
    }
    private func settingToggle(_ title: String, _ icon: String, _ kp: WritableKeyPath<BrowserSettings, Bool>) -> some View {
        Toggle(isOn: Binding(get: { appState.settingsStore.settings[keyPath: kp] }, set: { appState.settingsStore.settings[keyPath: kp] = $0 })) { Label(title, systemImage: icon).font(.system(size: 12.5)) }
    }
    private func zoomBtn(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11, weight: .medium)).frame(width: 28, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).help(help)
    }
    private func actionBtn(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button { windowState.isSiteInfoPopoverPresented = false; action() } label: { Label(title, systemImage: icon).font(.system(size: 12)) }.buttonStyle(.bordered).controlSize(.small)
    }
}

// MARK: - Extensions Popover (bounded ScrollView; BUG-009)

public struct ExtensionsPopoverView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    public var extensionPopupAnchor: CGRect
    public init(appState: AppState, windowState: BrowserWindowState, extensionPopupAnchor: CGRect = .zero) {
        self.appState = appState; self.windowState = windowState; self.extensionPopupAnchor = extensionPopupAnchor
    }
    private var hasNativeExtensions: Bool { !windowState.nativeExtensions.isEmpty }
    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("扩展").font(SafariTypography.popoverTitle); Spacer()
                Button("管理扩展…") {
                    windowState.isExtensionsPopoverPresented = false
                    if hasNativeExtensions { appState.openExtensionsPage(in: windowState) } else { appState.openSettings(pane: .extensions) }
                }.buttonStyle(.link).foregroundStyle(SafariColors.linkAccent).font(.system(size: 12))
            }
            Divider().opacity(0.5)
            if hasNativeExtensions {
                ScrollView { VStack(spacing: 4) { ForEach(windowState.nativeExtensions) { nativeExtensionRow($0) } } }.frame(maxHeight: 280).clipped()
                Divider().opacity(0.5)
                HStack(spacing: 8) {
                    Button { windowState.isExtensionsPopoverPresented = false; appState.openChromeWebStore(in: windowState) } label: { Label("Chrome 应用商店", systemImage: "bag").font(.system(size: 11.5, weight: .medium)).frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.small)
                    Button { windowState.isExtensionsPopoverPresented = false; appState.openExtensionsPage(in: windowState) } label: { Label("全部扩展", systemImage: "slider.horizontal.3").font(.system(size: 11.5, weight: .medium)) }.buttonStyle(.bordered).controlSize(.small)
                }
            } else if !appState.settingsStore.settings.extensions.isEmpty {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(appState.settingsStore.settings.extensions) { ext in
                            HStack(spacing: 10) {
                                Image(systemName: SafariSymbols.extensions).font(.system(size: 15)).foregroundStyle(ext.isEnabled ? SafariColors.controlAccent : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ext.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1); Text("v\(ext.version)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(get: { ext.isEnabled }, set: { _ in appState.settingsStore.toggleExtension(id: ext.id) })).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(SafariColors.controlAccent)
                            }.padding(.vertical, 2)
                        }
                    }
                }.frame(maxHeight: 280).clipped()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: SafariSymbols.extensions).font(.system(size: 24, weight: .light)).foregroundStyle(.tertiary)
                    Text("尚未安装 Chrome 扩展").font(.system(size: 12)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("Chrome 应用商店") { windowState.isExtensionsPopoverPresented = false; appState.openChromeWebStore(in: windowState) }.buttonStyle(.borderedProminent).tint(SafariColors.controlAccent).controlSize(.small)
                        Button("管理扩展") { windowState.isExtensionsPopoverPresented = false; appState.openExtensionsPage(in: windowState) }.buttonStyle(.bordered).controlSize(.small)
                    }
                }.frame(maxWidth: .infinity).padding(.vertical, 14)
            }
        }.padding(14).frame(width: 296)
    }
    private func nativeExtensionRow(_ ext: NativeChromeExtensionAction) -> some View {
        let anchor = (extensionPopupAnchor.width > 4 && extensionPopupAnchor.height > 4) ? extensionPopupAnchor : CGRect(x: 1080, y: 8, width: 36, height: 36)
        return HoverActionRow(cornerRadius: 8, horizontalPadding: 8) {
            HStack(spacing: 10) {
                Button {
                    windowState.isExtensionsPopoverPresented = false
                    if ext.isEnabled { windowState.triggerNativeExtensionAction(id: ext.id, anchorInWindow: anchor) }
                } label: {
                    HStack(spacing: 10) {
                        Group {
                            if let icon = appState.extensionIcon(for: ext) {
                                Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: 20, height: 20).clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous)).opacity(ext.isEnabled ? 1.0 : 0.45)
                            } else { Image(systemName: SafariSymbols.extensions).font(.system(size: 15)).foregroundStyle(ext.isEnabled ? SafariColors.controlAccent : .secondary) }
                        }.frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(ext.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(ext.isEnabled ? .primary : .secondary).lineLimit(1)
                                if !ext.badgeText.isEmpty { Text(ext.badgeText).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 4.5).padding(.vertical, 0.5).background(Capsule().fill(SafariColors.controlAccent)) }
                            }
                            if !ext.version.isEmpty || !ext.description.isEmpty { Text(ext.version.isEmpty ? ext.description : "v\(ext.version)").font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Spacer(minLength: 4)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(ext.tooltip.isEmpty ? ext.name : ext.tooltip)
                Toggle("", isOn: Binding(get: { ext.isEnabled }, set: { appState.setNativeExtensionEnabled($0, id: ext.id, in: windowState) })).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(SafariColors.controlAccent)
            }.padding(.vertical, 5)
        }.contextMenu {
            if ext.isEnabled { Button("打开扩展操作") { windowState.isExtensionsPopoverPresented = false; windowState.triggerNativeExtensionAction(id: ext.id, anchorInWindow: anchor) } }
            Button("管理扩展…") { windowState.isExtensionsPopoverPresented = false; appState.openExtensionsPage(in: windowState) }
            Divider(); Button("卸载扩展", role: .destructive) { appState.uninstallNativeExtension(id: ext.id, in: windowState) }
        }
    }
}

// MARK: - Tab Groups Quick Popover

public struct TabGroupsPopoverView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState
    @State private var newGroupName = ""
    @State private var isCreatingGroup = false
    @FocusState private var isNewGroupFieldFocused: Bool
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.colorScheme) private var colorScheme
    public init(appState: AppState, windowState: BrowserWindowState) { self.appState = appState; self.windowState = windowState }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("标签页组").font(SafariTypography.popoverTitle).padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 2)
            groupRow("默认标签页", "macwindow", nil)
            if !appState.tabGroups.isEmpty { Divider().opacity(0.4).padding(.vertical, 2); ForEach(appState.tabGroups) { groupRow($0.name, $0.iconName, $0.id) } }
            Divider().opacity(0.4).padding(.vertical, 2)
            if isCreatingGroup {
                HStack(spacing: 6) {
                    TextField("标签页组名称", text: $newGroupName).textFieldStyle(.roundedBorder).font(.system(size: 12)).focused($isNewGroupFieldFocused).onSubmit(createGroup)
                    Button("创建", action: createGroup).buttonStyle(.borderedProminent).tint(SafariColors.controlAccent).controlSize(.small)
                }.padding(.horizontal, 6).padding(.vertical, 4).onAppear { isNewGroupFieldFocused = true }
            } else {
                HoverActionRow(cornerRadius: 8, horizontalPadding: 8, action: { isCreatingGroup = true }) { Label("新建标签页组…", systemImage: SafariSymbols.newTabGroup).font(.system(size: 12.5)).padding(.vertical, 6) }
            }
        }.padding(8).frame(width: 230)
    }

    private func groupRow(_ title: String, _ icon: String, _ groupId: UUID?) -> some View {
        let selected = windowState.selectedTabGroupId == groupId, activeSel = selected && controlActiveState != .inactive
        return HoverActionRow(cornerRadius: 8, horizontalPadding: 8, isSelected: selected, selectedFill: activeSel ? SafariColors.menuSelectionFill(colorScheme: colorScheme) : .primary.opacity(0.08), action: {
            appState.selectTabGroup(groupId, in: windowState); windowState.isTabGroupsPopoverPresented = false
        }) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13)).foregroundStyle(activeSel ? Color.white : (selected ? SafariColors.controlAccent : Color.secondary)).frame(width: 18)
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundStyle(activeSel ? Color.white : Color.primary).lineLimit(1)
                Spacer(); Text("\(appState.tabsCount(inGroup: groupId, window: windowState))").font(.system(size: 11)).foregroundStyle(activeSel ? Color.white.opacity(0.82) : Color.secondary).monospacedDigit()
            }.padding(.vertical, 6)
        }
    }

    private func createGroup() {
        let trimmed = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines); guard !trimmed.isEmpty else { return }
        appState.selectTabGroup(appState.createTabGroup(name: trimmed).id, in: windowState); newGroupName = ""; isCreatingGroup = false; windowState.isTabGroupsPopoverPresented = false
    }
}

// MARK: - JS Dialog & HTTP Auth Sheets (bounded ScrollView + @FocusState; BUG-009)

public struct JSDialogSheetView: View {
    public let request: BrowserJSDialogRequest
    public let onDismiss: () -> Void
    @State private var promptInput: String
    @State private var hasResponded = false
    @FocusState private var isPromptFocused: Bool
    public init(request: BrowserJSDialogRequest, onDismiss: @escaping () -> Void) { self.request = request; self.onDismiss = onDismiss; self._promptInput = State(initialValue: request.defaultPromptText) }
    private var headerTitle: String {
        let h = SafariumURL.displayDomain(for: request.originURL), p = h.isEmpty ? "网页" : "“\(h)”"
        switch request.kind { case .alert: return "\(p) 显示"; case .confirm: return "\(p) 确认"; case .prompt: return "\(p) 提示输入"; case .beforeUnload: return "离开 \(p)？" }
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "safari.fill").font(.system(size: 32)).foregroundStyle(SafariColors.controlAccent)
                VStack(alignment: .leading, spacing: 6) {
                    Text(headerTitle).font(.system(size: 14, weight: .semibold))
                    ScrollView { Text(request.messageText).font(.system(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true) }.frame(maxHeight: 200).clipped()
                }
            }
            if request.kind == .prompt { TextField("请输入内容", text: $promptInput).textFieldStyle(.roundedBorder).focused($isPromptFocused).onSubmit { respond(true) } }
            HStack {
                Spacer(); if request.kind != .alert { Button("取消") { respond(false) }.keyboardShortcut(.cancelAction) }
                Button(request.kind == .beforeUnload ? "离开页面" : "好") { respond(true) }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(SafariColors.controlAccent)
            }
        }.padding(20).frame(width: 400).onAppear { if request.kind == .prompt { isPromptFocused = true } }.onDisappear { if !hasResponded { hasResponded = true; request.completion(false, nil) } }
    }
    private func respond(_ accepted: Bool) { guard !hasResponded else { return }; hasResponded = true; request.completion(accepted, request.kind == .prompt ? promptInput : nil); onDismiss() }
}

public struct HTTPAuthSheetView: View {
    public let request: BrowserHTTPAuthRequest
    public let onDismiss: () -> Void
    @State private var username = ""
    @State private var password = ""
    @State private var hasResponded = false
    @FocusState private var isUsernameFocused: Bool
    public init(request: BrowserHTTPAuthRequest, onDismiss: @escaping () -> Void) { self.request = request; self.onDismiss = onDismiss }
    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "key.fill").font(.system(size: 26)).foregroundStyle(SafariColors.controlAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.isProxy ? "代理服务器身份验证" : "登录到 \(request.host)").font(.system(size: 14, weight: .semibold))
                    Text(request.realm.isEmpty ? "需要用户名和密码才能继续访问（端口 \(request.port)）。" : request.realm).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 8) { TextField("用户名", text: $username).textFieldStyle(.roundedBorder).focused($isUsernameFocused); SecureField("密码", text: $password).textFieldStyle(.roundedBorder).onSubmit { finish(true) } }
            HStack { Spacer(); Button("取消") { finish(false) }.keyboardShortcut(.cancelAction); Button("登录") { finish(true) }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(SafariColors.controlAccent) }
        }.padding(20).frame(width: 380).onAppear { isUsernameFocused = true }.onDisappear { if !hasResponded { hasResponded = true; request.completion(nil, nil) } }
    }
    private func finish(_ ok: Bool) { guard !hasResponded else { return }; hasResponded = true; request.completion(ok ? username : nil, ok ? password : nil); onDismiss() }
}

// MARK: - Bottom-Left Hover URL Status Pill & Transient Toast

public struct HoverURLStatusPill: View {
    public let urlString: String
    public init(urlString: String) { self.urlString = urlString }
    public var body: some View {
        Text(urlString).font(SafariTypography.statusPill).foregroundStyle(.primary).lineLimit(1).truncationMode(.middle)
            .padding(.horizontal, 9).frame(height: SafariMetrics.Overlays.statusPillHeight)
            .safariGlassCard(cornerRadius: SafariMetrics.Overlays.statusPillCornerRadius, style: .regular)
            .frame(maxWidth: 460, alignment: .leading).padding(SafariMetrics.Overlays.statusPillInset).allowsHitTesting(false)
    }
}

public struct SafariToastPill: View {
    public let message: String
    public init(message: String) { self.message = message }
    public var body: some View {
        Text(message).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary)
            .padding(.horizontal, 14).padding(.vertical, 7).safariGlass(.regular, in: Capsule()).allowsHitTesting(false)
    }
}
