import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Hex Color Helper

enum StartPageColorHelper {
    static func color(fromHex hex: String?) -> Color? {
        guard let raw = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let cleaned = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    static func deterministicColor(for seed: String) -> Color {
        let palette: [Color] = [
            Color(red: 0.04, green: 0.48, blue: 1.00),
            Color(red: 0.35, green: 0.34, blue: 0.84),
            Color(red: 0.19, green: 0.69, blue: 0.78),
            Color(red: 0.20, green: 0.74, blue: 0.44),
            Color(red: 0.96, green: 0.49, blue: 0.18),
            Color(red: 0.92, green: 0.27, blue: 0.38),
            Color(red: 0.56, green: 0.32, blue: 0.86),
            Color(red: 0.26, green: 0.46, blue: 0.74)
        ]
        var hash: UInt64 = 5381
        for byte in seed.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return palette[Int(hash % UInt64(palette.count))]
    }

    static let presetSwatches: [(name: String, hex: String)] = [
        ("系统蓝", "#007AFF"),
        ("深空灰", "#3A3A3C"),
        ("樱花粉", "#FB7299"),
        ("珊瑚橙", "#FF5E3A"),
        ("翡翠绿", "#28CD41"),
        ("紫罗兰", "#7D5FFF"),
        ("靛青", "#2932E1"),
        ("宝石红", "#FF2D55")
    ]

    struct FaviconAppearance: Sendable {
        let needsDarkBacking: Bool
        let isFullBleed: Bool
    }

    @MainActor
    private static var faviconAppearanceCache: [ObjectIdentifier: FaviconAppearance] = [:]

    /// Inspects a loaded website favicon once (16×16 bitmap sample) to guarantee
    /// crisp contrast in both Light & Dark modes:
    /// - Dark or colorful logos (e.g. Light-mode black GitHub Octocat) -> `#FFFFFF` squircle card (native Safari `01` style)
    /// - Bright white monochrome logos on transparent backing (e.g. Dark-mode white GitHub Octocat) -> `#24292F` dark card
    @MainActor
    static func faviconAppearance(for image: NSImage) -> FaviconAppearance {
        let key = ObjectIdentifier(image)
        if let cached = faviconAppearanceCache[key] {
            return cached
        }
        if faviconAppearanceCache.count > 256 {
            faviconAppearanceCache.removeAll(keepingCapacity: true)
        }

        let size = 16
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        var result = FaviconAppearance(needsDarkBacking: false, isFullBleed: false)

        if let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) {
            let rect = CGRect(x: 0, y: 0, width: size, height: size)
            if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                ctx.interpolationQuality = .low
                ctx.draw(cgImage, in: rect)
            } else {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
                image.draw(in: rect)
                NSGraphicsContext.restoreGraphicsState()
            }

            var weightedLum = 0.0
            var totalAlpha = 0.0
            var borderOpaqueCount = 0
            var borderTotalCount = 0

            for y in 0..<size {
                for x in 0..<size {
                    let i = (y * size + x) * 4
                    let r = Double(pixels[i]) / 255.0
                    let g = Double(pixels[i + 1]) / 255.0
                    let b = Double(pixels[i + 2]) / 255.0
                    let a = Double(pixels[i + 3]) / 255.0

                    let isBorder = (x == 0 || y == 0 || x == size - 1 || y == size - 1)
                    if isBorder {
                        borderTotalCount += 1
                        if a >= 0.85 { borderOpaqueCount += 1 }
                    }

                    if a > 0.12 {
                        let ur = min(1.0, r / a)
                        let ug = min(1.0, g / a)
                        let ub = min(1.0, b / a)
                        let lum = 0.299 * ur + 0.587 * ug + 0.114 * ub
                        weightedLum += lum * a
                        totalAlpha += a
                    }
                }
            }

            let isFullBleed = borderTotalCount > 0 && Double(borderOpaqueCount) / Double(borderTotalCount) >= 0.90
            let avgLum = totalAlpha > 0.001 ? (weightedLum / totalAlpha) : 0.0
            // Only use a dark backing for light/white monochrome logos on a transparent background
            let needsDarkBacking = !isFullBleed && avgLum >= 0.76
            result = FaviconAppearance(needsDarkBacking: needsDarkBacking, isFullBleed: isFullBleed)
        }

        faviconAppearanceCache[key] = result
        return result
    }

    @MainActor
    static func faviconBackingColor(for image: NSImage) -> Color {
        let appearance = faviconAppearance(for: image)
        return appearance.needsDarkBacking
            ? Color(red: 36.0 / 255.0, green: 41.0 / 255.0, blue: 47.0 / 255.0)
            : Color.white
    }
}

// MARK: - Custom Image & Luminance Cache

@MainActor
final class StartPageImageCache {
    static let shared = StartPageImageCache()
    private var cache: [String: NSImage] = [:]
    private var luminanceCache: [String: Double] = [:]

    func image(atPath path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        if let cached = cache[path] {
            return cached
        }
        guard FileManager.default.fileExists(atPath: path),
              let loaded = NSImage(contentsOfFile: path)
        else {
            return nil
        }
        cache[path] = loaded
        return loaded
    }

    func luminance(atPath path: String?) -> Double? {
        guard let path, !path.isEmpty else { return nil }
        if let cached = luminanceCache[path] {
            return cached
        }
        guard let img = image(atPath: path) else { return nil }
        let lum = StartPageBackgroundLuminance.perceivedLuminance(for: img)
        luminanceCache[path] = lum
        return lum
    }

    func invalidate(path: String) {
        cache.removeValue(forKey: path)
        luminanceCache.removeValue(forKey: path)
    }
}

// MARK: - Wallpaper Luminance Analysis (Auto Black / White Controls)

@MainActor
public enum StartPageBackgroundLuminance {
    /// Threshold below which a wallpaper is considered dark (requires white `.dark` controls).
    public static let darkThreshold: Double = 0.52

    /// Computes perceived luminance (`0.299R + 0.587G + 0.114B`) in `[0, 1]` from a fast 32×32 downsample,
    /// weighting the top toolbar strip (top 25% of image) at 55% and overall image at 45%.
    public static func perceivedLuminance(for image: NSImage) -> Double {
        let size = 32
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return 0.5
        }

        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: rect)
        } else {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }

        var topLumSum = 0.0
        var topWeightSum = 0.0
        var allLumSum = 0.0
        var allWeightSum = 0.0
        let topRows = size / 4 // Top 25% (toolbar / top chrome region; CGContext row 0 is bottom -> top is size-topRows..<size)

        for y in 0..<size {
            let isTopStrip = y >= (size - topRows)
            for x in 0..<size {
                let i = (y * size + x) * 4
                let a = Double(pixels[i + 3]) / 255.0
                guard a > 0.05 else { continue }
                let r = min(1.0, (Double(pixels[i]) / 255.0) / a)
                let g = min(1.0, (Double(pixels[i + 1]) / 255.0) / a)
                let b = min(1.0, (Double(pixels[i + 2]) / 255.0) / a)
                let lum = 0.299 * r + 0.587 * g + 0.114 * b

                allLumSum += lum * a
                allWeightSum += a
                if isTopStrip {
                    topLumSum += lum * a
                    topWeightSum += a
                }
            }
        }

        let allLum = allWeightSum > 0.001 ? (allLumSum / allWeightSum) : 0.5
        let topLum = topWeightSum > 0.001 ? (topLumSum / topWeightSum) : allLum
        return topLum * 0.55 + allLum * 0.45
    }

    /// Returns `.dark` (white controls) for dark wallpapers, `.light` (black controls) for bright wallpapers,
    /// or `nil` when no wallpaper is active (defer to system appearance).
    public static func adaptiveColorScheme(
        for config: StartPageConfig,
        systemColorScheme: ColorScheme
    ) -> ColorScheme? {
        guard config.showBackgroundImage, config.backgroundPreset != .minimalSystem else {
            return nil
        }
        if config.backgroundPreset == .customImage,
           let lum = StartPageImageCache.shared.luminance(atPath: config.customBackgroundImagePath)
        {
            return lum < darkThreshold ? .dark : .light
        }
        // Procedural presets match systemColorScheme (bright pastels in Light, deep rich tones in Dark).
        return systemColorScheme
    }
}

// MARK: - Full-Bleed Start Page Background View

public struct StartPageBackgroundView: View {
    @Environment(\.colorScheme) private var colorScheme
    public let config: StartPageConfig

    public init(config: StartPageConfig) {
        self.config = config
    }

    public var body: some View {
        Group {
            if !config.showBackgroundImage || config.backgroundPreset == .minimalSystem {
                // Genuine native macOS 26 Safari Start Page vibrancy surface:
                // renders desktop-tinted #DBDEE0 (Active Light) / #3E4143 (Active Dark)
                // and native neutral #EAEAEA (Inactive Light) / #313031 (Inactive Dark).
                SafariVisualEffectBackdrop(
                    material: .underWindowBackground,
                    blendingMode: .behindWindow,
                    state: .followsWindowActiveState
                )
            } else if config.backgroundPreset == .customImage,
                      let nsImage = StartPageImageCache.shared.image(atPath: config.customBackgroundImagePath)
            {
                GeometryReader { proxy in
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            } else {
                StartPageProceduralWallpaper(
                    preset: config.backgroundPreset == .customImage ? .tahoeGlass : config.backgroundPreset,
                    colorScheme: colorScheme
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}

// MARK: - Procedural macOS 26 Tahoe & Sequoia Wallpapers

public struct StartPageProceduralWallpaper: View {
    public let preset: StartPageBackgroundPreset
    public let colorScheme: ColorScheme

    public init(preset: StartPageBackgroundPreset, colorScheme: ColorScheme) {
        self.preset = preset
        self.colorScheme = colorScheme
    }

    public var body: some View {
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1)
            let h = max(proxy.size.height, 1)

            ZStack {
                baseGradient

                // Sculpted atmospheric glass ribbons / radial light pools using full-bleed UnitPoint centers
                // (ZERO .offset / .rotationEffect bounds shifting so no rectangular clip seam can ever appear!).
                switch preset {
                case .tahoeGlass, .customImage:
                    tahoeGlassOrbs(w: w, h: h)
                case .sequoiaDawn:
                    sequoiaDawnOrbs(w: w, h: h)
                case .pacificDusk:
                    pacificDuskOrbs(w: w, h: h)
                case .auroraMist:
                    auroraMistOrbs(w: w, h: h)
                case .midnightMesh:
                    midnightMeshOrbs(w: w, h: h)
                case .sandDunes:
                    sandDunesOrbs(w: w, h: h)
                case .minimalSystem:
                    EmptyView()
                }
            }
            .frame(width: w, height: h)
            .clipped()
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
    private func tahoeGlassOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        let diag = max(w, h)
        ZStack {
            RadialGradient(
                colors: [
                    Color(red: 0.18, green: 0.65, blue: 0.98).opacity(isDark ? 0.34 : 0.32),
                    .clear
                ],
                center: UnitPoint(x: 0.26, y: 0.28),
                startRadius: 10,
                endRadius: diag * 0.56
            )

            RadialGradient(
                colors: [
                    Color(red: 0.32, green: 0.85, blue: 0.86).opacity(isDark ? 0.24 : 0.28),
                    .clear
                ],
                center: UnitPoint(x: 0.78, y: 0.40),
                startRadius: 10,
                endRadius: diag * 0.50
            )

            RadialGradient(
                colors: [
                    Color(red: 0.45, green: 0.44, blue: 0.96).opacity(isDark ? 0.22 : 0.18),
                    .clear
                ],
                center: UnitPoint(x: 0.62, y: 0.82),
                startRadius: 10,
                endRadius: diag * 0.52
            )

            // Seamless full-bleed diagonal liquid specular sheen (zero rotated rectangle edge!)
            LinearGradient(
                colors: [.clear, Color.white.opacity(isDark ? 0.05 : 0.26), .clear],
                startPoint: UnitPoint(x: 0.0, y: 0.14),
                endPoint: UnitPoint(x: 1.0, y: 0.86)
            )
        }
    }

    @ViewBuilder
    private func sequoiaDawnOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        let diag = max(w, h)
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.98, green: 0.56, blue: 0.32).opacity(isDark ? 0.30 : 0.35), .clear],
                center: UnitPoint(x: 0.32, y: 0.30),
                startRadius: 10,
                endRadius: diag * 0.52
            )

            RadialGradient(
                colors: [Color(red: 0.90, green: 0.36, blue: 0.52).opacity(isDark ? 0.24 : 0.22), .clear],
                center: UnitPoint(x: 0.76, y: 0.56),
                startRadius: 10,
                endRadius: diag * 0.50
            )

            RadialGradient(
                colors: [Color(red: 0.16, green: 0.52, blue: 0.44).opacity(isDark ? 0.28 : 0.18), .clear],
                center: UnitPoint(x: 0.40, y: 0.84),
                startRadius: 10,
                endRadius: diag * 0.48
            )
        }
    }

    @ViewBuilder
    private func pacificDuskOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        let diag = max(w, h)
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.48, green: 0.36, blue: 0.98).opacity(isDark ? 0.34 : 0.26), .clear],
                center: UnitPoint(x: 0.28, y: 0.32),
                startRadius: 10,
                endRadius: diag * 0.54
            )

            RadialGradient(
                colors: [Color(red: 0.95, green: 0.42, blue: 0.62).opacity(isDark ? 0.28 : 0.24), .clear],
                center: UnitPoint(x: 0.74, y: 0.68),
                startRadius: 10,
                endRadius: diag * 0.50
            )
        }
    }

    @ViewBuilder
    private func auroraMistOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        let diag = max(w, h)
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.16, green: 0.86, blue: 0.64).opacity(isDark ? 0.28 : 0.26), .clear],
                center: UnitPoint(x: 0.30, y: 0.34),
                startRadius: 10,
                endRadius: diag * 0.52
            )

            RadialGradient(
                colors: [Color(red: 0.22, green: 0.68, blue: 0.95).opacity(isDark ? 0.26 : 0.24), .clear],
                center: UnitPoint(x: 0.72, y: 0.42),
                startRadius: 10,
                endRadius: diag * 0.50
            )

            RadialGradient(
                colors: [Color(red: 0.54, green: 0.42, blue: 0.94).opacity(isDark ? 0.22 : 0.18), .clear],
                center: UnitPoint(x: 0.56, y: 0.80),
                startRadius: 10,
                endRadius: diag * 0.48
            )
        }
    }

    @ViewBuilder
    private func midnightMeshOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        let diag = max(w, h)
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.26, green: 0.42, blue: 0.88).opacity(isDark ? 0.26 : 0.22), .clear],
                center: UnitPoint(x: 0.25, y: 0.30),
                startRadius: 10,
                endRadius: diag * 0.54
            )

            RadialGradient(
                colors: [Color(red: 0.48, green: 0.32, blue: 0.72).opacity(isDark ? 0.20 : 0.16), .clear],
                center: UnitPoint(x: 0.75, y: 0.74),
                startRadius: 10,
                endRadius: diag * 0.50
            )
        }
    }

    @ViewBuilder
    private func sandDunesOrbs(w: CGFloat, h: CGFloat) -> some View {
        let isDark = colorScheme == .dark
        let diag = max(w, h)
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.92, green: 0.68, blue: 0.42).opacity(isDark ? 0.28 : 0.34), .clear],
                center: UnitPoint(x: 0.32, y: 0.32),
                startRadius: 10,
                endRadius: diag * 0.54
            )

            RadialGradient(
                colors: [Color(red: 0.82, green: 0.48, blue: 0.36).opacity(isDark ? 0.22 : 0.22), .clear],
                center: UnitPoint(x: 0.74, y: 0.72),
                startRadius: 10,
                endRadius: diag * 0.50
            )
        }
    }
}

// MARK: - Wallpaper Thumbnail Swatch

struct StartPageWallpaperSwatch: View {
    @Environment(\.colorScheme) private var colorScheme
    let preset: StartPageBackgroundPreset
    let customImagePath: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if preset == .customImage,
                   let img = StartPageImageCache.shared.image(atPath: customImagePath)
                {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else if preset == .customImage {
                    ZStack {
                        (colorScheme == .dark
                            ? Color(red: 58.0 / 255.0, green: 58.0 / 255.0, blue: 60.0 / 255.0)
                            : Color(red: 216.0 / 255.0, green: 216.0 / 255.0, blue: 220.0 / 255.0))
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.72))
                    }
                } else if preset == .minimalSystem {
                    ZStack {
                        SafariColors.startPageBackground
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    StartPageProceduralWallpaper(preset: preset, colorScheme: colorScheme)
                }
            }
            .frame(width: 100, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? SafariColors.controlAccent : SafariColors.capsuleBorder,
                        lineWidth: isSelected ? 2.5 : 0.5
                    )
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white, SafariColors.controlAccent)
                        .padding(5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(preset.displayName)
    }
}

// MARK: - Local Image File Picker

@MainActor
enum StartPageBackgroundPicker {
    static func chooseCustomImage(completion: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "选择起始页背景图像"
        panel.prompt = "选择"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic, .webP]

        if panel.runModal() == .OK, let url = panel.url {
            StartPageImageCache.shared.invalidate(path: url.path)
            completion(url.path)
        }
    }
}
