import SwiftUI

/// One illustration, repeated on the two displays to show what mirroring does.
struct DeviceArtwork: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 312, size.height / 172)
            context.translateBy(x: (size.width - 312 * scale) / 2, y: (size.height - 172 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let caseColor = Color(white: scheme == .dark ? 0.67 : 0.74)
            let bezel = Color(white: 0.11)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                     _ radius: CGFloat, _ color: Color) {
                let rect = CGRect(x: x, y: y, width: w, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: radius, style: .continuous), with: .color(color))
            }

            box(66, 0, 224, 150, 11, caseColor)
            box(67, 1, 222, 148, 10, bezel)
            Self.wallpaper(context, in: CGRect(x: 72, y: 6, width: 212, height: 136))
            box(164, 3, 28, 8, 3, bezel)
            var base = Path()
            base.move(to: CGPoint(x: 44, y: 148))
            base.addLine(to: CGPoint(x: 312, y: 148))
            base.addQuadCurve(to: CGPoint(x: 300, y: 155), control: CGPoint(x: 312, y: 155))
            base.addLine(to: CGPoint(x: 56, y: 155))
            base.addQuadCurve(to: CGPoint(x: 44, y: 148), control: CGPoint(x: 44, y: 155))
            context.fill(base, with: .color(caseColor))
            box(158, 148, 40, 3, 1.5, Color(white: 0.5))

            box(0, 76, 128, 96, 11, caseColor)
            box(1, 77, 126, 94, 10, bezel)
            Self.wallpaper(context, in: CGRect(x: 6, y: 82, width: 116, height: 84))
            box(53, 162, 22, 1.5, 0.75, .white)
        }
        .aspectRatio(312 / 172, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static func wallpaper(_ context: GraphicsContext, in rect: CGRect) {
        var screen = context
        screen.clip(to: Path(roundedRect: rect, cornerRadius: 5, style: .continuous))
        screen.fill(Path(rect), with: .color(Color(red: 0.72, green: 0.91, blue: 1)))
        screen.translateBy(x: rect.minX, y: rect.minY)
        screen.scaleBy(x: rect.width / 200, y: rect.height / 130)
        func wave(_ start: CGFloat, _ end: CGFloat, _ first: CGPoint, _ second: CGPoint, _ color: Color) {
            var ribbon = Path()
            ribbon.move(to: CGPoint(x: 0, y: start))
            ribbon.addCurve(to: CGPoint(x: 200, y: end), control1: first, control2: second)
            ribbon.addLine(to: CGPoint(x: 200, y: 130))
            ribbon.addLine(to: CGPoint(x: 0, y: 130))
            ribbon.closeSubpath()
            screen.fill(ribbon, with: .color(color))
        }
        wave(16, 28, .init(x: 68, y: 128), .init(x: 126, y: -10), Color(red: 0.38, green: 0.72, blue: 1))
        wave(86, 42, .init(x: 62, y: 0), .init(x: 116, y: 155), Color(red: 0.10, green: 0.45, blue: 0.95))
        wave(112, 78, .init(x: 58, y: 56), .init(x: 121, y: 166), Color(red: 0.14, green: 0.23, blue: 0.69))
    }
}
