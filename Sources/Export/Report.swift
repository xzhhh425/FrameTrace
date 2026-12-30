import CoreGraphics
import CryptoKit
import Foundation

enum Product {
    static let version = "1.1.0"
    static var resources: URL {
        if let root = Bundle.main.resourceURL, Bundle.main.bundleURL.pathExtension == "app" { return root }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources")
    }
    static var example: (URL, URL) {
        let folder = resources.appendingPathComponent("Example")
        return (folder.appendingPathComponent("越岭 · 原片.mp4"), folder.appendingPathComponent("越岭 · 交付版.mp4"))
    }
}

extension Review {
    var title: String { scan.pair.title + (scan.pair.isExample ? " · 内置示例" : "") }
    static let method =
        "按显示顺序从第 1 帧比较，各文件首帧为零点，切片按文件名自然排序并按实际视频时长衔接。取首条启用的视频轨和音轨，没有启用轨时取首轨。8 位 4:2:0 视频范围解码，按编码方向比较。亮度 SSIM 按不重叠的 8×8 像素块加权，PSNR 以 255 为峰值。仅同解码尺寸计算像素指标。疑似错位基于 24×16 亮度缩略图搜索前后 12 帧，不能单独证明丢帧。音频摘要按解复用后的包载荷顺序拼接计算，时间另行检查。音频错位基于 10 ms 能量包络在前后 500 ms 内估计，持续静音、恒定音量和周期性声音可能无法判定。"
    static let limits = "只覆盖本机所选文件。像素相同不代表封装、原始位深、色彩或音频相同。画面变化、近静止与静音均需人工复核。此结果不验证上传、远端文件、任务状态或生产环境。"

    func conclusion(marks: [Mark], compact: Bool = true) -> String {
        // Preserve raw names in the JSON inventory. Prevent a file name or note
        // from adding active Markdown links or control sequences to plain text.
        func line(_ value: String) -> String {
            var text = value.components(separatedBy: .controlCharacters).joined(separator: " ")
            for token in ["\\", "<", ">", "[", "]", "`"] {
                text = text.replacingOccurrences(of: token, with: "\\" + token)
            }
            return text
        }
        let a = scan.a
        let b = scan.b
        func info(_ label: String, _ s: Series) -> String {
            let media = s.first
            let format = s.parts.count == 1 ? "\(media.codec) · \(media.resolution) · " : ""
            return "\(label)  \(line(s.name)) · \(format)\(s.count) 帧 · \(clockText(s.duration))"
        }
        var lines = ["# \(line(title))｜\(line(headline))", "", info("A", a), info("B", b), ""]
        if let mean = meanSSIM, let index = worstIndex, let worst = scan.metrics[index] {
            lines.append(
                "同序比较 \(comparedCount) 对，8 位 YUV 完全相同 \(sameCount) 对。亮度 SSIM 均值 \(fixed(mean,6))，最低 \(fixed(worst.ssim,6))（第 \(index+1) 帧）。"
            )
        } else {
            lines.append("尺寸不匹配，未计算像素相似度。")
        }
        lines.append("音频 · \(audioResult)。同序画面时间最大偏差 \(fixed(maxDrift*1000,2)) ms。")
        if !findings.isEmpty {
            lines += ["", "## 需要复核的 \(findings.count) 处"]
            let count = compact ? min(8, findings.count) : findings.count
            for item in findings.prefix(count) {
                lines.append(
                    "- \(clockText(time(item))) · 第 \(item.focus+1) 帧 · \(line(item.title))。\(line(item.detail))")
            }
            if findings.count > count { lines.append("另有 \(findings.count-count) 处，详见完整报告。") }
        }
        if !marks.isEmpty {
            lines += ["", "## 人工标记"]
            for mark in marks {
                lines.append("- \(clockText(time(mark.frame))) · 第 \(mark.frame+1) 帧 · \(line(mark.note))")
            }
        }
        lines += ["", "A 文件 SHA-256  \(a.first.sha256)"]
        if b.parts.count == 1 { lines.append("B 文件 SHA-256  \(b.first.sha256)") }
        if !compact {
            lines += ["", "## 检查方式", Self.method, "", "完整清单与摘要见 manifest.json，逐帧明细见 frames.csv。"]
        }
        lines += ["", Self.limits]
        return lines.joined(separator: "\n")
    }

    func manifest(marks: [Mark]) -> [String: Any] {
        func file(_ part: Part) -> [String: Any] {
            let media = part.media
            var f: [String: Any] = [
                "name": media.source.name, "bytes": media.source.identity.byteCount,
                "sha256": media.sha256, "codec": media.codec,
                "width": media.width, "height": media.height, "color": media.colorInfo,
                "videoTrackCount": media.videoTracks, "audioTrackCount": media.audioTracks,
                "nominalFps": media.nominalFPS, "videoStartPts": part.firstPTS,
                "firstFrame": part.range.lowerBound + 1, "lastFrame": part.range.upperBound,
                "timelineStart": part.start, "duration": part.duration,
            ]
            if let audio = part.audio {
                f["audio"] =
                    [
                        "codec": media.audioCodec, "sampleRate": media.sampleRate, "channels": media.channels,
                        "samplesPerChannel": audio.samples, "packetCount": audio.packets,
                        "packetPayloadSha256": audio.packetSHA, "startPts": audio.start, "endPts": audio.end,
                        "declaredEndPts": media.audioEnd as Any,
                        "gaps": audio.gaps.map { ["time": $0.time, "delta": $0.delta] },
                    ] as [String: Any]
            }
            return f
        }
        func side(_ s: Series) -> [String: Any] {
            var side: [String: Any] = [
                "name": s.name, "frameCount": s.count, "seconds": s.duration, "files": s.parts.map(file),
            ]
            if let hash = s.audioPacketSHA {
                side["audioPacketCount"] = s.packetCount
                side["audioPacketPayloadSha256"] = hash
            }
            return side
        }
        var result: [String: Any] = [
            "schema": 1, "version": Product.version, "app": "帧探", "example": scan.pair.isExample,
            "created": ISO8601DateFormatter().string(from: scan.date),
            "system": ProcessInfo.processInfo.operatingSystemVersionString,
            "title": title, "headline": headline, "summary": summary, "method": Self.method, "limits": Self.limits,
            "A": side(scan.a), "B": side(scan.b), "decodedPairs": scan.common, "pixelPairs": comparedCount,
            "identicalPairs": sameCount, "maxPtsDeltaSeconds": maxDrift, "audioResult": audioResult,
            "findings": findings.map { item -> [String: Any] in
                [
                    "kind": item.kind.rawValue, "inferred": item.kind.inferred, "title": item.title,
                    "detail": item.detail,
                    "firstFrame": item.range.lowerBound + 1, "lastFrame": item.range.upperBound,
                    "focusFrame": item.focus + 1, "time": time(item), "offsetFrames": item.offset,
                ]
            },
            "marks": marks.map { ["frame": $0.frame + 1, "time": time($0.frame), "note": $0.note] as [String: Any] },
        ]
        if let meanSSIM, let worstIndex, let worst = scan.metrics[worstIndex] {
            result["ssimYMean"] = meanSSIM
            result["ssimYMin"] = worst.ssim
            result["ssimYMinFrame"] = worstIndex + 1
        }
        if let firstChanged { result["firstPixelDifference"] = firstChanged + 1 }
        return result
    }

    func json(marks: [Mark]) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: manifest(marks: marks), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    private func csv(to target: URL) throws {
        let header =
            "frame,a_time_s,b_time_s,a_pts_s,b_local_pts_s,b_part,b_local_frame,ssim_y,psnr_y_db,mae_y,mae_uv,equal_yuv,b_matches_a_offset,motion_a,motion_b\n"
        try Data(header.utf8).write(to: target)
        let stream = try FileHandle(forWritingTo: target)
        defer { try? stream.close() }
        try stream.seekToEnd()
        var batch = ""
        var shiftIndex = 0
        let shifts = scan.alignment.shifts
        for i in 0..<scan.length {
            if i % 512 == 0 { try Task.checkCancellation() }
            while shiftIndex < shifts.count && shifts[shiftIndex].range.upperBound <= i { shiftIndex += 1 }
            let shift =
                shiftIndex < shifts.count && shifts[shiftIndex].range.contains(i) ? shifts[shiftIndex].offset : 0
            let a = i < scan.a.count ? scan.a.frames[i] : nil
            let b = i < scan.b.count ? scan.b.frames[i] : nil
            let m = scan.metrics[i]
            var row = [
                String(i + 1), a.map { String($0.time) } ?? "", b.map { String($0.time) } ?? "",
                a.map { String($0.rawTime.seconds) } ?? "", b.map { String($0.rawTime.seconds) } ?? "",
                b.map { String($0.part + 1) } ?? "",
                b.map { String(i - scan.b.parts[$0.part].range.lowerBound + 1) } ?? "",
            ]
            row += [
                m.map { String($0.ssim) } ?? "", m.map { $0.psnr.map { String($0) } ?? "inf" } ?? "",
                m.map { String($0.mae) } ?? "", m.map { String($0.chroma) } ?? "",
                m.map { $0.identical ? "1" : "0" } ?? "",
            ]
            row += [
                String(shift), i < scan.a.count ? String(scan.alignment.motionA[i]) : "",
                i < scan.b.count ? String(scan.alignment.motionB[i]) : "",
            ]
            batch += row.joined(separator: ",") + "\n"
            if batch.utf8.count > 262_144 {
                try stream.write(contentsOf: Data(batch.utf8))
                batch.removeAll(keepingCapacity: true)
            }
        }
        if !batch.isEmpty { try stream.write(contentsOf: Data(batch.utf8)) }
        try stream.synchronize()
    }

    private func html(marks: [Mark], images: Bool, progress: ProgressSink) throws -> String {
        var payload = manifest(marks: marks)
        var previews = [String: [String: String]]()
        if images {
            if let heat = try heatImage(scan) {
                payload["heat"] = try jpeg(heat, quality: 0.97).base64EncodedString()
            }
            let a = FrameCursor(scan.a, maxSize: 1120)
            let b = FrameCursor(scan.b, maxSize: 1120)
            var indices = [Int]()
            for n in [findings.first?.focus ?? worstIndex ?? 0] + marks.map(\.frame) + findings.map(\.focus) + [
                worstIndex ?? 0, 0,
            ] {
                if !indices.contains(n) { indices.append(n) }
                if indices.count >= 24 { break }
            }
            for (i, n) in indices.sorted().enumerated() {
                try Task.checkCancellation()
                progress(
                    ScanProgress(
                        fraction: 0.25 + 0.63 * Double(i) / Double(indices.count),
                        stage: "保存可拖动的画面对照", detail: "\(i+1) / \(indices.count)"))
                var entry = [String: String]()
                try autoreleasepool {
                    if let frame = try a.frame(n) { entry["A"] = try jpeg(frame).base64EncodedString() }
                    if let frame = try b.frame(n) { entry["B"] = try jpeg(frame).base64EncodedString() }
                    if let shift = shift(at: n), let frame = try a.frame(n + shift.offset) {
                        entry["alignedA"] = try jpeg(frame).base64EncodedString()
                        entry["offset"] = String(shift.offset)
                        if let same = scan.metrics[n]?.ssim, let aligned = a.currentSSIM(comparedTo: b) {
                            entry["alignment"] = "亮度 SSIM   \(fixed(same,5)) → \(fixed(aligned,5))"
                        }
                    }
                }
                entry["time"] = clockText(time(n))
                previews[String(n + 1)] = entry
            }
        }
        payload["previews"] = previews
        payload["images"] = images
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])
        let json = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        let template = try String(contentsOf: Product.resources.appendingPathComponent("Report.html"), encoding: .utf8)
        return template.replacingOccurrences(of: "__REPORT_DATA__", with: json)
    }

    func write(
        to target: URL, marks: [Mark] = [], images: Bool = true,
        progress: ProgressSink = { _ in }
    ) throws {
        let fm = FileManager.default
        let destination = target.standardizedFileURL
        guard !fm.fileExists(atPath: destination.path) else {
            throw ReviewError("「\(destination.lastPathComponent)」已存在，请换一个新目录。")
        }
        try scan.pair.validate()
        let stage = destination.deletingLastPathComponent().appendingPathComponent(".frametrace-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var published = false
        defer { if !published { try? fm.removeItem(at: stage) } }
        progress(ScanProgress(fraction: 0.05, stage: "生成核验报告", detail: "写入逐帧结果"))
        try csv(to: stage.appendingPathComponent("frames.csv"))
        try json(marks: marks).write(to: stage.appendingPathComponent("manifest.json"))
        try conclusion(marks: marks, compact: false).write(
            to: stage.appendingPathComponent("结论.md"), atomically: false, encoding: .utf8)
        let document = try html(marks: marks, images: images, progress: progress)
        try document.write(to: stage.appendingPathComponent("报告.html"), atomically: false, encoding: .utf8)
        progress(ScanProgress(fraction: 0.94, stage: "校验导出文件", detail: "生成 SHA256SUMS"))
        var sums = ""
        for name in ["frames.csv", "manifest.json", "结论.md", "报告.html"] {
            try Task.checkCancellation()
            let hash = SHA256.hash(
                data: try Data(contentsOf: stage.appendingPathComponent(name), options: .mappedIfSafe)
            ).hex
            sums += "\(hash)  \(name)\n"
        }
        try sums.write(to: stage.appendingPathComponent("SHA256SUMS"), atomically: false, encoding: .utf8)
        try scan.pair.validate()
        try Task.checkCancellation()
        guard renamex_np(stage.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            throw ReviewError("未能发布报告，目标目录可能已存在或不可写。\(String(cString:strerror(errno)))")
        }
        published = true
    }
}
