import Foundation

/// Statistics across all channels of a decoded recording track. The displayed
/// RMS includes pauses. Peak warnings are sample peaks, not a true-peak test.
struct RecordingLevels {
    enum Result { case empty, silent, brief, low, hot, signal }

    private var count = 0
    private var audible = 0
    private var maximum = 0.0
    private var energy = 0.0

    mutating func add(_ samples: some Sequence<Float>) {
        for sample in samples where sample.isFinite {
            count += 1
            let value = abs(Double(sample))
            maximum = max(maximum, value)
            energy += value * value
            if value >= 0.00178 { audible += 1 } // −55 dBFS
        }
    }

    var peak: Double? { count == 0 ? nil : 20 * log10(max(maximum, 0.00001)) }
    var rms: Double? { count == 0 ? nil : 10 * log10(max(energy / Double(count), 1e-10)) }

    var result: Result {
        guard let peak else { return .empty }
        if peak < -55 { return .silent }
        if peak >= -1 { return .hot }
        if audible * 1_000 < count { return .brief }
        return peak < -24 ? .low : .signal
    }
}
