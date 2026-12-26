import CoreMedia
import Foundation

/// The app repeats static slides. A missing producer heartbeat is different:
/// continuously send opaque black so a call cannot freeze on the last slide.
final class CameraRelay {
    let format: CMVideoFormatDescription
    private let black: CVPixelBuffer
    private var latest: CVPixelBuffer?
    private var sent = CMTime.invalid
    private(set) var generation: UInt64 = 0

    init() throws {
        format = try CameraVideo.makeFormat()
        var pixelBuffer: CVPixelBuffer?
        let result = CVPixelBufferCreate(nil, CameraVideo.width, CameraVideo.height, kCVPixelFormatType_32BGRA,
                                         CameraVideo.attributes as CFDictionary, &pixelBuffer)
        guard result == kCVReturnSuccess, let pixelBuffer else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(result))
        }
        let status = CVPixelBufferLockBaseAddress(pixelBuffer, [])
        guard status == kCVReturnSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        CameraVideo.fillBlack(pixelBuffer)
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        black = pixelBuffer
    }

    func reset() {
        generation &+= 1
        latest = nil
        sent = .invalid
    }

    func receive(_ sample: CMSampleBuffer, generation: UInt64) {
        // Both ends use the host clock. A delayed buffer must not restart the
        // timeout when it eventually leaves the queue.
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        guard self.generation == generation, time.isNumeric, !sent.isValid || time > sent,
              let image = CMSampleBufferGetImageBuffer(sample), CameraVideo.matches(image) else { return }
        latest = image
        sent = time
    }

    func sample(at now: CMTime) -> CMSampleBuffer? {
        if latest != nil && (now < sent || CMTimeSubtract(now, sent) >= CMTime(value: 1, timescale: 2)) {
            latest = nil
        }
        return CameraVideo.sample(latest ?? black, format: format, at: now)
    }
}
