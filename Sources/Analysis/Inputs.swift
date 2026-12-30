import CryptoKit
import Foundation

struct ReviewError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct FileIdentity: Equatable {
    let inode: UInt64
    let device: Int32
    let byteCount: Int64
    let modifiedSeconds: Int
    let modifiedNanos: Int
    let changedSeconds: Int
    let changedNanos: Int

    init(_ url: URL) throws {
        var info = stat()
        guard url.isFileURL, stat(url.path, &info) == 0,
            (info.st_mode & S_IFMT) == S_IFREG, info.st_size > 0
        else {
            throw ReviewError("无法读取「\(url.lastPathComponent)」。请选择本机的非空视频文件。")
        }
        inode = info.st_ino
        device = info.st_dev
        byteCount = info.st_size
        modifiedSeconds = info.st_mtimespec.tv_sec
        modifiedNanos = info.st_mtimespec.tv_nsec
        changedSeconds = info.st_ctimespec.tv_sec
        changedNanos = info.st_ctimespec.tv_nsec
    }
}

struct SourceFile: Equatable {
    let url: URL
    let identity: FileIdentity
    var name: String { url.lastPathComponent }

    init(_ input: URL) throws {
        guard input.isFileURL, InputPair.isMovie(input) else {
            throw ReviewError("请选择本地 MP4、M4V 或 MOV 视频。")
        }
        url = input.resolvingSymlinksInPath().standardizedFileURL
        identity = try FileIdentity(url)
    }

    func validate() throws {
        guard try FileIdentity(url) == identity else {
            throw ReviewError("「\(name)」已被改动或替换。请重新核验，避免混用两个版本。")
        }
    }

    func hash() throws -> String {
        try validate()
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var sha = SHA256()
        while let data = try handle.read(upToCount: 2 * 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            sha.update(data: data)
        }
        try validate()
        return sha.finalize().hex
    }
}

extension Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

struct InputPair: Equatable {
    let a: SourceFile
    let b: [SourceFile]
    let target: URL
    let isFolder: Bool
    let isExample: Bool
    var title: String {
        if isExample { return "越岭" }
        return a.url.deletingPathExtension().lastPathComponent
    }

    static func isMovie(_ url: URL) -> Bool {
        ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased())
    }

    static func directory(_ url: URL) -> Bool {
        var value = ObjCBool(false)
        return url.isFileURL && FileManager.default.fileExists(atPath: url.path, isDirectory: &value) && value.boolValue
    }

    static func files(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        .filter { isMovie($0) && !directory($0) }
        .sorted {
            let a = $0.lastPathComponent
            let b = $1.lastPathComponent
            return a.compare(
                b, options: [.numeric, .caseInsensitive, .forcedOrdering],
                locale: Locale(identifier: "en_US_POSIX")) == .orderedAscending
        }
    }

    // Resolve one attempt only. Never select the newest run or match just by project ID.
    static func discover(_ item: URL) -> (URL, URL)? {
        guard item.isFileURL else { return nil }
        let input = item.standardizedFileURL
        let direct = directory(input) ? input : input.deletingLastPathComponent()
        var candidates = [(URL, URL)]()
        func add(_ master: URL, _ segments: URL) {
            guard master.lastPathComponent.lowercased() == "merged.mp4",
                FileManager.default.fileExists(atPath: master.path), directory(segments),
                let children = try? files(in: segments), !children.isEmpty
            else { return }
            candidates.append((master, segments))
        }
        if !directory(input), input.lastPathComponent.lowercased() != "merged.mp4" { return nil }
        let master = direct.appendingPathComponent("merged.mp4")
        let parent = direct.deletingLastPathComponent()
        add(master, direct.appendingPathComponent("segments"))
        if parent.lastPathComponent == "merged" {
            let root = parent.deletingLastPathComponent()
            add(master, root.appendingPathComponent("segments/\(direct.lastPathComponent)"))
        }
        if parent.lastPathComponent == "segments" {
            let root = parent.deletingLastPathComponent()
            add(root.appendingPathComponent("merged/\(direct.lastPathComponent)/merged.mp4"), direct)
        }
        if direct.lastPathComponent == "segments" {
            add(parent.appendingPathComponent("merged.mp4"), direct)
        }
        if directory(input) {
            let merged = direct.appendingPathComponent("merged")
            let segments = direct.appendingPathComponent("segments")
            add(merged.appendingPathComponent("merged.mp4"), segments)
            if let attempts = try? FileManager.default.contentsOfDirectory(
                at: merged, includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles])
            {
                for attempt in attempts where directory(attempt) {
                    add(
                        attempt.appendingPathComponent("merged.mp4"),
                        segments.appendingPathComponent(attempt.lastPathComponent))
                }
            }
        }
        return candidates.count == 1 ? candidates.first : nil
    }

    init(_ reference: URL, _ candidate: URL, example: Bool = false) throws {
        a = try SourceFile(reference)
        guard candidate.isFileURL else { throw ReviewError("请使用本地文件或切片目录。") }
        target = candidate.resolvingSymlinksInPath().standardizedFileURL
        isFolder = Self.directory(target)
        isExample = example
        let list = isFolder ? try Self.files(in: target) : [target]
        guard !list.isEmpty else { throw ReviewError("目录中没有可读取的切片。请直接选择放置视频的那一层目录。") }
        b = try list.map(SourceFile.init)
        if isFolder && b.contains(where: { $0.identity == a.identity }) {
            throw ReviewError("切片目录中包含基准片。请只选择交付切片所在的目录。")
        }
    }

    func validate() throws {
        let snapshot = try InputPair(a.url, target, example: isExample)
        guard self == snapshot else {
            throw ReviewError("基准片、对照片或切片清单有变动。请重新核验。")
        }
    }

    var numbering: [(Int, String)] {
        guard isFolder else { return [] }
        let numbers = b.compactMap { Int($0.url.deletingPathExtension().lastPathComponent) }
        guard numbers.count == b.count else { return [] }
        return numbers.indices.dropFirst().compactMap { i in
            let prev = numbers[i - 1]
            let n = numbers[i]
            if prev == n { return (i, "切片编号重复 · \(n)") }
            if prev < Int.max, n > prev + 1 { return (i, "切片编号不连续 · \(prev) → \(n)") }
            return nil
        }
    }
}

func clockText(_ seconds: Double, full: Bool = false) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < 1e11 else { return "—" }
    let ms = Int((seconds * 1000).rounded())
    if full || ms >= 3_600_000 {
        return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
    return String(format: "%02d:%02d.%03d", ms / 60_000, ms / 1000 % 60, ms % 1000)
}

func fixed(_ value: Double, _ digits: Int = 2) -> String {
    String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), digits, value)
}

func formatSize(_ bytes: Int64) -> String {
    let mb = Double(bytes) / 1_048_576
    return mb < 1024 ? "\(fixed(mb, 1)) MiB" : "\(fixed(mb/1024)) GiB"
}
