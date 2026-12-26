import CoreMediaIO
import Foundation

private func pattern(_ width: Int, _ height: Int) -> CVPixelBuffer {
    var result: CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &result) == kCVReturnSuccess)
    let image = result!
    precondition(CVPixelBufferLockBaseAddress(image, []) == kCVReturnSuccess)
    defer { CVPixelBufferUnlockBaseAddress(image, []) }
    let base = CVPixelBufferGetBaseAddress(image)!
    for y in 0..<height {
        let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(image)).assumingMemoryBound(to: UInt32.self)
        for x in 0..<width {
            if y < height / 2 { row[x] = x < width / 2 ? 0xffff0000 : 0xff00ff00 }
            else { row[x] = x < width / 2 ? 0xff0000ff : 0xffffffff }
        }
    }
    return image
}

private func pixel(_ image: CVPixelBuffer, _ x: Int, _ y: Int) -> UInt32 {
    precondition(CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    let row = CVPixelBufferGetBaseAddress(image)!.advanced(by: y * CVPixelBufferGetBytesPerRow(image))
    return row.assumingMemoryBound(to: UInt32.self)[x]
}

private func checkCorners(_ image: CVPixelBuffer, x: Int, y: Int, width: Int, height: Int) {
    precondition(CameraVideo.matches(image))
    precondition(pixel(image, x, y) == 0xffff0000)
    precondition(pixel(image, x + width - 1, y) == 0xff00ff00)
    precondition(pixel(image, x, y + height - 1) == 0xff0000ff)
    precondition(pixel(image, x + width - 1, y + height - 1) == 0xffffffff)
    if x > 0 {
        precondition(pixel(image, x - 1, y) == 0xff000000)
        precondition(pixel(image, x + width, y) == 0xff000000)
    }
    if y > 0 {
        precondition(pixel(image, x, y - 1) == 0xff000000)
        precondition(pixel(image, x, y + height) == 0xff000000)
    }
}

@main struct CameraTests {
    static func main() throws {
        let frames = CameraFrames()
        let renderer = try CameraRenderer()
        let relay = try CameraRelay()
        let first = pattern(1920, 1080)
        frames.set(first)
        precondition(frames.read() === first)
        let wide = renderer.render(frames.read()!)!
        checkCorners(wide, x: 0, y: 0, width: 1920, height: 1080)
        frames.set(pattern(768, 1024))
        checkCorners(renderer.render(frames.read()!)!, x: 555, y: 0, width: 810, height: 1080)
        frames.set(nil)
        precondition(frames.read() == nil)
        checkCorners(renderer.render(pattern(2048, 1536))!, x: 240, y: 0, width: 1440, height: 1080)
        checkCorners(renderer.render(pattern(2400, 1000))!, x: 0, y: 140, width: 1920, height: 800)
        checkCorners(renderer.render(pattern(3840, 2160))!, x: 0, y: 0, width: 1920, height: 1080)
        precondition(CameraVideo.sample(pattern(640, 480), format: relay.format, at: .zero) == nil)

        func color(_ ms: Int64) -> UInt32 {
            let time = CMTime(value: ms, timescale: 1000)
            let sample = relay.sample(at: time)!
            precondition(CMSampleBufferGetPresentationTimeStamp(sample) == time)
            precondition(CMSampleBufferGetDuration(sample) == CameraVideo.duration)
            return pixel(CMSampleBufferGetImageBuffer(sample)!, 0, 0)
        }
        let input = CameraVideo.sample(wide, format: relay.format, at: .zero)!
        let token = relay.generation
        precondition(color(0) == 0xff000000)
        relay.receive(input, generation: token, at: .zero)
        precondition(color(33) == 0xffff0000 && color(499) == 0xffff0000)
        precondition(color(500) == 0xff000000)
        relay.receive(input, generation: token, at: CMTime(value: 1, timescale: 1))
        precondition(color(1001) == 0xffff0000)
        relay.reset()
        precondition(color(1002) == 0xff000000)
        relay.receive(input, generation: token, at: CMTime(value: 2, timescale: 1))
        precondition(color(2001) == 0xff000000, "Late completions must not restore the last call")

        let device = try CameraDevice(relay: relay)
        precondition(device.device.deviceID == CameraVideo.deviceID)
        let streams = device.device.streams
        precondition(streams.count == 2 && streams[0].direction == .source && streams[1].direction == .sink)
        precondition(streams[0].streamID != streams[1].streamID)
        for stream in streams {
            let source = stream.source!
            precondition(source.formats.count == 1)
            let props = try source.streamProperties(forProperties: source.availableProperties)
            precondition(props.activeFormatIndex == 0 && props.frameDuration == CameraVideo.duration)
            if stream.direction == .sink {
                precondition(props.sinkBuffersRequiredForStartup == 1 && props.sinkBufferQueueSize == 3)
                do { try source.startStream(); preconditionFailure("No authorized writer") } catch {}
            }
        }
        print("Camera format, scaling, orientation, frame timing, reset, timeout and stream checks passed.")
    }
}
