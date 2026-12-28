import AppKit
import CoreGraphics
import Foundation

// Renders a macOS 26 Tahoe Safari-inspired Liquid Glass compass iconset and converts to .icns
let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}
let outputIcns = args[1]
let tmpIconset = NSTemporaryDirectory() + "Safarium-\(ProcessInfo.processInfo.processIdentifier).iconset"
try? FileManager.default.removeItem(atPath: tmpIconset)
try! FileManager.default.createDirectory(atPath: tmpIconset, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data {
    let s = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let margin = s * 0.08
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let corner = rect.width * 0.225

    // Outer white squircle card with subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.035, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28))
    let cardPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Subtle glass gradient on white squircle
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()
    let bgColors = [
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        CGColor(red: 0.91, green: 0.94, blue: 0.98, alpha: 1.0)
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: s/2, y: rect.maxY), end: CGPoint(x: s/2, y: rect.minY), options: [])
    ctx.restoreGState()

    // Inner blue compass dial
    let center = CGPoint(x: s / 2, y: s / 2)
    let radius = rect.width * 0.415
    let dialRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

    ctx.saveGState()
    ctx.addEllipse(in: dialRect)
    ctx.clip()
    let dialColors = [
        CGColor(red: 0.22, green: 0.78, blue: 1.0, alpha: 1.0),
        CGColor(red: 0.08, green: 0.50, blue: 0.98, alpha: 1.0),
        CGColor(red: 0.04, green: 0.34, blue: 0.86, alpha: 1.0)
    ] as CFArray
    let dialGrad = CGGradient(colorsSpace: colorSpace, colors: dialColors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(dialGrad, start: CGPoint(x: center.x, y: dialRect.maxY), end: CGPoint(x: center.x, y: dialRect.minY), options: [])

    // Subtle top specular liquid-glass highlight arc
    let sheenColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.32),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        sheenGrad,
        startCenter: CGPoint(x: center.x, y: center.y + radius * 0.45),
        startRadius: 0,
        endCenter: CGPoint(x: center.x, y: center.y + radius * 0.25),
        endRadius: radius * 0.95,
        options: []
    )
    ctx.restoreGState()

    // Compass degree tick marks
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    let tickCount = 72
    for i in 0..<tickCount {
        let angle = CGFloat(i) * (2.0 * .pi / CGFloat(tickCount))
        let isMajor = (i % 2 == 0)
        let outerR = radius * 0.93
        let innerR = radius * (isMajor ? 0.80 : 0.865)
        ctx.saveGState()
        ctx.rotate(by: angle)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: isMajor ? 0.92 : 0.58))
        ctx.setLineWidth(max(1.0, s * (isMajor ? 0.0065 : 0.0042)))
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 0, y: innerR))
        ctx.addLine(to: CGPoint(x: 0, y: outerR))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Compass needle rotated 45 deg northeast (classic Safari orientation)
    ctx.rotate(by: -.pi / 4.0)
    let needleLen = radius * 0.84
    let needleHalfW = radius * 0.135

    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.025, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))

    // North (red) half
    let north = CGMutablePath()
    north.move(to: CGPoint(x: 0, y: needleLen))
    north.addLine(to: CGPoint(x: needleHalfW, y: 0))
    north.addLine(to: CGPoint(x: -needleHalfW, y: 0))
    north.closeSubpath()
    ctx.addPath(north)
    ctx.setFillColor(CGColor(red: 0.98, green: 0.27, blue: 0.24, alpha: 1.0))
    ctx.fillPath()

    // South (white) half
    let south = CGMutablePath()
    south.move(to: CGPoint(x: 0, y: -needleLen))
    south.addLine(to: CGPoint(x: needleHalfW, y: 0))
    south.addLine(to: CGPoint(x: -needleHalfW, y: 0))
    south.closeSubpath()
    ctx.addPath(south)
    ctx.setFillColor(CGColor(red: 0.97, green: 0.97, blue: 0.99, alpha: 1.0))
    ctx.fillPath()

    // Center hub dot
    let hubR = radius * 0.055
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.setFillColor(CGColor(red: 0.88, green: 0.91, blue: 0.95, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: -hubR, y: -hubR, width: hubR * 2, height: hubR * 2))
    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in sizes {
    let data = renderIcon(pixelSize: px)
    try! data.write(to: URL(fileURLWithPath: tmpIconset).appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpIconset, "-o", outputIcns]
try! proc.run()
proc.waitUntilExit()
try? FileManager.default.removeItem(atPath: tmpIconset)
exit(proc.terminationStatus)
