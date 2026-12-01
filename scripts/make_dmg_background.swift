// Renders the DMG window background (drag arrow + first-launch instructions).
// Usage: swift scripts/make_dmg_background.swift <output.png> [scale]
// Layout must match the icon positions in make_dmg.sh: app at (170, 150), Applications at (490, 150),
// instructions file at (570, 318).
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "background.png"
let scale = CommandLine.arguments.count > 2 ? CGFloat(Double(CommandLine.arguments[2]) ?? 1) : 1
let width: CGFloat = 660, height: CGFloat = 440

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Finder coordinates are top-left based; flip so the layout reads naturally.
let flip = NSAffineTransform()
flip.translateX(by: 0, yBy: height)
flip.scaleX(by: 1, yBy: -1)
flip.concat()

// Plain white so the scroller gutter Finder leaves beside the picture blends in.
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

func text(_ s: String, at p: NSPoint, size: CGFloat, weight: NSFont.Weight = .regular,
          color: NSColor = NSColor(white: 0.2, alpha: 1), center: Bool = false) {
    let style = NSMutableParagraphStyle()
    style.alignment = center ? .center : .left
    let str = NSAttributedString(string: s, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
        .paragraphStyle: style,
    ])
    let w: CGFloat = center ? width : width - p.x - 20
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: center ? 0 : p.x, yBy: p.y)
    t.scaleX(by: 1, yBy: -1)
    t.concat()
    str.draw(in: NSRect(x: 0, y: -size * 1.4, width: w, height: size * 1.6))
    NSGraphicsContext.restoreGraphicsState()
}

text("把 EzNote 拖到「应用程序」文件夹", at: NSPoint(x: 0, y: 46), size: 17, weight: .semibold, center: true)

// Arrow between the two icons.
let accent = NSColor.systemPurple
accent.setStroke()
let shaft = NSBezierPath()
shaft.lineWidth = 5
shaft.lineCapStyle = .round
shaft.move(to: NSPoint(x: 262, y: 150))
shaft.line(to: NSPoint(x: 388, y: 150))
shaft.stroke()
accent.setFill()
let head = NSBezierPath()
head.move(to: NSPoint(x: 400, y: 150))
head.line(to: NSPoint(x: 380, y: 137))
head.line(to: NSPoint(x: 380, y: 163))
head.close()
head.fill()

// First-launch instructions panel.
let panel = NSBezierPath(roundedRect: NSRect(x: 28, y: 262, width: 470, height: 150), xRadius: 12, yRadius: 12)
NSColor(white: 0.965, alpha: 1).setFill()
panel.fill()
NSColor(white: 0.82, alpha: 1).setStroke()
panel.lineWidth = 1
panel.stroke()

text("首次打开被拦截（提示“未打开 EzNote”）？", at: NSPoint(x: 48, y: 280), size: 14, weight: .semibold)
let steps = [
    "1.  在提示框中点「完成」，不要点「移到废纸篓」",
    "2.  打开「系统设置 → 隐私与安全性」，滚动到底部",
    "3.  在 EzNote 一栏点「仍要打开」，输入密码确认",
    "也可以用终端命令放行，见右侧「安装说明」 →",
]
for (i, s) in steps.enumerated() {
    let isAlt = i == steps.count - 1
    text(s, at: NSPoint(x: 48, y: 310 + CGFloat(i) * 23), size: 12.5,
         color: isAlt ? NSColor(white: 0.45, alpha: 1) : NSColor(white: 0.25, alpha: 1))
}

NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
