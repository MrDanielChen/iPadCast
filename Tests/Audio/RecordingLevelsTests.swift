import Foundation

@main
struct RecordingLevelsTests {
    static func main() {
        var levels = RecordingLevels()
        let buffer: [Float] = [0, 0, 1]
        levels.add(buffer.prefix(2))
        precondition(levels.peak == -100, "Stale samples must not affect a shorter block")
        levels = RecordingLevels()
        levels.add([.nan, .infinity, -.infinity])
        precondition(levels.result == .empty && levels.rms == nil && levels.peak == nil)
        levels.add([Float](repeating: 0, count: 48_000))
        precondition(levels.result == .silent && levels.peak == -100 && levels.rms == -100)
        levels.add([-0.2])
        precondition(levels.result == .brief)
        levels.add([Float](repeating: -0.9, count: 1_024))
        precondition(levels.result == .hot)

        levels = RecordingLevels()
        levels.add([0.0009, -0.001])
        precondition(levels.result == .silent)
        levels.add([0.02, -0.03])
        precondition(levels.result == .low)

        // Two channels interleaved, a half-scale sine on the right only.
        levels = RecordingLevels()
        for _ in 0..<100 {
            levels.add([0, 0, 0, 0.5, 0, 0, 0, -0.5])
        }
        precondition(levels.result == .signal)
        precondition(abs(levels.peak! + 6.0206) < 0.0001)
        precondition(abs(levels.rms! + 12.0412) < 0.0001)
        print("Recorded sample peaks, RMS, missing audio, silence, short bursts and clipping checks passed.")
    }
}
