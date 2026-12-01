import SwiftUI

struct Heading: Identifiable {
    /// Character offset of the heading line.
    let id: Int
    let level: Int
    let title: String

    private static let headingRe = try! NSRegularExpression(pattern: #"^(#{1,6})[ \t]+(.+?)[ \t#]*$"#)
    private static let inlineMarkupRe = try! NSRegularExpression(pattern: #"<[^>]+>|\*\*|__|==|~~|`|\*"#)

    static func parse(_ text: String) -> [Heading] {
        let ns = text as NSString
        var headings: [Heading] = []
        var inCode = false
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
            guard let line else { return }
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inCode.toggle(); return }
            guard !inCode, let m = headingRe.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { return }
            let raw = (line as NSString).substring(with: m.range(at: 2))
            let title = inlineMarkupRe.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: (raw as NSString).length), withTemplate: "")
            headings.append(Heading(id: range.location, level: m.range(at: 1).length, title: title))
        }
        return headings
    }
}

/// Collapsible table of contents listing the note's headings.
struct OutlineSidebar: View {
    let text: String
    let onSelect: (Int) -> Void

    var body: some View {
        let headings = Heading.parse(text)
        let minLevel = headings.map(\.level).min() ?? 1
        Group {
            if headings.isEmpty {
                Text("暂无标题\n用 # 开头的行会出现在这里")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(headings) { heading in
                            row(heading, indent: heading.level - minLevel)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                }
            }
        }
        .background(Color.primary.opacity(0.03))
    }

    private func row(_ heading: Heading, indent: Int) -> some View {
        Button { onSelect(heading.id) } label: {
            Text(heading.title)
                .font(.system(size: 12, weight: indent == 0 ? .semibold : .regular))
                .foregroundStyle(indent == 0 ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, CGFloat(indent) * 12 + 6)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(OutlineRowStyle())
        .help(heading.title)
    }
}

private struct OutlineRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.1 : 0))
            )
    }
}
