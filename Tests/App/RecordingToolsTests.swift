import Foundation

@main enum RecordingToolsTests {
    @MainActor static func main() throws {
        let silent = SoundMeter.Reading(quiet: true)
        let hot = SoundMeter.Reading(inputHot: true)
        let combined = RecordingAlert.live(mic: hot, pad: silent, dropped: true, paused: false)
        precondition(combined == [.silent(.iPad), .dropped, .overload(.microphone)])
        precondition(RecordingAlert.live(mic: silent, pad: silent, dropped: true, paused: true).isEmpty)
        precondition(RecordingAlert.live(mic: nil, pad: nil, dropped: false, paused: false).isEmpty)
        precondition(RecordingAlert.saved(silent: [.microphone, .iPad], mix: .silent, verifying: false,
                                          normalizationFailed: true) == [.silent(.microphone), .silent(.iPad), .normalization])
        precondition(RecordingAlert.saved(silent: [], mix: .signal, verifying: false, normalizationFailed: false).isEmpty)
        precondition(RecordingAlert.saved(silent: [], mix: nil, verifying: true, normalizationFailed: false).isEmpty)
        precondition(RecordingAlert.saved(silent: [], mix: nil, verifying: false, normalizationFailed: false) == [.notVerified])
        precondition(RecordingAlert.saved(silent: [], mix: .hot, verifying: false, normalizationFailed: false) == [.mix(.hot)])

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var now = 100.0
        let timer = MarkerTimer(directory: root, now: { now })
        timer.mark(.example)
        precondition(timer.markers.isEmpty)
        timer.start()
        now += 1.25
        timer.mark(.example)
        let file = timer.markerFile!
        timer.togglePause()
        now += 300
        timer.mark(.mistake)
        precondition(timer.markers.count == 1 && timer.elapsed == 1.25)
        timer.togglePause()
        now += 1.5
        timer.mark(.retake)
        timer.mark(.example)
        timer.stop()
        precondition(timer.elapsed == 2.75 && timer.time == "00:00:02" && !timer.active)
        precondition(timer.markers.map(\.title) == ["Example 1", "Retake", "Example 2"])
        let csv = try String(contentsOf: file, encoding: .utf8)
        precondition(csv.contains("00:00:02.750,2750,Retake,Local") && !csv.contains("Slip"))
        timer.start()
        precondition(timer.markers.isEmpty && timer.markerFile == nil)
        timer.mark(.example)
        timer.stop()
        precondition(timer.markers.first?.title == "Example 1" && timer.markerFile != file)

        let blocked = root.appendingPathComponent("blocked")
        try Data().write(to: blocked)
        precondition(MarkerKind.allCases.map(\.rawValue) == ["1", "2", "3"])
        precondition(RecordingMarker.clock(360_000) == "100:00:00")
        var log = MarkerLog(directory: blocked)
        log.append(.example, seconds: 59.9998, source: "iPadCast")
        log.append(.mistake, seconds: 60.1, source: "iPadCast")
        log.save()
        precondition(log.writeFailed && log.markers.map(\.kind) == [.example, .mistake])
        log.save(in: root)
        let recovered = log.file!
        log.append(.example, seconds: 61, source: "iPadCast")
        log.save()
        precondition(!log.writeFailed && log.file == recovered)
        let contents = try String(contentsOf: recovered, encoding: .utf8)
        precondition(contents.contains("00:01:00.000,60000,Example 1,iPadCast\r\n"))
        precondition(contents.hasSuffix("00:01:01.000,61000,Example 2,iPadCast\r\n"))
        let retry = MarkerTimer(directory: blocked)
        retry.start()
        retry.mark(.mistake)
        retry.stop()
        retry.start()
        precondition(retry.writeFailed && !retry.active && retry.markers.count == 1)
        try FileManager.default.removeItem(at: blocked)
        retry.save()
        precondition(!retry.writeFailed && retry.markerFile != nil)
        print("Local CSV timing, pause, retry, session reset and prioritized audio warnings passed.")
    }
}
