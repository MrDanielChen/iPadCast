import Foundation

/// Independent of the receiver and of the Mac's input volume. Only the mic
/// travels through this strip. Values in the inspector are persisted in dB.
struct VoiceSettings: Equatable, Codable {
    var denoise = true
    var isolation = 0.35
    var expansionFloor = -42.0
    var lowCut = true
    var equalize = true
    var low = 0.5
    var mid = 0.5
    var high = 0.0
    var compress = true
    var threshold = -24.0
    var ratio = 2.0
    var gain = 9.0
    var roomSpectrum: [Float]?

    static var highFidelity: Self {
        var settings = Self()
        settings.bypass()
        return settings
    }

    mutating func bypass() {
        denoise = false
        lowCut = false
        equalize = false
        compress = false
        gain = 0
    }

    fileprivate func amplitude(_ db: Double) -> Float { Float(pow(10, db / 20)) }
}

/// Audio EQ Cookbook shelving filters with slope 1 and a broad presence band.
/// The delay registers use double precision to keep the low shelf stable.
struct Biquad {
    enum Band { case lowCut, bass, presence, treble }
    let b0, b1, b2, a1, a2: Double
    private var z1 = 0.0
    private var z2 = 0.0

    init(_ band: Band, _ hz: Double, _ db: Double) {
        let a = pow(10, min(12, max(-12, db)) / 40)
        let w = 2 * Double.pi * hz / 48_000
        let c = cos(w)
        let beta = sqrt(2 * a) * sin(w)
        let p = a + 1, m = a - 1
        let n, x, y, z, u, v: Double
        switch band {
        case .lowCut:
            x = (1 + c) / 2
            y = -1 - c
            z = x
            n = 1 + sin(w) / sqrt(2)
            u = -2 * c
            v = 1 - sin(w) / sqrt(2)
        case .bass:
            x = a * (p - m * c + beta)
            y = 2 * a * (m - p * c)
            z = a * (p - m * c - beta)
            n = p + m * c + beta
            u = -2 * (m + p * c)
            v = p + m * c - beta
        case .presence:
            let alpha = sin(w) / (2 * 0.8)
            x = 1 + alpha * a
            y = -2 * c
            z = 1 - alpha * a
            n = 1 + alpha / a
            u = -2 * c
            v = 1 - alpha / a
        case .treble:
            x = a * (p + m * c + beta)
            y = -2 * a * (m + p * c)
            z = a * (p + m * c - beta)
            n = p - m * c + beta
            u = 2 * (m - p * c)
            v = p - m * c - beta
        }
        (b0, b1, b2, a1, a2) = (x / n, y / n, z / n, u / n, v / n)
    }

    mutating func step(_ input: Double) -> Double {
        let output = b0 * input + z1
        z1 = b1 * input - a1 * output + z2
        z2 = b2 * input - a2 * output
        return output
    }
}

final class VoiceStrip {
    static let frames = 480     // RNNoise consumes exactly 10 ms at 48 kHz.
    private let state: OpaquePointer?
    private let cleaner: VoiceNoise?
    private var pending: [Float]?
    private var toneBin: Int?
    private var toneFrames = 0
    private var tonalBlend: Float = 0
    private var cut = Biquad(.lowCut, 75, 0)
    private var presenceHold = 0
    private var noiseGain: Float = 1
    private var speechHold = 0
    private var expansion: Float = 1
    private var low, mid, high: Biquad
    private let settings: VoiceSettings
    private var envelope: Float = 0
    // Follow the syllable rather than each vocal cycle.
    private let attack = Float(exp(-1.0 / (0.003 * 48_000)))
    private let release = Float(exp(-1.0 / (0.140 * 48_000)))
    private let threshold, exponent, volume: Float

    private static func equalizer(_ settings: VoiceSettings) -> (Biquad, Biquad, Biquad) {
        (Biquad(.bass, 150, settings.low), Biquad(.presence, 2_200, settings.mid),
         Biquad(.treble, 5_000, settings.high))
    }

    init(_ settings: VoiceSettings) {
        self.settings = settings
        state = settings.denoise && settings.isolation > 0 ? rnnoise_create(nil) : nil
        cleaner = state == nil ? nil : VoiceNoise(settings)
        (low, mid, high) = Self.equalizer(settings)
        threshold = settings.amplitude(min(-6, max(-36, settings.threshold)))
        exponent = Float(1 / min(8, max(1, settings.ratio)) - 1)
        volume = settings.amplitude(RecordingGain.clamp(settings.gain, to: RecordingGain.voice))
    }

    deinit { if let state { rnnoise_destroy(state) } }

    /// Keep level envelopes and noise adaptation within the same take.
    /// Re-prime the two lookahead stages from the new segment only.
    func resume() {
        pending = nil
        toneBin = nil
        toneFrames = 0
        tonalBlend = 0
        if let state { ipadcast_voice_cut(state) }
        cleaner?.cut()
        cut = Biquad(.lowCut, 75, 0)
        (low, mid, high) = Self.equalizer(settings)
    }

    /// The spectral filter and RNNoise each use 10 ms of lookahead from
    /// the existing mix queue. The returned samples still belong to mic.
    func render(_ mic: [Float], next: @autoclosure () -> [Float],
                following: @autoclosure () -> [Float]) -> [Float] {
        precondition(mic.count == Self.frames)
        var dry = mic
        var output = mic
        var nextExpansion: Float = 1
        var nextBlend: Float = 0
        if let state {
            let next = next()
            let following = following()
            precondition(next.count == Self.frames && following.count == Self.frames)
            func suppress(_ samples: [Float]) -> Float {
                let pcm = samples.map { min(1, max(-1, $0)) * 32768 }
                return rnnoise_process_frame(state, &output, pcm)
            }
            if let pending {
                dry = pending
            } else {
                dry = cleaner?.render(mic, next: next) ?? mic
                _ = suppress(dry)
            }
            // The cleaner currently describes the dry block, before it
            // advances to the lookahead. For a sustained isolated tone use
            // its spectral mask alone, crossfading the speech estimator
            // out over 100 ms. Transients and broadband voice retain it.
            let bin = cleaner?.dominantTone
            toneFrames = bin == nil ? 0 : (bin == toneBin ? toneFrames + 1 : 1)
            toneBin = bin
            nextBlend = toneFrames >= 20 ? min(1, tonalBlend + 0.1) : max(0, tonalBlend - 0.25)
            let ahead = cleaner?.render(next, next: following) ?? next
            pending = ahead
            // Steady hiss can survive RNNoise. Ease down the residual by at
            // most 12 dB between phrases. Hold through consonants and breaths.
            let probability = suppress(ahead)
            presenceHold = probability >= 0.5 ? 20 : max(0, presenceHold - 1)
            let target: Float = presenceHold > 0 ? 1 : 0.25 + min(0.75, probability * 1.5)
            let end = target > noiseGain ? target : noiseGain + 0.055 * (target - noiseGain)
            for i in output.indices {
                output[i] *= noiseGain + (end - noiseGain) * Float(i + 1) / Float(output.count)
            }
            noiseGain = end
            // A short click can look like speech to the network. Reference
            // both frames to the measured voice level. Open before a word,
            // hold for 120 ms and fade gently instead of cutting to silence.
            func energy(_ block: [Float]) -> Double {
                Double(block.reduce(Float(0)) { $0 + $1 * $1 }) / Double(block.count)
            }
            let level = 10 * log10(max(1e-10, max(energy(mic), energy(next))))
            if level >= settings.expansionFloor + 3 { speechHold = 12 }
            else if speechHold > 0 { speechHold -= 1 }
            let amount = min(1, max(0, (settings.expansionFloor + 3 - level) / 7))
            let depth = min(32, max(0, settings.isolation * 88))
            let quiet: Float = speechHold > 0 ? 1 : Float(pow(10, -depth * amount / 20))
            nextExpansion = quiet >= expansion ? quiet : expansion + 0.25 * (quiet - expansion)
        }
        for i in output.indices {
            var sample = dry[i]
            if state != nil {
                let blend = tonalBlend + (nextBlend - tonalBlend) * Float(i + 1) / Float(output.count)
                sample += Float(min(1, max(0, settings.isolation))) * (1 - blend) * (output[i] / 32768 - sample)
                sample *= expansion + (nextExpansion - expansion) * Float(i + 1) / Float(output.count)
            }
            if settings.lowCut { sample = Float(cut.step(Double(sample))) }
            if settings.equalize {
                let bass = low.step(Double(sample))
                let presence = mid.step(bass)
                sample = Float(high.step(presence))
            }
            if settings.compress {
                let level = abs(sample)
                let coefficient = level > envelope ? attack : release
                envelope = level + coefficient * (envelope - level)
                // Interpolate the gain in dB across a six dB soft knee.
                let over = envelope / threshold
                if over >= 1.4125375 {
                    sample *= pow(over, exponent)
                } else if over > 0.7079458 {
                    let offset = 20 * log10(over) + 3
                    sample *= pow(10, exponent * offset * offset / 240)
                }
            }
            output[i] = sample * volume
        }
        tonalBlend = nextBlend
        expansion = nextExpansion
        return output
    }
}

/// One shared gain for both channels keeps the stereo image stable. Look
/// ahead over each block and release over 100 ms. Leave 2 dB of headroom.
struct MixLimiter {
    private var gain: Float = 1
    private let release = Float(exp(-1.0 / 4_800))

    mutating func process(_ samples: inout [Float], channels: Int = 2) {
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        let ceiling: Float = peak > 0.7943 ? 0.7943 / peak : 1
        gain = min(gain, ceiling)
        guard gain < 1 else { return }
        for i in stride(from: 0, to: samples.count, by: channels) {
            for c in 0..<channels { samples[i + c] *= gain }
            gain = min(ceiling, 1 - (1 - gain) * release)
            if gain > 0.9998 && ceiling == 1 { gain = 1 }
        }
    }
}
