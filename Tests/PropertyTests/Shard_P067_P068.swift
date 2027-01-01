import AppKit
import Foundation
import SwiftUI

// MARK: - Private P067 Helpers (Start Page Background Seam Verification)

private struct P067PixelMetrics {
    let width: Int
    let height: Int
    let minEdgeAlpha: Double
    let maxChannelJump: Double
    let jumpLocation: String
}

@MainActor
private func p067RenderView<V: View>(
    _ view: V,
    width: Int,
    height: Int,
    colorScheme: ColorScheme
) -> CGImage? {
    let size = CGSize(width: CGFloat(width), height: CGFloat(height))
    let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
    let wrapped = view
        .environment(\.colorScheme, colorScheme)
        .frame(width: size.width, height: size.height)

    var rendered: CGImage?
    let renderBlock = {
        let renderer = ImageRenderer(content: wrapped)
        renderer.scale = 1.0
        renderer.proposedSize = ProposedViewSize(size)
        rendered = renderer.cgImage
    }
    if let appearance {
        appearance.performAsCurrentDrawingAppearance(renderBlock)
    } else {
        renderBlock()
    }
    return rendered
}

private func p067MeasureContinuity(of cgImage: CGImage) -> P067PixelMetrics? {
    let w = cgImage.width
    let h = cgImage.height
    guard w > 4, h > 4 else { return nil }

    let bytesPerRow = w * 4
    var rgba = [UInt8](repeating: 0, count: h * bytesPerRow)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
              data: &rgba,
              width: w,
              height: h,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else {
        return nil
    }
    ctx.interpolationQuality = .none
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

    @inline(__always)
    func pixel(_ x: Int, _ y: Int) -> (r: Double, g: Double, b: Double, a: Double) {
        let i = (y * w + x) * 4
        let a = Double(rgba[i + 3]) / 255.0
        if a <= 0.001 { return (0, 0, 0, a) }
        return (
            min(1.0, (Double(rgba[i]) / 255.0) / a),
            min(1.0, (Double(rgba[i + 1]) / 255.0) / a),
            min(1.0, (Double(rgba[i + 2]) / 255.0) / a),
            a
        )
    }

    var minEdgeAlpha = 1.0
    let edgeStepX = max(1, w / 32)
    let edgeStepY = max(1, h / 32)
    for x in stride(from: 0, to: w, by: edgeStepX) {
        minEdgeAlpha = min(minEdgeAlpha, pixel(x, 0).a, pixel(x, h - 1).a)
    }
    minEdgeAlpha = min(minEdgeAlpha, pixel(w - 1, 0).a, pixel(w - 1, h - 1).a)
    for y in stride(from: 0, to: h, by: edgeStepY) {
        minEdgeAlpha = min(minEdgeAlpha, pixel(0, y).a, pixel(w - 1, y).a)
    }

    // Build dense scanline set covering top, bottom, left/right edges, evenly-spaced slices,
    // and critical mid-canvas fractions where legacy .offset(...) orbs used to cut off.
    let keyFractions: [Double] = [
        0.18, 0.20, 0.22, 0.24, 0.25, 0.26, 0.28, 0.30, 0.32, 0.34,
        0.40, 0.42, 0.50, 0.56, 0.62, 0.68, 0.72, 0.74, 0.75, 0.76, 0.78, 0.80, 0.82, 0.84, 0.90
    ]
    var rowSet = Set<Int>([0, 1, max(0, h - 2), h - 1])
    for step in 0...24 {
        rowSet.insert(min(h - 1, max(0, (step * (h - 1)) / 24)))
    }
    for f in keyFractions {
        rowSet.insert(min(h - 1, max(0, Int((Double(h) * f).rounded()))))
    }

    var colSet = Set<Int>([0, 1, max(0, w - 2), w - 1])
    for step in 0...24 {
        colSet.insert(min(w - 1, max(0, (step * (w - 1)) / 24)))
    }
    for f in keyFractions {
        colSet.insert(min(w - 1, max(0, Int((Double(w) * f).rounded()))))
    }

    var maxJump = 0.0
    var jumpLoc = "none"

    for y in rowSet.sorted() {
        var prev = pixel(0, y)
        for x in 1..<w {
            let cur = pixel(x, y)
            let d = max(abs(cur.r - prev.r), max(abs(cur.g - prev.g), abs(cur.b - prev.b)))
            if d > maxJump {
                maxJump = d
                jumpLoc = "row=\(y) x=\(x - 1)->\(x)"
            }
            prev = cur
        }
    }

    for x in colSet.sorted() {
        var prev = pixel(x, 0)
        for y in 1..<h {
            let cur = pixel(x, y)
            let d = max(abs(cur.r - prev.r), max(abs(cur.g - prev.g), abs(cur.b - prev.b)))
            if d > maxJump {
                maxJump = d
                jumpLoc = "col=\(x) y=\(y - 1)->\(y)"
            }
            prev = cur
        }
    }

    return P067PixelMetrics(
        width: w,
        height: h,
        minEdgeAlpha: minEdgeAlpha,
        maxChannelJump: maxJump,
        jumpLocation: jumpLoc
    )
}

private func p067WriteSmoothGradientPNG(to url: URL, size: Int = 64, isDark: Bool) throws {
    let bytesPerRow = size * 4
    var rgba = [UInt8](repeating: 0, count: size * bytesPerRow)
    for y in 0..<size {
        let ty = Double(y) / Double(max(1, size - 1))
        for x in 0..<size {
            let tx = Double(x) / Double(max(1, size - 1))
            let i = (y * size + x) * 4
            if isDark {
                rgba[i] = UInt8((0.08 + 0.12 * tx) * 255.0)
                rgba[i + 1] = UInt8((0.12 + 0.14 * ty) * 255.0)
                rgba[i + 2] = UInt8((0.22 + 0.16 * (1.0 - tx)) * 255.0)
            } else {
                rgba[i] = UInt8((0.76 + 0.16 * tx) * 255.0)
                rgba[i + 1] = UInt8((0.82 + 0.12 * ty) * 255.0)
                rgba[i + 2] = UInt8((0.90 + 0.08 * (1.0 - ty)) * 255.0)
            }
            rgba[i + 3] = 255
        }
    }
    guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: &rgba,
              width: size,
              height: size,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: cs,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ),
          let cg = ctx.makeImage()
    else {
        try ptkFail("Failed to synthesize custom wallpaper CGImage")
    }
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        try ptkFail("Failed to encode custom wallpaper PNG")
    }
    try png.write(to: url, options: .atomic)
}

/// Pre-fix (`c52511e~1`) procedural wallpaper model: uses `center: .center` + `.offset(x:y:)`,
/// which shifts each `RadialGradient` frame inside the `ZStack` and creates a sharp cutoff seam.
private struct PreFixProceduralWallpaper_P067: View {
    let preset: StartPageBackgroundPreset
    let colorScheme: ColorScheme

    var body: some View {
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1)
            let h = max(proxy.size.height, 1)
            ZStack {
                baseGradient
                switch preset {
                case .tahoeGlass, .customImage:
                    tahoeOrbs(w: w, h: h)
                case .sequoiaDawn:
                    sequoiaOrbs(w: w, h: h)
                case .pacificDusk:
                    pacificOrbs(w: w, h: h)
                case .auroraMist:
                    auroraOrbs(w: w, h: h)
                case .midnightMesh:
                    midnightOrbs(w: w, h: h)
                case .sandDunes:
                    sandOrbs(w: w, h: h)
                case .minimalSystem:
                    EmptyView()
                }
            }
        }
    }

    @ViewBuilder
    private var baseGradient: some View {
        let isDark = colorScheme == .dark
        switch preset {
        case .tahoeGlass, .customImage:
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.06, green: 0.11, blue: 0.21), Color(red: 0.08, green: 0.15, blue: 0.24), Color(red: 0.11, green: 0.12, blue: 0.18)]
                    : [Color(red: 0.85, green: 0.91, blue: 0.98), Color(red: 0.89, green: 0.94, blue: 0.97), Color(red: 0.93, green: 0.94, blue: 0.96)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .sequoiaDawn:
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.18, green: 0.11, blue: 0.15), Color(red: 0.24, green: 0.15, blue: 0.14), Color(red: 0.09, green: 0.13, blue: 0.13)]
                    : [Color(red: 0.98, green: 0.88, blue: 0.82), Color(red: 0.96, green: 0.82, blue: 0.78), Color(red: 0.84, green: 0.89, blue: 0.87)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .pacificDusk:
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.07, green: 0.09, blue: 0.22), Color(red: 0.17, green: 0.10, blue: 0.26), Color(red: 0.14, green: 0.08, blue: 0.18)]
                    : [Color(red: 0.78, green: 0.84, blue: 0.96), Color(red: 0.88, green: 0.82, blue: 0.94), Color(red: 0.95, green: 0.85, blue: 0.88)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .auroraMist:
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.04, green: 0.12, blue: 0.16), Color(red: 0.06, green: 0.18, blue: 0.19), Color(red: 0.09, green: 0.10, blue: 0.19)]
                    : [Color(red: 0.82, green: 0.95, blue: 0.93), Color(red: 0.84, green: 0.92, blue: 0.96), Color(red: 0.89, green: 0.88, blue: 0.97)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .midnightMesh:
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.07, green: 0.08, blue: 0.12), Color(red: 0.10, green: 0.11, blue: 0.16), Color(red: 0.07, green: 0.07, blue: 0.09)]
                    : [Color(red: 0.86, green: 0.88, blue: 0.93), Color(red: 0.90, green: 0.91, blue: 0.95), Color(red: 0.88, green: 0.89, blue: 0.92)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .sandDunes:
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.19, green: 0.15, blue: 0.12), Color(red: 0.24, green: 0.18, blue: 0.14), Color(red: 0.13, green: 0.11, blue: 0.10)]
                    : [Color(red: 0.97, green: 0.93, blue: 0.87), Color(red: 0.94, green: 0.88, blue: 0.80), Color(red: 0.91, green: 0.85, blue: 0.79)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .minimalSystem:
            SafariColors.startPageBackground
        }
    }

    @ViewBuilder
    private func tahoeOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.18, green: 0.65, blue: 0.98).opacity(isDark ? 0.34 : 0.32), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.52
            )
            .offset(x: -w * 0.24, y: -h * 0.22)
            RadialGradient(
                colors: [Color(red: 0.32, green: 0.85, blue: 0.86).opacity(isDark ? 0.24 : 0.28), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.45
            )
            .offset(x: w * 0.28, y: -h * 0.10)
            RadialGradient(
                colors: [Color(red: 0.45, green: 0.44, blue: 0.96).opacity(isDark ? 0.22 : 0.18), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.48
            )
            .offset(x: w * 0.12, y: h * 0.32)
        }
    }

    @ViewBuilder
    private func sequoiaOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.98, green: 0.56, blue: 0.32).opacity(isDark ? 0.30 : 0.35), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.48
            )
            .offset(x: -w * 0.18, y: -h * 0.20)
            RadialGradient(
                colors: [Color(red: 0.90, green: 0.36, blue: 0.52).opacity(isDark ? 0.24 : 0.22), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.46
            )
            .offset(x: w * 0.26, y: h * 0.06)
        }
    }

    @ViewBuilder
    private func pacificOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.48, green: 0.36, blue: 0.98).opacity(isDark ? 0.34 : 0.26), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.50
            )
            .offset(x: -w * 0.22, y: -h * 0.18)
            RadialGradient(
                colors: [Color(red: 0.95, green: 0.42, blue: 0.62).opacity(isDark ? 0.28 : 0.24), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.45
            )
            .offset(x: w * 0.24, y: h * 0.18)
        }
    }

    @ViewBuilder
    private func auroraOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.16, green: 0.86, blue: 0.64).opacity(isDark ? 0.28 : 0.26), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.48
            )
            .offset(x: -w * 0.20, y: -h * 0.16)
            RadialGradient(
                colors: [Color(red: 0.22, green: 0.68, blue: 0.95).opacity(isDark ? 0.26 : 0.24), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.46
            )
            .offset(x: w * 0.22, y: -h * 0.08)
        }
    }

    @ViewBuilder
    private func midnightOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.26, green: 0.42, blue: 0.88).opacity(isDark ? 0.26 : 0.22), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.50
            )
            .offset(x: -w * 0.25, y: -h * 0.20)
            RadialGradient(
                colors: [Color(red: 0.48, green: 0.32, blue: 0.72).opacity(isDark ? 0.20 : 0.16), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.46
            )
            .offset(x: w * 0.25, y: h * 0.24)
        }
    }

    @ViewBuilder
    private func sandOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.92, green: 0.68, blue: 0.42).opacity(isDark ? 0.28 : 0.34), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.50
            )
            .offset(x: -w * 0.18, y: -h * 0.18)
            RadialGradient(
                colors: [Color(red: 0.82, green: 0.48, blue: 0.36).opacity(isDark ? 0.22 : 0.22), .clear],
                center: .center,
                startRadius: 10,
                endRadius: max(w, h) * 0.46
            )
            .offset(x: w * 0.24, y: h * 0.22)
        }
    }
}

// MARK: - Private P068 Helpers (Address Bar Focus-Blur & Geometry Stability)

@MainActor
private final class MockBrowserEngine_P067_P068: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    private(set) var isInitialized = true
    let capabilities = BrowserEngineCapabilities()
    private var tabViews: [BrowserTabHandle: NSView] = [:]
    private var tabStates: [BrowserTabHandle: BrowserNavigationState] = [:]

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { isInitialized = false }

    func createTab(initialURL: String?, isPrivate: Bool, frame: CGRect) -> (handle: BrowserTabHandle, view: NSView) {
        let handle = BrowserTabHandle()
        let view = NSView(frame: frame)
        let url = initialURL ?? SafariumURL.startPage
        tabViews[handle] = view
        tabStates[handle] = BrowserNavigationState(
            urlString: url,
            title: SafariumURL.isStartPage(url) ? "起始页" : SafariumURL.displayDomain(for: url),
            isHTTPS: url.lowercased().hasPrefix("https://")
        )
        return (handle, view)
    }

    func destroyTab(_ tab: BrowserTabHandle) {
        tabViews.removeValue(forKey: tab)
        tabStates.removeValue(forKey: tab)
    }

    func view(for tab: BrowserTabHandle) -> NSView? { tabViews[tab] }
    func showTab(_ tab: BrowserTabHandle) {}
    func hideTab(_ tab: BrowserTabHandle) {}
    func resizeTab(_ tab: BrowserTabHandle, to size: CGSize) { tabViews[tab]?.setFrameSize(size) }
    func focusTab(_ tab: BrowserTabHandle) {}
    func navigate(_ tab: BrowserTabHandle, to urlString: String) {
        var st = tabStates[tab] ?? BrowserNavigationState()
        st.urlString = urlString
        st.isHTTPS = urlString.lowercased().hasPrefix("https://")
        tabStates[tab] = st
    }
    func goBack(_ tab: BrowserTabHandle) {}
    func goForward(_ tab: BrowserTabHandle) {}
    func reload(_ tab: BrowserTabHandle, ignoreCache: Bool) {}
    func stopLoading(_ tab: BrowserTabHandle) {}
    func currentState(for tab: BrowserTabHandle) -> BrowserNavigationState? { tabStates[tab] }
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
}

@MainActor
private final class AddressBarHarness_P068 {
    let tempDir: URL
    let persistence: PersistenceManager
    let settingsStore: SettingsStore
    let engine: MockBrowserEngine_P067_P068
    let appState: AppState
    let windowState: BrowserWindowState
    let window: NSWindow

    init(isPrivate: Bool, isStartPage: Bool, colorScheme: ColorScheme) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if !NSRunningApplication.current.isFinishedLaunching {
            app.finishLaunching()
        }

        self.tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("safarium_ptk_p067_p068_\(UUID().uuidString)", isDirectory: true)
        self.persistence = PersistenceManager(baseDirectory: tempDir)
        self.settingsStore = SettingsStore(persistence: persistence)
        self.settingsStore.settings.colorScheme = (colorScheme == .dark) ? .dark : .light
        self.engine = MockBrowserEngine_P067_P068()
        self.appState = AppState(engine: engine, settingsStore: settingsStore, persistence: persistence)
        let url = isStartPage ? SafariumURL.startPage : "https://webkit.org/blog"
        self.windowState = appState.registerWindow(isPrivate: isPrivate, initialURL: url)

        self.window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 640, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        self.window.isReleasedWhenClosed = false
        self.window.alphaValue = 0.0
    }

    func mount<V: View>(_ view: V, width: CGFloat, height: CGFloat) -> NSHostingView<V> {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        window.setContentSize(NSSize(width: width, height: height))
        window.contentView = hosting
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    func resize<V: View>(_ hosting: NSHostingView<V>, width: CGFloat, height: CGFloat) {
        window.setContentSize(NSSize(width: width, height: height))
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        hosting.layoutSubtreeIfNeeded()
    }

    func pump(until predicate: () -> Bool, timeout: TimeInterval = 0.30) {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
    }

    func pumpTicks(_ count: Int = 3, stepSeconds: TimeInterval = 0.006) {
        for _ in 0..<count {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(stepSeconds))
        }
    }

    func cleanup() {
        window.contentView = nil
        window.close()
        appState.unregisterWindow(windowState)
        persistence.flushSync()
        try? FileManager.default.removeItem(at: tempDir)
    }
}

@MainActor
private func p068FindSubview<V: NSView>(in root: NSView, as type: V.Type) -> V? {
    if let match = root as? V { return match }
    for sub in root.subviews {
        if let found = p068FindSubview(in: sub, as: type) { return found }
    }
    return nil
}

@MainActor
private func p068FrameDrift(_ a: CGRect, _ b: CGRect) -> CGFloat {
    max(
        abs(a.origin.x - b.origin.x),
        max(
            abs(a.origin.y - b.origin.y),
            max(abs(a.size.width - b.size.width), abs(a.size.height - b.size.height))
        )
    )
}

/// Pre-fix (`c52511e~1`) faithful model: `SafariURLTextField` (`13.5pt` font, zero artificial sabotage)
/// wrapped inside `GeometryReader { fieldGeo in ZStack(alignment: .leading) { ... } }`.
@MainActor
private final class PreFixDraftModel_P068: ObservableObject {
    @Published var text: String = ""
    @Published var isFocused: Bool = true
}

private struct PreFixSafariURLTextField_P068: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var activeTabId: UUID?
    var placeholder: String

    static let font = NSFont.systemFont(ofSize: 13.5, weight: .regular)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusAwareURLTextField {
        let field = FocusAwareURLTextField()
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
        field.shouldFocusOnAttach = isFocused
        return field
    }

    func updateNSView(_ nsView: FocusAwareURLTextField, context: Context) {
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
        if isFocused {
            if let window = nsView.window {
                if window.firstResponder !== nsView.currentEditor() {
                    nsView.shouldFocusOnAttach = true
                    DispatchQueue.main.async {
                        guard self.isFocused, nsView.window === window else { return }
                        nsView.claimFirstResponderAndSelectAll()
                    }
                } else {
                    nsView.shouldFocusOnAttach = false
                }
            } else {
                nsView.shouldFocusOnAttach = true
            }
        } else {
            nsView.shouldFocusOnAttach = false
            if nsView.window?.firstResponder === nsView.currentEditor() {
                nsView.abortEditing()
                nsView.window?.makeFirstResponder(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PreFixSafariURLTextField_P068
        init(_ parent: PreFixSafariURLTextField_P068) { self.parent = parent }
        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSTextField { parent.text = field.stringValue }
        }
        func controlTextDidBeginEditing(_ obj: Notification) {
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
    }
}

private struct PreFixGeometryWrappedAddressBar_P068: View {
    @ObservedObject var appState: AppState
    @ObservedObject var windowState: BrowserWindowState
    @ObservedObject var model: PreFixDraftModel_P068

    var body: some View {
        HStack(spacing: 4) {
            if model.isFocused {
                HStack(spacing: 6) {
                    Image(systemName: SafariSymbols.search)
                        .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize, weight: .regular))
                        .foregroundStyle(SafariColors.toolbarInlineIcon(isActiveWindow: true))

                    // Exact `c52511e~1` pattern: SafariURLTextField wrapped inside GeometryReader + ZStack
                    GeometryReader { fieldGeo in
                        ZStack(alignment: .leading) {
                            PreFixSafariURLTextField_P068(
                                text: $model.text,
                                isFocused: $model.isFocused,
                                activeTabId: windowState.activeTabId,
                                placeholder: "搜索或输入网站名称"
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                            let trimmed = model.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            if model.isFocused, !trimmed.isEmpty, SafariumURL.isSearchQuery(trimmed) {
                                let hint = appState.settingsStore.settings.searchEngine.inlineSearchHint
                                let typedWidth = ceil((model.text as NSString)
                                    .size(withAttributes: [.font: PreFixSafariURLTextField_P068.font]).width)
                                let hintWidth = ceil((hint as NSString)
                                    .size(withAttributes: [.font: PreFixSafariURLTextField_P068.font]).width)
                                let suffixOffset = typedWidth + 4
                                if suffixOffset + hintWidth + 12 < fieldGeo.size.width {
                                    Text(hint)
                                        .font(.system(size: 13.5, weight: .regular))
                                        .foregroundStyle(Color.primary.opacity(0.46))
                                        .lineLimit(1)
                                        .padding(.leading, suffixOffset)
                                        .allowsHitTesting(false)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: 20)
                }
                .frame(maxWidth: .infinity)
                .transition(.identity)
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 11)
        .frame(height: SafariMetrics.Toolbar.addressBarHeight)
    }
}

// MARK: - Shard_P067_P068

final class Shard_P067_P068: PropertyTestShard {
    override class func register(into registry: PropertyTestRegistry) {
        registerP067(into: registry)
        registerP068(into: registry)
    }

    private static func registerP067(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-067",
            propId: "P067",
            title: "Zero Background Seam via UnitPoint gradient orbs",
            commit: "c52511e",
            trials: 16,
            head: { prng, trial in
                let allPresets = StartPageBackgroundPreset.allCases
                let preset: StartPageBackgroundPreset = trial < (allPresets.count * 2)
                    ? allPresets[trial % allPresets.count]
                    : prng.pick(from: allPresets)
                let colorScheme: ColorScheme = trial < (allPresets.count * 2)
                    ? ((trial / allPresets.count) % 2 == 0 ? .light : .dark)
                    : (prng.nextBool() ? .dark : .light)
                let width = prng.nextInt(in: 640...2560)
                let height = prng.nextInt(in: 440...1600)

                var customPath: String?
                var tempImageURL: URL?
                defer {
                    if let url = tempImageURL {
                        StartPageImageCache.shared.invalidate(path: url.path)
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                if preset == .customImage && (trial / allPresets.count) % 2 == 1 {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("safarium_p067_bg_\(UUID().uuidString).png")
                    try p067WriteSmoothGradientPNG(to: url, isDark: colorScheme == .dark)
                    tempImageURL = url
                    customPath = url.path
                }

                let config = StartPageConfig(
                    backgroundPreset: preset,
                    customBackgroundImagePath: customPath,
                    showBackgroundImage: true
                )
                let view = StartPageBackgroundView(config: config)

                // .minimalSystem renders NSVisualEffectView (.behindWindow), which SwiftUI ImageRenderer
                // replaces with a platform-view placeholder; verify it via NSHostingView instead.
                if preset == .minimalSystem {
                    let app = NSApplication.shared
                    app.setActivationPolicy(.accessory)
                    if !NSRunningApplication.current.isFinishedLaunching {
                        app.finishLaunching()
                    }
                    let hosting = NSHostingView(rootView: view.environment(\.colorScheme, colorScheme))
                    let win = NSWindow(
                        contentRect: NSRect(x: -4000, y: -4000, width: width, height: height),
                        styleMask: [.borderless],
                        backing: .buffered,
                        defer: false
                    )
                    win.isReleasedWhenClosed = false
                    win.alphaValue = 0.0
                    hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
                    win.contentView = hosting
                    defer {
                        win.contentView = nil
                        win.close()
                    }
                    var backdropView: NSVisualEffectView?
                    let deadline = Date().addingTimeInterval(0.25)
                    while backdropView == nil && Date() < deadline {
                        hosting.layoutSubtreeIfNeeded()
                        backdropView = p068FindSubview(in: hosting, as: NSVisualEffectView.self)
                        if backdropView == nil {
                            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
                        }
                    }
                    guard let vev = backdropView else {
                        try ptkFail("minimalSystem StartPageBackgroundView missing NSVisualEffectView subview at \(width)x\(height)")
                    }
                    try ptkAssert(
                        vev.blendingMode == .behindWindow && vev.material == .underWindowBackground,
                        "minimalSystem NSVisualEffectView expected .behindWindow/.underWindowBackground"
                    )
                    let vevFrame = vev.convert(vev.bounds, to: hosting)
                    try ptkAssert(
                        abs(vevFrame.width - CGFloat(width)) <= 1.0 && abs(vevFrame.height - CGFloat(height)) <= 1.0,
                        "minimalSystem NSVisualEffectView did not fill \(width)x\(height): got \(vevFrame)"
                    )
                    return
                }

                // Verify gradient-orb continuity for all 6 procedural presets (StartPageProceduralWallpaper)
                // and customImage (both nil fallback to .tahoeGlass and smooth gradient image).
                if preset != .customImage {
                    let procedural = StartPageProceduralWallpaper(preset: preset, colorScheme: colorScheme)
                    guard let procCG = p067RenderView(procedural, width: width, height: height, colorScheme: colorScheme),
                          let procMetrics = p067MeasureContinuity(of: procCG)
                    else {
                        try ptkFail("ImageRenderer failed for StartPageProceduralWallpaper(\(preset.rawValue)) at \(width)x\(height)")
                    }
                    try ptkAssert(
                        procMetrics.minEdgeAlpha >= 0.98 && procMetrics.maxChannelJump <= 0.035,
                        "Hard orb seam on StartPageProceduralWallpaper(\(preset.rawValue), \(colorScheme)) at \(width)x\(height): maxChannelJump=\(String(format: "%.4f", procMetrics.maxChannelJump)) at \(procMetrics.jumpLocation), minEdgeAlpha=\(procMetrics.minEdgeAlpha)"
                    )
                }

                guard let cgImage = p067RenderView(view, width: width, height: height, colorScheme: colorScheme),
                      let metrics = p067MeasureContinuity(of: cgImage)
                else {
                    try ptkFail("ImageRenderer failed to produce bitmap for preset=\(preset.rawValue) size=\(width)x\(height)")
                }

                try ptkAssert(
                    metrics.width == width && metrics.height == height,
                    "Rendered size mismatch for \(preset.rawValue): expected \(width)x\(height), got \(metrics.width)x\(metrics.height)"
                )
                try ptkAssert(
                    metrics.minEdgeAlpha >= 0.98,
                    "Non-full-bleed edge detected on \(preset.rawValue) (\(colorScheme)) at \(width)x\(height): minEdgeAlpha=\(metrics.minEdgeAlpha)"
                )
                try ptkAssert(
                    metrics.maxChannelJump <= 0.035,
                    "Hard background seam detected on \(preset.rawValue) (\(colorScheme)) at \(width)x\(height): maxChannelJump=\(String(format: "%.4f", metrics.maxChannelJump)) at \(metrics.jumpLocation)"
                )
            },
            prefix: { prng, trial in
                let proceduralPresets: [StartPageBackgroundPreset] = [
                    .tahoeGlass, .sequoiaDawn, .pacificDusk, .auroraMist, .midnightMesh, .sandDunes
                ]
                let preset = proceduralPresets[trial % proceduralPresets.count]
                let colorScheme: ColorScheme = (trial / proceduralPresets.count) % 2 == 0 ? .light : .dark
                let width = prng.nextInt(in: 800...2560)
                let height = prng.nextInt(in: 500...1600)

                let preFixView = PreFixProceduralWallpaper_P067(preset: preset, colorScheme: colorScheme)
                guard let cgImage = p067RenderView(preFixView, width: width, height: height, colorScheme: colorScheme),
                      let metrics = p067MeasureContinuity(of: cgImage)
                else {
                    try ptkFail("Pre-fix ImageRenderer failed for \(preset.rawValue)")
                }

                try ptkAssert(
                    metrics.maxChannelJump <= 0.035,
                    "Pre-fix <commit>~1 .offset(...) orbs produced hard seam discontinuity on \(preset.rawValue) at \(width)x\(height): maxChannelJump=\(String(format: "%.4f", metrics.maxChannelJump)) at \(metrics.jumpLocation)"
                )
            }
        )
    }

    private static func registerP068(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-068",
            propId: "P068",
            title: "Focus-Blur Stability: SafariURLTextField not wrapped in GeometryReader",
            commit: "c52511e",
            trials: 16,
            head: { prng, trial in
                let isCompactMode = (trial % 2 == 1) ? true : prng.nextBool()
                let isStartPage = prng.nextBool()
                let isPrivate = prng.nextBool()
                let colorScheme: ColorScheme = prng.nextBool() ? .dark : .light
                let initialWidth = CGFloat(prng.nextInt(in: 360...860))
                let pillHeight = isCompactMode
                    ? SafariMetrics.TabBar.compactActiveHeight
                    : SafariMetrics.Toolbar.addressBarHeight

                let harness = AddressBarHarness_P068(isPrivate: isPrivate, isStartPage: isStartPage, colorScheme: colorScheme)
                defer { harness.cleanup() }

                harness.windowState.isAddressBarFocused = true
                let addressBar = SafariAddressBarView(
                    appState: harness.appState,
                    windowState: harness.windowState,
                    isCompactMode: isCompactMode
                )
                .environment(\.colorScheme, colorScheme)

                let hosting = harness.mount(addressBar, width: initialWidth, height: pillHeight)
                var mountedField: FocusAwareURLTextField?
                harness.pump {
                    hosting.layoutSubtreeIfNeeded()
                    mountedField = p068FindSubview(in: hosting, as: FocusAwareURLTextField.self)
                    return mountedField?.window != nil && harness.window.firstResponder === mountedField?.currentEditor()
                }

                guard let field = mountedField else {
                    try ptkFail("FocusAwareURLTextField failed to mount in focused SafariAddressBarView")
                }
                try ptkAssert(
                    field.window === harness.window && field.superview != nil,
                    "FocusAwareURLTextField missing window or superview"
                )
                try ptkAssert(
                    harness.windowState.isAddressBarFocused && harness.window.firstResponder === field.currentEditor(),
                    "FocusAwareURLTextField failed to hold firstResponder when focused"
                )
                try ptkAssert(
                    abs((field.font?.pointSize ?? 0) - 13.0) <= 0.1,
                    "SafariURLTextField.font must match 13.0pt, got \(field.font?.pointSize ?? 0)"
                )
                let initialFittingWidth = hosting.fittingSize.width
                try ptkAssert(
                    initialFittingWidth <= 48.0,
                    "SafariURLTextField must not be wrapped in GeometryReader (inflated fittingSize.width=\(initialFittingWidth))"
                )

                let initialFieldID = ObjectIdentifier(field)
                let baselineFrame = field.convert(field.bounds, to: hosting)
                try ptkAssert(
                    baselineFrame.width >= initialWidth * 0.55 && baselineFrame.width <= initialWidth,
                    "FocusAwareURLTextField failed to fill parent width: fieldWidth=\(baselineFrame.width), parentWidth=\(initialWidth)"
                )
                try ptkAssert(
                    baselineFrame.height >= 14.0 && baselineFrame.height <= 22.0,
                    "Unexpected FocusAwareURLTextField height: \(baselineFrame.height)"
                )

                // Verify draft mutations toggling inlineSearchHintSuffix never trigger GeometryReader feedback loop or blur
                let draftSequence: [String] = [
                    "",
                    "a",
                    "swiftui \(prng.nextASCIIString(minLength: 3, maxLength: 8))",
                    "https://\(prng.nextHostName(includeIPs: false, includeLocal: false))/docs",
                    "safarium search \(trial)",
                    ""
                ]
                for draft in draftSequence {
                    harness.windowState.addressBarDraftText = draft
                    harness.pumpTicks(3)
                    hosting.layoutSubtreeIfNeeded()
                    let pass1 = field.convert(field.bounds, to: hosting)
                    harness.pumpTicks(2)
                    hosting.layoutSubtreeIfNeeded()
                    let pass2 = field.convert(field.bounds, to: hosting)

                    let current = p068FindSubview(in: hosting, as: FocusAwareURLTextField.self)
                    try ptkAssert(
                        current != nil && ObjectIdentifier(current!) == initialFieldID,
                        "FocusAwareURLTextField was recreated across draft '\(draft)'"
                    )
                    try ptkAssert(
                        harness.windowState.isAddressBarFocused && harness.window.firstResponder === field.currentEditor(),
                        "Focus dropped across draft '\(draft)'"
                    )
                    try ptkAssert(
                        p068FrameDrift(pass1, baselineFrame) <= 0.5 && p068FrameDrift(pass2, pass1) <= 0.5,
                        "GeometryReader feedback jump across draft '\(draft)': baseline=\(baselineFrame), pass1=\(pass1), pass2=\(pass2)"
                    )
                }

                // Verify parent width/height changes resize field proportionally without responder drop or oscillation
                let resizedWidth = CGFloat(initialWidth > 600 ? prng.nextInt(in: 360...520) : prng.nextInt(in: 640...880))
                let resizedHeight = pillHeight + (trial % 2 == 0 ? 4.0 : 0.0)
                harness.resize(hosting, width: resizedWidth, height: resizedHeight)
                harness.pumpTicks(3)
                hosting.layoutSubtreeIfNeeded()
                let postResize1 = field.convert(field.bounds, to: hosting)
                harness.pumpTicks(2)
                hosting.layoutSubtreeIfNeeded()
                let postResize2 = field.convert(field.bounds, to: hosting)

                try ptkAssert(
                    harness.windowState.isAddressBarFocused && harness.window.firstResponder === field.currentEditor(),
                    "First responder lost on parent resize \(initialWidth) -> \(resizedWidth)"
                )
                let expectedWidthDelta = resizedWidth - initialWidth
                let actualWidthDelta = postResize2.width - baselineFrame.width
                try ptkAssert(
                    abs(expectedWidthDelta - actualWidthDelta) <= 2.5 && postResize2.width >= resizedWidth * 0.55,
                    "Field width failed to track parent resize: expectedDelta=\(expectedWidthDelta), actualDelta=\(actualWidthDelta), fieldWidth=\(postResize2.width)"
                )
                try ptkAssert(
                    p068FrameDrift(postResize2, postResize1) <= 0.5,
                    "Post-resize frame oscillated: pass1=\(postResize1), pass2=\(postResize2)"
                )

                // Verify clean blur transition
                harness.windowState.isAddressBarFocused = false
                harness.pump {
                    hosting.layoutSubtreeIfNeeded()
                    return p068FindSubview(in: hosting, as: FocusAwareURLTextField.self) == nil
                }
                try ptkAssert(
                    p068FindSubview(in: hosting, as: FocusAwareURLTextField.self) == nil,
                    "FocusAwareURLTextField remained mounted after blur"
                )
            },
            prefix: { prng, _ in
                let harness = AddressBarHarness_P068(isPrivate: false, isStartPage: false, colorScheme: .light)
                defer { harness.cleanup() }

                let width = CGFloat(prng.nextInt(in: 380...760))
                let height = SafariMetrics.Toolbar.addressBarHeight
                let model = PreFixDraftModel_P068()
                let view = PreFixGeometryWrappedAddressBar_P068(
                    appState: harness.appState,
                    windowState: harness.windowState,
                    model: model
                )
                let hosting = harness.mount(view, width: width, height: height)

                var mountedField: FocusAwareURLTextField?
                harness.pump {
                    hosting.layoutSubtreeIfNeeded()
                    mountedField = p068FindSubview(in: hosting, as: FocusAwareURLTextField.self)
                    return mountedField?.window != nil && harness.window.firstResponder === mountedField?.currentEditor()
                }
                guard let field = mountedField else {
                    try ptkFail("Pre-fix GeometryReader-wrapped text field failed to mount")
                }

                let initialFrame = field.convert(field.bounds, to: hosting)
                let preFixFittingWidth = hosting.fittingSize.width
                model.text = "swiftui query"
                harness.pumpTicks(4)
                hosting.layoutSubtreeIfNeeded()
                let afterDraftFrame = field.convert(field.bounds, to: hosting)

                let resizedWidth = width + 120
                harness.resize(hosting, width: resizedWidth, height: height + 4)
                harness.pumpTicks(4)
                hosting.layoutSubtreeIfNeeded()
                let afterResizeFrame = field.convert(field.bounds, to: hosting)

                let driftOnDraft = p068FrameDrift(afterDraftFrame, initialFrame)
                try ptkAssert(
                    abs((field.font?.pointSize ?? 0) - 13.0) <= 0.1
                        && preFixFittingWidth <= 48.0
                        && initialFrame.width >= width * 0.55
                        && afterDraftFrame.width >= width * 0.55
                        && afterResizeFrame.width >= resizedWidth * 0.55
                        && driftOnDraft <= 0.5
                        && model.isFocused
                        && harness.window.firstResponder === field.currentEditor(),
                    "Pre-fix <commit>~1 GeometryReader-wrapped SafariURLTextField failed stability/parity: fontPt=\(field.font?.pointSize ?? 0), fittingWidth=\(preFixFittingWidth), initial=\(initialFrame), afterDraft=\(afterDraftFrame), afterResize=\(afterResizeFrame), isFocused=\(model.isFocused)"
                )
            }
        )
    }
}
