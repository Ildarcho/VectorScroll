import AppKit
import ImageIO
import UniformTypeIdentifiers

// Draw in a 1024-unit square, with a little extra weight at small sizes.
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: Int, alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: channels + [alpha])!
}

func ramp(_ colors: CGColor...) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
}

func tile(inset: CGFloat) -> CGPath {
    let path = CGMutablePath()
    // Sample one continuous superellipse. The cardinal points are exact.
    for i in 0..<512 {
        let angle = CGFloat(i) * .pi / 256
        let x = cos(angle), y = sin(angle)
        let radius = (512 - inset) / pow(pow(abs(x), 5) + pow(abs(y), 5), 1 / 5.0)
        let point = CGPoint(x: 512 + radius * x, y: 512 + radius * y)
        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.closeSubpath()
    return path
}

func render(_ pixels: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    let small = pixels <= 32
    ctx.scaleBy(x: scale, y: scale)

    func shadow(_ offset: CGFloat, _ blur: CGFloat, _ opacity: CGFloat) {
        ctx.setShadow(offset: CGSize(width: 0, height: -offset * scale),
                      blur: blur * scale, color: color(0x02072D, alpha: opacity))
    }

    func glow(_ rgb: Int, _ opacity: CGFloat, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
        let center = CGPoint(x: x, y: y)
        let light = ramp(color(rgb, alpha: opacity), color(rgb, alpha: 0))
        ctx.drawRadialGradient(light, startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
    }

    let outline = tile(inset: small ? 86 : 100)
    ctx.saveGState()
    shadow(15, 25, 0.30)
    ctx.addPath(outline)
    ctx.setFillColor(color(0x131845))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(outline)
    ctx.clip()
    let indigo = ramp(color(0x4646AB), color(0x232E77), color(0x101539))
    ctx.drawLinearGradient(indigo, start: CGPoint(x: 260, y: 940),
                           end: CGPoint(x: 730, y: 110), options: [.drawsBeforeStartLocation,
                                                                  .drawsAfterEndLocation])
    glow(0x6CBFFF, 0.32, 180, 875, 570)
    glow(0x765BFF, 0.38, 915, 190, 440)
    glow(0x33FFD6, 0.16, 512, 512, 278)
    ctx.addPath(outline)
    ctx.setLineWidth(13)
    ctx.setStrokeColor(color(0xBADFFF, alpha: 0.18))
    ctx.strokePath()
    ctx.restoreGState()

    // The white chevrons share a centerline with the stationary pointer.
    ctx.saveGState()
    shadow(10, 16, 0.38)
    ctx.setStrokeColor(color(0xFCFDFF))
    ctx.setLineWidth(small ? 88 : 76)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    for sign: CGFloat in [-1, 1] {
        let y = 512 + sign * (small ? 158 : 150)
        ctx.move(to: CGPoint(x: 350, y: y))
        ctx.addLine(to: CGPoint(x: 512, y: 512 + sign * 276))
        ctx.addLine(to: CGPoint(x: 674, y: y))
        ctx.strokePath()
    }
    ctx.restoreGState()

    let radius: CGFloat = small ? 96 : 90
    let dot = CGRect(x: 512 - radius, y: 512 - radius, width: radius * 2, height: radius * 2)
    ctx.saveGState()
    shadow(9, 15, 0.35)
    ctx.setFillColor(color(0x5CFFDB))
    ctx.fillEllipse(in: dot)
    ctx.restoreGState()
    ctx.addEllipse(in: dot)
    ctx.clip()
    let mint = ramp(color(0xA8FFEA), color(0x56FFDA), color(0x24DDC9))
    ctx.drawLinearGradient(mint, start: CGPoint(x: 492, y: 600),
                           end: CGPoint(x: 532, y: 424), options: [])
    return ctx.makeImage()!
}

let target = URL(fileURLWithPath: "VectorScroll.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        let url = target.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        let type = UTType.png.identifier as CFString
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, render(size * scale), nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
}
