import CoreMediaIO
import Foundation
import SystemExtensions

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
    @MainActor static func main() async throws {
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
        relay.receive(input, generation: token)
        precondition(color(33) == 0xffff0000 && color(499) == 0xffff0000)
        precondition(color(500) == 0xff000000)
        let next = CameraVideo.sample(wide, format: relay.format, at: CMTime(value: 1, timescale: 1))!
        relay.receive(next, generation: token)
        precondition(color(1001) == 0xffff0000)
        relay.reset()
        precondition(color(1002) == 0xff000000)
        let late = CameraVideo.sample(wide, format: relay.format, at: CMTime(value: 2, timescale: 1))!
        relay.receive(late, generation: token)
        precondition(color(2001) == 0xff000000, "Late completions must not restore the last call")
        relay.receive(late, generation: relay.generation)
        precondition(color(2700) == 0xff000000, "A delayed sample must already be expired")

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
        try await checkControls()
    }
}

// A camera that can exert backpressure without registering a real device.
private final class Preview: CameraDestination {
    private let lock = NSLock()
    private var blocked = false
    private var pictures = [UInt32]()
    private var times = [CMTime]()
    private var started = false

    func open() -> Bool { lock.withLock { precondition(!started); started = true; return true } }
    var hasSpace: Bool { lock.withLock { !blocked } }
    func block(_ value: Bool) { lock.withLock { blocked = value } }
    var colors: [UInt32] { lock.withLock { pictures } }
    var running: Bool { lock.withLock { started } }
    func send(_ sample: CMSampleBuffer) -> Bool {
        lock.withLock {
            precondition(started)
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sample)
            if let previous = times.last { precondition(timestamp > previous) }
            times.append(timestamp)
            pictures.append(pixel(CMSampleBufferGetImageBuffer(sample)!, 0, 0))
            return true
        }
    }
    func close() { lock.withLock { started = false } }
}

@MainActor private func checkControls() async throws {
    func eventually(_ condition: () -> Bool) async throws {
        let limit = DispatchTime.now() + .seconds(5)
        while !condition() {
            precondition(DispatchTime.now() < limit, "Camera control timed out")
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }
    let basic = VirtualCamera(frames: nil, extensionID: nil, submitRequest: { _ in preconditionFailure() })
    basic.check()
    basic.enable()
    basic.start()
    precondition(basic.state == .unavailable)

    let target = CameraTarget.virtualCamera4Mac
    let uid = "b9e1c0f2-6a2e-4b7d-9c3a-2f1e7d4a5c6b"
    precondition(target.matches(uid: uid, name: "VirtualCamera4Mac"))
    precondition(!target.matches(uid: uid, name: "Other"))
    precondition(!target.matches(uid: CameraVideo.deviceID.uuidString, name: "VirtualCamera4Mac"))
    precondition(!CameraTarget.embedded.matches(uid: uid, name: "VirtualCamera4Mac"))
    precondition(target.inputName == "VirtualCamera4Mac.Input")
    let outside = CameraFrames()
    let output = Preview()
    let absent = VirtualCamera(frames: outside, extensionID: nil, probe: { false },
                               submitRequest: { _ in preconditionFailure() })
    absent.check()
    try await eventually { absent.state == .setup }
    absent.enable()
    absent.start()
    absent.remove()
    precondition(absent.state == .setup)
    let external = VirtualCamera(frames: outside, writer: CameraWriter(sink: output),
                                 extensionID: nil, probe: { true }, submitRequest: { _ in preconditionFailure() })
    external.check()
    try await eventually { external.state == .ready }
    external.start()
    precondition(external.state == .ready)
    outside.set(pattern(1920, 1080))
    external.remove()
    precondition(!output.running && external.external)
    external.start()
    try await eventually { external.state == .live && output.colors.count >= 3 }
    external.check()
    precondition(external.state == .live)
    external.sourceEnded()
    try await eventually { !output.running }
    outside.set(pattern(768, 1024))
    external.check()
    try await eventually { external.state == .ready }
    precondition(!output.running)
    print("External camera selection, opt-in, unavailable, disconnect and manual restart passed.")

    let frames = CameraFrames()
    let preview = Preview()
    var submitted = [OSSystemExtensionRequest]()
    let camera = VirtualCamera(frames: frames, writer: CameraWriter(sink: preview),
                               extensionID: "test.iPadCast.Camera", submitRequest: { submitted.append($0) })
    frames.set(pattern(1920, 1080))
    camera.check()
    precondition(camera.state == .checking)
    camera.request(submitted.removeFirst(), foundProperties: [])
    precondition(camera.state == .disabled)
    camera.enable()
    camera.request(submitted.removeFirst(), didFailWithError: CocoaError(.userCancelled))
    precondition(camera.state == .disabled && camera.failure != nil && !preview.running)
    camera.enable()
    camera.enable()
    precondition(submitted.count == 1 && camera.failure == nil)
    camera.requestNeedsUserApproval(submitted[0])
    camera.start()
    precondition(camera.state == .approval)
    camera.request(submitted[0], didFinishWithResult: .completed)
    precondition(camera.state == .ready && !preview.running)

    // Stop during startup, then retry on the same static frame.
    camera.start()
    camera.stop()
    precondition(camera.state == .ready)
    camera.start()
    camera.start()
    try await eventually { camera.state == .live && preview.colors.count >= 3 }
    precondition(preview.colors.allSatisfy { $0 == 0xffff0000 })
    preview.block(true)
    frames.set(pattern(800, 600))
    frames.set(pattern(1920, 1080))
    frames.set(pattern(600, 800))
    preview.block(false)
    try await eventually { preview.colors.last == 0xff000000 }

    // A permanently wedged destination should fail closed, release its
    // stream, and allow a manual retry with the same static picture.
    preview.block(true)
    try await eventually { camera.state == .ready && camera.failure != nil && !preview.running }
    preview.block(false)
    camera.start()
    try await eventually { camera.state == .live && camera.failure == nil }
    camera.sourceEnded()
    try await eventually { !preview.running }
    camera.start()
    precondition(camera.state == .ready && frames.read() == nil)
    frames.set(pattern(1280, 720))
    precondition(!preview.running && camera.state == .ready, "Reconnection must not share a new device")
    camera.remove()
    precondition(submitted.count == 2 && camera.state == .removing)
    camera.request(submitted[0], didFinishWithResult: .completed)
    precondition(camera.state == .removing, "Ignore stale activation callbacks")
    camera.request(submitted[1], didFinishWithResult: .willCompleteAfterReboot)
    precondition(camera.state == .reboot)
    print("Camera approval, explicit start, static pages, backpressure, shutdown and removal checks passed.")
}
