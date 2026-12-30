import Accelerate
import Foundation

/// A short-time spectral mask for stationary background sound. Both the dry
/// and neural paths get the same cleaned input. The microphone original and
/// the iPad never pass through this processor.
final class VoiceNoise {
    private static let hop = VoiceStrip.frames
    private static let logSize = vDSP_Length(10)
    private static let size = 1 << Int(logSize)
    private static let bins = size / 2 + 1
    private static let window: [Float] = (0..<(2 * hop)).map {
        Float(sin(Double.pi * (Double($0) + 0.5) / Double(2 * hop)))
    }

    private let fft: FFTSetup
    private var real = [Float](repeating: 0, count: size)
    private var imag = [Float](repeating: 0, count: size)
    private var power = [Float](repeating: 0, count: bins)
    private var average = [Float](repeating: 0, count: bins)
    private var gain = [Float](repeating: 1, count: bins)
    private var tail = [Float](repeating: 0, count: hop)
    private var noise = [Float](repeating: 0, count: bins)
    private static let learningFrames = 80
    private var observations = 0
    private var quietRun = 0
    private var first = true
    private let strength: Float
    private let quietPower: Float

    init?(_ settings: VoiceSettings) {
        guard let setup = vDSP_create_fftsetup(Self.logSize, FFTRadix(kFFTRadix2)) else { return nil }
        fft = setup
        strength = Float(min(1, max(0, settings.isolation * 1.55)))
        quietPower = Float(pow(10, min(-46, settings.expansionFloor - 1) / 10))
        if let profile = settings.roomSpectrum, profile.count == Self.bins,
           profile.allSatisfy({ $0.isFinite && $0 >= 0 }) {
            noise = profile
            observations = Self.learningFrames
        }
    }

    deinit { vDSP_destroy_fftsetup(fft) }

    // Discard the overlap and phase. The room estimate, bin powers and
    // attenuation learned from this input still apply after a pause.
    func cut() {
        first = true
        quietRun = 0
        tail = [Float](repeating: 0, count: Self.hop)
        real = [Float](repeating: 0, count: Self.size)
        imag = [Float](repeating: 0, count: Self.size)
    }

    private func transform(_ direction: FFTDirection) {
        real.withUnsafeMutableBufferPointer { r in
            imag.withUnsafeMutableBufferPointer { i in
                var z = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                vDSP_fft_zip(fft, &z, 1, Self.logSize, direction)
            }
        }
    }

    private func analyze(_ a: [Float], _ b: [Float]) {
        let n = Self.hop
        for i in 0..<n {
            real[i] = a[i] * Self.window[i]
            real[i + n] = b[i] * Self.window[i + n]
        }
        for i in (2 * n)..<Self.size { real[i] = 0 }
        for i in imag.indices { imag[i] = 0 }
        transform(FFTDirection(FFT_FORWARD))
        for k in power.indices { power[k] = real[k] * real[k] + imag[k] * imag[k] }
    }

    /// Ignore mic startup and the end of the quiet prompt. A median over
    /// disjoint windows tolerates taps and an early start to the phrase.
    /// Only power estimates survive calibration, never phase or PCM.
    static func reference(_ samples: [Float]) -> [Float]? {
        let room = SoundSource.microphone.roomFrames
        guard samples.count >= room, let analysis = VoiceNoise(VoiceSettings()) else { return nil }
        var windows = [[Float]]()
        for i in stride(from: 9_600, to: room - 14_400, by: 2 * hop) {
            analysis.analyze(Array(samples[i..<(i + hop)]), Array(samples[(i + hop)..<(i + 2 * hop)]))
            windows.append(analysis.power)
        }
        let profile = (0..<bins).map { k in
            windows.map { $0[k] }.sorted()[windows.count / 2] / Float(log(2.0))
        }
        return profile.max()! > 1e-9 ? profile : nil
    }

    // A sufficiently strong, spectrally isolated pitched source can
    // alternate between the voice and noise classes of a speech model.
    // Use the same Hann-like window across two blocks to reject transients.
    var dominantTone: Int? {
        guard let peak = power.indices.max(by: { power[$0] < power[$1] }),
              peak >= 3, peak + 2 < Self.bins else { return nil }
        let total = power.reduce(0, +)
        // Positive-frequency energy of a 1024-point FFT, 480 windowed
        // samples. Ignore quiet room tones below roughly -36 dBFS RMS.
        guard total > 0.00025 * Float(Self.size * Self.hop / 2),
              power[(peak - 2)...(peak + 2)].reduce(0, +) > 0.995 * total else { return nil }
        return peak
    }

    private func updateMask(_ mic: [Float], next: [Float]) {
        // Older presets have no reference. Bootstrap from quiet blocks
        // only, then freeze the estimate so speech cannot train the mask.
        if observations < Self.learningFrames {
            func quiet(_ block: [Float]) -> Bool {
                let energy = block.reduce(Float(0)) { $0 + $1 * $1 } / Float(block.count)
                return energy > 1e-10 && energy < quietPower
            }
            // Both halves must be quiet. Otherwise the first syllable
            // after a pause would become part of the room reference.
            quietRun = quiet(mic) && quiet(next) ? quietRun + 1 : 0
            if quietRun >= 6 {
                observations += 1
                let rate = 1 / Float(observations)
                for k in noise.indices { noise[k] += rate * (power[k] - noise[k]) }
            }
        }
        guard observations >= 12 else { return }
        let depth = strength * min(1, Float(observations - 11) / 24)
        for k in power.indices {
            average[k] += 0.42 * (power[k] - average[k])
        }
        // Group neighbouring bins more broadly at high frequencies. A
        // soft knee and fast opening protect short, unvoiced consonants.
        for k in power.indices {
            let radius = k < 30 ? 1 : k < 75 ? 2 : 4
            var signal: Float = 0, floor: Float = 0, instant: Float = 0
            for j in max(0, k - radius)...min(Self.bins - 1, k + radius) {
                signal += average[j]
                instant += power[j]
                floor += noise[j]
            }
            let ratio = max(signal, 0.65 * instant) / max(1e-12, floor)
            let x = max(0, ratio - 1.35)
            let keep = floor < 1e-11 ? 1 : x * x / (x * x + 6)
            let target = 1 - depth * 0.93 * (1 - keep)
            gain[k] += (target > gain[k] ? 0.95 : 0.44) * (target - gain[k])
        }
    }

    // With 50% overlap the squared sine windows sum to one. The FFT is
    // zero-padded to 1024, but the overlap remains exactly 480 samples.
    func render(_ current: [Float], next: [Float]) -> [Float] {
        let n = Self.hop
        if first {
            first = false
            for i in 0..<n { tail[i] = current[i] * Self.window[i + n] * Self.window[i + n] }
        }
        analyze(current, next)
        updateMask(current, next: next)
        for k in real.indices {
            let scale = gain[min(k, Self.size - k)] / Float(Self.size)
            real[k] *= scale
            imag[k] *= scale
        }
        transform(FFTDirection(FFT_INVERSE))
        var output = [Float](repeating: 0, count: n)
        for i in 0..<n {
            output[i] = tail[i] + real[i] * Self.window[i]
            tail[i] = real[i + n] * Self.window[i + n]
        }
        return output
    }
}
