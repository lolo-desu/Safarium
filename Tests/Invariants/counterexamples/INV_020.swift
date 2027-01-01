import AppKit
import Foundation
import SwiftUI

// MARK: - Private Helpers (Scoped to INV_020)

@MainActor
private final class INV020MockEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(
        engineName: "MockINV020",
        chromiumVersion: "159.0",
        cefVersion: "0",
        isGPUAccelerated: true,
        isSmoothScroll200HzEnabled: true,
        isChromeRuntime: true
    )
    private var views: [BrowserTabHandle: NSView] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws {}
    func shutdown() { views.removeAll() }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        views[handle] = view
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) { views.removeValue(forKey: tab) }
    func view(for tab: BrowserTabHandle) -> NSView? { views[tab] }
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
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) {
        completion(nil)
    }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        completion(nil)
    }
}

private enum INV020Repo {
    static func resolveRoot(from filePath: StaticString = #filePath) -> URL? {
        let fm = FileManager.default
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            let url = URL(fileURLWithPath: envRoot, isDirectory: true)
            if fm.fileExists(atPath: url.appendingPathComponent("Sources/Safarium/Models/SettingsStore.swift").path) {
                return url
            }
        }
        var cur = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent("Sources/Safarium/Models/SettingsStore.swift").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        if fm.fileExists(atPath: cwd.appendingPathComponent("Sources/Safarium/Models/SettingsStore.swift").path) {
            return cwd
        }
        return nil
    }
}

@MainActor
private struct INV020Env {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: INV020MockEngine
    let appState: AppState
    let windowState: BrowserWindowState

    static func make(tag: String) -> INV020Env {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_inv020_\(tag)_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let persistence = PersistenceManager(baseDirectory: dir)
        let settingsStore = SettingsStore(persistence: persistence)
        let engine = INV020MockEngine()
        let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let windowState = BrowserWindowState(appState: appState)
        return INV020Env(
            tempDir: dir,
            persistence: persistence,
            settingsStore: settingsStore,
            engine: engine,
            appState: appState,
            windowState: windowState
        )
    }

    func cleanup() {
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

private enum INV020RenderHelper {
    static func writeSolidWallpaperPNG(rgbHex: UInt32, to url: URL, size: Int = 64) -> Bool {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: size * 4,
            bitsPerPixel: 32
        ) else {
            return false
        }
        let r = UInt8((rgbHex >> 16) & 0xFF)
        let g = UInt8((rgbHex >> 8) & 0xFF)
        let b = UInt8(rgbHex & 0xFF)
        if let ptr = rep.bitmapData {
            for idx in stride(from: 0, to: size * size * 4, by: 4) {
                ptr[idx] = r
                ptr[idx + 1] = g
                ptr[idx + 2] = b
                ptr[idx + 3] = 255
            }
        }
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    @MainActor
    static func makeOffscreenWindow(width: CGFloat, height: CGFloat, appearanceName: NSAppearance.Name) -> NSWindow {
        _ = NSApplication.shared
        let win = NSWindow(
            contentRect: NSRect(x: -16000, y: -16000, width: width, height: height),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.appearance = NSAppearance(named: appearanceName)
        return win
    }

    @MainActor
    static func pump(_ win: NSWindow, _ view: NSView, seconds: TimeInterval = 0.025) {
        win.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        win.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
    }

    @MainActor
    static func renderCGImage<V: View>(
        _ view: V,
        width: CGFloat,
        height: CGFloat,
        swiftUIScheme: ColorScheme,
        drawingAppearance: NSAppearance.Name
    ) -> CGImage? {
        let size = CGSize(width: width, height: height)
        let wrapped = view
            .environment(\.colorScheme, swiftUIScheme)
            .frame(width: size.width, height: size.height)
        let appearance = NSAppearance(named: drawingAppearance)
        var cg: CGImage?
        let block = {
            let renderer = ImageRenderer(content: wrapped)
            renderer.scale = 1.0
            renderer.proposedSize = ProposedViewSize(size)
            cg = renderer.cgImage
        }
        if let appearance {
            appearance.performAsCurrentDrawingAppearance(block)
        } else {
            block()
        }
        return cg
    }

    static func sampleOpaqueLuminanceStats(
        in cgImage: CGImage,
        rect: CGRect,
        minAlpha: Double = 0.25
    ) -> (count: Int, meanLum: Double) {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return (0, 0) }
        let bytesPerRow = w * 4
        var rgba = [UInt8](repeating: 0, count: h * bytesPerRow)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (0, 0)
        }
        ctx.interpolationQuality = .none
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let x0 = max(0, Int(floor(rect.minX)))
        let x1 = min(w, Int(ceil(rect.maxX)))
        let y0 = max(0, Int(floor(rect.minY)))
        let y1 = min(h, Int(ceil(rect.maxY)))
        guard x0 < x1, y0 < y1 else { return (0, 0) }

        var sum = 0.0
        var count = 0
        for y in y0..<y1 {
            for x in x0..<x1 {
                let i = (y * w + x) * 4
                let a = Double(rgba[i + 3]) / 255.0
                guard a >= minAlpha else { continue }
                let r = min(1.0, (Double(rgba[i]) / 255.0) / a)
                let g = min(1.0, (Double(rgba[i + 1]) / 255.0) / a)
                let b = min(1.0, (Double(rgba[i + 2]) / 255.0) / a)
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                sum += lum
                count += 1
            }
        }
        return (count, count > 0 ? sum / Double(count) : 0.0)
    }

    static func sampleCenterLuminance(of cgImage: CGImage) -> Double? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let cx = max(0, min(rep.pixelsWide - 1, rep.pixelsWide / 2))
        let cy = max(0, min(rep.pixelsHigh - 1, rep.pixelsHigh / 2))
        guard let c = rep.colorAt(x: cx, y: cy)?.usingColorSpace(.sRGB) else { return nil }
        return 0.299 * Double(c.redComponent) + 0.587 * Double(c.greenComponent) + 0.114 * Double(c.blueComponent)
    }
}

@MainActor
private enum INV020Verifier {
    static func verifyAll(prng: inout SplitMix64) throws -> String {
        guard let root = INV020Repo.resolveRoot() else {
            try ptkFail("Unable to resolve Safarium repository root")
        }

        let prevAppAppearance = NSApp?.appearance
        defer { NSApp?.appearance = prevAppAppearance }

        var witnesses: [String] = []

        // -----------------------------------------------------------------
        // (a) SafariSearchSuggestionsOverlay outside toolbar's .environment(\.colorScheme, effectiveToolbarColorScheme)
        // -----------------------------------------------------------------
        do {
            let env = INV020Env.make(tag: "suggestions")
            defer { env.cleanup() }

            let brightPNG = env.tempDir.appendingPathComponent("bright_0xF2F4F8.png")
            defer { StartPageBackgroundLuminance.invalidateCache(forPath: brightPNG.path) }
            try ptkAssert(INV020RenderHelper.writeSolidWallpaperPNG(rgbHex: 0xF2F4F8, to: brightPNG), "Failed to write bright wallpaper PNG")

            _ = NSApplication.shared
            NSApp?.appearance = NSAppearance(named: .darkAqua)
            env.settingsStore.settings.colorScheme = .system
            env.settingsStore.startPageConfig = StartPageConfig(
                backgroundPreset: .customImage,
                customBackgroundImagePath: brightPNG.path,
                showBackgroundImage: true
            )
            env.settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: .dark)
            try ptkAssert(
                env.settingsStore.adaptiveBackgroundColorScheme == .light,
                "Precondition failed: bright 0xF2F4F8 wallpaper must force .light adaptiveBackgroundColorScheme"
            )

            env.windowState.tabs = [TabItem(urlString: SafariumURL.startPage, title: "起始页")]
            env.windowState.activeTabId = env.windowState.tabs.first?.id
            env.windowState.isTabOverviewVisible = false
            env.windowState.addressBarAnchorRect = CGRect(x: 244, y: 8, width: 512, height: 36)
            env.windowState.isAddressBarFocused = true
            env.windowState.addressBarDraftText = "safarium"
            env.windowState.selectedSuggestionIndex = -1
            env.windowState.liveSearchSuggestions = [
                AddressBarSuggestion(
                    kind: .search,
                    title: "safarium adaptive contrast",
                    subtitle: "https://safarium.example.com",
                    urlString: "https://safarium.example.com",
                    systemImage: "magnifyingglass",
                    sectionTitle: "谷歌建议"
                ),
                AddressBarSuggestion(
                    kind: .search,
                    title: "safarium wallpaper",
                    subtitle: "",
                    urlString: "https://docs.example.com",
                    systemImage: "magnifyingglass",
                    sectionTitle: "谷歌建议"
                ),
            ]

            var mountedDropdownRect: CGRect = .zero
            let win = INV020RenderHelper.makeOffscreenWindow(width: 1000, height: 560, appearanceName: .darkAqua)
            defer {
                win.contentView = nil
                win.close()
            }
            let rootView = SafariRootWindowView(appState: env.appState, windowState: env.windowState) { rect in
                mountedDropdownRect = rect
            }
            .environment(\.colorScheme, .dark)

            let host = NSHostingView(rootView: rootView)
            host.frame = NSRect(x: 0, y: 0, width: 1000, height: 560)
            win.contentView = host
            INV020RenderHelper.pump(win, host, seconds: 0.03)
            try ptkAssert(
                mountedDropdownRect.width > 10 && mountedDropdownRect.height > 10,
                "Expected SafariSearchSuggestionsOverlay to mount inside SafariRootWindowView, got rect=\(mountedDropdownRect)"
            )

            // Render SafariSearchSuggestionsOverlay under the root (.dark) scheme it actually inherits vs toolbar's (.light) effectiveToolbarColorScheme.
            let cardInterior = CGRect(x: 185, y: 65, width: 630, height: 115)
            let rootRendered = INV020RenderHelper.renderCGImage(
                SafariSearchSuggestionsOverlay(appState: env.appState, windowState: env.windowState),
                width: 1000,
                height: 360,
                swiftUIScheme: .dark,
                drawingAppearance: .darkAqua
            )
            let toolbarMatchedRendered = INV020RenderHelper.renderCGImage(
                SafariSearchSuggestionsOverlay(appState: env.appState, windowState: env.windowState),
                width: 1000,
                height: 360,
                swiftUIScheme: .light,
                drawingAppearance: .aqua
            )

            let wcSrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/Chrome/SafariWindowController.swift"), encoding: .utf8)
            let tbSrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/Chrome/SafariToolbarView.swift"), encoding: .utf8)
            let abSrc = try String(contentsOf: root.appendingPathComponent("Sources/Safarium/Chrome/SafariAddressBarView.swift"), encoding: .utf8)

            let overlayAtRootUnwrapped = wcSrc.contains("SafariSearchSuggestionsOverlay(appState: appState, windowState: windowState, onDropdownFrameChanged: onSuggestionsFrameChanged).zIndex(12)")
                && !wcSrc.contains("SafariSearchSuggestionsOverlay(appState: appState, windowState: windowState, onDropdownFrameChanged: onSuggestionsFrameChanged).zIndex(12).environment(\\.colorScheme")
            let toolbarOverridesScheme = tbSrc.contains(".environment(\\.colorScheme, effectiveToolbarColorScheme)")
            let overlayUsesRawEnvScheme = abSrc.contains("public struct SafariSearchSuggestionsOverlay: View")
                && !abSrc.contains("adaptiveBackgroundColorScheme")

            if overlayAtRootUnwrapped && toolbarOverridesScheme && overlayUsesRawEnvScheme {
                var inkDetail = ""
                if let darkCG = rootRendered, let lightCG = toolbarMatchedRendered {
                    let rootStats = INV020RenderHelper.sampleOpaqueLuminanceStats(in: darkCG, rect: cardInterior)
                    let toolbarStats = INV020RenderHelper.sampleOpaqueLuminanceStats(in: lightCG, rect: cardInterior)
                    if rootStats.count > 0 && toolbarStats.count > 0 {
                        inkDetail = String(
                            format: ", renderedInkLum(rootDark=%.3f[n=%d] vs toolbarLight=%.3f[n=%d])",
                            rootStats.meanLum, rootStats.count, toolbarStats.meanLum, toolbarStats.count
                        )
                    }
                }
                witnesses.append(
                    "suggestions_overlay_scheme_mismatch(adaptive=.light, root=.dark, dropdown=\(NSStringFromRect(mountedDropdownRect))\(inkDetail))"
                )
            }
        }

        // -----------------------------------------------------------------
        // (b) StartPageView privacyInnerFill (M4c) & SafariColors.dyn behavior
        // -----------------------------------------------------------------
        do {
            let env = INV020Env.make(tag: "startpage_dyn")
            defer { env.cleanup() }

            let brightPNG = env.tempDir.appendingPathComponent("bright_sp.png")
            defer { StartPageBackgroundLuminance.invalidateCache(forPath: brightPNG.path) }
            try ptkAssert(INV020RenderHelper.writeSolidWallpaperPNG(rgbHex: 0xF2F4F8, to: brightPNG), "Failed to write StartPage bright PNG")

            env.appState.privacyStats.recordBlock(host: "tracker.example.com", pageHost: "example.com")
            env.settingsStore.settings.colorScheme = .system
            env.settingsStore.startPageConfig = StartPageConfig(
                backgroundPreset: .customImage,
                customBackgroundImagePath: brightPNG.path,
                showBackgroundImage: true
            )
            env.settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: .dark)
            env.windowState.tabs = [TabItem(urlString: SafariumURL.startPage, title: "起始页")]
            env.windowState.activeTabId = env.windowState.tabs.first?.id

            // Mount real StartPageView in an offscreen dark window to exercise M4c privacyInnerFill path.
            let win = INV020RenderHelper.makeOffscreenWindow(width: 960, height: 720, appearanceName: .darkAqua)
            defer {
                win.contentView = nil
                win.close()
            }
            let spHost = NSHostingView(
                rootView: StartPageView(appState: env.appState, windowState: env.windowState)
                    .environment(\.colorScheme, .dark)
            )
            spHost.frame = NSRect(x: 0, y: 0, width: 960, height: 720)
            win.contentView = spHost
            INV020RenderHelper.pump(win, spHost, seconds: 0.025)

            // Probe SafariColors.dyn(0xF2F2F2, 0x000000) (privacyInnerDefaultFill) under mismatched SwiftUI .colorScheme vs AppKit NSAppearance.
            let dynColor = SafariColors.dyn(0xF2F2F2, 0x000000)
            let sampleShape = RoundedRectangle(cornerRadius: 12, style: .continuous).fill(dynColor)
            let cgDarkEnvUnderAqua = INV020RenderHelper.renderCGImage(
                sampleShape,
                width: 60,
                height: 60,
                swiftUIScheme: .dark,
                drawingAppearance: .aqua
            )
            let cgLightEnvUnderDarkAqua = INV020RenderHelper.renderCGImage(
                sampleShape,
                width: 60,
                height: 60,
                swiftUIScheme: .light,
                drawingAppearance: .darkAqua
            )
            if let cg1 = cgDarkEnvUnderAqua, let cg2 = cgLightEnvUnderDarkAqua,
               let lumDarkEnv = INV020RenderHelper.sampleCenterLuminance(of: cg1),
               let lumLightEnv = INV020RenderHelper.sampleCenterLuminance(of: cg2) {
                if lumDarkEnv > 0.5 && lumLightEnv < 0.2 {
                    witnesses.append(
                        String(
                            format: "safari_colors_dyn_follows_nsappearance(envDark+aquaLum=%.3f, envLight+darkAquaLum=%.3f)",
                            lumDarkEnv, lumLightEnv
                        )
                    )
                }
            }
        }

        // -----------------------------------------------------------------
        // (c) SettingsStore.adaptiveBackgroundColorScheme stale on webpage when system appearance changes
        // -----------------------------------------------------------------
        do {
            let env = INV020Env.make(tag: "webpage_stale")
            defer { env.cleanup() }

            _ = NSApplication.shared
            NSApp?.appearance = NSAppearance(named: .aqua)

            let presetPool: [StartPageBackgroundPreset] = [
                .tahoeGlass, .sequoiaDawn, .pacificDusk, .auroraMist, .midnightMesh, .sandDunes,
            ]
            let chosenPreset = prng.pick(from: presetPool)

            env.settingsStore.settings.colorScheme = .system
            env.settingsStore.startPageConfig = StartPageConfig(
                backgroundPreset: chosenPreset,
                showBackgroundImage: true
            )
            env.settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: .light)
            try ptkAssert(
                env.settingsStore.adaptiveBackgroundColorScheme == .light,
                "Precondition failed: expected initial adaptiveBackgroundColorScheme == .light under .aqua"
            )

            // Switch to a webpage tab (StartPageView is NOT in the view hierarchy).
            let handle = env.engine.createTab(initialURL: "https://example.com", isPrivate: false).handle
            env.windowState.tabs = [
                TabItem(engineHandle: handle, urlString: "https://example.com", title: "Example"),
            ]
            env.windowState.activeTabId = env.windowState.tabs.first?.id
            try ptkAssert(env.windowState.activeTab?.isStartPage == false, "Expected active tab to be a webpage")

            let win = INV020RenderHelper.makeOffscreenWindow(width: 980, height: 640, appearanceName: .aqua)
            defer {
                win.contentView = nil
                win.close()
            }
            let host = NSHostingView(
                rootView: AnyView(
                    SafariRootWindowView(appState: env.appState, windowState: env.windowState)
                        .environment(\.colorScheme, .light)
                )
            )
            host.frame = NSRect(x: 0, y: 0, width: 980, height: 640)
            win.contentView = host
            INV020RenderHelper.pump(win, host, seconds: 0.025)

            // System/window appearance transitions from Light (.aqua) to Dark (.darkAqua) while on webpage.
            NSApp?.appearance = NSAppearance(named: .darkAqua)
            win.appearance = NSAppearance(named: .darkAqua)
            host.rootView = AnyView(
                SafariRootWindowView(appState: env.appState, windowState: env.windowState)
                    .environment(\.colorScheme, .dark)
            )
            INV020RenderHelper.pump(win, host, seconds: 0.03)

            let effectiveAppIsDark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            try ptkAssert(effectiveAppIsDark, "Expected NSApp.effectiveAppearance to reflect .darkAqua after transition")

            if env.settingsStore.adaptiveBackgroundColorScheme != .dark {
                witnesses.append(
                    "stale_adaptive_scheme_on_webpage(preset=\(chosenPreset.rawValue), systemNow=.dark, adaptiveBackgroundColorScheme=\(String(describing: env.settingsStore.adaptiveBackgroundColorScheme)))"
                )
            }
        }

        try ptkAssert(
            !witnesses.isEmpty,
            "All INV-020 color-scheme mismatches resolved on HEAD; move INV_020 to Tests/Invariants/proofs/"
        )
        return witnesses.joined(separator: "; ")
    }
}

// MARK: - INV_020_Shard

@MainActor
public final class INV_020_Shard: InvariantShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.registerInvariantCounterexample(
            invId: "INV-020",
            title: "Dark/Light active/inactive contrast & adaptive wallpaper color scheme"
        ) { prng in
            try INV020Verifier.verifyAll(prng: &prng)
        }
    }
}
