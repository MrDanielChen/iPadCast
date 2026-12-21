import AppKit
let output = URL(fileURLWithPath: ".build/iPadCast.iconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let factor = CGFloat(size)/1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
        }
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
            NSColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: 1)
        }
        let tile = rect(99, 99, 826, 826, 189)
        NSGradient(starting: rgb(28,78,96), ending: rgb(5,17,40))!.draw(in: tile, angle: -65)
        let pad = rect(207, 327, 610, 415, 67)
        NSGradient(starting: rgb(131,255,220), ending: rgb(35,178,217))!.draw(in: pad, angle: -68)
        rgb(11,39,59).setFill()
        rect(248, 368, 528, 333, 33).fill()
        let triangle = NSBezierPath()
        triangle.move(to: NSPoint(x: 512, y: 478))
        triangle.line(to: NSPoint(x: 339,y: 277))
        triangle.line(to: NSPoint(x: 685,y: 277))
        triangle.close()
        triangle.lineJoinStyle = .round
        triangle.lineWidth = 84
        rgb(10,33,51).setStroke()
        triangle.stroke()
        NSColor.white.set()
        triangle.lineWidth = 20
        triangle.stroke()
        triangle.fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
    }
}
