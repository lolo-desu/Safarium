import AppKit
import SwiftUI

/// Zero-TIFF stack-allocated `CGContext` pixel sampler for thumbnail validation and wallpaper luminance.
public enum ImagePixelSampler {
    public static func withSampledRGBA<R>(_ image: NSImage, size: Int, _ body: (UnsafeBufferPointer<UInt8>) -> R) -> R? {
        guard size > 0 else { return nil }
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: size * size * 4) { buf in
            buf.initialize(repeating: 0)
            guard let ctx = CGContext(data: buf.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let rect = CGRect(x: 0, y: 0, width: size, height: size)
            if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) { ctx.interpolationQuality = .low; ctx.draw(cg, in: rect) }
            else { NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false); image.draw(in: rect); NSGraphicsContext.restoreGraphicsState() }
            return body(UnsafeBufferPointer(buf))
        }
    }
    public static func sampleRGBA(_ image: NSImage, size: Int) -> [UInt8]? { withSampledRGBA(image, size: size) { Array($0) } }
    public static func hasNonTrivialContent(_ image: NSImage) -> Bool {
        guard image.size.width >= 16, image.size.height >= 16 else { return false }
        return withSampledRGBA(image, size: 16) { px in
            var hasRef = false, refR = 0, refG = 0, refB = 0
            for i in stride(from: 0, to: 16 * 16 * 4, by: 4) {
                let a = Int(px[i + 3]); guard a > 12 else { continue }
                let r = min(255, (Int(px[i]) * 255) / a), g = min(255, (Int(px[i + 1]) * 255) / a), b = min(255, (Int(px[i + 2]) * 255) / a)
                if hasRef { if abs(r - refR) + abs(g - refG) + abs(b - refB) > 10 { return true } } else { refR = r; refG = g; refB = b; hasRef = true }
            }
            return false
        } ?? false
    }
}

@MainActor
public enum StartPageBackgroundLuminance {
    public static let darkThreshold: Double = 0.52
    private static var pathLuminanceCache: [String: Double] = [:]
    public static func invalidateCache(forPath path: String) { pathLuminanceCache.removeValue(forKey: path) }
    public static func perceivedLuminance(for image: NSImage) -> Double {
        let size = 32
        return ImagePixelSampler.withSampledRGBA(image, size: size) { px in
            var topSum = 0.0, topW = 0.0, allSum = 0.0, allW = 0.0, topStart = size - (size / 4)
            for y in 0..<size {
                let isTop = y >= topStart, row = y * size * 4
                for x in 0..<size {
                    let i = row + x * 4, a = Double(px[i + 3]) / 255.0; guard a > 0.05 else { continue }
                    let lum = 0.299 * min(1.0, (Double(px[i]) / 255.0) / a) + 0.587 * min(1.0, (Double(px[i + 1]) / 255.0) / a) + 0.114 * min(1.0, (Double(px[i + 2]) / 255.0) / a)
                    allSum += lum * a; allW += a; if isTop { topSum += lum * a; topW += a }
                }
            }
            let allLum = allW > 0.001 ? (allSum / allW) : 0.5
            return (topW > 0.001 ? (topSum / topW) : allLum) * 0.55 + allLum * 0.45
        } ?? 0.5
    }
    public static func luminance(atPath path: String?) -> Double? {
        guard let path, !path.isEmpty else { return nil }; if let c = pathLuminanceCache[path] { return c }
        guard FileManager.default.fileExists(atPath: path), let img = NSImage(contentsOfFile: path) else { return nil }
        if pathLuminanceCache.count >= 32 { pathLuminanceCache.removeAll(keepingCapacity: true) }
        let lum = perceivedLuminance(for: img); pathLuminanceCache[path] = lum; return lum
    }
    public static func adaptiveColorScheme(for config: StartPageConfig, systemColorScheme: ColorScheme) -> ColorScheme? {
        guard config.showBackgroundImage, config.backgroundPreset != .minimalSystem else { return nil }
        if config.backgroundPreset == .customImage, let lum = luminance(atPath: config.customBackgroundImagePath) { return lum < darkThreshold ? .dark : .light }
        return systemColorScheme
    }
}
