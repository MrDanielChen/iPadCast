import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Keep the initial window as the size budget. Fitting each rotation to the
/// previous fitted frame would progressively shrink the picture.
struct WindowFit {
    private(set) var original: CGRect?

    mutating func frame(for picture: CGSize, current: CGRect, screen: CGRect) -> CGRect? {
        guard !current.isEmpty, !screen.isEmpty else { return nil }
        guard picture.width > 0, picture.height > 0,
              picture.width.isFinite, picture.height.isFinite else {
            guard let saved = original else { return nil }
            original = nil
            return Self.place(saved.size, around: saved, in: screen)
        }

        let bounds = original ?? current
        original = bounds
        let scale = min(min(bounds.width, screen.width) / picture.width,
                        min(bounds.height, screen.height) / picture.height)
        let size = CGSize(width: picture.width * scale, height: picture.height * scale)
        return Self.place(size, around: current, in: screen)
    }

    private static func place(_ size: CGSize, around anchor: CGRect, in screen: CGRect) -> CGRect {
        let width = min(size.width, screen.width)
        let height = min(size.height, screen.height)
        let x = min(max(anchor.midX - width / 2, screen.minX), screen.maxX - width)
        let y = min(max(anchor.midY - height / 2, screen.minY), screen.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
