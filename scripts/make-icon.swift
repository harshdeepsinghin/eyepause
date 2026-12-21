import AppKit
import CoreGraphics

// Renders AppIcon.icns sources: a deep-teal rounded square with a cream eye.
let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

let entries: [(Int, String)] = [
    (16, "icon_16x16"),
    (32, "icon_16x16@2x"),
    (32, "icon_32x32"),
    (64, "icon_32x32@2x"),
    (128, "icon_128x128"),
    (256, "icon_128x128@2x"),
    (256, "icon_256x256"),
    (512, "icon_256x256@2x"),
    (512, "icon_512x512"),
    (1024, "icon_512x512@2x"),
]

func drawIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }

    let s = CGFloat(pixelSize)
    let tile = CGRect(x: s * 0.055, y: s * 0.055, width: s * 0.89, height: s * 0.89)
    let corner = s * 0.225
    let tilePath = CGPath(roundedRect: tile, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Drop shadow under tile
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.05, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(tilePath)
    ctx.setFillColor(NSColor(calibratedRed: 0.05, green: 0.13, blue: 0.15, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Tile gradient
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let space = CGColorSpaceCreateDeviceRGB()
    let colors = [
        NSColor(calibratedRed: 0.115, green: 0.30, blue: 0.32, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.035, green: 0.10, blue: 0.13, alpha: 1).cgColor,
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: s * 0.15, y: s * 0.9),
            end: CGPoint(x: s * 0.85, y: s * 0.1),
            options: []
        )
    }
    // Soft glow behind the eye
    let glow = [
        NSColor(calibratedRed: 0.55, green: 0.91, blue: 0.80, alpha: 0.30).cgColor,
        NSColor(calibratedRed: 0.55, green: 0.91, blue: 0.80, alpha: 0.0).cgColor,
    ] as CFArray
    if let glowGradient = CGGradient(colorsSpace: space, colors: glow, locations: [0, 1]) {
        let center = CGPoint(x: s * 0.5, y: s * 0.5)
        ctx.drawRadialGradient(
            glowGradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: s * 0.42,
            options: []
        )
    }
    ctx.restoreGState()

    // Tile top highlight border
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
    ctx.setLineWidth(max(1, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    // Eye almond
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let left = CGPoint(x: s * 0.17, y: s * 0.5)
    let right = CGPoint(x: s * 0.83, y: s * 0.5)
    let cream = NSColor(calibratedRed: 0.93, green: 0.96, blue: 0.93, alpha: 1).cgColor
    let almond = CGMutablePath()
    almond.move(to: left)
    almond.addQuadCurve(to: right, control: CGPoint(x: s * 0.5, y: s * 0.88))
    almond.addQuadCurve(to: left, control: CGPoint(x: s * 0.5, y: s * 0.12))
    almond.closeSubpath()

    ctx.saveGState()
    ctx.setFillColor(cream)
    ctx.addPath(almond)
    ctx.fillPath()
    ctx.restoreGState()

    // Iris
    let irisColor = NSColor(calibratedRed: 0.08, green: 0.34, blue: 0.35, alpha: 1).cgColor
    ctx.setFillColor(irisColor)
    let irisRadius = s * 0.135
    ctx.fillEllipse(in: CGRect(x: center.x - irisRadius, y: center.y - irisRadius, width: irisRadius * 2, height: irisRadius * 2))

    // Pupil
    ctx.setFillColor(NSColor(calibratedRed: 0.03, green: 0.09, blue: 0.11, alpha: 1).cgColor)
    let pupilRadius = s * 0.062
    ctx.fillEllipse(in: CGRect(x: center.x - pupilRadius, y: center.y - pupilRadius, width: pupilRadius * 2, height: pupilRadius * 2))

    // Catchlight
    ctx.setFillColor(NSColor(calibratedRed: 0.90, green: 1.0, blue: 0.96, alpha: 0.95).cgColor)
    let lightRadius = s * 0.028
    ctx.fillEllipse(in: CGRect(
        x: center.x - s * 0.055,
        y: center.y + s * 0.035,
        width: lightRadius * 2,
        height: lightRadius * 2
    ))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (size, name) in entries {
    guard let data = drawIcon(pixelSize: size) else {
        fputs("Failed to render \(name)\n", stderr)
        exit(1)
    }
    let path = "\(outputDir)/\(name).png"
    try data.write(to: URL(fileURLWithPath: path))
}
print("Wrote \(entries.count) icon files to \(outputDir)")
