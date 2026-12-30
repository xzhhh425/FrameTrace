import CoreVideo
import Foundation

private struct Failure: Error, CustomStringConvertible {
    let description: String
}

private func check(_ ok: @autoclosure () -> Bool, _ detail: String) throws {
    if !ok() { throw Failure(description: detail) }
}

private func expectFailure(_ name: String, _ test: () async throws -> Void) async throws {
    do { try await test() } catch { return }
    throw Failure(description: "Unexpected success: \(name)")
}

private let fm = FileManager.default
private let root = URL(fileURLWithPath: fm.currentDirectoryPath)
private let fixture = root.appendingPathComponent(".build/fixtures")
private func file(_ component: String) -> URL { fixture.appendingPathComponent(component) }
private func compare(_ name: String, reference: String = "base.mp4") async throws -> Review {
    let pair = try InputPair(file(reference), file(name))
    return try await Review(Scan.run(pair))
}
private func kinds(_ review: Review) -> [FindingKind] { review.findings.map(\.kind) }
private func scratch() throws -> URL {
    let folder = root.appendingPathComponent(".build/contract-" + UUID().uuidString)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    return folder
}

private func pixels() throws {
    func buffer(_ w: Int, _ h: Int) throws -> CVPixelBuffer {
        var image: CVPixelBuffer?
        let err = CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &image)
        guard err == kCVReturnSuccess, let image else { throw Failure(description: "pixel buffer") }
        CVPixelBufferLockBaseAddress(image, [])
        for i in 0..<2 {
            memset(
                CVPixelBufferGetBaseAddressOfPlane(image, i), i == 0 ? 40 : 128,
                CVPixelBufferGetBytesPerRowOfPlane(image, i) * CVPixelBufferGetHeightOfPlane(image, i))
        }
        CVPixelBufferUnlockBaseAddress(image, [])
        return image
    }
    func change(_ b: CVPixelBuffer, _ plane: Int, _ x: Int, _ y: Int, _ v: UInt8) {
        CVPixelBufferLockBaseAddress(b, [])
        let stride = CVPixelBufferGetBytesPerRowOfPlane(b, plane)
        CVPixelBufferGetBaseAddressOfPlane(b, plane)!.storeBytes(of: v, toByteOffset: y * stride + x, as: UInt8.self)
        CVPixelBufferUnlockBaseAddress(b, [])
    }
    let a = try buffer(30, 18)
    let b = try buffer(30, 18)
    let c = try buffer(20, 18)
    var heat = [Float](repeating: 0, count: 4 * 3)
    try check(!ft_compare(a, c, nil).comparable, "unequal dimensions")
    try check(ft_compare(a, b, nil).identical, "same pixels")
    change(b, 0, 0, 0, 100)
    change(b, 0, 29, 17, 20)
    let m = ft_compare(a, b, &heat)
    try check(!m.identical && m.comparable && m.ssim < 1, "SIMD and edge tiles")
    try check(abs(m.lumaMAE - 80.0 / 540) < 1e-8 && abs(m.mseY - 4000.0 / 540) < 1e-8, "full luma math")
    try check(abs(heat[0] - 60.0 / 64) < 1e-5 && abs(heat[11] - 20.0 / 12) < 1e-5, "8x8 heat map edges")
    change(b, 0, 0, 0, 40)
    change(b, 0, 29, 17, 40)
    change(b, 1, 29, 8, 112)
    let chroma = ft_compare(a, b, nil)
    try check(chroma.ssim == 1 && chroma.chromaMAE > 0 && !chroma.identical, "chroma-only changes")
}

private func presets() async throws {
    let (x, y) = Product.example
    let scan = try await Scan.run(InputPair(x, y, example: true))
    let r = Review(scan)
    try check(
        scan.a.count == 288 && scan.b.count == 288 && scan.a.duration == 12 && scan.b.duration == 12, "matched duration"
    )
    try check(kinds(r) == [.offset, .freeze, .audio], "exactly three demo findings")
    try check(r.findings[0].range == 136..<208 && r.findings[0].offset == 6, "six-frame offset bounds")
    try check(r.findings[1].range == 207..<214, "freeze interval")
    try check(r.findings[2].title.contains("320 ms"), "320ms tail")
    try check(
        r.scan.a.parts[0].audio?.samples == 576000 && r.scan.b.parts[0].audio?.samples == 560640, "audio sample count")
    let viewer = Viewer(scan)
    let pair = try await viewer.fetch(136, correction: 6, mode: .difference)
    try check(pair.a?.width == 1280 && pair.b?.height == 720 && pair.difference != nil, "reference pictures")
    try check(pair.alignedScore ?? 0 > 0.98 && scan.metrics[136]!.ssim < 0.85, "actual aligned SSIM")
    let cumulative = try await viewer.fetch(175, correction: 0, mode: .heat)
    try check(cumulative.difference?.width == 160 && cumulative.difference?.height == 90, "cumulative heat map")
    let identity = try await Scan.run(InputPair(x, x))
    try check(Review(identity).findings.isEmpty && Review(identity).sameCount == 288, "no demo-specific verdict")
    try check(identity.heat.allSatisfy { $0 == 0 }, "equal video heat map")
}

private func inputResolution() async throws {
    let direct = InputPair.discover(file("direct"))
    try check(direct?.0.lastPathComponent == "merged.mp4" && direct?.1.lastPathComponent == "segments", "flat layout")
    for f in ["worker", "worker/merged/change01/merged.mp4", "worker/segments/change01"] {
        let pair = InputPair.discover(file(f))
        try check(pair?.1.lastPathComponent == "change01", "attempt identity at " + f)
    }
    let folder = try scratch()
    defer { try? fm.removeItem(at: folder) }
    let worker = folder.appendingPathComponent("work")
    try fm.copyItem(at: file("worker"), to: worker)
    for side in ["merged", "segments"] {
        try fm.copyItem(
            at: worker.appendingPathComponent(side + "/change01"), to: worker.appendingPathComponent(side + "/change02")
        )
    }
    try check(InputPair.discover(worker) == nil, "no cross-attempt guessing")
    let short = try InputPair(file("direct/merged.mp4"), file("short"))
    try check(
        short.b.map(\.name) == ["2.mp4", "10.mp4"] && short.numbering.count == 1,
        "natural numeric order and numbering gap")
    try await expectFailure("empty video") { _ = try InputPair(file("base.mp4"), file("zero.mp4")) }
    try await expectFailure("empty directory") { _ = try InputPair(file("base.mp4"), file("empty")) }
    try await expectFailure("baseline in candidate directory") { _ = try InputPair(file("base.mp4"), fixture) }
    try await expectFailure("remote url") {
        _ = try InputPair(URL(string: "https://example.invalid/sample.mp4")!, file("base.mp4"))
    }
    try await expectFailure("fake mp4") { _ = try await compare("invalid.mp4") }
    try await expectFailure("truncated mp4") { _ = try await compare("broken.mp4") }
}

private func clips() async throws {
    let flat = try await compare("direct/segments", reference: "direct/merged.mp4")
    try check(
        flat.scan.b.parts.count == 5 && flat.scan.b.count == 150 && flat.sameCount == 150 && flat.findings.isEmpty,
        "clean segmented output")
    let viewer = Viewer(flat.scan)
    for index in [0, 29, 30, 31, 149, 10, 118, 120] {
        let pair = try await viewer.fetch(index, correction: 0, mode: .wipe)
        let a = try jpeg(pair.a!)
        let b = try jpeg(pair.b!)
        try check(a == b, "actual image match at cut / random access \(index)")
    }
    let edges = try await compare("edge", reference: "silent.mp4")
    try check(edges.scan.b.count == 150 && edges.sameCount == 150, "ignore synthetic edit-list frames")
    try check(kinds(edges) == [.timing], "preserve actual start PTS")
    let gap = try await compare("short", reference: "direct/merged.mp4")
    try check(kinds(gap).contains(.parts) && kinds(gap).contains(.count), "missing segment")
    let noFrame = try await Viewer(gap.scan).fetch(120, correction: 0, mode: .wipe)
    try check(noFrame.b == nil && noFrame.a != nil, "do not duplicate the short side's last frame")
    let folder = try scratch()
    defer { try? fm.removeItem(at: folder) }
    let target = folder.appendingPathComponent("unequal")
    let marks = (90..<120).map { Mark(frame: $0, note: "检查尾帧") }
    try gap.write(to: target, marks: marks)
    let html = try String(contentsOf: target.appendingPathComponent("报告.html"), encoding: .utf8)
    let start = html.range(of: "<script id=\"data\" type=\"application/json\">")!.upperBound
    let end = html[start...].range(of: "</script>")!.lowerBound
    let data = try JSONSerialization.jsonObject(with: Data(html[start..<end].utf8)) as! [String: Any]
    let previews = data["previews"] as! [String: [String: String]]
    try check(previews.count == 24 && (data["marks"] as? [Any])?.count == 30, "limit images only, preserve notes")
    try check(previews["91"]?["A"] != nil && previews["91"]?["B"] == nil, "only A shown after B ends")
    let rows = try String(contentsOf: target.appendingPathComponent("frames.csv"), encoding: .utf8).split(
        separator: "\n")
    let last = rows.last!.split(separator: ",", omittingEmptySubsequences: false)
    try check(rows.count == 151 && last[0] == "150" && last[2].isEmpty && last[7].isEmpty, "unmatched CSV row")
}

private func video() async throws {
    let h265 = try await compare("hev1.mp4", reference: "hvc1.mp4")
    try check(h265.sameCount == 150 && h265.findings.isEmpty, "HEVC container variant")
    let pair = try await Viewer(h265.scan).fetch(92, correction: 0, mode: .wipe)
    let a = try jpeg(pair.a!)
    let b = try jpeg(pair.b!)
    try check(a == b, "HEVC random seek")
    let loss = try await compare("lost.mp4")
    try check(
        loss.scan.alignment.shifts.first?.offset == 1 && loss.scan.alignment.shifts.first?.range.lowerBound == 31,
        "single dropped frame")
    try check(kinds(loss).contains(.count), "unequal lengths")
    let reverse = try await compare("base.mp4", reference: "lost.mp4")
    try check(reverse.scan.alignment.shifts.first?.offset == -1, "reverse alignment")
    let flash = try await compare("flash.mp4")
    try check(
        flash.worstIndex == 40 && flash.findings.contains { $0.range.contains(40) && $0.kind == .picture },
        "one frame flash")
    let vfr = try await compare("vfr.mp4")
    try check(kinds(vfr).contains(.timing) && vfr.maxDrift > 0.03, "VFR timeline delta")
    let frames = try await Viewer(vfr.scan).fetch(61, correction: 0, mode: .side)
    try check(frames.b != nil, "VFR seek")
    let small = try await compare("small.mp4")
    try check(
        kinds(small).contains(.format) && small.meanSSIM == nil && small.comparedCount == 0,
        "different size cannot be declared equal")
    let turn = try await compare("rotation.mp4")
    let rotated = try await Viewer(turn.scan).fetch(106, correction: 0, mode: .side)
    try check(kinds(turn).contains(.format) && rotated.b?.height == 480 && rotated.b?.width == 270, "display transform")
    let wm = try await compare("wm.mp4")
    let grid = wm.scan.heat
    let w = wm.scan.heatWidth
    let mask = (4...5).flatMap { y in (4...8).map { x in grid[y * w + x] } }
    try check(
        mask.reduce(0, +) / Float(mask.count) > 10 && wm.scan.alignment.shifts.isEmpty,
        "persistent watermark, no false offset")
}

private func sound() async throws {
    let silent = try await compare("silent.mp4")
    try check(kinds(silent) == [.audio] && silent.sameCount == 150, "missing audio with identical video")
    let tail = try await compare("tail.mp4")
    try check(tail.findings.contains { $0.title.contains("375 ms") }, "trimmed audio")
    let mute = try await compare("muted.mp4")
    try check(kinds(mute) == [.silence], "introduced silence")
    let silentCut = try await compare("muted-cut")
    let second = silentCut.scan.b.parts[1].range
    let quiet = silentCut.findings.filter { $0.kind == .silence }
    try check(
        quiet.count == 1 && second.contains(quiet[0].focus) && quiet[0].range.upperBound <= second.upperBound,
        "muted second cut, relative audio time and cut bounds")
    let late = try await compare("delay.mp4")
    try check(late.findings.contains { $0.title.contains("滞后 180 ms") }, "audio content delayed at equal length")
    let early = try await compare("early.mp4")
    try check(early.findings.contains { $0.title.contains("提前 240 ms") }, "audio content early")
    let normal = try await compare("normal.mp4")
    try check(normal.findings.isEmpty && normal.audioResult.contains("不同"), "ordinary lossy transcode")
    let mux = try await compare("remux.mp4")
    try check(mux.audioResult.contains("一致") && mux.findings.isEmpty && mux.sameCount == 150, "AAC faststart remux")
    let cuts = try await compare("with-audio")
    try check(cuts.scan.b.parts.count > 1 && cuts.audioResult.contains("一致"), "all AAC packets copied across cuts")
    let timing = try await compare("stretched", reference: "packet-pts.mp4")
    try check(
        timing.audioResult.contains("一致")
            && timing.findings.contains { $0.title.contains("A 解码音频") && $0.title.contains("85 ms") }
            && !timing.findings.contains { $0.kind == .audioShift || $0.title.contains("音轨延后") },
        "attribute missing decoded duration to A, do not claim that the copied audio in B is late")
    let manifest = cuts.manifest(marks: [])
    let a = manifest["A"] as! [String: Any]
    let b = manifest["B"] as! [String: Any]
    try check(
        (a["audioPacketCount"] as? Int) == cuts.scan.a.parts[0].audio?.packets
            && (a["audioPacketCount"] as? Int) == (b["audioPacketCount"] as? Int)
            && (b["audioPacketPayloadSha256"] as? String) == cuts.scan.a.parts[0].audio?.packetSHA,
        "manifest includes combined payload, excluding container timing")
    let folder = try scratch()
    defer { try? fm.removeItem(at: folder) }
    let path = folder.appendingPathComponent("partial")
    try fm.copyItem(at: file("with-audio"), to: path)
    let first = path.appendingPathComponent("0001.mp4")
    try fm.removeItem(at: first)
    try fm.copyItem(at: file("edge/0001.mp4"), to: first)
    let mixed = try await Review(Scan.run(InputPair(file("base.mp4"), path)))
    let side = mixed.manifest(marks: [])["B"] as! [String: Any]
    try check(
        mixed.audioResult == "部分切片无音轨" && kinds(mixed).contains(.audio)
            && side["audioPacketPayloadSha256"] == nil,
        "no combined proof with missing track")
}

private func export() async throws {
    let folder = try scratch()
    defer { try? fm.removeItem(at: folder) }
    let a = folder.appendingPathComponent("带 空格 & <hi>.mp4")
    let b = folder.appendingPathComponent("对照.mp4")
    try fm.copyItem(at: file("base.mp4"), to: a)
    try fm.copyItem(at: file("delay.mp4"), to: b)
    let pair = try InputPair(a, b)
    let review = try await Review(Scan.run(pair))
    let marks = [Mark(frame: 32, note: "</script><img src=x> 标记")]
    let report = folder.appendingPathComponent("私密报告")
    try review.write(to: report, marks: marks, images: false)
    let html = try String(contentsOf: report.appendingPathComponent("报告.html"), encoding: .utf8)
    try check(
        !html.contains(folder.path) && !html.contains("</script><img src=x>") && !html.contains("/9j/4AAQ"),
        "offline and no injected markup")
    let manifest = try Data(contentsOf: report.appendingPathComponent("manifest.json"))
    let json = try JSONSerialization.jsonObject(with: manifest) as! [String: Any]
    let screenshots = try fm.contentsOfDirectory(atPath: report.path)
    try check(screenshots.count == 5 && json["pixelPairs"] as? Int == 150, "complete report")
    try await expectFailure("no overwrite") { try review.write(to: report) }
    let interrupted = folder.appendingPathComponent("cancelled")
    let exporter = Task {
        try review.write(to: interrupted, images: false) { status in
            if status.fraction >= 0.94 { withUnsafeCurrentTask { $0?.cancel() } }
        }
    }
    do {
        try await exporter.value
        throw Failure(description: "cancelled export succeeded")
    } catch is CancellationError {}
    let children = try fm.contentsOfDirectory(atPath: folder.path)
    try check(
        !children.contains("cancelled") && !children.contains { $0.hasPrefix(".frametrace-") },
        "no destination or temporary directory after interrupted publication")
    try fm.removeItem(at: b)
    try fm.copyItem(at: a, to: b)
    try await expectFailure("replaced file rejected") { try pair.validate() }
    try await expectFailure("stale preview") { _ = try await Viewer(review.scan).fetch(2, correction: 0, mode: .wipe) }
    let stale = folder.appendingPathComponent("stale")
    try await expectFailure("stale report") { try review.write(to: stale) }
    try check(!fm.fileExists(atPath: stale.path), "no partial report")
    let job = Task { try await Scan.run(InputPair(a, b)) }
    job.cancel()
    try await expectFailure("cancelled scan") { _ = try await job.value }
}

@main enum Contracts {
    static func main() async {
        let tests: [(String, () async throws -> Void)] = [
            ("Full-resolution pixel math", pixels),
            ("Controlled original example", presets),
            ("Input validation and attempt matching", inputResolution),
            ("Segment reassembly, boundaries and edit lists", clips),
            ("Codec, offset, VFR, rotation, watermark", video),
            ("Audio payloads, timing, envelope alignment", sound),
            ("Safe export, changed files and cancellation", export),
        ]
        var failures = 0
        for (name, test) in tests {
            do {
                try await test()
                print("PASS  \(name)")
            } catch {
                print("FAIL  \(name) — \(error)")
                failures += 1
            }
        }
        if failures > 0 { exit(1) }
    }
}
