import AVFoundation
import CryptoKit

struct FrameStamp {
    let rawTime: CMTime
    let time: Double
    let duration: Double
    let part: Int
}

struct Part {
    let media: MediaFile
    let range: Range<Int>
    let start: Double
    let firstPTS: Double
    let duration: Double
    var audio: AudioInfo?
    var end: Double { start + duration }
    var relativeAudioStart: Double? { audio.map { $0.start - firstPTS } }
    var relativeAudioEnd: Double? { audio.map { (media.audioEnd ?? $0.end) - firstPTS } }
}

struct Series {
    var frames = [FrameStamp]()
    var parts = [Part]()
    var audioPacketSHA: String?
    var packetCount: Int { parts.reduce(0) { $0 + ($1.audio?.packets ?? 0) } }
    var count: Int { frames.count }
    var duration: Double { parts.last?.end ?? 0 }
    var hasAudio: Bool { parts.contains { $0.audio != nil } }
    var fps: Double { duration > 0 ? Double(count) / duration : 0 }
    var first: MediaFile { parts[0].media }
    var name: String { parts.count == 1 ? first.source.name : "\(parts.count) 个切片" }

    func index(at time: Double) -> Int {
        var low = 0
        var high = frames.count
        while low < high {
            let mid = (low + high) / 2
            if frames[mid].time <= time + 0.000_001 { low = mid + 1 } else { high = mid }
        }
        return max(0, low - 1)
    }
}

struct Measurement {
    let ssim: Double
    let mae: Double
    let chroma: Double
    let mse: Double
    let identical: Bool
    var psnr: Double? { mse > 0 ? 10 * log10(255 * 255 / mse) : nil }

    init(_ m: FTMeasure) {
        ssim = m.ssim
        mae = m.lumaMAE
        chroma = m.chromaMAE
        mse = m.mseY
        identical = m.identical
    }
}

struct ScanProgress {
    let fraction: Double
    let stage: String
    let detail: String
}

typealias ProgressSink = (ScanProgress) -> Void

private final class SeriesBuilder {
    let files: [MediaFile]
    private var output: SampleStream?
    private var sectionStart = 0
    private var firstPTS = 0.0
    private var currentEdit = 0
    var series = Series()
    var fingerprints = [UInt8]()
    private var scratch = [UInt8](repeating: 0, count: Int(FT_SIGNATURE))

    init(_ files: [MediaFile]) { self.files = files }

    func next() throws -> CVPixelBuffer? {
        while series.parts.count < files.count {
            let part = series.parts.count
            let file = files[part]
            if output == nil {
                try file.source.validate()
                output = try SampleStream(video: file)
                sectionStart = series.frames.count
                currentEdit = 0
            }
            guard let sample = try output?.next() else {
                guard sectionStart < series.count, let last = series.frames.last else {
                    throw ReviewError("「\(file.source.name)」没有解出视频帧。")
                }
                let start = series.duration
                let trackEnd = file.videoEdits.last!.end.seconds
                let tail = trackEnd - last.rawTime.seconds
                let duration = last.time - start + (tail.isFinite && tail > 0 ? tail : last.duration)
                series.parts.append(
                    Part(
                        media: file, range: sectionStart..<series.count, start: start,
                        firstPTS: firstPTS, duration: duration))
                output = nil
                continue
            }
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            // Decoders synthesize filler images for empty edit-list intervals.
            // They occupy time but are not encoded frames.
            while currentEdit < file.videoEdits.count && pts >= file.videoEdits[currentEdit].end { currentEdit += 1 }
            if currentEdit == file.videoEdits.count || pts < file.videoEdits[currentEdit].start { continue }
            guard let image = CMSampleBufferGetImageBuffer(sample), pts.seconds.isFinite,
                CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                ft_signature(image, &scratch)
            else {
                throw ReviewError("「\(file.source.name)」第 \(series.count - sectionStart + 1) 帧无有效时间或无法转换到 8 位 YUV。")
            }
            if sectionStart == series.count { firstPTS = pts.seconds }
            let t = pts.seconds - firstPTS + series.duration
            if let last = series.frames.last, t <= last.time {
                throw ReviewError("「\(file.source.name)」第 \(series.count - sectionStart + 1) 帧的显示时间未递增，无法准确定位。")
            }
            let actual = CMSampleBufferGetDuration(sample).seconds
            let duration = actual.isFinite && actual > 0 ? actual : 1 / max(file.nominalFPS, 1)
            series.frames.append(FrameStamp(rawTime: pts, time: t, duration: duration, part: part))
            fingerprints.append(contentsOf: scratch)
            return image
        }
        return nil
    }
}

struct Scan {
    let pair: InputPair
    let a: Series
    let b: Series
    let metrics: [Measurement?]
    let alignment: Alignment
    let heat: [Float]
    let heatWidth: Int
    let date: Date
    var length: Int { max(a.count, b.count) }
    var common: Int { min(a.count, b.count) }
    var longest: Series { a.count >= b.count ? a : b }
    var duration: Double { max(a.duration, b.duration) }
    var sameAudioPackets: Bool {
        guard let hash = a.audioPacketSHA else { return false }
        return hash == b.audioPacketSHA && a.packetCount == b.packetCount
    }

    static func run(_ pair: InputPair, progress: ProgressSink = { _ in }) async throws -> Scan {
        let all = [pair.a] + pair.b
        var media = [MediaFile]()
        for (i, source) in all.enumerated() {
            progress(
                ScanProgress(
                    fraction: 0.12 * Double(i) / Double(all.count), stage: "读取文件与计算 SHA-256",
                    detail: "\(i+1) / \(all.count)   \(source.name)"))
            do {
                media.append(try await MediaFile.read(source))
            } catch is CancellationError { throw CancellationError() } catch {
                throw ReviewError("读取「\(source.name)」失败。\(error.localizedDescription)")
            }
        }
        let a = SeriesBuilder([media[0]])
        let b = SeriesBuilder(Array(media.dropFirst()))
        let expected = max(media[0].expectedSeconds, b.files.reduce(0.0) { $0 + $1.expectedSeconds })
        var metrics = [Measurement?]()
        var heat = [Float]()
        var heatWidth = 0
        var heatCount = 0
        var lastReport = 0.0
        while true {
            try Task.checkCancellation()
            let more = try autoreleasepool { () -> Bool in
                let x = try a.next()
                let y = try b.next()
                guard x != nil || y != nil else { return false }
                var metric: Measurement?
                if let x, let y {
                    let width = (CVPixelBufferGetWidth(x) + 7) / 8
                    let height = (CVPixelBufferGetHeight(x) + 7) / 8
                    if heat.isEmpty {
                        heat = [Float](repeating: 0, count: width * height)
                        heatWidth = width
                    }
                    let sameGrid = width == heatWidth && heat.count == width * height
                    let m = sameGrid ? ft_compare(x, y, &heat) : ft_compare(x, y, nil)
                    if m.comparable {
                        metric = Measurement(m)
                        if sameGrid { heatCount += 1 }
                    } else if CVPixelBufferGetWidth(x) == CVPixelBufferGetWidth(y),
                        CVPixelBufferGetHeight(x) == CVPixelBufferGetHeight(y)
                    {
                        throw ReviewError("无法取得第 \(metrics.count+1) 帧的像素，请重试。")
                    }
                }
                metrics.append(metric)
                return true
            }
            if !more { break }
            if metrics.count % 12 == 1 {
                let now = ProcessInfo.processInfo.systemUptime
                guard now - lastReport > 0.13 else { continue }
                lastReport = now
                let t = max(a.series.frames.last?.time ?? 0, b.series.frames.last?.time ?? 0)
                progress(
                    ScanProgress(
                        fraction: 0.12 + 0.68 * min(1, t / expected), stage: "逐帧解码与比对",
                        detail: "\(metrics.count) 帧   ·   \(clockText(t)) / \(clockText(expected))"))
            }
        }
        for reader in [a, b] {
            var payload = SHA256()
            for i in reader.series.parts.indices {
                try Task.checkCancellation()
                let file = reader.series.parts[i].media
                let n = i + (reader === a ? 0 : 1)
                progress(
                    ScanProgress(
                        fraction: 0.8 + 0.13 * Double(n) / Double(all.count),
                        stage: "核对音轨和文件边界", detail: file.source.name))
                reader.series.parts[i].audio = try autoreleasepool { try AudioInfo.read(file, combined: &payload) }
            }
            if reader.series.parts.allSatisfy({ $0.audio != nil }) {
                reader.series.audioPacketSHA = payload.finalize().hex
            }
        }
        progress(ScanProgress(fraction: 0.94, stage: "定位画面错位与异常区间", detail: "已解码 \(a.series.count + b.series.count) 帧"))
        let alignment = try Alignment.match(a.fingerprints, b.fingerprints)
        try pair.validate()
        if heatCount > 0 {
            for i in heat.indices { heat[i] /= Float(heatCount) }
        } else {
            heat.removeAll()
        }
        if heatCount != metrics.compactMap({ $0 }).count { heat.removeAll() }
        return Scan(
            pair: pair, a: a.series, b: b.series, metrics: metrics, alignment: alignment,
            heat: heat, heatWidth: heatWidth, date: Date())
    }
}
