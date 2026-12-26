import CoreVideo
import Foundation

/// Retaining just the most recent immutable buffer lets a user start sharing
/// an already static page. Display backpressure must not suppress these frames.
final class CameraFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: CVPixelBuffer?

    func set(_ image: CVPixelBuffer?) { lock.withLock { latest = image } }
    func read() -> CVPixelBuffer? { lock.withLock { latest } }
}
