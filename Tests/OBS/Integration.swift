import Foundation

@main
struct Integration {
    @MainActor
    static func main() async throws {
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
        try await wait("connect & disk") { obs.connected && obs.inputs == ["Course mic"] && obs.freeGB != nil }
        precondition(abs(obs.freeGB! - 10.73741824) < 0.001)
        obs.selectedInput = "Course mic"
        try await wait("meter and sync") { obs.syncOffset == -20 && abs((obs.levelDB ?? 0) + 6.0206) < 0.01 }
        obs.setSyncOffset(-951)
        precondition(obs.message.contains("Offset range"))
        obs.setSyncOffset(83)
        try await wait("set sync") { obs.syncOffset == 83 }
        print("Authentication, input selection, meter, disk and sync OK")
        obs.startRecording()
        obs.startRecording()  // A double click must not queue duplicate commands.
        try await wait("record") { obs.recording && !obs.busy && obs.elapsed > 0.1 }
        precondition(!obs.localTimer && obs.markers.isEmpty)
        obs.mark(.example)
        try await wait("chapter accepted") { obs.message.contains("accepted the chapter") }
        let second = obs.markerFile!
        precondition(first != second)
        obs.togglePause()
        try await wait("pause") { obs.paused && !obs.busy }
        let paused = obs.elapsed
        obs.mark(.mistake)
        try await Task.sleep(nanoseconds: 350_000_000)
        precondition(obs.markers.count == 1 && obs.elapsed == paused)
        obs.togglePause()
        try await wait("resume") { !obs.paused && !obs.busy }
        obs.mark(.mistake)
        try await wait("chapter rejected") { obs.message.contains("CSV only") }
        let csv = try String(contentsOf: second, encoding: .utf8)
        precondition(csv.contains("Example 1,OBS") && csv.contains("Slip,OBS"))
        try await wait("mute") { obs.silent }
        print("Chapters, sidecar fallback, pause and mute OK")
        obs.mark(.retake) // Mock server closes connection.
        try await wait("lost connection") { obs.localTimer && obs.connecting }
        obs.mark(.example)
        let fallback = try String(contentsOf: second, encoding: .utf8)
        precondition(fallback.contains("Example 2,Estimated"))
        try await wait("reconnected") { obs.connected && !obs.localTimer && obs.recording }
        precondition(obs.markerFile == second && obs.markers.count == 4)
        try await wait("silence", timeout: 10) { obs.silent }
        obs.stopRecording()
        try await wait("stopped") { !obs.recording && !obs.busy }
        obs.disconnect()
        precondition(!obs.active && !obs.connected && obs.syncOffset == nil)
        print("Reconnection, 8s silence alarm and stop OK")
        let blocked = OBSController(markerDirectory: first)
        blocked.startTimer()
        blocked.mark(.retake)
        precondition(blocked.markerFile == nil && blocked.message.contains("failed"))
        blocked.stopTimer()
        print("Write failure reported OK")
    }
}
