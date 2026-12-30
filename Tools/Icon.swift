import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func ink(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: space,
        components: [CGFloat(rgb >> 16) / 255, CGFloat((rgb >> 8) & 255) / 255, CGFloat(rgb & 255) / 255, alpha])!
}
func paint(_ size: Int, _ output: String) {
    let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(size) / 1024
    ctx.scaleBy(x: k, y: k)
    let face = CGPath(
        roundedRect: CGRect(x: 101, y: 108, width: 822, height: 822), cornerWidth: 188, cornerHeight: 188,
        transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 20 * k, color: ink(0, 0.32))
    ctx.addPath(face)
    ctx.setFillColor(ink(0x121317))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(face)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: space, colors: [ink(0x404542), ink(0x171A1F), ink(0x101116)] as CFArray, locations: [0, 0.54, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 230, y: 930), end: CGPoint(x: 645, y: 108), options: [])
    func glow(_ x: CGFloat, _ y: CGFloat, _ color: Int) {
        let gradient = CGGradient(
            colorsSpace: space, colors: [ink(color, 0.22), ink(color, 0)] as CFArray, locations: [0, 1])!
        let point = CGPoint(x: x, y: y)
        ctx.drawRadialGradient(
            gradient, startCenter: point, startRadius: 0, endCenter: point, endRadius: 420, options: [])
    }
    glow(215, 740, 0x9CCB70)
    glow(810, 230, 0x8E71EF)
    ctx.addPath(face)
    ctx.setLineWidth(9)
    ctx.setStrokeColor(ink(0xfafcfb, 0.12))
    ctx.strokePath()
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    func segment(_ path: CGPath, _ width: CGFloat, _ color: CGColor) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6 * k), blur: 9 * k, color: ink(0, 0.35))
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }
    for side in [false, true] {
        let bracket = CGMutablePath()
        bracket.move(to: CGPoint(x: 410, y: 738))
        bracket.addLine(to: CGPoint(x: 299, y: 738))
        bracket.addQuadCurve(to: CGPoint(x: 260, y: 699), control: CGPoint(x: 260, y: 738))
        bracket.addLine(to: CGPoint(x: 260, y: 337))
        bracket.addQuadCurve(to: CGPoint(x: 299, y: 298), control: CGPoint(x: 260, y: 298))
        bracket.addLine(to: CGPoint(x: 351, y: 298))
        var matrix = side ? CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1024, ty: 1036) : .identity
        segment(bracket.copy(using: &matrix)!, 64, ink(side ? 0xb9a4ff : 0xc7fa70))
    }
    let slash = CGMutablePath()
    slash.move(to: CGPoint(x: 444, y: 238))
    slash.addLine(to: CGPoint(x: 580, y: 798))
    segment(slash, 57, ink(0xf0f4ef))
    let dest = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: output) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        paint(size * scale, ".build/FrameTrace.iconset/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png")
    }
}
