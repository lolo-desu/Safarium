import AppKit
import Foundation
import SwiftUI

final class Shard_P015_P016: PropertyTestShard {
    private struct P015Case: Sendable {
        let isDark: Bool
        let activeStateTag: Int // 0 = .active, 1 = .key
        let isToolbarEnabled: Bool
        let extensionCount: Int

        var colorScheme: ColorScheme { isDark ? .dark : .light }
        var activeControlState: ControlActiveState { activeStateTag == 0 ? .active : .key }
    }

    private struct P016Case: Sendable {
        enum Kind: Int, CaseIterable, Sendable {
            case defaultInit
            case emptyJSON
            case partialSubset
            case corruptedTabBarLayout
            case explicitSeparate
            case explicitCompact
        }

        let kind: Kind
        let includeHomepage: Bool
        let homepageURL: String
        let includeSearchEngine: Bool
        let searchEngineRaw: String
        let includeColorScheme: Bool
        let colorSchemeRaw: String
        let includeAlwaysShowTabBar: Bool
        let alwaysShowTabBar: Bool
        let includeMinimumFontSize: Bool
        let minimumFontSize: Int
        let corruptedToken: String
    }

    private struct PreFixBrowserSettings_P016: Codable, Equatable, Sendable {
        var homepageURL: String
        var newWindowOpensWith: NewWindowOpenBehavior
        var newTabOpensWith: NewWindowOpenBehavior
        var downloadsFolderPath: String
        var historyClearInterval: HistoryClearInterval
        var openSafeFilesAfterDownloading: Bool
        var tabBarLayout: TabBarLayoutStyle
        var cmdClickOpensInNewTab: Bool
        var switchToNewTabImmediately: Bool
        var enableCmdNumberTabSwitching: Bool
        var showWebsiteIconsInTabs: Bool
        var alwaysShowTabBar: Bool
        var searchEngine: SearchEngineKind
        var includeSearchEngineSuggestions: Bool
        var enableSmartSearchField: Bool
        var preloadTopHitInBackground: Bool
        var blockTrackersAndAds: Bool
        var httpsOnlyMode: Bool
        var fraudulentWebsiteWarning: Bool
        var hideIPFromTrackers: Bool
        var colorScheme: BrowserColorScheme
        var showFullWebsiteAddress: Bool
        var useMacOSOverlayScrollbars: Bool
        var toolbarConfig: ToolbarConfig
        var extensions: [BrowserExtensionInfo]
        var showDevelopMenu: Bool
        var userAgentPreset: UserAgentPreset
        var customUserAgent: String
        var enableSmoothScrolling200Hz: Bool
        var enableHardwareGPU: Bool

        init(
            homepageURL: String = "https://www.apple.com",
            newWindowOpensWith: NewWindowOpenBehavior = .startPage,
            newTabOpensWith: NewWindowOpenBehavior = .startPage,
            downloadsFolderPath: String = BrowserEngineConfiguration.defaultDownloadsDirectory.path,
            historyClearInterval: HistoryClearInterval = .afterOneYear,
            openSafeFilesAfterDownloading: Bool = false,
            tabBarLayout: TabBarLayoutStyle = .separate,
            cmdClickOpensInNewTab: Bool = true,
            switchToNewTabImmediately: Bool = true,
            enableCmdNumberTabSwitching: Bool = true,
            showWebsiteIconsInTabs: Bool = true,
            alwaysShowTabBar: Bool = false,
            searchEngine: SearchEngineKind = .google,
            includeSearchEngineSuggestions: Bool = true,
            enableSmartSearchField: Bool = true,
            preloadTopHitInBackground: Bool = true,
            blockTrackersAndAds: Bool = true,
            httpsOnlyMode: Bool = false,
            fraudulentWebsiteWarning: Bool = true,
            hideIPFromTrackers: Bool = true,
            colorScheme: BrowserColorScheme = .system,
            showFullWebsiteAddress: Bool = false,
            useMacOSOverlayScrollbars: Bool = true,
            toolbarConfig: ToolbarConfig = .safariDefault,
            extensions: [BrowserExtensionInfo] = [],
            showDevelopMenu: Bool = true,
            userAgentPreset: UserAgentPreset = .chrome,
            customUserAgent: String = "",
            enableSmoothScrolling200Hz: Bool = true,
            enableHardwareGPU: Bool = true
        ) {
            self.homepageURL = homepageURL
            self.newWindowOpensWith = newWindowOpensWith
            self.newTabOpensWith = newTabOpensWith
            self.downloadsFolderPath = downloadsFolderPath
            self.historyClearInterval = historyClearInterval
            self.openSafeFilesAfterDownloading = openSafeFilesAfterDownloading
            self.tabBarLayout = tabBarLayout
            self.cmdClickOpensInNewTab = cmdClickOpensInNewTab
            self.switchToNewTabImmediately = switchToNewTabImmediately
            self.enableCmdNumberTabSwitching = enableCmdNumberTabSwitching
            self.showWebsiteIconsInTabs = showWebsiteIconsInTabs
            self.alwaysShowTabBar = alwaysShowTabBar
            self.searchEngine = searchEngine
            self.includeSearchEngineSuggestions = includeSearchEngineSuggestions
            self.enableSmartSearchField = enableSmartSearchField
            self.preloadTopHitInBackground = preloadTopHitInBackground
            self.blockTrackersAndAds = blockTrackersAndAds
            self.httpsOnlyMode = httpsOnlyMode
            self.fraudulentWebsiteWarning = fraudulentWebsiteWarning
            self.hideIPFromTrackers = hideIPFromTrackers
            self.colorScheme = colorScheme
            self.showFullWebsiteAddress = showFullWebsiteAddress
            self.useMacOSOverlayScrollbars = useMacOSOverlayScrollbars
            self.toolbarConfig = toolbarConfig
            self.extensions = extensions
            self.showDevelopMenu = showDevelopMenu
            self.userAgentPreset = userAgentPreset
            self.customUserAgent = customUserAgent
            self.enableSmoothScrolling200Hz = enableSmoothScrolling200Hz
            self.enableHardwareGPU = enableHardwareGPU
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = PreFixBrowserSettings_P016()
            homepageURL = (try? c.decodeIfPresent(String.self, forKey: .homepageURL)) ?? d.homepageURL
            newWindowOpensWith = (try? c.decodeIfPresent(NewWindowOpenBehavior.self, forKey: .newWindowOpensWith)) ?? d.newWindowOpensWith
            newTabOpensWith = (try? c.decodeIfPresent(NewWindowOpenBehavior.self, forKey: .newTabOpensWith)) ?? d.newTabOpensWith
            downloadsFolderPath = (try? c.decodeIfPresent(String.self, forKey: .downloadsFolderPath)) ?? d.downloadsFolderPath
            historyClearInterval = (try? c.decodeIfPresent(HistoryClearInterval.self, forKey: .historyClearInterval)) ?? d.historyClearInterval
            openSafeFilesAfterDownloading = (try? c.decodeIfPresent(Bool.self, forKey: .openSafeFilesAfterDownloading)) ?? d.openSafeFilesAfterDownloading
            tabBarLayout = (try? c.decodeIfPresent(TabBarLayoutStyle.self, forKey: .tabBarLayout)) ?? d.tabBarLayout
            cmdClickOpensInNewTab = (try? c.decodeIfPresent(Bool.self, forKey: .cmdClickOpensInNewTab)) ?? d.cmdClickOpensInNewTab
            switchToNewTabImmediately = (try? c.decodeIfPresent(Bool.self, forKey: .switchToNewTabImmediately)) ?? d.switchToNewTabImmediately
            enableCmdNumberTabSwitching = (try? c.decodeIfPresent(Bool.self, forKey: .enableCmdNumberTabSwitching)) ?? d.enableCmdNumberTabSwitching
            showWebsiteIconsInTabs = (try? c.decodeIfPresent(Bool.self, forKey: .showWebsiteIconsInTabs)) ?? d.showWebsiteIconsInTabs
            alwaysShowTabBar = (try? c.decodeIfPresent(Bool.self, forKey: .alwaysShowTabBar)) ?? d.alwaysShowTabBar
            searchEngine = (try? c.decodeIfPresent(SearchEngineKind.self, forKey: .searchEngine)) ?? d.searchEngine
            includeSearchEngineSuggestions = (try? c.decodeIfPresent(Bool.self, forKey: .includeSearchEngineSuggestions)) ?? d.includeSearchEngineSuggestions
            enableSmartSearchField = (try? c.decodeIfPresent(Bool.self, forKey: .enableSmartSearchField)) ?? d.enableSmartSearchField
            preloadTopHitInBackground = (try? c.decodeIfPresent(Bool.self, forKey: .preloadTopHitInBackground)) ?? d.preloadTopHitInBackground
            blockTrackersAndAds = (try? c.decodeIfPresent(Bool.self, forKey: .blockTrackersAndAds)) ?? d.blockTrackersAndAds
            httpsOnlyMode = (try? c.decodeIfPresent(Bool.self, forKey: .httpsOnlyMode)) ?? d.httpsOnlyMode
            fraudulentWebsiteWarning = (try? c.decodeIfPresent(Bool.self, forKey: .fraudulentWebsiteWarning)) ?? d.fraudulentWebsiteWarning
            hideIPFromTrackers = (try? c.decodeIfPresent(Bool.self, forKey: .hideIPFromTrackers)) ?? d.hideIPFromTrackers
            colorScheme = (try? c.decodeIfPresent(BrowserColorScheme.self, forKey: .colorScheme)) ?? d.colorScheme
            showFullWebsiteAddress = (try? c.decodeIfPresent(Bool.self, forKey: .showFullWebsiteAddress)) ?? d.showFullWebsiteAddress
            useMacOSOverlayScrollbars = (try? c.decodeIfPresent(Bool.self, forKey: .useMacOSOverlayScrollbars)) ?? d.useMacOSOverlayScrollbars
            toolbarConfig = (try? c.decodeIfPresent(ToolbarConfig.self, forKey: .toolbarConfig)) ?? d.toolbarConfig
            extensions = (try? c.decodeIfPresent([BrowserExtensionInfo].self, forKey: .extensions)) ?? d.extensions
            showDevelopMenu = (try? c.decodeIfPresent(Bool.self, forKey: .showDevelopMenu)) ?? d.showDevelopMenu
            userAgentPreset = (try? c.decodeIfPresent(UserAgentPreset.self, forKey: .userAgentPreset)) ?? d.userAgentPreset
            customUserAgent = (try? c.decodeIfPresent(String.self, forKey: .customUserAgent)) ?? d.customUserAgent
            enableSmoothScrolling200Hz = (try? c.decodeIfPresent(Bool.self, forKey: .enableSmoothScrolling200Hz)) ?? d.enableSmoothScrolling200Hz
            enableHardwareGPU = (try? c.decodeIfPresent(Bool.self, forKey: .enableHardwareGPU)) ?? d.enableHardwareGPU
        }
    }

    private struct RGBPixel {
        let r: Double
        let g: Double
        let b: Double
        let a: Double

        var chroma: Double {
            max(r, max(g, b)) - min(r, min(g, b))
        }

        var blueExcess: Double {
            b - max(r, g)
        }

        func distance(to other: RGBPixel) -> Double {
            abs(r - other.r) + abs(g - other.g) + abs(b - other.b)
        }
    }

    override class func register(into registry: PropertyTestRegistry) {
        registerP015(into: registry)
        registerP016(into: registry)
    }

    private static func registerP015(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-015",
            propId: "P015",
            title: "ExtensionsSettingsPane inactive selection fill",
            commit: "923ead3",
            trials: 24,
            generate: { prng, trial in
                let isDark = (trial < 4) ? ((trial & 1) == 1) : prng.nextBool()
                let activeStateTag = (trial < 4) ? ((trial >> 1) & 1) : prng.nextInt(in: 0...1)
                let isToolbarEnabled = prng.nextBool(probability: 0.7)
                let extensionCount = prng.nextInt(in: 0...3)
                return P015Case(
                    isDark: isDark,
                    activeStateTag: activeStateTag,
                    isToolbarEnabled: isToolbarEnabled,
                    extensionCount: extensionCount
                )
            },
            shrink: { sample in
                var out: [P015Case] = []
                if sample.extensionCount > 0 {
                    out.append(P015Case(
                        isDark: sample.isDark,
                        activeStateTag: sample.activeStateTag,
                        isToolbarEnabled: sample.isToolbarEnabled,
                        extensionCount: 0
                    ))
                }
                if sample.activeStateTag != 0 {
                    out.append(P015Case(
                        isDark: sample.isDark,
                        activeStateTag: 0,
                        isToolbarEnabled: sample.isToolbarEnabled,
                        extensionCount: sample.extensionCount
                    ))
                }
                return out
            },
            describe: { c in
                "scheme=\(c.isDark ? "dark" : "light"), activeState=\(c.activeStateTag == 0 ? "active" : "key"), toolbarEnabled=\(c.isToolbarEnabled), exts=\(c.extensionCount)"
            },
            head: { sample in
                let _ = NSApplication.shared
                let scheme = sample.colorScheme

                // 1. Verify SafariColors.toolbarIcon differentiates active vs inactive window state.
                let activeAlpha = resolvedAlpha(
                    of: SafariColors.toolbarIcon(isActiveWindow: true, isEnabled: sample.isToolbarEnabled, colorScheme: scheme),
                    colorScheme: scheme
                )
                let inactiveAlpha = resolvedAlpha(
                    of: SafariColors.toolbarIcon(isActiveWindow: false, isEnabled: sample.isToolbarEnabled, colorScheme: scheme),
                    colorScheme: scheme
                )
                try ptkAssert(
                    activeAlpha > inactiveAlpha + 0.05,
                    "SafariColors.toolbarIcon did not differentiate active (\(activeAlpha)) vs inactive (\(inactiveAlpha)) for scheme=\(scheme), enabled=\(sample.isToolbarEnabled)"
                )

                // 2. Instantiate ExtensionsSettingsPane in isolated temp persistence and render active vs inactive.
                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_ptk_p015_\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: tmpDir) }

                let store = SettingsStore(persistence: PersistenceManager(baseDirectory: tmpDir))
                if sample.extensionCount > 0 {
                    store.settings.extensions = (0..<sample.extensionCount).map { idx in
                        BrowserExtensionInfo(
                            id: "ext-\(idx)",
                            name: "Extension \(idx)",
                            version: "1.\(idx).0",
                            description: "Test extension \(idx)",
                            directoryPath: "/tmp/ext-\(idx)",
                            isEnabled: idx % 2 == 0,
                            isLoaded: true
                        )
                    }
                }

                let size = CGSize(width: SafariMetrics.Settings.windowWidth, height: SafariMetrics.Settings.extensionsHeight)
                // Sample inside left sidebar "添加扩展" selected row (x: 20 + 8 = 28, y: 21 + 20 = 41).
                let samplePoint = CGPoint(x: 28, y: 41)

                let activeView = ExtensionsSettingsPane(settingsStore: store)
                let inactiveView = ExtensionsSettingsPane(settingsStore: store)

                guard let activePx = renderPixel(
                    of: activeView,
                    size: size,
                    colorScheme: scheme,
                    controlActiveState: sample.activeControlState,
                    samplePoint: samplePoint
                ),
                let inactivePx = renderPixel(
                    of: inactiveView,
                    size: size,
                    colorScheme: scheme,
                    controlActiveState: .inactive,
                    samplePoint: samplePoint
                ) else {
                    try ptkFail("Failed to render ExtensionsSettingsPane for scheme=\(scheme)")
                }

                try assertSelectionHighlightInvariant(
                    activePixel: activePx,
                    inactivePixel: inactivePx,
                    context: "HEAD ExtensionsSettingsPane (\(scheme))"
                )
            },
            prefix: { sample in
                let _ = NSApplication.shared
                let scheme = sample.colorScheme
                let size = CGSize(width: 204, height: 40)
                let samplePoint = CGPoint(x: 10, y: 20)

                // <commit>~1 pre-fix behavior: unconditional Color.accentColor selection fill regardless of controlActiveState.
                let preFixRow: some View = HStack(spacing: 8) {
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(Color.accentColor)

                guard let activePx = renderPixel(
                    of: preFixRow,
                    size: size,
                    colorScheme: scheme,
                    controlActiveState: sample.activeControlState,
                    samplePoint: samplePoint
                ),
                let inactivePx = renderPixel(
                    of: preFixRow,
                    size: size,
                    colorScheme: scheme,
                    controlActiveState: .inactive,
                    samplePoint: samplePoint
                ) else {
                    try ptkFail("Pre-fix render failed")
                }

                try assertSelectionHighlightInvariant(
                    activePixel: activePx,
                    inactivePixel: inactivePx,
                    context: "PREFIX ExtensionsSettingsPane (\(scheme))"
                )
            }
        )
    }

    private static func registerP016(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-016",
            propId: "P016",
            title: "Default tabBarLayout == .compact",
            commit: "b31e2a2",
            trials: 100,
            generate: { prng, trial in
                let kinds = P016Case.Kind.allCases
                let kind = trial < kinds.count ? kinds[trial] : prng.pick(from: kinds)
                let engine = prng.pick(from: SearchEngineKind.allCases)
                let scheme = prng.pick(from: BrowserColorScheme.allCases)
                let badTokens = ["legacy", "separate_old", "unknown", "", "compact_v0"]
                return P016Case(
                    kind: kind,
                    includeHomepage: prng.nextBool(),
                    homepageURL: prng.nextURLString(includeSpecialSchemes: false),
                    includeSearchEngine: prng.nextBool(),
                    searchEngineRaw: engine.rawValue,
                    includeColorScheme: prng.nextBool(),
                    colorSchemeRaw: scheme.rawValue,
                    includeAlwaysShowTabBar: prng.nextBool(),
                    alwaysShowTabBar: prng.nextBool(),
                    includeMinimumFontSize: prng.nextBool(),
                    minimumFontSize: prng.nextInt(in: 9...24),
                    corruptedToken: prng.pick(from: badTokens)
                )
            },
            shrink: { sample in
                var out: [P016Case] = []
                if sample.includeHomepage || sample.includeSearchEngine || sample.includeColorScheme || sample.includeAlwaysShowTabBar || sample.includeMinimumFontSize {
                    out.append(P016Case(
                        kind: sample.kind,
                        includeHomepage: false,
                        homepageURL: sample.homepageURL,
                        includeSearchEngine: false,
                        searchEngineRaw: sample.searchEngineRaw,
                        includeColorScheme: false,
                        colorSchemeRaw: sample.colorSchemeRaw,
                        includeAlwaysShowTabBar: false,
                        alwaysShowTabBar: sample.alwaysShowTabBar,
                        includeMinimumFontSize: false,
                        minimumFontSize: sample.minimumFontSize,
                        corruptedToken: sample.corruptedToken
                    ))
                }
                if sample.kind != .defaultInit {
                    out.append(P016Case(
                        kind: .defaultInit,
                        includeHomepage: false,
                        homepageURL: sample.homepageURL,
                        includeSearchEngine: false,
                        searchEngineRaw: sample.searchEngineRaw,
                        includeColorScheme: false,
                        colorSchemeRaw: sample.colorSchemeRaw,
                        includeAlwaysShowTabBar: false,
                        alwaysShowTabBar: sample.alwaysShowTabBar,
                        includeMinimumFontSize: false,
                        minimumFontSize: sample.minimumFontSize,
                        corruptedToken: sample.corruptedToken
                    ))
                }
                return out
            },
            describe: { c in
                "kind=\(c.kind), corrupted=\(c.corruptedToken)"
            },
            head: { sample in
                let defaultSettings = BrowserSettings()
                try ptkAssert(
                    defaultSettings.tabBarLayout == .compact,
                    "BrowserSettings().tabBarLayout expected .compact, got \(defaultSettings.tabBarLayout)"
                )

                if sample.kind == .defaultInit { return }

                let data = try makePartialSettingsJSON(for: sample)
                let decoded = try JSONDecoder().decode(BrowserSettings.self, from: data)

                switch sample.kind {
                case .defaultInit, .emptyJSON, .partialSubset, .corruptedTabBarLayout:
                    try ptkAssert(
                        decoded.tabBarLayout == .compact,
                        "Partial JSON decode (\(sample.kind)) expected tabBarLayout == .compact, got \(decoded.tabBarLayout)"
                    )
                case .explicitSeparate:
                    try ptkAssert(
                        decoded.tabBarLayout == .separate,
                        "Explicit separate JSON expected .separate, got \(decoded.tabBarLayout)"
                    )
                case .explicitCompact:
                    try ptkAssert(
                        decoded.tabBarLayout == .compact,
                        "Explicit compact JSON expected .compact, got \(decoded.tabBarLayout)"
                    )
                }
            },
            prefix: { sample in
                // <commit>~1 (b31e2a2~1) BrowserSettings defaulted tabBarLayout to .separate.
                let preFixDefault = PreFixBrowserSettings_P016()

                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("safarium_ptk_p016_prefix_\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: tmpDir) }
                let persistence = PersistenceManager(baseDirectory: tmpDir)
                persistence.save(preFixDefault, to: SettingsStore.settingsFilename, synchronous: true)
                let roundtripped = persistence.load(PreFixBrowserSettings_P016.self, from: SettingsStore.settingsFilename)

                try ptkAssert(
                    preFixDefault.tabBarLayout == .compact && roundtripped?.tabBarLayout == .compact,
                    "Pre-fix b31e2a2~1 BrowserSettings default/roundtrip tabBarLayout was .\(preFixDefault.tabBarLayout.rawValue) (roundtrip=\(String(describing: roundtripped?.tabBarLayout))), expected .compact"
                )

                let legacyData = try makePartialSettingsJSON(for: sample)
                let decodedViaJSON = try JSONDecoder().decode(PreFixBrowserSettings_P016.self, from: legacyData)
                try legacyData.write(to: persistence.fileURL(named: "legacy_settings.json"), options: .atomic)
                let decodedViaPersistence = persistence.load(PreFixBrowserSettings_P016.self, from: "legacy_settings.json")

                switch sample.kind {
                case .defaultInit, .emptyJSON, .partialSubset, .corruptedTabBarLayout:
                    try ptkAssert(
                        decodedViaJSON.tabBarLayout == .compact && decodedViaPersistence?.tabBarLayout == .compact,
                        "Pre-fix b31e2a2~1 partial JSON decode (\(sample.kind)) produced tabBarLayout=.\(decodedViaJSON.tabBarLayout.rawValue), expected .compact"
                    )
                case .explicitSeparate:
                    try ptkAssert(
                        decodedViaJSON.tabBarLayout == .separate,
                        "Explicit separate JSON expected .separate"
                    )
                case .explicitCompact:
                    try ptkAssert(
                        decodedViaJSON.tabBarLayout == .compact,
                        "Explicit compact JSON expected .compact"
                    )
                }
            }
        )
    }

    private static func makePartialSettingsJSON(for sample: P016Case) throws -> Data {
        if sample.kind == .emptyJSON {
            return Data("{}".utf8)
        }
        var dict: [String: Any] = [:]
        if sample.includeHomepage { dict["homepageURL"] = sample.homepageURL }
        if sample.includeSearchEngine { dict["searchEngine"] = sample.searchEngineRaw }
        if sample.includeColorScheme { dict["colorScheme"] = sample.colorSchemeRaw }
        if sample.includeAlwaysShowTabBar { dict["alwaysShowTabBar"] = sample.alwaysShowTabBar }
        if sample.includeMinimumFontSize { dict["minimumFontSize"] = sample.minimumFontSize }

        switch sample.kind {
        case .defaultInit, .emptyJSON, .partialSubset:
            break
        case .corruptedTabBarLayout:
            dict["tabBarLayout"] = sample.corruptedToken
        case .explicitSeparate:
            dict["tabBarLayout"] = TabBarLayoutStyle.separate.rawValue
        case .explicitCompact:
            dict["tabBarLayout"] = TabBarLayoutStyle.compact.rawValue
        }
        return try JSONSerialization.data(withJSONObject: dict, options: [])
    }

    private static func resolvedAlpha(of color: Color, colorScheme: ColorScheme) -> Double {
        let _ = NSApplication.shared
        let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        var alpha = -1.0
        let resolve = {
            if let c = NSColor(color).usingColorSpace(.sRGB) {
                alpha = Double(c.alphaComponent)
            }
        }
        if let appearance {
            appearance.performAsCurrentDrawingAppearance(resolve)
        } else {
            resolve()
        }
        return alpha
    }

    private static func renderPixel<V: View>(
        of view: V,
        size: CGSize,
        colorScheme: ColorScheme,
        controlActiveState: ControlActiveState,
        samplePoint: CGPoint
    ) -> RGBPixel? {
        let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        let wrapped = view
            .environment(\.colorScheme, colorScheme)
            .environment(\.controlActiveState, controlActiveState)
            .frame(width: size.width, height: size.height)

        var cgImage: CGImage?
        let renderBlock = {
            let renderer = ImageRenderer(content: wrapped)
            renderer.scale = 1.0
            renderer.proposedSize = ProposedViewSize(size)
            cgImage = renderer.cgImage
        }
        if let appearance {
            appearance.performAsCurrentDrawingAppearance(renderBlock)
        } else {
            renderBlock()
        }
        guard let cg = cgImage else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        let px = max(0, min(rep.pixelsWide - 1, Int(samplePoint.x)))
        let py = max(0, min(rep.pixelsHigh - 1, Int(samplePoint.y)))
        guard let c = rep.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { return nil }
        return RGBPixel(
            r: Double(c.redComponent),
            g: Double(c.greenComponent),
            b: Double(c.blueComponent),
            a: Double(c.alphaComponent)
        )
    }

    private static func assertSelectionHighlightInvariant(
        activePixel: RGBPixel,
        inactivePixel: RGBPixel,
        context: String
    ) throws {
        let diff = activePixel.distance(to: inactivePixel)
        try ptkAssert(
            diff > 0.08,
            "\(context): active vs inactive selection highlight must differ (diff=\(diff), active=\(activePixel), inactive=\(inactivePixel))"
        )
        try ptkAssert(
            inactivePixel.chroma < 0.08 && inactivePixel.blueExcess < 0.05,
            "\(context): inactive selection highlight must be neutral without harsh accent blue (chroma=\(inactivePixel.chroma), blueExcess=\(inactivePixel.blueExcess), inactive=\(inactivePixel))"
        )
    }
}
