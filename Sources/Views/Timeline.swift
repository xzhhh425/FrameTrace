import SwiftUI

private struct TimelineDrawing: View, Equatable {
    let review: Review
    let strip: [CGImage]
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.review.scan.date == rhs.review.scan.date && lhs.strip.count == rhs.strip.count
    }

    private func ruler(_ c: inout GraphicsContext, _ w: CGFloat) {
        let slots = max(4, Int(w / 73))
        let seconds = Int(review.scan.duration.rounded())
        let exact = abs(Double(seconds) - review.scan.duration) < 0.01
        let ticks = exact && seconds >= 3 ? ((3...slots).reversed().first { seconds % $0 == 0 } ?? slots) : slots
        for i in 0...ticks {
            let f = CGFloat(i) / CGFloat(ticks)
            let x = f * w
            let n = min(review.scan.length - 1, Int((Double(review.scan.length) * f).rounded()))
            let time = i == ticks ? review.scan.duration : review.time(n)
            let label =
                review.scan.duration < 7
                ? String(clockText(time).dropLast(2)) : String(clockText(time.rounded()).dropLast(4))
            let anchor: UnitPoint = i == 0 ? .leading : i == ticks ? .trailing : .center
            c.draw(
                Text(label).font(.mono(10.5, .regular)).foregroundColor(Ink.muted), at: CGPoint(x: x, y: 9),
                anchor: anchor)
            if i < ticks {
                for k in 0..<5 {
                    let tick = x + w / CGFloat(ticks) * CGFloat(k) / 5
                    let h: CGFloat = k == 0 ? 5 : 2
                    c.fill(
                        Path(CGRect(x: floor(tick), y: 24 - h, width: 1, height: h)), with: .color(.white.opacity(0.23))
                    )
                }
            }
        }
    }

    private func film(_ context: inout GraphicsContext, _ w: CGFloat) {
        let box = CGRect(x: 0, y: 27, width: w, height: 43)
        context.drawLayer { c in
            c.clip(to: Path(roundedRect: box, cornerRadius: 5))
            c.fill(Path(box), with: .color(Ink.raised))
            let width = w / CGFloat(max(1, strip.count))
            for (i, im) in strip.enumerated() {
                let tile = CGRect(x: CGFloat(i) * width, y: 27, width: width, height: 43)
                let factor = max(width / CGFloat(im.width), 43 / CGFloat(im.height))
                let sw = factor * CGFloat(im.width)
                let sh = factor * CGFloat(im.height)
                var cropped = c
                cropped.clip(to: Path(tile))
                cropped.draw(
                    Image(decorative: im, scale: 1),
                    in: CGRect(x: tile.midX - sw / 2, y: tile.midY - sh / 2, width: sw, height: sh))
                c.fill(Path(CGRect(x: tile.minX, y: 27, width: 1, height: 43)), with: .color(.black.opacity(0.33)))
            }
        }
        for part in review.scan.b.parts.dropFirst() {
            let x = CGFloat(part.range.lowerBound) * w / CGFloat(review.scan.length)
            context.fill(Path(CGRect(x: x, y: 24, width: 1.4, height: 49)), with: .color(Ink.lime))
        }
    }

    private func differences(_ c: inout GraphicsContext, _ w: CGFloat) {
        let n = max(2, Int(w / 2.35))
        let width = w / CGFloat(n)
        var deltas = [Double](repeating: 0, count: n)
        var measured = [Bool](repeating: false, count: n)
        let metrics = review.scan.metrics
        let peak = max(0.025, 1 - (review.worstIndex.flatMap { metrics[$0]?.ssim } ?? 1))
        for i in 0..<n {
            let lo = i * metrics.count / n
            let hi = max(lo + 1, (i + 1) * metrics.count / n)
            for k in lo..<hi {
                if let m = metrics[k] {
                    deltas[i] = max(deltas[i], 1 - m.ssim)
                    measured[i] = true
                }
            }
        }
        let y: CGFloat = 108
        c.fill(Path(CGRect(x: 0, y: 76, width: w, height: 33)), with: .color(Ink.raised.opacity(0.38)))
        for i in 0..<n {
            let height = 2 + 29 * pow(deltas[i] / peak, 0.65)
            let color = measured[i] ? (deltas[i] > 0.075 ? Ink.orange : Ink.soft.opacity(0.60)) : Ink.line
            c.fill(
                Path(CGRect(x: CGFloat(i) * width, y: y - height, width: max(1, width - 0.8), height: height)),
                with: .color(color))
        }
    }

    private func waves(_ c: inout GraphicsContext, _ width: CGFloat) {
        let n = max(1, Int(width / 2.25))
        let step = width / CGFloat(n)
        let a = review.scan.a
        let b = review.scan.b
        let axis: CGFloat = 133
        c.fill(Path(CGRect(x: 0, y: axis, width: width, height: 1)), with: .color(Ink.line))
        if !a.hasAudio && !b.hasAudio {
            c.draw(Text("均无音轨").font(.ui(11)).foregroundColor(Ink.muted), at: CGPoint(x: width / 2, y: axis))
            return
        }
        let peak = max(0.0001, (a.parts + b.parts).compactMap { $0.audio?.wave.max() }.max() ?? 1)
        for (s, bottom) in [(a, false), (b, true)] {
            var values = [Float](repeating: 0, count: n)
            for part in s.parts {
                guard let audio = part.audio else { continue }
                let start = part.start + audio.start - part.firstPTS
                for (j, amp) in audio.wave.enumerated() where amp.isFinite {
                    let seconds = start + Double(j) / 100
                    let i = Int((seconds / review.scan.duration * Double(n)).rounded(.down))
                    if i >= 0 && i < n { values[i] = max(amp, values[i]) }
                }
            }
            var bars = Path()
            for j in 0..<n where values[j] > 0 {
                let h = max(1, CGFloat(pow(values[j] / peak, 0.54)) * 18)
                bars.addRect(
                    CGRect(x: CGFloat(j) * step, y: bottom ? axis + 1 : axis - h, width: step * 0.75, height: h))
            }
            c.fill(bars, with: .color((bottom ? Ink.lavender : Ink.lime).opacity(0.74)))
        }
    }

    var body: some View {
        Canvas { context, size in
            ruler(&context, size.width)
            film(&context, size.width)
            differences(&context, size.width)
            waves(&context, size.width)
        }
    }
}

struct Timeline: View {
    @EnvironmentObject var lab: Laboratory
    var review: Review
    @LocalState private var hover: CGFloat?

    private func label(_ symbol: String, _ title: String, color: Color = Ink.muted) -> some View {
        HStack(spacing: 7) {
            Glyph(symbol, 12).foregroundStyle(color).frame(width: 15)
            Text(title).font(.ui(11.5, .medium)).foregroundStyle(Ink.soft)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("时间轴").font(.ui(12, .semibold)).foregroundStyle(Ink.fg).frame(height: 22)
                label("film", "画面").frame(height: 51)
                label("chart.bar.fill", "差异", color: Ink.orange).frame(height: 39)
                label("waveform", "音频", color: Ink.lavender).frame(height: 40)
            }
            .frame(width: 67, alignment: .leading)
            GeometryReader { geo in
                let width = geo.size.width
                let scale = width / CGFloat(review.scan.length)
                let x = min(width - 1, max(1, CGFloat(lab.index) * scale))
                ZStack(alignment: .topLeading) {
                    TimelineDrawing(review: review, strip: lab.strip).equatable()
                    Canvas { c, size in
                        for item in review.findings {
                            let left = CGFloat(item.range.lowerBound) * scale
                            let w = max(2, CGFloat(item.range.count) * scale)
                            let top: CGFloat =
                                item.kind == .audio || item.kind == .audioShift || item.kind == .silence ? 114 : 76
                            c.fill(
                                Path(CGRect(x: left, y: top, width: w, height: top == 114 ? 36 : 33)),
                                with: .color(item.kind.color.opacity(0.11)))
                            c.fill(Path(CGRect(x: left, y: 68, width: w, height: 2)), with: .color(item.kind.color))
                        }
                        for mark in lab.marks {
                            let tick = CGFloat(mark.frame) * scale
                            c.fill(
                                Path(ellipseIn: CGRect(x: tick - 3.5, y: 18, width: 7, height: 7)),
                                with: .color(Ink.lime))
                        }
                    }
                    if let h = hover {
                        Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 130).offset(x: h, y: 22)
                        let n = min(review.scan.length - 1, max(0, Int(h / scale)))
                        Text("#\(n+1)  \(clockText(review.time(n)))").font(.mono(11, .semibold)).foregroundStyle(Ink.fg)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Ink.raised, in: RoundedRectangle(cornerRadius: 5))
                            .position(x: min(width - 66, max(66, h)), y: 7)
                    }
                    Rectangle().fill(Ink.lime).frame(width: 1.6, height: 135).offset(x: x - 0.8, y: 17).shadow(
                        color: .black.opacity(0.5), radius: 1)
                    Path { p in
                        p.move(to: CGPoint(x: x - 5.5, y: 14))
                        p.addLine(to: CGPoint(x: x + 5.5, y: 14))
                        p.addLine(to: CGPoint(x: x + 5.5, y: 22))
                        p.addLine(to: CGPoint(x: x, y: 27))
                        p.addLine(to: CGPoint(x: x - 5.5, y: 22))
                        p.closeSubpath()
                    }.fill(Ink.lime)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in lab.seek(Int(value.location.x / scale)) })
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): hover = location.x
                    case .ended: hover = nil
                    }
                }
            }
        }
        .frame(height: 152)
        .help("横轴按帧序排列。画面取自 A，差异柱为同序亮度 1 − SSIM。上方绿色和下方紫色分别是 A、B 的相对时间音频波形。")
    }
}
