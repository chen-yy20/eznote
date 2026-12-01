import AppKit

extension NSAttributedString.Key {
    /// Value: TableMark, shared by every row of one table.
    static let ezTable = NSAttributedString.Key("ezTable")
}

/// Geometry the layout manager needs to draw a table's grid.
final class TableMark: NSObject {
    let range: NSRange
    let rows: [NSRange]
    let headerRow: NSRange
    /// Character indexes of the header row's pipes.
    let pipes: [Int]
    let hasTrailingPipe: Bool

    init(range: NSRange, rows: [NSRange], headerRow: NSRange, pipes: [Int], hasTrailingPipe: Bool) {
        self.range = range
        self.rows = rows
        self.headerRow = headerRow
        self.pipes = pipes
        self.hasTrailingPipe = hasTrailingPipe
    }
}

/// Lays out a GFM table in place: cells are padded with kerning so columns line up,
/// pipes become invisible and the grid is drawn by `MarkdownLayoutManager`.
struct TableStyler {
    let storage: NSTextStorage
    let rows: [(range: NSRange, enclosing: NSRange)]
    let lines: [MarkdownStyler.LineStyler]
    /// Whether the caret is inside the table; the delimiter row is only shown then.
    let active: Bool

    static let cellPadding: CGFloat = 10
    private static let minColumnWidth: CGFloat = 16
    private static let collapsedFont = NSFont.systemFont(ofSize: 0.01)
    private static let delimiterRe = try! NSRegularExpression(pattern: #"^\s*\|?(\s*:?-+:?\s*\|)+\s*(:?-+:?\s*)?$"#)

    /// Number of rows of a table starting at `index` (header, delimiter, body), or 0.
    static func rowCount(startingAt index: Int, in lines: [String]) -> Int {
        guard index + 1 < lines.count, startsWithPipe(lines[index]),
              delimiterRe.firstMatch(in: lines[index + 1], range: NSRange(location: 0, length: (lines[index + 1] as NSString).length)) != nil
        else { return 0 }
        var end = index + 2
        while end < lines.count, startsWithPipe(lines[end]) { end += 1 }
        return end - index
    }

    private static func startsWithPipe(_ line: String) -> Bool {
        line.drop(while: { $0 == " " || $0 == "\t" }).first == "|"
    }

    /// Unescaped pipes outside code spans.
    static func pipes(in line: NSString) -> [Int] {
        var result: [Int] = []
        var inCode = false
        var i = 0
        while i < line.length {
            switch line.character(at: i) {
            case 0x5C: i += 1 // backslash escapes the next character
            case 0x60: inCode.toggle()
            case 0x7C where !inCode: result.append(i)
            default: break
            }
            i += 1
        }
        return result
    }

    private enum Alignment { case left, center, right }

    private struct Cell {
        /// Characters between the pipes, relative to the line.
        let span: NSRange
        /// The trimmed content, relative to the line.
        let content: NSRange
    }

    func style() {
        let delimiterIndex = 1
        var cellsByRow: [[Cell]] = []
        var widths: [CGFloat] = []

        for (r, row) in rows.enumerated() {
            storage.addAttribute(.paragraphStyle, value: Self.rowParagraph(isFirst: r == 0, isLast: r == rows.count - 1), range: row.enclosing)
            if r == 0 { storage.applyFontTraits(.boldFontMask, range: row.range) }
            if r != delimiterIndex { lines[r].styleInlineOnly() }

            let cells = Self.cells(in: lines[r].line)
            cellsByRow.append(cells)
            guard r != delimiterIndex else { continue }
            for (c, cell) in cells.enumerated() {
                let w = visibleWidth(abs(cell.content, row))
                if c < widths.count { widths[c] = max(widths[c], w) } else { widths.append(max(w, Self.minColumnWidth)) }
            }
        }

        let alignments = cellsByRow[delimiterIndex].map { cell -> Alignment in
            let text = lines[delimiterIndex].line.substring(with: cell.content)
            switch (text.hasPrefix(":"), text.hasSuffix(":")) {
            case (true, true): return .center
            case (false, true): return .right
            default: return .left
            }
        }

        for (r, row) in rows.enumerated() {
            let line = lines[r].line
            let pipes = Self.pipes(in: line)
            if let first = pipes.first, first > 0 { collapse(NSRange(location: row.range.location, length: first)) }
            if r == delimiterIndex && active {
                storage.addAttribute(.foregroundColor, value: MarkdownStyler.markerColor, range: row.range)
            }
            for p in pipes {
                storage.addAttribute(.foregroundColor, value: MarkdownStyler.invisible, range: NSRange(location: row.range.location + p, length: 1))
            }

            if r == delimiterIndex && !active {
                storage.addAttributes([.font: Self.collapsedFont, .foregroundColor: MarkdownStyler.invisible], range: row.range)
                storage.addAttribute(.paragraphStyle, value: Self.collapsedParagraph(isLast: r == rows.count - 1), range: row.enclosing)
                continue
            }

            for (c, cell) in cellsByRow[r].enumerated() {
                let content = abs(cell.content, row)
                collapse(NSRange(location: row.range.location + cell.span.location, length: cell.content.location - cell.span.location))
                collapse(NSRange(location: NSMaxRange(content), length: NSMaxRange(cell.span) - cell.content.location - cell.content.length))

                let column = c < widths.count ? widths[c] : visibleWidth(content)
                let extra = max(column - visibleWidth(content), 0)
                let alignment = c < alignments.count ? alignments[c] : .left
                let lead = alignment == .left ? 0 : alignment == .center ? extra / 2 : extra
                let leftPad = Self.cellPadding + lead
                let rightPad = Self.cellPadding + extra - lead

                let pipeBefore = row.range.location + cell.span.location - 1
                guard let last = lastVisible(in: content) else {
                    kern(pipeBefore, leftPad + rightPad)
                    continue
                }
                kern(pipeBefore, leftPad)
                if NSMaxRange(cell.span) < line.length { kern(last, rightPad) }
            }
        }

        let header = rows[0]
        let mark = TableMark(
            range: NSUnionRange(rows.first!.enclosing, rows.last!.enclosing),
            rows: rows.map(\.enclosing),
            headerRow: header.enclosing,
            pipes: Self.pipes(in: lines[0].line).map { header.range.location + $0 },
            hasTrailingPipe: lines[0].line.length > 0 && (lines[0].line as String).trimmingCharacters(in: .whitespaces).hasSuffix("|")
        )
        storage.addAttribute(.ezTable, value: mark, range: mark.range)
    }

    /// Space outside the table's border, part of the first and last rows' line fragments.
    static let marginTop: CGFloat = 4
    static let marginBottom: CGFloat = 8

    private static func rowParagraph(isFirst: Bool, isLast: Bool) -> NSParagraphStyle {
        let p = MarkdownStyler.baseParagraph
        p.lineSpacing = 0
        p.paragraphSpacingBefore = 5 + (isFirst ? marginTop : 0)
        p.paragraphSpacing = 5 + (isLast ? marginBottom : 0)
        return p
    }

    private static func collapsedParagraph(isLast: Bool) -> NSParagraphStyle {
        let p = MarkdownStyler.baseParagraph
        p.lineSpacing = 0
        p.paragraphSpacing = isLast ? marginBottom : 0
        p.minimumLineHeight = 1
        p.maximumLineHeight = 1
        return p
    }

    /// Cells between consecutive pipes, plus trailing text after the last pipe.
    private static func cells(in line: NSString) -> [Cell] {
        let pipes = pipes(in: line)
        var bounds = zip(pipes, pipes.dropFirst()).map { ($0 + 1, $1) }
        if let last = pipes.last, last + 1 < line.length,
           !line.substring(from: last + 1).trimmingCharacters(in: .whitespaces).isEmpty {
            bounds.append((last + 1, line.length))
        }
        return bounds.map { start, end in
            var a = start, b = end
            while a < b, isBlank(line.character(at: a)) { a += 1 }
            while b > a, isBlank(line.character(at: b - 1)) { b -= 1 }
            return Cell(span: NSRange(location: start, length: end - start), content: NSRange(location: a, length: b - a))
        }
    }

    private static func isBlank(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 }

    private func abs(_ r: NSRange, _ row: (range: NSRange, enclosing: NSRange)) -> NSRange {
        NSRange(location: row.range.location + r.location, length: r.length)
    }

    private func collapse(_ r: NSRange) {
        guard r.length > 0 else { return }
        storage.addAttributes([.font: Self.collapsedFont, .kern: 0], range: r)
    }

    private func kern(_ index: Int, _ amount: CGFloat) {
        guard index >= 0, index < storage.length else { return }
        storage.addAttribute(.kern, value: amount, range: NSRange(location: index, length: 1))
    }

    private func isHidden(_ i: Int) -> Bool { storage.attribute(.ezHidden, at: i, effectiveRange: nil) != nil }

    private func lastVisible(in r: NSRange) -> Int? {
        guard r.length > 0 else { return nil }
        return (r.location..<NSMaxRange(r)).last { !isHidden($0) }
    }

    /// Rendered width, skipping hidden markers.
    private func visibleWidth(_ r: NSRange) -> CGFloat {
        guard r.length > 0 else { return 0 }
        var width: CGFloat = 0
        storage.enumerateAttributes(in: r) { attrs, sub, _ in
            guard attrs[.ezHidden] == nil else { return }
            width += storage.attributedSubstring(from: sub).size().width
        }
        return width
    }
}
