import AppKit
import SwiftUI

enum FormatAction {
    case bold, italic, underline, highlight
    case color(String)

    /// Hex values written into the Markdown; rendering maps them to `adaptivePalette`.
    static let palette = ["#E5484D", "#F76B15", "#30A46C", "#0090FF", "#8E4EC6"]

    /// Readable text colors for light and dark backgrounds, keyed by palette hex.
    private static let adaptivePalette: [String: (light: String, dark: String)] = [
        "#E5484D": ("#CE2C31", "#FF8E8B"),
        "#F76B15": ("#F08A00", "#FFA94D"),
        "#30A46C": ("#22A866", "#3DD68C"),
        "#0090FF": ("#1E88F0", "#70B8FF"),
        "#8E4EC6": ("#A05CDB", "#C99BFF"),
    ]

    /// A text color for `hex` that switches with the appearance.
    static func textColor(hex: String) -> NSColor? {
        if let pair = adaptivePalette[hex.uppercased()],
           let light = NSColor(hex: pair.light), let dark = NSColor(hex: pair.dark) {
            return .adaptive(light: light, dark: dark)
        }
        guard let color = NSColor(hex: hex) else { return nil }
        return .adaptive(light: color, dark: color.brightenedForDarkBackground())
    }
}

extension NSColor {
    static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }

    /// Lifts dark colors (e.g. from other editors) so they stay legible on a dark background.
    func brightenedForDarkBackground() -> NSColor {
        guard let c = usingColorSpace(.sRGB) else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: s * 0.8, brightness: max(b, 0.85), alpha: a)
    }

    /// Parses "#RRGGBB".
    convenience init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}

struct FormatToolbar: View {
    var apply: (FormatAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            symbol("bold", help: "加粗 (⌘B)") { apply(.bold) }
            symbol("italic", help: "斜体 (⌘I)") { apply(.italic) }
            symbol("underline", help: "下划线 (⌘U)") { apply(.underline) }
            separator
            ForEach(FormatAction.palette, id: \.self) { hex in
                Button { apply(.color(hex)) } label: {
                    Circle()
                        .fill(Color(nsColor: FormatAction.textColor(hex: hex) ?? .labelColor))
                        .frame(width: 13, height: 13)
                        .frame(width: 22, height: 24)
                        .contentShape(Rectangle())
                }
                .help("文字颜色（再点一次取消）")
            }
            separator
            symbol("highlighter", help: "高亮") { apply(.highlight) }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
        .padding(6)
        .fixedSize()
    }

    private var separator: some View {
        Divider().frame(height: 16).padding(.horizontal, 3)
    }

    private func symbol(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .help(help)
    }
}
