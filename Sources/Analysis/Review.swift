import Foundation

enum FindingKind: String, Codable {
    case offset, freeze, audio, audioShift, silence, count, timing, picture, format, parts

    var symbol: String {
        switch self {
        case .offset: return "arrow.left.arrow.right"
        case .freeze: return "pause.rectangle"
        case .audio, .audioShift, .silence: return "waveform"
        case .count: return "rectangle.stack.badge.minus"
        case .timing: return "clock.badge.exclamationmark"
        case .picture: return "circle.lefthalf.filled"
        case .format: return "aspectratio"
        case .parts: return "scissors"
        }
    }
    var inferred: Bool {
        self == .offset || self == .freeze || self == .picture || self == .audioShift || self == .silence
    }
}

struct Finding: Identifiable {
    let kind: FindingKind
    let range: Range<Int>
    let focus: Int
    let title: String
    let detail: String
    let offset: Int
    let eventTime: Double?
    var id: String { "\(kind.rawValue)-\(range.lowerBound)-\(range.upperBound)-\(title)-\(eventTime ?? -1)" }

    init(
        _ kind: FindingKind, _ range: Range<Int>, _ title: String, _ detail: String,
        focus: Int? = nil, offset: Int = 0, eventTime: Double? = nil
    ) {
        self.kind = kind
        self.range = range
        self.title = title
        self.detail = detail
        self.focus = focus ?? range.lowerBound
        self.offset = offset
        self.eventTime = eventTime
    }
}

struct Mark: Identifiable, Codable, Equatable {
    let frame: Int
    var note: String
    var id: Int { frame }
}

struct Review {
    let scan: Scan
    let findings: [Finding]
    let meanSSIM: Double?
    let worstIndex: Int?
    let sameCount: Int
    let comparedCount: Int
    let firstChanged: Int?
    let maxDrift: Double

    init(_ scan: Scan) {
        self.scan = scan
        var sum = 0.0
        var worst = Double.infinity
        var same = 0
        var compared = 0
        var drift = 0.0
        var index: Int?
        var first: Int?
        for i in 0..<scan.common {
            drift = max(drift, abs(scan.b.frames[i].time - scan.a.frames[i].time))
            guard let m = scan.metrics[i] else { continue }
            compared += 1
            sum += m.ssim
            if m.identical { same += 1 } else if first == nil { first = i }
            if m.ssim < worst {
                worst = m.ssim
                index = i
            }
        }
        worstIndex = index
        meanSSIM = compared > 0 ? sum / Double(compared) : nil
        sameCount = same
        comparedCount = compared
        firstChanged = first
        maxDrift = drift
        findings = Self.analyze(scan)
    }

    var headline: String {
        if let shift = scan.alignment.shifts.first {
            return "画面疑似错开 \(abs(shift.offset)) 帧"
        }
        if scan.a.count != scan.b.count {
            return "B 比 A \(scan.b.count > scan.a.count ? "多" : "少") \(abs(scan.b.count - scan.a.count)) 帧"
        }
        if let first = findings.first { return first.title }
        if scan.b.parts.count == 1 && scan.a.first.sha256 == scan.b.first.sha256 { return "两份文件逐字节一致" }
        if sameCount == scan.length { return "解码画面一致" }
        return "未检出明显异常"
    }

    var summary: String {
        let a = scan.a
        let b = scan.b
        let sameTime = abs(a.duration - b.duration) < 0.0005
        if a.count == b.count, sameTime, !scan.alignment.shifts.isEmpty {
            return "两边都是 \(a.count) 帧、\(fixed(a.duration,2)) 秒。仅核对时长和帧数会漏掉这段错位。"
        }
        if findings.isEmpty {
            if sameCount == scan.length {
                return "已核对 \(sameCount) 对画面。8 位 YUV 解码像素全部相同。"
            }
            return "已比较 \(comparedCount) 对画面，\(sameCount) 对像素相同。可跳到相似度最低帧复核。"
        }
        return "A 共 \(a.count) 帧，B 共 \(b.count) 帧。已按播放顺序检查 \(scan.common) 对画面。"
    }

    func time(_ index: Int) -> Double {
        if scan.b.frames.indices.contains(index) { return scan.b.frames[index].time }
        return scan.a.frames[min(scan.a.count - 1, max(0, index))].time
    }

    func time(_ finding: Finding) -> Double {
        finding.eventTime ?? time(finding.focus)
    }

    func shift(at index: Int) -> Shift? {
        scan.alignment.shifts.first(where: { $0.range.contains(index) })
    }

    var audioResult: String {
        let a = scan.a
        let b = scan.b
        if !a.hasAudio && !b.hasAudio { return "均无音轨" }
        if !a.hasAudio || !b.hasAudio { return a.hasAudio ? "B 无音轨" : "A 无音轨" }
        if b.audioPacketSHA == nil { return "部分切片无音轨" }
        return scan.sameAudioPackets ? "包数与载荷一致" : "包数或载荷不同"
    }

    private static func analyze(_ scan: Scan) -> [Finding] {
        let a = scan.a
        let b = scan.b
        var items = [Finding]()
        for (i, text) in scan.pair.numbering {
            let part = b.parts[i]
            items.append(Finding(.parts, part.range, text, "按文件名中的数字排序。请确认「\(part.media.source.name)」附近是否缺片或多放了文件。"))
        }
        if a.count != b.count {
            let diff = abs(a.count - b.count)
            items.append(
                Finding(
                    .count, scan.common..<scan.length, "帧数相差 \(diff) 帧",
                    "A 有 \(a.count) 帧，B 有 \(b.count) 帧。此处是同序比对的尽头，增减可能发生在更早的位置。"))
        }
        for part in b.parts {
            let x = a.first
            let y = part.media
            if x.size != y.size || x.transform != y.transform {
                items.append(
                    Finding(
                        .format, part.range, "画幅或方向不同",
                        "A 为 \(x.resolution)，B 为 \(y.resolution)。按编码方向计算，同尺寸才逐像素比较。"))
            }
            if x.colorInfo != y.colorInfo {
                items.append(Finding(.format, part.range, "色彩标记不同", "A 为 \(x.colorInfo)，B 为 \(y.colorInfo)。请核对实际播放效果。"))
            }
        }
        if let i = scan.metrics.prefix(scan.common).firstIndex(where: { $0 == nil }),
            !items.contains(where: { $0.kind == .format })
        {
            items.append(Finding(.format, i..<(i + 1), "解码尺寸不同", "部分画面无法按原分辨率逐像素比较。"))
        }
        for shift in scan.alignment.shifts {
            let n = abs(shift.offset)
            let first = shift.range.lowerBound + 1
            let text =
                "B 第 \(first) 帧更接近 A 第 \(first+shift.offset) 帧。按此偏移对齐 \(shift.range.count) 帧，缩略图平均差异下降 \(fixed(shift.confidence*100,1))%。"
            items.append(
                Finding(.offset, shift.range, "疑似\(shift.offset > 0 ? "提前" : "滞后") \(n) 帧", text, offset: shift.offset))
        }
        for r in scan.alignment.holds {
            items.append(
                Finding(
                    .freeze, r, "连续 \(r.count) 帧近似静止",
                    "B 第 \(r.lowerBound+1)–\(r.upperBound) 帧变化很小，同段 A 仍在运动。请检查是否有补帧或停顿。"))
        }
        items += timingFindings(scan)
        items += audioFindings(scan)
        items += AudioAlignment.findings(scan)
        items += visualFindings(scan)
        return items.sorted {
            if $0.focus == $1.focus { return $0.title < $1.title }
            return $0.focus < $1.focus
        }
    }

    private static func timingFindings(_ scan: Scan) -> [Finding] {
        let a = scan.a
        let b = scan.b
        var items = [Finding]()
        let threshold = max(0.002, 0.3 / max(1, a.fps))
        if abs(a.parts[0].firstPTS - b.parts[0].firstPTS) > threshold {
            let ms = (b.parts[0].firstPTS - a.parts[0].firstPTS) * 1000
            items.append(Finding(.timing, 0..<1, "首帧时间不同", "B 首帧显示时间减去 A 为 \(fixed(ms,1)) ms。后续比较均以各自首帧为零点。"))
        }
        var start: Int?
        var largest = 0.0
        for i in 0..<scan.common {
            let difference = b.frames[i].time - a.frames[i].time
            if abs(difference) > threshold {
                if start == nil { start = i }
                if abs(difference) > abs(largest) { largest = difference }
            }
        }
        if let start {
            items.append(
                Finding(
                    .timing, start..<(start + 1), "同序帧时间偏移",
                    "从第 \(start+1) 帧开始出现偏移，B 相对 A 的最大偏移为 \(fixed(largest*1000,1)) ms。"))
        }
        if a.count == b.count, abs(a.duration - b.duration) > threshold, start == nil {
            items.append(
                Finding(
                    .timing, (scan.common - 1)..<scan.common, "视频时长不同",
                    "A 为 \(clockText(a.duration))，B 为 \(clockText(b.duration))。"))
        }
        return items
    }

    private static func audioFindings(_ scan: Scan) -> [Finding] {
        let a = scan.a
        let b = scan.b
        var items = [Finding]()
        for (label, side) in [("A", a), ("B", b)] {
            for part in side.parts {
                guard let audio = part.audio, let declared = part.media.audioEnd else { continue }
                let diff = audio.end - declared
                guard abs(diff) >= 0.045 else { continue }
                let time = min(part.end, max(part.start, part.start + min(audio.end, declared) - part.firstPTS))
                let frame = min(part.range.upperBound - 1, side.index(at: time))
                let title = "\(label) 解码音频比轨道\(diff < 0 ? "早" : "晚") \(fixed(abs(diff)*1000,0)) ms 结束"
                let detail =
                    "「\(part.media.source.name)」轨道声明结束于 \(clockText(declared))，本机解码采样止于 \(clockText(audio.end))。请核对包时长与剪辑信息。"
                items.append(Finding(.audio, frame..<part.range.upperBound, title, detail, eventTime: time))
            }
        }
        for part in b.parts {
            let file = part.media.source.name
            if (part.audio != nil) != a.hasAudio {
                items.append(Finding(.audio, part.range, a.hasAudio ? "B 缺少音轨" : "B 新增音轨", "「\(file)」与基准片的音轨存在情况不同。"))
                continue
            }
            guard let start = part.relativeAudioStart, let end = part.relativeAudioEnd,
                let baseStart = a.parts[0].relativeAudioStart, let baseEnd = a.parts[0].relativeAudioEnd
            else { continue }
            if a.first.channels != part.media.channels || a.first.sampleRate != part.media.sampleRate {
                items.append(
                    Finding(
                        .audio, part.range, "音频规格变化",
                        "「\(file)」的声道数或采样率与 A 不同。请在媒体信息中核对。"))
            }
            let startDelta = start - (part.range.lowerBound == 0 ? baseStart : 0)
            let tail = end - part.duration
            let referenceTail = part.range.upperBound == b.count ? baseEnd - a.duration : 0
            let delta = tail - referenceTail
            if abs(startDelta) >= 0.045 {
                items.append(
                    Finding(
                        .audio, part.range.lowerBound..<(part.range.lowerBound + 1),
                        "音轨起点偏移 \(fixed(abs(startDelta)*1000,0)) ms",
                        "「\(file)」音频相对画面起点为 \(fixed(start*1000,1)) ms。可能与编码器预留或剪辑有关。"))
            }
            if abs(delta) >= 0.045 {
                let event = min(part.end, max(part.start, part.start + end))
                let first = max(part.range.lowerBound, min(part.range.upperBound - 1, b.index(at: event)))
                let shiftedBase = abs(referenceTail) >= 0.0005
                let label =
                    shiftedBase
                    ? "音画尾差变化 \(fixed(abs(delta)*1000,0)) ms"
                    : "音轨\(delta < 0 ? "提前" : "延后") \(fixed(abs(delta)*1000,0)) ms 结束"
                let detail =
                    shiftedBase
                    ? "按音轨结束时间减画面结束时间计算，A 为 \(fixed(referenceTail*1000,1)) ms，B 为 \(fixed(tail*1000,1)) ms。"
                    : "「\(file)」的音轨止于 \(clockText(end))，画面止于 \(clockText(part.duration))。均从该片首帧起算。"
                items.append(Finding(.audio, first..<part.range.upperBound, label, detail, eventTime: event))
            }
            if let audio = part.audio, let gap = audio.gaps.first {
                let local = gap.time - part.firstPTS
                let f = max(part.range.lowerBound, min(part.range.upperBound - 1, b.index(at: part.start + local)))
                items.append(
                    Finding(
                        .audio, f..<(f + 1), "音频时间不连续",
                        "「\(file)」解码后有 \(audio.gaps.count) 处不连续。首处间隔差 \(fixed(gap.delta*1000,1)) ms。"))
            }
        }
        return items
    }

    private static func visualFindings(_ scan: Scan) -> [Finding] {
        var reserved = [Bool](repeating: false, count: scan.common)
        for range in scan.alignment.shifts.map(\.range) + scan.alignment.holds {
            for i in range { reserved[i] = true }
        }
        func unusual(_ i: Int) -> Bool {
            guard !reserved[i], let m = scan.metrics[i] else { return false }
            return m.ssim < 0.88 || m.mae > 10 || m.chroma > 7
        }
        var result = [Finding]()
        var i = 0
        while i < scan.common {
            guard unusual(i) else {
                i += 1
                continue
            }
            let start = i
            var worst = i
            while i < scan.common && unusual(i) {
                if scan.metrics[i]!.ssim < scan.metrics[worst]!.ssim { worst = i }
                i += 1
            }
            let score = fixed(scan.metrics[worst]!.ssim, 5)
            result.append(
                Finding(
                    .picture, start..<i, "\(i-start) 帧画面差异较大",
                    "区间内最低亮度 SSIM 为 \(score)，出现在第 \(worst+1) 帧。也可能是预期的调色、水印或转场。",
                    focus: worst))
        }
        return result
    }
}
