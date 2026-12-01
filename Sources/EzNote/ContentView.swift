import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: NoteStore

    var body: some View {
        VStack(spacing: 0) {
            header
                .zIndex(1)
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
                let layout = DotLayout(width: geo.size.width)
                HStack(spacing: layout.spacing) {
                    ForEach(0..<NoteStore.count, id: \.self) { i in
                        dot(i, layout: layout)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .coordinateSpace(name: "dots")
                .contentShape(Rectangle())
                // Dragging a dot swaps notes, so it must not drag the window.
                .onHover { inside in MainWindow.window?.isMovableByWindowBackground = !inside }
                .overlay(alignment: .topLeading) {
                    if let i = store.hoveredDot, store.dragSource == nil {
                        preview(i)
                            .frame(width: 1, height: 1, alignment: .top)
                            .offset(x: layout.center(of: i), y: geo.size.height + 2)
                            .allowsHitTesting(false)
                    }
                }
            }
            .zIndex(1)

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

    /// Positions of the header dots: shrinks the gaps first, then the dots, so all seven fit.
    struct DotLayout {
        static let hitPadding: CGFloat = 3
        let width: CGFloat
        let size: CGFloat
        let spacing: CGFloat

        init(width: CGFloat) {
            let n = CGFloat(NoteStore.count)
            let pad = Self.hitPadding * 2
            let full: CGFloat = 12, minSize: CGFloat = 7
            let maxGap: CGFloat = 10, minGap: CGFloat = 1
            self.width = width
            spacing = min(maxGap, max(minGap, (width - n * (full + pad)) / (n - 1)))
            size = min(full, max(minSize, (width - (n - 1) * spacing) / n - pad))
        }

        private var pitch: CGFloat { size + Self.hitPadding * 2 + spacing }

        func center(of i: Int) -> CGFloat {
            let n = CGFloat(NoteStore.count)
            let total = n * pitch - spacing
            return (width - total) / 2 + (pitch - spacing) / 2 + CGFloat(i) * pitch
        }

        /// The dot nearest to `x`, or nil when the pointer has left the header strip.
        func index(atX x: CGFloat, y: CGFloat) -> Int? {
            guard abs(y) < 40 else { return nil }
            let first = center(of: 0)
            let i = Int(((x - first) / pitch).rounded())
            return min(max(i, 0), NoteStore.count - 1)
        }
    }

    private func preview(_ i: Int) -> some View {
        let text = store.preview(of: i)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(NoteStore.colors[i]).frame(width: 7, height: 7)
                Text("便签 \(i + 1)").font(.system(size: 11, weight: .semibold))
                Text("⌘\(i + 1)").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            Text(text.isEmpty ? "空白便签" : text)
                .font(.system(size: 11))
                .foregroundStyle(text.isEmpty ? .tertiary : .secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(width: 180, alignment: .leading)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        .fixedSize()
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

    private func dot(_ i: Int, layout: DotLayout) -> some View {
        let color = NoteStore.colors[i]
        let size = layout.size
        let isSelected = store.selected == i
        let isDragged = store.dragSource == i
        let isTarget = store.dragTarget == i && store.dragSource != i
        return Circle()
            .fill(store.notes[i].isEmpty ? Color.clear : color)
            .overlay(Circle().strokeBorder(color, lineWidth: size < 10 ? 1.2 : 1.5))
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.5), lineWidth: 1.5).padding(-4).opacity(isTarget ? 1 : 0))
            .scaleEffect(isDragged ? 1.5 : isSelected || isTarget ? 1.3 : 1)
            .opacity(isSelected || isDragged ? 1 : 0.7)
            .padding(DotLayout.hitPadding)
            .contentShape(Circle())
            .offset(x: isDragged ? store.dragOffset : 0)
            .zIndex(isDragged ? 1 : 0)
            .onTapGesture { store.selected = i }
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named("dots"))
                    .onChanged { value in
                        store.hoveredDot = nil
                        store.dragSource = i
                        store.dragOffset = value.translation.width
                        store.dragTarget = layout.index(atX: value.location.x, y: value.location.y - 14)
                    }
                    .onEnded { _ in
                        if let target = store.dragTarget, target != i { store.swapNotes(i, target) }
                        store.dragSource = nil
                        store.dragTarget = nil
                        store.dragOffset = 0
                    }
            )
            .onHover { inside in
                if inside { store.hoveredDot = i } else if store.hoveredDot == i { store.hoveredDot = nil }
            }
            .accessibilityLabel("便签 \(i + 1)")
            .animation(.easeOut(duration: 0.15), value: isSelected)
            .animation(.easeOut(duration: 0.15), value: isTarget)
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
            // Set once: the header dots turn it off while hovered.
            window?.isMovableByWindowBackground = true
            apply()
        }

        private func apply() {
            guard let window else { return }
            MainWindow.window = window
            window.alphaValue = opacity
            window.level = isFloating ? .floating : .normal
            window.collectionBehavior = isFloating ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
            window.titlebarAppearsTransparent = true
            glow.attach(to: window)
        }
    }
}
