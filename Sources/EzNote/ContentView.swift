import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: NoteStore

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            HStack(spacing: 0) {
                if store.showOutline {
                    OutlineSidebar(text: store.notes[store.selected]) { EzTextView.current?.reveal($0) }
                        .frame(width: store.outlineWidth)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    resizeHandle
                }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipped()
            footer
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 320, minHeight: 240)
        .background(NoteStore.colors[store.selected].opacity(0.04))
        .background(WindowConfigurator(
            isFloating: store.isFloating,
            opacity: store.isFloating ? store.floatingOpacity : 1,
            glowColor: NoteStore.colors[store.selected]
        ))
        .onAppear { MainWindow.open = openWindow }
    }

    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    private var header: some View {
        HStack(spacing: 10) {
            Spacer()
            ForEach(0..<NoteStore.count, id: \.self) { i in
                dot(i)
            }
            Spacer()
        }
        .overlay(alignment: .leading) {
            Button { store.toggleOutline() } label: {
                Image(systemName: "sidebar.left")
                    .foregroundColor(store.showOutline ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("目录")
            .help(store.showOutline ? "隐藏目录 (⌃⌘S)" : "显示目录 (⌃⌘S)")
            // Leaves room for the traffic-light buttons.
            .padding(.leading, 66)
        }
        .overlay(alignment: .trailing) {
            HStack(spacing: 10) {
                Button { Exporter.export(store, index: store.selected) } label: {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundColor(.secondary)
                }
                .accessibilityLabel("导出")
                .help("导出为 Markdown (⇧⌘E)")

                let isDark = colorScheme == .dark
                Button { store.appearance = isDark ? "light" : "dark" } label: {
                    Image(systemName: isDark ? "sun.max" : "moon")
                        .foregroundColor(.secondary)
                }
                .help(isDark ? "切换到浅色（右键可选跟随系统）" : "切换到深色（右键可选跟随系统）")
                .contextMenu { AppearancePicker() }

                Button { store.isFloating.toggle() } label: {
                    Image(systemName: store.isFloating ? "pin.fill" : "pin")
                        .foregroundColor(store.isFloating ? .accentColor : .secondary)
                }
                .help(store.isFloating ? "取消悬浮 (⇧⌘F)" : "窗口悬浮 (⇧⌘F)")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
    }

    /// Divider between the outline and the editor; drag to resize the outline.
    private var resizeHandle: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = store.outlineDragStart ?? store.outlineWidth
                                store.outlineDragStart = start
                                store.outlineWidth = min(max(start + value.translation.width, 100), 260)
                            }
                            .onEnded { _ in store.outlineDragStart = nil }
                    )
            }
    }

    private func dot(_ i: Int) -> some View {
        let color = NoteStore.colors[i]
        let isSelected = store.selected == i
        return Circle()
            .fill(store.notes[i].isEmpty ? Color.clear : color)
            .overlay(Circle().strokeBorder(color, lineWidth: 1.5))
            .frame(width: 12, height: 12)
            .scaleEffect(isSelected ? 1.3 : 1)
            .opacity(isSelected ? 1 : 0.7)
            .padding(3)
            .contentShape(Circle())
            .onTapGesture { store.selected = i }
            .help("便签 \(i + 1) (⌘\(i + 1))")
            .animation(.easeOut(duration: 0.15), value: isSelected)
    }

    private var content: some View {
        let index = store.selected
        return MarkdownEditor(text: Binding(get: { store.notes[index] }, set: { store.setText(index, $0) }))
            .id(index)
            .overlay(alignment: .topLeading) {
                if store.notes[index].isEmpty {
                    Text("开始输入，支持 Markdown…")
                        .font(.system(size: MarkdownStyler.bodySize))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 17)
                        .padding(.top, 12)
                        .allowsHitTesting(false)
                }
            }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Text("\(store.notes[store.selected].count) 字")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

struct WindowConfigurator: NSViewRepresentable {
    var isFloating: Bool
    var opacity: Double
    var glowColor: Color

    func makeNSView(context: Context) -> ConfigView { ConfigView() }

    func updateNSView(_ view: ConfigView, context: Context) {
        view.isFloating = isFloating
        view.opacity = opacity
        if view.glow.color != glowColor { view.glow.color = glowColor }
    }

    final class ConfigView: NSView {
        var isFloating = false { didSet { apply() } }
        var opacity = 1.0 { didSet { apply() } }
        let glow = GlowController()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window else { return }
            MainWindow.window = window
            window.alphaValue = opacity
            window.level = isFloating ? .floating : .normal
            window.collectionBehavior = isFloating ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
            window.isMovableByWindowBackground = true
            window.titlebarAppearsTransparent = true
            glow.attach(to: window)
        }
    }
}
