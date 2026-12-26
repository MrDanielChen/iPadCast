import AppKit
import Combine
import CryptoKit

/// A disposable host for Scripts/test-sparkle.sh. No receiver or user app is launched.
@main @MainActor final class SparkleSmoke: NSObject, NSApplicationDelegate {
    private let root = Bundle.main.bundleURL.deletingLastPathComponent()
    private let updates = UpdateChecker(installedVersion: "0.2.9")
    private var driver: SparkleUpdate?
    private var subscriptions = Set<AnyCancellable>()
    private let choices = UpdateSession(movie: false, movieSound: false, waveSound: true,
                                        keepSources: true, external: false, inspector: true)

    static func main() throws {
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--fixture-key" {
            let key = Curve25519.Signing.PrivateKey()
            try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments[2]),
                                                               options: .withoutOverwriting)
            print(key.publicKey.rawRepresentation.base64EncodedString())
            return
        }
        precondition(Bundle.main.bundleIdentifier?.hasPrefix("org.example.SparkleSmoke.") == true)
        let delegate = SparkleSmoke()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let info = Bundle.main.infoDictionary!
        let defaults = UserDefaults.standard
        let pid = Int(getpid())
        try! String(pid).write(to: root.appendingPathComponent("pid"), atomically: true, encoding: .utf8)
        if info["CFBundleVersion"] as? String == "19" {
            let first = defaults.integer(forKey: "firstPID")
            let restored = first > 0 && first != pid && defaults.string(forKey: "sentinel") == Bundle.main.bundleIdentifier
                && UpdateSession.consume() == choices && UpdateSession.consume() == nil
            finish(restored ? "restarted" : "lost session")
            return
        }
        precondition(info["CFBundleVersion"] as? String == "18" && defaults.object(forKey: "firstPID") == nil)
        defaults.set(pid, forKey: "firstPID")
        defaults.set(Bundle.main.bundleIdentifier, forKey: "sentinel")
        let feed = URL(string: info["SUFeedURL"] as! String)!
        precondition(feed.host == "127.0.0.1" && feed.scheme == "http")
        let archive = feed.deletingLastPathComponent().appendingPathComponent("iPadCast-macOS-arm64.zip")
        let digest = try! String(contentsOf: root.appendingPathComponent("sha256"), encoding: .utf8)
        NotificationCenter.default.publisher(for: UpdateSession.willRelaunch).sink { [choices] event in
            choices.save(for: event.object as! String)
        }.store(in: &subscriptions)
        updates.$installation.sink { [weak self] stage in
            guard let self else { return }
            try! Data().write(to: self.root.appendingPathComponent(String(describing: stage)))
            if stage == .failed || stage == .busy {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.finish(String(describing: stage)) }
            }
        }.store(in: &subscriptions)
        driver = SparkleUpdate(updates: updates, canRestart: { [root] in
            !FileManager.default.fileExists(atPath: root.appendingPathComponent("occupied").path)
        })
        driver!.start(.init(version: "0.2.10", page: feed, download: archive, sha256: digest))
    }

    private func finish(_ result: String) {
        try! result.write(to: root.appendingPathComponent("result"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
}
