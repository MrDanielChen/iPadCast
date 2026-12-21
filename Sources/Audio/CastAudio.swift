import Foundation
import AVFAudio
import os

/// The receiver may call push on a transport thread. All audio graph changes
/// and decoding are serialized away from that thread and the main thread.
final class CastAudio {
    private let worker = DispatchQueue(label: "iPadCast.audio", qos: .userInitiated)
    private let slots = DispatchSemaphore(value: 8)
    private let lock = NSLock()
    private var isMuted = false
    private var detail = ""
    private var lastPacket = 0.0
    private var epoch = 0

    // The following fields are only touched on worker.
    private var decoder: CastAudioDecoder?
    private var output: CastPlayback?
    private var retryAfter = 0.0
    private var lastPlayed = 0.0
    private var idleCheckPending = false

    var muted: Bool {
        get { lock.withLock { isMuted } }
        set {
            lock.withLock {
                guard isMuted != newValue else { return }
                isMuted = newValue
                invalidate()
            }
        }
    }

    var status: String {
        lock.withLock { ProcessInfo.processInfo.systemUptime - lastPacket < 2 ? detail : "" }
    }

    func reset() { lock.withLock { invalidate() } }

    private func invalidate() {
        epoch &+= 1
        detail = ""
        lastPacket = 0
        worker.async { [weak self] in
            self?.decoder = nil
            self?.output = nil
            self?.retryAfter = 0
        }
    }

    func push(_ data: UnsafePointer<UInt8>, length: Int, ct: Int) {
        guard (1...8192).contains(length), slots.wait(timeout: .now()) == .success else { return }
        lock.withLock {
            if isMuted {
                detail = "Muted"
                lastPacket = ProcessInfo.processInfo.systemUptime
                slots.signal()
                return
            }
            let token = epoch
            let packet = Data(bytes: data, count: length)
            worker.async { [weak self, slots] in
                defer { slots.signal() }
                guard let self, self.lock.withLock({ self.epoch == token }) else { return }
                let result = self.process(packet, ct: ct)
                self.lock.withLock {
                    guard token == self.epoch else { return }
                    self.detail = result
                    self.lastPacket = ProcessInfo.processInfo.systemUptime
                }
            }
        }
    }

    private func process(_ packet: Data, ct: Int) -> String {
        let now = ProcessInfo.processInfo.systemUptime
        if decoder?.ct != ct || now - lastPlayed > 1 {
            decoder = CastAudioDecoder(ct: ct)
            output = nil
        }
        lastPlayed = now
        guard let decoder else { return "Unsupported audio" }
        guard let pcm = decoder.decode(packet) else {
            self.decoder = nil
            return "Audio decode error"
        }
        guard pcm.frameLength > 0 else { return "" }
        guard now >= retryAfter else { return "Audio output unavailable" }
        if output?.engine.isRunning != true {
            output = CastPlayback(format: pcm.format)
            guard output != nil else {
                retryAfter = now + 2
                return "Audio output unavailable"
            }
        }
        output?.enqueue(pcm)
        if !idleCheckPending { checkIdle() }
        return decoder.label
    }

    // Release the output device when the sender stops producing audio without
    // ending the mirroring session. Schedule only one idle check at a time.
    private func checkIdle() {
        idleCheckPending = true
        worker.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            self.idleCheckPending = false
            if ProcessInfo.processInfo.systemUptime - self.lastPlayed >= 2 {
                self.output = nil
                self.decoder = nil
            } else if self.output != nil {
                self.checkIdle()
            }
        }
    }
}

/// The mixer handles any sample rate conversion to the Mac output device.
/// Limit scheduled audio to about 100 ms so a burst never builds a long delay.
final class CastPlayback {
    let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let scheduled = OSAllocatedUnfairLock(initialState: 0)

    init?(format: AVAudioFormat) {
        #if AUDIO_OFFLINE_TEST
        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        } catch { return nil }
        #else
        let device = engine.outputNode.outputFormat(forBus: 0)
        guard device.sampleRate > 0, device.channelCount > 0 else { return nil }
        #endif
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        do { try engine.start() } catch { return nil }
    }

    func enqueue(_ pcm: AVAudioPCMBuffer) {
        let count = Int(pcm.frameLength)
        let queued = scheduled.withLock { frames -> Int in
            guard frames + count <= 4608 else { return 0 }
            frames += count
            return frames
        }
        guard queued > 0 else { return }
        // Keep player lifecycle operations off the render callback.
        player.scheduleBuffer(pcm, completionCallbackType: .dataRendered) { [scheduled] _ in
            scheduled.withLock { $0 -= count }
        }
        if !player.isPlaying && queued >= 960 { player.play() }
    }

    deinit {
        if player.engine != nil { player.stop() }
        engine.stop()
    }
}
