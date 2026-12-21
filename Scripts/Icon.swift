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
func tile(_ inset: CGFloat = 0) -> CGPath {
    let path = CGMutablePath()
    let r = 412 - inset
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
    func clipped(_ path: CGPath, _ draw: () -> Void) {
        c.saveGState()
        c.addPath(path)
        c.clip()
        draw()
        c.restoreGState()
    }
    func linear(_ colors: [CGColor], from: CGPoint, to: CGPoint) {
        c.drawLinearGradient(CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: nil)!,
                             start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func glow(_ hex: Int, alpha: CGFloat, x: CGFloat, y: CGFloat, radius: CGFloat) {
        let ramp = [color(hex, alpha), color(hex, alpha * 0.42), color(hex, 0)]
        let center = CGPoint(x: x, y: y)
        c.drawRadialGradient(CGGradient(colorsSpace: sRGB, colors: ramp as CFArray, locations: nil)!,
                             startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
    func shadow(_ path: CGPath, offset: CGFloat, blur: CGFloat, tint: CGColor) {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -offset * scale), blur: blur * scale, color: tint)
        c.setFillColor(color(0x164BBA))
        c.addPath(path)
        c.fillPath()
        c.restoreGState()
    }

    let outline = tile()
    shadow(outline, offset: 13, blur: 29, tint: color(0x001B50, 0.31))
    let top = CGPoint(x: 440, y: 924), bottom = CGPoint(x: 560, y: 100)
    clipped(outline) {
        linear([color(0x53DDFE), color(0x087DFF), color(0x1745DE), color(0x122EAF)],
               from: top, to: bottom)
        glow(0x77FFFC, alpha: 0.80, x: 180, y: 960, radius: 495)
        glow(0x584CFF, alpha: 0.66, x: 946, y: 332, radius: 596)
        glow(0x00CFFF, alpha: 0.70, x: 284, y: 39, radius: 358)
        // A broad, curved reflection runs across the lower part of the glass.
        let light = CGMutablePath()
        light.move(to: CGPoint(x: 58, y: 292))
        light.addCurve(to: CGPoint(x: 960, y: 650), control1: CGPoint(x: 462, y: 284),
                       control2: CGPoint(x: 767, y: 421))
        light.addLine(to: CGPoint(x: 960, y: 50))
        light.addLine(to: CGPoint(x: 58, y: 50))
        light.closeSubpath()
        clipped(light) {
            linear([color(0x84FFFF, 0.32), color(0x83DFFF, 0.08), color(0x396BFF, 0)],
                   from: CGPoint(x: 562, y: 580), to: CGPoint(x: 684, y: 252))
        }
        for (inset, width, strength) in [(4.0, 9.0, 0.66), (14.0, 14.0, 0.12)] {
            let ring = tile(inset).copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
            clipped(ring) {
                linear([color(0xFFFFFF, strength), color(0xB2F6FF, strength * 0.18),
                        color(0x5DEAFF, strength * 0.52)], from: top, to: bottom)
            }
        }
    }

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
    clipped(front) {
        linear([color(0xFFFFFF, 0.26), color(0x8CEBFF, 0.03)], from: CGPoint(x: 427, y: 598),
               to: CGPoint(x: 602, y: 329))
    }
    for path in [back as CGPath, front] {
        let stroke = path.copy(strokingWithWidth: line, lineCap: .round, lineJoin: .round, miterLimit: 2)
        shadow(stroke, offset: 9, blur: 17, tint: color(0x002180, 0.37))
        clipped(stroke) {
            linear([color(0xFFFFFF), color(0xF7FDFF), color(0xDCF4FF)],
                   from: CGPoint(x: 390, y: 642), to: CGPoint(x: 420, y: 285))
        }
    }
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
