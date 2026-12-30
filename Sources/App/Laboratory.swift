import AVFoundation
import CryptoKit
import SwiftUI

enum Sheet { case inputs, mark, help, jump, export }
enum Panel: String, CaseIterable {
    case findings = "发现"
    case media = "媒体信息"
    case cuts = "切片"
    case notes = "标记"
}

struct Recent: Codable, Identifiable {
    let a: URL
    let b: URL
    let date: Date
    let id: String
    let marks: [Mark]

    init(_ review: Review, marks: [Mark]) {
        a = review.scan.pair.a.url
        b = review.scan.pair.target
        date = review.scan.date
        let digest = ([review.scan.a.first.sha256] + review.scan.b.parts.map { $0.media.sha256 }).joined()
        id = SHA256.hash(data: Data(digest.utf8)).hex
        self.marks = marks
    }
}

@MainActor
final class Laboratory: ObservableObject {
    @Published var review: Review?
    @Published var frames: DisplayFrames?
    @Published var strip: [CGImage] = []
    @Published var index = 0
    @Published var selection: String?
    @Published var panel: Panel = .findings
    @Published var mode: DisplayMode = .wipe
    @Published var wipe = 0.50
    @Published var zoom = 1.0
    @Published var pan: CGSize = .zero
    @Published var peek: String?
    @Published var aligned = false
    @Published var cinema = false
    @Published var playing = false
    @Published var reelLabel: String?
    @Published var speed = 1.0
    @Published var listen = 0
    @Published var looping = false
    @Published var marks = [Mark]()
    @Published var recent = [Recent]()
    @Published var progress: ScanProgress?
    @Published var alert: String?
    @Published var toast: String?
    @Published var sheet: Sheet?
    @Published var inputA: URL?
    @Published var inputB: URL?
    private var autoMatchedB = false

    private var viewer: Viewer?
    private var fetchTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var job: Task<Void, Never>?
    private var trackTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var jobID = UUID()
    private var loadingExample = false
    private var fetchID = UUID()
    private var player: AVPlayer?
    private var audioPart = -1
    private let historyKey = "FrameTrace.recent.1"
    private let remember: Bool
    var onReady: (() -> Void)?

    init(remember: Bool = true) {
        self.remember = remember
        if remember, let data = UserDefaults.standard.data(forKey: historyKey),
            let list = try? JSONDecoder().decode([Recent].self, from: data)
        {
            recent = list
        }
    }

    var active: Finding? { review?.findings.first { $0.id == selection } }
    var currentShift: Int { review?.shift(at: index)?.offset ?? 0 }
    var currentMark: Mark? { marks.first(where: { $0.frame == index }) }
    var canAlign: Bool { currentShift != 0 && mode != .heat }

    func notify(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled { toast = nil }
        }
    }

    func example() { start(Product.example.0, Product.example.1, example: true) }

    func start(_ a: URL, _ b: URL, example: Bool = false) {
        pause()
        sheet = nil
        alert = nil
        toast = nil
        job?.cancel()
        let token = UUID()
        jobID = token
        loadingExample = example
        progress = ScanProgress(fraction: 0, stage: "准备核验", detail: a.lastPathComponent)
        job = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let pair = try InputPair(a, b, example: example)
                let scan = try await Scan.run(pair) { [weak self] value in
                    Task { @MainActor in self?.update(value, id: token) }
                }
                try Task.checkCancellation()
                let result = Review(scan)
                let viewer = Viewer(scan)
                let index = result.findings.first?.focus ?? result.worstIndex ?? 0
                let frames = try await viewer.fetch(index, correction: 0, mode: .wipe)
                try Task.checkCancellation()
                await self?.present(result, frames: frames, viewer: viewer, id: token)
            } catch {
                await self?.finishJob(id: token, error: error)
            }
        }
    }

    private func update(_ value: ScanProgress, id: UUID) {
        guard jobID == id && progress != nil else { return }
        progress = value
    }

    private func present(_ result: Review, frames: DisplayFrames, viewer: Viewer, id: UUID) {
        guard id == jobID else { return }
        fetchTask?.cancel()
        trackTask?.cancel()
        fetchID = UUID()
        self.viewer = viewer
        self.review = result
        self.frames = frames
        self.strip = []
        index = frames.rightIndex
        mode = .wipe
        panel = .findings
        selection = result.findings.first?.id
        zoom = 1
        pan = .zero
        wipe = 0.5
        aligned = false
        peek = nil
        looping = false
        listen = 0
        speed = 1
        progress = nil
        loadingExample = false
        job = nil
        if result.scan.pair.isExample {
            marks = []
        } else {
            let identity = Recent(result, marks: []).id
            marks =
                recent.first(where: { $0.id == identity })?.marks.filter { (0..<result.scan.length).contains($0.frame) }
                ?? []
            saveHistory()
        }
        trackTask = Task {
            do {
                let images = try await thumbnails(result.scan.a)
                try Task.checkCancellation()
                strip = images
            } catch is CancellationError { return } catch { if !Task.isCancelled { notify("缩略图生成失败，仍可逐帧核对") } }
            if !Task.isCancelled { onReady?() }
        }
    }

    private func finishJob(id: UUID, error: Error? = nil, destination: URL? = nil) {
        guard jobID == id else { return }
        progress = nil
        loadingExample = false
        job = nil
        if let error, !(error is CancellationError) { alert = error.localizedDescription }
        if let destination {
            NSWorkspace.shared.activateFileViewerSelecting([destination.appendingPathComponent("报告.html")])
            notify("已保存报告与核验数据")
        }
    }

    func cancel() {
        if job != nil {
            job?.cancel()
            progress = progress.map { ScanProgress(fraction: $0.fraction, stage: "正在停止", detail: "释放当前任务，保留原文件") }
        }
    }

    func clearHistory() {
        recent.removeAll()
        if remember { UserDefaults.standard.removeObject(forKey: historyKey) }
        notify("最近打开记录已清除")
    }

    private func saveHistory() {
        guard let review, !review.scan.pair.isExample, remember else { return }
        let item = Recent(review, marks: marks)
        recent.removeAll { $0.id == item.id }
        recent.insert(item, at: 0)
        recent = Array(recent.prefix(12))
        if let data = try? JSONEncoder().encode(recent) { UserDefaults.standard.set(data, forKey: historyKey) }
    }

    func mark(_ note: String?) {
        marks.removeAll { $0.frame == index }
        if let note {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            marks.append(Mark(frame: index, note: trimmed.isEmpty ? "待复核" : trimmed))
            marks.sort { $0.frame < $1.frame }
        }
        saveHistory()
        panel = .notes
        sheet = nil
        notify(note == nil ? "已移除标记" : "已标记第 \(index+1) 帧")
    }

    func copyConclusion(to clipboard: NSPasteboard = .general) {
        guard let review else { return }
        do {
            try review.scan.pair.validate()
        } catch {
            alert = error.localizedDescription
            return
        }
        let text = review.conclusion(marks: marks)
        clipboard.clearContents()
        clipboard.setString(text, forType: .string)
        notify("已复制中文结论与核验范围")
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    func export(images: Bool) {
        guard let review else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "存到这里"
        panel.message = "请选择报告保存位置，帧探会在里面新建独立目录。"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let date = DateFormatter()
        date.dateFormat = "yyyyMMdd-HHmmss"
        let output = parent.appendingPathComponent("帧探-\(date.string(from: Date()))")
        let token = UUID()
        let marks = marks
        sheet = nil
        jobID = token
        progress = ScanProgress(fraction: 0, stage: "导出", detail: output.lastPathComponent)
        job = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try review.write(to: output, marks: marks, images: images) { [weak self] value in
                    Task { @MainActor in self?.update(value, id: token) }
                }
                await self?.finishJob(id: token, destination: output)
            } catch {
                await self?.finishJob(id: token, error: error)
            }
        }
    }

    func show(_ sheet: Sheet) {
        pause()
        peek = nil
        if sheet == .inputs {
            inputA = nil
            inputB = nil
            autoMatchedB = false
        }
        self.sheet = sheet
    }

    func choose(_ isB: Bool) {
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = true
        chooser.canChooseDirectories = isB
        chooser.allowsMultipleSelection = false
        chooser.allowedContentTypes = isB ? [.movie, .folder] : [.movie]
        chooser.prompt = "选择"
        chooser.message = isB ? "选择一个交付视频或一组切片所在的目录" : "选择一个基准视频"
        if chooser.runModal() == .OK, let url = chooser.url { setInput(url, forB: isB) }
    }

    func setInput(_ url: URL, forB: Bool) {
        if forB {
            inputB = url
            autoMatchedB = false
        } else if InputPair.directory(url), let pair = InputPair.discover(url) {
            inputA = pair.0
            inputB = pair.1
            autoMatchedB = true
        } else if InputPair.directory(url) {
            alert = "没有找到唯一的一组成片与切片。请直接选择 merged.mp4 和对应的切片目录。"
        } else {
            inputA = url
            if inputB == nil || autoMatchedB {
                inputB = InputPair.discover(url)?.1
                autoMatchedB = inputB != nil
            }
        }
    }

    func accept(_ urls: [URL], slot: Bool? = nil) {
        guard !urls.isEmpty else { return }
        // Finder may supply its open event after the automatic example has started.
        if loadingExample && progress != nil {
            job?.cancel()
            jobID = UUID()
            loadingExample = false
            progress = nil
            job = nil
        }
        guard progress == nil else {
            notify("请等当前核验完成，或先停止再打开。")
            return
        }
        pause()
        if let slot, urls.count == 1 {
            setInput(urls[0], forB: slot)
            return
        }
        if sheet != .inputs { show(.inputs) }
        if urls.count == 1 {
            let item = urls[0]
            if inputA != nil && inputB == nil {
                setInput(item, forB: true)
            } else if InputPair.directory(item), InputPair.discover(item) == nil {
                setInput(item, forB: true)
            } else {
                setInput(item, forB: false)
            }
            return
        }
        guard urls.count == 2 else {
            alert = "一次请选择两个视频，或将成片与整层切片目录一起拖入。"
            return
        }
        let swap = InputPair.directory(urls[0])
        inputA = urls[swap ? 1 : 0]
        inputB = urls[swap ? 0 : 1]
        autoMatchedB = false
    }

    func pasteInputs() {
        let board = NSPasteboard.general
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
            !urls.isEmpty
        {
            accept(urls)
            return
        }
        if let text = board.string(forType: .string) {
            let paths = text.split(whereSeparator: \.isNewline).compactMap { line -> URL? in
                let raw = String(line).trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t"))
                if raw.hasPrefix("file://"), let u = URL(string: raw), u.isFileURL { return u }
                let path = NSString(string: raw).expandingTildeInPath
                return path.hasPrefix("/") ? URL(fileURLWithPath: path) : nil
            }
            if !paths.isEmpty {
                accept(paths)
                return
            }
        }
        notify("请先在 Finder 中复制文件，或复制本地绝对路径")
    }
}

extension Laboratory {
    func setMode(_ new: DisplayMode) {
        guard mode != new else { return }
        mode = new
        if new == .heat {
            aligned = false
            pause()
        }
        zoom = 1
        pan = .zero
        requestFrame()
    }

    func setAlignment() {
        guard canAlign || aligned else { return }
        aligned.toggle()
        requestFrame()
    }

    func seek(_ to: Int, keepingSelection: Bool = false) {
        guard let review else { return }
        pause()
        index = max(0, min(review.scan.length - 1, to))
        if !keepingSelection {
            selection = review.findings.first(where: { $0.range.contains(index) })?.id
            looping = false
        }
        requestFrame()
    }

    func jump(_ finding: Finding) {
        selection = finding.id
        looping = false
        aligned = false
        if mode == .heat { mode = .wipe }
        seek(finding.focus, keepingSelection: true)
    }

    func nextFinding(_ direction: Int) {
        guard let list = review?.findings, !list.isEmpty else { return }
        let target: Int
        if let selected = list.firstIndex(where: { $0.id == selection }) {
            target = (selected + direction + list.count) % list.count
        } else if direction > 0 {
            target = list.firstIndex(where: { $0.focus > index }) ?? 0
        } else {
            target = list.lastIndex(where: { $0.focus < index }) ?? list.count - 1
        }
        panel = .findings
        jump(list[target])
    }

    private func requestFrame() {
        guard let viewer else { return }
        let requested = index
        let correction = aligned ? currentShift : 0
        let display = mode
        let id = UUID()
        fetchID = id
        fetchTask?.cancel()
        fetchTask = Task {
            do {
                let pair = try await viewer.fetch(requested, correction: correction, mode: display)
                if !Task.isCancelled, id == fetchID { frames = pair }
            } catch is CancellationError { return } catch {
                if !Task.isCancelled, id == fetchID {
                    frames = nil
                    pause()
                    alert = error.localizedDescription
                }
            }
        }
    }

    func togglePlay() { if playing { pause() } else { play() } }

    func pause() {
        playbackTask?.cancel()
        playbackTask = nil
        playing = false
        reelLabel = nil
        player?.pause()
        player = nil
        audioPart = -1
    }

    func setSpeed(_ rate: Double) {
        speed = rate
        if playing {
            pause()
            play()
        }
    }

    func setListening(_ source: Int) {
        listen = source
        if playing {
            pause()
            play()
        }
    }

    func setLoop() {
        guard let active else { return }
        let resume = playing
        pause()
        looping.toggle()
        if looping { seek(max(0, active.range.lowerBound - 6), keepingSelection: true) }
        if resume || looping { play() }
    }

    private func audio(at frame: Int, review: Review, force: Bool) {
        guard listen != 0 else { return }
        let series = listen == 1 ? review.scan.a : review.scan.b
        guard series.frames.indices.contains(frame) else {
            player?.pause()
            player = nil
            audioPart = -1
            return
        }
        let stamp = series.frames[frame]
        let part = series.parts[stamp.part]
        if audioPart != stamp.part {
            player?.pause()
            player = nil
            audioPart = stamp.part
            guard part.audio != nil else { return }
            player = AVPlayer(playerItem: AVPlayerItem(asset: part.media.asset))
            player?.automaticallyWaitsToMinimizeStalling = false
        } else if !force {
            return
        }
        player?.seek(to: stamp.rawTime, toleranceBefore: .zero, toleranceAfter: .zero)
        player?.playImmediately(atRate: Float(speed))
    }

    private struct Excerpt {
        let frames: Range<Int>
        let at: Int
        let title: String
        let findingID: String?
    }

    func highlights() {
        guard let review else { return }
        if reelLabel != nil {
            pause()
            return
        }
        pause()
        looping = false
        aligned = false
        let timeline = review.scan.longest
        func window(_ index: Int, _ label: String, _ finding: String? = nil) -> Excerpt {
            let time = timeline.frames[index].time
            let low = timeline.index(at: time - 0.7)
            let high = min(timeline.count, timeline.index(at: time + 0.95) + 1)
            return Excerpt(frames: low..<high, at: index, title: label, findingID: finding)
        }
        let clips: [Excerpt]
        switch panel {
        case .cuts:
            clips = review.scan.b.parts.dropFirst().map { window($0.range.lowerBound, "进入 " + $0.media.source.name) }
        case .notes:
            clips = marks.map { window($0.frame, $0.note) }
        default:
            clips = review.findings.map { window($0.focus, $0.title, $0.id) }
        }
        if !clips.isEmpty { play(excerpts: clips) }
    }

    func play() { play(excerpts: []) }

    private func play(excerpts: [Excerpt]) {
        guard let review, let viewer, !playing else { return }
        if mode == .heat { mode = .wipe }
        let timeline = review.scan.longest
        let low = looping ? max(0, (active?.range.lowerBound ?? 0) - 6) : 0
        let high = looping ? min(timeline.count, (active?.range.upperBound ?? timeline.count) + 6) : timeline.count
        if index >= high - 1 || index < low { index = low }
        let rate = speed
        fetchTask?.cancel()
        playing = true
        playbackTask = Task {
            do {
                repeat {
                    if excerpts.isEmpty {
                        try await showFrames(
                            index..<high, focus: nil, timeline: timeline, review: review, viewer: viewer, rate: rate)
                        if looping { index = low }
                    } else {
                        for (i, clip) in excerpts.enumerated() {
                            try Task.checkCancellation()
                            reelLabel = "\(i+1) / \(excerpts.count)    \(clip.title)"
                            selection = clip.findingID
                            try await showFrames(
                                clip.frames, focus: clip.at, timeline: timeline, review: review, viewer: viewer,
                                rate: rate)
                        }
                    }
                } while looping && excerpts.isEmpty && !Task.isCancelled
                if !Task.isCancelled {
                    pause()
                    if !excerpts.isEmpty { notify("已复看 \(excerpts.count) 处") }
                }
            } catch is CancellationError { return } catch {
                if !Task.isCancelled {
                    pause()
                    alert = error.localizedDescription
                }
            }
        }
    }

    private func showFrames(
        _ section: Range<Int>, focus: Int?, timeline: Series, review: Review,
        viewer: Viewer, rate: Double
    ) async throws {
        var origin = 0.0
        var n = section.lowerBound
        let startTime = timeline.frames[n].time
        while n < section.upperBound {
            try Task.checkCancellation()
            let correction = aligned ? (review.shift(at: n)?.offset ?? 0) : 0
            let display = mode
            let pair = try await viewer.fetch(n, correction: correction, mode: display)
            try Task.checkCancellation()
            if n == section.lowerBound {
                origin = ProcessInfo.processInfo.systemUptime
            }
            let due = origin + (timeline.frames[n].time - startTime) / rate
            let delay = due - ProcessInfo.processInfo.systemUptime
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            try Task.checkCancellation()
            if mode == display {
                frames = pair
                index = n
            }
            audio(at: n, review: review, force: n == section.lowerBound)
            if n == section.upperBound - 1 { break }
            let now = (ProcessInfo.processInfo.systemUptime - origin) * rate + startTime
            let next = min(section.upperBound - 1, max(n + 1, timeline.index(at: now)))
            // Even on a slow machine, always draw the centre of a selected event.
            if let focus, n < focus && next > focus { n = focus } else { n = next }
        }
        try await Task.sleep(for: .seconds(min(1, timeline.frames[n].duration / rate)))
    }
}
