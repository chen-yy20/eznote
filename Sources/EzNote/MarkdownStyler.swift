import AppKit

extension NSAttributedString.Key {
    /// Characters whose glyphs are suppressed (zero width).
    static let ezHidden = NSAttributedString.Key("ezHidden")
    /// Always-hidden HTML tags that the caret and deletion skip over as a unit.
    static let ezAtomic = NSAttributedString.Key("ezAtomic")
    static let ezBullet = NSAttributedString.Key("ezBullet")
    /// Value: Bool, whether the task is checked.
    static let ezCheckbox = NSAttributedString.Key("ezCheckbox")
    static let ezQuote = NSAttributedString.Key("ezQuote")
    static let ezCodeBlock = NSAttributedString.Key("ezCodeBlock")
    static let ezRule = NSAttributedString.Key("ezRule")
    /// Value: ImageMark.
    static let ezImage = NSAttributedString.Key("ezImage")
}

final class ImageMark: NSObject {
    let image: NSImage
    let size: NSSize
    /// Active lines show the Markdown source with the image below it.
    let active: Bool

    init(image: NSImage, size: NSSize, active: Bool) {
        self.image = image
        self.size = size
        self.active = active
    }
}

/// Applies Typora-style live Markdown attributes to the whole text storage.
/// Block markers are hidden except on the paragraph(s) touched by `active`; inline markers
/// only show while the caret is inside their span, and HTML tags are always hidden.
enum MarkdownStyler {
    static let bodySize: CGFloat = 15
    static let bodyFont = NSFont.systemFont(ofSize: bodySize)
    static let monoFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let markerColor = NSColor.tertiaryLabelColor
    static let invisible = NSColor.clear
    /// Visual width of one list nesting level (one tab, or two spaces).
    static let indentStep: CGFloat = 24

    static var baseParagraph: NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        p.paragraphSpacing = 2
        p.tabStops = []
        p.defaultTabInterval = indentStep
        return p
    }

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: baseParagraph]
    }

    static let customKeys: [NSAttributedString.Key] = [.ezHidden, .ezAtomic, .ezBullet, .ezCheckbox, .ezRule, .link]

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    private static let headingRe = regex(#"^(#{1,6}) "#)
    private static let taskRe = regex(#"^(\s*)([-*+] )(\[[ xX]\])(?= |$)"#)
    private static let bulletRe = regex(#"^(\s*)([-*+]) "#)
    private static let orderedRe = regex(#"^(\s*)(\d+\.) "#)
    private static let quoteRe = regex(#"^(\s*)(>) ?"#)
    private static let ruleRe = regex(#"^\s*([-*_])(\s*\1){2,}\s*$"#)

    private static let imageRe = regex(#"^\s*!\[([^\]]*)\]\(([^)\s]+)\)\s*$"#)
    private static let codeRe = regex(#"`([^`]+)`"#)

    /// Directory that relative image paths are resolved against.
    static var baseURL = URL(fileURLWithPath: NSTemporaryDirectory())
    private static var imageCache: [String: NSImage] = [:]

    static func loadImage(_ path: String) -> NSImage? {
        if let cached = imageCache[path] { return cached }
        let url: URL
        if path.hasPrefix("file://"), let u = URL(string: path) {
            url = u
        } else if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else if path.contains("://") {
            return nil
        } else {
            url = baseURL.appendingPathComponent(path.removingPercentEncoding ?? path)
        }
        guard let image = NSImage(contentsOf: url) else { return nil }
        imageCache[path] = image
        return image
    }
    private static let boldRe = regex(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italicStarRe = regex(#"(?<!\*)\*(?=[^\s*])(.+?)(?<=[^\s*])\*(?!\*)"#)
    private static let italicUnderscoreRe = regex(#"(?<![_\w])_(?=\S)(.+?)(?<=\S)_(?![_\w])"#)
    private static let strikeRe = regex(#"~~(?=\S)(.+?)(?<=\S)~~"#)
    private static let linkRe = regex(#"\[([^\]]+)\]\(([^)\s]+)\)"#)
    private static let highlightRe = regex(#"==(?=\S)(.+?)(?<=\S)=="#)
    private static let underlineRe = regex(#"<u>(.+?)</u>"#)
    private static let colorRe = regex(#"<span style="color:\s*(#[0-9a-fA-F]{6})\s*;?">(.+?)</span>"#)

    /// `caret` is the insertion point when the selection is empty.
    static func apply(to storage: NSTextStorage, active: NSRange?, caret: Int?, maxImageWidth: CGFloat) {
        let ns = storage.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: full)

        var paragraphs: [(range: NSRange, enclosing: NSRange)] = []
        ns.enumerateSubstrings(in: full, options: [.byParagraphs, .substringNotRequired]) { _, range, enclosing, _ in
            paragraphs.append((range, enclosing))
        }
        func isActive(_ r: NSRange) -> Bool {
            active.map { NSIntersectionRange($0, r).length > 0 || NSLocationInRange($0.location, r) } ?? false
        }

        var inCode = false
        var i = 0
        while i < paragraphs.count {
            let (range, enclosing) = paragraphs[i]
            let line = ns.substring(with: range)
            let isFence = line.trimmingCharacters(in: .whitespaces).hasPrefix("```")

            if isFence || inCode {
                storage.addAttributes([.font: monoFont, .ezCodeBlock: true], range: enclosing)
                if isFence {
                    storage.addAttribute(.foregroundColor, value: markerColor, range: range)
                    inCode.toggle()
                }
                i += 1
                continue
            }

            let rows = TableStyler.rowCount(startingAt: i, in: paragraphs.map { ns.substring(with: $0.range) })
            if rows > 0 {
                let block = Array(paragraphs[i..<i + rows])
                let blockRange = NSUnionRange(block.first!.enclosing, block.last!.enclosing)
                let tableActive = isActive(blockRange)
                let lines = block.map { p in
                    LineStyler(
                        storage: storage, line: ns.substring(with: p.range) as NSString, base: p.range.location,
                        active: tableActive, caret: tableActive ? caret : nil, hasNewline: true, maxImageWidth: maxImageWidth
                    )
                }
                TableStyler(storage: storage, rows: block, lines: lines, active: tableActive).style()
                i += rows
                continue
            }

            let lineActive = isActive(enclosing)
            LineStyler(
                storage: storage, line: line as NSString, base: range.location, active: lineActive,
                caret: lineActive ? caret : nil, hasNewline: NSMaxRange(enclosing) > NSMaxRange(range), maxImageWidth: maxImageWidth
            ).style()
            i += 1
        }
        storage.endEditing()
    }

    struct LineStyler {
        let storage: NSTextStorage
        let line: NSString
        let base: Int
        let active: Bool
        let caret: Int?
        let hasNewline: Bool
        let maxImageWidth: CGFloat

        private var lineRange: NSRange { NSRange(location: base, length: line.length) }

        private func abs(_ r: NSRange) -> NSRange { NSRange(location: base + r.location, length: r.length) }

        private func marker(_ r: NSRange, reveal: Bool? = nil) {
            if reveal ?? active {
                storage.addAttribute(.foregroundColor, value: markerColor, range: abs(r))
            } else {
                storage.addAttribute(.ezHidden, value: true, range: abs(r))
            }
        }

        /// Marker of an inline span: shown only while the caret is inside or at the edge of `span`.
        private func inlineMarker(_ r: NSRange, of span: NSRange) {
            let reveal = caret.map { $0 >= base + span.location && $0 <= base + NSMaxRange(span) } ?? false
            marker(r, reveal: reveal)
        }

        private func tag(_ r: NSRange) {
            storage.addAttributes([.ezHidden: true, .ezAtomic: true], range: abs(r))
        }

        private func match(_ re: NSRegularExpression) -> NSTextCheckingResult? {
            re.firstMatch(in: line as String, range: NSRange(location: 0, length: line.length))
        }

        private func width(_ s: String) -> CGFloat {
            (s as NSString).size(withAttributes: [.font: bodyFont]).width
        }

        private func setIndent(_ headIndent: CGFloat) {
            let p = baseParagraph
            p.headIndent = headIndent
            storage.addAttribute(.paragraphStyle, value: p, range: lineRange)
        }

        /// Widens leading spaces so two spaces line up with one tab.
        /// Returns the nesting level and the visual width of the whitespace.
        private func styleLeading(_ ws: NSRange) -> (level: Int, width: CGFloat) {
            let step = MarkdownStyler.indentStep
            let spaceKern = step / 2 - width(" ")
            var x: CGFloat = 0
            var tabs = 0
            var spaces = 0
            for i in ws.location..<NSMaxRange(ws) {
                if line.character(at: i) == 0x09 {
                    tabs += 1
                    x = (floor(x / step) + 1) * step
                } else {
                    spaces += 1
                    x += step / 2
                    storage.addAttribute(.kern, value: spaceKern, range: abs(NSRange(location: i, length: 1)))
                }
            }
            return (tabs + spaces / 2, x)
        }

        func style() {
            guard line.length > 0 else { return }
            let s = line as String
            var contentStart = 0

            if let m = match(MarkdownStyler.imageRe), let image = MarkdownStyler.loadImage(line.substring(with: m.range(at: 2))) {
                styleImage(image)
                return
            }

            if let m = match(MarkdownStyler.ruleRe) {
                _ = m
                if active {
                    storage.addAttribute(.foregroundColor, value: markerColor, range: lineRange)
                } else {
                    storage.addAttributes([.foregroundColor: invisible, .ezRule: true], range: lineRange)
                }
                return
            }

            if let m = match(MarkdownStyler.headingRe) {
                let level = m.range(at: 1).length
                let sizes: [CGFloat] = [24, 20, 17, 15, 15, 15]
                let p = baseParagraph
                p.paragraphSpacingBefore = level <= 2 ? 8 : 4
                p.paragraphSpacing = [12, 10, 8, 6, 6, 6][level - 1]
                storage.addAttributes([
                    .font: NSFont.systemFont(ofSize: sizes[level - 1], weight: .bold),
                    .paragraphStyle: p,
                ], range: lineRange)
                if active {
                    marker(m.range)
                } else {
                    // Null glyphs at a line start move to the previous line and cancel paragraphSpacingBefore,
                    // so the "#" prefix is shrunk to near-zero width instead.
                    storage.addAttributes([.font: NSFont.systemFont(ofSize: 0.01), .foregroundColor: invisible], range: abs(m.range))
                }
                contentStart = m.range.length
            } else if let m = match(MarkdownStyler.taskRe) {
                // Hiding leading glyphs makes the typesetter treat the line as a continuation
                // (applying headIndent), so the whole "- [ ]" is drawn over instead.
                let box = NSRange(location: m.range(at: 2).location, length: m.range(at: 2).length + m.range(at: 3).length)
                let checked = line.substring(with: m.range(at: 3)) != "[ ]"
                storage.addAttributes([.foregroundColor: invisible, .ezCheckbox: checked], range: abs(box))
                let contentFrom = min(NSMaxRange(box) + 1, line.length)
                if checked {
                    storage.addAttributes([
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    ], range: abs(NSRange(location: contentFrom, length: line.length - contentFrom)))
                }
                let (_, x) = styleLeading(m.range(at: 1))
                setIndent(x + width(line.substring(with: NSRange(location: box.location, length: contentFrom - box.location))))
                contentStart = contentFrom
            } else if let m = match(MarkdownStyler.bulletRe) {
                let (level, x) = styleLeading(m.range(at: 1))
                storage.addAttributes([.foregroundColor: invisible, .ezBullet: level], range: abs(m.range(at: 2)))
                setIndent(x + width(line.substring(with: m.range(at: 2)) + " "))
                contentStart = m.range.length
            } else if let m = match(MarkdownStyler.orderedRe) {
                let (_, x) = styleLeading(m.range(at: 1))
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: abs(m.range(at: 2)))
                setIndent(x + width(line.substring(with: m.range(at: 2)) + " "))
                contentStart = m.range.length
            } else if let m = match(MarkdownStyler.quoteRe) {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: lineRange)
                storage.addAttribute(.ezQuote, value: true, range: lineRange)
                storage.addAttribute(.foregroundColor, value: invisible, range: abs(m.range(at: 2)))
                setIndent(width(line.substring(with: m.range)))
                contentStart = m.range.length
            }

            styleInline(s, from: contentStart)
        }

        /// Inline formatting only, for lines whose block layout is handled elsewhere (table rows).
        func styleInlineOnly() {
            styleInline(line as String, from: 0)
        }

        private func styleImage(_ image: NSImage) {
            let natural = image.size
            let width = min(natural.width, max(maxImageWidth, 50))
            let size = natural.width > 0
                ? NSSize(width: width, height: (natural.height * width / natural.width).rounded())
                : .zero
            let p = baseParagraph
            // Hidden glyphs at a line start are laid out on the previous line, so a fully hidden
            // line needs its trailing newline to get its own (image-sized) line fragment.
            let showSource = active || !hasNewline
            if showSource {
                storage.addAttributes([.foregroundColor: markerColor, .font: monoFont], range: lineRange)
                p.paragraphSpacing = size.height + 12
            } else {
                storage.addAttribute(.ezHidden, value: true, range: lineRange)
                p.lineSpacing = 0
                p.minimumLineHeight = size.height
                p.maximumLineHeight = size.height
                p.paragraphSpacing = 6
            }
            storage.addAttributes([
                .paragraphStyle: p,
                .ezImage: ImageMark(image: image, size: size, active: showSource),
            ], range: lineRange)
        }

        private func styleInline(_ s: String, from start: Int) {
            let scope = NSRange(location: start, length: line.length - start)
            var codeSpans: [NSRange] = []

            for m in MarkdownStyler.codeRe.matches(in: s, range: scope) {
                codeSpans.append(m.range)
                let inner = m.range(at: 1)
                storage.addAttributes([
                    .font: NSFont.monospacedSystemFont(ofSize: bodySize * 0.87, weight: .regular),
                    .backgroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.15),
                ], range: abs(inner))
                inlineMarker(NSRange(location: m.range.location, length: 1), of: m.range)
                inlineMarker(NSRange(location: NSMaxRange(m.range) - 1, length: 1), of: m.range)
            }

            func each(_ re: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
                for m in re.matches(in: s, range: scope)
                where !codeSpans.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) {
                    body(m)
                }
            }

            func wrap(_ m: NSTextCheckingResult, markerLength n: Int) {
                inlineMarker(NSRange(location: m.range.location, length: n), of: m.range)
                inlineMarker(NSRange(location: NSMaxRange(m.range) - n, length: n), of: m.range)
            }

            each(MarkdownStyler.boldRe) { m in
                let inner = abs(m.range(at: 2))
                storage.enumerateAttribute(.font, in: inner) { value, r, _ in
                    guard let font = value as? NSFont else { return }
                    storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask), range: r)
                }
                wrap(m, markerLength: 2)
            }
            for re in [MarkdownStyler.italicStarRe, MarkdownStyler.italicUnderscoreRe] {
                each(re) { m in
                    storage.addAttribute(.obliqueness, value: 0.18, range: abs(m.range(at: 1)))
                    wrap(m, markerLength: 1)
                }
            }
            each(MarkdownStyler.strikeRe) { m in
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: abs(m.range(at: 1)))
                wrap(m, markerLength: 2)
            }
            each(MarkdownStyler.highlightRe) { m in
                storage.addAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.35), range: abs(m.range(at: 1)))
                wrap(m, markerLength: 2)
            }
            each(MarkdownStyler.underlineRe) { m in
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: abs(m.range(at: 1)))
                tag(NSRange(location: m.range.location, length: 3))
                tag(NSRange(location: NSMaxRange(m.range) - 4, length: 4))
            }
            each(MarkdownStyler.colorRe) { m in
                let inner = m.range(at: 2)
                if let color = FormatAction.textColor(hex: line.substring(with: m.range(at: 1))) {
                    storage.addAttribute(.foregroundColor, value: color, range: abs(inner))
                }
                tag(NSRange(location: m.range.location, length: inner.location - m.range.location))
                tag(NSRange(location: NSMaxRange(inner), length: NSMaxRange(m.range) - NSMaxRange(inner)))
            }
            each(MarkdownStyler.linkRe) { m in
                let text = m.range(at: 1)
                let url = line.substring(with: m.range(at: 2))
                if let link = URL(string: url) {
                    storage.addAttribute(.link, value: link, range: abs(text))
                }
                inlineMarker(NSRange(location: m.range.location, length: 1), of: m.range)
                inlineMarker(NSRange(location: NSMaxRange(text), length: NSMaxRange(m.range) - NSMaxRange(text)), of: m.range)
            }
        }
    }
}

/// Hides `.ezHidden` glyphs and draws bullets, checkboxes, quote bars, rules and code block backgrounds.
final class MarkdownLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    override init() {
        super.init()
        delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard let storage = textStorage else { return 0 }
        var newProps = Array(UnsafeBufferPointer(start: props, count: glyphRange.length))
        var changed = false
        for i in 0..<glyphRange.length where storage.attribute(.ezHidden, at: charIndexes[i], effectiveRange: nil) != nil {
            newProps[i] = .null
            changed = true
        }
        guard changed else { return 0 }
        setGlyphs(glyphs, properties: newProps, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        return glyphRange.length
    }

    private func runs(_ key: NSAttributedString.Key, in charRange: NSRange, _ body: (Any, NSRange) -> Void) {
        textStorage?.enumerateAttribute(key, in: charRange) { value, range, _ in
            if let value { body(value, range) }
        }
    }

    private func fragmentsRect(_ charRange: NSRange) -> NSRect {
        var rect = NSRect.null
        enumerateLineFragments(forGlyphRange: glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)) { r, _, _, _, _ in
            rect = rect.union(r)
        }
        return rect
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let container = textContainers.first else { return }
        let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        let left = origin.x + container.lineFragmentPadding
        let width = container.size.width - container.lineFragmentPadding * 2

        runs(.ezCodeBlock, in: charRange) { _, r in
            var rect = fragmentsRect(r).offsetBy(dx: 0, dy: origin.y)
            rect.origin.x = left - 4
            rect.size.width = width + 8
            NSColor.secondaryLabelColor.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        }

        runs(.ezQuote, in: charRange) { _, r in
            let rect = fragmentsRect(r).offsetBy(dx: 0, dy: origin.y)
            let barX = boundingRect(forGlyphRange: glyphRange(forCharacterRange: NSRange(location: r.location, length: 0), actualCharacterRange: nil), in: container).minX
            let quoteStart = (textStorage!.string as NSString).range(of: ">", range: r)
            let x = quoteStart.location == NSNotFound
                ? barX
                : boundingRect(forGlyphRange: glyphRange(forCharacterRange: quoteStart, actualCharacterRange: nil), in: container).minX
            NSColor.tertiaryLabelColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: origin.x + x + 1, y: rect.minY + 2, width: 3, height: rect.height - 4), xRadius: 1.5, yRadius: 1.5).fill()
        }

        runs(.ezRule, in: charRange) { _, r in
            let rect = fragmentsRect(r).offsetBy(dx: 0, dy: origin.y)
            NSColor.separatorColor.setFill()
            NSRect(x: left, y: rect.midY.rounded(), width: width, height: 1).fill()
        }

        var drawnTables = Set<ObjectIdentifier>()
        runs(.ezTable, in: charRange) { value, _ in
            guard let mark = value as? TableMark, drawnTables.insert(ObjectIdentifier(mark)).inserted else { return }
            drawTable(mark, origin: origin)
        }
    }

    private func drawTable(_ mark: TableMark, origin: NSPoint) {
        guard let storage = textStorage, NSMaxRange(mark.range) <= storage.length, let container = textContainers.first else { return }
        let xs = mark.pipes.map { pipe -> CGFloat in
            let glyph = glyphIndexForCharacter(at: pipe)
            let fragment = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let font = storage.attribute(.font, at: pipe, effectiveRange: nil) as? NSFont ?? MarkdownStyler.bodyFont
            return origin.x + fragment.minX + location(forGlyphAt: glyph).x + ("|" as NSString).size(withAttributes: [.font: font]).width / 2
        }
        guard let left = xs.first else { return }
        let rowRects = mark.rows.map { fragmentsRect($0).offsetBy(dx: 0, dy: origin.y) }
        guard let first = rowRects.first, let last = rowRects.last else { return }
        let top = first.minY + TableStyler.marginTop
        let bottom = last.maxY - TableStyler.marginBottom
        var right = xs.count > 1 && mark.hasTrailingPipe ? xs.last! : left
        if !mark.hasTrailingPipe {
            for row in mark.rows {
                let glyphs = glyphRange(forCharacterRange: row, actualCharacterRange: nil)
                right = max(right, boundingRect(forGlyphRange: glyphs, in: container).maxX + origin.x + TableStyler.cellPadding)
            }
        }
        let table = NSRect(x: left, y: top, width: right - left, height: bottom - top)
        let outline = NSBezierPath(roundedRect: table.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)

        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        NSColor.secondaryLabelColor.withAlphaComponent(0.08).setFill()
        NSRect(x: left, y: top, width: table.width, height: fragmentsRect(mark.headerRow).offsetBy(dx: 0, dy: origin.y).maxY - top).fill()

        NSColor.separatorColor.setFill()
        for rect in rowRects.dropLast() where rect.height > 1.5 {
            NSRect(x: left, y: rect.maxY.rounded() - 0.5, width: table.width, height: 1).fill()
        }
        let interior = mark.hasTrailingPipe ? xs.dropFirst().dropLast() : xs.dropFirst()
        for x in interior {
            NSRect(x: x.rounded() - 0.5, y: top, width: 1, height: table.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        NSColor.separatorColor.setStroke()
        outline.lineWidth = 1
        outline.stroke()
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let container = textContainers.first else { return }
        let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)

        func rect(_ r: NSRange) -> NSRect {
            boundingRect(forGlyphRange: glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: container)
                .offsetBy(dx: origin.x, dy: origin.y)
        }

        runs(.ezBullet, in: charRange) { value, r in
            let box = rect(r)
            let shape = NSRect(x: box.midX - 2.75, y: box.midY - 2.75 + 1, width: 5.5, height: 5.5)
            NSColor.secondaryLabelColor.set()
            switch value as? Int ?? 0 {
            case 0:
                NSBezierPath(ovalIn: shape).fill()
            case 1:
                let ring = NSBezierPath(ovalIn: shape.insetBy(dx: 0.6, dy: 0.6))
                ring.lineWidth = 1.2
                ring.stroke()
            default:
                NSBezierPath(rect: shape.insetBy(dx: 0.5, dy: 0.5)).fill()
            }
        }

        runs(.ezImage, in: charRange) { value, r in
            guard let mark = value as? ImageMark, let storage = textStorage else { return }
            var full = NSRange()
            _ = storage.attribute(.ezImage, at: r.location, longestEffectiveRange: &full,
                                  in: NSRange(location: 0, length: storage.length))
            let y: CGFloat
            if mark.active {
                let glyphs = glyphRange(forCharacterRange: full, actualCharacterRange: nil)
                guard glyphs.length > 0 else { return }
                y = lineFragmentUsedRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil).maxY + 6
            } else {
                guard NSMaxRange(full) < storage.length else { return }
                y = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: NSMaxRange(full)), effectiveRange: nil).minY
            }
            let target = NSRect(x: origin.x + container.lineFragmentPadding, y: origin.y + y,
                                width: mark.size.width, height: mark.size.height)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: target, xRadius: 6, yRadius: 6).addClip()
            mark.image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }

        runs(.ezCheckbox, in: charRange) { value, r in
            let checked = value as? Bool ?? false
            let colors: [NSColor] = checked ? [.white, .controlAccentColor] : [.secondaryLabelColor]
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: colors))
            guard let image = NSImage(systemSymbolName: checked ? "checkmark.square.fill" : "square", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) else { return }
            let box = rect(r)
            let size = image.size
            let target = NSRect(x: box.minX + 1, y: box.midY - size.height / 2 + 1, width: size.width, height: size.height)
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}
