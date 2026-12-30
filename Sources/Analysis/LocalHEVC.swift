import AVFoundation
import UniformTypeIdentifiers

// Some macOS releases accept hvc1 but reject an otherwise identical hev1 sample
// entry. Present a read-only, byte-range view with just the type field changed.
// Never search/replace compressed media, write a proxy, or change the input.
final class LocalHEVC: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    private let file: SourceFile
    private let offsets: [Int64]
    private let queue = DispatchQueue(label: "local.think.FrameTrace.hevc")

    init(_ file: SourceFile) throws {
        self.file = file
        let handle = try FileHandle(forReadingFrom: file.url)
        defer { try? handle.close() }
        let table = MovieBoxes(file: handle)
        offsets = try table.sampleEntryOffsets(end: file.identity.byteCount)
        guard !offsets.isEmpty else {
            throw ReviewError("该 hev1 文件缺少可独立读取的 HEVC 参数集。请使用含完整参数集的 hvc1 版本。")
        }
    }

    func asset() -> AVURLAsset {
        let url = URL(string: "frametrace-local://media/\(UUID().uuidString).\(file.url.pathExtension.lowercased())")!
        let view = AVURLAsset(
            url: url,
            options: [
                AVURLAssetPreferPreciseDurationAndTimingKey: true,
                AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
            ])
        view.resourceLoader.setDelegate(self, queue: queue)
        return view
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard request.request.url?.scheme == "frametrace-local" else { return false }
        do {
            let length = file.identity.byteCount
            if let info = request.contentInformationRequest {
                info.contentType =
                    file.url.pathExtension.lowercased() == "mov"
                    ? UTType.quickTimeMovie.identifier : UTType.mpeg4Movie.identifier
                info.contentLength = length
                info.isByteRangeAccessSupported = true
            }
            if let data = request.dataRequest {
                try file.validate()
                let handle = try FileHandle(forReadingFrom: file.url)
                defer { try? handle.close() }
                var pos = max(data.requestedOffset, data.currentOffset)
                guard pos >= 0 && pos <= length else { throw ReviewError("HEVC 读取位置无效。") }
                let count =
                    data.requestsAllDataToEndOfResource ? length - pos : min(length - pos, Int64(data.requestedLength))
                let end = pos + count
                try handle.seek(toOffset: UInt64(pos))
                let tag = Array("hvc1".utf8)
                while pos < end && !request.isCancelled {
                    guard var chunk = try handle.read(upToCount: Int(min(262144, end - pos))), !chunk.isEmpty else {
                        throw ReviewError("HEVC 文件未读完。")
                    }
                    let next = pos + Int64(chunk.count)
                    for location in offsets where location < next && location + 4 > pos {
                        for i in max(location, pos)..<min(location + 4, next) {
                            chunk[Int(i - pos)] = tag[Int(i - location)]
                        }
                    }
                    data.respond(with: chunk)
                    pos = next
                }
            }
            if !request.isCancelled { request.finishLoading() }
        } catch { request.finishLoading(with: error) }
        return true
    }
}

private struct MovieBoxes {
    let file: FileHandle

    private func read(_ pos: Int64, _ count: Int) throws -> [UInt8] {
        try file.seek(toOffset: UInt64(pos))
        guard let bytes = try file.read(upToCount: count), bytes.count == count else {
            throw ReviewError("MP4 文件的结构不完整。")
        }
        return Array(bytes)
    }

    private func boxes(_ range: Range<Int64>, _ type: String) throws -> [Range<Int64>] {
        var pos = range.lowerBound
        var found = [Range<Int64>]()
        while range.upperBound - pos >= 8 {
            try Task.checkCancellation()
            let header = try read(pos, 8)
            var size = header.prefix(4).reduce(Int64(0)) { $0 * 256 + Int64($1) }
            var headerSize: Int64 = 8
            if size == 0 {
                size = range.upperBound - pos
            } else if size == 1 {
                guard range.upperBound - pos >= 16 else { break }
                let wide = try read(pos + 8, 8).reduce(UInt64(0)) { $0 * 256 + UInt64($1) }
                guard wide <= UInt64(Int64.max) else { break }
                size = Int64(wide)
                headerSize = 16
            }
            guard size >= headerSize, size <= range.upperBound - pos else { break }
            if header.suffix(4).elementsEqual(type.utf8) {
                if type == "hev1" && headerSize != 8 { throw ReviewError("不支持扩展长度的 hev1 描述。") }
                found.append((pos + headerSize)..<(pos + size))
            }
            pos += size
        }
        return found
    }

    func sampleEntryOffsets(end: Int64) throws -> [Int64] {
        var containers = [Int64(0)..<end]
        for type in ["moov", "trak", "mdia", "minf", "stbl", "stsd"] {
            containers = try containers.flatMap { try boxes($0, type) }
        }
        var offsets = [Int64]()
        for table in containers where table.count > 8 {
            for entry in try boxes((table.lowerBound + 8)..<table.upperBound, "hev1") where entry.count > 78 {
                let extensions = (entry.lowerBound + 78)..<entry.upperBound
                for info in try boxes(extensions, "hvcC") where info.count >= 23 {
                    if try hasParameterSets(info) {
                        offsets.append(entry.lowerBound - 4)
                        break
                    }
                }
            }
        }
        return offsets
    }

    private func hasParameterSets(_ range: Range<Int64>) throws -> Bool {
        let header = try read(range.lowerBound, 23)
        guard header[0] == 1 else { return false }
        var types = Set<UInt8>()
        var p = range.lowerBound + 23
        for _ in 0..<Int(header[22]) {
            guard p + 3 <= range.upperBound else { return false }
            let item = try read(p, 3)
            p += 3
            let count = Int(item[1]) * 256 + Int(item[2])
            for _ in 0..<count {
                guard p + 2 <= range.upperBound else { return false }
                let size = try read(p, 2)
                let length = Int64(size[0]) * 256 + Int64(size[1])
                guard length > 0, length <= range.upperBound - p - 2 else { return false }
                types.insert(item[0] & 63)
                p += 2 + length
            }
        }
        return types.isSuperset(of: [32, 33, 34])
    }
}
