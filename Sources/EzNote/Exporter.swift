import AppKit
import UniformTypeIdentifiers

/// Exports a note as a Markdown file, copying the images it references next to it.
@MainActor
enum Exporter {
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EzNote", isDirectory: true)
    }

    private static let clearKey = "exportClearsNote"
    private static let imageRe = try! NSRegularExpression(pattern: #"!\[[^\]]*\]\(([^)\s]+)\)"#)

    static func export(_ store: NoteStore, index: Int) {
        let text = store.notes[index]
        guard !text.isEmpty else { return NSSound.beep() }
        try? FileManager.default.createDirectory(at: defaultDirectory, withIntermediateDirectories: true)

        let panel = NSSavePanel()
        panel.title = "导出为 Markdown"
        panel.prompt = "导出"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        panel.directoryURL = defaultDirectory
        panel.nameFieldStringValue = fileName(for: store.title(of: index)) + ".md"

        let clear = NSButton(checkboxWithTitle: "导出后清空此便签", target: nil, action: nil)
        clear.state = UserDefaults.standard.bool(forKey: clearKey) ? .on : .off
        clear.sizeToFit()
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: clear.frame.width + 40, height: clear.frame.height + 16))
        clear.setFrameOrigin(NSPoint(x: 20, y: 8))
        accessory.addSubview(clear)
        panel.accessoryView = accessory

        let finish = { (response: NSApplication.ModalResponse) in
            guard response == .OK, let url = panel.url else { return }
            let clears = clear.state == .on
            UserDefaults.standard.set(clears, forKey: clearKey)
            do {
                try write(text, to: url)
                if clears { store.setText(index, "") }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
        if let window = MainWindow.window, window.isVisible {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }

    static func write(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
        let fm = FileManager.default
        let destination = url.deletingLastPathComponent()
        for m in imageRe.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
            let path = (text as NSString).substring(with: m.range(at: 1))
            guard !path.hasPrefix("/"), !path.contains("://") else { continue }
            let relative = path.removingPercentEncoding ?? path
            let source = MarkdownStyler.baseURL.appendingPathComponent(relative)
            let target = destination.appendingPathComponent(relative)
            guard fm.fileExists(atPath: source.path), !fm.fileExists(atPath: target.path) else { continue }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: source, to: target)
        }
    }

    private static func fileName(for title: String) -> String {
        let cleaned = title
            .components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|*_=~`"))
            .joined()
            .trimmingCharacters(in: .whitespaces)
        if !cleaned.isEmpty { return cleaned }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "EzNote-\(formatter.string(from: Date()))"
    }
}
