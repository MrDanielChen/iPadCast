import Foundation

/// The recording queue publishes a new anchor only at segment boundaries.
/// Reading a marker never waits for disk I/O or the delayed level meter.
final class MarkerClock: @unchecked Sendable {
    private let lock = NSLock()
    private var base = 0
    private var origin: TimeInterval?

    func start(at time: TimeInterval, base: Int) {
        lock.withLock {
            self.base = base
            origin = time
        }
    }

    func freeze(at frame: Int) {
        lock.withLock {
            base = frame
            origin = nil
        }
    }

    func seconds(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double {
        lock.withLock {
            let position = origin.map { max(0, Int((time - $0) * 48_000)) } ?? 0
            return Double(base + position) / 48_000
        }
    }
}

/// Schedule against an absolute 48 kHz timeline. Waiting a full interval
/// from the most recent timer callback would accumulate rounding error.
struct VideoCadence {
    let interval: Int
    init(fps: Int32) { interval = fps == 60 ? 800 : 1_600 }

    // Anchor each buffered input to its nearest grid point. A late tick
    // can drain multiple distinct inputs without stamping them all "now".
    func buffered<T>(_ pictures: ArraySlice<T>, at now: Int, after last: Int,
                     arrival: (T) -> Int) -> (index: Int, slot: Int)? {
        func nearest(_ picture: T) -> Int {
            (max(0, arrival(picture)) + interval / 2) / interval * interval
        }
        guard let first = pictures.first else { return nil }
        // A frame a little over half a period late still belongs to the
        // next open slot. Re-anchor on a real gap rather than accumulating
        // credit or synthesizing frames. Selection among surplus inputs
        // below still uses the nearest presentation time.
        let next = last + interval
        let slot = arrival(first) < next + interval ? next : nearest(first)
        guard slot <= now else { return nil }
        // A 60 Hz source can feed a 30 fps recording. Use the closest
        // picture for this slot so surplus frames cannot accumulate lag.
        var index = pictures.startIndex
        while index + 1 < pictures.endIndex {
            let next = pictures[index + 1]
            // A full-period pair belongs to two output frames even
            // when the first picture arrived just after the origin.
            guard arrival(next) - arrival(pictures[index]) < interval * 3 / 4 || arrival(pictures[index]) <= slot - interval,
                  nearest(next) <= slot,
                  abs(arrival(next) - slot) <= abs(arrival(pictures[index]) - slot) else { break }
            index += 1
        }
        return (index, slot)
    }

    func next(at now: Int, after last: Int, changed: Bool) -> Int? {
        let slot = now / interval * interval
        guard slot > last, changed || slot - last >= 24_000 else { return nil }
        return slot
    }
}

/// A bounded window in 48 kHz sample time. The video clock and both inputs
/// share a segment origin. A new window is used after each pause.
final class CaptureTrack {
    private static let capacity = 3 * 48_000
    private let channels: Int
    private var data: [Float]
    private var cursor = 0
    private var first: Int?
    private(set) var end: Int?
    private var nextRTP: UInt32?
    private var averageError = 0.0
    private var correction = 0.0
    private(set) var dropped = false

    init(channels: Int) {
        self.channels = channels
        data = .init(repeating: 0, count: Self.capacity * channels)
    }

    /// Host timestamps set the origin, then sample counts preserve continuity.
    /// The receiver's 44.1 kHz RTP clock distinguishes packet loss from jitter.
    func add(_ samples: [Float], at seconds: Double, rtp: UInt32? = nil, sourceFrames: Int = 0) {
        let count = samples.count / channels
        guard count > 0, count <= Self.capacity, seconds.isFinite, abs(seconds) < 1e9 else { return }
        let observed = Int((seconds * 48_000).rounded())
        var start = end ?? observed
        if let rtp, let expected = nextRTP {
            let missing = Int(Int32(bitPattern: rtp &- expected))
            if missing > 0 && missing <= 44_100 {
                start += Int((Double(missing) * 48_000 / 44_100).rounded())
                dropped = true
            } else if missing != 0 {
                // Some senders reset or omit timestamps between clips.
                if missing != -sourceFrames { start = observed }
            }
        }
        nextRTP = rtp.map { $0 &+ UInt32(clamping: sourceFrames) }

        var length = count
        let error = observed - start
        if abs(error) > 12_000 || start + count <= cursor {
            if end != nil { dropped = true }
            start = observed
            averageError = 0
            correction = 0
        } else {
            // Follow slowly differing device clocks. Smooth over 2 seconds
            // and correct at most 250 ppm with single-frame interpolation.
            let trend = min(960, max(-960, Double(error)))
            averageError += (trend - averageError) * min(1, Double(count) / 96_000)
            if abs(averageError) > 240 {
                correction += min(0.00025, max(-0.00025, averageError / 1_920_000)) * Double(count)
                let adjustment = Int(correction)
                if count > 2 && adjustment != 0 {
                    length += adjustment
                    correction -= Double(adjustment)
                }
            }
        }
        guard start + length <= cursor + Self.capacity else {
            dropped = true
            return
        }
        end = start + length
        if start < cursor && cursor > 0 { dropped = true }
        guard start + length > cursor else { return }
        if first == nil { first = max(cursor, start) }
        for i in max(0, cursor - start)..<length {
            let index = ((start + i) % Self.capacity) * channels
            if length == count {
                for c in 0..<channels {
                    let sample = samples[i * channels + c]
                    data[index + c] = sample.isFinite ? sample : 0
                }
            } else {
                let position = Double(i) * Double(count - 1) / Double(length - 1)
                let a = Int(position), b = min(count - 1, a + 1)
                for c in 0..<channels {
                    let x = samples[a * channels + c], y = samples[b * channels + c]
                    let sample = x + Float(position - Double(a)) * (y - x)
                    data[index + c] = sample.isFinite ? sample : 0
                }
            }
        }
    }

    func block(offset: Int = 0, until limit: Int = .max) -> [Float] {
        let size = VoiceStrip.frames
        var result = [Float](repeating: 0, count: size * channels)
        let start = cursor + offset
        guard start < limit else { return result }
        for i in 0..<min(size, limit - start) {
            let index = ((start + i) % Self.capacity) * channels
            for c in 0..<channels { result[i * channels + c] = data[index + c] }
        }
        return result
    }

    // A paused take splices unrelated phases. Taper just the processed PCM
    // on each side, including partial blocks. Anchor to the actual packet
    // extent so initial latency and trailing zero padding cannot hide a step.
    private static let taper: [Float] = (0..<240).map { i in
        // 5 ms at 48 kHz, with zero slope and curvature at both ends.
        let t = Double(i) / 239
        return Float(t * t * t * (10 + t * (6 * t - 15)))
    }

    func smoothPause(_ samples: inout [Float], until limit: Int, resuming: Bool, drainingPause: Bool) {
        guard let first, let end else { return }
        let last = min(end, limit) - 1
        let fadeIn = resuming && cursor < first + Self.taper.count
        let fadeOut = drainingPause && cursor + VoiceStrip.frames > last - Self.taper.count
        guard fadeIn || fadeOut else { return }
        for i in 0..<min(samples.count / channels, limit - cursor) {
            let position = cursor + i
            var gain: Float = 1
            if fadeIn && position - first < Self.taper.count {
                gain *= Self.taper[max(0, position - first)]
            }
            if fadeOut && last - position < Self.taper.count {
                gain *= Self.taper[max(0, last - position)]
            }
            for channel in 0..<channels { samples[i * channels + channel] *= gain }
        }
    }

    func advance() {
        for i in 0..<VoiceStrip.frames {
            let index = ((cursor + i) % Self.capacity) * channels
            for c in 0..<channels { data[index + c] = 0 }
        }
        cursor += VoiceStrip.frames
    }
}

private struct BlockLevels {
    var count = 0
    var energy = 0.0
    var peak = 0.0
    var input = 0.0
    mutating func add(_ sample: Float, raw: Float) {
        let x = Double(sample)
        count += 1
        energy += x * x
        peak = max(peak, abs(x))
        // Positive full scale in signed 16-bit PCM is 32767 / 32768.
        input = max(input, RecordingGain.inputPeak(raw))
    }
    mutating func take() -> SoundLevel? {
        guard count > 0 else { return nil }
        defer { self = BlockLevels() }
        return SoundLevel(magnitude: sqrt(energy / Double(count)), peak: peak, inputPeak: input)
    }
}

struct CaptureReading {
    let mic: SoundLevel?
    let iPad: SoundLevel?
    let dropped: Bool
}

/// All channels in a block share one timestamp and one cut point. Editing
/// tracks are post-effects and pre-mix. Raw WAVs remain a separate opt-in.
struct TakeAudio {
    let mix: [Float]
    var voice: [Float] = []
    var iPad: [Float] = []
    var frames: Int { mix.count / 2 }
}

final class CaptureMixer {
    let mic: CaptureTrack?
    let iPad: CaptureTrack?
    private let voice: VoiceStrip?
    private let iPadGain: Float
    private let resuming: Bool
    private var limiter = MixLimiter()
    private var voiceLimiter = MixLimiter(), padLimiter = MixLimiter()
    private var meterFrame = 0
    private var micLevel = BlockLevels(), iPadLevel = BlockLevels()
    private(set) var frame = 0
    private(set) var rawMic = [Float]()
    private(set) var rawPad = [Float]()

    init(mic settings: VoiceSettings?, iPadDB: Double?) {
        resuming = false
        voice = settings.map(VoiceStrip.init)
        mic = settings == nil ? nil : CaptureTrack(channels: 1)
        iPad = iPadDB == nil ? nil : CaptureTrack(channels: 2)
        iPadGain = Float(pow(10, RecordingGain.clamp(iPadDB ?? 0, to: RecordingGain.pad) / 20))
    }

    // Only the take queue transfers processing state. Allocate new
    // tracks so buffered input after the cut can never be replayed.
    private init(afterPause old: CaptureMixer) {
        resuming = true
        voice = old.voice
        voice?.resume()
        mic = old.mic == nil ? nil : CaptureTrack(channels: 1)
        iPad = old.iPad == nil ? nil : CaptureTrack(channels: 2)
        iPadGain = old.iPadGain
        limiter = old.limiter
        voiceLimiter = old.voiceLimiter
        padLimiter = old.padLimiter
    }

    func resumed() -> CaptureMixer { CaptureMixer(afterPause: self) }

    /// drainingPause is true only after the final callback grace period,
    /// when each track’s buffered end is final for this segment.
    func renderBlock(until limit: Int, separate: Bool, drainingPause: Bool = false) -> TakeAudio {
        let count = min(VoiceStrip.frames, max(0, limit - frame))
        guard count > 0 else { return TakeAudio(mix: []) }
        let raw = mic?.block(until: limit) ?? []
        var speech = voice?.render(raw, next: mic?.block(offset: VoiceStrip.frames, until: limit) ?? [],
                                   following: mic?.block(offset: 2 * VoiceStrip.frames, until: limit) ?? []) ?? []
        var stereo = iPad?.block(until: limit) ?? []
        rawMic = raw
        rawPad = stereo
        // Apply once before summing and limiting. The isolated tracks share
        // the same envelopes, and the optional original WAVs keep their PCM.
        if drainingPause || resuming {
            mic?.smoothPause(&speech, until: limit, resuming: resuming, drainingPause: drainingPause)
            iPad?.smoothPause(&stereo, until: limit, resuming: resuming, drainingPause: drainingPause)
        }
        let split = separate && !speech.isEmpty && !stereo.isEmpty
        var pad = split ? [Float](repeating: 0, count: count * 2) : []
        var mix = [Float](repeating: 0, count: count * 2)
        for i in 0..<count {
            let mono = speech.isEmpty ? 0 : speech[i]
            if !speech.isEmpty { micLevel.add(mono, raw: raw[i]) }
            for c in 0..<2 {
                let index = i * 2 + c
                let sample = stereo.isEmpty ? 0 : stereo[index] * iPadGain
                if !stereo.isEmpty { iPadLevel.add(sample, raw: rawPad[index]) }
                if split { pad[index] = sample }
                mix[index] = sample + mono
            }
        }
        limiter.process(&mix)
        mic?.advance()
        iPad?.advance()
        frame += count
        guard split else { return TakeAudio(mix: mix) }
        // An isolated input can exceed full scale even when the two sources
        // cancel in the mix. Keep its protection independent of the other track.
        var vocal = Array(speech.prefix(count))
        voiceLimiter.process(&vocal, channels: 1)
        padLimiter.process(&pad)
        return TakeAudio(mix: mix, voice: vocal, iPad: pad)
    }

    // Drain a final partial 50 ms interval exactly once, even on a short take.
    func reading(ending: Bool) -> CaptureReading? {
        guard frame > meterFrame, ending || frame - meterFrame >= 2_400 else { return nil }
        meterFrame = frame
        return CaptureReading(mic: micLevel.take(), iPad: iPadLevel.take(), dropped: iPad?.dropped == true || mic?.dropped == true)
    }
}
