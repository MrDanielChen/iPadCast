// swift Scripts/ColorChart.swift /path/to/chart.png
// Generate exact, tagged sRGB test values for the sender, independent of the
// live test card in the receiver. Pixel coordinates use a top-left origin.
import Foundation
import CoreGraphics
import CoreText
import ImageIO

let w = 2560, h = 1440
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ rgb: Int) -> CGColor {
    CGColor(colorSpace: space, components: [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 } + [1])!
}
func rect(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ rgb: Int) {
    ctx.setFillColor(color(rgb))
    ctx.fill(CGRect(x: x, y: h - y - height, width: width, height: height))
}
let white = 0xffffff, ink = 0x171717, soft = 0xc4c4c4
func label(_ s: String, _ x: Int, _ baseline: Int, _ size: Int = 24, _ rgb: Int = soft,
           _ font: String = "Menlo-Regular", _ align: CGFloat = 0) {
    let attr: [NSAttributedString.Key: Any] = [
        .init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, CGFloat(size), nil),
        .init(kCTForegroundColorAttributeName as String): color(rgb)
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string:s, attributes:attr))
    let length = CTLineGetTypographicBounds(line, nil, nil, nil)
    ctx.textPosition = CGPoint(x: CGFloat(x) - align * length, y: CGFloat(h - baseline))
    CTLineDraw(line, ctx)
}
rect(0, 0, w, h, white)
rect(4, 4, w-8, h-8, ink)
label("iPadCast", 80, 95, 58, white, "HelveticaNeue-Bold")
label("Colour reference", 390, 94, 44, soft, "HelveticaNeue")
label("sRGB    /    2560 × 1440    /    01", 2480, 90, 28, white, "Menlo-Regular", 1)
rect(80, 134, 2400, 2, 0x606060)
let rows = [
    [0xff0000,0x00ff00,0x0000ff,0x00ffff,0xff00ff,0xffff00,0xffffff,0x000000],
    [0xce4444,0xe88528,0xe7c740,0x379656,0x289d9c,0x0070c0,0x6155ad,0xb8468e],
    [0x1b2c26,0xb8c1af,0x20305a,0x44758f,0x825640,0xe0ac90,0xf1dec8,0xf6f4ee]
]
for (row, colors) in rows.enumerated() {
    let y = 172 + 240*row
    for (col, rgb) in colors.enumerated() {
        let x = 80 + col*300
        rect(x, y, 286, 178, rgb)
        label(String(format:"%c%d   #%06X",65+row,col+1,rgb), x, y+211)
    }
}
label("Neutral scale", 80, 931, 30, white, "HelveticaNeue-Medium")
label("8-bit RGB",2480,930,23,soft,"Menlo-Regular",1)
let levels = [0,4,8,16,24,32,48,64,80,96,112,128,144,160,176,192,208,224,235,240,248,252,254,255]
for (i, value) in levels.enumerated() {
    let x = 80 + i*100
    rect(x,956,100,120,value*0x010101)
    label(String(value),x+50,1113,23,soft,"Menlo-Regular",0.5)
}
for i in 0...255 { rect(80+9*i,1141,9,50,i*0x010101) }
rect(2384,1141,96,50,white)
for (i,n) in [1,2,3,4].enumerated() {
    let x = 80+600*i
    rect(x,1225,580,110,white)
    for j in 0..<3 {
        rect(x+18,1245+j*30,258,n,0x0070c0)
        rect(x+304,1245+j*30,258,n,0)
    }
    label("\(n) px",x,1378,25,white)
}
let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".build/iPadCast-sRGB.png")
guard let target = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil) else {
    fatalError("Cannot write the chart")
}
CGImageDestinationAddImage(target, ctx.makeImage()!, nil)
precondition(CGImageDestinationFinalize(target))
