import Foundation

@main
struct SoundCheckTests {
    static func level(_ peak: Double, room: Double? = nil, input: Double? = nil) -> SoundLevel {
        let amplitude = pow(10, peak / 20)
        return SoundLevel([[0, 0, 0], [room ?? amplitude / 3, amplitude, input ?? amplitude]])!
    }

    static func mic(_ peak: Double, noise: Double = 0.0002, input: Double? = nil,
                    events: Int = 100) -> SoundCheck.Report {
        var test = SoundCheck(source: .microphone, start: 100)
        for i in 0..<40 { test.receive(level(-55, room: noise), at: 100 + Double(i) / 20) }
        for i in 0..<events { test.receive(level(peak, input: input), at: 102 + Double(i) / 20) }
        return test.report()
    }

    static func main() async {
        precondition(SoundLevel([]) == nil && SoundLevel([[1], []]) == nil)
        precondition(SoundLevel([[0, -.infinity], [1, -0.1], [0, .nan]]) == nil)
        let stereo = SoundLevel([[0.1, 0.25, 1], [0.2, 0.5, 0.2]])!
        precondition(abs(stereo.peak + 6.0206) < 0.001 && stereo.inputPeak == 0)
        let local = SoundLevel(magnitude: 0.2, peak: 0.5, inputPeak: 1)!
        precondition(local.peak == stereo.peak && local.magnitude == stereo.magnitude && local.inputPeak == stereo.inputPeak)
        precondition(SoundLevel(magnitude: 0, peak: .nan, inputPeak: 1) == nil)
        precondition(RecordingGain.inputPeak(32767.0 / 32768) == 1 && RecordingGain.inputPeak(-1) == 1)
        precondition(RecordingGain.inputPeak(0.5) == 0.5)
        precondition(RecordingGain.clamp(-90, to: RecordingGain.pad) == -36)
        precondition(RecordingGain.clamp(9, to: RecordingGain.pad) == 6)
        precondition(RecordingGain.clamp(-30, to: RecordingGain.voice) == -24)
        precondition(RecordingGain.clamp(40, to: RecordingGain.voice) == 18)
        let stages = SoundCheck(source: .microphone, start: 0)
        let sample = 1.0 / 48_000
        precondition(stages.step(at: 2 - sample)?.phase == .room && stages.step(at: 2)?.phase == .speech)
        precondition(stages.step(at: 7 - sample)?.secondsLeft == 1 && stages.step(at: 7) == nil)
        precondition(SoundSource.iPad.checkFrames == 240_000 && SoundSource.microphone.checkFrames == 336_000)
        var meter = SoundMeter(now: 0)
        precondition(meter.read(at: 1).db == nil)
        meter.receive(stereo, at: 1.1)
        meter.receive(level(-40), at: 1.2)
        let hold = meter.read(at: 1.25)
        precondition(hold.db == stereo.peak && hold.inputHot && !hold.hot)
        meter.receive(level(-0.5, input: 0.4), at: 1.3)
        precondition(meter.read(at: 1.5).hot)
        precondition(meter.read(at: 2.5).db == nil)
        precondition(!meter.read(at: 4.5).hot && !meter.read(at: 9.2).quiet)
        meter.receive(SoundLevel([[0, 0, 1]])!, at: 9.31)
        let quiet = meter.read(at: 9.32)
        precondition(quiet.quiet && quiet.db == -100)
        meter.receive(level(-54), at: 9.4)
        precondition(!meter.read(at: 9.5).quiet)

        let phases = SoundCheck(source: .microphone, start: 1)
        precondition(phases.step(at: 1)?.phase == .room && phases.step(at: 2)?.secondsLeft == 1)
        precondition(phases.step(at: 3)?.phase == .speech && phases.step(at: 3)?.secondsLeft == 5)
        precondition(phases.step(at: 8) == nil)
        precondition(mic(-20, events: 0).advice == .noMeter)
        precondition(mic(-100).advice == .noSignal)
        precondition(mic(-5, events: 1).advice == .tooBrief)
        precondition(mic(-8, events: 42).advice == .noMeter)
        precondition(mic(-8, input: 1).advice == .reduceInput)
        precondition(mic(-8, input: 1).adjustment == nil)
        precondition(mic(-24, noise: 0.015).advice == .noisyRoom)
        precondition(mic(-24, noise: 0.015).adjustment == nil)
        let fan = mic(-10, noise: 0.01)
        precondition(fan.advice == .background && fan.roomLevel == -40 && fan.adjustment == nil)
        precondition(mic(-43).advice == .low && mic(-43).adjustment == nil)
        precondition(mic(-22).adjustment == 6 && mic(-14).adjustment == 5)
        precondition(mic(-2).advice == .high && mic(-2).adjustment == -7)
        precondition(mic(-9).advice == .inRange && mic(-9).adjustment == nil)
        var clip = SoundCheck(source: .iPad, start: 50)
        precondition(clip.step(at: 50)?.phase == .playback)
        for i in 0..<100 { clip.receive(level(-16), at: 50 + Double(i) / 20) }
        clip.receive(level(0), at: 55.1)
        precondition(clip.report().advice == .inRange)
        var interrupted = SoundCheck(source: .iPad, start: 0)
        for i in 0..<100 where !(25...60).contains(i) {
            interrupted.receive(level(-14), at: Double(i) / 20)
        }
        precondition(interrupted.report().advice == .noMeter)
        var tap = SoundCheck(source: .microphone, start: 0)
        for i in 0..<140 {
            tap.receive(level(i == 78 ? -10 : -65), at: Double(i) / 20)
        }
        precondition(tap.report().advice == .tooBrief)
        print("Sound check, pre/post-fader peaks, signal loss, room noise and gain limits passed.")

        func profile(_ mode: String, _ settings: [String: String], expected: [Int]?) async {
            let tracks = await RecordingTracks.read { section, key in
                if section == "Output" && key == "Mode" { return mode }
                precondition(section == (mode == "Advanced" ? "AdvOut" : "SimpleOutput"))
                return settings[key]
            }
            precondition(tracks == expected)
        }
        await profile("Advanced", ["RecType": "Standard", "RecFormat2": "hybrid_mov", "RecTracks": "37"],
                      expected: [1, 3, 6])
        await profile("Advanced", ["RecType": "FFmpeg", "RecTracks": "1"], expected: nil)
        await profile("Advanced", ["RecType": "Standard", "RecFormat2": "flv", "FLVTrack": "3"], expected: [3])
        await profile("Simple", ["RecQuality": "Stream", "RecTracks": "7"], expected: [1])
        await profile("Simple", ["RecQuality": "HQ", "RecFormat2": "mkv", "RecTracks": "6"], expected: [2, 3])
        await profile("Simple", ["RecQuality": "Lossless", "RecTracks": "63"], expected: [1, 2, 3, 4, 5, 6])
        for mask in ["0", "64", "invalid"] {
            await profile("Simple", ["RecQuality": "Lossless", "RecTracks": mask], expected: nil)
        }
        await profile("Unknown", [:], expected: nil)
        print("Simple, advanced, single-track and unsupported recording profiles passed.")
    }
}
