import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main struct WindowFitTests {
    static func main() {
        let screens = [
            CGRect(x: 0, y: 32, width: 1440, height: 835),
            CGRect(x: -1920, y: -100, width: 1920, height: 1040),
            CGRect(x: 50, y: 1120, width: 768, height: 1024)
        ]
        let pictures = [(1920, 1080), (3840, 2160), (2732, 2048), (1366, 1024),
                        (2556, 1179), (2796, 1290), (2388, 1668), (1024, 1024)]
        var checks = 0
        for screen in screens {
            for width in stride(from: 480, through: 2000, by: 40) {
                for height in stride(from: 390, through: 1350, by: 40) {
                    for (w, h) in pictures {
                        for offset in [-300, 10, 500, 1000] {
                            let start = CGRect(x: screen.minX + CGFloat(offset), y: screen.minY + CGFloat(offset),
                                               width: CGFloat(width), height: CGFloat(height))
                            var fit = WindowFit()
                            precondition(fit.frame(for: .zero, current: start, screen: screen) == nil)
                            var current = start
                            let landscape = CGSize(width: w, height: h)
                            let portrait = CGSize(width: h, height: w)
                            for picture in [landscape, portrait, landscape] {
                                current = fit.frame(for: picture, current: current, screen: screen)!
                                precondition(fit.original == start)
                                precondition(current.minX >= screen.minX - 0.001 && current.minY >= screen.minY - 0.001)
                                precondition(current.maxX <= screen.maxX + 0.001 && current.maxY <= screen.maxY + 0.001)
                                precondition(abs(current.width / current.height - picture.width / picture.height) < 0.0001)
                                let dx = min(start.width, screen.width) - current.width
                                let dy = min(start.height, screen.height) - current.height
                                precondition(dx >= -0.001 && dy >= -0.001 && min(dx, dy) < 0.001)
                                checks += 1
                            }
                            let restored = fit.frame(for: .zero, current: current, screen: screen)!
                            precondition(screen.contains(restored))
                            if screen.contains(start) { precondition(restored == start) }
                            precondition(fit.original == nil)
                        }
                    }
                }
            }
        }
        print("Passed \(checks) window fits including rotations, restoration and secondary displays.")
    }
}
