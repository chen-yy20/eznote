import SwiftUI

/// First-launch tips shown over the editor; reopen from the 便签 menu or the menu bar icon.
struct OnboardingView: View {
    @EnvironmentObject private var store: NoteStore

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.35))
                .contentShape(Rectangle())
                .onTapGesture {}

            ScrollView {
                card
                    .padding(16)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: .infinity)
        }
        .onAppear {
            // Keep typing from landing in the note behind the card.
            DispatchQueue.main.async { MainWindow.window?.makeFirstResponder(nil) }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("欢迎使用 EzNote")
                .font(.system(size: 17, weight: .semibold))

            tip(title: "切换便签", detail: "点顶部的彩色圆点，或按 ⌘1 – ⌘7。圆点实心表示这张便签有内容。") {
                HStack(spacing: 1.2) {
                    ForEach(0..<NoteStore.count, id: \.self) { i in
                        Circle()
                            .fill(i < 3 ? NoteStore.colors[i] : .clear)
                            .overlay(Circle().strokeBorder(NoteStore.colors[i], lineWidth: 0.8))
                            .frame(width: 3.4, height: 3.4)
                    }
                }
            }

            tip(title: "固定在最前", detail: "点右上角的图钉或按 ⇧⌘F，窗口会悬浮在其他应用之上。悬浮时的透明度可在菜单栏图标里调整。") {
                Image(systemName: "pin.fill").foregroundColor(.accentColor)
            }

            tip(title: "随时唤醒", detail: "在任何应用里按 ⌥⌘N 呼出或隐藏 EzNote，也可以点菜单栏的便签图标。") {
                Text("⌥⌘N").font(.system(size: 10, weight: .semibold, design: .rounded))
            }

            tip(title: "直接写 Markdown", detail: "输入 # 标题、- 列表、**粗体** 会即时渲染；选中文字会弹出格式工具栏。") {
                Text("#").font(.system(size: 15, weight: .bold, design: .rounded))
            }

            HStack {
                Text("之后可在菜单栏图标或「便签」菜单里\n再次打开新手教程")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Button("开始使用") { store.finishOnboarding() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: 340, alignment: .leading)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
    }

    private func tip<Icon: View>(title: String, detail: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(alignment: .top, spacing: 12) {
            icon()
                .frame(width: 34, height: 34)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
