import AVFoundation

/// Convert consecutive buffers with a persistent converter so resampling
/// doesn't restart the filter at every packet boundary.
final class PCMBridge {
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?

    init(channels: AVAudioChannelCount) {
        format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000,
                               channels: channels, interleaved: true)!
    }

    static func copy(_ sample: CMSampleBuffer) throws -> AVAudioPCMBuffer {
        let n = CMSampleBufferGetNumSamples(sample)
        guard n > 0, n <= 192_000,
              let description = CMSampleBufferGetFormatDescription(sample),
              let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              stream.pointee.mFormatID == kAudioFormatLinearPCM,
              let format = AVAudioFormat(streamDescription: stream),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(n))
        else { throw TakeError.inputFormat }
        pcm.frameLength = UInt32(n)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(n),
                                                            into: pcm.mutableAudioBufferList) == noErr
        else { throw TakeError.inputFormat }
        return pcm
    }

    func samples(_ input: AVAudioPCMBuffer) throws -> [Float] {
        guard input.frameLength > 0, input.format.sampleRate >= 8_000 else { throw TakeError.inputFormat }
        let result: AVAudioPCMBuffer
        if input.format == format {
            result = input
        } else {
            if converter?.inputFormat != input.format {
                converter = AVAudioConverter(from: input.format, to: format)
                if input.format.channelCount > format.channelCount { converter?.downmix = true }
            }
            let capacity = ceil(Double(input.frameLength) * 48_000 / input.format.sampleRate) + 256
            guard let converter, capacity < 1_200_000,
                  let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(capacity)) else {
                throw TakeError.inputFormat
            }
            var sent = false
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, state in
                if sent {
                    state.pointee = .noDataNow
                    return nil
                }
                state.pointee = .haveData
                sent = true
                return input
            }
            guard status != .error else { throw (error as Error?) ?? TakeError.inputFormat }
            result = output
        }
        guard let data = result.floatChannelData else { throw TakeError.inputFormat }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(result.frameLength) * Int(format.channelCount)))
    }
}

struct MicDevice: Identifiable, Equatable {
    let id: String
    let name: String
    static let system = "system"
    static let off = "off"

    static func devices() -> [MicDevice] {
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
                                                          mediaType: .audio, position: .unspecified)
        return discovery.devices.map { MicDevice(id: $0.uniqueID, name: $0.localizedName) }
    }
}

/// One input, no monitoring output. Device setup, delivery and shutdown all
/// run off the UI thread. A missing chosen device never silently falls back.
final class MicrophoneCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private let receive: (CMSampleBuffer, Double) -> Void
    private(set) var device: AVCaptureDevice?

    init(receive: @escaping (CMSampleBuffer, Double) -> Void) { self.receive = receive }

    func start(deviceID: String, queue: DispatchQueue) throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { throw TakeError.permission }
        let selected = deviceID == MicDevice.system ? AVCaptureDevice.default(for: .audio)
                                                   : AVCaptureDevice(uniqueID: deviceID)
        guard let selected, selected.isConnected, selected.hasMediaType(.audio),
              let input = try? AVCaptureDeviceInput(device: selected),
              session.canAddInput(input) else { throw TakeError.microphone }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw TakeError.microphone }
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
        session.startRunning()
        guard session.isRunning else {
            stop()
            throw TakeError.microphone
        }
        device = selected
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let hostTime = CMClockGetTime(CMClockGetHostTimeClock())
        let delay = CMTimeSubtract(hostTime, pts).seconds
        // Most microphones deliver host-clock PTS. Some USB devices use an
        // unrelated epoch. In that case estimate the first sample from length.
        let duration = CMSampleBufferGetDuration(sampleBuffer).seconds
        let fallback = duration.isFinite ? max(0, min(duration, 0.5)) : 0
        receive(sampleBuffer, now - ((-0.01...0.5).contains(delay) ? delay : fallback))
    }

    func stop() {
        output.setSampleBufferDelegate(nil, queue: nil)
        if session.isRunning { session.stopRunning() }
        device = nil
    }
}
