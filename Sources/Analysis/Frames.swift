import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum DisplayMode: String, CaseIterable {
    case wipe = "划屏"
    case side = "并排"
    case difference = "差值"
    case heat = "累积"
    var icon: String {
        switch self {
        case .wipe: return "rectangle.lefthalf.filled"
        case .side: return "rectangle.split.2x1"
        case .difference: return "circle.lefthalf.filled.inverse"
        case .heat: return "square.3.layers.3d"
        }
    }
    var description: String {
        switch self {
        case .wipe: return "拖动分割线，同一位置左右对照"
        case .side: return "完整并排查看 A 与 B"
        case .difference: return "两幅预览的 RGB 绝对差放大 6 倍"
        case .heat: return "全片同序帧亮度差均值，突出固定水印和持续差异"
        }
    }
}

struct DisplayFrames {
    let leftIndex: Int
    let rightIndex: Int
    let a: CGImage?
    let b: CGImage?
    let difference: CGImage?
    let alignedScore: Double?
}

private let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
private let imageContext = CIContext(options: [
    .cacheIntermediates: false, .workingColorSpace: rgb, .outputColorSpace: rgb,
])

private func upright(_ image: CIImage, transform: CGAffineTransform) -> CIImage {
    // Track transforms are expressed with a top-left origin. Core Image uses bottom-left.
    let rotation = CGAffineTransform(a: transform.a, b: -transform.b, c: -transform.c, d: transform.d, tx: 0, ty: 0)
    let result = image.transformed(by: rotation)
    return result.transformed(by: CGAffineTransform(translationX: -result.extent.minX, y: -result.extent.minY))
}

private func render(_ image: CIImage, maxSize: Int = 0) throws -> CGImage {
    var source = image
    if maxSize > 0 {
        let scale = min(1, CGFloat(maxSize) / max(image.extent.width, image.extent.height))
        if scale < 1 { source = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
    }
    guard let output = imageContext.createCGImage(source, from: source.extent.integral, format: .RGBA8, colorSpace: rgb)
    else {
        throw ReviewError("无法生成当前帧的预览。")
    }
    return output
}

func jpeg(_ image: CGImage, quality: Double = 0.88) throws -> Data {
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
        throw ReviewError("无法初始化 JPEG 导出。")
    }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw ReviewError("无法保存 JPEG 画面。") }
    return data as Data
}

// A sequential reader makes playback cheap. Arbitrary seeks are checked against
// the exact PTS from the scan, including at segment boundaries and for VFR.
final class FrameCursor {
    private let series: Series
    private let maxSize: Int
    private var stream: SampleStream?
    private var current = -1
    private var image: CGImage?
    private(set) var pixelBuffer: CVPixelBuffer?

    init(_ series: Series, maxSize: Int = 0) {
        self.series = series
        self.maxSize = maxSize
    }

    func currentSSIM(comparedTo other: FrameCursor) -> Double? {
        guard let a = pixelBuffer, let b = other.pixelBuffer else { return nil }
        let measurement = ft_compare(a, b, nil)
        return measurement.comparable ? measurement.ssim : nil
    }

    func frame(_ index: Int) throws -> CGImage? {
        guard series.frames.indices.contains(index) else { return nil }
        let stamp = series.frames[index]
        let file = series.parts[stamp.part].media
        try file.source.validate()
        if current == index, let image { return image }
        let sequential =
            current >= 0 && current < index && index - current <= 12 && series.frames[current].part == stamp.part
        if !sequential || stream == nil {
            stream = try SampleStream(video: file, from: stamp.rawTime)
        }
        // Invalidate the sequential position before consuming a sample. A cancelled
        // seek must never leave a mismatched image cached under the previous index.
        current = -1
        image = nil
        pixelBuffer = nil
        while let sample = try stream?.next() {
            try Task.checkCancellation()
            let actual = CMSampleBufferGetPresentationTimeStamp(sample)
            let error = CMTimeSubtract(actual, stamp.rawTime).seconds
            if error < -0.000_01 { continue }
            guard abs(error) <= 0.000_01, let pixel = CMSampleBufferGetImageBuffer(sample) else { break }
            let ci = upright(CIImage(cvPixelBuffer: pixel), transform: file.transform)
            let rendered = try render(ci, maxSize: maxSize)
            current = index
            image = rendered
            pixelBuffer = pixel
            return rendered
        }
        stream = nil
        throw ReviewError("无法精确定位「\(file.source.name)」第 \(index+1) 帧。")
    }
}

func differenceImage(_ x: CGImage, _ y: CGImage) throws -> CGImage? {
    guard x.width == y.width, x.height == y.height else { return nil }
    let delta = CIImage(cgImage: x).applyingFilter(
        "CIDifferenceBlendMode",
        parameters: [kCIInputBackgroundImageKey: CIImage(cgImage: y)])
    return try render(
        delta.applyingFilter(
            "CIColorMatrix",
            parameters: [
                "inputRVector": CIVector(x: 6, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 6, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 6, w: 0),
            ]))
}

func heatImage(_ scan: Scan) throws -> CGImage? {
    guard !scan.heat.isEmpty else { return nil }
    let w = scan.heatWidth
    let h = scan.heat.count / w
    let values = scan.heat.sorted()
    let limit = max(1.5, values[Int(Double(values.count - 1) * 0.995)])
    let palette: [[Float]] = [
        [8, 12, 22], [32, 40, 85], [109, 55, 145], [230, 77, 78], [255, 179, 58], [255, 249, 179],
    ]
    var bytes = [UInt8](repeating: 255, count: w * h * 4)
    for (i, value) in scan.heat.enumerated() {
        let p = max(0, min(1, value / limit)) * 5
        let k = min(4, Int(p))
        let mix = p - Float(k)
        for c in 0..<3 {
            bytes[4 * i + c] = UInt8(clamping: Int(palette[k][c] * (1 - mix) + palette[k + 1][c] * mix))
        }
    }
    let image = CIImage(
        bitmapData: Data(bytes), bytesPerRow: w * 4, size: CGSize(width: w, height: h),
        format: .RGBA8, colorSpace: rgb)
    return try render(upright(image, transform: scan.a.first.transform))
}

actor Viewer {
    private let left: FrameCursor
    private let right: FrameCursor
    private let scan: Scan
    private var map: CGImage?

    init(_ scan: Scan) {
        self.scan = scan
        left = FrameCursor(scan.a)
        right = FrameCursor(scan.b)
    }

    func fetch(_ index: Int, correction: Int, mode: DisplayMode) throws -> DisplayFrames {
        try Task.checkCancellation()
        return try autoreleasepool {
            let a = try left.frame(index + correction)
            let b = try right.frame(index)
            var extra: CGImage?
            if mode == .difference, let a, let b { extra = try differenceImage(a, b) }
            if mode == .heat {
                if map == nil { map = try heatImage(scan) }
                extra = map
            }
            let aligned = correction != 0 && a != nil && b != nil ? left.currentSSIM(comparedTo: right) : nil
            return DisplayFrames(
                leftIndex: index + correction, rightIndex: index, a: a, b: b, difference: extra, alignedScore: aligned)
        }
    }
}

func thumbnails(_ series: Series, count: Int = 16) async throws -> [CGImage] {
    let generator = AVAssetImageGenerator(asset: series.first.asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 190, height: 120)
    let step = series.duration / Double(count)
    let tolerance = CMTime(seconds: min(1, step * 0.45), preferredTimescale: 600)
    generator.requestedTimeToleranceBefore = tolerance
    generator.requestedTimeToleranceAfter = tolerance
    var images = [CGImage]()
    for i in 0..<count {
        try Task.checkCancellation()
        let index = series.index(at: (Double(i) + 0.5) * step)
        let (image, _) = try await generator.image(at: series.frames[index].rawTime)
        images.append(image)
    }
    return images
}
