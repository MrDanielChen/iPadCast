import Accelerate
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
    private var playback = PlaybackPeak()
    private var lastDrop: Double?
    private var epoch = 0

    // The following fields are only touched on worker.
    private lazy var emptyELD: AVAudioPCMBuffer? = {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480),
              let data = buffer.floatChannelData else { return nil }
        buffer.frameLength = 480
        for channel in 0..<2 { data[channel].update(repeating: 0, count: 480) }
        return buffer
    }()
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
                    playback = PlaybackPeak()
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

    /// Sample peak in dBFS of PCM queued for playback, before device conversion.
    var playbackDB: Double? {
        let snapshot = lock.withLock { playback }
        return snapshot.decibels(at: ProcessInfo.processInfo.systemUptime)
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
        playback = PlaybackPeak()
        lastDrop = nil
        worker.async { [weak self] in
            self?.decoder = nil
            self?.feed?.flushAudio()
            self?.output = nil
            self?.retryAfter = 0
        }
    }

    func push(_ data: UnsafePointer<UInt8>, length: Int, ct: Int, timestamp: UInt32? = nil,
              presentation: Double? = nil) {
        guard (1...8192).contains(length) || (length == 0 && ct == 8) else { return }
        lock.withLock {
            let recording = feed?.wantsAudio == true
            let arrival = ProcessInfo.processInfo.systemUptime
            if isMuted && !recording && (presentation ?? 0) <= arrival {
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
                let result = self.process(packet, ct: ct, timestamp: timestamp, arrival: arrival,
                                          presentation: presentation, mode: mode)
                self.lock.withLock {
                    guard token == self.epoch else { return }
                    self.pending -= 1
                    self.detail = result.status
                    self.lastPacket = ProcessInfo.processInfo.systemUptime
                    if !self.isMuted, result.peak > 0 {
                        self.playback.observe(result.peak, at: self.lastPacket)
                        if result.peak >= 0.00562 { self.activity.heard(at: self.lastPacket) } // −45 dBFS
                    }
                    if result.dropped { self.lastDrop = self.lastPacket }
                }
            }
        }
    }

    private func process(_ packet: Data, ct: Int, timestamp: UInt32?, arrival: Double,
                         presentation: Double?, mode: AudioBuffering) -> (status: String, peak: Float, dropped: Bool) {
        // Only the receiver's explicit no-data marker takes this path.
        // Advance the recording RTP clock through intentional silence,
        // without feeding empty data to the decoder or waking the speakers.
        if packet.isEmpty, ct == 8 {
            if let feed, feed.wantsAudio || presentation != nil, let silent = emptyELD {
                feed.audio(silent, timestamp: timestamp, arrival: arrival, presentation: presentation)
            }
            return (muted ? "Muted" : "AAC-ELD", 0, false)
        }
        let now = ProcessInfo.processInfo.systemUptime
        if decoder?.ct != ct || now - lastPlayed > 1 {
            decoder = CastAudioDecoder(ct: ct)
            output = nil
        }
        lastPlayed = now
        guard let decoder else { return ("Unsupported audio", 0, false) }
        guard let pcm = decoder.decode(packet) else {
            self.decoder = nil
            return ("Audio decode error", 0, false)
        }
        guard pcm.frameLength > 0 else { return ("", 0, false) }
        feed?.audio(pcm, timestamp: timestamp, arrival: arrival, presentation: presentation)
        guard !muted else { return ("Muted", 0, false) }
        guard now >= retryAfter else { return ("Audio output unavailable", 0, false) }
        if output?.engine.isRunning != true {
            output = CastPlayback(format: pcm.format, mode: mode, worker: worker)
            guard output != nil else {
                retryAfter = now + 2
                return ("Audio output unavailable", 0, false)
            }
        }
        let queued = output?.enqueue(pcm, timestamp: timestamp) == true
        if !idleCheckPending { checkIdle() }
        return (decoder.label, queued ? PlaybackPeak.measure(pcm) : 0, !queued)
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

struct PlaybackPeak {
    private var value: Float = 0
    private var holdUntil = 0.0
    private var expires = 0.0

    static func measure(_ pcm: AVAudioPCMBuffer) -> Float {
        guard pcm.frameLength > 0, let channels = pcm.floatChannelData else { return 0 }
        var maximum: Float = 0
        for channel in 0..<Int(pcm.format.channelCount) {
            var peak: Float = 0
            vDSP_maxmgv(channels[channel], pcm.stride, &peak, vDSP_Length(pcm.frameLength))
            if peak.isFinite { maximum = max(maximum, peak) }
        }
        return maximum
    }

    // Hold brief transients across a UI refresh. Expire on read if packets stop.
    mutating func observe(_ peak: Float, at now: Double) {
        if peak >= value || now >= holdUntil {
            value = peak
            holdUntil = now + 0.09
        }
        expires = now + 0.18
    }

    func decibels(at now: Double) -> Double? {
        guard value > 0, now < expires else { return nil }
        return 20 * log10(Double(value))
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
