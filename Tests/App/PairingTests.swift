import Foundation

@main struct PairingTests {
    static func main() throws {
        precondition(receiverLabel("  Studio Mac  ") == "Studio Mac")
        precondition(receiverLabel("") == "iPadCast")
        precondition(receiverLabel(String(repeating: "🖥", count: 20)).utf8.count == 48)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = PairingStore(directory: tmp)
        let initial = try store.prepare()
        precondition(!store.trusted("unregistered"))
        try store.register("fixture-a")
        try store.register("fixture-b")
        let second = PairingStore(directory: tmp)
        let reloaded = try second.prepare()
        precondition(initial.count == 6 && initial == reloaded && (initial[0] & 3) == 2)
        precondition(second.trusted("fixture-a") && second.trusted("fixture-b") && !second.trusted("unregistered"))
        let files = try FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)
        for item in [tmp] + files {
            let attrs = try FileManager.default.attributesOfItem(atPath: item.path)
            precondition((attrs[.posixPermissions] as! NSNumber).intValue & 0o077 == 0)
        }
        print("Computer-name labels, persistent receiver ID, multiple registrations and private permissions passed.")
    }
}
