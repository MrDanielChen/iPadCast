import AVFAudio
import CoreVideo
import Foundation

/// The preview and speakers can be hidden or muted independently. Retain
/// only the latest frame and hand off decoded packets without blocking either
/// decoder on disk I/O. A reset ends the current video source generation.
final class RecordingFeed: @unchecked Sendable {
    typealias Sink = (AVAudioPCMBuffer, UInt32?, Double) -> Void
    struct Frame {
        let image: CVPixelBuffer
        let sequence: UInt64
        let generation: UInt64
    }
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var sequence: UInt64 = 0
    private var latest: Frame?
    private var sink: Sink?

    var frame: Frame? { lock.withLock { latest } }
    var wantsAudio: Bool { lock.withLock { sink != nil } }

    func show(_ image: CVPixelBuffer) {
        lock.withLock {
            sequence &+= 1
            latest = Frame(image: image, sequence: sequence, generation: generation)
        }
    }

    func clear() {
        lock.withLock {
            generation &+= 1
            latest = nil
        }
    }

    func listen(_ sink: Sink?) { lock.withLock { self.sink = sink } }

    func audio(_ pcm: AVAudioPCMBuffer, timestamp: UInt32?, arrival: Double) {
        let send = lock.withLock { sink }
        send?(pcm, timestamp, arrival)
    }
}
