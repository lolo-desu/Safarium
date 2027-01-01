// Shard_P065_P066.swift
// Property tests for BUG-065 (P065) and BUG-066 (P066) from commit c52511e.

import AppKit
import Foundation
import SwiftUI

// MARK: - Private Mock Engine & Helpers

@MainActor
private final class P065_P066_MockEngine: BrowserEngineProtocol {
    enum TabVisibilityEvent: Equatable {
        case show(BrowserTabHandle)
        case hide(BrowserTabHandle)
    }

    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities()
    private var views: [BrowserTabHandle: NSView] = [:]
    var visibilityEvents: [TabVisibilityEvent] = []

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
    func showTab(_ tab: BrowserTabHandle) { visibilityEvents.append(.show(tab)) }
    func hideTab(_ tab: BrowserTabHandle) { visibilityEvents.append(.hide(tab)) }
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
    func clearBrowsingData(cache: Bool, cookies: Bool, completion: (@MainActor @Sendable () -> Void)?) { completion?() }
    func fetchURL(_ urlString: String, completion: @escaping @MainActor @Sendable (Data?) -> Void) { completion(nil) }
    func captureSnapshot(_ tab: BrowserTabHandle, completion: @escaping @MainActor @Sendable (NSImage?) -> Void) { completion(nil) }
}

private struct P065RGBAColor {
    let r: UInt8
    let g: UInt8
    let b: UInt8
    let a: UInt8

    init(hex: UInt32, a: UInt8 = 255) {
        self.r = UInt8((hex >> 16) & 0xFF)
        self.g = UInt8((hex >> 8) & 0xFF)
        self.b = UInt8(hex & 0xFF)
        self.a = a
    }

    init(r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    var theoreticalLuminance: Double {
        0.299 * (Double(r) / 255.0) + 0.587 * (Double(g) / 255.0) + 0.114 * (Double(b) / 255.0)
    }
}

private func makeRGBAImage(
    width: Int,
    height: Int,
    pixelProvider: (_ x: Int, _ y: Int) -> P065RGBAColor
) -> NSImage? {
    let w = max(1, width)
    let h = max(1, height)
    let bytesPerRow = w * 4
    var bytes = [UInt8](repeating: 0, count: h * bytesPerRow)
    for y in 0..<h {
        let row = y * bytesPerRow
        for x in 0..<w {
            let c = pixelProvider(x, y)
            let idx = row + x * 4
            let a = Int(c.a)
            bytes[idx] = UInt8((Int(c.r) * a + 127) / 255)
            bytes[idx + 1] = UInt8((Int(c.g) * a + 127) / 255)
            bytes[idx + 2] = UInt8((Int(c.b) * a + 127) / 255)
            bytes[idx + 3] = c.a
        }
    }
    let cs = CGColorSpaceCreateDeviceRGB()
    let info = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let cg = bytes.withUnsafeMutableBytes({ ptr -> CGImage? in
        guard let ctx = CGContext(
            data: ptr.baseAddress,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: cs,
            bitmapInfo: info
        ) else { return nil }
        return ctx.makeImage()
    }) else {
        return nil
    }
    return NSImage(cgImage: cg, size: NSSize(width: w, height: h))
}

private func makeSolidWallpaperImage(width: Int = 32, height: Int = 32, color: P065RGBAColor) -> NSImage? {
    makeRGBAImage(width: width, height: height) { _, _ in color }
}

private func makeVerticalGradientWallpaperImage(
    width: Int = 32,
    height: Int = 32,
    top: P065RGBAColor,
    bottom: P065RGBAColor
) -> NSImage? {
    let denom = max(1, height - 1)
    return makeRGBAImage(width: width, height: height) { _, y in
        let t = Double(y) / Double(denom)
        let lerp: (UInt8, UInt8) -> UInt8 = { a, b in
            UInt8(min(255, max(0, Int((Double(a) * (1.0 - t) + Double(b) * t).rounded()))))
        }
        return P065RGBAColor(
            r: lerp(top.r, bottom.r),
            g: lerp(top.g, bottom.g),
            b: lerp(top.b, bottom.b),
            a: lerp(top.a, bottom.a)
        )
    }
}

private func writeTempPNG(_ image: NSImage, to url: URL) -> Bool {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let png = rep.representation(using: .png, properties: [:]) else { return false }
    do {
        try png.write(to: url, options: .atomic)
        return true
    } catch {
        return false
    }
}

@MainActor
private func makeIsolatedEnvironment(tag: String) -> (appState: AppState, settingsStore: SettingsStore, engine: P065_P066_MockEngine, persistence: PersistenceManager, tempDir: URL) {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("safarium_ptk_\(tag)_\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    let persistence = PersistenceManager(baseDirectory: tempDir)
    let settingsStore = SettingsStore(persistence: persistence)
    let engine = P065_P066_MockEngine()
    let appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
    return (appState, settingsStore, engine, persistence, tempDir)
}

private func extractMirrorCaseName(propertyName: String, from value: Any) -> String? {
    for child in Mirror(reflecting: value).children where child.label == propertyName {
        if let stateMirror = Mirror(reflecting: child.value).children.first(where: { $0.label == "_value" || $0.label == "value" }) {
            return String(describing: stateMirror.value)
        }
        return String(describing: child.value)
    }
    return nil
}

private func extractMirrorDouble(propertyName: String, from value: Any) -> Double? {
    for child in Mirror(reflecting: value).children where child.label == propertyName {
        if let d = child.value as? Double { return d }
        for sub in Mirror(reflecting: child.value).children {
            if let d = sub.value as? Double { return d }
        }
    }
    return nil
}

private enum P066ThumbnailAlignment {
    case topLeading
    case top
}

private func normalizedThumbnailCropRect(
    imageSize: CGSize,
    cardSize: CGSize,
    alignment: P066ThumbnailAlignment
) -> CGRect {
    let iw = max(1.0, imageSize.width)
    let ih = max(1.0, imageSize.height)
    let cw = max(1.0, cardSize.width)
    let ch = max(1.0, cardSize.height)
    let scale = max(cw / iw, ch / ih)
    let scaledW = iw * scale
    let scaledH = ih * scale
    let visibleW = min(1.0, cw / scaledW)
    let visibleH = min(1.0, ch / scaledH)
    let originX: CGFloat
    switch alignment {
    case .topLeading:
        originX = 0.0
    case .top:
        originX = max(0.0, ((scaledW - cw) * 0.5) / scaledW)
    }
    return CGRect(x: originX, y: 0.0, width: visibleW, height: visibleH)
}

// MARK: - Pre-Fix (<commit>~1: c52511e~1) Models

/// Pre-fix `c52511e~1`: SettingsStore lacked `StartPageBackgroundLuminance` and returned system colorScheme.
private func preFixAdaptiveColorScheme(for config: StartPageConfig, systemColorScheme: ColorScheme) -> ColorScheme? {
    guard config.showBackgroundImage, config.backgroundPreset != .minimalSystem else { return nil }
    return systemColorScheme
}

/// Pre-fix `c52511e~1`: TabOverviewView delayed `appState.selectTab` until after the 0.25s/0.29s hero animation.
@MainActor
private final class PreFixHeroExitController {
    let appState: AppState
    let windowState: BrowserWindowState
    private var pendingSelectWork: DispatchWorkItem?

    init(appState: AppState, windowState: BrowserWindowState) {
        self.appState = appState
        self.windowState = windowState
    }

    func selectTabWithHero(targetTabId: UUID) {
        // Pre-fix bug: did NOT call appState.selectTab synchronously; deferred past animation!
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.appState.selectTab(targetTabId, in: self.windowState)
            self.windowState.isTabOverviewVisible = false
        }
        pendingSelectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func cancel() {
        pendingSelectWork?.cancel()
        pendingSelectWork = nil
    }
}

// MARK: - Shard_P065_P066

@MainActor
public final class Shard_P065_P066: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP065(into: registry)
        registerP066(into: registry)
    }

    private static func registerP065(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-065",
            propId: "P065",
            title: "Wallpaper Glass / StartPageBackgroundLuminance classification & adaptive contrast",
            commit: "c52511e",
            trials: 100,
            head: { prng, trial in
                let env = makeIsolatedEnvironment(tag: "p065_\(trial)")
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                try ptkAssert(
                    abs(StartPageBackgroundLuminance.darkThreshold - 0.52) < 1e-9,
                    "Expected StartPageBackgroundLuminance.darkThreshold == 0.52"
                )

                // 1. Canonical dark wallpaper (0x101018) -> lum < 0.52 -> .dark
                let darkHex = P065RGBAColor(hex: 0x101018)
                guard let darkImg = makeSolidWallpaperImage(color: darkHex) else {
                    try ptkFail("Failed to construct 0x101018 NSImage")
                }
                let darkLum = StartPageBackgroundLuminance.perceivedLuminance(for: darkImg)
                try ptkAssert(
                    darkLum >= 0.0 && darkLum < StartPageBackgroundLuminance.darkThreshold,
                    "Expected 0x101018 perceivedLuminance < 0.52, got \(darkLum)"
                )
                try ptkAssert(
                    abs(darkLum - darkHex.theoreticalLuminance) < 0.02,
                    "Expected 0x101018 luminance near \(darkHex.theoreticalLuminance), got \(darkLum)"
                )

                let darkPNG = env.tempDir.appendingPathComponent("dark_\(trial).png")
                defer { StartPageBackgroundLuminance.invalidateCache(forPath: darkPNG.path) }
                try ptkAssert(writeTempPNG(darkImg, to: darkPNG), "Failed to write dark PNG")

                let darkConfig = StartPageConfig(
                    backgroundPreset: .customImage,
                    customBackgroundImagePath: darkPNG.path,
                    showBackgroundImage: true
                )
                for sys: ColorScheme in [.light, .dark] {
                    let adaptive = StartPageBackgroundLuminance.adaptiveColorScheme(for: darkConfig, systemColorScheme: sys)
                    try ptkAssert(
                        adaptive == .dark,
                        "Expected dark 0x101018 wallpaper to force .dark adaptiveColorScheme even under system=\(sys), got \(String(describing: adaptive))"
                    )
                }
                env.settingsStore.settings.colorScheme = .light
                env.settingsStore.startPageConfig = darkConfig
                env.settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: .light)
                try ptkAssert(env.settingsStore.hasActiveStartPageWallpaper, "Expected hasActiveStartPageWallpaper == true for custom dark wallpaper")
                try ptkAssert(env.settingsStore.adaptiveBackgroundColorScheme == .dark, "Expected SettingsStore.adaptiveBackgroundColorScheme == .dark on 0x101018")

                // 2. Canonical bright wallpaper (0xF2F4F8) -> lum >= 0.52 -> .light
                let brightHex = P065RGBAColor(hex: 0xF2F4F8)
                guard let brightImg = makeSolidWallpaperImage(color: brightHex) else {
                    try ptkFail("Failed to construct 0xF2F4F8 NSImage")
                }
                let brightLum = StartPageBackgroundLuminance.perceivedLuminance(for: brightImg)
                try ptkAssert(
                    brightLum >= StartPageBackgroundLuminance.darkThreshold && brightLum <= 1.0,
                    "Expected 0xF2F4F8 perceivedLuminance >= 0.52, got \(brightLum)"
                )
                try ptkAssert(
                    abs(brightLum - brightHex.theoreticalLuminance) < 0.02,
                    "Expected 0xF2F4F8 luminance near \(brightHex.theoreticalLuminance), got \(brightLum)"
                )

                let brightPNG = env.tempDir.appendingPathComponent("bright_\(trial).png")
                defer { StartPageBackgroundLuminance.invalidateCache(forPath: brightPNG.path) }
                try ptkAssert(writeTempPNG(brightImg, to: brightPNG), "Failed to write bright PNG")

                let brightConfig = StartPageConfig(
                    backgroundPreset: .customImage,
                    customBackgroundImagePath: brightPNG.path,
                    showBackgroundImage: true
                )
                for sys: ColorScheme in [.light, .dark] {
                    let adaptive = StartPageBackgroundLuminance.adaptiveColorScheme(for: brightConfig, systemColorScheme: sys)
                    try ptkAssert(
                        adaptive == .light,
                        "Expected bright 0xF2F4F8 wallpaper to force .light adaptiveColorScheme even under system=\(sys), got \(String(describing: adaptive))"
                    )
                }
                env.settingsStore.settings.colorScheme = .dark
                env.settingsStore.startPageConfig = brightConfig
                env.settingsStore.refreshAdaptiveBackgroundColorScheme(systemColorScheme: .dark)
                try ptkAssert(env.settingsStore.hasActiveStartPageWallpaper, "Expected hasActiveStartPageWallpaper == true for custom bright wallpaper")
                try ptkAssert(env.settingsStore.adaptiveBackgroundColorScheme == .light, "Expected SettingsStore.adaptiveBackgroundColorScheme == .light on 0xF2F4F8")

                // 3. Generated arbitrary RGBA solid & gradient images -> lum in 0...1 & exact adaptive contrast
                let dim = prng.nextPickDimension()
                let c1 = P065RGBAColor(
                    r: UInt8(prng.nextInt(in: 0...255)),
                    g: UInt8(prng.nextInt(in: 0...255)),
                    b: UInt8(prng.nextInt(in: 0...255)),
                    a: prng.nextBool(probability: 0.85) ? 255 : UInt8(prng.nextInt(in: 0...255))
                )
                let c2 = P065RGBAColor(
                    r: UInt8(prng.nextInt(in: 0...255)),
                    g: UInt8(prng.nextInt(in: 0...255)),
                    b: UInt8(prng.nextInt(in: 0...255)),
                    a: prng.nextBool(probability: 0.85) ? 255 : UInt8(prng.nextInt(in: 0...255))
                )
                let useGradient = prng.nextBool()
                guard let genImg = useGradient
                    ? makeVerticalGradientWallpaperImage(width: dim.w, height: dim.h, top: c1, bottom: c2)
                    : makeSolidWallpaperImage(width: dim.w, height: dim.h, color: c1)
                else {
                    try ptkFail("Failed to construct generated RGBA image")
                }

                let genLum = StartPageBackgroundLuminance.perceivedLuminance(for: genImg)
                try ptkAssert(
                    genLum.isFinite && genLum >= 0.0 && genLum <= 1.0,
                    "Expected perceivedLuminance in 0...1 for arbitrary RGBA image, got \(genLum)"
                )

                if c1.a == 255 && (!useGradient || c2.a == 255) {
                    let lo = min(c1.theoreticalLuminance, useGradient ? c2.theoreticalLuminance : c1.theoreticalLuminance)
                    let hi = max(c1.theoreticalLuminance, useGradient ? c2.theoreticalLuminance : c1.theoreticalLuminance)
                    try ptkAssert(
                        genLum >= lo - 0.025 && genLum <= hi + 0.025,
                        "Expected opaque luminance \(genLum) within [\(lo), \(hi)]"
                    )
                }

                let genPNG = env.tempDir.appendingPathComponent("gen_\(trial).png")
                defer { StartPageBackgroundLuminance.invalidateCache(forPath: genPNG.path) }
                try ptkAssert(writeTempPNG(genImg, to: genPNG), "Failed to write generated PNG")

                let genConfig = StartPageConfig(
                    backgroundPreset: .customImage,
                    customBackgroundImagePath: genPNG.path,
                    showBackgroundImage: true
                )
                let cachedLum = StartPageBackgroundLuminance.luminance(atPath: genPNG.path)
                try ptkAssert(cachedLum != nil, "Expected luminance(atPath:) to decode generated PNG")
                if let cachedLum {
                    let expectedScheme: ColorScheme = cachedLum < StartPageBackgroundLuminance.darkThreshold ? .dark : .light
                    let sysScheme: ColorScheme = prng.nextBool() ? .light : .dark
                    let actualScheme = StartPageBackgroundLuminance.adaptiveColorScheme(for: genConfig, systemColorScheme: sysScheme)
                    try ptkAssert(
                        actualScheme == expectedScheme,
                        "Expected adaptiveColorScheme == \(expectedScheme) for lum=\(cachedLum), got \(String(describing: actualScheme))"
                    )
                }

                // 4. Minimal/disabled wallpaper defers to nil
                let minimalConfig = StartPageConfig(backgroundPreset: .minimalSystem, showBackgroundImage: true)
                let disabledConfig = StartPageConfig(backgroundPreset: .customImage, customBackgroundImagePath: darkPNG.path, showBackgroundImage: false)
                try ptkAssert(
                    StartPageBackgroundLuminance.adaptiveColorScheme(for: minimalConfig, systemColorScheme: .light) == nil,
                    "Expected minimalSystem preset to return nil adaptiveColorScheme"
                )
                try ptkAssert(
                    StartPageBackgroundLuminance.adaptiveColorScheme(for: disabledConfig, systemColorScheme: .dark) == nil,
                    "Expected showBackgroundImage == false to return nil adaptiveColorScheme"
                )
            },
            prefix: { prng, trial in
                let env = makeIsolatedEnvironment(tag: "p065_prefix_\(trial)")
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                // Pre-fix `c52511e~1`: dark 0x101018 wallpaper in Light mode or bright 0xF2F4F8 in Dark mode
                // returned systemColorScheme instead of luminance-classified contrast scheme.
                let useDarkOnLight = prng.nextBool()
                let color = useDarkOnLight ? P065RGBAColor(hex: 0x101018) : P065RGBAColor(hex: 0xF2F4F8)
                let systemScheme: ColorScheme = useDarkOnLight ? .light : .dark
                let expectedContrast: ColorScheme = useDarkOnLight ? .dark : .light

                guard let img = makeSolidWallpaperImage(color: color) else {
                    try ptkFail("Failed to construct prefix test image")
                }
                let pngURL = env.tempDir.appendingPathComponent("prefix_\(trial).png")
                defer { StartPageBackgroundLuminance.invalidateCache(forPath: pngURL.path) }
                try ptkAssert(writeTempPNG(img, to: pngURL), "Failed to write prefix PNG")

                let cfg = StartPageConfig(
                    backgroundPreset: .customImage,
                    customBackgroundImagePath: pngURL.path,
                    showBackgroundImage: true
                )
                let preFixScheme = preFixAdaptiveColorScheme(for: cfg, systemColorScheme: systemScheme)
                try ptkAssert(
                    preFixScheme == expectedContrast,
                    "Pre-fix (c52511e~1) misclassified wallpaper luminance: returned \(String(describing: preFixScheme)) instead of \(expectedContrast)"
                )
            }
        )
    }

    private static func registerP066(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-066",
            propId: "P066",
            title: "Seamless Hero Zoom immediate selectTab on hero exit & .topLeading thumbnail alignment",
            commit: "c52511e",
            trials: 100,
            head: { prng, trial in
                let env = makeIsolatedEnvironment(tag: "p066_\(trial)")
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let tabCount = trial == 0 ? 3 : prng.nextInt(in: 2...8)
                let initialURL = prng.nextBool() ? SafariumURL.startPage : "https://alpha-\(trial).example.com/"
                let win = env.appState.registerWindow(isPrivate: prng.nextBool(probability: 0.25), initialURL: initialURL)
                defer { env.appState.unregisterWindow(win) }

                for idx in 1..<tabCount {
                    let url = (idx % 3 == 0 && prng.nextBool(probability: 0.4))
                        ? SafariumURL.startPage
                        : "https://tab-\(trial)-\(idx).example.com/page"
                    _ = env.appState.createTab(in: win, urlString: url, select: false)
                }

                let activeIdx = prng.nextInt(in: 0..<win.tabs.count)
                let sourceTab = win.tabs[activeIdx]
                env.appState.selectTab(sourceTab.id, in: win)

                var targetIdx = prng.nextInt(in: 0..<win.tabs.count)
                if targetIdx == activeIdx {
                    targetIdx = (activeIdx + 1) % win.tabs.count
                }
                let targetTab = win.tabs[targetIdx]

                // Populate wide asymmetric thumbnail for .topLeading verification
                let thumbW = trial == 0 ? 400 : prng.nextInt(in: 240...480)
                let thumbH = trial == 0 ? 100 : prng.nextInt(in: 80...180)
                if let thumbImg = makeRGBAImage(width: thumbW, height: thumbH, pixelProvider: { x, _ in
                    x < thumbW / 4 ? P065RGBAColor(hex: 0x00E040) : P065RGBAColor(hex: 0xFF0080)
                }) {
                    env.appState.tabThumbnails[targetTab.id] = thumbImg
                }

                // Enter Tab Overview and host real TabOverviewView
                win.isTabOverviewVisible = true
                if trial < 4 || trial % 25 == 0 {
                    let viewportW = CGFloat(prng.nextInt(in: 720...1440))
                    let viewportH = CGFloat(prng.nextInt(in: 480...960))
                    let overview = TabOverviewView(appState: env.appState, windowState: win)

                    if let phase = extractMirrorCaseName(propertyName: "_heroPhase", from: overview) {
                        try ptkAssert(phase == "enteringExpanded", "Expected initial heroPhase == enteringExpanded, got \(phase)")
                    }
                    if let heroOpacity = extractMirrorDouble(propertyName: "_heroOpacity", from: overview) {
                        try ptkAssert(heroOpacity >= 0.99, "Expected initial heroOpacity == 1.0, got \(heroOpacity)")
                    }
                    if let backdropOpacity = extractMirrorDouble(propertyName: "_backdropOpacity", from: overview) {
                        try ptkAssert(backdropOpacity >= 0.99, "Expected initial backdropOpacity == 1.0, got \(backdropOpacity)")
                    }

                    let hosting = NSHostingView(rootView: overview)
                    hosting.frame = NSRect(x: 0, y: 0, width: viewportW, height: viewportH)
                    hosting.layoutSubtreeIfNeeded()
                    try ptkAssert(
                        hosting.bounds.size == CGSize(width: viewportW, height: viewportH),
                        "Expected TabOverviewView hosting bounds \(viewportW)x\(viewportH), got \(hosting.bounds.size)"
                    )
                }

                // Simulate immediate hero-exit tab selection at t = 0ms (without waiting 290ms)
                env.engine.visibilityEvents.removeAll()
                env.appState.selectTab(targetTab.id, in: win)

                // Must switch activeTabId & engine visibility IMMEDIATELY at 0ms
                try ptkAssert(
                    win.activeTabId == targetTab.id,
                    "Expected activeTabId to switch immediately to target \(targetTab.id) at 0ms, got \(String(describing: win.activeTabId))"
                )
                try ptkAssert(
                    !win.isTabOverviewVisible,
                    "Expected isTabOverviewVisible == false after selectTab"
                )
                if let prevHandle = sourceTab.engineHandle {
                    try ptkAssert(
                        env.engine.visibilityEvents.contains(.hide(prevHandle)),
                        "Expected immediate hideTab on previous active tab handle at 0ms"
                    )
                }
                if let nextHandle = targetTab.engineHandle, !targetTab.isStartPage {
                    try ptkAssert(
                        env.engine.visibilityEvents.contains(.show(nextHandle)),
                        "Expected immediate showTab on target tab handle at 0ms"
                    )
                    if let prevHandle = sourceTab.engineHandle,
                       let hideIdx = env.engine.visibilityEvents.firstIndex(of: .hide(prevHandle)),
                       let showIdx = env.engine.visibilityEvents.firstIndex(of: .show(nextHandle)) {
                        try ptkAssert(hideIdx < showIdx, "Expected previous tab hide before target tab show")
                    }
                }

                // Verify .topLeading alignment preserves leading-top origin (0, 0) on aspectRatio(.fill) crop
                let cardW = CGFloat(prng.nextInt(in: 220...340))
                let cardH = round(cardW / 1.52)
                let crop = normalizedThumbnailCropRect(
                    imageSize: CGSize(width: thumbW, height: thumbH),
                    cardSize: CGSize(width: cardW, height: cardH),
                    alignment: .topLeading
                )
                try ptkAssert(
                    crop.origin.x == 0.0 && crop.origin.y == 0.0,
                    "Expected .topLeading thumbnail crop origin at (0, 0), got \(crop.origin)"
                )
            },
            prefix: { prng, trial in
                let env = makeIsolatedEnvironment(tag: "p066_prefix_\(trial)")
                defer {
                    env.persistence.flushSync()
                    try? FileManager.default.removeItem(at: env.tempDir)
                }

                let win = env.appState.registerWindow(isPrivate: false, initialURL: "https://old-\(trial).example.com")
                defer { env.appState.unregisterWindow(win) }
                guard let oldTab = win.activeTab,
                      let targetTab = env.appState.createTab(in: win, urlString: "https://target-\(trial).example.com", select: false)
                else {
                    try ptkFail("Failed to create prefix tabs")
                }

                env.appState.selectTab(oldTab.id, in: win)
                win.isTabOverviewVisible = true

                // Pre-fix `c52511e~1`: delayed selectTab until after 0.25s/0.29s hero animation
                let preFixController = PreFixHeroExitController(appState: env.appState, windowState: win)
                defer { preFixController.cancel() }
                preFixController.selectTabWithHero(targetTabId: targetTab.id)

                // Immediately at 0ms (during hero exit), activeTabId is still oldTab -> wrong-tab flash!
                try ptkAssert(
                    win.activeTabId == targetTab.id,
                    "Pre-fix (c52511e~1) delayed selectTab by 250-290ms: activeTabId remained \(String(describing: win.activeTabId)) instead of \(targetTab.id) at t=0ms"
                )

                let wideCrop = normalizedThumbnailCropRect(
                    imageSize: CGSize(width: 400, height: 100),
                    cardSize: CGSize(width: 240, height: 158),
                    alignment: .top
                )
                try ptkAssert(
                    wideCrop.origin.x == 0.0,
                    "Pre-fix .top alignment cropped leading edge (origin.x=\(wideCrop.origin.x))"
                )
            }
        )
    }
}

private extension SplitMix64 {
    mutating func nextPickDimension() -> (w: Int, h: Int) {
        let choices = [(16, 16), (32, 32), (48, 48), (64, 32), (32, 64)]
        return pick(from: choices)
    }
}
