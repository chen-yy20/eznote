// Renders the app icon into an .icns file.
// Usage: swift scripts/make_icon.swift <output.icns>
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"
let noteColors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemTeal, .systemBlue, .systemPurple]

func render(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(size) / 1024
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: x * s, y: y * s, width: w * s, height: h * s)
    }

    // Body: Apple icon grid, 824pt squircle-ish rounded rect centered on a 1024 canvas.
    let body = NSBezierPath(roundedRect: r(100, 100, 824, 824), xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 24 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    NSColor.white.setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    NSGradient(colors: [NSColor(white: 1, alpha: 1), NSColor(white: 0.93, alpha: 1)])!
        .draw(in: body, angle: -90)

    // Header strip with the seven note colors.
    NSColor(white: 0.9, alpha: 1).setFill()
    r(100, 744, 824, 180).fill()
    NSColor(white: 0.82, alpha: 1).setFill()
    r(100, 742, 824, 3).fill()
    let dot: CGFloat = 62, gap: CGFloat = 30
    let total = dot * 7 + gap * 6
    for (i, c) in noteColors.enumerated() {
        let x = 512 - total / 2 + CGFloat(i) * (dot + gap)
        let d = i == 6 ? dot + 14 : dot
        c.setFill()
        NSBezierPath(ovalIn: r(x - (d - dot) / 2, 834 - d / 2, d, d)).fill()
    }

    // Markdown-ish content: a heading and a few text lines.
    let ink = NSColor(white: 0.18, alpha: 1)
    ink.setFill()
    NSBezierPath(roundedRect: r(200, 590, 460, 64), xRadius: 32 * s, yRadius: 32 * s).fill()
    let lineColor = NSColor(white: 0.62, alpha: 1)
    for (i, w) in [620.0, 540, 600].enumerated() {
        lineColor.setFill()
        NSBezierPath(roundedRect: r(200, 470 - CGFloat(i) * 92, CGFloat(w), 40), xRadius: 20 * s, yRadius: 20 * s).fill()
    }
    NSColor.systemPurple.setFill()
    NSBezierPath(roundedRect: r(200, 194, 300, 40), xRadius: 20 * s, yRadius: 20 * s).fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("EzNote.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let data = render(size: base * scale).representation(using: .png, properties: [:])!
        try data.write(to: iconset.appendingPathComponent(name))
    }
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output]
try task.run()
task.waitUntilExit()
exit(task.terminationStatus)
