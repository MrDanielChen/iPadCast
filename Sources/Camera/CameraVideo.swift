import CoreMedia
import CoreVideo
import Foundation

/// The producer and the camera advertise one stable format. Rotating the iPad
/// must never renegotiate a video call or change its output dimensions.
enum CameraVideo {
    static let name = "iPadCast Camera"
    static let inputName = "iPadCast Input"
    static let deviceID = UUID(uuidString: "FB680CBD-82A4-4D69-985A-0C5F21175776")!
    static let width = 1920
    static let height = 1080
    static let fps = 30
    static let duration = CMTime(value: 1, timescale: Int32(fps))
    static let interval = DispatchTimeInterval.nanoseconds(1_000_000_000 / fps)
    static let attributes: [String: Any] = [
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:]
    ]

    static func makeFormat() throws -> CMVideoFormatDescription {
        var format: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCVPixelFormatType_32BGRA,
            width: Int32(width), height: Int32(height), extensions: nil, formatDescriptionOut: &format)
        guard status == noErr, let format else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return format
    }

    static func matches(_ image: CVPixelBuffer) -> Bool {
        CVPixelBufferGetWidth(image) == width && CVPixelBufferGetHeight(image) == height &&
            CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA
    }

    static func sample(_ image: CVPixelBuffer, format: CMVideoFormatDescription, at time: CMTime) -> CMSampleBuffer? {
        guard matches(image) else { return nil }
        var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image,
                formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample) == noErr else { return nil }
        return sample
    }

    static func fillBlack(_ image: CVPixelBuffer) {
        var black: UInt32 = 0xff000000
        memset_pattern4(CVPixelBufferGetBaseAddress(image)!, &black,
                        CVPixelBufferGetBytesPerRow(image) * CVPixelBufferGetHeight(image))
    }
}
