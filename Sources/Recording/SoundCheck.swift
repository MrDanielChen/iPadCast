import Foundation

enum SoundSource {
    case microphone, iPad

    var roomSeconds: Int { self == .microphone ? 2 : 0 }
    var checkSeconds: Int { roomSeconds + 5 }
    var roomFrames: Int { roomSeconds * 48_000 }
    var checkFrames: Int { checkSeconds * 48_000 }
}

enum RecordingGain {
    static let pad = -36.0...6.0
    static let voice = -24.0...18.0

    static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }

    // The positive full-scale sample in signed 16-bit PCM is just below 1.
    static func inputPeak(_ sample: Float) -> Double {
        abs(sample) >= 0.99996 ? 1 : abs(Double(sample))
    }
}

/// A missing meter is different from a meter reporting digital silence.
struct SoundLevel {
    let magnitude: Double?
    let peak: Double
    let inputPeak: Double?

    init?(magnitude: Double?, peak: Double?, inputPeak: Double?) {
        func db(_ value: Double?) -> Double? {
            guard let value, value.isFinite, value >= 0 else { return nil }
            return 20 * log10(max(0.00001, value))
        }
        guard let peakDB = db(peak) else { return nil }
        self.peak = peakDB
        self.magnitude = db(magnitude)
        self.inputPeak = db(inputPeak)
    }
}

/// Accumulate the 20 Hz events between UI updates without losing short peaks.
struct SoundMeter {
    private var peak: Double?
    private var lastSample: Double?
    private var lastAudible: Double
    private var hotUntil = 0.0
    private var inputHotUntil = 0.0
    private var displayed: Double?

    init(now: Double) { lastAudible = now }

    mutating func receive(_ level: SoundLevel, at now: Double) {
        lastSample = now
        peak = max(peak ?? -100, level.peak)
        if level.peak >= -55 { lastAudible = now }
        if level.peak >= -1 { hotUntil = now + 3 }
        if let input = level.inputPeak, input >= 0 { inputHotUntil = now + 3 }
    }

    struct Reading: Equatable {
        var db: Double?
        var hot = false
        var inputHot = false
        var quiet = false
    }

    mutating func read(at now: Double) -> Reading {
        if let peak { displayed = peak }
        if let lastSample, now - lastSample >= 1 { displayed = nil }
        peak = nil
        return Reading(db: displayed, hot: now < hotUntil, inputHot: now < inputHotUntil,
                       quiet: now - lastAudible >= 8)
    }
}

/// Only short-lived level summaries are needed. No microphone access or audio files.
struct SoundCheck {
    enum Phase { case room, speech, playback }
    struct Step: Equatable {
        let phase: Phase
        let secondsLeft: Int
    }
    enum Advice {
        case noMeter, noSignal, tooBrief, reduceInput, noisyRoom, background, low, high, inRange
    }
    struct Report: Equatable {
        let advice: Advice
        let peak: Double?
        var roomLevel: Double? = nil
        var adjustment: Double? = nil
    }

    let source: SoundSource
    let start: Double
    private var room = [Double]()
    private var program = [SoundLevel]()
    private var lastProgramTime: Double?
    private var interrupted = false

    private var programStart: Double { start + Double(source.roomSeconds) }

    init(source: SoundSource, start: Double) {
        self.source = source
        self.start = start
    }

    func step(at now: Double) -> Step? {
        let elapsed = now - start
        guard elapsed >= 0 else { return nil }
        if elapsed < Double(source.roomSeconds) {
            return Step(phase: .room, secondsLeft: Int(ceil(Double(source.roomSeconds) - elapsed)))
        }
        let remaining = start + Double(source.checkSeconds) - now
        guard remaining > 0 else { return nil }
        return Step(phase: source == .microphone ? .speech : .playback, secondsLeft: Int(ceil(remaining)))
    }

    mutating func receive(_ level: SoundLevel, at now: Double) {
        guard let step = step(at: now) else { return }
        if step.phase == .room {
            if let db = level.magnitude, room.count < 100 { room.append(db) }
        } else if program.count < 250 {
            if now - (lastProgramTime ?? programStart) > 1 { interrupted = true }
            lastProgramTime = now
            program.append(level)
        }
    }

    func report() -> Report {
        let roomLevel = room.count >= 10 ? room.sorted()[room.count / 2] : nil
        let maximum = program.map(\.peak).max()
        func result(_ advice: Advice, adjustment: Double? = nil) -> Report {
            Report(advice: advice, peak: maximum, roomLevel: roomLevel, adjustment: adjustment)
        }
        guard let peak = maximum else { return result(.noMeter) }
        if source == .microphone && program.contains(where: { ($0.inputPeak ?? -100) >= 0 }) {
            return result(.reduceInput)
        }
        // A tap or a meter that dropped out halfway through can't pass the test.
        guard program.count >= 20 else { return result(.tooBrief) }
        guard !interrupted, let lastProgramTime, lastProgramTime >= programStart + 4 else { return result(.noMeter) }
        guard peak >= -55 else { return result(.noSignal) }
        guard program.filter({ $0.peak >= -55 }).count >= 10 else { return result(.tooBrief) }
        if source == .microphone {
            let speech = program.compactMap(\.magnitude).sorted()
            guard let roomLevel, speech.count >= 20 else { return result(.tooBrief) }
            // Compare typical room sound to the louder parts of speech. Raising
            // the fader would amplify the background by the same amount.
            if speech[speech.count * 4 / 5] - roomLevel < 12 { return result(.noisyRoom) }
            if roomLevel > -45 && peak <= -6 { return result(.background) }
        }
        // Leave more space for the presenter when playing iPad clips under speech.
        let target = source == .microphone ? -9.0 : -15.0
        if abs(peak - target) <= 3 { return result(.inRange) }
        let change = (target - peak).rounded()
        // Avoid trying to rescue a distant microphone or noise by adding lots of gain.
        let adjustment = peak < -35 ? nil : min(6, max(-18, change))
        return result(change > 0 ? .low : .high, adjustment: adjustment)
    }
}
