import Accelerate
import CoreVideo
import Foundation

/// Runs on the camera queue. Never resize the decoder surface, flip it for
/// Syphon, or expose the decoder's metadata or padding to a camera client.
final class CameraRenderer {
    private let pool: CVPixelBufferPool
    private let limits = [kCVPixelBufferPoolAllocationThresholdKey as String: 6] as CFDictionary

    init() throws {
        var pool: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(nil, nil, CameraVideo.attributes as CFDictionary, &pool)
        guard status == kCVReturnSuccess, let pool else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        self.pool = pool
    }

    func render(_ image: CVPixelBuffer) -> CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image)
        guard w > 0, h > 0, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA else { return nil }
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limits, &pixelBuffer) == kCVReturnSuccess,
              let output = pixelBuffer, CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard CVPixelBufferLockBaseAddress(output, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(output, []) }
        guard let src = CVPixelBufferGetBaseAddress(image), let dst = CVPixelBufferGetBaseAddress(output) else { return nil }

        let scale = min(Double(CameraVideo.width) / Double(w), Double(CameraVideo.height) / Double(h))
        let width = max(1, Int((Double(w) * scale).rounded()))
        let height = max(1, Int((Double(h) * scale).rounded()))
        let x = (CameraVideo.width - width) / 2, y = (CameraVideo.height - height) / 2
        let stride = CVPixelBufferGetBytesPerRow(output)
        if width != CameraVideo.width || height != CameraVideo.height || stride != width * 4 {
            CameraVideo.fillBlack(output)
        }
        var input = vImage_Buffer(data: src, height: vImagePixelCount(h), width: vImagePixelCount(w),
                                  rowBytes: CVPixelBufferGetBytesPerRow(image))
        var fitted = vImage_Buffer(data: dst.advanced(by: y * stride + 4 * x), height: vImagePixelCount(height),
                                   width: vImagePixelCount(width), rowBytes: stride)
        // vImage scales all four channels independently, so BGRA stays BGRA.
        guard vImageScale_ARGB8888(&input, &fitted, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        return output
    }
}
