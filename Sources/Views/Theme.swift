import SwiftUI

// Use the property wrapper available in the standalone macOS Command Line Tools.
typealias LocalState<Value> = SwiftUI.State<Value>

extension Color {
    init(_ rgb: UInt32) {
        self.init(
            .sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

enum Ink {
    static let bg = Color(0x101113)
    static let surface = Color(0x18191C)
    static let panel = Color(0x1B1C20)
    static let raised = Color(0x24262B)
    static let line = Color(0x303238)
    static let fg = Color(0xF3F4F7)
    static let soft = Color(0xBDBFC9)
    static let muted = Color(0x979CA8)
    static let lime = Color(0xCEFA78)
    static let lavender = Color(0xBAA9FF)
    static let orange = Color(0xFFAD74)
    static let aqua = Color(0x77DAD8)
}

extension FindingKind {
    var color: Color {
        switch self {
        case .audio, .audioShift, .silence: return Ink.lavender
        case .freeze: return Ink.aqua
        default: return Ink.orange
        }
    }
}

extension Font {
    static func ui(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
    static func mono(_ size: CGFloat, _ weight: Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct Rule: View {
    var vertical = false
    var body: some View {
        if vertical { Ink.line.frame(width: 1) } else { Ink.line.frame(height: 1) }
    }
}

struct Glyph: View {
    let symbol: String
    var size: CGFloat = 15
    var weight: Font.Weight = .medium
    init(_ symbol: String, _ size: CGFloat = 15, _ weight: Font.Weight = .medium) {
        self.symbol = symbol
        self.size = size
        self.weight = weight
    }
    var body: some View {
        Image(systemName: symbol).font(.ui(size, weight)).imageScale(.medium)
    }
}

struct ControlStyle: ButtonStyle {
    var active = false
    var raised = false
    var primary = false
    var radius: CGFloat = 7
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, active: active, raised: raised, primary: primary, radius: radius)
            .opacity(enabled ? 1 : 0.36)
    }

    private struct Face: View {
        let configuration: ButtonStyle.Configuration
        let active: Bool, raised: Bool, primary: Bool
        let radius: CGFloat
        @LocalState private var over = false
        var body: some View {
            configuration.label
                .foregroundStyle(primary ? Ink.bg : active ? Ink.lime : over ? Ink.fg : Ink.soft)
                .background(
                    primary ? Ink.lime : active ? Ink.lime.opacity(0.09) : raised ? Ink.raised : Color.clear,
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                )
                .background(
                    over && !primary ? Color.white.opacity(0.06) : Color.clear,
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            primary ? .clear : raised ? .white.opacity(0.08) : active ? Ink.lime.opacity(0.18) : .clear)
                )
                .contentShape(Rectangle())
                .opacity(configuration.isPressed ? 0.66 : 1)
                .brightness(primary && over ? 0.045 : 0)
                .onHover { over = $0 }
        }
    }
}

struct Action: View {
    let symbol: String
    let title: String
    var primary = false
    var raised = false
    var active = false
    var perform: () -> Void
    var body: some View {
        Button(action: perform) {
            HStack(spacing: 6) {
                if !symbol.isEmpty { Glyph(symbol, 13, primary ? .bold : .medium) }
                Text(title).font(.ui(13, primary ? .semibold : .medium)).lineLimit(1)
            }.padding(.horizontal, 13).frame(height: 33)
        }.buttonStyle(ControlStyle(active: active, raised: raised, primary: primary))
    }
}

struct IconButton: View {
    let symbol: String
    let description: String
    var size: CGFloat = 15
    var active = false
    var box: CGFloat = 30
    var perform: () -> Void
    var body: some View {
        Button(action: perform) { Glyph(symbol, size).frame(width: box, height: box) }
            .buttonStyle(ControlStyle(active: active))
            .help(description).accessibilityLabel(description)
    }
}

struct LabelPill: View {
    let text: String
    var color: Color = Ink.muted
    var body: some View {
        Text(text).lineLimit(1).font(.ui(11.5, .medium)).foregroundStyle(color)
            .padding(.horizontal, 7).frame(height: 21)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
    }
}

struct Token: View {
    let isB: Bool
    var body: some View {
        Text(isB ? "B" : "A").font(.mono(12, .bold)).foregroundStyle(Ink.bg)
            .frame(width: 21, height: 21)
            .background(isB ? Ink.lavender : Ink.lime, in: RoundedRectangle(cornerRadius: 5))
    }
}

struct Brand: View {
    var body: some View {
        HStack(spacing: 7) {
            Canvas { c, s in
                var path = Path()
                path.move(to: CGPoint(x: 9, y: 4))
                path.addLine(to: CGPoint(x: 3, y: 4))
                path.addLine(to: CGPoint(x: 3, y: 23))
                path.addLine(to: CGPoint(x: 9, y: 23))
                path.move(to: CGPoint(x: 18, y: 23))
                path.addLine(to: CGPoint(x: 24, y: 23))
                path.addLine(to: CGPoint(x: 24, y: 4))
                path.addLine(to: CGPoint(x: 18, y: 4))
                path.move(to: CGPoint(x: 16.5, y: 2))
                path.addLine(to: CGPoint(x: 10.5, y: 25))
                c.stroke(
                    path, with: .color(Ink.lime), style: StrokeStyle(lineWidth: 2.7, lineCap: .round, lineJoin: .round))
            }.frame(width: 27, height: 27)
            Text("帧探").font(.ui(19, .bold)).tracking(0.4).foregroundStyle(Ink.fg)
        }
    }
}

struct DragHandle: NSViewRepresentable {
    class Handle: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ nsView: Handle, context: Context) {}
}

struct TopBar: View {
    @EnvironmentObject var lab: Laboratory
    private var title: String {
        let text = lab.review?.scan.pair.title ?? "最近打开"
        return text.count > 18 ? String(text.prefix(10)) + "…" + String(text.suffix(6)) : text
    }
    var body: some View {
        HStack(spacing: 8) {
            Brand().padding(.leading, 99)
            Rule(vertical: true).frame(height: 20).padding(.horizontal, 12)
            Menu {
                Button("越岭 · 内置示例") { lab.example() }
                if !lab.recent.isEmpty {
                    Divider()
                    ForEach(lab.recent) { item in
                        Button(
                            "\(item.a.lastPathComponent)  →  \(item.b.lastPathComponent)   ·   \(item.date.formatted(date:.numeric,time:.shortened))"
                        ) {
                            lab.start(item.a, item.b)
                        }
                    }
                    Divider()
                    Button("清除最近记录与已存标记") { lab.clearHistory() }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(title).font(.ui(14, .semibold)).lineLimit(1).truncationMode(.middle)
                    Glyph("chevron.down", 10, .semibold).foregroundStyle(Ink.muted)
                }
                .frame(height: 34).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize(horizontal: true, vertical: false)
            .help("最近打开 · 选择示例或历史记录")
            if lab.review?.scan.pair.isExample == true { LabelPill(text: "内置示例", color: Ink.soft) }
            Spacer(minLength: 10)
            IconButton(symbol: "keyboard", description: "快捷键与核验口径    ?", size: 16) { lab.show(.help) }
            Action(symbol: "doc.on.doc", title: "复制结论") { lab.copyConclusion() }
                .disabled(lab.review == nil).help("复制可直接粘贴的中文排查摘要    ⇧⌘C")
            Action(symbol: "square.and.arrow.up", title: "导出报告", raised: true) { lab.show(.export) }
                .disabled(lab.review == nil).help("保存独立报告和数据    ⌘E")
            Action(symbol: "plus", title: "新建比对", primary: true) { lab.show(.inputs) }.help("打开视频或切片目录    ⌘O")
        }
        .padding(.trailing, 20)
        .frame(height: 52)
        .background(DragHandle())
        .background(Ink.surface)
    }
}
