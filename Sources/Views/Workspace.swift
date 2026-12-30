import SwiftUI
import UniformTypeIdentifiers

struct Workspace: View {
    @EnvironmentObject var lab: Laboratory
    @LocalState private var drag = false

    private var empty: some View {
        VStack(spacing: 19) {
            Brand()
            Text("把两个视频，或成片与切片目录拖到这里。").font(.ui(16)).foregroundStyle(Ink.soft)
            HStack {
                Action(symbol: "plus", title: "新建比对", primary: true) { lab.show(.inputs) }
                Action(symbol: "play.rectangle", title: "打开示例", raised: true) { lab.example() }
            }
            if !lab.recent.isEmpty {
                HStack {
                    Text("最近核验").font(.ui(14, .semibold))
                    Spacer()
                    Text("打开后按当前文件重新检查").font(.ui(12)).foregroundStyle(Ink.muted)
                }.frame(width: 574).padding(.top, 17)
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(lab.recent) { item in
                            Button {
                                lab.start(item.a, item.b)
                            } label: {
                                HStack(spacing: 10) {
                                    Token(isB: false)
                                    Text(item.a.lastPathComponent).frame(maxWidth: .infinity, alignment: .leading)
                                    Glyph("arrow.right", 11)
                                    Token(isB: true)
                                    Text(item.b.lastPathComponent).frame(maxWidth: .infinity, alignment: .leading)
                                    Text(item.date.formatted(date: .numeric, time: .omitted))
                                        .foregroundStyle(Ink.muted).font(.ui(11.5))
                                }
                                .padding(.horizontal, 14).frame(height: 51).lineLimit(1).truncationMode(.middle).font(
                                    .ui(13, .medium))
                            }.buttonStyle(ControlStyle(raised: true)).help(item.a.path + " → " + item.b.path)
                        }
                    }.padding(.horizontal, 6)
                }.frame(width: 588, height: min(295, CGFloat(lab.recent.count) * 59))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func bodyPanel(_ review: Review) -> some View {
        GeometryReader { size in
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        StageTools()
                        Stage(review: review)
                        Transport(review: review)
                    }.padding(.horizontal, 18)
                    Rule()
                    Timeline(review: review).padding(.horizontal, 19).padding(.top, 10).padding(.bottom, 14)
                        .background(Ink.surface)
                }
                .frame(maxWidth: .infinity)
                if !lab.cinema {
                    Rule(vertical: true)
                    Inspector(review: review)
                        .frame(width: min(392, max(332, (size.size.width * 0.268).rounded())))
                }
            }
        }
    }

    private func modal(_ progress: ScanProgress) -> some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text(progress.stage).font(.ui(16, .semibold))
                Spacer()
                Text("\(Int(progress.fraction*100))%").font(.mono(15)).foregroundStyle(Ink.lime)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Ink.raised
                    Ink.lime.frame(width: max(3, geo.size.width * progress.fraction))
                }.clipShape(Capsule())
            }.frame(height: 5)
            HStack {
                Text(progress.detail).font(.ui(12.5)).monospacedDigit().foregroundStyle(Ink.muted).lineLimit(2)
                    .truncationMode(.middle)
                Spacer()
                Action(symbol: "", title: "停止", raised: true) { lab.cancel() }
            }
        }
        .padding(23).frame(width: 410).background(Ink.surface, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Ink.line))
    }

    private func error(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Glyph("exclamationmark.triangle.fill", 16).foregroundStyle(Ink.orange)
                Text("无法完成操作").font(.ui(16, .semibold))
            }
            Text(message).font(.ui(13.5)).foregroundStyle(Ink.soft).lineSpacing(3)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Action(symbol: "", title: "关闭", raised: true) { lab.alert = nil }.keyboardShortcut(.defaultAction)
            }
        }.padding(23).frame(width: 435)
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Ink.line))
    }

    var body: some View {
        ZStack {
            Ink.bg
            VStack(spacing: 0) {
                TopBar()
                Rule()
                if let review = lab.review { bodyPanel(review) } else if lab.progress == nil { empty } else { Spacer() }
            }
            .disabled(lab.sheet != nil || lab.progress != nil || lab.alert != nil)
            if let progress = lab.progress {
                Color.black.opacity(0.61)
                modal(progress)
            }
            if let sheet = lab.sheet {
                Color.black.opacity(0.6).onTapGesture { lab.sheet = nil }
                Dialogs(sheet: sheet)
            }
            if let message = lab.alert {
                Color.black.opacity(0.60)
                error(message)
            }
            if drag && lab.sheet == nil && lab.progress == nil {
                ZStack {
                    Ink.bg.opacity(0.92)
                    RoundedRectangle(cornerRadius: 18).strokeBorder(
                        Ink.lime, style: StrokeStyle(lineWidth: 2, dash: [10, 8])
                    ).padding(22)
                    VStack(spacing: 18) {
                        Glyph("square.and.arrow.down", 34).foregroundStyle(Ink.lime)
                        Text("松开以选择文件").font(.ui(21, .semibold))
                        Text("可以先确认 A / B 顺序").foregroundStyle(Ink.soft)
                    }
                }.allowsHitTesting(false)
            }
            if let toast = lab.toast {
                VStack {
                    Spacer()
                    Text(toast).font(.ui(13, .medium)).padding(.horizontal, 17).padding(.vertical, 11)
                        .background(Ink.raised, in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.12)))
                        .shadow(color: .black.opacity(0.4), radius: 8)
                }.padding(.bottom, 25).allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $drag) { providers in
            droppedFiles(providers) { lab.accept($0) }
        }
        .foregroundStyle(Ink.fg).tint(Ink.lime).preferredColorScheme(.dark)
        .frame(minWidth: 1090, minHeight: 735)
        .ignoresSafeArea()
    }
}
