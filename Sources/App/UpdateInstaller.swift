import CoreServices
import CryptoKit
import Darwin
import Foundation

/// Downloads require an explicit click. macOS Installer handles authorization and installation.
enum UpdateInstaller {
    typealias Release = UpdateChecker.Release
    typealias Failure = UpdateChecker.DownloadProblem

    static func download(_ release: Release) async throws -> URL {
        guard release.hasInstaller, let url = release.download else { throw Failure.checksum }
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
        return try await save(temporary, release, in: downloads)
    }

    static func save(_ temporary: URL, _ release: Release, in folder: URL) async throws -> URL {
        try await verify(temporary, release)
        guard let source = release.download else { throw Failure.checksum }
        do {
            // Keep Gatekeeper's normal first-open checks, including for ad-hoc builds.
            let quarantine: [String: Any] = [
                kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
                kLSQuarantineOriginURLKey as String: release.page,
                kLSQuarantineDataURLKey as String: source
            ]
            try (temporary as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
            let name = "iPadCast-\(release.version)-arm64"
            for n in 1...100 {
                let suffix = n == 1 ? "" : " (\(n))"
                let file = folder.appendingPathComponent("\(name)\(suffix).pkg")
                do {
                    try FileManager.default.moveItem(at: temporary, to: file)
                    return file
                } catch CocoaError.fileWriteFileExists { continue }
            }
            throw Failure.save
        } catch { throw Failure.save }
    }

    static func verify(_ file: URL, _ release: Release) async throws {
        guard release.hasInstaller, let expected = release.sha256, file.isFileURL else { throw Failure.checksum }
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
        let hash = sha.finalize().map { String(format: "%02x", $0) }.joined()
        guard total == info.st_size, hash == expected else { throw Failure.checksum }
    }
}
