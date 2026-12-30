import AVFoundation
import Accelerate
import CryptoKit

func localAsset(_ url: URL) -> AVURLAsset {
    AVURLAsset(
        url: url,
        options: [
            AVURLAssetPreferPreciseDurationAndTimingKey: true,
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
        ])
}

private func codecName(_ subtype: FourCharCode) -> String {
    switch subtype {
    case kCMVideoCodecType_H264: return "H.264"
    case kCMVideoCodecType_HEVC, 0x6865_7631: return "HEVC"
    case kAudioFormatMPEG4AAC: return "AAC"
    case kAudioFormatLinearPCM: return "PCM"
    default:
        let bytes: [UInt8] = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: subtype >> $0) }
        return bytes.allSatisfy { (32...126).contains($0) } ? String(decoding: bytes, as: UTF8.self) : String(subtype)
    }
}

struct MediaFile {
    let source: SourceFile
    let asset: AVURLAsset
    let video: AVAssetTrack
    let localHEVC: LocalHEVC?
    let videoEdits: [CMTimeRange]
    let audioStart: CMTime?
    let audioEnd: Double?
    let audio: AVAssetTrack?
    let videoTracks: Int
    let audioTracks: Int
    let codec: String
    let colorInfo: String
    let transform: CGAffineTransform
    let size: CGSize
    let nominalFPS: Double
    let expectedSeconds: Double
    let audioCodec: String
    let sampleRate: Double
    let channels: Int
    let sha256: String

    var width: Int { Int(abs(size.applying(transform).width).rounded()) }
    var height: Int { Int(abs(size.applying(transform).height).rounded()) }
    var resolution: String { "\(width) × \(height)" }

    private static func preferred(_ tracks: [AVAssetTrack]) async throws -> AVAssetTrack? {
        for track in tracks where try await track.load(.isEnabled) { return track }
        return tracks.first
    }

    static func read(_ source: SourceFile, using bridge: LocalHEVC? = nil) async throws -> Self {
        try Task.checkCancellation()
        let asset = bridge?.asset() ?? localAsset(source.url)
        let videos = try await asset.loadTracks(withMediaType: .video)
        let audios = try await asset.loadTracks(withMediaType: .audio)
        guard let track = try await preferred(videos), let format = try await track.load(.formatDescriptions).first
        else {
            throw ReviewError("「\(source.name)」没有 macOS 可读取的视频轨。")
        }
        if bridge == nil && CMFormatDescriptionGetMediaSubType(format) == 0x6865_7631,
            try await !track.load(.isDecodable)
        {
            return try await read(source, using: LocalHEVC(source))
        }
        let edits = try await track.load(.segments).filter { !$0.isEmpty }.map { $0.timeMapping.target }
        let (size, transform, fps, range) = try await track.load(
            .naturalSize, .preferredTransform, .nominalFrameRate, .timeRange)
        guard size.width > 0, size.height > 0, range.duration.seconds.isFinite, range.duration.seconds > 0 else {
            throw ReviewError("「\(source.name)」的画面尺寸或时间范围无效。")
        }
        let audio = try await preferred(audios)
        let audioEdits = try await audio?.load(.segments).filter { !$0.isEmpty }.map { $0.timeMapping.target }
        let audioStart = audioEdits?.first?.start
        let audioEnd = audioEdits?.last?.end.seconds
        let audioFormat = try await audio?.load(.formatDescriptions).first
        let asbd = audioFormat.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
        let tags = [
            kCMFormatDescriptionExtension_ColorPrimaries,
            kCMFormatDescriptionExtension_TransferFunction,
            kCMFormatDescriptionExtension_YCbCrMatrix,
        ].map { key in
            CMFormatDescriptionGetExtension(format, extensionKey: key) as? String ?? "—"
        }
        let full =
            CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_FullRangeVideo) as? Bool
            ?? false
        let color = tags.joined(separator: " / ") + (full ? " · Full" : " · Video")
        return MediaFile(
            source: source, asset: asset, video: track, localHEVC: bridge, videoEdits: edits.isEmpty ? [range] : edits,
            audioStart: audioStart, audioEnd: audioEnd?.isFinite == true ? audioEnd : nil,
            audio: audio, videoTracks: videos.count, audioTracks: audios.count,
            codec: bridge == nil ? codecName(CMFormatDescriptionGetMediaSubType(format)) : "HEVC · hev1",
            colorInfo: color,
            transform: transform, size: size, nominalFPS: Double(fps), expectedSeconds: range.duration.seconds,
            audioCodec: audioFormat.map { codecName(CMFormatDescriptionGetMediaSubType($0)) } ?? "无音轨",
            sampleRate: asbd?.mSampleRate ?? 0, channels: Int(asbd?.mChannelsPerFrame ?? 0), sha256: try source.hash())
    }
}

final class SampleStream {
    let reader: AVAssetReader
    let output: AVAssetReaderTrackOutput
    let name: String
    private var done = false

    init(_ media: MediaFile, track: AVAssetTrack, settings: [String: Any]?, from: CMTime? = nil) throws {
        reader = try AVAssetReader(asset: media.asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        name = media.source.name
        guard reader.canAdd(output) else { throw ReviewError("「\(name)」无法启用所选解码器。") }
        reader.add(output)
        if let from, from > .zero {
            reader.timeRange = CMTimeRange(start: from, duration: .positiveInfinity)
        }
        guard reader.startReading() else {
            throw ReviewError("无法解码「\(name)」。\(reader.error?.localizedDescription ?? "")")
        }
    }

    convenience init(video media: MediaFile, from: CMTime? = nil) throws {
        try self.init(
            media, track: media.video,
            settings: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ], from: from ?? media.videoEdits.first?.start)
    }

    func next() throws -> CMSampleBuffer? {
        if done { return nil }
        while let sample = output.copyNextSampleBuffer() {
            if CMSampleBufferGetNumSamples(sample) > 0 { return sample }
        }
        done = true
        guard reader.status == .completed else {
            throw ReviewError("「\(name)」解码中断。\(reader.error?.localizedDescription ?? "未能读完媒体轨。")")
        }
        return nil
    }

    deinit { if !done { reader.cancelReading() } }
}

struct AudioInfo {
    var start: Double = 0
    var end: Double = 0
    var samples: Int = 0
    var packets: Int = 0
    var packetSHA = ""
    var wave = [Float]()  // RMS by 10 ms in the decoded stream
    var gaps = [(time: Double, delta: Double)]()

    static func read(_ file: MediaFile, combined: inout SHA256) throws -> Self? {
        guard let track = file.audio else { return nil }
        var info = Self()
        let raw = try SampleStream(file, track: track, settings: nil)
        var hasher = SHA256()
        while let sample = try raw.next() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(sample) else {
                throw ReviewError("「\(file.source.name)」无法读取完整的音频包。")
            }
            let size = CMBlockBufferGetDataLength(block)
            var bytes = Data(count: size)
            let code = bytes.withUnsafeMutableBytes { buffer -> OSStatus in
                guard let base = buffer.baseAddress else { return kCMBlockBufferBadLengthParameterErr }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: size, destination: base)
            }
            guard code == noErr else { throw ReviewError("「\(file.source.name)」音频包读取失败。") }
            info.packets += CMSampleBufferGetNumSamples(sample)
            hasher.update(data: bytes)
            combined.update(data: bytes)
        }
        info.packetSHA = hasher.finalize().hex
        let decoded = try SampleStream(
            file, track: track,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
            ], from: file.audioStart)
        var squareSum: Float = 0
        var pending = 0
        var scratch = [Float]()
        while let sample = try decoded.next() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(sample),
                let fmt = CMSampleBufferGetFormatDescription(sample),
                let spec = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee,
                spec.mSampleRate > 0, spec.mChannelsPerFrame > 0
            else {
                throw ReviewError("「\(file.source.name)」的解码音频格式无效。")
            }
            let frames = CMSampleBufferGetNumSamples(sample)
            let channels = Int(spec.mChannelsPerFrame)
            let floats = frames * channels
            let start = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard start.isFinite, floats * 4 <= CMBlockBufferGetDataLength(block) else {
                throw ReviewError("「\(file.source.name)」的音频采样不完整。")
            }
            if info.samples == 0 {
                info.start = start
            } else if abs(info.end - start) > 0.002 {
                info.gaps.append((start, start - info.end))
            }
            info.samples += frames
            info.end = start + Double(frames) / spec.mSampleRate
            if scratch.count < floats { scratch = [Float](repeating: 0, count: floats) }
            let status = scratch.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: floats * 4, destination: $0.baseAddress!)
            }
            guard status == noErr else { throw ReviewError("「\(file.source.name)」无法读取 PCM 采样。") }
            let bin = max(1, Int((spec.mSampleRate / 100).rounded()) * channels)
            scratch.withUnsafeBufferPointer { buffer in
                var offset = 0
                while offset < floats {
                    let n = min(floats - offset, bin - pending)
                    var sum: Float = 0
                    vDSP_svesq(buffer.baseAddress! + offset, 1, &sum, vDSP_Length(n))
                    squareSum += sum
                    pending += n
                    offset += n
                    if pending == bin {
                        info.wave.append(sqrt(squareSum / Float(bin)))
                        pending = 0
                        squareSum = 0
                    }
                }
            }
        }
        if pending > 0 { info.wave.append(sqrt(squareSum / Float(pending))) }
        guard info.samples > 0 else { throw ReviewError("「\(file.source.name)」声明了音频轨，但无法解出采样。") }
        return info
    }
}
