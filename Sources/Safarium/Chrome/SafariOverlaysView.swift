import AppKit
import SwiftUI

// MARK: - Safari Find-in-Page Bar (36 pt strip below toolbar/tabs)

public struct SafariFindBarView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @FocusState private var isFieldFocused: Bool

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
        return "\(result.activeMatchOrdinal) / \(result.matchCount)"
    }

    public var body: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 8)

            // Match options menu (matches native Safari 26 74x22pt pill with single trailing up/down chevron)
            Menu {
                Toggle("区分大小写", isOn: $windowState.findMatchCase)
                    .onChange(of: windowState.findMatchCase) { _, _ in
                        appState.performFind(query: windowState.findQuery, forward: true, findNext: false, in: windowState)
                    }
            } label: {
                HStack(spacing: 4) {
                    Text(windowState.findMatchCase ? "区分大小写" : "包含")
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(width: 74, height: 22)
                .background(Capsule().fill(SafariColors.capsuleTrackBackground))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            // Search pill field
            HStack(spacing: 6) {
                Image(systemName: SafariSymbols.search)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                TextField("在页面中查找", text: $windowState.findQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($isFieldFocused)
                    .onSubmit {
                        appState.performFind(query: windowState.findQuery, forward: true, findNext: true, in: windowState)
                    }
                    .onChange(of: windowState.findQuery) { _, newValue in
                        appState.performFind(query: newValue, forward: true, findNext: false, in: windowState)
                    }

                if !matchCounterText.isEmpty {
                    Text(matchCounterText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                if !windowState.findQuery.isEmpty {
                    Button {
                        windowState.findQuery = ""
                        appState.performFind(query: "", in: windowState)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(
                minWidth: 260,
                idealWidth: SafariMetrics.Overlays.findFieldWidth,
                maxWidth: 480
            )
            .frame(height: SafariMetrics.Overlays.findFieldHeight)
            .background {
                Capsule()
                    .fill(SafariColors.activeCapsuleBackground)
                    .overlay(Capsule().strokeBorder(SafariColors.capsuleBorder, lineWidth: 0.5))
            }

            // Segmented Prev / Next (matches 08-find-in-page.png 44x22 capsule)
            HStack(spacing: 0) {
                Button {
                    appState.performFind(query: windowState.findQuery, forward: false, findNext: true, in: windowState)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .medium))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .disabled(windowState.findQuery.isEmpty)

                Divider()
                    .frame(height: 12)

                Button {
                    appState.performFind(query: windowState.findQuery, forward: true, findNext: true, in: windowState)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .medium))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .disabled(windowState.findQuery.isEmpty)
            }
            .background(Capsule().fill(SafariColors.capsuleTrackBackground))

            // Done button (matches 08-find-in-page.png 48x22 pill)
            Button {
                appState.closeFindBar(in: windowState)
            } label: {
                Text("完成")
                    .font(.system(size: 12, weight: .regular))
                    .padding(.horizontal, 12)
                    .frame(height: 22)
            }
            .buttonStyle(.plain)
            .background(Capsule().fill(SafariColors.capsuleTrackBackground))

            Spacer(minLength: 8)
        }
        .frame(height: SafariMetrics.Overlays.findBarHeight)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.96))
        .onAppear {
            isFieldFocused = true
        }
        .onExitCommand {
            appState.closeFindBar(in: windowState)
        }
    }
}

// MARK: - Downloads Popover (454 pt wide glass popover)

public struct DownloadsPopoverView: View {
    @ObservedObject public var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header (matching 09-downloads-popover.png: no header bottom divider, clean capsule "清除")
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
                    .frame(height: 24)
                    .background(Capsule().fill(SafariColors.capsuleTrackBackground))
                    .disabled(appState.downloads.filter { $0.state != .inProgress }.isEmpty)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)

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
                        ForEach(appState.downloads) { item in
                            downloadRow(item)
                            Divider().padding(.leading, 60).opacity(0.4)
                        }
                    }
                }
                .frame(maxHeight: 340)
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
                        .tint(Color.accentColor)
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

                Toggle(isOn: Binding(
                    get: { appState.settingsStore.settings.httpsOnlyMode },
                    set: { appState.settingsStore.settings.httpsOnlyMode = $0 }
                )) {
                    Label("仅 HTTPS 安全升级", systemImage: SafariSymbols.secureLock)
                        .font(.system(size: 12.5))
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            Divider().opacity(0.5)

            // Page Zoom Controls
            HStack {
                Text("页面缩放")
                    .font(.system(size: 12.5))
                Spacer()
                HStack(spacing: 6) {
                    Button {
                        appState.zoomOut(in: windowState)
                    } label: {
                        Image(systemName: "minus")
                            .frame(width: 26, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        appState.resetZoom(in: windowState)
                    } label: {
                        let pct = Int(((activeTab?.zoomFactor ?? 1.0) * 100).rounded())
                        Text("\(pct)%")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .frame(minWidth: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        appState.zoomIn(in: windowState)
                    } label: {
                        Image(systemName: "plus")
                            .frame(width: 26, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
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

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Chrome 扩展")
                    .font(SafariTypography.popoverTitle)
                Spacer()
                Button("管理扩展…") {
                    windowState.isExtensionsPopoverPresented = false
                    appState.openSettings(pane: .extensions)
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
            }

            Divider().opacity(0.5)

            if appState.settingsStore.settings.extensions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: SafariSymbols.extensions)
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("尚未安装已解压 Chrome 扩展")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Button("前往“设置 → 扩展”添加") {
                        windowState.isExtensionsPopoverPresented = false
                        appState.openSettings(pane: .extensions)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                ForEach(appState.settingsStore.settings.extensions) { ext in
                    HStack(spacing: 10) {
                        Image(systemName: SafariSymbols.extensions)
                            .font(.system(size: 15))
                            .foregroundStyle(ext.isEnabled ? Color.accentColor : .secondary)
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
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .frame(width: 280)
    }
}

// MARK: - Tab Groups Quick Popover

public struct TabGroupsPopoverView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var windowState: BrowserWindowState

    @State private var newGroupName: String = ""
    @State private var isCreatingGroup: Bool = false

    public init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("标签页组")
                .font(SafariTypography.popoverTitle)
                .padding(.horizontal, 8)
                .padding(.top, 4)

            groupRow(title: "默认标签页", icon: "macwindow", groupId: nil)

            if !appState.tabGroups.isEmpty {
                Divider().opacity(0.4)
                ForEach(appState.tabGroups) { group in
                    groupRow(title: group.name, icon: group.iconName, groupId: group.id)
                }
            }

            Divider().opacity(0.4)

            if isCreatingGroup {
                HStack(spacing: 6) {
                    TextField("标签页组名称", text: $newGroupName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onSubmit {
                            createGroup()
                        }
                    Button("创建") {
                        createGroup()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            } else {
                Button {
                    isCreatingGroup = true
                } label: {
                    Label("新建标签页组…", systemImage: SafariSymbols.newTabGroup)
                        .font(.system(size: 12.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(width: 230)
    }

    private func groupRow(title: String, icon: String, groupId: UUID?) -> some View {
        let isSelected = windowState.selectedTabGroupId == groupId
        let count = appState.tabsCount(inGroup: groupId, window: windowState)
        return Button {
            appState.selectTabGroup(groupId, in: windowState)
            windowState.isTabGroupsPopoverPresented = false
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(SafariColors.sidebarSelectedRow)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 6) {
                    Text(headerTitle)
                        .font(.system(size: 14, weight: .semibold))
                    Text(request.messageText)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if request.kind == .prompt {
                TextField("请输入内容", text: $promptInput)
                    .textFieldStyle(.roundedBorder)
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
            }
        }
        .padding(20)
        .frame(width: 400)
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

    public init(request: BrowserHTTPAuthRequest, onDismiss: @escaping () -> Void) {
        self.request = request
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "key.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Color.accentColor)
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
            }
        }
        .padding(20)
        .frame(width: 380)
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

// MARK: - Bottom-Left Hover URL Status Pill & Transient Toast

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
            .frame(maxWidth: 460, alignment: .leading)
            .safariGlassCard(cornerRadius: SafariMetrics.Overlays.statusPillCornerRadius, style: .regular)
            .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 2)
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
            .shadow(color: .black.opacity(0.16), radius: 10, x: 0, y: 4)
            .allowsHitTesting(false)
    }
}
