import AVFAudio
import CoreVideo
import Foundation

/// The preview always sees the latest frame. While recording, retain a
/// bounded burst of *real* frames for a busy encoder or delayed timer.
/// Never wait for disk I/O on either decoder.
final class RecordingFeed: @unchecked Sendable {
    typealias Sink = (AVAudioPCMBuffer, UInt32?, Double) -> Void
    struct Frame {
        let image: CVPixelBuffer
        let sequence: UInt64
        let generation: UInt64
        let arrival: Double
    }
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var sequence: UInt64 = 0
    private var latest: Frame?
    private var sink: Sink?
    private var buffering = false
    private var pictures = [Frame]()
    private var pictureBytes = 0
    private var dropped = 0

    func bufferVideo(_ enabled: Bool) {
        lock.withLock {
            buffering = enabled
            pictures.removeAll(keepingCapacity: true)
            pictureBytes = 0
            dropped = 0
        }
    }

    /// Remove only acknowledged inputs. A declined append can be retried
    /// with the original timestamp on the next tick.
    func pendingVideo(after sequence: UInt64?) -> (pictures: [Frame], dropped: Int) {
        lock.withLock {
            if let sequence {
                while let first = pictures.first, first.sequence <= sequence {
                    pictureBytes -= CVPixelBufferGetDataSize(first.image)
                    pictures.removeFirst()
                }
            }
            defer { dropped = 0 }
            return (pictures, dropped)
        }
    }

    var frame: Frame? { lock.withLock { latest } }
    var wantsAudio: Bool { lock.withLock { sink != nil } }

    func show(_ image: CVPixelBuffer) {
        lock.withLock {
            sequence &+= 1
            let picture = Frame(image: image, sequence: sequence, generation: generation,
                                arrival: ProcessInfo.processInfo.systemUptime)
            latest = picture
            guard buffering else { return }
            pictures.append(picture)
            pictureBytes += CVPixelBufferGetDataSize(image)
            while pictures.count > 1 && (pictures.count > 12 || pictureBytes > 64 * 1024 * 1024 ||
                                         picture.arrival - pictures[0].arrival > 0.25) {
                pictureBytes -= CVPixelBufferGetDataSize(pictures.removeFirst().image)
                dropped += 1
            }
        }
    }

    func clear() {
        lock.withLock {
            generation &+= 1
            latest = nil
            pictures.removeAll()
            pictureBytes = 0
        }
    }

    func listen(_ sink: Sink?) { lock.withLock { self.sink = sink } }

    func audio(_ pcm: AVAudioPCMBuffer, timestamp: UInt32?, arrival: Double) {
        let send = lock.withLock { sink }
        send?(pcm, timestamp, arrival)
    }
}
