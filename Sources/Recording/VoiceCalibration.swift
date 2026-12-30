import Foundation

enum VoiceStyle: String {
    case balanced, highFidelity

    var preset: VoiceSettings { self == .highFidelity ? .highFidelity : VoiceSettings() }

    // Keep edited profiles (including earlier Singing adjustments) in the
    // full editor. Only an untouched Singing preset becomes gain-only.
    static func restore(from defaults: UserDefaults) -> Self {
        let key = defaults.string(forKey: "localStyle") ?? ""
        if key == "singing" {
            let previous = VoiceSettings(isolation: 0.12, expansionFloor: -50, lowCut: false,
                                         low: -1, mid: 1, high: 1, threshold: -20, ratio: 2, gain: 7)
            if let saved = savedEffects(in: defaults), saved != previous { return .balanced }
            defaults.removeObject(forKey: "localVoice")
            defaults.set(Self.highFidelity.rawValue, forKey: "localStyle")
            return .highFidelity
        }
        return Self(rawValue: key) ?? .balanced
    }

    private static func savedEffects(in defaults: UserDefaults) -> VoiceSettings? {
        defaults.data(forKey: "localVoice").flatMap { try? JSONDecoder().decode(VoiceSettings.self, from: $0) }
    }

    func settings(in defaults: UserDefaults) -> VoiceSettings {
        switch self {
        case .balanced: return Self.savedEffects(in: defaults) ?? preset
        case .highFidelity:
            var result = preset
            result.gain = RecordingGain.clamp(defaults.double(forKey: "localFidelityGain"), to: RecordingGain.voice)
            return result
        }
    }

    func save(_ settings: VoiceSettings, in defaults: UserDefaults) {
        switch self {
        case .balanced:
            if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: "localVoice") }
        case .highFidelity:
            defaults.set(settings.gain, forKey: "localFidelityGain")
        }
    }
}

/// Only the explicit mic check retains samples, in memory. Suggestions are
/// based on a two-second room reference followed by five seconds of voice.
/// Balanced measures its effects before choosing gain. High Fidelity uses
/// the original signal for that calculation and applies one constant gain.
struct VoiceCalibration {
    let settings: VoiceSettings
    let output: [Float]
    let report: SoundCheck.Report
    let adjusted: Bool

    private static func bound(_ x: Double, _ low: Double, _ high: Double) -> Double {
        min(high, max(low, x))
    }
    private static func db(_ rms: Double) -> Double { 20 * log10(max(0.00001, rms)) }

    private struct Statistics {
        var rms: [Double] = []
        var peak = 0.0
        var check = SoundCheck(source: .microphone, start: 0)
        var voicePower = 0.0
        var bodyPower = 0.0
        var clarityPower = 0.0

        init(_ samples: [Float], raw: [Float]) {
            var body = Biquad(.lowCut, 250, 0)
            var clarity = Biquad(.lowCut, 2_000, 0)
            for start in stride(from: 0, through: samples.count - 2_400, by: 2_400) {
                let speech = start >= SoundSource.microphone.roomFrames + 9_600 // 0.2 s to change prompts
                var energy = 0.0, maxOut = 0.0, maxIn = 0.0
                for i in start..<(start + 2_400) {
                    let sample = Double(samples[i])
                    energy += sample * sample
                    maxIn = max(maxIn, RecordingGain.inputPeak(raw[i]))
                    maxOut = max(maxOut, abs(sample))
                    if speech {
                        let high = body.step(sample)
                        let detail = clarity.step(sample)
                        voicePower += sample * sample
                        bodyPower += high * high
                        clarityPower += detail * detail
                    }
                }
                let amplitude = sqrt(energy / 2_400)
                if speech { rms.append(db(amplitude)) }
                peak = max(peak, maxOut)
                if let level = SoundLevel(magnitude: amplitude, peak: maxOut, inputPeak: maxIn) {
                    check.receive(level, at: Double(start + 1_200) / 48_000)
                }
            }
            rms.sort()
        }

        func level(_ percentile: Double) -> Double {
            guard !rms.isEmpty else { return -100 }
            return rms[Int(Double(rms.count - 1) * percentile)]
        }
    }

    static func process(_ samples: [Float], with settings: VoiceSettings) -> [Float] {
        let voice = VoiceStrip(settings)
        let count = VoiceStrip.frames
        var result = [Float]()
        result.reserveCapacity(samples.count)
        func block(_ start: Int) -> [Float] {
            var slice = [Float](repeating: 0, count: count)
            if start < samples.count {
                let n = min(count, samples.count - start)
                slice.replaceSubrange(0..<n, with: samples[start..<(start + n)])
            }
            return slice
        }
        var current = block(0)
        var next = block(count)
        for index in stride(from: 0, to: samples.count, by: count) {
            let following = block(index + 2 * count)
            let output = voice.render(current, next: next, following: following)
            result.append(contentsOf: output.prefix(min(count, samples.count - index)))
            current = next
            next = following
        }
        return result
    }

    static func preview(_ samples: [Float], with settings: VoiceSettings) -> VoiceCalibration {
        let output = process(samples, with: settings)
        return Self(settings: settings, output: output, report: Statistics(output, raw: samples).check.report(),
                    adjusted: false)
    }

    /// For A/B playback only. Reduce the louder version to the quieter
    /// version's RMS over the voiced interval. Never boost either clip.
    static func match(_ samples: [Float], to other: [Float]) -> [Float] {
        func energy(_ signal: [Float]) -> Double {
            signal.dropFirst(SoundSource.microphone.roomFrames).reduce(0.0) { $0 + Double($1) * Double($1) }
        }
        let current = energy(samples)
        let reference = energy(other)
        guard current > reference, reference > 0 else { return samples }
        let ratio = Float(sqrt(reference / current))
        return samples.map { $0 * ratio }
    }

    static func run(_ samples: [Float], style: VoiceStyle, existing: VoiceSettings) -> VoiceCalibration {
        let original = Statistics(samples, raw: samples)
        let report = original.check.report()
        func unchanged() -> Self {
            Self(settings: existing, output: samples, report: report, adjusted: false)
        }
        guard samples.count == SoundSource.microphone.checkFrames, let room = report.roomLevel,
              original.voicePower > 0, original.level(0.8) >= -48 else { return unchanged() }
        switch report.advice {
        case .reduceInput, .noMeter, .noSignal, .tooBrief, .noisyRoom: return unchanged()
        default: break
        }

        var settings = style.preset
        let first: Statistics
        if style == .balanced {
            settings.roomSpectrum = VoiceNoise.reference(samples)
            let noise = bound((room + 64) / 25, 0, 1)
            settings.isolation = 0.35 + 0.60 * noise
            settings.expansionFloor = bound(original.level(0.8) - 13, -60, -40)

            // Broad, bounded corrections avoid large boosts on a short phrase.
            let bass = 1 - bound(original.bodyPower / original.voicePower, 0, 1)
            let brightness = 10 * log10(max(1e-8, original.clarityPower / original.voicePower))
            let clarity = bound((-16 - brightness) * 0.18, -2.5, 1.5)
            settings.low = (2 * bound(settings.low + (0.48 - bass) * 6, -4, 2)).rounded() / 2
            settings.mid = (2 * (settings.mid + clarity)).rounded() / 2
            settings.high = (2 * (settings.high + clarity * 0.8)).rounded() / 2

            let crest = db(original.peak) - original.level(0.7)
            settings.ratio = crest > 21 ? 2.5 : 2
            settings.threshold = bound((original.level(0.8) + 8).rounded(), -25, -14)
            settings.gain = 0
            first = Statistics(process(samples, with: settings), raw: samples)
        } else {
            first = original
        }
        let target = -21.0 - first.level(0.8)
        let headroom = -6.0 - db(first.peak)
        let maximum = room > -45 ? 9.0 : 15.0
        settings.gain = floor(2 * bound(min(target, headroom), -18, maximum)) / 2
        let final = preview(samples, with: settings)
        return Self(settings: settings, output: final.output, report: final.report, adjusted: true)
    }
}
