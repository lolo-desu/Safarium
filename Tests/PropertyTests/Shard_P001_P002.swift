import AppKit
import Foundation
import SwiftUI

// MARK: - Private Mock Host & Helpers (Scoped to Shard_P001_P002)

@MainActor
private enum P001P002MockHostState {
    static var nextBrowserId: SafariumBrowserId = 100
    static var nextTabId: SafariumTabId = 200
    static var createdTabURLs: [String] = []
    static var createdWindowURLs: [String] = []
    static var navigatedURLs: [String] = []
    static var selectedTabIds: [SafariumTabId] = []
    static var recordedColorSchemes: [SafariumColorScheme] = []

    static func reset() {
        nextBrowserId = 100
        nextTabId = 200
        createdTabURLs.removeAll(keepingCapacity: true)
        createdWindowURLs.removeAll(keepingCapacity: true)
        navigatedURLs.removeAll(keepingCapacity: true)
        selectedTabIds.removeAll(keepingCapacity: true)
        recordedColorSchemes.removeAll(keepingCapacity: true)
    }

    static func makeHostAPI() -> SafariumHostAPI {
        var api = SafariumHostAPI()
        api.abi_version = SAFARIUM_ABI_VERSION
        api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
        api.create_browser_window = { _, initialURLPtr in
            MainActor.assumeIsolated {
                let url = initialURLPtr.map { String(cString: $0) } ?? ""
                P001P002MockHostState.createdWindowURLs.append(url)
                P001P002MockHostState.nextBrowserId += 1
                return P001P002MockHostState.nextBrowserId
            }
        }
        api.create_tab = { _, initialURLPtr, _, _ in
            MainActor.assumeIsolated {
                let url = initialURLPtr.map { String(cString: $0) } ?? ""
                P001P002MockHostState.createdTabURLs.append(url)
                P001P002MockHostState.nextTabId += 1
                return P001P002MockHostState.nextTabId
            }
        }
        api.select_tab = { _, tabId in
            MainActor.assumeIsolated {
                P001P002MockHostState.selectedTabIds.append(tabId)
            }
        }
        api.navigate = { _, urlPtr in
            MainActor.assumeIsolated {
                let url = urlPtr.map { String(cString: $0) } ?? ""
                P001P002MockHostState.navigatedURLs.append(url)
            }
        }
        api.set_color_scheme = { scheme in
            MainActor.assumeIsolated {
                P001P002MockHostState.recordedColorSchemes.append(scheme)
            }
        }
        return api
    }
}

private enum P001P002Persistence {
    static let isolated: PersistenceManager = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p001_p002_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        return PersistenceManager(baseDirectory: dir)
    }()

    static let cachedBridgePatchText: String? = {
        var candidates: [URL] = []
        if let root = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !root.isEmpty {
            candidates.append(
                URL(fileURLWithPath: root, isDirectory: true)
                    .appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch")
            )
        }
        let shardFile = URL(fileURLWithPath: #filePath)
        let repoFromFile = shardFile.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        candidates.append(repoFromFile.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch"))
        candidates.append(
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch")
        )
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                return text
            }
        }
        return nil
    }()
}

// MARK: - BUG-001 (P001) Samples & Helpers

private struct P001PopupSample {
    let targetURL: String?
    let disposition: BrowserPopupDisposition
    let switchToNewTabImmediately: Bool
}

@MainActor
private func p001Generate(_ prng: inout SplitMix64, _ trial: Int) -> P001PopupSample {
    switch trial {
    case 0:
        return P001PopupSample(targetURL: "", disposition: .newForegroundTab, switchToNewTabImmediately: true)
    case 1:
        return P001PopupSample(targetURL: "about:blank", disposition: .newBackgroundTab, switchToNewTabImmediately: false)
    case 2:
        return P001PopupSample(targetURL: nil, disposition: .newWindow, switchToNewTabImmediately: true)
    case 3:
        return P001PopupSample(targetURL: "   ", disposition: .currentTab, switchToNewTabImmediately: false)
    case 4:
        return P001PopupSample(targetURL: "chrome://newtab", disposition: .newForegroundTab, switchToNewTabImmediately: true)
    default:
        let blankPool: [String?] = [
            nil,
            "",
            "   ",
            "about:blank",
            "safarium://start",
            "chrome://newtab",
            "chrome://new-tab-page",
            "helium://newtab",
            "helium://new-tab-page",
        ]
        let target: String? = prng.nextBool(probability: 0.35)
            ? prng.pick(from: blankPool)
            : prng.nextURLString(includeSpecialSchemes: true)
        let disp: BrowserPopupDisposition = prng.pick(from: [
            .newForegroundTab,
            .newBackgroundTab,
            .newWindow,
            .currentTab,
        ])
        return P001PopupSample(
            targetURL: target,
            disposition: disp,
            switchToNewTabImmediately: prng.nextBool()
        )
    }
}

private func p001Shrink(_ sample: P001PopupSample) -> [P001PopupSample] {
    guard let raw = sample.targetURL, !raw.isEmpty else { return [] }
    var out: [P001PopupSample] = [
        P001PopupSample(targetURL: "", disposition: sample.disposition, switchToNewTabImmediately: sample.switchToNewTabImmediately),
    ]
    for s in Shrink.string(raw).prefix(4) {
        out.append(P001PopupSample(targetURL: s, disposition: sample.disposition, switchToNewTabImmediately: sample.switchToNewTabImmediately))
    }
    return out
}

/// Pre-fix (`32272a0~1`) `SafariumCefClient::OnBeforePopup` branch:
/// when `target_url.empty()`, pre-fix code configured `CEF_RUNTIME_STYLE_ALLOY`
/// and returned `false`, spawning an unmanaged CEF popup without delegating.
private func p001PreFixOnBeforePopup(
    targetURL: String?,
    disposition: BrowserPopupDisposition
) -> (suppressedCEFWindow: Bool, delegatedURL: String?, disposition: BrowserPopupDisposition) {
    let urlStr = targetURL ?? ""
    if urlStr.isEmpty {
        return (false, nil, disposition)
    }
    return (true, urlStr, disposition)
}

private func p001WithTabStateCString(
    tabId: SafariumTabId,
    rawURL: String,
    _ body: (SafariumTabState) -> Void
) {
    rawURL.withCString { urlPtr in
        "".withCString { emptyPtr in
            var st = SafariumTabState()
            st.tab_id = tabId
            st.url = urlPtr
            st.title = emptyPtr
            st.is_loading = false
            st.loading_progress = 1.0
            st.can_go_back = false
            st.can_go_forward = false
            st.is_https = rawURL.lowercased().hasPrefix("https://")
            st.cert_subject = emptyPtr
            st.cert_issuer = emptyPtr
            st.cert_status = emptyPtr
            st.zoom_factor = 1.0
            body(st)
        }
    }
}

// MARK: - BUG-002 (P002) Samples & Helpers

private struct P002ColorSchemeSample {
    let colorScheme: BrowserColorScheme
    let systemAppearance: NSAppearance.Name

    var isDarkExpected: Bool {
        colorScheme == .dark || (colorScheme == .system && systemAppearance == .darkAqua)
    }
}

@MainActor
private func p002Generate(_ prng: inout SplitMix64, _ trial: Int) -> P002ColorSchemeSample {
    let pairs: [(BrowserColorScheme, NSAppearance.Name)] = [
        (.light, .aqua),
        (.light, .darkAqua),
        (.dark, .aqua),
        (.dark, .darkAqua),
        (.system, .aqua),
        (.system, .darkAqua),
    ]
    if trial < pairs.count {
        let p = pairs[trial]
        return P002ColorSchemeSample(colorScheme: p.0, systemAppearance: p.1)
    }
    let scheme = prng.pick(from: BrowserColorScheme.allCases)
    let appName: NSAppearance.Name = prng.nextBool() ? .darkAqua : .aqua
    return P002ColorSchemeSample(colorScheme: scheme, systemAppearance: appName)
}

private func p002ResolveSRGB(_ color: Color, appearance: NSAppearance) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)? {
    var result: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)?
    appearance.performAsCurrentDrawingAppearance {
        let ns = NSColor(color)
        if let srgb = ns.usingColorSpace(.sRGB) {
            result = (srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent)
        } else if let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let cg = ns.cgColor.converted(to: srgbSpace, intent: .defaultIntent, options: nil),
                  let comps = cg.components, comps.count >= 3 {
            let alpha = comps.count >= 4 ? comps[3] : cg.alpha
            result = (comps[0], comps[1], comps[2], alpha)
        }
    }
    return result
}

private func p002Luminance(r: Double, g: Double, b: Double) -> Double {
    0.299 * r + 0.587 * g + 0.114 * b
}

/// Pre-fix (`32272a0~1`) `CEFBridgeEngine::createTabWithId` background color:
/// hardcoded `(255, 255, 255)` regardless of `colorScheme` or `effectiveAppearance`.
private func p002PreFixInitialTabBackgroundRGB(
    colorScheme: BrowserColorScheme,
    systemAppearance: NSAppearance.Name
) -> (r: Int, g: Int, b: Int) {
    _ = colorScheme
    _ = systemAppearance
    return (255, 255, 255)
}

// MARK: - Shard Registration

@MainActor
final class Shard_P001_P002: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        // BUG-001 (P001): OnBeforePopup / popup routing & blank target URL normalization
        registry.registerForAll(
            bugId: "BUG-001",
            propId: "P001",
            title: "OnBeforePopup normalizes empty/blank target URLs and routes through managed tabs",
            commit: "32272a0",
            generate: p001Generate,
            shrink: p001Shrink,
            describe: { s in
                "targetURL=\(s.targetURL.map { "\"\($0)\"" } ?? "nil"), disposition=\(s.disposition.rawValue), immediate=\(s.switchToNewTabImmediately)"
            },
            head: { sample in
                // 1. Verify surviving C++ Chromium bridge patch normalizes empty/null URLs and has no Alloy popup bypass.
                if let patchText = P001P002Persistence.cachedBridgePatchText {
                    try ptkAssert(
                        patchText.contains("(url && url[0]) ? GURL(url) : GURL(url::kAboutBlankURL)"),
                        "safarium-chrome-bridge-sources.patch must normalize empty create_tab URLs to about:blank"
                    )
                    try ptkAssert(
                        patchText.contains("IsNativeNewTabURL"),
                        "safarium-chrome-bridge-sources.patch must include IsNativeNewTabURL normalization"
                    )
                    try ptkAssert(
                        !patchText.contains("CEF_RUNTIME_STYLE_ALLOY"),
                        "Surviving bridge patch must not contain unmanaged CEF_RUNTIME_STYLE_ALLOY popups"
                    )
                }

                // 2. Verify NativeChromiumEngineAdapter popup/new-tab normalization & suppression.
                P001P002MockHostState.reset()
                let adapter = NativeChromiumEngineAdapter(hostAPI: P001P002MockHostState.makeHostAPI())
                adapter.activeBrowserId = 1
                defer { adapter.shutdown() }

                let rawStr = sample.targetURL ?? ""
                let trimmedLower = rawStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let stripped = trimmedLower.hasSuffix("/") ? String(trimmedLower.dropLast()) : trimmedLower
                let expectNativeNewTab = trimmedLower.isEmpty
                    || trimmedLower == "about:blank"
                    || trimmedLower == "safarium://start"
                    || stripped == "chrome://newtab"
                    || stripped == "chrome://new-tab-page"
                    || stripped == "helium://newtab"
                    || stripped == "helium://new-tab-page"
                try ptkAssert(
                    NativeChromiumEngineAdapter.isNativeNewTabURL(rawStr) == expectNativeNewTab,
                    "isNativeNewTabURL mismatch for '\(rawStr)'"
                )

                let created = adapter.createTab(
                    initialURL: sample.targetURL,
                    isPrivate: false,
                    frame: CGRect(x: 0, y: 0, width: 1024, height: 768)
                )
                try ptkAssert(
                    P001P002MockHostState.createdTabURLs.count == 1,
                    "createTab must route through hostAPI.create_tab exactly once"
                )
                let expectedCreateURL = (sample.targetURL?.isEmpty == false) ? sample.targetURL! : "about:blank"
                try ptkAssert(
                    P001P002MockHostState.createdTabURLs[0] == expectedCreateURL,
                    "Expected hostAPI.create_tab URL '\(expectedCreateURL)', got '\(P001P002MockHostState.createdTabURLs[0])'"
                )
                let createdTabId = adapter.tabId(for: created.handle) ?? 0
                try ptkAssert(createdTabId != 0, "createTab must bind a valid SafariumTabId")

                // Simulate state push back from bridge and verify native new-tab normalization.
                p001WithTabStateCString(tabId: createdTabId, rawURL: rawStr) { st in
                    adapter.handleTabNavigationStateChanged(browserId: 1, state: st)
                }
                if expectNativeNewTab {
                    try ptkAssert(
                        adapter.currentState(for: created.handle)?.urlString == SafariumURL.startPage,
                        "Native new-tab/blank URL '\(rawStr)' must normalize to \(SafariumURL.startPage)"
                    )
                }

                // 3. Verify AppState.engine(_:didRequestNewTabWithURL:disposition:from:) routes every popup safely.
                let store = SettingsStore(persistence: P001P002Persistence.isolated)
                store.settings = BrowserSettings()
                store.settings.switchToNewTabImmediately = sample.switchToNewTabImmediately
                let appState = AppState(engine: adapter, settingsStore: store, persistence: P001P002Persistence.isolated)

                var openedWindows: [(isPrivate: Bool, url: String?)] = []
                appState.onOpenNewWindow = { isPriv, url in
                    openedWindows.append((isPriv, url))
                    return appState.registerWindow(isPrivate: isPriv, initialURL: url)
                }

                let win = appState.registerWindow(isPrivate: false, initialURL: "https://example.com")
                defer { appState.unregisterWindow(win) }
                let sourceHandle = win.activeTab?.engineHandle
                let initialTabCount = win.tabs.count
                let initialActiveTabId = win.activeTabId
                let routedURL = (sample.targetURL?.isEmpty == false) ? sample.targetURL! : "about:blank"

                appState.engine(
                    adapter,
                    didRequestNewTabWithURL: routedURL,
                    disposition: sample.disposition,
                    from: sourceHandle
                )

                switch sample.disposition {
                case .currentTab:
                    try ptkAssert(win.tabs.count == initialTabCount, ".currentTab must navigate existing tab without adding tabs")
                    try ptkAssert(openedWindows.isEmpty, ".currentTab must not open a new window")
                    let expectedNav = SafariumURL.isStartPage(routedURL)
                        ? SafariumURL.startPage
                        : SafariumURL.normalizedURLOrSearch(routedURL, searchEngine: store.settings.searchEngine)
                    try ptkAssert(
                        win.activeTab?.urlString == expectedNav,
                        ".currentTab expected '\(expectedNav)', got '\(win.activeTab?.urlString ?? "nil")'"
                    )
                case .newForegroundTab:
                    try ptkAssert(win.tabs.count == initialTabCount + 1, ".newForegroundTab must insert a managed tab")
                    try ptkAssert(openedWindows.isEmpty, ".newForegroundTab must not spawn an unmanaged window")
                    if sample.switchToNewTabImmediately {
                        try ptkAssert(win.activeTabId != initialActiveTabId, ".newForegroundTab should activate new tab when switchToNewTabImmediately is true")
                    } else {
                        try ptkAssert(win.activeTabId == initialActiveTabId, ".newForegroundTab should preserve active tab when switchToNewTabImmediately is false")
                    }
                case .newBackgroundTab:
                    try ptkAssert(win.tabs.count == initialTabCount + 1, ".newBackgroundTab must insert a managed tab")
                    try ptkAssert(win.activeTabId == initialActiveTabId, ".newBackgroundTab must preserve active tab selection")
                    try ptkAssert(openedWindows.isEmpty, ".newBackgroundTab must not spawn an unmanaged window")
                case .newWindow:
                    try ptkAssert(openedWindows.count == 1, ".newWindow must route through onOpenNewWindow delegate")
                    try ptkAssert(openedWindows[0].url == routedURL, ".newWindow must receive normalized URL '\(routedURL)'")
                    if let spawned = appState.windows.last, spawned.id != win.id {
                        appState.unregisterWindow(spawned)
                    }
                }
            },
            prefix: { sample in
                let outcome = p001PreFixOnBeforePopup(
                    targetURL: sample.targetURL,
                    disposition: sample.disposition
                )
                try ptkAssert(
                    outcome.suppressedCEFWindow,
                    "Pre-fix OnBeforePopup failed to suppress unmanaged CEF popup for targetURL=\(String(describing: sample.targetURL))"
                )
                try ptkAssert(
                    outcome.delegatedURL != nil && !outcome.delegatedURL!.isEmpty,
                    "Pre-fix OnBeforePopup failed to normalize and delegate empty targetURL"
                )
            }
        )

        // BUG-002 (P002): Dark mode initial tab / canvas background color-scheme resolution
        registry.registerForAll(
            bugId: "BUG-002",
            propId: "P002",
            title: "Color scheme resolution yields non-white dark canvas in dark mode across system/light/dark",
            commit: "32272a0",
            generate: p002Generate,
            describe: { s in
                "colorScheme=\(s.colorScheme.rawValue), systemAppearance=\(s.systemAppearance.rawValue), darkExpected=\(s.isDarkExpected)"
            },
            head: { sample in
                // 1. Verify NativeChromiumEngineAdapter maps BrowserColorScheme accurately to C ABI.
                P001P002MockHostState.reset()
                let adapter = NativeChromiumEngineAdapter(hostAPI: P001P002MockHostState.makeHostAPI())
                defer { adapter.shutdown() }

                let store = SettingsStore(persistence: P001P002Persistence.isolated)
                store.settings = BrowserSettings()
                store.startPageConfig = StartPageConfig()
                store.settings.colorScheme = sample.colorScheme
                try adapter.initialize(configuration: store.makeEngineConfiguration())

                let expectedABIScheme: SafariumColorScheme = switch sample.colorScheme {
                case .system: SAFARIUM_COLOR_SCHEME_SYSTEM
                case .light: SAFARIUM_COLOR_SCHEME_LIGHT
                case .dark: SAFARIUM_COLOR_SCHEME_DARK
                }
                try ptkAssert(
                    P001P002MockHostState.recordedColorSchemes.last == expectedABIScheme,
                    "NativeChromiumEngineAdapter.updateColorScheme(\(sample.colorScheme.rawValue)) did not forward expected ABI scheme"
                )

                // 2. Verify SettingsStore adaptive color-scheme resolution and optional NSApp appearance override.
                let resolvedSwiftUIScheme: ColorScheme = sample.isDarkExpected ? .dark : .light
                store.startPageConfig.showBackgroundImage = true
                store.startPageConfig.backgroundPreset = .tahoeGlass
                store.refreshAdaptiveBackgroundColorScheme(systemColorScheme: resolvedSwiftUIScheme)
                try ptkAssert(
                    store.adaptiveBackgroundColorScheme == resolvedSwiftUIScheme,
                    "SettingsStore adaptiveBackgroundColorScheme mismatch: expected \(resolvedSwiftUIScheme), got \(String(describing: store.adaptiveBackgroundColorScheme))"
                )

                if let app = NSApp {
                    let prevAppearance = app.appearance
                    defer { app.appearance = prevAppearance }
                    store.applyAppAppearance()
                    switch sample.colorScheme {
                    case .system:
                        try ptkAssert(app.appearance == nil, ".system colorScheme must leave NSApp.appearance nil")
                    case .light:
                        try ptkAssert(app.appearance?.name == .aqua, ".light colorScheme must set NSApp.appearance to .aqua")
                    case .dark:
                        try ptkAssert(app.appearance?.name == .darkAqua, ".dark colorScheme must set NSApp.appearance to .darkAqua")
                    }
                }

                // 3. Verify SafariColors dynamic resolution under the effective NSAppearance.
                let effectiveAppearanceName: NSAppearance.Name = switch sample.colorScheme {
                case .light: .aqua
                case .dark: .darkAqua
                case .system: sample.systemAppearance
                }
                guard let appearance = NSAppearance(named: effectiveAppearanceName) else {
                    try ptkFail("Unable to construct NSAppearance(\(effectiveAppearanceName.rawValue))")
                }

                guard let bg = p002ResolveSRGB(SafariColors.startPageBackground, appearance: appearance) else {
                    try ptkFail("Failed to resolve SafariColors.startPageBackground under \(effectiveAppearanceName.rawValue)")
                }
                let bgLum = p002Luminance(r: Double(bg.r), g: Double(bg.g), b: Double(bg.b))

                if sample.isDarkExpected {
                    try ptkAssert(
                        !(bg.r > 0.95 && bg.g > 0.95 && bg.b > 0.95),
                        "Dark mode canvas must not resolve to white (got RGB(\(bg.r), \(bg.g), \(bg.b)))"
                    )
                    try ptkAssert(
                        bgLum < 0.25,
                        "Dark mode canvas luminance must be < 0.25 (got \(bgLum) for \(effectiveAppearanceName.rawValue))"
                    )
                    if let sidebar = p002ResolveSRGB(SafariColors.sidebarBackground, appearance: appearance) {
                        let sbLum = p002Luminance(r: Double(sidebar.r), g: Double(sidebar.g), b: Double(sidebar.b))
                        try ptkAssert(sbLum < 0.25, "Dark mode sidebar luminance must be < 0.25 (got \(sbLum))")
                    }
                } else {
                    try ptkAssert(
                        bgLum > 0.70,
                        "Light mode canvas luminance must be > 0.70 (got \(bgLum) for \(effectiveAppearanceName.rawValue))"
                    )
                }
            },
            prefix: { sample in
                let rgb = p002PreFixInitialTabBackgroundRGB(
                    colorScheme: sample.colorScheme,
                    systemAppearance: sample.systemAppearance
                )
                let lum = p002Luminance(
                    r: Double(rgb.r) / 255.0,
                    g: Double(rgb.g) / 255.0,
                    b: Double(rgb.b) / 255.0
                )
                if sample.isDarkExpected {
                    try ptkAssert(
                        lum < 0.15,
                        "Pre-fix dark mode initial tab background hardcoded white RGB(\(rgb.r),\(rgb.g),\(rgb.b)) (lum=\(lum))"
                    )
                }
            }
        )
    }
}
