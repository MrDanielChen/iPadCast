import Foundation

@main
struct Integration {
    @MainActor
    static func warnings() {
        let mic = OBSAudioInput(.microphone)
        let t = ProcessInfo.processInfo.systemUptime
        mic.bind("Test", uuid: "a", link: nil, available: true)
        precondition(mic.matches(["inputUuid": "a"]))
        precondition(!mic.matches(["inputName": "Test", "inputUuid": "b"]))
        mic.update(["inputAudioTracks": ["1": false, "2": true], "inputVolumeDb": -3.0])
        mic.outputTracks = [1]
        precondition(mic.issue(recording: false) == .notRecorded)
        mic.outputTracks = [1, 2]
        precondition(mic.issue(recording: false) == nil && mic.recordedTracks == [2])
        mic.update(["inputAudioTracks": ["1": false, "2": false]])
        precondition(mic.issue(recording: false) == .noTracks)
        mic.update(["inputAudioTracks": ["1": true], "monitorType": "OBS_MONITORING_TYPE_MONITOR_ONLY"])
        precondition(mic.issue(recording: true) == .monitorOnly)
        mic.update(["monitorType": "OBS_MONITORING_TYPE_NONE", "inputVolumeDb": -100.0])
        precondition(mic.issue(recording: true) == .faderDown)
        mic.update(["inputVolumeDb": -6.0])
        mic.sample([[0.1, 0.5, 1]], at: t)
        mic.tick(at: t + 0.1)
        precondition(mic.issue(recording: true) == .inputHot)
        mic.sample([[0.2, 0.95, 0.8]], at: t + 4)
        mic.tick(at: t + 4.1)
        precondition(mic.issue(recording: true) == .hot)
        mic.tick(at: t + 13)
        precondition(mic.issue(recording: true) == .noMeter && mic.issue(recording: false) == nil)
        mic.beginCheck()
        mic.update(["inputMuted": true])
        precondition(mic.issue(recording: true) == .muted && mic.step == nil)
        mic.bind("Test", uuid: "b", link: nil, available: true)
        precondition(!mic.muted && mic.outputTracks == nil && mic.volumeDB == nil)
        mic.bind("Test", link: nil, available: false)
        precondition(mic.issue(recording: true) == .missing)
        print("Recording route, monitor, clipping, mute, signal loss and source replacement warnings OK")
    }

    @MainActor
    static func main() async throws {
        warnings()
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        let port = Int(CommandLine.arguments[2])!
        let obs = OBSController(markerDirectory: dir)
        func wait(_ label: String, timeout: Double = 4, until: () -> Bool) async throws {
            for _ in 0..<Int(timeout * 50) {
                if until() { return }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            fatalError("Timeout: \(label), \(obs.status), \(obs.message)")
        }
        obs.mark(.example)
        precondition(obs.markerFile == nil && obs.markers.isEmpty)
        obs.startTimer()
        precondition(obs.localTimer && !obs.estimated)
        try await Task.sleep(nanoseconds: 200_000_000)
        obs.mark(.example)
        obs.mark(.retake)
        obs.mark(.example)
        obs.stopTimer()
        let first = obs.markerFile!
        let text = try String(contentsOf: first, encoding: .utf8)
        precondition(text.contains("Example 1,Local") && text.contains("Example 2,Local") && text.contains("Retake,Local"))
        precondition(!obs.active && obs.markers.first!.seconds > 0.15)
        print("Offline CSV OK")
        obs.connect(port: -1, password: "")
        precondition(!obs.connecting && !obs.connected)
        obs.connect(port: port, password: "")
        try await wait("prompt for required password") { !obs.connecting && obs.status.contains("password") }
        obs.connect(port: port, password: "invalid")
        try await wait("invalid password") { !obs.connecting && obs.status.contains("Incorrect") }
        obs.connect(port: port, password: "test")
        try await wait("connect & disk") { obs.connected && obs.inputs == ["Course mic", "iPad capture"] && obs.freeGB != nil }
        precondition(abs(obs.freeGB! - 10.73741824) < 0.001)
        let mic = obs.microphone
        precondition(obs.micSources == ["Course mic"])
        obs.select("Course mic", for: mic)
        try await wait("meter and sync") { mic.syncOffset == -20 && abs((mic.reading.db ?? 0) + 6.0206) < 0.01 }
        let initial = try await obs.readMicrophone()
        precondition(initial.devices.map(\.id) == ["default", "usb"] && initial.settings.enabled.isEmpty)
        var desired = initial.settings
        desired.device = "usb"
        desired.enabled = [.compressor]
        let compressed = try await obs.applyMicrophone(desired, to: initial)
        precondition(compressed.settings == desired && !obs.busy)
        do {
            _ = try await obs.applyMicrophone(desired, to: initial)
            fatalError("Reused stale mic settings")
        } catch MicError.changed {}
        desired.speechPreset(available: compressed.available)
        let speech = try await obs.applyMicrophone(desired, to: compressed)
        precondition(speech.settings == desired && speech.noiseMethods == [.rnnoise, .speex] &&
                     speech.settings.noiseMethod == .rnnoise)
        desired.enabled.remove(.compressor)
        desired.low = -3
        desired.noiseMethod = .speex
        let adjusted = try await obs.applyMicrophone(desired, to: speech)
        precondition(adjusted.settings == desired)
        desired.enabled.insert(.compressor)
        let verified = try await obs.applyMicrophone(desired, to: adjusted)
        precondition(verified.settings == desired && !obs.busy)
        print("OBS microphone device, stale settings, noise reduction, EQ, compressor and readback OK")
        obs.setSyncOffset(-951, for: mic)
        precondition(obs.message.contains("Offset range"))
        obs.setSyncOffset(84, for: mic)
        precondition(mic.offsetChange == .applying)
        obs.setSyncOffset(83, for: mic) // A duplicate click during readback must be ignored.
        try await wait("mismatched sync readback") { mic.offsetChange == .failed(84) && mic.syncOffset == -21 }
        obs.setSyncOffset(83, for: mic)
        try await wait("set sync") { mic.syncOffset == 83 && mic.offsetChange == .verified(83) }
        obs.startCheck(mic)
        try await wait("mic check", timeout: 9) { mic.report?.advice == .inRange }
        precondition((mic.report?.roomLevel ?? 0) < -65 && mic.suggestedDB == nil)
        let ipad = obs.iPadAudio
        obs.select("Course mic", for: ipad)
        precondition(ipad.name.isEmpty)
        obs.select("iPad capture", for: ipad)
        try await wait("iPad right channel, tracks and volume") {
            abs((ipad.reading.db ?? 0) + 21.9794) < 0.01 && ipad.volumeDB == -8 && ipad.syncOffset == 0 &&
            mic.tracks == [1, 2] && ipad.tracks == [1, 3] && mic.recordedTracks == [2] && ipad.recordedTracks == [3]
        }
        obs.setSyncOffset(-180, for: ipad)
        try await wait("independent offsets") {
            ipad.syncOffset == -180 && ipad.offsetChange == .verified(-180) && mic.offsetChange == .verified(83)
        }
        obs.select("", for: mic)
        precondition(mic.reading.db == nil && mic.report == nil && mic.syncOffset == nil &&
                     mic.offsetChange == .idle && ipad.reading.db != nil)
        obs.startCheck(ipad)
        try await wait("iPad check", timeout: 7) { ipad.report?.advice == .low && ipad.suggestedDB == -2 }
        obs.adjust(ipad)
        obs.adjust(ipad)
        try await wait("adjust") { ipad.volumeDB == -2 && ipad.undoDB == -8 && !ipad.adjusting }
        precondition(obs.microphone.volumeDB == nil && ipad.suggestedDB == nil)
        obs.adjust(ipad, undo: true)
        try await wait("undo") { ipad.volumeDB == -8 && ipad.undoDB == nil && !ipad.adjusting }
        obs.select("", for: ipad)
        precondition(ipad.issue(recording: true, playbackMuted: true) == nil)
        obs.select("Course mic", for: mic)
        obs.select("iPad capture", for: ipad)
        try await wait("both meters re-enabled") { mic.reading.db != nil && ipad.reading.db != nil }
        do {
            _ = try await obs.applyMicrophone(desired, to: verified)
            fatalError("Reused old settings after switching back to the same name")
        } catch MicError.changed {}
        obs.startCheck(obs.microphone)
        precondition(obs.microphone.step?.phase == .room)
        print("Authentication, both meters, disk, independent sync and reversible level check OK")
        obs.startRecording()
        obs.startRecording()  // A double click must not queue duplicate commands.
        try await wait("record") { obs.recording && !obs.busy && obs.elapsed > 0.1 }
        precondition(!obs.localTimer && obs.markers.isEmpty && obs.microphone.step == nil)
        obs.startCheck(ipad)
        precondition(ipad.step == nil)
        do {
            _ = try await obs.applyMicrophone(desired, to: verified)
            fatalError("Allowed a device edit during recording")
        } catch MicError.unavailable {}
        obs.mark(.example)
        try await wait("chapter accepted") { obs.message.contains("accepted the chapter") }
        let second = obs.markerFile!
        precondition(first != second)
        obs.togglePause()
        try await wait("pause") { obs.paused && !obs.busy && ipad.muted }
        precondition(!mic.muted)
        let paused = obs.elapsed
        obs.mark(.mistake)
        try await Task.sleep(nanoseconds: 350_000_000)
        precondition(obs.markers.count == 1 && obs.elapsed == paused)
        obs.togglePause()
        try await wait("resume") { !obs.paused && !obs.busy && !ipad.muted }
        obs.mark(.mistake)
        try await wait("chapter rejected") { obs.message.contains("CSV only") }
        let csv = try String(contentsOf: second, encoding: .utf8)
        precondition(csv.contains("Example 1,OBS") && csv.contains("Slip,OBS"))
        try await wait("mute") { mic.issue(recording: true) == .muted }
        print("Chapters, sidecar fallback, pause and mute OK")
        obs.mark(.retake) // Mock server closes connection.
        try await wait("lost connection") { obs.localTimer && obs.connecting }
        precondition(obs.estimated && !obs.recording)
        obs.mark(.example)
        let fallback = try String(contentsOf: second, encoding: .utf8)
        precondition(fallback.contains("Example 2,Estimated"))
        try await wait("reconnected") { obs.connected && !obs.localTimer && obs.recording }
        precondition(!obs.estimated && obs.markerFile == second && obs.markers.count == 4)
        try await wait("silence", timeout: 10) { mic.issue(recording: true) == .silent && ipad.reading.quiet }
        precondition(ipad.issue(recording: true) == nil)
        precondition(ipad.issue(recording: true, playing: true) == .silent)
        precondition(ipad.issue(recording: true, playbackMuted: true) == .playbackMuted)
        obs.stopRecording()
        try await wait("stopped") { !obs.recording && !obs.busy }
        obs.disconnect()
        precondition(!obs.active && !obs.connected && mic.syncOffset == nil)
        print("Reconnection, 8s silence alarm and stop OK")
        let blocked = OBSController(markerDirectory: first)
        blocked.startTimer()
        blocked.mark(.retake)
        precondition(blocked.markerFile == nil && blocked.message.contains("failed"))
        blocked.stopTimer()
        print("Write failure reported OK")
    }
}
