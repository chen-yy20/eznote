import AppKit

/// Checks GitHub Releases for a newer version and can replace the running app in place.
/// Updates downloaded by the app carry no quarantine flag, so users only go through
/// the Gatekeeper prompt once, on first install.
@MainActor
enum Updater {
    static let repo = "chen-yy20/eznote"
    static let autoCheckKey = "autoCheckUpdates"
    private static let lastCheckKey = "lastUpdateCheck"
    private static let skippedKey = "skippedVersion"
    private static let checkInterval: TimeInterval = 24 * 3600
    private static var timer: Timer?
    private static var isBusy = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    struct Release {
        let version: String
        let notes: String
        let page: URL
        let dmg: URL?
    }

    static func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { checkIfDue() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { checkIfDue() }
        }
    }

    private static func checkIfDue() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: autoCheckKey) as? Bool ?? true else { return }
        if let last = defaults.object(forKey: lastCheckKey) as? Date, Date().timeIntervalSince(last) < checkInterval {
            return
        }
        check(userInitiated: false)
    }

    static func check(userInitiated: Bool) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                let release = try await fetchLatest()
                UserDefaults.standard.set(Date(), forKey: lastCheckKey)
                if isNewer(release.version, than: currentVersion) {
                    if !userInitiated, UserDefaults.standard.string(forKey: skippedKey) == release.version { return }
                    prompt(release)
                } else if userInitiated {
                    alert("EzNote 已是最新版本", "当前版本 \(currentVersion)。")
                }
            } catch {
                if userInitiated { alert("检查更新失败", error.localizedDescription) }
            }
        }
    }

    /// The REST API gives release notes but is limited to 60 requests per hour per IP, which
    /// shared office networks easily exhaust; the web redirect has no such limit.
    private static func fetchLatest() async throws -> Release {
        do {
            return try await fetchFromAPI()
        } catch {
            return try await fetchFromRedirect()
        }
    }

    private static func fetchFromRedirect() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://github.com/\(repo)/releases/latest")!)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let page = response.url, (response as? HTTPURLResponse)?.statusCode == 200,
              page.deletingLastPathComponent().lastPathComponent == "tag" else {
            throw UpdateError("无法连接 GitHub，请检查网络后再试。")
        }
        let tag = page.lastPathComponent
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(
            version: version,
            notes: "",
            page: page,
            dmg: URL(string: "https://github.com/\(repo)/releases/download/\(tag)/EzNote-\(version).dmg")
        )
    }

    private static func fetchFromAPI() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw UpdateError("GitHub 返回状态码 \(status)，请稍后再试。") }

        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Payload: Decodable { let tag_name: String; let body: String?; let html_url: URL; let assets: [Asset] }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let tag = payload.tag_name
        return Release(
            version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag,
            notes: payload.body ?? "",
            page: payload.html_url,
            dmg: payload.assets.first { $0.name.hasSuffix(".dmg") }?.browser_download_url
        )
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    private static func prompt(_ release: Release) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "EzNote \(release.version) 可以更新了"
        let notes = summary(of: release.notes)
        alert.informativeText = "当前版本 \(currentVersion)。" + (notes.isEmpty ? "" : "\n\n" + notes)
        alert.addButton(withTitle: release.dmg == nil ? "前往下载" : "立即更新")
        alert.addButton(withTitle: "稍后")
        alert.addButton(withTitle: "跳过此版本")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let dmg = release.dmg {
                install(from: dmg, fallback: release.page)
            } else {
                NSWorkspace.shared.open(release.page)
            }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: skippedKey)
        default:
            break
        }
    }

    /// Release notes as plain text, without the installation section and images.
    private static func summary(of notes: String) -> String {
        var lines: [String] = []
        for line in notes.components(separatedBy: .newlines) {
            if line.hasPrefix("## 安装") { break }
            if line.hasPrefix("![") { continue }
            var l = line.replacingOccurrences(of: "**", with: "")
            if l.hasPrefix("## ") { l = "【" + l.dropFirst(3) + "】" }
            lines.append(l)
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > 600 ? text.prefix(600) + "…" : text
    }

    private static func install(from dmg: URL, fallback page: URL) {
        let target = Bundle.main.bundleURL
        let folder = target.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            failed("没有权限写入「\(folder.path)」。", page: page)
            return
        }
        isBusy = true
        let progress = ProgressPanel(text: "正在下载更新…")
        Task {
            defer {
                progress.close()
                isBusy = false
            }
            do {
                let (file, response) = try await URLSession.shared.download(from: dmg)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else { throw UpdateError("下载失败（状态码 \(status)）。") }
                progress.text = "正在安装…"
                try await Task.detached { try replaceApp(at: target, withAppIn: file) }.value
                relaunch(target)
            } catch {
                failed(error.localizedDescription, page: page)
            }
        }
    }

    nonisolated private static func replaceApp(at target: URL, withAppIn dmg: URL) throws {
        let fm = FileManager.default
        let mount = fm.temporaryDirectory.appendingPathComponent("EzNoteUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: dmg)
            try? fm.removeItem(at: mount)
        }
        try run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        defer { try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }

        let source = mount.appendingPathComponent("EzNote.app")
        guard fm.fileExists(atPath: source.path) else { throw UpdateError("安装包里没有找到 EzNote.app。") }
        // Staged next to the target so the final swap stays on one volume.
        let staged = target.deletingLastPathComponent().appendingPathComponent(".EzNote-update-\(UUID().uuidString).app")
        do {
            try run("/usr/bin/ditto", [source.path, staged.path])
            try run("/usr/bin/xattr", ["-cr", staged.path])
            _ = try fm.replaceItemAt(target, withItemAt: staged)
        } catch {
            try? fm.removeItem(at: staged)
            throw error
        }
    }

    nonisolated private static func run(_ tool: String, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        let stderr = Pipe()
        process.standardError = stderr
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw UpdateError("\((tool as NSString).lastPathComponent) 失败：\(message.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    /// Waits for this process to exit, then opens the freshly installed app.
    private static func relaunch(_ app: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; open \"$0\"", app.path]
        try? process.run()
        NSApp.terminate(nil)
    }

    private static func failed(_ reason: String, page: URL) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "自动更新失败"
        alert.informativeText = reason + "\n\n可以到下载页面手动下载新版本。"
        alert.addButton(withTitle: "打开下载页面")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(page) }
    }

    private static func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}

private struct UpdateError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Small floating panel with a spinner shown while an update downloads and installs.
@MainActor
private final class ProgressPanel {
    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    init(text: String) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 64),
                        styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false

        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        label.stringValue = text
        let stack = NSStackView(views: [spinner, label])
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView?.addSubview(stack)
        if let content = panel.contentView {
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            ])
        }
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() { panel.close() }
}
