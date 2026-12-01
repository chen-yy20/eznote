import AppKit
import SwiftUI

@MainActor
final class NoteStore: ObservableObject {
    nonisolated static let count = 7
    static let colors: [Color] = [.red, .orange, .yellow, .green, .teal, .blue, .purple]

    @Published private(set) var notes: [String]
    @Published var selected: Int {
        didSet { UserDefaults.standard.set(selected, forKey: "selected") }
    }
    @Published var isFloating: Bool {
        didSet { UserDefaults.standard.set(isFloating, forKey: "floating") }
    }
    @Published var floatingOpacity: Double {
        didSet { UserDefaults.standard.set(floatingOpacity, forKey: "floatingOpacity") }
    }
    /// "system", "light" or "dark".
    @Published var appearance: String {
        didSet {
            UserDefaults.standard.set(appearance, forKey: "appearance")
            Self.applyAppearance(appearance)
        }
    }
    @Published var showOutline: Bool {
        didSet { UserDefaults.standard.set(showOutline, forKey: "showOutline") }
    }
    @Published var outlineWidth: CGFloat {
        didSet { UserDefaults.standard.set(Double(outlineWidth), forKey: "outlineWidth") }
    }
    @Published var showOnboarding: Bool
    @Published var autoCheckUpdates: Bool {
        didSet { UserDefaults.standard.set(autoCheckUpdates, forKey: Updater.autoCheckKey) }
    }
    /// Sidebar width when the current resize drag started.
    var outlineDragStart: CGFloat?
    /// Header dot under the mouse, for the content preview bubble.
    @Published var hoveredDot: Int?
    /// Header dot being dragged, its horizontal offset, and the dot it would swap with.
    @Published var dragSource: Int?
    @Published var dragOffset: CGFloat = 0
    @Published var dragTarget: Int?
    @Published var showInDock: Bool {
        didSet {
            UserDefaults.standard.set(showInDock, forKey: "showInDock")
            NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
            MainWindow.show()
        }
    }

    private let directory: URL
    private var dirty = Set<Int>()
    private var saveWork: DispatchWorkItem?

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("EzNote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        directory = dir
        MarkdownStyler.baseURL = dir

        let loaded = (0..<Self.count).map { i in
            (try? String(contentsOf: Self.fileURL(i, in: dir), encoding: .utf8)) ?? ""
        }
        notes = loaded
        let index = min(max(UserDefaults.standard.integer(forKey: "selected"), 0), Self.count - 1)
        selected = index
        isFloating = UserDefaults.standard.bool(forKey: "floating")
        floatingOpacity = UserDefaults.standard.object(forKey: "floatingOpacity") as? Double ?? 1.0
        showOutline = UserDefaults.standard.bool(forKey: "showOutline")
        outlineWidth = CGFloat(UserDefaults.standard.object(forKey: "outlineWidth") as? Double ?? 140)
        showInDock = UserDefaults.standard.object(forKey: "showInDock") as? Bool ?? true
        showOnboarding = !UserDefaults.standard.bool(forKey: "onboardingDone")
        autoCheckUpdates = UserDefaults.standard.object(forKey: Updater.autoCheckKey) as? Bool ?? true
        appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system"
        Self.applyAppearance(appearance)

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    func setText(_ index: Int, _ text: String) {
        guard notes[index] != text else { return }
        notes[index] = text
        dirty.insert(index)
        scheduleSave()
    }

    func toggleOutline() {
        withAnimation(.easeInOut(duration: 0.2)) { showOutline.toggle() }
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: "onboardingDone")
        withAnimation(.easeOut(duration: 0.2)) { showOnboarding = false }
        DispatchQueue.main.async { EzTextView.current?.window?.makeFirstResponder(EzTextView.current) }
    }

    /// Swaps the contents of two notes; colors stay put and the selection follows the content.
    func swapNotes(_ a: Int, _ b: Int) {
        guard a != b else { return }
        notes.swapAt(a, b)
        dirty.formUnion([a, b])
        if selected == a { selected = b } else if selected == b { selected = a }
        flush()
    }

    /// First words of a note as plain text, for hover previews.
    func preview(of index: Int, limit: Int = 40) -> String {
        var text = notes[index]
        let rules: [(pattern: String, template: String)] = [
            (#"<[^>]+>"#, ""),                                            // HTML tags
            (#"!\[[^\]]*\]\([^)]*\)"#, "[图片]"),                          // images
            (#"\[([^\]]*)\]\([^)]*\)"#, "$1"),                             // links keep their text
            (#"(?m)^\s*(#{1,6}|>|[-*+](\s\[[ xX]\])?|\d+\.)\s+"#, ""),     // block markers
            (#"(?m)^\s*\|?\s*:?-{3,}.*$"#, ""),                           // table delimiter rows
            (#"[*~`]"#, ""),                                              // inline markers
            (#"\|"#, " "),                                                // table pipes
        ]
        for rule in rules {
            text = text.replacingOccurrences(of: rule.pattern, with: rule.template, options: .regularExpression)
        }
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.count > limit ? words.prefix(limit) + "…" : words
    }

    func title(of index: Int) -> String {
        let line = notes[index].split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let line else { return "（空白）" }
        let cleaned = line.trimmingCharacters(in: CharacterSet(charactersIn: "#>-*+[] xX").union(.whitespaces))
        return String(cleaned.prefix(24))
    }

    func flush() {
        saveWork?.cancel()
        for i in dirty {
            try? notes[i].write(to: Self.fileURL(i, in: directory), atomically: true, encoding: .utf8)
        }
        dirty.removeAll()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private static func applyAppearance(_ value: String) {
        switch value {
        case "light": NSApp?.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp?.appearance = NSAppearance(named: .darkAqua)
        default: NSApp?.appearance = nil
        }
    }

    private static func fileURL(_ index: Int, in dir: URL) -> URL {
        dir.appendingPathComponent("note-\(index + 1).md")
    }
}
