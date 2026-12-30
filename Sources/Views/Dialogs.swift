import SwiftUI
import UniformTypeIdentifiers

func droppedFiles(_ providers: [NSItemProvider], perform: @escaping ([URL]) -> Void) -> Bool {
    let supported = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
    guard !supported.isEmpty else { return false }
    var result = [URL?](repeating: nil, count: supported.count)
    var remaining = supported.count
    for (i, source) in supported.enumerated() {
        source.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
            let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
            DispatchQueue.main.async {
                result[i] = url
                remaining -= 1
                if remaining == 0 { perform(result.compactMap { $0 }) }
            }
        }
    }
    return true
}

private struct FileSlot: View {
    @EnvironmentObject var lab: Laboratory
    let isB: Bool
    @LocalState private var targeted = false

    var body: some View {
        let file = isB ? lab.inputB : lab.inputA
        Button {
            lab.choose(isB)
        } label: {
            HStack(spacing: 14) {
                Token(isB: isB)
                VStack(alignment: .leading, spacing: 6) {
                    Text(file?.lastPathComponent ?? (isB ? "选择对照片或切片目录" : "选择基准片"))
                        .font(.ui(14, .semibold)).foregroundStyle(Ink.fg).lineLimit(1).truncationMode(.middle)
                    Text(file?.deletingLastPathComponent().path ?? (isB ? "交付视频，或仅含切片的文件夹" : "原片、历史成片或 merged.mp4"))
                        .font(.ui(12)).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Glyph(file == nil ? "plus.circle" : "arrow.triangle.2.circlepath", 17)
                    .foregroundStyle(file == nil ? Ink.soft : Ink.lime)
            }
            .padding(.horizontal, 18).frame(height: 80)
            .background(Ink.bg.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10).strokeBorder(
                    targeted ? Ink.lime : Ink.muted.opacity(0.45),
                    style: StrokeStyle(lineWidth: 1, dash: file == nil ? [5, 4] : []))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { items in
            droppedFiles(items) { lab.accept($0, slot: isB) }
        }
    }
}

struct Dialogs: View {
    @EnvironmentObject var lab: Laboratory
    let sheet: Sheet
    @LocalState private var entry = ""
    @LocalState private var tip = ""
    @LocalState private var images = true
    @FocusState private var entryActive: Bool

    private var title: String {
        switch sheet {
        case .help: return "操作与核验范围"
        case .inputs: return "新建比对"
        case .mark: return lab.currentMark == nil ? "标记这一帧" : "编辑标记"
        case .jump: return "跳到指定位置"
        case .export: return "导出核验报告"
        }
    }

    private var inputs: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("拖入两个本地视频，或用一条成片核对整组切片。")
                .font(.ui(13.5)).foregroundStyle(Ink.soft)
            FileSlot(isB: false)
            FileSlot(isB: true)
            HStack {
                Text("MP4 · M4V · MOV").font(.mono(11.5)).foregroundStyle(Ink.muted)
                Spacer()
                Button {
                    let a = lab.inputA
                    lab.inputA = lab.inputB
                    lab.inputB = a
                } label: {
                    Label("交换 A / B", systemImage: "arrow.up.arrow.down").font(.ui(12)).padding(6)
                }.buttonStyle(ControlStyle()).disabled(
                    lab.inputB == nil || lab.inputA == nil || lab.inputB.map(InputPair.directory) == true)
            }
            if let b = lab.inputB, InputPair.directory(b) {
                let items = (try? InputPair.files(in: b)) ?? []
                HStack {
                    Glyph("scissors", 13)
                    Text(
                        items.isEmpty
                            ? "没有可用切片，请检查目录层级"
                            : "\(items.count) 个切片，按数字顺序从 \(items.first!.lastPathComponent) 到 \(items.last!.lastPathComponent)"
                    )
                    .font(.ui(12.5)).lineLimit(2)
                }.foregroundStyle(items.isEmpty ? Ink.orange : Ink.lime)
            } else {
                Text("拖入同一次交付的 merged.mp4，可识别旁边的 segments 目录。")
                    .font(.ui(12)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            }
            Rule().padding(.vertical, 6)
            HStack {
                Action(symbol: "doc.on.clipboard", title: "从剪贴板读取") { lab.pasteInputs() }
                Spacer()
                Action(symbol: "", title: "取消") { lab.sheet = nil }
                Action(symbol: "play.fill", title: "开始核验", primary: true) {
                    if let a = lab.inputA, let b = lab.inputB { lab.start(a, b) }
                }.disabled(lab.inputA == nil || lab.inputB == nil).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func command(_ label: String, _ key: String) -> some View {
        HStack {
            Text(label).font(.ui(12.5)).foregroundStyle(Ink.soft)
            Spacer()
            Text(key).font(.mono(11.5)).foregroundStyle(Ink.fg).padding(.horizontal, 7)
                .frame(height: 23).background(Ink.raised, in: RoundedRectangle(cornerRadius: 4))
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 32) {
                VStack(spacing: 8) {
                    command("新建比对", "⌘ O")
                    command("拖入或粘贴本地文件", "⌘ V")
                    command("播放 / 暂停", "Space")
                    command("逐帧 / 每次 10 帧", "← → / ⇧")
                    command("上一处 / 下一处", "↑ ↓")
                    command("跳到帧号或时间", "G")
                    command("循环选中区间 / 连看", "R / P")
                    command("标记或编辑当前帧", "M")
                }
                VStack(spacing: 8) {
                    command("切换四种视图", "1  2  3  4")
                    command("按住单看 A / B", "A  B")
                    command("试对齐 / 恢复同序", "T")
                    command("定位最低 SSIM", "W")
                    command("缩放 / 恢复适应", "双击")
                    command("专注预览", "F")
                    command("复制核验结论", "⇧ ⌘ C")
                    command("导出离线报告", "⌘ E")
                }
            }
            Rule()
            Text("如何读图").font(.ui(14, .semibold))
            Text(
                "时间轴按帧序排列。差异柱越高，亮度 SSIM 越低。绿色上波是 A，紫色下波是 B。音频按各自时间显示，试听仅用来辅助定位。试对齐只移动预览中的 A。累积图显示同序帧每个 8×8 区块的平均绝对亮度差，色阶按本组数据归一。"
            )
            .font(.ui(12.5)).foregroundStyle(Ink.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            Text(Review.method + " " + Review.limits).font(.ui(12)).foregroundStyle(Ink.muted)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("帧探 \(Product.version)  ·  仅在本机运行").font(.ui(12)).foregroundStyle(Ink.muted)
                Spacer()
                Action(symbol: "", title: "知道了", primary: true) { lab.sheet = nil }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func submit() {
        guard let review = lab.review else { return }
        if sheet == .mark {
            lab.mark(String(entry.prefix(500)))
            return
        }
        let value = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 1, let n = Int(value), n > 0, n <= review.scan.length {
            lab.seek(n - 1)
        } else if (2...3).contains(parts.count) {
            let numbers = parts.compactMap { Double($0) }
            let seconds = numbers.reduce(0) { $0 * 60 + $1 }
            guard numbers.count == parts.count, numbers.allSatisfy({ $0.isFinite && $0 >= 0 }),
                numbers.dropFirst().allSatisfy({ $0 < 60 }), seconds < review.scan.longest.duration
            else {
                tip = "请输入片长内的时间，例如 00:05.667。"
                return
            }
            lab.seek(review.scan.longest.index(at: seconds + 0.0005))
        } else {
            tip = "请输入 1 到 \(review.scan.length) 之间的帧号，或分:秒.毫秒。"
            return
        }
        lab.sheet = nil
    }

    private var textInput: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                sheet == .mark
                    ? "第 \(lab.index+1) 帧  ·  \(clockText(lab.review?.time(lab.index) ?? 0))"
                    : "输入帧号（从 1 开始），或输入时间，如 00:05.667。"
            )
            .font(.ui(13)).foregroundStyle(Ink.soft)
            TextField(sheet == .mark ? "这里需要留意什么？" : "帧号或时间", text: $entry)
                .textFieldStyle(.plain).font(.ui(14)).focused($entryActive)
                .padding(12).background(Ink.bg, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.lime.opacity(0.45)))
                .onSubmit { submit() }
                .onAppear {
                    entry = sheet == .mark ? (lab.currentMark?.note ?? "") : ""
                    DispatchQueue.main.async { entryActive = true }
                }
            if !tip.isEmpty { Text(tip).font(.ui(12)).foregroundStyle(Ink.orange) }
            HStack {
                if sheet == .mark, lab.currentMark != nil {
                    Action(symbol: "trash", title: "移除标记") { lab.mark(nil) }
                }
                Spacer()
                Action(symbol: "", title: "取消") { lab.sheet = nil }
                Action(symbol: "", title: sheet == .mark ? "保存标记" : "跳转", primary: true) { submit() }
            }
        }
    }

    private var export: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("同一目录里包含可离线打开的报告、中文摘要、逐帧 CSV、JSON 清单和 SHA-256 校验文件。")
                .font(.ui(13.5)).foregroundStyle(Ink.soft).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            Toggle("在 HTML 中嵌入 A / B 对照画面", isOn: $images).toggleStyle(.switch).tint(Ink.lime).font(
                .ui(13.5, .semibold))
            Text(images ? "最多 24 组预览，优先保留你的标记。分享前请确认画面及文件名可以公开。" : "不会写入视频截图。报告保留文件名、指标和标记内容，请留意分享范围。")
                .font(.ui(12.5)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).foregroundStyle(Ink.muted)
            Rule()
            HStack {
                Spacer()
                Action(symbol: "", title: "取消") { lab.sheet = nil }
                Action(symbol: "folder", title: "选择保存位置", primary: true) { lab.export(images: images) }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(title).font(.ui(19, .semibold))
                Spacer()
                IconButton(symbol: "xmark", description: "关闭    Esc", size: 13) { lab.sheet = nil }
            }
            switch sheet {
            case .inputs: inputs
            case .mark, .jump: textInput
            case .help: help
            case .export: export
            }
        }
        .padding(24)
        .frame(width: sheet == .help ? 620 : sheet == .inputs ? 540 : 462)
        .background(Ink.surface, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.42), radius: 26, y: 14)
    }
}
