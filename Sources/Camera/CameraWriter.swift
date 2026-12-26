import CoreMedia
import Foundation

/// All CMIO work and scaling happen off both the UI and decoder queues. No
/// pending work list: every tick samples the newest frame, or skips if full.
final class CameraWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "iPadCast.camera", qos: .userInitiated)
    private let sink: CameraDestination
    private var timer: DispatchSourceTimer?
    private var connected = false
    private var sending = false
    private var deadline = DispatchTime.now()
    private var source: CVPixelBuffer?
    private var output: CVPixelBuffer?

    init(sink: CameraDestination = CameraSink()) { self.sink = sink }

    func start(frames: CameraFrames, report: @escaping (Bool) -> Void) {
        queue.async {
            guard let renderer = try? CameraRenderer(), let format = try? CameraVideo.makeFormat() else {
                report(false)
                return
            }
            let clock = DispatchSource.makeTimerSource(queue: self.queue)
            self.timer = clock
            // The call is usually in the foreground. Keep our frame timer
            // running under App Nap without preventing the Mac from sleeping.
            let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                                  reason: "Streaming iPadCast Camera video")
            clock.setCancelHandler { ProcessInfo.processInfo.endActivity(activity) }
            // The device can appear a little after successful activation.
            self.deadline = .now() + .seconds(4)
            clock.schedule(deadline: .now(), repeating: .milliseconds(250))
            clock.setEventHandler { [weak self] in
                guard let self else { return }
                if DispatchTime.now() > self.deadline {
                    self.close()
                    report(false)
                    return
                }
                if !self.connected {
                    guard self.sink.open() else { return }
                    self.connected = true
                    self.timer?.schedule(deadline: .now() + CameraVideo.interval, repeating: CameraVideo.interval,
                                         leeway: .milliseconds(1))
                }
                guard self.sink.hasSpace, let image = frames.read() else { return }
                if image !== self.source {
                    guard let scaled = renderer.render(image) else { return }
                    self.source = image
                    self.output = scaled
                }
                guard let output = self.output,
                      let sample = CameraVideo.sample(output, format: format, at: CMClockGetTime(CMClockGetHostTimeClock())),
                      self.sink.send(sample) else { return }
                self.deadline = .now() + .seconds(2)
                if !self.sending {
                    self.sending = true
                    report(true)
                }
            }
            clock.resume()
        }
    }

    func stop() { queue.async { self.close() } }

    private func close() {
        timer?.cancel()
        timer = nil
        sink.close()
        connected = false
        sending = false
        source = nil
        output = nil
    }
}
