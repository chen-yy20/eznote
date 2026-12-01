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
        .overlay {
            if store.showOnboarding {
                OnboardingView().transition(.opacity)
            }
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
    /// Width of each side of the header; equal on both sides so the dots stay centered.
    /// The leading side leaves room for the traffic-light buttons.
    private static let headerSideWidth: CGFloat = 84

    private var header: some View {
        HStack(spacing: 6) {
            Button { store.toggleOutline() } label: {
                Image(systemName: "sidebar.left")
                    .foregroundColor(store.showOutline ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("目录")
            .help(store.showOutline ? "隐藏目录 (⌃⌘S)" : "显示目录 (⌃⌘S)")
            .frame(width: Self.headerSideWidth, alignment: .trailing)

            GeometryReader { geo in
                let m = Self.dotMetrics(for: geo.size.width)
                HStack(spacing: m.spacing) {
                    ForEach(0..<NoteStore.count, id: \.self) { i in
                        dot(i, size: m.size)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }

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
            .frame(width: Self.headerSideWidth, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
    }

    /// Shrinks the gaps first, then the dots, so all seven fit in `width`.
    private static func dotMetrics(for width: CGFloat) -> (size: CGFloat, spacing: CGFloat) {
        let n = CGFloat(NoteStore.count)
        let hitPadding: CGFloat = 6
        let full: CGFloat = 12, minSize: CGFloat = 7
        let maxGap: CGFloat = 10, minGap: CGFloat = 1
        let gap = min(maxGap, max(minGap, (width - n * (full + hitPadding)) / (n - 1)))
        let size = min(full, max(minSize, (width - (n - 1) * gap) / n - hitPadding))
        return (size, gap)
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

    private func dot(_ i: Int, size: CGFloat) -> some View {
        let color = NoteStore.colors[i]
        let isSelected = store.selected == i
        return Circle()
            .fill(store.notes[i].isEmpty ? Color.clear : color)
            .overlay(Circle().strokeBorder(color, lineWidth: size < 10 ? 1.2 : 1.5))
            .frame(width: size, height: size)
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
