// Draws the app icon and writes a macOS .iconset folder.
// Usage: swift scripts/make-icon.swift Resources/AppIcon.iconset
// Then:  iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024

    // Background: rounded square with a warm gradient, inset like standard macOS icons.
    let bgRect = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bg = NSBezierPath(roundedRect: bgRect, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [
        NSColor(calibratedRed: 0.93, green: 0.52, blue: 0.33, alpha: 1),
        NSColor(calibratedRed: 0.70, green: 0.30, blue: 0.22, alpha: 1),
    ])!.draw(in: bg, angle: -90)

    // Terminal window.
    let termRect = NSRect(x: 210 * s, y: 250 * s, width: 604 * s, height: 480 * s)
    let term = NSBezierPath(roundedRect: termRect, xRadius: 48 * s, yRadius: 48 * s)
    NSColor(calibratedWhite: 0.11, alpha: 1).setFill()
    term.fill()

    // Title bar dots.
    let dotColors: [NSColor] = [.systemRed, .systemYellow, .systemGreen]
    for (i, color) in dotColors.enumerated() {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: (258 + CGFloat(i) * 52) * s, y: 664 * s, width: 30 * s, height: 30 * s)).fill()
    }

    // Prompt chevron ">".
    let chevron = NSBezierPath()
    chevron.move(to: NSPoint(x: 290 * s, y: 560 * s))
    chevron.line(to: NSPoint(x: 400 * s, y: 480 * s))
    chevron.line(to: NSPoint(x: 290 * s, y: 400 * s))
    chevron.lineWidth = 46 * s
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.52, alpha: 1).setStroke()
    chevron.stroke()

    // Cursor "_".
    NSColor(calibratedWhite: 0.92, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 440 * s, y: 380 * s, width: 130 * s, height: 40 * s),
                 xRadius: 14 * s, yRadius: 14 * s).fill()

    // Resume badge: white circle with a play triangle, bottom right.
    let badge = NSRect(x: 600 * s, y: 170 * s, width: 250 * s, height: 250 * s)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: badge).fill()
    let play = NSBezierPath()
    play.move(to: NSPoint(x: 690 * s, y: 235 * s))
    play.line(to: NSPoint(x: 690 * s, y: 355 * s))
    play.line(to: NSPoint(x: 790 * s, y: 295 * s))
    play.close()
    NSColor(calibratedRed: 0.80, green: 0.38, blue: 0.25, alpha: 1).setFill()
    play.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes: [(name: String, px: CGFloat)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    let data = drawIcon(size: px).representation(using: .png, properties: [:])!
    try data.write(to: outDir.appendingPathComponent("\(name).png"))
}
print("Wrote \(sizes.count) images to \(outDir.path)")
