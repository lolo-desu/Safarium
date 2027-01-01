import AppKit

// Renders a macOS 26 Tahoe Safari-inspired Liquid Glass compass iconset and converts to .icns
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output.icns>\n", stderr)
    exit(1)
}
let outputIcns = CommandLine.arguments[1]
let fm = FileManager.default
let tmpIconset = NSTemporaryDirectory() + "Safarium-\(ProcessInfo.processInfo.processIdentifier).iconset"
try? fm.removeItem(atPath: tmpIconset)
try! fm.createDirectory(atPath: tmpIconset, withIntermediateDirectories: true)

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }

func renderIcon(pixelSize: Int) -> Data {
    let s = CGFloat(pixelSize), cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: pixelSize, height: pixelSize, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setAllowsAntialiasing(true); ctx.setShouldAntialias(true)
    let grad: ([CGColor], [CGFloat]) -> CGGradient = { CGGradient(colorsSpace: cs, colors: $0 as CFArray, locations: $1)! }
    let margin = s * 0.08, rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let cardPath = CGPath(roundedRect: rect, cornerWidth: rect.width * 0.225, cornerHeight: rect.width * 0.225, transform: nil)

    // Outer white squircle card with subtle drop shadow & glass gradient
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.035, color: rgba(0, 0, 0, 0.28))
    ctx.addPath(cardPath); ctx.setFillColor(rgba(0.97, 0.98, 1.0)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(cardPath); ctx.clip()
    ctx.drawLinearGradient(grad([rgba(1, 1, 1), rgba(0.91, 0.94, 0.98)], [0, 1]), start: CGPoint(x: s / 2, y: rect.maxY), end: CGPoint(x: s / 2, y: rect.minY), options: [])
    ctx.restoreGState()

    // Inner blue compass dial + top specular liquid-glass highlight
    let center = CGPoint(x: s / 2, y: s / 2), radius = rect.width * 0.415
    let dialRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    ctx.saveGState()
    ctx.addEllipse(in: dialRect); ctx.clip()
    ctx.drawLinearGradient(grad([rgba(0.22, 0.78, 1), rgba(0.08, 0.50, 0.98), rgba(0.04, 0.34, 0.86)], [0, 0.55, 1]), start: CGPoint(x: center.x, y: dialRect.maxY), end: CGPoint(x: center.x, y: dialRect.minY), options: [])
    ctx.drawRadialGradient(grad([rgba(1, 1, 1, 0.32), rgba(1, 1, 1, 0)], [0, 1]), startCenter: CGPoint(x: center.x, y: center.y + radius * 0.45), startRadius: 0, endCenter: CGPoint(x: center.x, y: center.y + radius * 0.25), endRadius: radius * 0.95, options: [])
    ctx.restoreGState()

    // Compass degree tick marks
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    for i in 0..<72 {
        let isMajor = (i % 2 == 0)
        ctx.saveGState()
        ctx.rotate(by: CGFloat(i) * (2.0 * .pi / 72.0))
        ctx.setStrokeColor(rgba(1, 1, 1, isMajor ? 0.92 : 0.58))
        ctx.setLineWidth(max(1.0, s * (isMajor ? 0.0065 : 0.0042)))
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 0, y: radius * (isMajor ? 0.80 : 0.865)))
        ctx.addLine(to: CGPoint(x: 0, y: radius * 0.93))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Compass needle rotated 45 deg northeast (North red, South white) + center hub
    ctx.rotate(by: -.pi / 4.0)
    let needleLen = radius * 0.84, needleHalfW = radius * 0.135, hubR = radius * 0.055
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.025, color: rgba(0, 0, 0, 0.35))
    for (tipY, color) in [(needleLen, rgba(0.98, 0.27, 0.24)), (-needleLen, rgba(0.97, 0.97, 0.99))] {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: tipY)); p.addLine(to: CGPoint(x: needleHalfW, y: 0)); p.addLine(to: CGPoint(x: -needleHalfW, y: 0)); p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(color); ctx.fillPath()
    }
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.setFillColor(rgba(0.88, 0.91, 0.95))
    ctx.fillEllipse(in: CGRect(x: -hubR, y: -hubR, width: hubR * 2, height: hubR * 2))
    ctx.restoreGState()

    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

for (name, px) in [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256), ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
] {
    try! renderIcon(pixelSize: px).write(to: URL(fileURLWithPath: tmpIconset).appendingPathComponent(name))
}
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpIconset, "-o", outputIcns]
try! proc.run(); proc.waitUntilExit()
try? fm.removeItem(atPath: tmpIconset)
exit(proc.terminationStatus)
