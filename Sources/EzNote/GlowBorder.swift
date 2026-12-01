import SwiftUI
import QuartzCore

/// Draws an animated iridescent halo around a window, outside its bounds, while it is key.
/// The halo lives in a transparent, click-through child window ordered below the parent.
@MainActor
final class GlowController {
    /// How far the halo window extends beyond the parent on each side.
    static let margin: CGFloat = 20

    private let view = GlowView()
    private let halo: NSWindow
    private weak var parent: NSWindow?
    private var observers: [NSObjectProtocol] = []

    init() {
        halo = HaloWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        halo.isOpaque = false
        halo.backgroundColor = .clear
        halo.hasShadow = false
        halo.ignoresMouseEvents = true
        halo.isReleasedWhenClosed = false
        halo.contentView = view
    }

    var color: Color = .blue {
        didSet { if color != oldValue { view.color = NSColor(color) } }
    }

    func attach(to window: NSWindow) {
        guard parent !== window else { return sync() }
        detach()
        parent = window
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
            NSWindow.didResizeNotification, NSWindow.didMoveNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sync() }
            }
        }
        window.addChildWindow(halo, ordered: .below)
        view.color = NSColor(color)
        sync()
    }

    /// Re-reads frame, level, opacity and key state from the parent window.
    func sync() {
        guard let parent else { return }
        let m = Self.margin
        halo.setFrame(parent.frame.insetBy(dx: -m, dy: -m), display: false)
        halo.level = parent.level
        halo.alphaValue = parent.alphaValue
        halo.collectionBehavior = parent.collectionBehavior.union(.ignoresCycle)
        view.setActive(parent.isKeyWindow)
    }

    private func detach() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        parent?.removeChildWindow(halo)
        parent = nil
    }
}

/// AppKit would push the halo back on screen when the parent hangs past a screen edge,
/// shifting it off the parent; it must always track the parent exactly.
private final class HaloWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Layer-based halo: a rotating conic gradient masked by a pre-rendered ring.
/// The rotation runs in the render server, so the app does no per-frame work.
private final class GlowView: NSView {
    /// Matches the system window corner radius.
    private static let cornerRadius: CGFloat = 15
    private static let period: CFTimeInterval = 4
    private static let spinKey = "spin"

    private let container = CALayer()
    private let gradient = CAGradientLayer()
    private let ringMask = CALayer()
    private var active = false
    private var maskSize: CGSize = .zero

    var color: NSColor = .systemBlue {
        didSet { gradient.colors = Self.shades(of: color).map(\.cgColor) }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(container)
        container.mask = ringMask
        container.opacity = 0
        container.addSublayer(gradient)
        gradient.type = .conic
        gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        gradient.colors = Self.shades(of: color).map(\.cgColor)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.frame = bounds
        ringMask.frame = bounds
        let side = hypot(bounds.width, bounds.height)
        gradient.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        gradient.position = CGPoint(x: bounds.midX, y: bounds.midY)
        if bounds.size != maskSize { renderMask() }
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        maskSize = .zero
        needsLayout = true
    }

    func setActive(_ active: Bool) {
        guard active != self.active else { return }
        self.active = active
        if active, gradient.animation(forKey: Self.spinKey) == nil {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = Self.period
            spin.repeatCount = .infinity
            gradient.add(spin, forKey: Self.spinKey)
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(active ? 0.45 : 0.6)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, !self.active else { return }
            self.gradient.removeAnimation(forKey: Self.spinKey)
        }
        container.opacity = active ? 1 : 0
        CATransaction.commit()
    }

    /// Ring alpha: a crisp edge plus a soft glow, both clipped to outside the parent window.
    private func renderMask() {
        maskSize = bounds.size
        let scale = window?.backingScaleFactor ?? 2
        let width = Int(bounds.width * scale), height = Int(bounds.height * scale)
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return }
        ctx.scaleBy(x: scale, y: scale)
        let m = GlowController.margin
        let edge = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            .path(in: bounds.insetBy(dx: m, dy: m)).cgPath

        let outside = CGMutablePath()
        outside.addRect(bounds)
        outside.addPath(edge)
        ctx.addPath(outside)
        ctx.clip(using: .evenOdd)

        ctx.setStrokeColor(gray: 1, alpha: 1)
        ctx.setShadow(offset: .zero, blur: 10, color: CGColor(gray: 1, alpha: 0.4))
        ctx.setLineWidth(5)
        ctx.addPath(edge)
        ctx.strokePath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setLineWidth(3)
        ctx.addPath(edge)
        ctx.strokePath()

        guard let gray = ctx.makeImage() else { return }
        ringMask.contents = Self.alphaMask(from: gray)
    }

    /// Layer masks read alpha, so convert the grayscale coverage into an alpha-only image.
    private static func alphaMask(from gray: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: gray.width, height: gray.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: gray.width, height: gray.height)
        ctx.clip(to: rect, mask: gray)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        return ctx.makeImage()
    }

    /// Hue-shifted and brightened variants of the base color; first and last match for a seamless loop.
    private static func shades(of color: NSColor) -> [NSColor] {
        let base = color.usingColorSpace(.sRGB) ?? .systemBlue
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        func shade(_ dh: CGFloat, _ ds: CGFloat = 0, _ db: CGFloat = 0) -> NSColor {
            NSColor(
                hue: (h + dh + 1).truncatingRemainder(dividingBy: 1),
                saturation: min(max(s + ds, 0), 1),
                brightness: min(max(b + db, 0), 1),
                alpha: 1
            )
        }
        return [shade(0), shade(0.08, -0.1, 0.1), shade(0, -0.5, 0.25), shade(-0.08), shade(0, 0.1, -0.1), shade(0)]
    }
}
