import AppKit
import Foundation

// Draws the MacTune icon: a graphite instrument face with a copper
// tachometer arc. No text, no gradients, no glow.

let outputDirectory = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "build/AppIcon.iconset"

try? FileManager.default.createDirectory(
    atPath: outputDirectory,
    withIntermediateDirectories: true,
    attributes: nil
)

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

func drawIcon(size: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    rep.size = NSSize(width: size, height: size)
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let cg = context.cgContext
    let s = CGFloat(size)

    // Body
    let inset = s * 0.035
    let bodyRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bodyPath = CGPath(
        roundedRect: bodyRect,
        cornerWidth: s * 0.225,
        cornerHeight: s * 0.225,
        transform: nil
    )
    cg.addPath(bodyPath)
    cg.setFillColor(color(0x1B1A18))
    cg.fillPath()

    cg.addPath(bodyPath)
    cg.setStrokeColor(color(0xFFFFFF, alpha: 0.075))
    cg.setLineWidth(max(1, s * 0.006))
    cg.strokePath()

    // Gauge geometry
    let center = CGPoint(x: s * 0.5, y: s * 0.485)
    let radius = s * 0.285
    let start = CGFloat.pi * 0.75
    let sweep = CGFloat.pi * 1.5
    let lineWidth = max(2, s * 0.042)

    // Track
    cg.setLineCap(.round)
    cg.setLineWidth(lineWidth)
    cg.setStrokeColor(color(0x3B3832))
    cg.addArc(center: center, radius: radius, startAngle: start, endAngle: start + sweep, clockwise: false)
    cg.strokePath()

    // Live arc, about two thirds of the sweep.
    let fraction: CGFloat = 0.63
    cg.setStrokeColor(color(0xC98A5A))
    cg.addArc(center: center, radius: radius, startAngle: start, endAngle: start + sweep * fraction, clockwise: false)
    cg.strokePath()

    // Tick marks
    for index in 0...27 {
        let angle = start + sweep * CGFloat(index) / 27.0
        let major = index % 4 == 0
        let outer = radius + s * 0.043
        let inner = outer - (major ? s * 0.030 : s * 0.016)
        cg.setStrokeColor(color(0xFFFFFF, alpha: major ? 0.34 : 0.16))
        cg.setLineWidth(max(1, s * (major ? 0.006 : 0.004)))
        cg.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
        cg.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
        cg.strokePath()
    }

    // Needle: makes the mark read as an instrument at small sizes.
    let tipAngle = start + sweep * fraction
    let tip = CGPoint(x: center.x + cos(tipAngle) * radius, y: center.y + sin(tipAngle) * radius)
    let needleEnd = CGPoint(
        x: center.x + cos(tipAngle) * radius * 0.82,
        y: center.y + sin(tipAngle) * radius * 0.82
    )
    cg.setLineCap(.round)
    cg.setLineWidth(max(1.5, s * 0.014))
    cg.setStrokeColor(color(0xE4DED3, alpha: 0.9))
    cg.move(to: center)
    cg.addLine(to: needleEnd)
    cg.strokePath()
    let dotRadius = max(1.5, s * 0.030)
    cg.setFillColor(color(0x1B1A18))
    cg.fillEllipse(in: CGRect(x: tip.x - dotRadius * 1.55, y: tip.y - dotRadius * 1.55,
                              width: dotRadius * 3.1, height: dotRadius * 3.1))
    cg.setFillColor(color(0xC98A5A))
    cg.fillEllipse(in: CGRect(x: tip.x - dotRadius, y: tip.y - dotRadius,
                              width: dotRadius * 2, height: dotRadius * 2))

    // Center spindle, quiet.
    cg.setFillColor(color(0x4A4640))
    let spindle = max(1, s * 0.017)
    cg.fillEllipse(in: CGRect(x: center.x - spindle, y: center.y - spindle,
                              width: spindle * 2, height: spindle * 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for variant in variants {
    guard let data = drawIcon(size: variant.pixels) else {
        fputs("Could not draw \(variant.name)\n", stderr)
        exit(1)
    }
    let path = (outputDirectory as NSString).appendingPathComponent(variant.name)
    do {
        try data.write(to: URL(fileURLWithPath: path))
    } catch {
        fputs("Could not write \(path): \(error)\n", stderr)
        exit(1)
    }
}

print("Icon set written to \(outputDirectory)")
