import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum StartPageColorHelper {
    static func color(fromHex hex: String?) -> Color? {
        guard let raw = hex?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let cleaned = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard cleaned.count == 6, let v = UInt64(cleaned, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    private static let palette: [Color] = [
        Color(red: 0.04, green: 0.48, blue: 1.00), Color(red: 0.35, green: 0.34, blue: 0.84),
        Color(red: 0.19, green: 0.69, blue: 0.78), Color(red: 0.20, green: 0.74, blue: 0.44),
        Color(red: 0.96, green: 0.49, blue: 0.18), Color(red: 0.92, green: 0.27, blue: 0.38),
        Color(red: 0.56, green: 0.32, blue: 0.86), Color(red: 0.26, green: 0.46, blue: 0.74)
    ]

    static func deterministicColor(for seed: String) -> Color {
        var h: UInt64 = 5381; for b in seed.utf8 { h = ((h << 5) &+ h) &+ UInt64(b) }; return palette[Int(h % UInt64(palette.count))]
    }

    static let presetSwatches: [(name: String, hex: String)] = [
        ("系统蓝", "#007AFF"), ("深空灰", "#3A3A3C"), ("樱花粉", "#FB7299"), ("珊瑚橙", "#FF5E3A"),
        ("翡翠绿", "#28CD41"), ("紫罗兰", "#7D5FFF"), ("靛青", "#2932E1"), ("宝石红", "#FF2D55")
    ]

    struct FaviconAppearance: Sendable { let needsDarkBacking, isFullBleed: Bool }
    @MainActor private static var faviconAppearanceCache: [ObjectIdentifier: FaviconAppearance] = [:]
    private static let darkBackingColor = Color(red: 36 / 255, green: 41 / 255, blue: 47 / 255)

    @MainActor static func faviconAppearance(for image: NSImage) -> FaviconAppearance {
        let key = ObjectIdentifier(image); if let cached = faviconAppearanceCache[key] { return cached }
        if faviconAppearanceCache.count > 256 { faviconAppearanceCache.removeAll(keepingCapacity: true) }
        let size = 16
        let result = ImagePixelSampler.withSampledRGBA(image, size: size) { px -> FaviconAppearance in
            var lumSum = 0.0, alphaSum = 0.0, borderOpaque = 0, borderTotal = 0
            for y in 0..<size {
                for x in 0..<size {
                    let i = (y * size + x) * 4, a = Double(px[i + 3]) / 255.0
                    if x == 0 || y == 0 || x == size - 1 || y == size - 1 { borderTotal += 1; if a >= 0.85 { borderOpaque += 1 } }
                    guard a > 0.12 else { continue }
                    let r = min(1, (Double(px[i]) / 255) / a), g = min(1, (Double(px[i + 1]) / 255) / a), b = min(1, (Double(px[i + 2]) / 255) / a)
                    lumSum += (0.299 * r + 0.587 * g + 0.114 * b) * a; alphaSum += a
                }
            }
            let fullBleed = borderTotal > 0 && Double(borderOpaque) / Double(borderTotal) >= 0.90
            return FaviconAppearance(needsDarkBacking: !fullBleed && (alphaSum > 0.001 ? lumSum / alphaSum : 0.0) >= 0.76, isFullBleed: fullBleed)
        } ?? FaviconAppearance(needsDarkBacking: false, isFullBleed: false)
        faviconAppearanceCache[key] = result; return result
    }

    @MainActor static func faviconBackingColor(for image: NSImage) -> Color { faviconAppearance(for: image).needsDarkBacking ? darkBackingColor : .white }
}

@MainActor
final class StartPageImageCache {
    static let shared = StartPageImageCache()
    private var cache: [String: NSImage] = [:]
    func image(atPath path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }; if let c = cache[path] { return c }
        guard FileManager.default.fileExists(atPath: path), let img = NSImage(contentsOfFile: path) else { return nil }
        cache[path] = img; return img
    }
    func luminance(atPath path: String?) -> Double? { StartPageBackgroundLuminance.luminance(atPath: path) }
    func invalidate(path: String) { cache.removeValue(forKey: path); StartPageBackgroundLuminance.invalidateCache(forPath: path) }
}

public struct StartPageBackgroundView: View {
    @Environment(\.colorScheme) private var colorScheme
    public let config: StartPageConfig
    public init(config: StartPageConfig) { self.config = config }
    public var body: some View {
        Group {
            if !config.showBackgroundImage || config.backgroundPreset == .minimalSystem {
                SafariVisualEffectBackdrop(material: .underWindowBackground, blendingMode: .behindWindow, state: .followsWindowActiveState)
            } else if config.backgroundPreset == .customImage, let nsImage = StartPageImageCache.shared.image(atPath: config.customBackgroundImagePath) {
                GeometryReader { p in Image(nsImage: nsImage).resizable().aspectRatio(contentMode: .fill).frame(width: p.size.width, height: p.size.height).clipped() }
            } else {
                StartPageProceduralWallpaper(preset: config.backgroundPreset == .customImage ? .tahoeGlass : config.backgroundPreset, colorScheme: colorScheme)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
    }
}

public struct StartPageProceduralWallpaper: View {
    public let preset: StartPageBackgroundPreset; public let colorScheme: ColorScheme
    public init(preset: StartPageBackgroundPreset, colorScheme: ColorScheme) { self.preset = preset; self.colorScheme = colorScheme }
    private typealias RGB = (Double, Double, Double)
    private typealias Orb = (r: Double, g: Double, b: Double, d: Double, l: Double, ux: CGFloat, uy: CGFloat, rad: CGFloat)
    private struct Spec { let dark, light: [RGB]; let start, end: UnitPoint; let orbs: [Orb]; let sheen: Bool }
    private static let specs: [StartPageBackgroundPreset: Spec] = [
        .tahoeGlass: Spec(dark: [(0.06, 0.11, 0.21), (0.08, 0.15, 0.24), (0.11, 0.12, 0.18)], light: [(0.85, 0.91, 0.98), (0.89, 0.94, 0.97), (0.93, 0.94, 0.96)], start: .topLeading, end: .bottomTrailing,
                          orbs: [(0.18, 0.65, 0.98, 0.34, 0.32, 0.26, 0.28, 0.56), (0.32, 0.85, 0.86, 0.24, 0.28, 0.78, 0.40, 0.50), (0.45, 0.44, 0.96, 0.22, 0.18, 0.62, 0.82, 0.52)], sheen: true),
        .sequoiaDawn: Spec(dark: [(0.18, 0.11, 0.15), (0.24, 0.15, 0.14), (0.09, 0.13, 0.13)], light: [(0.98, 0.88, 0.82), (0.96, 0.82, 0.78), (0.84, 0.89, 0.87)], start: .topLeading, end: .bottomTrailing,
                           orbs: [(0.98, 0.56, 0.32, 0.30, 0.35, 0.32, 0.30, 0.52), (0.90, 0.36, 0.52, 0.24, 0.22, 0.76, 0.56, 0.50), (0.16, 0.52, 0.44, 0.28, 0.18, 0.40, 0.84, 0.48)], sheen: false),
        .pacificDusk: Spec(dark: [(0.07, 0.09, 0.22), (0.17, 0.10, 0.26), (0.14, 0.08, 0.18)], light: [(0.78, 0.84, 0.96), (0.88, 0.82, 0.94), (0.95, 0.85, 0.88)], start: .top, end: .bottom,
                           orbs: [(0.48, 0.36, 0.98, 0.34, 0.26, 0.28, 0.32, 0.54), (0.95, 0.42, 0.62, 0.28, 0.24, 0.74, 0.68, 0.50)], sheen: false),
        .auroraMist: Spec(dark: [(0.04, 0.12, 0.16), (0.06, 0.18, 0.19), (0.09, 0.10, 0.19)], light: [(0.82, 0.95, 0.93), (0.84, 0.92, 0.96), (0.89, 0.88, 0.97)], start: .topLeading, end: .bottomTrailing,
                          orbs: [(0.16, 0.86, 0.64, 0.28, 0.26, 0.30, 0.34, 0.52), (0.22, 0.68, 0.95, 0.26, 0.24, 0.72, 0.42, 0.50), (0.54, 0.42, 0.94, 0.22, 0.18, 0.56, 0.80, 0.48)], sheen: false),
        .midnightMesh: Spec(dark: [(0.07, 0.08, 0.12), (0.10, 0.11, 0.16), (0.07, 0.07, 0.09)], light: [(0.86, 0.88, 0.93), (0.90, 0.91, 0.95), (0.88, 0.89, 0.92)], start: .topLeading, end: .bottomTrailing,
                            orbs: [(0.26, 0.42, 0.88, 0.26, 0.22, 0.25, 0.30, 0.54), (0.48, 0.32, 0.72, 0.20, 0.16, 0.75, 0.74, 0.50)], sheen: false),
        .sandDunes: Spec(dark: [(0.19, 0.15, 0.12), (0.24, 0.18, 0.14), (0.13, 0.11, 0.10)], light: [(0.97, 0.93, 0.87), (0.94, 0.88, 0.80), (0.91, 0.85, 0.79)], start: .topLeading, end: .bottomTrailing,
                         orbs: [(0.92, 0.68, 0.42, 0.28, 0.34, 0.32, 0.32, 0.54), (0.82, 0.48, 0.36, 0.22, 0.22, 0.74, 0.72, 0.50)], sheen: false)
    ]
    public var body: some View {
        let isDark = colorScheme == .dark, key: StartPageBackgroundPreset = preset == .customImage ? .tahoeGlass : preset
        GeometryReader { proxy in
            let w = max(proxy.size.width, 1), h = max(proxy.size.height, 1), diag = max(w, h)
            ZStack {
                if let s = Self.specs[key] {
                    LinearGradient(colors: (isDark ? s.dark : s.light).map { Color(red: $0.0, green: $0.1, blue: $0.2) }, startPoint: s.start, endPoint: s.end)
                    ForEach(Array(s.orbs.enumerated()), id: \.offset) { _, o in
                        RadialGradient(colors: [Color(red: o.r, green: o.g, blue: o.b).opacity(isDark ? o.d : o.l), .clear], center: UnitPoint(x: o.ux, y: o.uy), startRadius: 10, endRadius: diag * o.rad)
                    }
                    if s.sheen { LinearGradient(colors: [.clear, Color.white.opacity(isDark ? 0.05 : 0.26), .clear], startPoint: UnitPoint(x: 0, y: 0.14), endPoint: UnitPoint(x: 1, y: 0.86)) }
                } else { SafariColors.startPageBackground }
            }.frame(width: w, height: h).clipped()
        }
    }
}

struct StartPageWallpaperSwatch: View {
    @Environment(\.colorScheme) private var colorScheme
    let preset: StartPageBackgroundPreset; let customImagePath: String?; let isSelected: Bool; let action: () -> Void
    private static let placeholderBg = SafariColors.dyn(0xD8D8DC, 0x3A3A3C)
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            ZStack {
                if preset == .customImage, let img = StartPageImageCache.shared.image(atPath: customImagePath) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                else if preset == .customImage { Self.placeholderBg; Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.primary.opacity(0.72)) }
                else if preset == .minimalSystem { SafariColors.startPageBackground; Image(systemName: "circle.lefthalf.filled").font(.system(size: 18)).foregroundStyle(.secondary) }
                else { StartPageProceduralWallpaper(preset: preset, colorScheme: colorScheme) }
            }
            .frame(width: 100, height: 80).clipShape(shape)
            .overlay { shape.strokeBorder(isSelected ? SafariColors.controlAccent : SafariColors.capsuleBorder, lineWidth: isSelected ? 2.5 : 0.5) }
            .overlay(alignment: .bottomTrailing) { if isSelected { Image(systemName: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white, SafariColors.controlAccent).padding(5) } }
            .contentShape(shape)
        }.buttonStyle(.plain).help(preset.displayName)
    }
}

@MainActor
enum StartPageBackgroundPicker {
    static func chooseCustomImage(completion: @escaping (String) -> Void) {
        let p = NSOpenPanel(); p.title = "选择起始页背景图像"; p.prompt = "选择"
        p.allowsMultipleSelection = false; p.canChooseDirectories = false; p.canChooseFiles = true; p.allowedContentTypes = [.image, .png, .jpeg, .heic, .webP]
        if p.runModal() == .OK, let url = p.url { StartPageImageCache.shared.invalidate(path: url.path); completion(url.path) }
    }
}
