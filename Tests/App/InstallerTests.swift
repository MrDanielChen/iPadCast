import Foundation

@main struct InstallerTests {
    static func main() async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let base = "https://github.com/MrDanielChen/iPadCast/releases"
        let release = UpdateChecker.Release(version: "0.2.5", page: URL(string: "\(base)/tag/v0.2.5")!,
            download: URL(string: "\(base)/download/v0.2.5/iPadCast-macOS-arm64.pkg")!,
            sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let download = folder.appendingPathComponent("temporary")
        let existing = folder.appendingPathComponent("iPadCast-0.2.5-arm64.pkg")
        let original = Data("untouched".utf8)
        try original.write(to: existing)
        try original.write(to: download)
        do {
            _ = try await UpdateInstaller.save(download, release, in: folder)
            fatalError("Failed to reject a bad installer")
        } catch UpdateChecker.DownloadProblem.checksum {}
        try Data("abc".utf8).write(to: download)
        let result = try await UpdateInstaller.save(download, release, in: folder)
        precondition(result.lastPathComponent == "iPadCast-0.2.5-arm64 (2).pkg")
        let preserved = try Data(contentsOf: existing)
        precondition(preserved == original)
        let metadata = try result.resourceValues(forKeys: [.quarantinePropertiesKey])
        precondition(metadata.quarantineProperties != nil, "Keep macOS quarantine on the downloaded file")
        try await UpdateInstaller.verify(result, release)
        try manager.createSymbolicLink(at: download, withDestinationURL: result)
        for item in [download, URL(fileURLWithPath: download.path), folder, folder.appendingPathComponent("missing.pkg")] {
            do {
                try await UpdateInstaller.verify(item, release)
                fatalError("Only a local regular installer is valid")
            } catch UpdateChecker.DownloadProblem.checksum {}
        }
        try original.write(to: result)
        do {
            try await UpdateInstaller.verify(result, release)
            fatalError("Failed to detect replacement before launch")
        } catch UpdateChecker.DownloadProblem.checksum {}
        print("Installer SHA-256, macOS quarantine, existing files and replacement checks passed.")
    }
}
