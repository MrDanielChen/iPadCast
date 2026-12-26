import AppKit

// All artwork is drawn in a 1024 pt, bottom-up coordinate system. Leave the
// standard macOS optical inset around the tile, including room for its shadow.
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let rgb = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: sRGB, components: rgb + [alpha])!
}

func bitmap(_ pixels: Int) -> CGContext {
    CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
              space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

// Two cubic segments per quarter ease the corners into the straight sides.
func tile() -> CGPath {
    let path = CGMutablePath()
    let r: CGFloat = 412
    path.move(to: CGPoint(x: 512 + r, y: 512))
    for i in 0..<4 {
        let transform = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: .pi / 2 * CGFloat(i)).scaledBy(x: r, y: r)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(transform) }
        path.addLine(to: point(1, 0.397))
        path.addCurve(to: point(0.87, 0.87), control1: point(1, 0.638), control2: point(0.988, 0.752))
        path.addCurve(to: point(0.397, 1), control1: point(0.752, 0.988), control2: point(0.638, 1))
        path.addLine(to: point(0, 1))
    }
    path.closeSubpath()
    return path
}

func artwork(_ size: Int) -> CGImage {
    let pixels = max(128, size)
    let c = bitmap(pixels)
    let scale = CGFloat(pixels) / 1024
    c.scaleBy(x: scale, y: scale)
    // A single blue tile and neutral contact shadow keep the glyph clear
    // against both light and dark Dock backgrounds.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 22 * scale,
                color: color(0x000000, 0.22))
    c.setFillColor(color(0x1167DF))
    c.addPath(tile())
    c.fillPath()
    c.restoreGState()

    // Interrupt the back outline at the overlap. The gap keeps both screens
    // distinct even at 16 px, without introducing a second symbol or a badge.
    let smallGlyph = size <= 32
    let line: CGFloat = smallGlyph ? 55 : 46
    let radius: CGFloat = smallGlyph ? 48 : 56
    let gap: CGFloat = smallGlyph ? 92 : 74
    let back = CGMutablePath()
    back.move(to: CGPoint(x: 387 - gap, y: 443))
    back.addArc(tangent1End: CGPoint(x: 241, y: 443), tangent2End: CGPoint(x: 241, y: 723), radius: radius)
    back.addArc(tangent1End: CGPoint(x: 241, y: 723), tangent2End: CGPoint(x: 637, y: 723), radius: radius)
    back.addArc(tangent1End: CGPoint(x: 637, y: 723), tangent2End: CGPoint(x: 637, y: 443), radius: radius)
    back.addLine(to: CGPoint(x: 637, y: 581 + gap))
    let front = CGPath(roundedRect: CGRect(x: 387, y: 301, width: 396, height: 280),
                       cornerWidth: radius, cornerHeight: radius, transform: nil)
    c.setFillColor(color(0x3985F0))
    c.addPath(front)
    c.fillPath()
    c.setStrokeColor(color(0xFFFFFF))
    c.setLineWidth(line)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    c.addPath(back)
    c.addPath(front)
    c.strokePath()

    let image = c.makeImage()!
    guard size != pixels else { return image }
    let small = bitmap(size)
    small.interpolationQuality = .high
    small.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return small.makeImage()!
}

let output = URL(fileURLWithPath: ".build/iPadCast.iconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let image = NSBitmapImageRep(cgImage: artwork(points * scale))
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(points)x\(points)\(suffix).png"
        try image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
    }
}
