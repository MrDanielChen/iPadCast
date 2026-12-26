/// All supported AirPlay formats decode at 44.1 kHz. Select a profile before
/// a take so opening the inspector or losing OBS never changes audio timing.
enum AudioBuffering: Sendable {
    case live, recording

    var startFrames: Int { self == .live ? 960 : 8_820 }
    var capacity: Int { self == .live ? 4_608 : 17_640 }
    // A delayed batch can arrive on the transport thread before the decoder
    // runs. Allow a full recording buffer even at 352 frames per packet.
    var packetLimit: Int { self == .live ? 8 : 52 }
}

/// Frame counts are reserved on the worker and released by the render callback.
struct PlaybackBuffer: Sendable {
    let mode: AudioBuffering
    private(set) var frames = 0
    private var expected: UInt32?

    init(_ mode: AudioBuffering) { self.mode = mode }

    struct Reservation {
        let first: Bool
        let padding: Int
        let depth: Int
    }

    mutating func reserve(_ count: Int, timestamp: UInt32?) -> Reservation? {
        guard count > 0, count <= mode.capacity - frames else { return nil }
        var padding = 0
        if mode == .recording, frames > 0, let timestamp, let expected {
            // RTP wraps every ~27 hours. Ignore backwards jumps, seeks and
            // long interruptions. Never stretch a queue that has already run dry.
            let gap = Int(timestamp &- expected)
            if gap <= mode.startFrames, gap <= mode.capacity - frames - count { padding = gap }
        }
        expected = timestamp.map { $0 &+ UInt32(count) }
        let first = frames == 0
        frames += padding + count
        return Reservation(first: first, padding: padding, depth: frames)
    }

    mutating func rendered(_ count: Int) { frames -= count }
}

/// A clock mismatch of only 50 ppm accumulates 180 ms per hour. Follow the
/// slow change in queue depth rather than dropping whole packets. Average over
/// a second of PCM, then low-pass filter to avoid chasing network jitter.
struct PlaybackClock {
    private var sum = 0
    private var frames = 0
    private var smoothed = 0.0

    mutating func rate(depth: Int, count: Int) -> Float? {
        sum += depth * count
        frames += count
        guard frames >= 44_100 else { return nil }
        let error = Double(sum) / Double(frames) - Double(AudioBuffering.recording.startFrames)
        sum = 0
        frames = 0
        smoothed += (error - smoothed) * 0.2
        // Allow one render quantum of variation. Limit pitch change to <2 cents.
        let correction = max(0, abs(smoothed) - 512) / (44_100 * 20)
        return Float(1 + (smoothed < 0 ? -1 : 1) * min(0.001, correction))
    }
}

/// Count only actual audible PCM. Quiet slides, keep-alive packets and a single
/// tap should not cause an "OBS is silent" warning.
struct PlaybackActivity {
    private var first: Double?
    private var last: Double?

    mutating func heard(at now: Double) {
        if let last, now - last > 1 { first = nil }
        if first == nil { first = now }
        last = now
    }

    func sustained(at now: Double) -> Bool {
        guard let first, let last else { return false }
        return last - first >= 2 && now - last < 1
    }
}
