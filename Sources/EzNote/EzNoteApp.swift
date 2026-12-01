import Carbon
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let showInDock = UserDefaults.standard.object(forKey: "showInDock") as? Bool ?? true
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
        NSApp.activate(ignoringOtherApps: true)
        hotKey = HotKey(keyCode: kVK_ANSI_N, modifiers: cmdKey | optionKey) {
            MainActor.assumeIsolated { MainWindow.toggle() }
        }
        MainActor.assumeIsolated { Updater.start() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { MainWindow.show() }
        return false
    }
}

@main
struct EzNoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = NoteStore()

    var body: some Scene {
        Window("EzNote", id: "main") {
            ContentView()
                .environmentObject(store)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 380, height: 460)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { Updater.check(userInitiated: true) }
            }
            CommandMenu("便签") {
                ForEach(0..<NoteStore.count, id: \.self) { i in
                    Button("便签 \(i + 1)") { store.selected = i }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
                Divider()
                Button(store.showOutline ? "隐藏目录" : "显示目录") { store.toggleOutline() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                Button("导出为 Markdown…") { Exporter.export(store, index: store.selected) }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                Divider()
                Button(store.isFloating ? "取消悬浮" : "窗口悬浮") { store.isFloating.toggle() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                AppearancePicker()
                    .environmentObject(store)
                Divider()
                Button("新手教程") { store.showOnboarding = true }
            }
        }

        MenuBarExtra("EzNote", systemImage: "note.text") {
            MenuBarMenu()
                .environmentObject(store)
        }
    }
}

struct AppearancePicker: View {
    @EnvironmentObject private var store: NoteStore

    var body: some View {
        Picker("外观", selection: $store.appearance) {
            Text("跟随系统").tag("system")
            Text("浅色").tag("light")
            Text("深色").tag("dark")
        }
    }
}

struct MenuBarMenu: View {
    @EnvironmentObject private var store: NoteStore

    var body: some View {
        Button("显示 / 隐藏 EzNote (⌥⌘N)") { MainWindow.toggle() }
        Divider()
        ForEach(0..<NoteStore.count, id: \.self) { i in
            Button("\(i + 1)  \(store.title(of: i))") {
                store.selected = i
                MainWindow.show()
            }
        }
        Button("导出当前便签为 Markdown…") {
            MainWindow.show()
            Exporter.export(store, index: store.selected)
        }
        Divider()
        Toggle("窗口悬浮", isOn: $store.isFloating)
        Picker("悬浮时透明度", selection: $store.floatingOpacity) {
            ForEach([1.0, 0.9, 0.8, 0.7, 0.6, 0.5], id: \.self) { v in
                Text("\(Int(v * 100))%").tag(v)
            }
        }
        AppearancePicker()
        Toggle("显示 Dock 图标", isOn: $store.showInDock)
        Button("新手教程") {
            store.showOnboarding = true
            MainWindow.show()
        }
        Divider()
        Button("检查更新…（当前 \(Updater.currentVersion)）") { Updater.check(userInitiated: true) }
        Toggle("自动检查更新", isOn: $store.autoCheckUpdates)
        Divider()
        Button("退出 EzNote") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
