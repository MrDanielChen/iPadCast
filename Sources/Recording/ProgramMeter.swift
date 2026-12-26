import Accelerate
import Foundation

/// A single 48 kHz stereo pass. Keep only 100 ms of audio plus the FIR
/// overlap, a linked peak and K-weighted energy per 5 ms.
final class ProgramMeter {
    private(set) var integrated: Double?
    private(set) var peaks: [Float] = []

    private static let hop = 4_800
    private static let step = 240
    private static let radius = 24
    private static let absolute = pow(10.0, (-70 + 0.691) / 10)
    private var pending = [Float](repeating: 0, count: 2 * radius)
    private var channel = [Float](repeating: 0, count: hop + 2 * radius)
    private var filtered = [Float](repeating: 0, count: hop)
    private(set) var energies = [Float]()
    private var weighting = Weighting()

    // 8x polyphase interpolation. The zero phase is the original PCM.
    // A positive filter stride in vDSP_conv evaluates the dot product
    // from frame i - 23 through i + 24, centred on i + phase / 8.
    private static let kernels: [[Float]] = (1..<8).map { phase in
        let taps = (1 - radius...radius).map { offset -> Double in
            let x = Double.pi * (Double(offset) - Double(phase) / 8)
            let a = x / Double(radius)
            let window = 0.42 + 0.5 * cos(a) + 0.08 * cos(2 * a)
            return (sin(x) / x) * window
        }
        let gain = taps.reduce(0, +)
        return taps.map { Float($0 / gain) }
    }

    func add(_ stereo: [Float]) {
        // Keep the interleaved tail even if a chunk splits a stereo frame.
        let size = 2 * (Self.hop + 2 * Self.radius)
        var start = 0
        while start < stereo.count {
            let end = min(stereo.count, start + size - pending.count)
            pending.append(contentsOf: stereo[start..<end])
            start = end
            if pending.count == size { consume(Self.hop) }
        }
    }

    func finish() {
        // Silence outside the file supplies FIR context only. Neither the
        // peak grid nor the loudness gate includes synthetic tail samples.
        pending.append(contentsOf: repeatElement(0, count: 2 * Self.radius))
        while pending.count / 2 > 2 * Self.radius {
            consume(min(Self.hop, pending.count / 2 - 2 * Self.radius))
        }
        integrated = Self.level(energies)
    }

    // Four 100 ms hops per gating block with 75% overlap. The optional
    // envelope estimates the effect of limiting before writing a long file.
    static func level(_ energies: [Float], gains: [Float]? = nil) -> Double? {
        let count = hop / step
        guard energies.count >= 4 * count else { return nil }
        var blocks = [Double]()
        var recent = [Double](repeating: 0, count: 4)
        for i in 0..<(energies.count / count) {
            var power = 0.0
            for j in (i * count)..<((i + 1) * count) {
                let energy = Double(energies[j])
                if let gains {
                    let a = Double(gains[j]), b = Double(gains[j + 1])
                    power += energy * (a * a + a * b + b * b) / 3
                } else { power += energy }
            }
            recent[i % 4] = power
            guard i >= 3 else { continue }
            let mean = recent.reduce(0, +) / Double(4 * hop)
            if mean > absolute { blocks.append(mean) }
        }
        guard !blocks.isEmpty else { return nil }
        let relative = blocks.reduce(0, +) / Double(blocks.count) * 0.1
        var sum = 0.0, used = 0
        for power in blocks where power > relative {
            sum += power
            used += 1
        }
        return used > 0 ? -0.691 + 10 * log10(sum / Double(used)) : nil
    }

    private func consume(_ frames: Int) {
        if frames == Self.hop {
            for offset in stride(from: 0, to: frames, by: Self.step) {
                var power = 0.0
                let start = 2 * (Self.radius + offset)
                for i in stride(from: start, to: start + 2 * Self.step, by: 2) {
                    let weighted = weighting.apply(SIMD2(Double(pending[i]), Double(pending[i + 1])))
                    power += (weighted * weighted).sum()
                }
                energies.append(Float(power))
            }
        }

        let first = peaks.count
        peaks.append(contentsOf: repeatElement(0, count: (frames + Self.step - 1) / Self.step))
        for side in 0...1 {
            for i in 0..<(frames + 2 * Self.radius) { channel[i] = pending[2 * i + side] }
            channel.withUnsafeBufferPointer { input in
                let samples = input.baseAddress!
                Self.maxima(samples + Self.radius, frames: frames, first: first, peaks: &peaks)
                filtered.withUnsafeMutableBufferPointer { output in
                    for kernel in Self.kernels {
                        vDSP_conv(samples + 1, 1, kernel, 1, output.baseAddress!, 1,
                                  vDSP_Length(frames), vDSP_Length(kernel.count))
                        Self.maxima(output.baseAddress!, frames: frames, first: first, peaks: &peaks)
                    }
                }
            }
        }
        pending.removeFirst(2 * frames)
    }

    private static func maxima(_ data: UnsafePointer<Float>, frames: Int, first: Int, peaks: inout [Float]) {
        for i in stride(from: 0, to: frames, by: step) {
            var peak: Float = 0
            vDSP_maxmgv(data + i, 1, &peak, vDSP_Length(min(step, frames - i)))
            let index = first + i / step
            peaks[index] = max(peaks[index], peak)
        }
    }

    /// ITU-R BS.1770, Annex 1, Tables 1 and 2. One independent double-
    /// precision K filter per channel, evaluated together in stereo.
    private struct Weighting {
        private var a = SIMD2<Double>.zero, b = SIMD2<Double>.zero
        private var c = SIMD2<Double>.zero, d = SIMD2<Double>.zero

        mutating func apply(_ x: SIMD2<Double>) -> SIMD2<Double> {
            let y = x * 1.53512485958697 + a
            a = b - x * 2.69169618940638 + y * 1.69065929318241
            b = x * 1.19839281085285 - y * 0.73248077421585
            let z = y + c
            c = d - y * 2 + z * 1.99004745483398
            d = y - z * 0.99007225036621
            return z
        }
    }
}
