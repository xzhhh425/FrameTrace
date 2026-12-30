import SwiftUI

private struct SourceLine: View {
    @EnvironmentObject var lab: Laboratory
    let series: Series
    let isB: Bool
    let destination: URL
    var body: some View {
        HStack(spacing: 11) {
            Token(isB: isB)
            VStack(alignment: .leading, spacing: 3) {
                Text(series.name).font(.ui(13.5, .medium)).foregroundStyle(Ink.fg).lineLimit(1).truncationMode(.middle)
                let size = series.parts.count == 1 ? "\(series.first.width)×\(series.first.height)" : "顺序拼合"
                Text("\(size)   ·   \(series.count) 帧   ·   \(fixed(series.duration,2)) s")
                    .font(.ui(11.5)).monospacedDigit().foregroundStyle(Ink.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            IconButton(symbol: "folder", description: "在 Finder 中显示", size: 13, box: 25) { lab.reveal(destination) }
        }.help(destination.path)
    }
}

private struct Findings: View {
    @EnvironmentObject var lab: Laboratory
    let review: Review
    @LocalState private var hover: String?

    private func entry(_ item: Finding) -> some View {
        let selected = item.id == lab.selection
        let color = item.kind.color
        return Button {
            lab.jump(item)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Glyph(item.kind.symbol, 13, .semibold).foregroundStyle(color)
                        .frame(width: 19, height: 19)
                    Text(item.title).font(.ui(13.5, .semibold)).foregroundStyle(Ink.fg)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(clockText(review.time(item))).font(.mono(11.5)).foregroundStyle(color)
                }
                Text(item.detail).font(.ui(12.5)).lineSpacing(3).foregroundStyle(selected ? Ink.soft : Ink.muted)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if selected {
                    HStack(spacing: 5) {
                        Glyph("scope", 11)
                        Text(
                            item.range.count == 1
                                ? "第 \(item.focus+1) 帧" : "第 \(item.range.lowerBound+1)–\(item.range.upperBound) 帧"
                        )
                        .font(.ui(11.5, .medium))
                        Spacer()
                        Text(item.kind.inferred ? "推断" : "实测").font(.ui(11.5))
                    }.foregroundStyle(color)
                }
            }
            .padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selected
                    ? color.opacity(0.065) : hover == item.id ? Color.white.opacity(0.064) : Color.white.opacity(0.03),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10).strokeBorder(
                    selected ? color.opacity(0.52) : Color.white.opacity(0.076))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 ? item.id : nil }
        .id(item.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: review.findings.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.ui(13))
                Text(review.findings.isEmpty ? "检查完成" : "\(review.findings.count) 处待复核").font(.ui(12.5, .semibold))
                Spacer()
                Text("本机核验").font(.ui(11.5)).foregroundStyle(Ink.muted)
            }.foregroundStyle(review.findings.isEmpty ? Ink.lime : Ink.orange)
            Text(review.headline).font(.ui(21, .semibold)).foregroundStyle(Ink.fg)
                .fixedSize(horizontal: false, vertical: true)
            Text(review.summary).font(.ui(13)).lineSpacing(3.5).foregroundStyle(Ink.soft)
                .fixedSize(horizontal: false, vertical: true)
            Rule().padding(.vertical, 3)
        }
        .padding(.bottom, 4)
        if review.findings.isEmpty {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("文件载荷").foregroundStyle(Ink.muted)
                    Spacer()
                    Text(
                        review.scan.b.parts.count > 1
                            ? "逐片计入报告"
                            : (review.scan.a.first.sha256 == review.scan.b.first.sha256 ? "SHA-256 一致" : "SHA-256 不同"))
                }
                HStack {
                    Text("音频").foregroundStyle(Ink.muted)
                    Spacer()
                    Text(review.audioResult)
                }
                HStack {
                    Text("最大时间差").foregroundStyle(Ink.muted)
                    Spacer()
                    Text("\(fixed(review.maxDrift*1000)) ms")
                }
                if let n = review.firstChanged {
                    Action(symbol: "scope", title: "首个像素变化在第 \(n+1) 帧", raised: true) { lab.seek(n) }
                }
                Text("没有命中当前提示条件。重编码、调色或水印可能产生细节差异。")
                    .font(.ui(12)).foregroundStyle(Ink.muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }.font(.ui(13)).padding(.vertical, 3)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(review.findings) { item in entry(item) }
            }
        }
    }
}

private struct MediaDetails: View {
    let review: Review
    @EnvironmentObject var lab: Laboratory

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(name).font(.ui(12.5)).foregroundStyle(Ink.muted).frame(width: 86, alignment: .leading)
            Spacer(minLength: 0)
            Text(value).font(.ui(12.5, .medium)).monospacedDigit().foregroundStyle(Ink.fg)
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    private func digest(_ name: String, _ hash: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hash, forType: .string)
            lab.notify("已复制完整 SHA-256")
        } label: {
            HStack {
                Text(name).font(.ui(11.5))
                Spacer()
                Text(hash.prefix(14) + "…" + hash.suffix(6)).font(.mono(11))
                Glyph("doc.on.doc", 11)
            }.padding(.horizontal, 9).frame(height: 30)
        }.buttonStyle(ControlStyle(raised: true)).help(hash)
    }

    @ViewBuilder
    private func details(_ part: Part, b: Bool) -> some View {
        let m = part.media
        HStack(spacing: 8) {
            Token(isB: b)
            Text(m.source.name).font(.ui(13, .semibold)).lineLimit(1).truncationMode(.middle)
        }.padding(.bottom, 4)
        row("视频", "\(m.codec)  ·  \(m.resolution)")
        row("帧率 / 帧数", "\(fixed(Double(part.range.count)/part.duration,3)) fps  ·  \(part.range.count)")
        row("显示时长", clockText(part.duration))
        row("首帧 PTS", "\(fixed(part.firstPTS,6)) s")
        row("色彩", m.colorInfo)
        row("轨道", "视频 \(m.videoTracks)  ·  音频 \(m.audioTracks)")
        row("大小", formatSize(m.source.identity.byteCount))
        digest("文件摘要", m.sha256)
        if let audio = part.audio {
            row("音轨", "\(m.audioCodec)  ·  \(Int(m.sampleRate)) Hz  ·  \(m.channels) 声道")
            row("采样 / 声道", "\(audio.samples)")
            row("音频包", "\(audio.packets)")
            row("解码起止", "\(fixed(audio.start,3)) – \(fixed(audio.end,3)) s")
            if let end = m.audioEnd { row("轨道结束", "\(fixed(end,3)) s") }
            digest("音频载荷", audio.packetSHA)
        } else {
            row("音轨", "无")
        }
    }

    var body: some View {
        let n = min(lab.index, review.scan.b.count - 1)
        let b = review.scan.b.parts[review.scan.b.frames[n].part]
        VStack(alignment: .leading, spacing: 11) {
            row("同像素帧", "\(review.sameCount) / \(review.comparedCount)")
            row("音频核对", review.audioResult)
            if review.scan.b.parts.count > 1, let hash = review.scan.b.audioPacketSHA {
                row("切片总包数", "\(review.scan.b.packetCount)")
                digest("整组音频载荷", hash)
            }
            row("时间最大差", "\(fixed(review.maxDrift*1000,3)) ms")
            Rule().padding(.vertical, 5)
            details(review.scan.a.parts[0], b: false)
            Rule().padding(.vertical, 5)
            details(b, b: true)
            Text("使用首条启用轨，按编码方向比较。音频摘要仅覆盖解复用后的包载荷。").font(.ui(12)).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
        }
    }
}

private struct ScoreBox: View {
    @EnvironmentObject var lab: Laboratory
    let review: Review
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("同序帧 · 亮度 SSIM").font(.ui(12, .semibold)).foregroundStyle(Ink.soft)
                Spacer()
                if let worst = review.worstIndex {
                    Button {
                        lab.seek(worst)
                    } label: {
                        HStack(spacing: 4) {
                            Text("定位最低帧")
                            Glyph("arrow.up.forward", 10)
                        }.font(.ui(11.5, .medium)).foregroundStyle(Ink.lime)
                    }.buttonStyle(.plain).help("跳到相似度最低的同序帧    W")
                }
            }
            HStack(spacing: 0) {
                metric("当前", review.scan.metrics[lab.index]?.ssim, first: true)
                metric("均值", review.meanSSIM)
                metric("最低", review.worstIndex.flatMap { review.scan.metrics[$0]?.ssim })
            }
        }.padding(.horizontal, 19).padding(.vertical, 16)
            .background(Ink.surface)
            .help("按原始同序帧计算，试对齐不改变这些数据")
    }

    private func metric(_ name: String, _ value: Double?, first: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.ui(11.5)).foregroundStyle(Ink.muted)
            Text(value.map { fixed($0, 5) } ?? "—").font(.mono(14.5, .medium)).foregroundStyle(
                first ? Ink.fg : Ink.soft
            )
            .minimumScaleFactor(0.78).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Inspector: View {
    @EnvironmentObject var lab: Laboratory
    let review: Review
    private var tabs: [Panel] {
        review.scan.pair.isFolder ? [.findings, .media, .cuts, .notes] : [.findings, .media, .notes]
    }
    private var selectedPart: Int { review.scan.b.frames[min(lab.index, review.scan.b.count - 1)].part }

    private var reelTitle: String? {
        if lab.reelLabel != nil { return "停止连看" }
        switch lab.panel {
        case .findings: return review.findings.isEmpty ? nil : "连看这 \(review.findings.count) 处"
        case .cuts: return review.scan.b.parts.count > 1 ? "连看 \(review.scan.b.parts.count-1) 处接缝" : nil
        case .notes: return lab.marks.isEmpty ? nil : "连看 \(lab.marks.count) 个标记"
        case .media: return nil
        }
    }

    private var selectors: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.rawValue) { option in
                let active = lab.panel == option
                Button {
                    lab.panel = option
                } label: {
                    VStack(spacing: 0) {
                        HStack(spacing: 5) {
                            Text(option.rawValue).font(.ui(13, active ? .semibold : .medium)).foregroundStyle(
                                active ? Ink.fg : Ink.muted
                            ).lineLimit(1)
                            if option == .findings && !review.findings.isEmpty {
                                Text("\(review.findings.count)").font(.mono(10.5, .semibold))
                                    .foregroundStyle(active ? Ink.lime : Ink.muted)
                                    .padding(.horizontal, 5).frame(height: 17)
                                    .background(
                                        (active ? Ink.lime : Ink.muted).opacity(0.13),
                                        in: RoundedRectangle(cornerRadius: 5))
                            }
                            if option == .notes && !lab.marks.isEmpty {
                                Text("\(lab.marks.count)").font(.mono(10.5)).foregroundStyle(Ink.muted)
                            }
                        }
                        .padding(.horizontal, 3).frame(height: 41)
                        (active ? Ink.lime : Color.clear).frame(height: 2)
                    }.fixedSize(horizontal: true, vertical: false).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if option != tabs.last { Spacer(minLength: 6) }
            }
        }.padding(.horizontal, 20)
    }

    private var cuts: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            Text("按文件名自然排序 · \(review.scan.b.parts.count) 片").font(.ui(12)).foregroundStyle(Ink.muted).padding(
                .bottom, 6)
            ForEach(review.scan.b.parts.indices, id: \.self) { i in
                let part = review.scan.b.parts[i]
                Button {
                    lab.seek(part.range.lowerBound)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(part.media.source.name).font(.ui(13, .medium)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(clockText(part.start)).font(.mono(11.5))
                        }
                        Text(
                            "第 \(part.range.lowerBound + 1)–\(part.range.upperBound) 帧  ·  \(fixed(part.duration,3)) s"
                        )
                        .foregroundStyle(Ink.muted).font(.ui(12))
                    }.padding(11)
                }
                .buttonStyle(ControlStyle(active: i == selectedPart, raised: true)).id("part\(i)")
                .contextMenu { Button("在 Finder 中显示") { lab.reveal(part.media.source.url) } }
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 12) {
            Action(symbol: "bookmark", title: "标记当前帧", raised: true) { lab.show(.mark) }
            Text(
                lab.review?.scan.pair.isExample == true
                    ? "示例标记仅在本次打开期间保留，可随报告导出。" : "标记会随最近的 12 组文件保存在本机，文件内容变化后不会套用旧标记。"
            )
            .font(.ui(12)).lineSpacing(3).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            ForEach(lab.marks) { mark in
                Button {
                    lab.seek(mark.frame)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("#\(mark.frame+1)").font(.mono(12))
                            Spacer()
                            Text(clockText(review.time(mark.frame))).font(.mono(12))
                        }.foregroundStyle(Ink.lime)
                        Text(mark.note).font(.ui(13)).multilineTextAlignment(.leading).fixedSize(
                            horizontal: false, vertical: true)
                    }.padding(11)
                }.buttonStyle(ControlStyle(active: lab.index == mark.frame, raised: true))
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                SourceLine(series: review.scan.a, isB: false, destination: review.scan.pair.a.url)
                SourceLine(series: review.scan.b, isB: true, destination: review.scan.pair.target)
            }.padding(.horizontal, 20).padding(.top, 19).padding(.bottom, 14)
            selectors
            Rule()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        switch lab.panel {
                        case .findings: Findings(review: review)
                        case .media: MediaDetails(review: review)
                        case .cuts: cuts
                        case .notes: notes
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 19).padding(.vertical, 18)
                }
                .onChange(of: lab.selection) { _, id in
                    if lab.panel == .findings, let id { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) } }
                }
                .onChange(of: selectedPart) { _, part in
                    if lab.panel == .cuts { proxy.scrollTo("part\(part)") }
                }
                .onChange(of: lab.panel) { _, option in
                    if option == .cuts { DispatchQueue.main.async { proxy.scrollTo("part\(selectedPart)") } }
                }
            }
            if let reelTitle {
                Button {
                    lab.highlights()
                } label: {
                    HStack(spacing: 7) {
                        Glyph(lab.reelLabel == nil ? "play.rectangle.on.rectangle.fill" : "stop.fill", 13)
                        Text(reelTitle).font(.ui(13, .medium))
                    }.frame(maxWidth: .infinity).frame(height: 35)
                }
                .buttonStyle(ControlStyle(active: lab.reelLabel != nil, raised: true))
                .padding(.horizontal, 19).padding(.top, 9).padding(.bottom, 15)
                .help("只播放每个位置前后约一秒    P")
            }
            Rule()
            ScoreBox(review: review)
        }.background(Ink.surface)
    }
}
