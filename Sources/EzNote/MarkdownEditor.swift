import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// WYSIWYG Markdown editor: the text stays plain Markdown, rendering is done with attributes.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layoutManager = MarkdownLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let tv = EzTextView(frame: .zero, textContainer: container)
        tv.autoresizingMask = [.width]
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.textContainerInset = NSSize(width: 12, height: 12)
        tv.typingAttributes = MarkdownStyler.baseAttributes
        // No foreground color and a neutral background, so colors applied to the selection stay visible.
        tv.selectedTextAttributes = [.backgroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.25)]
        tv.linkTextAttributes = [.foregroundColor: NSColor.linkColor, .cursor: NSCursor.pointingHand]

        let scroll = OverlayScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = tv

        tv.string = text
        tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        context.coordinator.restyle(tv)
        tv.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.frameDidChange(_:)),
            name: NSView.frameDidChangeNotification, object: tv
        )
        DispatchQueue.main.async { tv.window?.makeFirstResponder(tv) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? NSTextView, tv.string != text else { return }
        tv.string = text
        context.coordinator.restyle(tv)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        private var activeRange: NSRange?
        private var styledSelection: NSRange?
        private var styledWidth: CGFloat = 0

        init(_ parent: MarkdownEditor) { self.parent = parent }

        func restyle(_ tv: NSTextView) {
            guard !tv.hasMarkedText(), let storage = tv.textStorage else { return }
            let ns = tv.string as NSString
            let sel = tv.selectedRange()
            let active = ns.paragraphRange(for: NSRange(location: min(sel.location, ns.length), length: min(sel.length, ns.length - min(sel.location, ns.length))))
            activeRange = active
            styledSelection = sel
            styledWidth = imageWidth(tv)
            MarkdownStyler.apply(to: storage, active: active, caret: sel.length == 0 ? sel.location : nil, maxImageWidth: styledWidth)
        }

        private func imageWidth(_ tv: NSTextView) -> CGFloat {
            let padding = tv.textContainer?.lineFragmentPadding ?? 5
            return tv.bounds.width - tv.textContainerInset.width * 2 - padding * 2
        }

        @objc func frameDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView, abs(imageWidth(tv) - styledWidth) > 1 else { return }
            restyle(tv)
            (tv as? EzTextView)?.updateFormatToolbar()
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
            restyle(tv)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            let ns = tv.string as NSString
            let sel = tv.selectedRange()
            guard NSMaxRange(sel) <= ns.length else { return }
            if sel != styledSelection { restyle(tv) }
            (tv as? EzTextView)?.updateFormatToolbar()
        }

        private func isAtomic(_ tv: NSTextView, _ i: Int) -> Bool { tv.isAtomic(i) }

        /// Keeps the caret out of the middle of hidden HTML tags.
        func textView(
            _ textView: NSTextView,
            willChangeSelectionFromCharacterRange old: NSRange,
            toCharacterRange new: NSRange
        ) -> NSRange {
            guard new.length == 0 else { return new }
            var p = new.location
            guard isAtomic(textView, p - 1), isAtomic(textView, p) else { return new }
            if p < old.location {
                while isAtomic(textView, p - 1) { p -= 1 }
            } else {
                while isAtomic(textView, p) { p += 1 }
            }
            return NSRange(location: p, length: 0)
        }

        /// Backspace/forward-delete next to a hidden tag deletes the visible character beyond it,
        /// and removes the tags once their content is empty.
        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
            let sel = textView.selectedRange()
            guard !isDeleting, text == "", range.length == 1, sel.length == 0 else { return true }
            guard isAtomic(textView, range.location) else {
                guard isAtomic(textView, range.location - 1), isAtomic(textView, range.location + 1) else { return true }
                deleteCharacter(textView, at: range.location)
                return false
            }
            var p = range.location
            if range.location == sel.location - 1 {
                while isAtomic(textView, p) { p -= 1 }
            } else if range.location == sel.location {
                while isAtomic(textView, p) { p += 1 }
            } else {
                return true
            }
            let length = (textView.string as NSString).length
            guard p >= 0, p < length else { return false }
            deleteCharacter(textView, at: p)
            return false
        }

        /// Deletes the character at `p`, together with the tags around it if they would end up empty,
        /// as a single undo step.
        private func deleteCharacter(_ tv: NSTextView, at p: Int) {
            let ns = tv.string as NSString
            var r = ns.rangeOfComposedCharacterSequence(at: p)
            let after = ns.replacingCharacters(in: r, with: "") as NSString
            let line = after.lineRange(for: NSRange(location: min(p, after.length), length: 0))
            if let m = Self.emptyTagRe.matches(in: after as String, range: line)
                .first(where: { $0.range.location <= p && p <= NSMaxRange($0.range) }) {
                r = NSRange(location: m.range.location, length: m.range.length + r.length)
            }
            delete(tv, r)
        }

        private var isDeleting = false

        private func delete(_ tv: NSTextView, _ r: NSRange) {
            isDeleting = true
            defer { isDeleting = false }
            guard tv.shouldChangeText(in: r, replacementString: "") else { return }
            tv.textStorage?.replaceCharacters(in: r, with: "")
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: r.location, length: 0))
        }

        private static let emptyTagRe = try! NSRegularExpression(
            pattern: #"<u></u>|<span style="color:\s*#[0-9a-fA-F]{6}\s*;?"></span>"#
        )

        func textView(
            _ textView: NSTextView,
            shouldChangeTypingAttributes oldTypingAttributes: [String: Any],
            toAttributes newTypingAttributes: [NSAttributedString.Key: Any]
        ) -> [NSAttributedString.Key: Any] {
            var attrs = newTypingAttributes
            for key in MarkdownStyler.customKeys { attrs.removeValue(forKey: key) }
            if attrs[.foregroundColor] as? NSColor == MarkdownStyler.invisible {
                attrs[.foregroundColor] = NSColor.labelColor
            }
            return attrs
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertTab(_:)):
                return shiftIndent(textView, outdent: false)
            case #selector(NSResponder.insertBacktab(_:)):
                return shiftIndent(textView, outdent: true)
            case #selector(NSResponder.insertNewline(_:)):
                break
            default:
                return false
            }

            let sel = textView.selectedRange()
            guard sel.length == 0 else { return false }
            let ns = textView.string as NSString
            let lineStart = ns.lineRange(for: NSRange(location: sel.location, length: 0)).location
            let beforeCursor = NSRange(location: lineStart, length: sel.location - lineStart)
            let line = ns.substring(with: beforeCursor)
            guard let (next, content) = Self.listPrefix(line) else { return false }

            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                if Self.level(of: line) > 0, Self.isListItem(line) {
                    return shiftIndent(textView, outdent: true)
                }
                textView.insertText("", replacementRange: beforeCursor)
            } else {
                textView.insertText("\n" + next, replacementRange: sel)
            }
            return true
        }

        static let maxLevel = 2

        static func isListItem(_ line: String) -> Bool {
            guard let (next, _) = listPrefix(line) else { return false }
            return !next.hasSuffix("> ")
        }

        /// Nesting level: one per tab or per two spaces.
        static func level(of line: String) -> Int {
            let ws = line.prefix(while: { $0 == " " || $0 == "\t" })
            return ws.filter { $0 == "\t" }.count + ws.filter { $0 == " " }.count / 2
        }

        /// Indents/outdents every list item touched by the selection. Non-list lines keep default Tab behavior.
        private func shiftIndent(_ tv: NSTextView, outdent: Bool) -> Bool {
            let ns = tv.string as NSString
            let sel = tv.selectedRange()
            let paragraphs = ns.paragraphRange(for: sel)
            var lines = ns.substring(with: paragraphs).components(separatedBy: "\n")
            guard lines.contains(where: Self.isListItem) else { return outdent }

            var deltas = Array(repeating: 0, count: lines.count)
            for i in lines.indices where Self.isListItem(lines[i]) {
                let line = lines[i]
                if outdent {
                    if line.hasPrefix("\t") {
                        lines[i] = String(line.dropFirst())
                        deltas[i] = -1
                    } else {
                        let n = min(2, line.prefix(while: { $0 == " " }).count)
                        lines[i] = String(line.dropFirst(n))
                        deltas[i] = -n
                    }
                } else if Self.level(of: line) < Self.maxLevel {
                    lines[i] = "\t" + line
                    deltas[i] = 1
                }
            }
            let total = deltas.reduce(0, +)
            guard total != 0 else { return true }

            let replacement = lines.joined(separator: "\n")
            guard tv.shouldChangeText(in: paragraphs, replacementString: replacement) else { return true }
            tv.textStorage?.replaceCharacters(in: paragraphs, with: replacement)
            tv.didChangeText()

            let location = max(sel.location + deltas[0], paragraphs.location)
            let length = sel.length == 0 ? 0 : max(0, sel.length + total - deltas[0])
            tv.setSelectedRange(NSRange(location: location, length: length))
            return true
        }

        /// Returns the prefix for the next list item and the current item's content.
        static func listPrefix(_ line: String) -> (String, Substring)? {
            let ws = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
            let rest = line.dropFirst(ws.count)

            for marker in ["- ", "* ", "+ "] where rest.hasPrefix(marker) {
                let after = rest.dropFirst(2)
                for box in ["[ ] ", "[x] ", "[X] "] where after.hasPrefix(box) {
                    return (ws + marker + "[ ] ", after.dropFirst(4))
                }
                return (ws + marker, after)
            }

            let digits = rest.prefix(while: \.isNumber)
            if let n = Int(digits), rest.dropFirst(digits.count).hasPrefix(". ") {
                return (ws + "\(n + 1). ", rest.dropFirst(digits.count + 2))
            }

            if rest.hasPrefix("> ") {
                return (ws + "> ", rest.dropFirst(2))
            }
            return nil
        }
    }
}

/// Keeps overlay scrollers even when the system setting is "always show scroll bars".
final class OverlayScrollView: NSScrollView {
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }
}

/// Toggles task checkboxes on click instead of moving the caret, and pastes images as Markdown.
extension NSTextView {
    func isAtomic(_ i: Int) -> Bool {
        guard let storage = textStorage, i >= 0, i < storage.length else { return false }
        return storage.attribute(.ezAtomic, at: i, effectiveRange: nil) != nil
    }
}

final class EzTextView: NSTextView {
    /// The editor currently in the main window, for commands issued from outside it (e.g. the outline).
    static weak var current: EzTextView?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { Self.current = self }
    }

    /// Puts the caret at `location` and scrolls its line to the top of the view.
    func reveal(_ location: Int) {
        let location = min(location, (string as NSString).length)
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: location, length: 0))
        guard let lm = layoutManager, let tc = textContainer, let scroll = enclosingScrollView else { return }
        lm.ensureLayout(for: tc)
        let line = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: location), effectiveRange: nil)
        let clip = scroll.contentView
        let maxY = max(0, frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: min(max(line.minY + textContainerOrigin.y, 0), maxY)))
        scroll.reflectScrolledClipView(clip)
    }
    // AppKit's visual caret movement misplaces the caret next to null glyphs,
    // so steps over hidden HTML tags are done by character index instead.
    override func moveRight(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length == 0, isAtomic(sel.location) else { return super.moveRight(sender) }
        let ns = string as NSString
        var p = sel.location
        while isAtomic(p) { p += 1 }
        if p < ns.length { p = NSMaxRange(ns.rangeOfComposedCharacterSequence(at: p)) }
        setSelectedRange(NSRange(location: p, length: 0))
    }

    override func moveLeft(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length == 0, isAtomic(sel.location - 1) else { return super.moveLeft(sender) }
        let ns = string as NSString
        var p = sel.location
        while isAtomic(p - 1) { p -= 1 }
        if p > 0 { p = ns.rangeOfComposedCharacterSequence(at: p - 1).location }
        setSelectedRange(NSRange(location: p, length: 0))
    }

    /// Plain-text views otherwise disable Paste when the clipboard only holds an image.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.png, .tiff, .fileURL]
    }

    override func paste(_ sender: Any?) {
        guard let path = Self.saveImage(from: .general) else {
            super.paste(sender)
            return
        }
        let ns = string as NSString
        let sel = selectedRange()
        let atLineStart = sel.location == 0 || ns.character(at: sel.location - 1) == 0x0A
        insertText((atLineStart ? "" : "\n") + "![](\(path))\n", replacementRange: sel)
    }

    /// Copies a pasted image into `assets/` next to the notes and returns its relative path.
    private static func saveImage(from pasteboard: NSPasteboard) -> String? {
        let assets = MarkdownStyler.baseURL.appendingPathComponent("assets", isDirectory: true)
        let fm = FileManager.default

        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if let url = (pasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL])?.first {
            let name = uniqueName(ext: url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased())
            do {
                try fm.createDirectory(at: assets, withIntermediateDirectories: true)
                try fm.copyItem(at: url, to: assets.appendingPathComponent(name))
            } catch {
                return nil
            }
            return "assets/" + name
        }

        // Rich text sources often also carry a rendered image; only take it when there's no real text.
        if let text = pasteboard.string(forType: .string), URL(string: text)?.scheme == nil {
            return nil
        }
        let data: Data?
        if let png = pasteboard.data(forType: .png) {
            data = png
        } else if let image = NSImage(pasteboard: pasteboard), let tiff = image.tiffRepresentation {
            data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        } else {
            data = nil
        }
        guard let data else { return nil }

        let name = uniqueName(ext: "png")
        do {
            try fm.createDirectory(at: assets, withIntermediateDirectories: true)
            try data.write(to: assets.appendingPathComponent(name))
        } catch {
            return nil
        }
        return "assets/" + name
    }

    private static func uniqueName(ext: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = String(UInt32.random(in: 0...0xFFFF), radix: 16)
        return "img-\(formatter.string(from: Date()))-\(suffix).\(ext)"
    }

    private var isTrackingMouse = false

    private lazy var formatToolbar: NSHostingView<FormatToolbar> = {
        let view = NSHostingView(rootView: FormatToolbar { [weak self] in self?.applyFormat($0) })
        view.isHidden = true
        addSubview(view)
        return view
    }()

    private func isOverToolbar(_ event: NSEvent) -> Bool {
        !formatToolbar.isHidden && formatToolbar.frame.contains(convert(event.locationInWindow, from: nil))
    }

    // NSTextView resets the I-beam on every mouse move, overriding its subviews' cursors.
    override func mouseMoved(with event: NSEvent) {
        guard isOverToolbar(event) else { return super.mouseMoved(with: event) }
        NSCursor.pointingHand.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        guard isOverToolbar(event) else { return super.cursorUpdate(with: event) }
        NSCursor.pointingHand.set()
    }

    override func mouseDown(with event: NSEvent) {
        if toggleCheckbox(at: convert(event.locationInWindow, from: nil)) { return }
        // super runs the drag-selection loop; show the toolbar only once the mouse is released.
        isTrackingMouse = true
        super.mouseDown(with: event)
        isTrackingMouse = false
        updateFormatToolbar()
    }

    // NSTextView hides subviews from accessibility; expose the toolbar so VoiceOver can reach it.
    override func accessibilityChildren() -> [Any]? {
        var children = super.accessibilityChildren() ?? []
        if !formatToolbar.isHidden { children.append(formatToolbar) }
        return children
    }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        if !formatToolbar.isHidden, let window {
            let local = convert(window.convertPoint(fromScreen: point), from: nil)
            if formatToolbar.frame.contains(local) { return formatToolbar.accessibilityHitTest(point) }
        }
        return super.accessibilityHitTest(point)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers {
            case "b": applyFormat(.bold); return true
            case "i": applyFormat(.italic); return true
            case "u": applyFormat(.underline); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    func updateFormatToolbar() {
        let sel = selectedRange()
        let ns = string as NSString
        guard !isTrackingMouse, sel.length > 0, NSMaxRange(sel) <= ns.length,
              !ns.substring(with: sel).contains("\n"),
              let lm = layoutManager, let tc = textContainer else {
            formatToolbar.isHidden = true
            return
        }
        lm.ensureLayout(for: tc)
        let rect = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: sel, actualCharacterRange: nil), in: tc)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        let size = formatToolbar.fittingSize
        var y = rect.minY - size.height
        if y < visibleRect.minY { y = rect.maxY }
        let x = min(max(rect.midX - size.width / 2, bounds.minX), bounds.maxX - size.width)
        formatToolbar.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
        formatToolbar.isHidden = false
    }

    func applyFormat(_ action: FormatAction) {
        let sel = selectedRange()
        guard NSMaxRange(sel) <= (string as NSString).length else { return }
        switch action {
        case .bold: toggleStars(2, in: sel)
        case .italic: toggleStars(1, in: sel)
        case .underline: toggle(open: "<u>", close: "</u>", in: sel)
        case .highlight: toggle(open: "==", close: "==", in: sel)
        case .color(let hex): applyColor(hex, in: sel)
        }
        window?.makeFirstResponder(self)
    }

    private func replace(_ range: NSRange, with text: String, select: NSRange) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(select)
    }

    private func toggle(open: String, close: String, in sel: NSRange) {
        let ns = string as NSString
        let o = (open as NSString).length
        let c = (close as NSString).length
        let text = ns.substring(with: sel)

        if sel.location >= o, NSMaxRange(sel) + c <= ns.length,
           ns.substring(with: NSRange(location: sel.location - o, length: o)) == open,
           ns.substring(with: NSRange(location: NSMaxRange(sel), length: c)) == close {
            let outer = NSRange(location: sel.location - o, length: sel.length + o + c)
            replace(outer, with: text, select: NSRange(location: outer.location, length: sel.length))
        } else if sel.length >= o + c, text.hasPrefix(open), text.hasSuffix(close) {
            let inner = (text as NSString).substring(with: NSRange(location: o, length: sel.length - o - c))
            replace(sel, with: inner, select: NSRange(location: sel.location, length: sel.length - o - c))
        } else {
            replace(sel, with: open + text + close, select: NSRange(location: sel.location + o, length: sel.length))
        }
    }

    /// Bold (2) and italic (1) share `*`, so look at the whole run of stars around the selection:
    /// italic is on when a run is odd, bold when it has at least two.
    private func toggleStars(_ n: Int, in sel: NSRange) {
        let ns = string as NSString
        var before = 0
        while sel.location - before > 0, ns.character(at: sel.location - before - 1) == 0x2A { before += 1 }
        var after = 0
        while NSMaxRange(sel) + after < ns.length, ns.character(at: NSMaxRange(sel) + after) == 0x2A { after += 1 }

        func isOn(_ lead: Int, _ trail: Int) -> Bool {
            n == 1 ? (lead % 2 == 1 && trail % 2 == 1) : (lead >= 2 && trail >= 2)
        }
        let text = ns.substring(with: sel)
        let lead = text.prefix(while: { $0 == "*" }).count
        let trail = text.reversed().prefix(while: { $0 == "*" }).count

        if lead < text.count, isOn(lead, trail) {
            // The selection includes the markers themselves.
            let inner = (text as NSString).substring(with: NSRange(location: n, length: sel.length - 2 * n))
            replace(sel, with: inner, select: NSRange(location: sel.location, length: sel.length - 2 * n))
        } else if isOn(before, after) {
            let outer = NSRange(location: sel.location - n, length: sel.length + 2 * n)
            replace(outer, with: ns.substring(with: sel), select: NSRange(location: outer.location, length: sel.length))
        } else {
            let stars = String(repeating: "*", count: n)
            replace(sel, with: stars + ns.substring(with: sel) + stars,
                    select: NSRange(location: sel.location + n, length: sel.length))
        }
    }

    private static let spanOpenAtEnd = try! NSRegularExpression(pattern: #"<span style="color:\s*(#[0-9a-fA-F]{6})\s*;?">$"#)

    private func applyColor(_ hex: String, in sel: NSRange) {
        let ns = string as NSString
        let lineStart = ns.lineRange(for: NSRange(location: sel.location, length: 0)).location
        let prefixRange = NSRange(location: lineStart, length: sel.location - lineStart)
        let closeTag = "</span>"
        let closeLength = (closeTag as NSString).length
        let hasClose = NSMaxRange(sel) + closeLength <= ns.length
            && ns.substring(with: NSRange(location: NSMaxRange(sel), length: closeLength)) == closeTag

        if hasClose, let m = Self.spanOpenAtEnd.firstMatch(in: string, range: prefixRange) {
            let existing = ns.substring(with: m.range(at: 1))
            if existing.caseInsensitiveCompare(hex) == .orderedSame {
                let outer = NSRange(location: m.range.location, length: NSMaxRange(sel) + closeLength - m.range.location)
                replace(outer, with: ns.substring(with: sel), select: NSRange(location: m.range.location, length: sel.length))
            } else {
                let tag = "<span style=\"color:\(hex)\">"
                let shift = (tag as NSString).length - m.range.length
                replace(m.range, with: tag, select: NSRange(location: sel.location + shift, length: sel.length))
            }
            return
        }
        let tag = "<span style=\"color:\(hex)\">"
        replace(sel, with: tag + ns.substring(with: sel) + closeTag,
                select: NSRange(location: sel.location + (tag as NSString).length, length: sel.length))
    }

    private func toggleCheckbox(at viewPoint: NSPoint) -> Bool {
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 else { return false }
        let point = NSPoint(x: viewPoint.x - textContainerOrigin.x, y: viewPoint.y - textContainerOrigin.y)
        let index = lm.characterIndexForGlyph(at: lm.glyphIndex(for: point, in: tc))
        guard index < storage.length else { return false }

        var range = NSRange()
        guard let checked = storage.attribute(.ezCheckbox, at: index, effectiveRange: &range) as? Bool else { return false }
        let box = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: tc)
        guard box.insetBy(dx: -3, dy: -3).contains(point) else { return false }

        // range covers "- [x]"; flip the character inside the brackets.
        let mark = NSRange(location: NSMaxRange(range) - 2, length: 1)
        let replacement = checked ? " " : "x"
        if shouldChangeText(in: mark, replacementString: replacement) {
            storage.replaceCharacters(in: mark, with: replacement)
            didChangeText()
        }
        return true
    }
}
