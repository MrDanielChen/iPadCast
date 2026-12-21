import SwiftUI

/// The same artwork on both screens explains mirroring at a glance. All
/// drawing is local to the welcome view and never enters the video layer.
struct DeviceArtwork: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 324, size.height / 186)
            context.translateBy(x: (size.width - 324 * scale) / 2, y: (size.height - 186 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous)
            }
            func foot(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
                context.drawLayer { shadow in
                    shadow.addFilter(.blur(radius: 4))
                    shadow.fill(Path(ellipseIn: CGRect(x: x, y: y, width: width, height: 5)),
                                with: .color(.black.opacity(scheme == .dark ? 0.72 : 0.26)))
                }
            }
            let edge = Gradient(colors: [.white, Color(white: 0.45), Color(white: 0.9), Color(white: 0.38)])
            foot(52, 158, 250)
            context.fill(box(70, 7, 222, 151, 10), with: .linearGradient(edge, startPoint: .zero, endPoint: .init(x: 0, y: 155)))
            context.fill(box(71, 8, 220, 149, 9), with: .color(Color(white: 0.07)))
            Self.wallpaper(&context, in: CGRect(x: 75, y: 12, width: 212, height: 136), radius: 5)
            context.fill(box(167, 9, 28, 7, 2.2), with: .color(Color(white: 0.07)))
            context.fill(box(180, 11, 2, 2, 1), with: .color(Color(white: 0.22)))
            var base = Path()
            base.move(to: CGPoint(x: 48, y: 154))
            base.addLine(to: CGPoint(x: 314, y: 154))
            base.addQuadCurve(to: CGPoint(x: 302, y: 161), control: CGPoint(x: 314, y: 161))
            base.addLine(to: CGPoint(x: 60, y: 161))
            base.addQuadCurve(to: CGPoint(x: 48, y: 154), control: CGPoint(x: 48, y: 161))
            context.fill(base, with: .linearGradient(Gradient(colors: [Color(white: 0.93), Color(white: 0.76), Color(white: 0.48)]),
                         startPoint: .init(x: 0, y: 154), endPoint: .init(x: 0, y: 161)))
            context.fill(box(161, 154, 40, 2.7, 1.35), with: .color(.black.opacity(0.25)))

            foot(8, 171, 122)
            context.drawLayer { tablet in
                tablet.addFilter(.shadow(color: .black.opacity(0.3), radius: 5, x: 1, y: 2))
                tablet.fill(box(10, 82, 120, 91, 9), with: .linearGradient(edge, startPoint: .init(x: 10, y: 82),
                                                                            endPoint: .init(x: 115, y: 173)))
            }
            context.fill(box(11, 83, 118, 89, 8.5), with: .color(Color(white: 0.06)))
            Self.wallpaper(&context, in: CGRect(x: 15.5, y: 87.5, width: 109, height: 80), radius: 4.6)
            context.fill(box(60, 164, 20, 1.2, 0.6), with: .color(.white.opacity(0.88)))
        }
        .aspectRatio(324 / 186, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static func wallpaper(_ context: inout GraphicsContext, in rect: CGRect, radius: CGFloat) {
        var display = context
        display.clip(to: Path(roundedRect: rect, cornerRadius: radius, style: .continuous))
        display.translateBy(x: rect.minX, y: rect.minY)
        display.scaleBy(x: rect.width / 200, y: rect.height / 130)
        func rgb(_ value: Int) -> Color {
            Color(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
        }
        let sky = Gradient(colors: [rgb(0x303ce7), rgb(0x549aff), rgb(0x7ef7ff), rgb(0xd6f9f6)])
        display.fill(Path(CGRect(x: 0, y: 0, width: 200, height: 130)), with: .linearGradient(sky,
                     startPoint: .init(x: 10, y: -28), endPoint: .init(x: 160, y: 98)))
        func layer(_ y: CGFloat, _ a: CGPoint, _ b: CGPoint, _ end: CGFloat, _ colors: [Int],
                   _ start: CGPoint, _ finish: CGPoint) {
            var path = Path()
            path.move(to: .init(x: 0, y: y))
            path.addCurve(to: .init(x: 200, y: end), control1: a, control2: b)
            path.addLine(to: .init(x: 200, y: 130))
            path.addLine(to: .init(x: 0, y: 130))
            path.closeSubpath()
            display.fill(path, with: .linearGradient(Gradient(colors: colors.map(rgb)), startPoint: start, endPoint: finish))
        }
        layer(0, .init(x: 70, y: 132), .init(x: 137, y: -50), 45,
              [0xc4faff, 0x5dc1ff, 0x3f49ee, 0x4320b2], .init(x: 60, y: 76), .init(x: 138, y: 8))
        layer(25, .init(x: 84, y: 146), .init(x: 135, y: 2), 27,
              [0x3c23be, 0x7178ff, 0xdac1ff, 0x7bbdff], .init(x: 55, y: 138), .init(x: 155, y: 15))
        layer(92, .init(x: 35, y: -4), .init(x: 119, y: 178), 53,
              [0xd6feff, 0x43deff, 0x0082fb, 0x1020bc], .init(x: 0, y: 68), .init(x: 138, y: 122))
        layer(116, .init(x: 65, y: 83), .init(x: 98, y: 175), 56,
              [0x8cc8ff, 0x0861ff, 0x2526bf], .init(x: 118, y: 90), .init(x: 145, y: 139))
    }
}
