import Foundation

@main struct UpdateSessionTests {
    @MainActor static func main() {
        let suite = "iPadCast.UpdateSessionTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSinceReferenceDate: 1234)
        let current = "19", next = "20"
        func launch(_ build: String = "20", after seconds: TimeInterval = 1) -> UpdateSession? {
            UpdateSession.consume(build: build, defaults: defaults, now: now.addingTimeInterval(seconds))
        }

        precondition(launch() == nil)
        for mask in 0..<64 {
            let session = UpdateSession(movie: mask & 1 != 0, movieSound: mask & 2 != 0, waveSound: mask & 4 != 0,
                                        keepSources: mask & 8 != 0, external: mask & 16 != 0, inspector: mask & 32 != 0)
            session.save(for: next, defaults: defaults, now: now)
            precondition(launch() == session)
            precondition(launch() == nil)
        }

        // Older builds omit the optional rail preference. Also test both
        // explicit states from the first build with collapsible tools.
        for folded in [false, true] {
            let rail = UpdateSession(movie: true, movieSound: true, waveSound: false,
                                     keepSources: false, external: false, inspector: true, folded: folded)
            rail.save(for: next, defaults: defaults, now: now)
            precondition(launch() == rail)
        }

        let session = UpdateSession(movie: true, movieSound: false, waveSound: false,
                                    keepSources: false, external: false, inspector: true)
        let observer = NotificationCenter.default.addObserver(forName: UpdateSession.willRelaunch,
                                                              object: nil, queue: nil) { event in
            session.save(for: event.object as! String, defaults: UserDefaults(suiteName: suite)!, now: now)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        UpdateSession.prepareForRelaunch(targetBuild: next)
        precondition(launch() == session)
        session.save(for: next, defaults: defaults, now: now)
        precondition(launch(current) == nil && launch() == nil)
        session.save(for: next, defaults: defaults, now: now)
        precondition(launch(after: 601) == nil && launch() == nil)
        defaults.set(Data("invalid".utf8), forKey: "updateSession")
        precondition(launch() == nil && defaults.object(forKey: "updateSession") == nil)
        print("One-time update relaunch settings, build mismatch, expiry and invalid data passed.")
    }
}
