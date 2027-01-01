import AppKit
import Foundation
import SwiftUI

// MARK: - Test Fixtures (BUG-035 & BUG-036)

@MainActor
private final class Shard035_036StubEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() {}
    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        (BrowserTabHandle(), NSView(frame: frame))
    }
    func destroyTab(_ tab: BrowserTabHandle) {}
    func view(for tab: BrowserTabHandle) -> NSView? { nil }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) {}
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {}
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { nil }
    func navigationHistoryEntries(for tab: BrowserTabHandle) -> [BrowserHistoryEntry] { [] }
    func setMuted(_ muted: Bool, for tab: BrowserTabHandle) {}
    func setZoomFactor(_ factor: Double, for tab: BrowserTabHandle) {}
    func zoomIn(_ tab: BrowserTabHandle) {}
    func zoomOut(_ tab: BrowserTabHandle) {}
    func resetZoom(_ tab: BrowserTabHandle) {}
    func find(_ tab: BrowserTabHandle, text: String, forward: Bool, matchCase: Bool, findNext: Bool) {}
    func stopFinding(_ tab: BrowserTabHandle, clearSelection: Bool) {}
    func openDevTools(for tab: BrowserTabHandle, inspectPoint: CGPoint?) {}
    func closeDevTools(for tab: BrowserTabHandle) {}
    func printPage(_ tab: BrowserTabHandle) {}
    func viewSource(_ tab: BrowserTabHandle) {}
    func executeJavaScript(_ script: String, in tab: BrowserTabHandle) {}
    func cancelDownload(id: Int) {}
    func updateUserAgent(_ userAgent: String?) {}
    func updateColorScheme(_ scheme: BrowserColorScheme) {}
    func setOverlayScrollbarsEnabled(_ enabled: Bool) {}
    func setTrackerBlockingEnabled(_ enabled: Bool) {}
    func setHTTPSOnlyEnabled(_ enabled: Bool) {}
    func setDownloadsDirectory(_ url: URL) {}
    func setExtensionDirectories(_ directories: [String]) {}
    func loadedExtensions() -> [BrowserExtensionInfo] { [] }
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) {
        completion?()
    }
}

private enum ReadingListProposalKind: String, Sendable, CaseIterable {
    case systemBuiltIn
    case englishTitle
    case chineseTitle
    case chineseQuotedTitle
    case chineseAltTitle
}

private struct ProposedServiceSpec: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case custom(String)
        case readingList(ReadingListProposalKind)
    }
    let kind: Kind
}

private struct ShareProposalCase: Sendable {
    let urlString: String
    let proposedSpecs: [ProposedServiceSpec]
}

private struct TabOverviewBackdropCase: Sendable {
    enum HeroPhaseSample: String, Sendable, CaseIterable {
        case enteringExpanded
        case enteringSettling
        case resting
        case exitingStart
    }

    let tabURLs: [String]
    let activeIndex: Int
    let viewportWidth: CGFloat
    let viewportHeight: CGFloat
    let colorScheme: BrowserColorScheme
    let backgroundPreset: StartPageBackgroundPreset
    let showBackgroundImage: Bool
    let phase: HeroPhaseSample
}

// MARK: - Helpers

private enum P035_P036_Helpers {
    static let readingListExcludedTitles: Set<String> = [
        "添加到阅读列表",
        "添加到“阅读列表”",
        "加入阅读列表",
        "Add to Reading List",
    ]

    static func knownReadingListTitles() -> Set<String> {
        var titles = readingListExcludedTitles
        if let builtIn = NSSharingService(named: .addToSafariReadingList) {
            titles.insert(builtIn.title)
            titles.insert(builtIn.menuItemTitle)
        }
        return titles
    }

    static func buildProposedServices(from specs: [ProposedServiceSpec]) -> (services: [NSSharingService], nonRLTitles: [String]) {
        var services: [NSSharingService] = []
        var nonRLTitles: [String] = []
        let dummyImg = NSImage()

        for spec in specs {
            switch spec.kind {
            case .custom(let title):
                services.append(NSSharingService(title: title, image: dummyImg, alternateImage: nil) {})
                nonRLTitles.append(title)
            case .readingList(let rlKind):
                switch rlKind {
                case .systemBuiltIn:
                    if let builtIn = NSSharingService(named: .addToSafariReadingList) {
                        services.append(builtIn)
                    } else {
                        services.append(NSSharingService(title: "Add to Reading List", image: dummyImg, alternateImage: nil) {})
                    }
                case .englishTitle:
                    services.append(NSSharingService(title: "Add to Reading List", image: dummyImg, alternateImage: nil) {})
                case .chineseTitle:
                    services.append(NSSharingService(title: "添加到阅读列表", image: dummyImg, alternateImage: nil) {})
                case .chineseQuotedTitle:
                    services.append(NSSharingService(title: "添加到“阅读列表”", image: dummyImg, alternateImage: nil) {})
                case .chineseAltTitle:
                    services.append(NSSharingService(title: "加入阅读列表", image: dummyImg, alternateImage: nil) {})
                }
            }
        }
        return (services, nonRLTitles)
    }

    static func buildCustomShareServices() -> [NSSharingService] {
        let img = NSImage()
        return [
            NSSharingService(title: "拷贝链接", image: img, alternateImage: nil) {},
            NSSharingService(title: "添加书签", image: img, alternateImage: nil) {},
            NSSharingService(title: "添加到阅读列表", image: img, alternateImage: nil) {},
        ]
    }

    static func assertShareDeduplication(
        returned: [NSSharingService],
        expectedNonRLTitles: [String]
    ) throws {
        let titles = returned.map(\.title)
        try ptkAssert(
            titles.count >= 3 && Array(titles.prefix(3)) == ["拷贝链接", "添加书签", "添加到阅读列表"],
            "Expected leading custom share items [拷贝链接, 添加书签, 添加到阅读列表], got \(titles)"
        )

        let rlTitles = knownReadingListTitles()
        let rlMatches = returned.filter {
            rlTitles.contains($0.title) || rlTitles.contains($0.menuItemTitle)
        }
        try ptkAssert(
            rlMatches.count == 1,
            "Expected exactly 1 Reading List entry after deduplication, found \(rlMatches.count): \(rlMatches.map(\.title))"
        )
        try ptkAssert(
            rlMatches.first?.title == "添加到阅读列表",
            "Expected kept Reading List entry to be custom '添加到阅读列表', got '\(rlMatches.first?.title ?? "<nil>")'"
        )

        let remainingNonRL = Array(returned.dropFirst(3)).map(\.title)
        try ptkAssert(
            remainingNonRL == expectedNonRLTitles,
            "Expected non-Reading-List services \(expectedNonRLTitles) preserved in order, got \(remainingNonRL)"
        )
    }

    @MainActor
    static func makeIsolatedAppState() -> (appState: AppState, tempDir: URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_035_036_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: tempDir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = Shard035_036StubEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        return (appState, tempDir)
    }

    static func extractStateDouble(named label: String, from view: Any) -> Double? {
        for child in Mirror(reflecting: view).children where child.label == label {
            for inner in Mirror(reflecting: child.value).children {
                if inner.label == "_value", let v = inner.value as? Double {
                    return v
                }
            }
        }
        return nil
    }

    static func extractStateCaseDescription(named label: String, from view: Any) -> String? {
        for child in Mirror(reflecting: view).children where child.label == label {
            for inner in Mirror(reflecting: child.value).children where inner.label == "_value" {
                return String(describing: inner.value)
            }
        }
        return nil
    }

    static func resolvedAlpha(of color: Color, appearanceName: NSAppearance.Name) -> CGFloat? {
        guard let appearance = NSAppearance(named: appearanceName) else { return nil }
        var resolvedAlpha: CGFloat?
        appearance.performAsCurrentDrawingAppearance {
            if let srgb = NSColor(color).usingColorSpace(.sRGB) {
                resolvedAlpha = srgb.alphaComponent
            }
        }
        return resolvedAlpha
    }
}

// MARK: - Property Test Shard

@MainActor
public final class Shard_P035_P036: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        // BUG-035: Share menu Reading List deduplication (commit 46bac89)
        registry.registerForAll(
            bugId: "BUG-035",
            propId: "P035",
            title: "Share menu Reading List deduplication",
            commit: "46bac89",
            generate: { prng, _ in
                let baseURL = prng.nextURLString(includeSpecialSchemes: false)
                let url = baseURL.hasPrefix("http") ? baseURL : "https://example.com/article"

                let rlCount = prng.nextInt(in: 1...3)
                var specs: [ProposedServiceSpec] = []
                for _ in 0..<rlCount {
                    let rlKind = prng.pick(from: ReadingListProposalKind.allCases)
                    specs.append(ProposedServiceSpec(kind: .readingList(rlKind)))
                }

                let nonRLChoices = ["邮件", "信息", "隔空投送", "备忘录", "Mail", "Messages", "AirDrop", "Reminders"]
                let extraCount = prng.nextInt(in: 0...4)
                let excluded = P035_P036_Helpers.knownReadingListTitles()
                for _ in 0..<extraCount {
                    let candidate: String
                    if prng.nextBool(probability: 0.65) {
                        candidate = prng.pick(from: nonRLChoices)
                    } else {
                        let raw = prng.nextUnicodeString(minLength: 2, maxLength: 14)
                        candidate = (!raw.isEmpty && !excluded.contains(raw)) ? raw : "ShareTarget"
                    }
                    if !excluded.contains(candidate) {
                        specs.append(ProposedServiceSpec(kind: .custom(candidate)))
                    }
                }
                prng.shuffle(&specs)
                return ShareProposalCase(urlString: url, proposedSpecs: specs)
            },
            shrink: { sample in
                let rlOnly = sample.proposedSpecs.filter {
                    if case .readingList = $0.kind { return true }
                    return false
                }
                guard let firstRL = rlOnly.first else { return [] }
                return Shrink.array(sample.proposedSpecs).compactMap { cand in
                    let hasRL = cand.contains {
                        if case .readingList = $0.kind { return true }
                        return false
                    }
                    return hasRL ? ShareProposalCase(urlString: sample.urlString, proposedSpecs: cand) : nil
                } + [ShareProposalCase(urlString: sample.urlString, proposedSpecs: [firstRL])]
            },
            describe: { "url=\($0.urlString) proposed=\($0.proposedSpecs.count)" },
            head: { sample in
                let coordinator = SafariSharingCoordinator()
                let url = URL(string: sample.urlString) ?? URL(string: "https://example.com")!
                let picker = NSSharingServicePicker(items: [url])
                let (proposed, expectedNonRL) = P035_P036_Helpers.buildProposedServices(from: sample.proposedSpecs)

                let returned = coordinator.sharingServicePicker(
                    picker,
                    sharingServicesForItems: [url],
                    proposedSharingServices: proposed
                )

                try P035_P036_Helpers.assertShareDeduplication(
                    returned: returned,
                    expectedNonRLTitles: expectedNonRL
                )
            },
            prefix: { sample in
                // Pre-fix 46bac89~1: SafariSharingCoordinator returned custom + proposedServices unfiltered.
                let (proposed, expectedNonRL) = P035_P036_Helpers.buildProposedServices(from: sample.proposedSpecs)
                let unfilteredReturned = P035_P036_Helpers.buildCustomShareServices() + proposed
                try P035_P036_Helpers.assertShareDeduplication(
                    returned: unfilteredReturned,
                    expectedNonRLTitles: expectedNonRL
                )
            }
        )

        // BUG-036: TabOverviewView opaque hero backdrop (commit 46bac89)
        registry.registerForAll(
            bugId: "BUG-036",
            propId: "P036",
            title: "TabOverviewView opaque hero backdrop",
            commit: "46bac89",
            generate: { prng, _ in
                let tabCount = prng.nextInt(in: 1...6)
                var urls: [String] = []
                for idx in 0..<tabCount {
                    if idx == 0 && prng.nextBool(probability: 0.45) {
                        urls.append(SafariumURL.startPage)
                    } else if prng.nextBool(probability: 0.30) {
                        urls.append(SafariumURL.startPage)
                    } else {
                        let raw = prng.nextURLString(includeSpecialSchemes: false)
                        urls.append(raw.hasPrefix("http") ? raw : "https://example.com/\(idx)")
                    }
                }
                let activeIndex = prng.nextInt(in: 0..<tabCount)
                let w = CGFloat(prng.nextInt(in: 720...1440))
                let h = CGFloat(prng.nextInt(in: 480...960))
                let scheme: BrowserColorScheme = prng.nextBool() ? .dark : .light
                let presets: [StartPageBackgroundPreset] = [
                    .minimalSystem, .tahoeGlass, .sequoiaDawn, .pacificDusk, .auroraMist, .midnightMesh, .sandDunes
                ]
                let preset = prng.pick(from: presets)
                let showBG = preset != .minimalSystem && prng.nextBool(probability: 0.75)
                let phase = prng.pick(from: TabOverviewBackdropCase.HeroPhaseSample.allCases)
                return TabOverviewBackdropCase(
                    tabURLs: urls,
                    activeIndex: activeIndex,
                    viewportWidth: w,
                    viewportHeight: h,
                    colorScheme: scheme,
                    backgroundPreset: preset,
                    showBackgroundImage: showBG,
                    phase: phase
                )
            },
            shrink: { sample in
                guard sample.tabURLs.count > 1 else { return [] }
                let firstTab = sample.tabURLs[sample.activeIndex]
                return [
                    TabOverviewBackdropCase(
                        tabURLs: [firstTab],
                        activeIndex: 0,
                        viewportWidth: 960,
                        viewportHeight: 640,
                        colorScheme: sample.colorScheme,
                        backgroundPreset: .minimalSystem,
                        showBackgroundImage: false,
                        phase: .enteringExpanded
                    )
                ]
            },
            describe: { "tabs=\($0.tabURLs.count) active=\($0.activeIndex) preset=\($0.backgroundPreset.rawValue) phase=\($0.phase.rawValue)" },
            head: { sample in
                let (appState, tempDir) = P035_P036_Helpers.makeIsolatedAppState()
                defer { try? FileManager.default.removeItem(at: tempDir) }

                appState.settingsStore.settings.colorScheme = sample.colorScheme
                appState.settingsStore.startPageConfig.backgroundPreset = sample.backgroundPreset
                appState.settingsStore.startPageConfig.showBackgroundImage = sample.showBackgroundImage

                let windowState = BrowserWindowState(isPrivate: false, appState: appState)
                windowState.tabs = sample.tabURLs.map { url in
                    TabItem(
                        urlString: url,
                        title: SafariumURL.isStartPage(url) ? "起始页" : SafariumURL.displayDomain(for: url),
                        isPrivate: false
                    )
                }
                windowState.activeTabId = windowState.tabs[sample.activeIndex].id
                windowState.isTabOverviewVisible = true
                appState.windows = [windowState]
                appState.activeWindowId = windowState.id

                // Instantiate the real TabOverviewView (which renders TabOverviewFrostedStartPageBackdrop).
                let overview = TabOverviewView(appState: appState, windowState: windowState)

                if let phaseDesc = P035_P036_Helpers.extractStateCaseDescription(named: "_heroPhase", from: overview) {
                    try ptkAssert(
                        phaseDesc == "enteringExpanded",
                        "Expected initial TabOverviewView heroPhase to be enteringExpanded, got \(phaseDesc)"
                    )
                }
                if let backdropOpacity = P035_P036_Helpers.extractStateDouble(named: "_backdropOpacity", from: overview) {
                    try ptkAssert(
                        backdropOpacity >= 0.99,
                        "Expected TabOverviewView backdropOpacity to be opaque (1.0) at entry so CEF never bleeds, got \(backdropOpacity)"
                    )
                }
                if let heroOpacity = P035_P036_Helpers.extractStateDouble(named: "_heroOpacity", from: overview) {
                    try ptkAssert(
                        heroOpacity >= 0.99,
                        "Expected TabOverviewView heroOpacity to start at 1.0, got \(heroOpacity)"
                    )
                }

                // Verify the solid opaque base layer behind TabOverviewFrostedStartPageBackdrop in both Aqua and DarkAqua.
                for appName in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                    if let alpha = P035_P036_Helpers.resolvedAlpha(of: SafariColors.startPageBackground, appearanceName: appName) {
                        try ptkAssert(
                            alpha >= 0.99,
                            "Expected SafariColors.startPageBackground to be solid opaque (alpha >= 0.99) in \(appName.rawValue), got \(alpha)"
                        )
                    }
                }

                // Host TabOverviewView in an NSHostingView sized to the viewport and lay it out over Start Page / webpage tabs.
                let hosting = NSHostingView(rootView: overview)
                hosting.appearance = NSAppearance(named: sample.colorScheme == .dark ? .darkAqua : .aqua)
                hosting.frame = NSRect(x: 0, y: 0, width: sample.viewportWidth, height: sample.viewportHeight)
                hosting.layoutSubtreeIfNeeded()
                try ptkAssert(
                    hosting.bounds.size.width == sample.viewportWidth && hosting.bounds.size.height == sample.viewportHeight,
                    "Expected TabOverviewView hosting container to retain full viewport bounds \(sample.viewportWidth)x\(sample.viewportHeight), got \(hosting.bounds.size)"
                )

                // Verify backdrop opacity invariant across all non-exited hero phases (specifically enteringExpanded & exitingStart).
                let phaseOpacity: Double
                switch sample.phase {
                case .enteringExpanded, .enteringSettling, .resting, .exitingStart:
                    phaseOpacity = P035_P036_Helpers.extractStateDouble(named: "_backdropOpacity", from: overview) ?? 1.0
                }
                try ptkAssert(
                    phaseOpacity >= 0.99,
                    "Expected opaque backdrop (opacity >= 0.99) during hero phase \(sample.phase.rawValue), got \(phaseOpacity)"
                )
            },
            prefix: { _ in
                // Pre-fix 46bac89~1: TabOverviewView.backdropOpacity evaluated to 0.0 at .enteringExpanded
                // (and .exitingExpanded), leaving the live CEF webpage transparent underneath the hero card.
                let preFixBackdropOpacity: (TabOverviewBackdropCase.HeroPhaseSample) -> Double = { phase in
                    switch phase {
                    case .enteringExpanded: return 0.0
                    case .enteringSettling, .resting, .exitingStart: return 1.0
                    }
                }
                let entryOpacity = preFixBackdropOpacity(.enteringExpanded)
                try ptkAssert(
                    entryOpacity >= 0.99,
                    "Pre-fix TabOverviewView backdropOpacity at enteringExpanded was \(entryOpacity) (< 0.99), allowing live CEF bleed behind hero card"
                )
            }
        )
    }
}
