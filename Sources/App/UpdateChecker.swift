import Combine
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
final class UpdateChecker: ObservableObject {
    struct Release: Equatable {
        let version: String
        let page: URL
        let download: URL?
    }

    enum State: Equatable {
        case idle, checking, upToDate, available(Release), failed
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]?
    }

    let installedVersion: String
    private let cameraEnabled: Bool
    @Published private(set) var state = State.idle

    init(installedVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—",
         cameraEnabled: Bool = false) {
        self.installedVersion = installedVersion
        self.cameraEnabled = cameraEnabled
    }

    func check(fetch: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) async {
        guard state != .checking else { return }
        state = .checking
        let url = URL(string: "https://api.github.com/repos/MrDanielChen/iPadCast/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpShouldHandleCookies = false
        request.setValue("iPadCast", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await fetch(request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { state = .failed; return }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            state = result(for: release)
        } catch {
            state = .failed
        }
    }

    private func result(for release: GitHubRelease) -> State {
        let tag = release.tag_name
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        guard !release.draft, !release.prerelease,
              let current = Self.components(installedVersion),
              let latest = Self.components(version) else { return .failed }
        guard current.lexicographicallyPrecedes(latest) else { return .upToDate }

        // Keep both links on this repository and on the exact version we checked.
        let base = URL(string: "https://github.com/MrDanielChen/iPadCast/releases/")!
        let page = base.appendingPathComponent("tag/\(tag)")
        // Installing an ad hoc update over a signed camera build would
        // remove its extension and leave the user without camera controls.
        let packages = cameraEnabled ? ["iPadCast-Camera-macOS-arm64.zip"] :
            ["iPadCast-macOS-arm64.pkg", "iPadCast-macOS-arm64.zip"]
        let asset = packages.first { name in
            release.assets?.contains { $0.name == name && $0.state == "uploaded" } == true
        }
        let download = asset.map { base.appendingPathComponent("download/\(tag)/\($0)") }
        return .available(Release(version: version, page: page, download: download))
    }

    // Bundle versions may omit trailing zeroes. Compare 0.10 numerically with 0.9.
    private static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var result = [0, 0, 0]
        for (index, part) in parts.enumerated() {
            guard part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(part) else { return nil }
            result[index] = value
        }
        return result
    }
}
