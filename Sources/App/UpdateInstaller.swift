import CoreServices
import CryptoKit
import Darwin
import Foundation

/// Prepare a verified app for a Finder replacement. Never open a package, run
/// a downloaded executable or change the currently running app bundle.
enum UpdateInstaller {
    typealias Release = UpdateChecker.Release
    typealias Prepared = UpdateChecker.Prepared
    typealias Failure = UpdateChecker.DownloadProblem

    static func download(_ release: Release) async throws -> Prepared {
        guard release.hasArchive, let url = release.download else { throw Failure.checksum }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpShouldHandleCookies = false
        request.setValue("iPadCast", forHTTPHeaderField: "User-Agent")
        let (temporary, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              UpdateChecker.isAssetResponse(response.url) else { throw Failure.network }
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            throw Failure.save
        }
        return try await prepare(temporary, release, in: downloads)
    }

    static func prepare(_ temporary: URL, _ release: Release, in folder: URL) async throws -> Prepared {
        guard release.hasArchive, let source = release.download, let expected = release.sha256,
              temporary.isFileURL, folder.isFileURL else { throw Failure.checksum }
        let manager = FileManager.default
        let work: URL
        do {
            work = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                   appropriateFor: folder, create: true)
        } catch { throw Failure.save }
        defer { try? manager.removeItem(at: work) }
        let archive = work.appendingPathComponent("update.zip")
        let stage = work.appendingPathComponent("Update", isDirectory: true)
        let app = stage.appendingPathComponent("iPadCast.app", isDirectory: true)
        let quarantine: [String: Any] = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
            kLSQuarantineOriginURLKey as String: release.page,
            kLSQuarantineDataURLKey as String: source
        ]
        do {
            try manager.moveItem(at: temporary, to: archive)
            try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        } catch { throw Failure.save }
        guard try digest(archive) == expected else { throw Failure.checksum }
        try (archive as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
        try run("/usr/bin/ditto", ["-x", "-k", "--qtn", archive.path, stage.path])
        guard try manager.contentsOfDirectory(atPath: stage.path) == ["iPadCast.app"],
              try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
        else { throw Failure.archive }
        // Preserve normal macOS first-open handling even if the source ZIP
        // contains no extended attributes.
        try (app as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
        let hash = try inspect(app, release)
        do {
            try manager.createSymbolicLink(atPath: stage.appendingPathComponent("Applications").path,
                                           withDestinationPath: "/Applications")
            for n in 1...100 {
                let suffix = n == 1 ? "" : " (\(n))"
                let destination = folder.appendingPathComponent("iPadCast \(release.version)\(suffix)", isDirectory: true)
                do {
                    try manager.moveItem(at: stage, to: destination)
                    return Prepared(app: destination.appendingPathComponent("iPadCast.app", isDirectory: true),
                                    executableSHA256: hash)
                } catch CocoaError.fileWriteFileExists { continue }
            }
            throw Failure.save
        } catch { throw Failure.save }
    }

    static func verify(_ item: Prepared, _ release: Release) async throws {
        guard try inspect(item.app, release) == item.executableSHA256,
              try FileManager.default.destinationOfSymbolicLink(
                atPath: item.app.deletingLastPathComponent().appendingPathComponent("Applications").path
              ) == "/Applications" else { throw Failure.archive }
    }

    private static func inspect(_ app: URL, _ release: Release) throws -> String {
        let values = try URL(fileURLWithPath: app.path).resourceValues(
            forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .quarantinePropertiesKey])
        let contents = app.appendingPathComponent("Contents")
        guard release.hasArchive, values.isDirectory == true, values.isSymbolicLink == false,
              values.quarantineProperties != nil,
              let info = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")),
              info["CFBundleIdentifier"] as? String == "com.mrdanielchen.iPadCast",
              info["CFBundleExecutable"] as? String == "iPadCast",
              info["CFBundleShortVersionString"] as? String == release.version,
              !FileManager.default.fileExists(atPath: contents.appendingPathComponent("Library/SystemExtensions").path)
        else { throw Failure.archive }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        return try digest(contents.appendingPathComponent("MacOS/iPadCast"))
    }

    private static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationReason == .exit && process.terminationStatus == 0 else { throw Failure.archive }
    }

    private static func digest(_ file: URL) throws -> String {
        // URL resource values may be cached, and some keys follow symlinks. Check the
        // object we actually opened and read from that same descriptor.
        let fd = file.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        guard fd >= 0 else { throw Failure.checksum }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              (1...100_000_000).contains(info.st_size) else { throw Failure.checksum }
        var sha = SHA256()
        var total: Int64 = 0
        while let bytes = try handle.read(upToCount: 256 * 1024), !bytes.isEmpty {
            total += Int64(bytes.count)
            guard total <= info.st_size else { throw Failure.checksum }
            sha.update(data: bytes)
        }
        guard total == info.st_size else { throw Failure.checksum }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
