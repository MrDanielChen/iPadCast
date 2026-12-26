import Foundation
import AVFAudio
import os

/// The receiver may call push on a transport thread. All audio graph changes
/// and decoding are serialized away from that thread and the main thread.
final class CastAudio {
    private let worker = DispatchQueue(label: "iPadCast.audio", qos: .userInitiated)
    private let lock = NSLock()
    private let feed: RecordingFeed?
    init(feed: RecordingFeed? = nil) { self.feed = feed }
    private var isMuted = false
    private var mode = AudioBuffering.live
    private var pending = 0
    private var detail = ""
    private var lastPacket = 0.0
    private var activity = PlaybackActivity()
    private var lastDrop: Double?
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
                if feed?.wantsAudio == true {
                    activity = PlaybackActivity()
                    worker.async { [weak self] in self?.output = nil }
                } else {
                    invalidate()
                }
            }
        }
    }

    var buffering: AudioBuffering {
        get { lock.withLock { mode } }
        set {
            lock.withLock {
                guard mode != newValue else { return }
                mode = newValue
                invalidate()
            }
        }
    }

    var status: String {
        lock.withLock { ProcessInfo.processInfo.systemUptime - lastPacket < 2 ? detail : "" }
    }

    var hasSound: Bool {
        lock.withLock { activity.sustained(at: ProcessInfo.processInfo.systemUptime) }
    }

    var droppedRecently: Bool {
        lock.withLock { lastDrop.map { ProcessInfo.processInfo.systemUptime - $0 < 5 } ?? false }
    }

    func reset() { lock.withLock { invalidate() } }

    private func invalidate() {
        epoch &+= 1
        pending = 0
        detail = ""
        lastPacket = 0
        activity = PlaybackActivity()
        lastDrop = nil
        worker.async { [weak self] in
            self?.decoder = nil
            self?.output = nil
            self?.retryAfter = 0
        }
    }

    func push(_ data: UnsafePointer<UInt8>, length: Int, ct: Int, timestamp: UInt32? = nil) {
        guard (1...8192).contains(length) else { return }
        lock.withLock {
            let recording = feed?.wantsAudio == true
            let arrival = ProcessInfo.processInfo.systemUptime
            if isMuted && !recording {
                detail = "Muted"
                lastPacket = arrival
                return
            }
            guard pending < (recording ? AudioBuffering.recording : mode).packetLimit else {
                lastDrop = ProcessInfo.processInfo.systemUptime
                return
            }
            pending += 1
            let token = epoch
            let packet = Data(bytes: data, count: length)
            worker.async { [weak self, mode] in
                guard let self, self.lock.withLock({ self.epoch == token }) else { return }
                let result = self.process(packet, ct: ct, timestamp: timestamp, arrival: arrival, mode: mode)
                self.lock.withLock {
                    guard token == self.epoch else { return }
                    self.pending -= 1
                    self.detail = result.status
                    self.lastPacket = ProcessInfo.processInfo.systemUptime
                    if result.audible { self.activity.heard(at: self.lastPacket) }
                    if result.dropped { self.lastDrop = self.lastPacket }
                }
            }
        }
    }

    private func process(_ packet: Data, ct: Int, timestamp: UInt32?, arrival: Double,
                         mode: AudioBuffering) -> (status: String, audible: Bool, dropped: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if decoder?.ct != ct || now - lastPlayed > 1 {
            decoder = CastAudioDecoder(ct: ct)
            output = nil
        }
        lastPlayed = now
        guard let decoder else { return ("Unsupported audio", false, false) }
        guard let pcm = decoder.decode(packet) else {
            self.decoder = nil
            return ("Audio decode error", false, false)
        }
        guard pcm.frameLength > 0 else { return ("", false, false) }
        feed?.audio(pcm, timestamp: timestamp, arrival: arrival)
        guard !muted else { return ("Muted", false, false) }
        guard now >= retryAfter else { return ("Audio output unavailable", false, false) }
        if output?.engine.isRunning != true {
            output = CastPlayback(format: pcm.format, mode: mode, worker: worker)
            guard output != nil else {
                retryAfter = now + 2
                return ("Audio output unavailable", false, false)
            }
        }
        let queued = output?.enqueue(pcm, timestamp: timestamp) == true
        if !idleCheckPending { checkIdle() }
        return (decoder.label, queued && Self.audible(pcm), !queued)
    }

    // Roughly −45 dBFS. Inspect both channels before output-device conversion.
    private static func audible(_ pcm: AVAudioPCMBuffer) -> Bool {
        guard let channels = pcm.floatChannelData else { return false }
        for channel in 0..<Int(pcm.format.channelCount) {
            let samples = UnsafeBufferPointer(start: channels[channel], count: Int(pcm.frameLength))
            if samples.contains(where: { abs($0) >= 0.00562 }) { return true }
        }
        return false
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

/// The mixer handles sample rate conversion to the Mac output device. In
/// recording mode a separate rate unit follows slow sender/device clock drift.
final class CastPlayback {
    let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let scheduled: OSAllocatedUnfairLock<PlaybackBuffer>
    private let worker: DispatchQueue
    private let mode: AudioBuffering
    private let speed: AVAudioUnitVarispeed?
    private var clock = PlaybackClock()
    private var priming = 0
    private var tail: [Float]

    init?(format: AVAudioFormat, mode: AudioBuffering, worker: DispatchQueue) {
        self.worker = worker
        self.mode = mode
        speed = mode == .recording ? AVAudioUnitVarispeed() : nil
        scheduled = OSAllocatedUnfairLock(initialState: PlaybackBuffer(mode))
        tail = Array(repeating: 0, count: Int(format.channelCount))
        #if AUDIO_OFFLINE_TEST
        do {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        } catch { return nil }
        #else
        let device = engine.outputNode.outputFormat(forBus: 0)
        guard device.sampleRate > 0, device.channelCount > 0 else { return nil }
        #endif
        engine.attach(player)
        if let speed {
            engine.attach(speed)
            engine.connect(player, to: speed, format: format)
            engine.connect(speed, to: engine.mainMixerNode, format: format)
        } else {
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        do { try engine.start() } catch { return nil }
    }

    @discardableResult
    func enqueue(_ pcm: AVAudioPCMBuffer, timestamp: UInt32? = nil) -> Bool {
        let count = Int(pcm.frameLength)
        guard let slot = scheduled.withLock({ $0.reserve(count, timestamp: timestamp) }) else { return false }
        if slot.first {
            // A player can remain "playing" after it runs dry. Refill it before
            // resuming so one dropout doesn't remove the cushion for the rest of the take.
            if mode == .recording && player.isPlaying { player.pause() }
            clock = PlaybackClock()
            speed?.rate = 1
            priming &+= 1
        }
        if slot.padding > 0 {
            if let gap = silence(before: pcm, count: slot.padding) {
                schedule(gap)
            } else {
                scheduled.withLock { $0.rendered(slot.padding) }
            }
        }
        if mode == .recording, let channels = pcm.floatChannelData {
            for channel in tail.indices { tail[channel] = channels[channel][count - 1] }
        }
        schedule(pcm)
        if !player.isPlaying {
            if slot.depth >= mode.startFrames {
                player.play()
            } else if slot.first {
                // A short chime may never fill the startup buffer.
                let token = priming
                worker.asyncAfter(deadline: .now() + Double(mode.startFrames) / 44_100) { [weak self] in
                    guard let self, self.priming == token, !self.player.isPlaying,
                          self.engine.isRunning else { return }
                    self.player.play()
                }
            }
        } else if let speed, let rate = clock.rate(depth: slot.depth, count: count) {
            speed.rate = rate
        }
        return true
    }

    private func schedule(_ pcm: AVAudioPCMBuffer) {
        let count = Int(pcm.frameLength)
        // Keep player lifecycle operations off the render callback.
        player.scheduleBuffer(pcm, completionCallbackType: .dataRendered) { [scheduled] _ in
            scheduled.withLock { $0.rendered(count) }
        }
    }

    // Preserve the duration of a lost packet. Fade its edges over at most
    // two milliseconds without changing any successfully decoded samples.
    private func silence(before pcm: AVAudioPCMBuffer, count: Int) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: pcm.format, frameCapacity: UInt32(count)),
              let samples = buffer.floatChannelData, let next = pcm.floatChannelData else { return nil }
        buffer.frameLength = UInt32(count)
        let ramp = min(88, count / 2)
        for channel in tail.indices {
            let out = samples[channel]
            out.update(repeating: 0, count: count)
            for i in 0..<ramp {
                let scale = 1 - Float(i + 1) / Float(ramp)
                out[i] = tail[channel] * scale
                out[count - 1 - i] = next[channel][0] * scale
            }
        }
        return buffer
    }

    deinit {
        if player.engine != nil { player.stop() }
        engine.stop()
    }
}
