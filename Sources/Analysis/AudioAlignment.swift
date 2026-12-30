import Foundation

// Adjacent 10 ms RMS bins form a volume envelope. Compare the shape of the
// envelope, not its absolute level. Repetitive or steady signals are ambiguous.
enum AudioAlignment {
    private static let radius = 50
    private static let block = 600

    private static func decibels(_ envelope: [Float]) -> [Double] {
        envelope.map { 20 * log10(max(0.0001, Double($0))) }
    }

    private static func correlate(_ x: [Double], _ y: [Double], window: Range<Int>, base: Int) -> (
        lag: Int, peak: Double
    )? {
        guard window.count >= 120 else { return nil }
        let n = Double(window.count)
        var sumY = 0.0
        var sumYY = 0.0
        for i in window {
            let v = y[i]
            sumY += v
            sumYY += v * v
        }
        let vY = sumYY - sumY * sumY / n
        guard vY > 2 * n else { return nil }
        var correlations = [Double]()
        var best = 0.0
        var offset = 0
        for lag in -radius...radius {
            var sumX = 0.0
            var sumXX = 0.0
            var sumXY = 0.0
            for i in window {
                let v = x[i + base + lag]
                sumX += v
                sumXX += v * v
                sumXY += v * y[i]
            }
            let vX = sumXX - sumX * sumX / n
            let r = vX > 2 * n ? (sumXY - sumX * sumY / n) / sqrt(vX * vY) : 0
            correlations.append(r)
            if r > best {
                best = r
                offset = lag
            }
        }
        guard abs(offset) >= 5, best >= 0.82, best - correlations[radius] >= 0.16 else { return nil }
        for (i, value) in correlations.enumerated() where abs(i - radius - offset) >= 7 {
            if best - value < 0.045 { return nil }
        }
        return (offset, best)
    }

    private static func silences(_ x: [Float], _ y: [Float], base: Int, start: Double, part: Part, series: Series)
        -> [Finding]
    {
        var items = [Finding]()
        var i = max(0, -base, Int(ceil((part.start - start) * 100)))
        let limit = min(y.count, x.count - base, Int(floor((part.end - start) * 100)))
        while i < limit {
            guard y[i] < 0.000_3 else {
                i += 1
                continue
            }
            let lo = i
            while i < limit && y[i] < 0.000_3 { i += 1 }
            guard i - lo >= 20, x[(lo + base)..<(i + base)].filter({ $0 > 0.002 }).count * 2 > i - lo else { continue }
            let t = start + Double(lo) / 100
            let first = max(part.range.lowerBound, series.index(at: t))
            let last = min(part.range.upperBound, series.index(at: start + Double(i) / 100) + 1)
            items.append(
                Finding(
                    .silence, first..<last, "疑似新增静音 · \((i-lo)*10) ms",
                    "「\(part.media.source.name)」在此处的音频能量接近零，同段 A 有声音。", eventTime: t))
        }
        return items
    }

    static func findings(_ scan: Scan) -> [Finding] {
        guard let reference = scan.a.parts.first, let audio = reference.audio,
            let first = reference.relativeAudioStart, scan.b.hasAudio
        else { return [] }
        // Edit lists can change decoded lengths without changing a single AAC packet.
        // In that case report timing directly, not as a shift inferred from loudness.
        if scan.sameAudioPackets { return [] }
        let x = decibels(audio.wave)
        var results = [Finding]()
        for part in scan.b.parts {
            guard let target = part.audio, let lead = part.relativeAudioStart,
                audio.gaps.isEmpty, target.gaps.isEmpty
            else { continue }
            let y = decibels(target.wave)
            let start = part.start + lead
            let base = Int(((start - first) * 100).rounded())
            results += silences(audio.wave, target.wave, base: base, start: start, part: part, series: scan.b)
            let low = max(0, radius - base)
            let high = min(y.count, x.count - base - radius)
            guard high - low >= 120 else { continue }
            var runs = [(range: Range<Int>, lag: Int, peak: Double)]()
            for i in stride(from: low, to: high, by: block) {
                let window = i..<min(i + block, high)
                guard let match = correlate(x, y, window: window, base: base) else { continue }
                if let previous = runs.last, previous.lag == match.lag, previous.range.upperBound == i {
                    runs[runs.count - 1] = (
                        previous.range.lowerBound..<window.upperBound, match.lag, min(previous.peak, match.peak)
                    )
                } else {
                    runs.append((window, match.lag, match.peak))
                }
            }
            for run in runs {
                let lo = start + Double(run.range.lowerBound) / 100
                let hi = start + Double(run.range.upperBound) / 100
                let index = max(part.range.lowerBound, min(part.range.upperBound - 1, scan.b.index(at: lo)))
                let end = min(part.range.upperBound, max(index + 1, scan.b.index(at: hi) + 1))
                let direction = run.lag > 0 ? "提前" : "滞后"
                let title = "音频内容疑似\(direction) \(abs(run.lag)*10) ms"
                let text =
                    "比较 \(clockText(lo))–\(clockText(hi)) 的音量变化，移动后相关系数为 \(fixed(run.peak,3))。这是 A、B 音轨间的估计，请试听确认。"
                results.append(Finding(.audioShift, index..<end, title, text))
            }
        }
        return results
    }
}
