import Foundation

/// Only the take queue adds events. Keep a short local history across launches
/// so an interrupted recording can be diagnosed even after the app has quit.
struct RecordingDiagnostics {
    enum Outcome: String {
        case interrupted, continuedInNewFile, couldNotContinue, savedAfterRecovery, savedPartial, failed
    }

    let defaults: UserDefaults
    private static let key = "recordingDiagnosticEvents"
    private static let limit = 20

    private static var environment: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "dev"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "iPadCast \(version) (\(build)), macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }

    // No plan, URLs, device names, userInfo or descriptions reach the log.
    func record(_ outcome: Outcome, frames: Int, reason: TakeResult.Interruption? = nil, error: Error? = nil) {
        var fields = [ISO8601DateFormatter().string(from: Date()), Self.environment,
                      "elapsed_ms=\(frames / 48)", "outcome=\(outcome.rawValue)"]
        if let reason { fields.append("reason=\(reason)") }
        if let error { fields.append("error=\(MovieRecovery.diagnostic(error))") }
        var events = defaults.stringArray(forKey: Self.key) ?? []
        events.append(fields.joined(separator: " | "))
        defaults.set(Array(events.suffix(Self.limit)), forKey: Self.key)
    }

    static func report(defaults: UserDefaults = .standard) -> String {
        let events = defaults.stringArray(forKey: key) ?? []
        let header = "iPadCast recording diagnostics (UTC)\n\(environment)\n"
        return header + (events.isEmpty ? "No recording incidents logged." : events.joined(separator: "\n")) + "\n"
    }
}
