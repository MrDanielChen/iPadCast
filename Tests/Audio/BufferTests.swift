import Foundation

@main
struct BufferTests {
    // Exercise the same frame reservations and clock controller as the player.
    // This simulates a render clock, not AVAudioEngine or a physical output device.
    static func simulate(_ mode: AudioBuffering, packet: Int, seconds: Int, ppm: Double = 0,
                         stall: Double = 0, regulate: Bool = true) -> (Int, Double, Int) {
        var buffer = PlaybackBuffer(mode)
        var clock = PlaybackClock()
        var previous = 0.0, fraction = 0.0, starved = 0.0, rate = 1.0
        var playing = false, dropped = 0
        let sourceRate = 44_100 * (1 + ppm * 1e-6)
        for index in 0..<(seconds * 44_100 / packet) {
            let due = Double(index * packet) / sourceRate
            let arrival = due >= 1 && due < 1 + stall ? 1 + stall : due
            if playing {
                let demand = (arrival - previous) * 44_100 * rate + fraction
                let used = min(buffer.frames, Int(demand))
                buffer.rendered(used)
                fraction = demand - Double(used)
                if fraction >= 1 {
                    starved += fraction
                    fraction = 0
                    playing = false
                }
            }
            previous = arrival
            guard let slot = buffer.reserve(packet, timestamp: UInt32(truncatingIfNeeded: index * packet)) else {
                dropped += 1
                continue
            }
            if !playing {
                playing = slot.depth >= mode.startFrames
                clock = PlaybackClock()
                rate = 1
            } else if regulate && mode == .recording, let next = clock.rate(depth: slot.depth, count: packet) {
                precondition((0.99899...1.00101).contains(next))
                rate = Double(next)
            }
            precondition(buffer.frames <= mode.capacity)
        }
        return (dropped, starved / 44.1, buffer.frames)
    }

    static func main() {
        let live = simulate(.live, packet: 480, seconds: 3, stall: 0.15)
        print("Live with 150 ms stall: \(live.0) drops, \(Int(live.1)) ms starved")
        precondition(live.0 > 0 && live.1 > 100)
        let drifting = simulate(.recording, packet: 480, seconds: 3600, ppm: 100, regulate: false)
        precondition(drifting.0 > 0)
        for frames in [352, 480, 1024] {
            for ppm in [-100.0, -50, 0, 50, 100] {
                let (drops, gap, depth) = simulate(.recording, packet: frames, seconds: 3600, ppm: ppm, stall: 0.15)
                print("Recording \(frames) frames, \(Int(ppm)) ppm, 150 ms stall: \(drops) drops, \(gap) ms starved, \(depth) frames left")
                precondition(drops == 0 && gap == 0 && abs(depth - AudioBuffering.recording.startFrames) < 1600)
            }
            // A 150 ms transport burst fits even if the worker is busy throughout.
            precondition(AudioBuffering.recording.packetLimit * frames > 6615)
        }

        var buffer = PlaybackBuffer(.recording)
        let wrap = UInt32.max - 479
        let first = buffer.reserve(480, timestamp: wrap)!
        precondition(first.first && first.padding == 0 && buffer.frames == 480)
        precondition(buffer.reserve(480, timestamp: 0)!.padding == 0)
        precondition(buffer.reserve(480, timestamp: 960)!.padding == 480)
        precondition(buffer.frames == 1920)
        precondition(buffer.reserve(480, timestamp: 240)!.padding == 0)
        precondition(buffer.reserve(480, timestamp: 100_000)!.padding == 0)
        precondition(buffer.reserve(17_640, timestamp: nil) == nil)
        buffer.rendered(buffer.frames)
        precondition(buffer.reserve(480, timestamp: 101_440)!.padding == 0)
        precondition(buffer.reserve(17_160, timestamp: nil)!.depth == 17_640)
        precondition(buffer.reserve(1, timestamp: nil) == nil)
        var normal = PlaybackBuffer(.live)
        precondition(normal.reserve(960, timestamp: 0)!.depth == 960)
        precondition(normal.reserve(480, timestamp: 1440)!.padding == 0)
        precondition(normal.reserve(4608, timestamp: nil) == nil)
        var signal = PlaybackActivity()
        signal.heard(at: 0)
        precondition(!signal.sustained(at: 0.4))
        signal.heard(at: 1)
        signal.heard(at: 2)
        precondition(signal.sustained(at: 2.1) && !signal.sustained(at: 3.1))
        signal.heard(at: 3.2)
        precondition(!signal.sustained(at: 3.3))
        print("Playback startup, capacity, timestamps, gaps and activity passed.")
    }
}
