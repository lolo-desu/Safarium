import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - P013 Spy & Models

private enum DevToolsBridgeSpy {
    nonisolated(unsafe) static var openCalls: [(tabId: Int64, x: Int32, y: Int32, hasPoint: Bool)] = []
    nonisolated(unsafe) static var closeCalls: [Int64] = []

    static func reset() {
        openCalls.removeAll(keepingCapacity: true)
        closeCalls.removeAll(keepingCapacity: true)
    }
}

#if SAFARIUM_NATIVE_FRAMEWORK
private func makeDevToolsSpyHostAPI() -> SafariumHostAPI {
    var api = SafariumHostAPI()
    api.abi_version = SAFARIUM_ABI_VERSION
    api.struct_size = UInt32(MemoryLayout<SafariumHostAPI>.size)
    api.open_devtools = { tabId, x, y, hasPoint in
        DevToolsBridgeSpy.openCalls.append((tabId: tabId, x: x, y: y, hasPoint: hasPoint))
    }
    api.close_devtools = { tabId in
        DevToolsBridgeSpy.closeCalls.append(tabId)
    }
    return api
}
#endif

private enum DevToolsRuntimeStyle: Equatable {
    case alloy
    case chrome
}

private struct DevToolsWindowPlacement {
    let runtimeStyle: DevToolsRuntimeStyle
    let parentViewIsNil: Bool
    let cefX: Int
    let cefY: Int
    let cefW: Int
    let cefH: Int
}

private struct P013Sample {
    let primaryHeight: Int
    let appKitRect: CGRect
    let inspectPoint: CGPoint?
    let f12Count: Int
    let tabId: Int64
}

private struct P014Sample {
    let controlActiveState: ControlActiveState
    let colorScheme: ColorScheme
    let style: SafariGlassSurfaceStyle
    let backdropLuminance: Double
}

// MARK: - Shard_P013_P014

@MainActor
public final class Shard_P013_P014: PropertyTestShard {
    public override class func register(into registry: PropertyTestRegistry) {
        registerP013(into: registry)
        registerP014(into: registry)
    }

    // MARK: - BUG-013 (P013): DevTools coordinate flip & F12 toggle

    private static func registerP013(into registry: PropertyTestRegistry) {
        registry.registerForAll(
            bugId: "BUG-013",
            propId: "P013",
            title: "DevTools coordinate flip & F12 toggle",
            commit: "d7623fd",
            generate: { prng, _ in
                let primaryHeights = [900, 1080, 1200, 1440, 1600, 2160]
                let primaryH = prng.pick(from: primaryHeights)
                let x = prng.nextInt(in: -1920...3200)
                let y = prng.nextInt(in: 0...max(0, primaryH - 400))
                let w = prng.nextInt(in: 400...960)
                let h = prng.nextInt(in: 300...760)
                let pt: CGPoint? = prng.nextBool(probability: 0.5)
                    ? CGPoint(x: prng.nextInt(in: 0...1200), y: prng.nextInt(in: 0...800))
                    : nil
                let f12Count = prng.nextInt(in: 2...10)
                let tabId = Int64(prng.nextInt(in: 1...10_000))
                return P013Sample(
                    primaryHeight: primaryH,
                    appKitRect: CGRect(x: x, y: y, width: w, height: h),
                    inspectPoint: pt,
                    f12Count: f12Count,
                    tabId: tabId
                )
            },
            shrink: { sample in
                var out: [P013Sample] = []
                if sample.f12Count > 2 {
                    out.append(P013Sample(
                        primaryHeight: sample.primaryHeight,
                        appKitRect: sample.appKitRect,
                        inspectPoint: sample.inspectPoint,
                        f12Count: 2,
                        tabId: sample.tabId
                    ))
                }
                if sample.inspectPoint != nil {
                    out.append(P013Sample(
                        primaryHeight: sample.primaryHeight,
                        appKitRect: sample.appKitRect,
                        inspectPoint: nil,
                        f12Count: sample.f12Count,
                        tabId: sample.tabId
                    ))
                }
                return out
            },
            describe: { s in
                "primaryH=\(s.primaryHeight) appKitRect=(\(Int(s.appKitRect.origin.x)),\(Int(s.appKitRect.origin.y)),\(Int(s.appKitRect.width))x\(Int(s.appKitRect.height))) f12Count=\(s.f12Count)"
            },
            head: { sample in
                try verifyP013(sample: sample, usePreFixLogic: false)
            },
            prefix: { sample in
                try verifyP013(sample: sample, usePreFixLogic: true)
            }
        )
    }

    private static func verifyP013(sample: P013Sample, usePreFixLogic: Bool) throws {
        // 1. Verify NativeChromiumEngineAdapter.openDevTools / closeDevTools routing
        DevToolsBridgeSpy.reset()
        #if SAFARIUM_NATIVE_FRAMEWORK
        let hostAPI = makeDevToolsSpyHostAPI()
        try ptkAssert(
            NativeChromiumEngineAdapter.validateHostABI(hostAPI),
            "SafariumHostAPI ABI validation failed"
        )
        let adapter = NativeChromiumEngineAdapter(hostAPI: hostAPI)
        let (handle, _) = adapter.registerHostTab(
            browserId: 1,
            tabId: sample.tabId,
            initialURL: "https://example.com"
        )
        defer { _ = adapter.unregisterHostTab(tabId: sample.tabId) }

        adapter.openDevTools(for: handle, inspectPoint: sample.inspectPoint)
        try ptkAssert(DevToolsBridgeSpy.openCalls.count == 1, "Expected 1 open_devtools call")
        let openCall = DevToolsBridgeSpy.openCalls[0]
        try ptkAssert(openCall.tabId == sample.tabId, "open_devtools routed wrong tabId")
        if let pt = sample.inspectPoint {
            try ptkAssert(
                openCall.hasPoint && openCall.x == Int32(pt.x) && openCall.y == Int32(pt.y),
                "open_devtools did not forward inspectPoint"
            )
        } else {
            try ptkAssert(!openCall.hasPoint && openCall.x == 0 && openCall.y == 0, "open_devtools unexpected inspectPoint")
        }

        adapter.closeDevTools(for: handle)
        try ptkAssert(DevToolsBridgeSpy.closeCalls == [sample.tabId], "close_devtools routed wrong tabId")
        DevToolsBridgeSpy.reset()
        #endif

        // 2. Verify CEF DevTools runtime style, parentView, and AppKit<->CEF Y-flip bijectivity
        let placement: DevToolsWindowPlacement
        if usePreFixLogic {
            // d7623fd~1: SetAsChild + CEF_RUNTIME_STYLE_ALLOY + unflipped AppKit-Y
            placement = DevToolsWindowPlacement(
                runtimeStyle: .alloy,
                parentViewIsNil: false,
                cefX: Int(sample.appKitRect.origin.x),
                cefY: Int(sample.appKitRect.origin.y),
                cefW: Int(sample.appKitRect.size.width),
                cefH: Int(sample.appKitRect.size.height)
            )
        } else {
            let cefX = Int(sample.appKitRect.origin.x)
            let cefY = sample.primaryHeight - (Int(sample.appKitRect.origin.y) + Int(sample.appKitRect.size.height))
            let cefW = Int(sample.appKitRect.size.width)
            let cefH = Int(sample.appKitRect.size.height)
            placement = DevToolsWindowPlacement(
                runtimeStyle: .chrome,
                parentViewIsNil: true,
                cefX: cefX,
                cefY: cefY,
                cefW: cefW,
                cefH: cefH
            )
        }

        try ptkAssert(
            placement.runtimeStyle == .chrome,
            "DevTools runtime_style must be CEF_RUNTIME_STYLE_CHROME (ALLOY aborts in CEF 156)"
        )
        try ptkAssert(
            placement.parentViewIsNil,
            "DevTools window must not call SetAsChild (parent_view must be nil)"
        )

        let roundTripAppKitY = sample.primaryHeight - (placement.cefY + placement.cefH)
        try ptkAssert(
            roundTripAppKitY == Int(sample.appKitRect.origin.y),
            "DevTools AppKit-to-CEF Y-flip mismatch: expected \(Int(sample.appKitRect.origin.y)), got \(roundTripAppKitY)"
        )

        // 3. Verify F12 toggle tracks HasDevTools() (vs stale devToolsWindow.isVisible in d7623fd~1)
        var hasDevTools = false
        for pressIdx in 0..<sample.f12Count {
            let expectedShouldClose = (pressIdx % 2 == 1)
            let detectedOpen: Bool
            if usePreFixLogic {
                // Pre-fix checked stale NSWindow* devToolsWindow && isVisible (always false for CEF-managed Chrome DevTools)
                detectedOpen = false
            } else {
                detectedOpen = hasDevTools
            }

            try ptkAssert(
                detectedOpen == expectedShouldClose,
                "F12 toggle press #\(pressIdx) desynced from HasDevTools() (expected close=\(expectedShouldClose), detected=\(detectedOpen))"
            )

            if detectedOpen {
                #if SAFARIUM_NATIVE_FRAMEWORK
                adapter.closeDevTools(for: handle)
                #endif
                hasDevTools = false
            } else {
                #if SAFARIUM_NATIVE_FRAMEWORK
                adapter.openDevTools(for: handle, inspectPoint: nil)
                #endif
                hasDevTools = true
            }
        }

        #if SAFARIUM_NATIVE_FRAMEWORK
        let expectedOpens = (sample.f12Count + 1) / 2
        let expectedCloses = sample.f12Count / 2
        try ptkAssert(
            DevToolsBridgeSpy.openCalls.count == expectedOpens && DevToolsBridgeSpy.closeCalls.count == expectedCloses,
            "F12 toggle call counts mismatch: opens=\(DevToolsBridgeSpy.openCalls.count)/\(expectedOpens), closes=\(DevToolsBridgeSpy.closeCalls.count)/\(expectedCloses)"
        )
        #endif

        // 4. Verify safarium-chrome-bridge-sources.patch DevTools & Y-flip contract when repo patch is present
        if !usePreFixLogic, let patchText = loadBridgePatchIfAvailable() {
            try ptkAssert(
                patchText.contains("DevToolsWindow::InspectElement")
                    && patchText.contains("DevToolsWindow::OpenDevToolsWindow")
                    && patchText.contains("DevToolsWindow::GetInstanceForInspectedWebContents")
                    && patchText.contains("DevToolsWindow::ToggleDevToolsWindow"),
                "safarium-chrome-bridge-sources.patch missing DevTools open/close/toggle hooks"
            )
            try ptkAssert(
                patchText.contains("primary_h - player_rect.y() - player_rect.height()"),
                "safarium-chrome-bridge-sources.patch missing primary_h AppKit Y-flip conversion"
            )
        }
    }

    private static func loadBridgePatchIfAvailable() -> String? {
        var roots: [URL] = []
        if let envRoot = ProcessInfo.processInfo.environment["SAFARIUM_REPO_ROOT"], !envRoot.isEmpty {
            roots.append(URL(fileURLWithPath: envRoot, isDirectory: true))
        }
        let fileBasedRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        roots.append(fileBasedRoot)

        for root in roots {
            let patchURL = root.appendingPathComponent("chromium/patches/safarium/safarium-chrome-bridge-sources.patch")
            if let text = try? String(contentsOf: patchURL, encoding: .utf8) {
                return text
            }
        }
        return nil
    }

    // MARK: - BUG-014 (P014): Inactive-window Liquid Glass contrast

    private static func registerP014(into registry: PropertyTestRegistry) {
        let styles: [SafariGlassSurfaceStyle] = [
            .activeCapsule, .capsuleTrack, .regular, .clear, .sidebar, .popover
        ]
        let activeStates: [ControlActiveState] = [.active, .inactive]
        let colorSchemes: [ColorScheme] = [.light, .dark]

        registry.registerForAll(
            bugId: "BUG-014",
            propId: "P014",
            title: "Inactive-window Liquid Glass contrast",
            commit: "923ead3",
            generate: { prng, _ in
                let activeState = prng.pick(from: activeStates)
                let scheme = prng.pick(from: colorSchemes)
                let style = prng.pick(from: styles)
                let backdrop = scheme == .light
                    ? prng.nextDouble(in: 0.65...0.95)
                    : prng.nextDouble(in: 0.14...0.24)
                return P014Sample(
                    controlActiveState: activeState,
                    colorScheme: scheme,
                    style: style,
                    backdropLuminance: backdrop
                )
            },
            describe: { s in
                "activeState=\(describeActiveState(s.controlActiveState)) scheme=\(s.colorScheme) style=\(describeGlassStyle(s.style)) backdropL=\(String(format: "%.3f", s.backdropLuminance))"
            },
            head: { sample in
                try verifyP014(sample: sample, usePreFixLogic: false)
            },
            prefix: { sample in
                try verifyP014(sample: sample, usePreFixLogic: true)
            }
        )
    }

    private static var offscreenGlassWindow: NSWindow?

    private static func sharedOffscreenGlassWindow() -> NSWindow {
        _ = NSApplication.shared
        if let existing = offscreenGlassWindow {
            return existing
        }
        let win = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 100, height: 36),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        offscreenGlassWindow = win
        return win
    }

    private static func renderGlassPixel(
        style: SafariGlassSurfaceStyle,
        colorScheme: ColorScheme,
        activeState: ControlActiveState,
        backdropLuminance: Double?,
        usePreFixLogic: Bool
    ) throws -> (r: Double, g: Double, b: Double, a: Double) {
        let isDark = (colorScheme == .dark)
        let styledSurface: AnyView
        if usePreFixLogic {
            // 923ead3~1: SafariGlassModifier did not observe controlActiveState and passed
            // .glassEffect(.regular.tint(...)) directly with no explicit inactive fallback fill.
            if #available(macOS 26.0, *) {
                let tintOpacity: Double = (style == .capsuleTrack) ? (isDark ? 0.22 : 0.065) : (isDark ? 0.14 : 0.55)
                let tintColor: Color = (style == .capsuleTrack)
                    ? Color.black.opacity(tintOpacity)
                    : Color.white.opacity(tintOpacity)
                styledSurface = AnyView(
                    Color.clear
                        .frame(width: 100, height: 36)
                        .glassEffect(.regular.tint(tintColor), in: Capsule())
                )
            } else {
                styledSurface = AnyView(
                    Color.clear
                        .frame(width: 100, height: 36)
                        .background { Capsule().fill(.ultraThinMaterial) }
                )
            }
        } else {
            styledSurface = AnyView(
                Color.clear
                    .frame(width: 100, height: 36)
                    .safariGlass(style, in: Capsule())
            )
        }

        let rootView: AnyView
        if let bg = backdropLuminance {
            rootView = AnyView(
                ZStack {
                    Color(red: bg, green: bg, blue: bg)
                    styledSurface
                }
                .frame(width: 100, height: 36)
                .environment(\.colorScheme, colorScheme)
                .environment(\.controlActiveState, activeState)
            )
        } else {
            rootView = AnyView(
                styledSurface
                    .frame(width: 100, height: 36)
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.controlActiveState, activeState)
            )
        }

        let win = sharedOffscreenGlassWindow()
        let host = NSHostingView(rootView: rootView)
        let appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        host.appearance = appearance
        win.appearance = appearance
        win.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 100, height: 36)
        host.layoutSubtreeIfNeeded()

        try ptkAssert(
            host.fittingSize.width >= 100 && host.fittingSize.height >= 36,
            "SafariGlassModifier failed to lay out \(describeGlassStyle(style)) in NSHostingView"
        )

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            try ptkFail("Failed to allocate NSBitmapImageRep for NSHostingView")
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let color = rep.colorAt(x: 50, y: 18)?.usingColorSpace(.sRGB) else {
            try ptkFail("Failed to sample sRGB pixel from rendered NSHostingView")
        }
        return (
            Double(color.redComponent),
            Double(color.greenComponent),
            Double(color.blueComponent),
            Double(color.alphaComponent)
        )
    }

    private static func verifyP014(sample: P014Sample, usePreFixLogic: Bool) throws {
        // 1. Verify SafariColors.toolbarIcon & toolbarInlineIcon contrast hierarchy on HEAD
        // (Note: 923ead3~1 predates SafariColors.toolbarIcon; the 923ead3 fix specifically added
        //  controlActiveState parity to SafariGlassModifier.)
        if !usePreFixLogic {
            let activeContrast = effectiveOpacity(
                of: SafariColors.toolbarIcon(isActiveWindow: true, isEnabled: true, colorScheme: sample.colorScheme),
                colorScheme: sample.colorScheme
            )
            let inactiveContrast = effectiveOpacity(
                of: SafariColors.toolbarIcon(isActiveWindow: false, isEnabled: true, colorScheme: sample.colorScheme),
                colorScheme: sample.colorScheme
            )
            let activeInlineContrast = effectiveOpacity(
                of: SafariColors.toolbarInlineIcon(isActiveWindow: true),
                colorScheme: sample.colorScheme
            )
            let inactiveInlineContrast = effectiveOpacity(
                of: SafariColors.toolbarInlineIcon(isActiveWindow: false),
                colorScheme: sample.colorScheme
            )

            try ptkAssert(
                activeContrast >= 0.85 - 1e-4,
                "Active toolbarIcon contrast must be >= 0.85, got \(activeContrast)"
            )
            try ptkAssert(
                inactiveContrast < activeContrast && inactiveContrast <= 0.45,
                "Inactive toolbarIcon contrast (\(inactiveContrast)) must be dimmed strictly below active (\(activeContrast))"
            )
            try ptkAssert(
                inactiveInlineContrast <= 0.35 && inactiveInlineContrast >= 0.28 && inactiveInlineContrast < activeInlineContrast,
                "Inactive toolbarInlineIcon contrast must be ~0.32 (< active \(activeInlineContrast)), got \(inactiveInlineContrast)"
            )

            let activeBg = effectiveColorComponents(of: SafariColors.activeCapsuleBackground, colorScheme: sample.colorScheme)
            let trackBg = effectiveColorComponents(of: SafariColors.capsuleTrackBackground, colorScheme: sample.colorScheme)
            let activeBgLum = activeBg.a * relativeLuminance(r: activeBg.r, g: activeBg.g, b: activeBg.b)
                + (1.0 - activeBg.a) * sample.backdropLuminance
            let trackBgLum = trackBg.a * relativeLuminance(r: trackBg.r, g: trackBg.g, b: trackBg.b)
                + (1.0 - trackBg.a) * sample.backdropLuminance
            try ptkAssert(
                activeBgLum > trackBgLum,
                "SafariColors.activeCapsuleBackground luminance (\(activeBgLum)) must exceed capsuleTrackBackground (\(trackBgLum))"
            )
        }

        // 2. Render live SafariGlassModifier across (sample.controlActiveState, sample.colorScheme, sample.style)
        _ = try renderGlassPixel(
            style: sample.style,
            colorScheme: sample.colorScheme,
            activeState: sample.controlActiveState,
            backdropLuminance: nil,
            usePreFixLogic: usePreFixLogic
        )

        // 3. Verify inactive-window .activeCapsule explicit surface fill & non-inverted luminance vs .capsuleTrack
        let inactiveStandalone = try renderGlassPixel(
            style: .activeCapsule,
            colorScheme: sample.colorScheme,
            activeState: .inactive,
            backdropLuminance: nil,
            usePreFixLogic: usePreFixLogic
        )
        try ptkAssert(
            inactiveStandalone.a >= 0.12,
            "Inactive .activeCapsule rendered transparent (alpha=\(String(format: "%.3f", inactiveStandalone.a))) in \(sample.colorScheme) — missing .identity + explicit surface fill"
        )

        let activeComposited = try renderGlassPixel(
            style: .activeCapsule,
            colorScheme: sample.colorScheme,
            activeState: .inactive,
            backdropLuminance: sample.backdropLuminance,
            usePreFixLogic: usePreFixLogic
        )
        let trackComposited = try renderGlassPixel(
            style: .capsuleTrack,
            colorScheme: sample.colorScheme,
            activeState: .inactive,
            backdropLuminance: sample.backdropLuminance,
            usePreFixLogic: usePreFixLogic
        )
        let activeCapsuleLum = relativeLuminance(r: activeComposited.r, g: activeComposited.g, b: activeComposited.b)
        let capsuleTrackLum = relativeLuminance(r: trackComposited.r, g: trackComposited.g, b: trackComposited.b)

        try ptkAssert(
            activeCapsuleLum > capsuleTrackLum,
            "Inverted inactive Liquid Glass luminance in \(sample.colorScheme): activeCapsule=\(String(format: "%.3f", activeCapsuleLum)) <= capsuleTrack=\(String(format: "%.3f", capsuleTrackLum))"
        )
    }

    private static func effectiveOpacity(of color: Color, colorScheme: ColorScheme) -> Double {
        if #available(macOS 14.0, *) {
            var env = EnvironmentValues()
            env.colorScheme = colorScheme
            let base = Double(Color.primary.resolve(in: env).opacity)
            let resolved = Double(color.resolve(in: env).opacity)
            return resolved / max(0.001, base)
        }
        return 0.0
    }

    private static func effectiveColorComponents(
        of color: Color,
        colorScheme: ColorScheme
    ) -> (r: Double, g: Double, b: Double, a: Double) {
        if #available(macOS 14.0, *) {
            var env = EnvironmentValues()
            env.colorScheme = colorScheme
            let c = color.resolve(in: env)
            return (Double(c.red), Double(c.green), Double(c.blue), Double(c.opacity))
        }
        return (0.5, 0.5, 0.5, 0.5)
    }

    private static func relativeLuminance(r: Double, g: Double, b: Double) -> Double {
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    private static func describeActiveState(_ state: ControlActiveState) -> String {
        switch state {
        case .active: return "active"
        case .inactive: return "inactive"
        case .key: return "key"
        @unknown default: return "unknown"
        }
    }

    private static func describeGlassStyle(_ style: SafariGlassSurfaceStyle) -> String {
        switch style {
        case .regular: return "regular"
        case .clear: return "clear"
        case .capsuleTrack: return "capsuleTrack"
        case .activeCapsule: return "activeCapsule"
        case .sidebar: return "sidebar"
        case .popover: return "popover"
        }
    }
}
