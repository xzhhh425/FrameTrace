import SwiftUI

struct StageTools: View {
    @EnvironmentObject var lab: Laboratory

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(DisplayMode.allCases, id: \.self) { option in
                    Button {
                        lab.setMode(option)
                    } label: {
                        HStack(spacing: 6) {
                            Glyph(option.icon, 13)
                            Text(option.rawValue).font(.ui(12.5, .medium))
                        }.padding(.horizontal, 12).frame(height: 28)
                    }
                    .buttonStyle(ControlStyle(active: lab.mode == option, radius: 6))
                    .help(option.description)
                }
            }.padding(3).background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 8))
            Spacer(minLength: 0)
            if lab.canAlign || lab.aligned {
                let delta = lab.currentShift
                Button {
                    lab.setAlignment()
                } label: {
                    HStack(spacing: 5) {
                        Glyph(lab.aligned ? "link" : "arrow.left.arrow.right", 12)
                        Text(lab.aligned ? "恢复同序" : "试对齐 \(delta > 0 ? "+" : "")\(delta) 帧").font(.ui(12, .medium))
                            .lineLimit(1)
                    }.padding(.horizontal, 10).frame(height: 28)
                }
                .buttonStyle(ControlStyle(active: lab.aligned, raised: !lab.aligned))
                .help("用疑似对应的 A 帧复看。不会改动原始统计    T")
                Rule(vertical: true).frame(height: 16).padding(.horizontal, 4)
            }
            Menu {
                ForEach([1, 2, 4, 8], id: \.self) { value in
                    Button(value == 1 ? "适应窗口" : "\(value)×") {
                        lab.zoom = Double(value)
                        lab.pan = .zero
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(lab.zoom == 1 ? "适应" : "\(Int(lab.zoom))×").font(.ui(12.5, .medium))
                    Glyph("chevron.down", 10)
                }
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("放大后拖动画面平移，双击复位")
            IconButton(
                symbol: lab.cinema ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                description: "专注预览    F", size: 14, active: lab.cinema
            ) { lab.cinema.toggle() }
        }.foregroundStyle(Ink.soft).frame(height: 51)
    }
}

private struct StageBadge: View {
    var isB: Bool
    let text: String
    let frame: Int
    var body: some View {
        HStack(spacing: 7) {
            Token(isB: isB)
            Text(text).font(.ui(12, .medium)).lineLimit(1).truncationMode(.middle)
            Text("#\(frame+1)").font(.mono(11, .medium)).foregroundStyle(.white.opacity(0.76))
        }.padding(.leading, 5).padding(.trailing, 10).frame(height: 30)
            .foregroundStyle(.white).background(Color(0x0B0C0E).opacity(0.82), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.1)))
    }
}

struct Stage: View {
    @EnvironmentObject var lab: Laboratory
    let review: Review
    @LocalState private var startPan: CGSize?
    @LocalState private var draggingDivider = false

    private func imageBox(_ image: CGImage?, _ size: CGSize, text: String) -> some View {
        ZStack {
            Color(0x07080A)
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(lab.zoom > 2 ? .none : .high).scaledToFit()
                    .frame(width: size.width, height: size.height).scaleEffect(lab.zoom).offset(lab.pan)
            } else {
                Text(text).font(.ui(13)).foregroundStyle(Ink.muted).multilineTextAlignment(.center).padding(12)
            }
        }.frame(width: size.width, height: size.height).clipped()
    }

    private func visibleSize(_ size: CGSize, _ pair: DisplayFrames) -> CGSize {
        guard lab.mode != .side, let image = (pair.a ?? pair.b) else { return size }
        let ratio = CGFloat(image.width) / CGFloat(image.height)
        if size.width / max(1, size.height) > ratio {
            return CGSize(width: size.height * ratio, height: size.height)
        }
        return CGSize(width: size.width, height: size.width / ratio)
    }

    @ViewBuilder
    private func preview(_ pair: DisplayFrames, size: CGSize) -> some View {
        let pos = lab.wipe * size.width
        let half = CGSize(width: max(1, (size.width - 2) / 2), height: size.height)
        let split = lab.mode == .wipe && lab.peek == nil
        if let peek = lab.peek {
            imageBox(peek == "A" ? pair.a : pair.b, size, text: "此处没有对应帧")
        } else {
            switch lab.mode {
            case .wipe:
                imageBox(pair.b, size, text: "B 已结束")
                imageBox(pair.a, size, text: "A 已结束").mask(alignment: .leading) { Rectangle().frame(width: pos) }
                if split {
                    ZStack {
                        Rectangle().fill(.white).frame(width: 1.6, height: size.height).shadow(
                            color: .black.opacity(0.32), radius: 1)
                        HStack(spacing: 4) {
                            Glyph("chevron.left", 10, .bold)
                            Glyph("chevron.right", 10, .bold)
                        }
                        .foregroundStyle(Color.black).frame(width: 32, height: 32)
                        .background(.white, in: Circle()).shadow(color: .black.opacity(0.28), radius: 5, y: 2)
                    }.position(x: pos, y: size.height / 2)
                }
            case .side:
                HStack(spacing: 2) {
                    imageBox(pair.a, half, text: "A 已结束")
                    imageBox(pair.b, half, text: "B 已结束")
                }
            case .difference:
                imageBox(pair.difference, size, text: "两侧都有画面且显示尺寸相同时才能计算差值")
            case .heat:
                imageBox(pair.difference, size, text: "没有相同尺寸的帧可以累积")
            }
        }
    }

    private func gesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1).onChanged { value in
            if startPan == nil {
                startPan = lab.pan
                draggingDivider =
                    lab.mode == .wipe && (lab.zoom == 1 || abs(value.startLocation.x - lab.wipe * size.width) < 24)
            }
            if draggingDivider {
                lab.wipe = min(0.998, max(0.002, value.location.x / size.width))
            } else if lab.zoom > 1 {
                let x = (startPan?.width ?? 0) + value.translation.width
                let y = (startPan?.height ?? 0) + value.translation.height
                let limit = size.width * (lab.zoom - 1) / (lab.mode == .side ? 4 : 2)
                let vertical = size.height * (lab.zoom - 1) / 2
                lab.pan = CGSize(width: min(limit, max(-limit, x)), height: min(vertical, max(-vertical, y)))
            }
        }.onEnded { _ in
            startPan = nil
            draggingDivider = false
        }
    }

    @ViewBuilder private func badges(_ pair: DisplayFrames) -> some View {
        if lab.mode == .heat && lab.peek == nil {
            HStack(spacing: 10) {
                Text("全片累积差异").font(.ui(12, .medium))
                Text("弱").font(.ui(11))
                LinearGradient(
                    colors: [Color(0x202855), Color(0x6D3791), Color(0xE64D4E), Color(0xFFF9B3)], startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 78, height: 7).clipShape(Capsule())
                Text("强").font(.ui(11))
            }.padding(.horizontal, 12).frame(height: 31).background(
                .black.opacity(0.72), in: RoundedRectangle(cornerRadius: 6))
        } else if lab.mode == .difference && lab.peek == nil {
            LabelPill(text: "绝对差值 ×6", color: Ink.lime).background(
                .black.opacity(0.85), in: RoundedRectangle(cornerRadius: 5))
        } else {
            HStack(alignment: .top) {
                if lab.peek != "B", pair.a != nil {
                    StageBadge(
                        isB: false, text: lab.aligned && pair.leftIndex != pair.rightIndex ? "基准 · 已对齐" : "基准片",
                        frame: pair.leftIndex)
                }
                Spacer()
                if lab.peek != "A", pair.b != nil {
                    let part = review.scan.b.frames[pair.rightIndex].part
                    StageBadge(
                        isB: true,
                        text: review.scan.pair.isFolder ? review.scan.b.parts[part].media.source.name : "对照片",
                        frame: pair.rightIndex)
                }
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(0x07080A)
                if let pair = lab.frames {
                    let size = visibleSize(geo.size, pair)
                    ZStack {
                        preview(pair, size: size)
                        VStack {
                            badges(pair).padding(15)
                            Spacer()
                            if let label = lab.reelLabel {
                                Text(label).lineLimit(1).font(.ui(13, .medium)).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 33).background(
                                        .black.opacity(0.8), in: Capsule()
                                    ).padding(.bottom, 18)
                            } else if let adjusted = pair.alignedScore, let raw = review.scan.metrics[pair.rightIndex] {
                                Text("亮度 SSIM    \(fixed(raw.ssim,5))  →  \(fixed(adjusted,5))")
                                    .font(.mono(13, .medium)).foregroundStyle(Ink.lime)
                                    .padding(.horizontal, 14).frame(height: 33).background(
                                        .black.opacity(0.8), in: Capsule()
                                    ).padding(.bottom, 18)
                            }
                        }.allowsHitTesting(false)
                    }
                    .frame(width: size.width, height: size.height)
                    .contentShape(Rectangle()).clipped()
                    .gesture(gesture(size: size))
                    .onTapGesture(count: 2) {
                        lab.zoom = lab.zoom == 1 ? 2 : 1
                        lab.pan = .zero
                    }
                } else {
                    Text("当前画面不可用，请重新核验文件").foregroundStyle(Ink.muted)
                }
            }.frame(width: geo.size.width, height: geo.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.07)))
    }
}

struct Transport: View {
    @EnvironmentObject var lab: Laboratory
    let review: Review

    var body: some View {
        ZStack {
            HStack(spacing: 3) {
                Button {
                    lab.show(.jump)
                } label: {
                    HStack(spacing: 6) {
                        Text(clockText(review.time(lab.index))).foregroundStyle(Ink.fg)
                        Text("/").foregroundStyle(Ink.muted.opacity(0.55))
                        Text(clockText(review.scan.duration)).foregroundStyle(Ink.muted)
                    }.font(.mono(13.5, .medium)).padding(.horizontal, 5).frame(height: 28)
                }.buttonStyle(ControlStyle()).help("跳到指定帧或时间    G")
                IconButton(
                    symbol: lab.currentMark != nil ? "bookmark.fill" : "bookmark",
                    description: "标记当前帧    M", size: 14, active: lab.currentMark != nil
                ) { lab.show(.mark) }
                Spacer()
                IconButton(symbol: "repeat", description: "循环复看所选区间    R", size: 15, active: lab.looping) {
                    lab.setLoop()
                }
                .disabled(lab.active == nil)
                Menu {
                    Button("静音") { lab.setListening(0) }
                    Button("听 A · 基准音轨") { lab.setListening(1) }.disabled(!review.scan.a.hasAudio)
                    Button("听 B · 对照音轨") { lab.setListening(2) }.disabled(!review.scan.b.hasAudio)
                } label: {
                    HStack(spacing: 3) {
                        Glyph(lab.listen == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", 14)
                        if lab.listen != 0 { Text(lab.listen == 1 ? "A" : "B").font(.mono(10)) }
                        Glyph("chevron.down", 9)
                    }.padding(.horizontal, 8).frame(height: 28)
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("原时间轴试听，默认静音")
                Menu {
                    ForEach([0.25, 0.5, 1, 1.5, 2], id: \.self) { rate in
                        Button("\(rate.formatted())×") { lab.setSpeed(rate) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(lab.speed.formatted())×").font(.mono(13))
                        Glyph("chevron.down", 9)
                    }
                    .padding(.horizontal, 7).frame(height: 28)
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("播放速度")
            }
            HStack(spacing: 12) {
                IconButton(symbol: "backward.end.fill", description: "上一处发现    ↑", size: 13.5) { lab.nextFinding(-1) }
                    .disabled(review.findings.isEmpty)
                IconButton(symbol: "chevron.left", description: "上一帧    ←", size: 15) { lab.seek(lab.index - 1) }
                    .disabled(lab.index == 0)
                Button {
                    lab.togglePlay()
                } label: {
                    Glyph(lab.playing ? "pause.fill" : "play.fill", 16).offset(x: lab.playing ? 0 : 1)
                        .foregroundStyle(Ink.bg).frame(width: 37, height: 37).background(Ink.lime, in: Circle())
                }.buttonStyle(.plain).help("播放或暂停    空格").accessibilityLabel(lab.playing ? "暂停" : "播放")
                IconButton(symbol: "chevron.right", description: "下一帧    →", size: 15) { lab.seek(lab.index + 1) }
                    .disabled(lab.index + 1 >= review.scan.length)
                IconButton(symbol: "forward.end.fill", description: "下一处发现    ↓", size: 13.5) { lab.nextFinding(1) }
                    .disabled(review.findings.isEmpty)
            }
        }.foregroundStyle(Ink.soft).frame(height: 58)
    }
}
