import Foundation

/// Only idle controls cross an update. Never encode a recording, a Tune
/// preview or a running timer. Keep the old external key for the marker tab.
struct UpdateSession: Codable, Equatable {
    let movie, movieSound, waveSound, keepSources, external, inspector: Bool

    // Earlier releases saved only the open/closed flag.
    var folded: Bool? = nil

    static let willRelaunch = Notification.Name("iPadCastWillRelaunchForUpdate")
    private static let key = "updateSession"
    private struct Pending: Codable {
        let targetBuild: String
        let saved: Date
        let session: UpdateSession
    }

    @MainActor static func prepareForRelaunch(targetBuild: String) {
        // The window owns the mode and inspector. Collect both synchronously
        // while the view is still mounted, before Sparkle asks the app to quit.
        guard !targetBuild.isEmpty, targetBuild != Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return }
        NotificationCenter.default.post(name: willRelaunch, object: targetBuild)
    }

    func save(for targetBuild: String, defaults: UserDefaults = .standard, now: Date = Date()) {
        let pending = Pending(targetBuild: targetBuild, saved: now, session: self)
        if let data = try? JSONEncoder().encode(pending) { defaults.set(data, forKey: Self.key) }
    }

    static func consume(build: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                        defaults: UserDefaults = .standard, now: Date = Date()) -> UpdateSession? {
        guard let data = defaults.data(forKey: key) else { return nil }
        // A failed update or a later manual launch must not replay old choices.
        defaults.removeObject(forKey: key)
        guard let pending = try? JSONDecoder().decode(Pending.self, from: data),
              pending.targetBuild == build, (0..<600).contains(now.timeIntervalSince(pending.saved)) else { return nil }
        return pending.session
    }
}
