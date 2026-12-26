import CoreServices
import CryptoKit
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
        guard release.hasInstaller, let expected = release.sha256, file.isFileURL,
              let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, (1...100_000_000).contains(size),
              let bytes = try? Data(contentsOf: file, options: .mappedIfSafe) else { throw Failure.checksum }
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard hash == expected else { throw Failure.checksum }
    }
}
