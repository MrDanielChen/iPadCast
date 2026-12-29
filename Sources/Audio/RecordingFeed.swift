import AVFAudio
import CoreVideo
import Foundation

/// The preview always sees the latest frame. While recording, retain a
/// bounded burst of *real* frames for a busy encoder or delayed timer.
/// Never wait for disk I/O on either decoder.
final class RecordingFeed: @unchecked Sendable {
    // USB AAC-ELD arrives in advance of the corresponding screen image.
    // This is a local flash/beep calibration, not a property of all AirPlay
    // senders. It is applied to movie capture only, before decoding latency.
    static func presentation(usb: Bool, codec: Int, at arrival: Double) -> Double? {
        usb && codec == 8 ? arrival + 0.250 : nil
    }

    typealias Sink = (AVAudioPCMBuffer, UInt32?, Double, Double?) -> Void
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
    // Only retain decoded iPad packets that are still due for presentation.
    // This protects the beginning of a take and the first samples after Resume.
    struct Packet {
        let pcm: AVAudioPCMBuffer
        let timestamp: UInt32?
        let arrival: Double
        let start: Double
        var end: Double { start + Double(pcm.frameLength) / pcm.format.sampleRate }
    }
    private var future = [Packet]()
    private var buffering = false
    private var pictures = [Frame]()
    private var pictureBytes = 0
    private var warmingEncoder = false
    private var dropped = 0

    func bufferVideo(_ enabled: Bool, warmingEncoder: Bool = false) {
        lock.withLock {
            buffering = enabled
            self.warmingEncoder = enabled && warmingEncoder
            pictures.removeAll(keepingCapacity: true)
            pictureBytes = 0
            dropped = 0
        }
    }

    /// Remove only acknowledged inputs. A declined append can be retried
    /// with the original timestamp on the next tick.
    func pendingVideo(after sequence: UInt64?) -> (pictures: [Frame], dropped: Int) {
        lock.withLock {
            warmingEncoder = false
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
            // A cold writer can take more than eight 1080p BGRA frames
            // to start. Keep at most twelve until the first drain, then
            // restore the normal memory budget for the rest of the take.
            let limit = (warmingEncoder ? 96 : 64) * 1024 * 1024
            while pictures.count > 1 && (pictures.count > 12 || pictureBytes > limit ||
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
            future.removeAll()
            pictures.removeAll()
            pictureBytes = 0
        }
    }

    func flushAudio() { lock.withLock { future.removeAll() } }

    @discardableResult
    func listen(_ sink: Sink?) -> [Packet] {
        lock.withLock {
            self.sink = sink
            return sink == nil ? [] : future
        }
    }

    func audio(_ pcm: AVAudioPCMBuffer, timestamp: UInt32?, arrival: Double, presentation: Double? = nil) {
        let send = lock.withLock {
            while let first = future.first, first.end <= arrival || future.count >= 96 { future.removeFirst() }
            if let start = presentation, start > arrival, start - arrival <= 0.60 {
                future.append(Packet(pcm: pcm, timestamp: timestamp, arrival: arrival, start: start))
            }
            return sink
        }
        send?(pcm, timestamp, arrival, presentation)
    }
}
