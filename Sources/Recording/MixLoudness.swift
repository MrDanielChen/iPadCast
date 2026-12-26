import Foundation

/// Whole-program measurements for the saved stereo mix, separate from
/// input meters and the short post-recording signal check.
struct MixLoudness {
    let integrated: Double?
    let truePeak: Double?
    private static let target = -16.0
    private static let ceiling = -1.0
    private let staticGain: Double
    private let limits: [Float]
    private let energies: [Float]

    init(_ meter: ProgramMeter) {
        integrated = meter.integrated
        let peak = meter.peaks.max() ?? 0
        truePeak = peak > 0 ? 20 * log10(Double(peak)) : nil
        // Don't amplify silence or turn an empty room into a full-level take.
        if let level = meter.integrated, level > -50 {
            staticGain = Self.target - level
        } else {
            staticGain = 0
        }
        limits = meter.peaks
        energies = meter.energies
    }

    struct Curve {
        let gains: [Float]

        func gain(_ frame: Int) -> Float {
            let i = frame / 240
            let fraction = Float(frame % 240) / 240
            return gains[i] + (gains[i + 1] - gains[i]) * fraction
        }
    }

    /// Keep one constant gain unless a true peak needs limiting. Constrain
    /// both endpoints of each 5 ms span, anticipate peaks and release slowly.
    /// The extra 0.15 dB covers interpolation and PCM rounding.
    func curve(correction: Double = 0, margin: Double = 0) -> Curve {
        let gain = Float(pow(10, (staticGain + correction) / 20))
        let limit = Float(pow(10, (Self.ceiling - 0.15 - margin) / 20))
        var values = [Float](repeating: gain, count: limits.count + 1)
        for i in limits.indices where limits[i] * gain > limit {
            let cap = limit / limits[i]
            values[i] = min(values[i], cap)
            values[i + 1] = min(values[i + 1], cap)
        }
        // Limit changes to 3 dB per step on attack and 0.75 dB on release.
        for i in limits.indices.reversed() { values[i] = min(values[i], values[i + 1] * 1.4125375) }
        for i in limits.indices { values[i + 1] = min(values[i + 1], values[i] * 1.0901845) }
        return Curve(gains: values)
    }

    private enum Retry: Error { case adjust }

    /// Re-measure actual rendered samples. Always recalculate from the
    /// original if limiting or a change in gating moves integrated loudness.
    private func render(_ write: (Curve, (MixLoudness) throws -> Void) throws -> Void) throws -> MixLoudness {
        var correction = 0.0, margin = 0.0
        // Predict limiting on 5 ms energies instead of repeatedly rewriting
        // the movie. The final check always measures the actual PCM.
        if let level = integrated, level > -50, (truePeak ?? -100) + staticGain > Self.ceiling - 0.15 {
            for _ in 0..<12 {
                let gains = curve(correction: correction).gains
                guard let estimate = ProgramMeter.level(energies, gains: gains) else { break }
                let delta = Self.target - estimate
                guard abs(delta) > 0.005 else { break }
                let next = min(12, max(-6, correction + delta))
                if abs(next - correction) < 0.005 { break }
                correction = next
            }
        }
        for pass in 0..<4 {
            var measured: MixLoudness?
            do {
                try write(curve(correction: correction, margin: margin)) { output in
                    if let peak = output.truePeak, peak > Self.ceiling {
                        margin += peak - Self.ceiling + 0.15
                        throw Retry.adjust
                    }
                    if let before = integrated, before > -50, let actual = output.integrated,
                       abs(actual - Self.target) > 0.025, pass < 3 {
                        let next = min(12, max(-6, correction + Self.target - actual))
                        if abs(next - correction) > 0.02 {
                            correction = next
                            throw Retry.adjust
                        }
                    }
                    measured = output
                }
                if let measured { return measured }
            } catch Retry.adjust { continue }
        }
        throw TakeError.audioOutput
    }

    func save(_ url: URL, frames: Int) throws -> MixLoudness {
        guard frames > 0, limits.count == (frames + 239) / 240 else { throw TakeError.audioOutput }
        if staticGain == 0 && (truePeak ?? -100) <= Self.ceiling { return self }
        return try render { curve, verify in
            try TakeMaster.process(url, frames: frames, validate: { candidate in
                let meter = ProgramMeter()
                try TakeMaster.read(candidate, consume: meter.add)
                meter.finish()
                try verify(MixLoudness(meter))
            }, gain: curve.gain)
        }
    }

    /// The mic is mono, but a recording places it on both stereo channels.
    /// Apply the same mix headroom and loudness rules before optional A/B matching.
    static func preview(_ mono: [Float]) -> [Float] {
        guard !mono.isEmpty else { return mono }
        var source = [Float]()
        var limiter = MixLimiter()
        source.reserveCapacity(mono.count * 2)
        for start in stride(from: 0, to: mono.count, by: VoiceStrip.frames) {
            var stereo = [Float]()
            stereo.reserveCapacity(2 * VoiceStrip.frames)
            for i in start..<min(start + VoiceStrip.frames, mono.count) {
                stereo.append(mono[i])
                stereo.append(mono[i])
            }
            limiter.process(&stereo)
            source.append(contentsOf: stereo)
        }
        let input = ProgramMeter()
        input.add(source)
        input.finish()
        var output = mono
        do {
            _ = try MixLoudness(input).render { curve, verify in
                var stereo = source
                for i in output.indices {
                    output[i] = source[i * 2] * curve.gain(i)
                    stereo[i * 2] = output[i]
                    stereo[i * 2 + 1] = output[i]
                }
                let result = ProgramMeter()
                result.add(stereo)
                result.finish()
                try verify(MixLoudness(result))
            }
        } catch { return mono }
        return output
    }
}
