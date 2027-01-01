import AppKit
import Foundation
import SwiftUI

@MainActor
private final class P031StubBrowserEngine: BrowserEngineProtocol {
    weak var delegate: (any BrowserEngineDelegate)?
    var isInitialized: Bool = true
    var capabilities: BrowserEngineCapabilities = BrowserEngineCapabilities(engineName: "StubEngine")

    func initialize(configuration: BrowserEngineConfiguration) throws { isInitialized = true }
    func shutdown() { isInitialized = false }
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

/// Real SwiftUI view reproducing pre-fix `c8fc7a3` inner `.strokeBorder` (occluded inside `.safariGlass` / outer `Capsule` bounds).
private struct PreFixAddressBarGlassView_P031: View {
    let pillHeight: CGFloat
    let isDark: Bool

    private var preFixBlue: Color {
        isDark
            ? Color(nsColor: NSColor(srgbRed: 0x3C / 255.0, green: 0x99 / 255.0, blue: 0xFF / 255.0, alpha: 0.92))
            : Color(nsColor: NSColor(srgbRed: 0x53 / 255.0, green: 0x96 / 255.0, blue: 0xF7 / 255.0, alpha: 0.92))
    }

    var body: some View {
        let tint: Color = isDark
            ? Color(nsColor: NSColor(srgbRed: 0.20, green: 0.21, blue: 0.23, alpha: 0.88))
            : Color.white.opacity(0.95)
        HStack(spacing: 4) {
            Image(systemName: SafariSymbols.search)
                .font(.system(size: SafariMetrics.ToolbarIcons.urlInlineSize))
            Text("apple.com")
                .font(SafariTypography.urlBar)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .frame(height: pillHeight)
        .clipShape(Capsule())
        .overlay {
            // Pre-fix c8fc7a3: inner `.strokeBorder(Color(0x5396F7), lineWidth: 2.5)` placed inside `.safariGlass` / `.glassEffect` bounds
            Capsule()
                .strokeBorder(preFixBlue, lineWidth: 2.5)
                .allowsHitTesting(false)
        }
        .safariGlass(.activeCapsule, in: Capsule(), tint: tint, interactive: false)
    }
}

private struct RenderedRGBAPixel {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
    let a: CGFloat
}

private struct ConcentricTabGeometrySpec {
    let compactTrackHeight: CGFloat
    let compactTrackCornerRadius: CGFloat
    let compactTrackEdgeInset: CGFloat
    let compactActiveHeight: CGFloat
    let compactActiveCornerRadius: CGFloat
    let separateTrackEdgeInset: CGFloat
    let focusRingWidth: CGFloat
}

@MainActor
public final class Shard_P031_P032: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registry.register(
            bugId: "BUG-031",
            propId: "P031",
            title: "Unoccluded Tahoe keyboardFocusIndicatorColor focus ring",
            commit: "c8fc7a3",
            head: { prng, trial in
                let isDark = prng.nextBool()
                let isCompact = prng.nextBool()
                let pillHeight = isCompact ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight

                try verifyFocusRingColorParity(SafariColors.focusRing, isDark: isDark)
                let placedOutside = try addressBarPlacesFocusRingStrictlyOutsideGlass()
                try ptkAssert(
                    placedOutside,
                    "SafariAddressBarView must place focus ring overlay strictly outside .safariGlass"
                )

                // Render real HEAD SafariAddressBarView in NSHostingView + ImageRenderer and verify outer ring pixels
                if trial < 6 {
                    let tmpDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("safarium_ptk_p031_\(UUID().uuidString)", isDirectory: true)
                    let persistence = PersistenceManager(baseDirectory: tmpDir)
                    defer {
                        persistence.flushSync()
                        try? FileManager.default.removeItem(at: tmpDir)
                    }
                    let appState = AppState(engine: P031StubBrowserEngine(), persistence: persistence)
                    let windowState = appState.registerWindow(isPrivate: false)
                    windowState.isAddressBarFocused = true

                    let bar = SafariAddressBarView(
                        appState: appState,
                        windowState: windowState,
                        isCompactMode: isCompact
                    )
                    try verifyRenderedOuterFocusRing(
                        view: bar,
                        pillHeight: pillHeight,
                        isDark: isDark,
                        label: "HEAD SafariAddressBarView(compact=\(isCompact), dark=\(isDark))"
                    )
                }
            },
            prefix: { prng, _ in
                let isDark = prng.nextBool()
                let isCompact = prng.nextBool()
                let pillHeight = isCompact ? SafariMetrics.TabBar.compactActiveHeight : SafariMetrics.Toolbar.addressBarHeight

                let preFixView = PreFixAddressBarGlassView_P031(pillHeight: pillHeight, isDark: isDark)
                try verifyRenderedOuterFocusRing(
                    view: preFixView,
                    pillHeight: pillHeight,
                    isDark: isDark,
                    label: "PreFixAddressBarGlassView_P031(compact=\(isCompact), dark=\(isDark))"
                )
            }
        )

        registry.register(
            bugId: "BUG-032",
            propId: "P032",
            title: "Concentric 3.0pt Compact/Separate tab gap & 3.5pt outer focus ring",
            commit: "df5cfcc",
            head: { prng, _ in
                let spec = ConcentricTabGeometrySpec(
                    compactTrackHeight: SafariMetrics.TabBar.compactTrackHeight,
                    compactTrackCornerRadius: SafariMetrics.TabBar.compactTrackCornerRadius,
                    compactTrackEdgeInset: SafariMetrics.TabBar.compactTrackEdgeInset,
                    compactActiveHeight: SafariMetrics.TabBar.compactActiveHeight,
                    compactActiveCornerRadius: SafariMetrics.TabBar.compactActiveCornerRadius,
                    separateTrackEdgeInset: SafariMetrics.TabBar.separateTrackEdgeInset,
                    focusRingWidth: SafariMetrics.Toolbar.focusRingWidth
                )
                try verifyConcentricTabGeometry(spec)

                let tabCount = prng.nextInt(in: 1...10)
                let pinnedCount = prng.nextInt(in: 0...tabCount)
                let availSpan = CGFloat(prng.nextDouble(in: 240.0...1600.0))
                let estWinW = max(availSpan + 240.0, CGFloat(prng.nextDouble(in: 720.0...2200.0)))
                let layout = CompactTabWidthMath.compute(
                    availableSpan: availSpan,
                    estimatedWindowWidth: estWinW,
                    tabCount: tabCount,
                    pinnedCount: pinnedCount,
                    activeIsPinned: pinnedCount > 0 && prng.nextBool(),
                    isFocused: prng.nextBool()
                )
                try ptkAssert(
                    abs((layout.trackWidth - layout.innerWidth) - 2.0 * SafariMetrics.TabBar.compactTrackEdgeInset) < 0.001,
                    "CompactTabWidthMath horizontal inset must equal 2 * compactTrackEdgeInset (got \(layout.trackWidth - layout.innerWidth))"
                )
            },
            prefix: { prng, _ in
                // Pre-fix df5cfcc~1: non-concentric 36pt flush / 28pt mismatched values & 3.0pt ring width
                let use28ptVariant = prng.nextBool()
                let preFixSpec = ConcentricTabGeometrySpec(
                    compactTrackHeight: 36.0,
                    compactTrackCornerRadius: 18.0,
                    compactTrackEdgeInset: 0.0,
                    compactActiveHeight: use28ptVariant ? 28.0 : 36.0,
                    compactActiveCornerRadius: use28ptVariant ? 14.0 : 18.0,
                    separateTrackEdgeInset: 0.0,
                    focusRingWidth: 3.0
                )
                try verifyConcentricTabGeometry(preFixSpec)
            }
        )
    }

    private static func verifyFocusRingColorParity(_ color: Color, isDark: Bool) throws {
        try ptkAssert(
            color == Color(nsColor: .keyboardFocusIndicatorColor),
            "SafariColors.focusRing must use NSColor.keyboardFocusIndicatorColor"
        )

        let appearanceName: NSAppearance.Name = isDark ? .darkAqua : .aqua
        guard let appearance = NSAppearance(named: appearanceName) else {
            try ptkFail("Missing NSAppearance(\(appearanceName.rawValue))")
        }

        var resolvedRing: NSColor?
        var resolvedSystem: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolvedRing = NSColor(color).usingColorSpace(.sRGB)
            resolvedSystem = NSColor.keyboardFocusIndicatorColor.usingColorSpace(.sRGB)
        }

        guard let ringSRGB = resolvedRing, let sysSRGB = resolvedSystem else {
            try ptkFail("Failed to resolve sRGB color components for \(appearanceName.rawValue)")
        }

        try ptkAssert(
            abs(ringSRGB.redComponent - sysSRGB.redComponent) < 0.002 &&
            abs(ringSRGB.greenComponent - sysSRGB.greenComponent) < 0.002 &&
            abs(ringSRGB.blueComponent - sysSRGB.blueComponent) < 0.002 &&
            abs(ringSRGB.alphaComponent - sysSRGB.alphaComponent) < 0.002,
            "Resolved focusRing RGBA (\(ringSRGB)) does not match keyboardFocusIndicatorColor (\(sysSRGB)) in \(appearanceName.rawValue)"
        )
        try ptkAssert(
            abs(ringSRGB.alphaComponent - 0.5) <= 0.15,
            "Expected keyboardFocusIndicatorColor ~0.5 alpha in \(appearanceName.rawValue), got \(ringSRGB.alphaComponent)"
        )
    }

    private static func verifyRenderedOuterFocusRing<V: View>(
        view: V,
        pillHeight: CGFloat,
        isDark: Bool,
        label: String
    ) throws {
        let pillWidth: CGFloat = 240.0
        let canvasWidth: CGFloat = 280.0
        let canvasHeight: CGFloat = 60.0
        let scale: CGFloat = 2.0

        let appearanceName: NSAppearance.Name = isDark ? .darkAqua : .aqua
        guard let appearance = NSAppearance(named: appearanceName) else {
            try ptkFail("Missing NSAppearance(\(appearanceName.rawValue))")
        }

        let framed = view
            .frame(width: pillWidth, height: pillHeight)
            .frame(width: canvasWidth, height: canvasHeight)
            .environment(\.colorScheme, isDark ? .dark : .light)
            .environment(\.controlActiveState, .key)

        // Exercise AppKit NSHostingView layout sizing
        let hosting = NSHostingView(rootView: framed)
        hosting.appearance = appearance
        hosting.frame = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
        hosting.layoutSubtreeIfNeeded()
        try ptkAssert(
            hosting.fittingSize.width >= pillWidth && hosting.fittingSize.height >= pillHeight,
            "\(label): NSHostingView fittingSize \(hosting.fittingSize) smaller than pill (\(pillWidth)x\(pillHeight))"
        )

        var renderedCG: CGImage?
        var expectedSysSRGB: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            let renderer = ImageRenderer(content: framed)
            renderer.scale = scale
            renderedCG = renderer.cgImage
            expectedSysSRGB = NSColor.keyboardFocusIndicatorColor.usingColorSpace(.sRGB)
        }

        guard let cgImage = renderedCG, let sysSRGB = expectedSysSRGB else {
            try ptkFail("\(label): ImageRenderer failed to produce CGImage")
        }

        let pxWidth = cgImage.width
        let pxHeight = cgImage.height
        let bytesPerRow = pxWidth * 4
        var pixels = [UInt8](repeating: 0, count: pxHeight * bytesPerRow)
        guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &pixels,
                  width: pxWidth,
                  height: pxHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: srgbSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            try ptkFail("\(label): Failed to create sRGB bitmap context")
        }
        ctx.clear(CGRect(x: 0, y: 0, width: pxWidth, height: pxHeight))
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: pxWidth, height: pxHeight))

        func sample(pointX: CGFloat, pointY: CGFloat) -> RenderedRGBAPixel {
            let px = max(0, min(pxWidth - 1, Int((pointX * scale).rounded())))
            let py = max(0, min(pxHeight - 1, Int((pointY * scale).rounded())))
            let idx = py * bytesPerRow + px * 4
            let a = CGFloat(pixels[idx + 3]) / 255.0
            let r = a > 0.001 ? min(1.0, (CGFloat(pixels[idx]) / 255.0) / a) : 0.0
            let g = a > 0.001 ? min(1.0, (CGFloat(pixels[idx + 1]) / 255.0) / a) : 0.0
            let b = a > 0.001 ? min(1.0, (CGFloat(pixels[idx + 2]) / 255.0) / a) : 0.0
            return RenderedRGBAPixel(r: r, g: g, b: b, a: a)
        }

        // Pill sits vertically centered in canvasHeight; outer 3.5pt focus ring extends [0, 3.5pt] outside pillTop/pillBottom.
        let pillTop = (canvasHeight - pillHeight) / 2.0
        let pillBottom = pillTop + pillHeight
        let midX = canvasWidth / 2.0

        let outerTop = sample(pointX: midX, pointY: pillTop - 1.75)
        let outerBottom = sample(pointX: midX, pointY: pillBottom + 1.75)

        try ptkAssert(
            outerTop.a >= 0.25 && outerBottom.a >= 0.25,
            "\(label): Expected unoccluded outer focus ring pixels outside \(pillHeight)pt capsule bounds (topA=\(outerTop.a), bottomA=\(outerBottom.a))"
        )

        for (edge, px) in [("top", outerTop), ("bottom", outerBottom)] {
            try ptkAssert(
                abs(px.a - sysSRGB.alphaComponent) <= 0.18 &&
                abs(px.r - sysSRGB.redComponent) <= 0.10 &&
                abs(px.g - sysSRGB.greenComponent) <= 0.10 &&
                abs(px.b - sysSRGB.blueComponent) <= 0.10,
                "\(label): \(edge) outer ring pixel rgba=(\(px.r), \(px.g), \(px.b), \(px.a)) did not match keyboardFocusIndicatorColor rgba=(\(sysSRGB.redComponent), \(sysSRGB.greenComponent), \(sysSRGB.blueComponent), \(sysSRGB.alphaComponent))"
            )
        }
    }

    private static func addressBarPlacesFocusRingStrictlyOutsideGlass() throws -> Bool {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let addressBarURL = repoRoot.appendingPathComponent("Sources/Safarium/Chrome/SafariAddressBarView.swift")
        let source = try String(contentsOf: addressBarURL, encoding: .utf8)

        guard let capsuleStart = source.range(of: "private var capsuleBar: some View") else {
            try ptkFail("Could not locate SafariAddressBarView.capsuleBar in SafariAddressBarView.swift")
        }
        let afterCapsuleStart = source[capsuleStart.lowerBound...]
        let capsuleSection: Substring
        if let nextDecl = afterCapsuleStart.range(of: "private func isNeutralOrSecureURL") {
            capsuleSection = afterCapsuleStart[..<nextDecl.lowerBound]
        } else {
            capsuleSection = afterCapsuleStart
        }

        guard let glassRange = capsuleSection.range(of: ".modifier(AddressPillGlassModifier("),
              let focusRange = capsuleSection.range(of: "SafariColors.focusRing") else {
            return false
        }

        let modifierCallsSafariGlass = source.contains("content.safariGlass(")
        let focusIsAfterGlass = focusRange.lowerBound > glassRange.upperBound
        let glassContent = capsuleSection[..<glassRange.lowerBound]
        let noInnerFocusStroke = !glassContent.contains("focusRing")
        let usesOuterStrokeNotBorder = capsuleSection[glassRange.upperBound...].contains(".stroke(SafariColors.focusRing")
            && !capsuleSection[glassRange.upperBound...].contains(".strokeBorder(SafariColors.focusRing")
            && capsuleSection[glassRange.upperBound...].contains(".padding(-SafariMetrics.Toolbar.focusRingWidth / 2)")

        return modifierCallsSafariGlass && focusIsAfterGlass && noInnerFocusStroke && usesOuterStrokeNotBorder
    }

    private static func verifyConcentricTabGeometry(_ spec: ConcentricTabGeometrySpec) throws {
        try ptkAssert(
            abs(spec.compactTrackEdgeInset - 3.0) < 0.001,
            "compactTrackEdgeInset must be 3.0pt (got \(spec.compactTrackEdgeInset))"
        )
        try ptkAssert(
            abs(spec.separateTrackEdgeInset - 3.0) < 0.001,
            "separateTrackEdgeInset must be 3.0pt (got \(spec.separateTrackEdgeInset))"
        )
        try ptkAssert(
            abs((spec.compactActiveHeight + 2.0 * spec.compactTrackEdgeInset) - spec.compactTrackHeight) < 0.001,
            "compactActiveHeight (\(spec.compactActiveHeight)) + 2 * compactTrackEdgeInset (\(spec.compactTrackEdgeInset)) must equal compactTrackHeight (\(spec.compactTrackHeight))"
        )
        try ptkAssert(
            abs((spec.compactActiveCornerRadius + spec.compactTrackEdgeInset) - spec.compactTrackCornerRadius) < 0.001,
            "compactActiveCornerRadius (\(spec.compactActiveCornerRadius)) + compactTrackEdgeInset (\(spec.compactTrackEdgeInset)) must equal compactTrackCornerRadius (\(spec.compactTrackCornerRadius))"
        )
        try ptkAssert(
            abs(spec.focusRingWidth - 3.5) < 0.001,
            "SafariMetrics.Toolbar.focusRingWidth must be 3.5pt (got \(spec.focusRingWidth))"
        )
        try ptkAssert(
            spec.focusRingWidth / 2.0 <= spec.compactTrackEdgeInset,
            "Half focus ring width (\(spec.focusRingWidth / 2.0)) must fit within concentric track inset (\(spec.compactTrackEdgeInset))"
        )
    }
}
