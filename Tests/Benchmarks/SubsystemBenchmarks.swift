import AppKit
import Foundation

// MARK: - Subsystem Benchmarks (B4 History Day-Bucketing + B6 Pixel Sampling)

@inline(__always)
private func nowNs() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
}

@inline(__always)
private func utf8ContainsCaseInsensitiveASCII(_ haystack: String, needleLower: [UInt8]) -> Bool {
    if needleLower.isEmpty { return true }
    let n = needleLower.count
    if let found = haystack.utf8.withContiguousStorageIfAvailable({ buf -> Bool in
        let count = buf.count
        if count < n { return false }
        let limit = count - n
        let first = needleLower[0]
        for i in 0...limit {
            var b0 = buf[i]
            if b0 >= 65 && b0 <= 90 { b0 &+= 32 }
            if b0 != first { continue }
            var matched = true
            var j = 1
            while j < n {
                var b = buf[i + j]
                if b >= 65 && b <= 90 { b &+= 32 }
                if b != needleLower[j] {
                    matched = false
                    break
                }
                j &+= 1
            }
            if matched { return true }
        }
        return false
    }) {
        return found
    }
    return haystack.lowercased().utf8.count >= n && haystack.range(of: String(decoding: needleLower, as: UTF8.self), options: .caseInsensitive) != nil
}

/// Baseline B6 pixel sampling algorithm (`tiffRepresentation` + `NSBitmapImageRep` + `colorAt`)
private func baselineImageHasNonTrivialContent(_ image: NSImage) -> Bool {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff)
    else { return false }
    let w = rep.pixelsWide
    let h = rep.pixelsHigh
    guard w >= 16, h >= 16 else { return false }
    var firstColor: NSColor?
    for gy in 1...4 {
        for gx in 1...4 {
            let x = (w * gx) / 5
            let y = (h * gy) / 5
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if let ref = firstColor {
                let diff = abs(c.redComponent - ref.redComponent)
                    + abs(c.greenComponent - ref.greenComponent)
                    + abs(c.blueComponent - ref.blueComponent)
                if diff > 0.04 {
                    return true
                }
            } else {
                firstColor = c
            }
        }
    }
    return false
}

/// Optimized 16x16 CGContext pixel sampling algorithm (B6)
private func fastImageHasNonTrivialContent(_ image: NSImage) -> Bool {
    let size = 16
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: &pixels,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return false }

    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: rect)
    } else {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()
    }

    var refR = 0, refG = 0, refB = 0
    var hasRef = false
    for gy in 1...4 {
        for gx in 1...4 {
            let x = (size * gx) / 5
            let y = (size * gy) / 5
            let idx = (y * size + x) * 4
            let r = Int(pixels[idx])
            let g = Int(pixels[idx + 1])
            let b = Int(pixels[idx + 2])
            if hasRef {
                if abs(r - refR) + abs(g - refG) + abs(b - refB) > 10 {
                    return true
                }
            } else {
                refR = r; refG = g; refB = b; hasRef = true
            }
        }
    }
    return false
}

private func makeTestImage(width: Int, height: Int, gradient: Bool) -> NSImage {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: width * 4,
        bitsPerPixel: 32
    )!
    if let data = rep.bitmapData {
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                if gradient {
                    data[idx] = UInt8((x * 255) / max(1, width - 1))
                    data[idx + 1] = UInt8((y * 255) / max(1, height - 1))
                    data[idx + 2] = 128
                    data[idx + 3] = 255
                } else {
                    data[idx] = 20
                    data[idx + 1] = 30
                    data[idx + 2] = 40
                    data[idx + 3] = 255
                }
            }
        }
    }
    let img = NSImage(size: NSSize(width: width, height: height))
    img.addRepresentation(rep)
    return img
}

@main
struct SubsystemBenchmarksMain {
    @MainActor
    static func main() {
        // MARK: - B4: History Day-Bucketing over 2,000 entries (x50 renders)
        let now = Date()
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let yesterdayStart = cal.date(byAdding: .day, value: -1, to: todayStart)!
        let todayRef = todayStart.timeIntervalSinceReferenceDate
        let yesterdayRef = yesterdayStart.timeIntervalSinceReferenceDate

        var entries: [HistoryEntry] = []
        entries.reserveCapacity(2000)
        for i in 0..<2000 {
            let offsetHours: Double
            if i < 400 {
                offsetHours = Double(i % 12) * -0.5 // Today
            } else if i < 900 {
                offsetHours = -24.0 - Double(i % 10) * 0.5 // Yesterday
            } else {
                offsetHours = -72.0 - Double(i) // Earlier
            }
            entries.append(HistoryEntry(
                title: "Page \(i) Swift Browser History",
                urlString: "https://site\(i % 100).example.com/item/\(i)",
                domain: "site\(i % 100).example.com",
                visitedAt: todayStart.addingTimeInterval(offsetHours * 3600.0 + 1800.0),
                visitCount: (i % 10) + 1
            ))
        }

        let queries = ["", "swift", "site42", "item/199", "browser"]

        let b4BaseStart = nowNs()
        var b4BaseSum = 0
        for r in 0..<50 {
            let q = queries[r % queries.count].lowercased()
            let filtered = q.isEmpty
                ? entries
                : entries.filter {
                    $0.title.lowercased().contains(q)
                        || $0.domain.lowercased().contains(q)
                        || $0.urlString.lowercased().contains(q)
                }
            var today: [HistoryEntry] = []
            var yesterday: [HistoryEntry] = []
            var earlier: [HistoryEntry] = []
            for e in filtered {
                if cal.isDateInToday(e.visitedAt) {
                    today.append(e)
                } else if cal.isDateInYesterday(e.visitedAt) {
                    yesterday.append(e)
                } else {
                    earlier.append(e)
                }
            }
            b4BaseSum &+= today.count &* 3 &+ yesterday.count &* 5 &+ earlier.count
        }
        let b4BaseNs = nowNs() &- b4BaseStart

        let b4OptStart = nowNs()
        var b4OptSum = 0
        for r in 0..<50 {
            let qBytes = Array(queries[r % queries.count].utf8)
            var today: [HistoryEntry] = []
            var yesterday: [HistoryEntry] = []
            var earlier: [HistoryEntry] = []
            for e in entries {
                if !qBytes.isEmpty {
                    let matched = utf8ContainsCaseInsensitiveASCII(e.title, needleLower: qBytes)
                        || utf8ContainsCaseInsensitiveASCII(e.domain, needleLower: qBytes)
                        || utf8ContainsCaseInsensitiveASCII(e.urlString, needleLower: qBytes)
                    if !matched { continue }
                }
                let t = e.visitedAt.timeIntervalSinceReferenceDate
                if t >= todayRef {
                    today.append(e)
                } else if t >= yesterdayRef {
                    yesterday.append(e)
                } else {
                    earlier.append(e)
                }
            }
            b4OptSum &+= today.count &* 3 &+ yesterday.count &* 5 &+ earlier.count
        }
        let b4OptNs = nowNs() &- b4OptStart
        precondition(b4BaseSum == b4OptSum, "B4 mismatch: \(b4BaseSum) != \(b4OptSum)")

        // MARK: - B6: 16x16 / 32x32 Pixel Sampling (1024x1024 image x 20 iterations)
        let gradImage = makeTestImage(width: 1024, height: 1024, gradient: true)
        let darkSolidImage = makeTestImage(width: 512, height: 512, gradient: false)

        let b6BaseStart = nowNs()
        var b6BaseTrue = 0
        for _ in 0..<20 {
            if baselineImageHasNonTrivialContent(gradImage) { b6BaseTrue += 1 }
            if baselineImageHasNonTrivialContent(darkSolidImage) { b6BaseTrue += 1 }
        }
        let b6BaseNs = nowNs() &- b6BaseStart

        let b6OptStart = nowNs()
        var b6OptTrue = 0
        for _ in 0..<20 {
            if fastImageHasNonTrivialContent(gradImage) { b6OptTrue += 1 }
            if fastImageHasNonTrivialContent(darkSolidImage) { b6OptTrue += 1 }
        }
        let b6OptNs = nowNs() &- b6OptStart
        let lumSample = StartPageBackgroundLuminance.perceivedLuminance(for: gradImage)
        precondition(b6BaseTrue == b6OptTrue && b6BaseTrue == 20, "B6 mismatch: \(b6BaseTrue) vs \(b6OptTrue)")
        precondition(lumSample > 0.1, "Expected positive luminance sample")

        let b4BaseMs = Double(b4BaseNs) / 1_000_000.0
        let b4OptMs = Double(b4OptNs) / 1_000_000.0
        let b6BaseMs = Double(b6BaseNs) / 1_000_000.0
        let b6OptMs = Double(b6OptNs) / 1_000_000.0

        let json = """
        {
          "b4_baseline_ms": \(String(format: "%.6f", b4BaseMs)),
          "b4_optimized_ms": \(String(format: "%.6f", b4OptMs)),
          "b4_speedup": \(String(format: "%.2f", b4BaseMs / max(0.0001, b4OptMs))),
          "b6_baseline_ms": \(String(format: "%.6f", b6BaseMs)),
          "b6_optimized_ms": \(String(format: "%.6f", b6OptMs)),
          "b6_speedup": \(String(format: "%.2f", b6BaseMs / max(0.0001, b6OptMs))),
          "b4_checksum": \(b4OptSum),
          "b6_luminance_sample": \(String(format: "%.4f", lumSample))
        }
        """
        print(json)
    }
}
