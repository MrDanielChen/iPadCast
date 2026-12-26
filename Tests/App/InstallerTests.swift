import CryptoKit
import Foundation

@main struct InstallerTests {
    static func main() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let base = "https://github.com/MrDanielChen/iPadCast/releases"
        func release(_ version: String, _ digest: String, ext: String = "zip") -> UpdateChecker.Release {
            .init(version: version, page: URL(string: "\(base)/tag/v\(version)")!,
                  download: URL(string: "\(base)/download/v\(version)/iPadCast-macOS-arm64.\(ext)")!, sha256: digest)
        }
        let input = folder.appendingPathComponent("temporary")
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        func reject(_ bytes: String, _ ext: String, _ reason: UpdateChecker.DownloadProblem) async throws {
            try Data(bytes.utf8).write(to: input, options: .atomic)
            do {
                _ = try await UpdateInstaller.prepare(input, release("0.2.9", abc, ext: ext), in: folder)
                fatalError("Accepted invalid input")
            } catch let failure as UpdateChecker.DownloadProblem { precondition(failure == reason) }
        }
        try await reject("abc", "pkg", .checksum)
        try await reject("bad", "zip", .checksum)
        try await reject("abc", "zip", .archive)
        print("Rejected PKG, invalid SHA-256 and corrupt ZIP.")

        // Run again against the real distributable after packaging. No launch
        // or persistent application changes are needed for the handoff test.
        guard CommandLine.arguments.count == 3 else { return }
        let zip = URL(fileURLWithPath: CommandLine.arguments[1])
        let version = CommandLine.arguments[2]
        let sha = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        let update = release(version, sha)
        let existing = folder.appendingPathComponent("iPadCast \(version)")
        try Data("original".utf8).write(to: existing)
        let start = Date()
        try manager.copyItem(at: zip, to: input)
        let item = try await UpdateInstaller.prepare(input, update, in: folder)
        let prepared = Date()
        try await UpdateInstaller.verify(item, update)
        print("Prepare \(prepared.timeIntervalSince(start)) s, recheck \(Date().timeIntervalSince(prepared)) s")
        precondition(item.app.deletingLastPathComponent().lastPathComponent == "iPadCast \(version) (2)")
        let previous = try Data(contentsOf: existing)
        precondition(previous == Data("original".utf8))
        let metadata = try item.app.resourceValues(forKeys: [.quarantinePropertiesKey])
        precondition(metadata.quarantineProperties != nil)
        func requireRejection(_ other: UpdateChecker.Prepared, _ target: UpdateChecker.Release) async {
            do {
                try await UpdateInstaller.verify(other, target)
                fatalError("Unexpected Finder handoff")
            } catch {}
        }
        await requireRejection(item, release("0.0.1", sha))
        await requireRejection(.init(app: item.app, executableSHA256: abc), update)
        let saved = folder.appendingPathComponent("copy.app")
        try manager.moveItem(at: item.app, to: saved)
        await requireRejection(item, update)
        try manager.createSymbolicLink(at: item.app, withDestinationURL: saved)
        await requireRejection(item, update)
        try manager.removeItem(at: item.app)
        try manager.moveItem(at: saved, to: item.app)
        try Data("changed".utf8).write(to: item.app.appendingPathComponent("Contents/Resources/Translations.tsv"))
        await requireRejection(item, update)
        print("Verified real ZIP, quarantine, collision handling, version, missing app, symlink and tamper rejection.")
    }
}
