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
        var sha256: String? = nil

        static let standardArchive = "iPadCast-macOS-arm64.zip"
        static let cameraArchive = "iPadCast-Camera-macOS-arm64.zip"
        var hasArchive: Bool { download?.lastPathComponent == Self.standardArchive && sha256 != nil }
    }

    struct Prepared: Equatable {
        let app: URL
        let executableSHA256: String
    }

    enum Problem: Error { case offline, timeout, rateLimited, connection, unavailable, invalid }

    enum State: Equatable {
        case idle, checking, upToDate, available(Release), failed(Problem)
    }

    enum Installation: Equatable {
        case idle, checking, downloading, extracting, restarting, failed, busy
        var running: Bool {
            switch self {
            case .checking, .downloading, .extracting, .restarting: return true
            case .idle, .failed, .busy: return false
            }
        }
    }

    @Published var installation = Installation.idle
    @Published var editingSettings = false
    var installHandler: ((Release) -> Void)?

    var standardRelease: Release? {
        guard !cameraEnabled, case .available(let release) = state, release.hasArchive else { return nil }
        return release
    }

    private var pendingRelease: Release? {
        guard !installation.running, !transfer.running else { return nil }
        if case .ready = transfer { return nil }
        return standardRelease
    }

    func install() {
        guard !editingSettings, let release = pendingRelease else { return }
        transfer = .idle
        installHandler?(release)
    }

    enum DownloadProblem: Error { case network, checksum, save, archive }
    enum Transfer: Equatable {
        case idle, downloading, ready(Prepared), verifying, failed(DownloadProblem)
        var running: Bool { self == .downloading || self == .verifying }
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
            let digest: String?
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]?
    }

    private static let api = URL(string: "https://api.github.com/repos/MrDanielChen/iPadCast/releases/latest")!
    private static let base = URL(string: "https://github.com/MrDanielChen/iPadCast/releases/")!
    static let latestPage = base.appendingPathComponent("latest")
    // Old releases also contain an unsigned PKG. Never offer it, even as a fallback.
    // An embedded camera needs its own build to retain the system extension.
    private var archiveName: String {
        cameraEnabled ? Release.cameraArchive : Release.standardArchive
    }

    let installedVersion: String
    let cameraEnabled: Bool
    @Published private(set) var state = State.idle
    @Published private(set) var transfer = Transfer.idle

    init(installedVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—",
         cameraEnabled: Bool = false) {
        self.installedVersion = installedVersion
        self.cameraEnabled = cameraEnabled
    }

    typealias Fetch = (URLRequest) async throws -> (Data, URLResponse)

    func check(fetch: Fetch = { try await URLSession.shared.data(for: $0) }) async {
        guard !installation.running, state != .checking, !transfer.running else { return }
        installation = .idle
        let previous = state
        state = .checking
        var result: State
        do {
            var request = Self.request(Self.api)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await fetch(request)
            try Self.validate(response)
            guard response.url == Self.api else { throw Problem.invalid }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard !release.draft, !release.prerelease else { throw Problem.invalid }
            let matches = release.assets?.filter { $0.name == archiveName && $0.state == "uploaded" }
            let asset = matches?.count == 1 ? matches?.first : nil
            let digest = asset?.digest.flatMap { $0.hasPrefix("sha256:") ? Self.hash(String($0.dropFirst(7))) : nil }
            result = try compare(tag: release.tag_name, asset: asset?.name, digest: digest)
        } catch {
            guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else {
                state = previous
                return
            }
            let apiError = Self.problem(error)
            do {
                // The public stable-release redirect is independent of the anonymous API quota.
                result = try await publicRelease(fetch: fetch)
            } catch {
                guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else {
                    state = previous
                    return
                }
                result = .failed(apiError == .rateLimited ? apiError : Self.problem(error))
            }
        }
        guard !Task.isCancelled else {
            state = previous
            return
        }
        if result != previous { transfer = .idle }
        state = result
    }

    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.httpShouldHandleCookies = false
        request.setValue("iPadCast", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw Problem.invalid }
        if http.statusCode == 429 || (http.statusCode == 403 && http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0") {
            throw Problem.rateLimited
        }
        guard http.statusCode == 200 else { throw Problem.unavailable }
    }

    private static func problem(_ error: Error) -> Problem {
        if let problem = error as? Problem { return problem }
        if error is DecodingError { return .invalid }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet: return .offline
        case .timedOut: return .timeout
        default: return .connection
        }
    }

    private func publicRelease(fetch: Fetch) async throws -> State {
        var request = Self.request(Self.latestPage)
        request.httpMethod = "HEAD"
        var (_, response) = try await fetch(request)
        if let status = (response as? HTTPURLResponse)?.statusCode, [405, 501].contains(status) {
            request.httpMethod = "GET"
            (_, response) = try await fetch(request)
        }
        try Self.validate(response)
        let prefix = Self.base.absoluteString + "tag/"
        guard let final = response.url?.absoluteString, final.hasPrefix(prefix) else { throw Problem.invalid }
        let tag = String(final.dropFirst(prefix.count))
        // Validate the entire redirected tag before constructing any further URLs.
        let result = try compare(tag: tag, asset: nil, digest: nil)
        guard case .available = result else { return result }

        // Older releases may have no manifest. The release page is still useful.
        let sums = Self.base.appendingPathComponent("download/\(tag)/SHA256SUMS")
        guard let (data, response) = try? await fetch(Self.request(sums)),
              (response as? HTTPURLResponse)?.statusCode == 200, Self.isAssetResponse(response.url),
              data.count <= 16_384, let text = String(data: data, encoding: .utf8) else { return result }
        let file = archiveName
        let rows = text.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace) }
            .filter { $0.count == 2 && $0[1] == file }
        guard rows.count == 1, let digest = Self.hash(String(rows[0][0])) else { return result }
        return try compare(tag: tag, asset: file, digest: digest)
    }

    nonisolated static func isAssetResponse(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.port == nil, url.user == nil, url.password == nil,
              let host = url.host else { return false }
        return ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(host)
    }

    private static func hash(_ text: String) -> String? {
        guard text.utf8.count == 64, text.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return text.lowercased()
    }

    private func compare(tag: String, asset: String?, digest: String?) throws -> State {
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        guard let current = Self.components(installedVersion),
              let latest = Self.components(version) else { throw Problem.invalid }
        guard current.lexicographicallyPrecedes(latest) else { return .upToDate }
        // Ignore server-provided links. Only use this repository, the checked tag and a known filename.
        let page = Self.base.appendingPathComponent("tag/\(tag)")
        let download = asset.map { Self.base.appendingPathComponent("download/\(tag)/\($0)") }
        return .available(Release(version: version, page: page, download: download, sha256: digest))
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

    func prepare(using fetch: (Release) async throws -> Prepared) async {
        guard let release = pendingRelease else { return }
        transfer = .downloading
        do { transfer = .ready(try await fetch(release)) }
        catch { transfer = .failed(error as? DownloadProblem ?? .network) }
    }

    // Finder only selects a verified bundle. Never launch downloaded code or
    // terminate an active session, even if an update finishes during a recording.
    func reveal(verify: (Prepared, Release) async throws -> Void, select: (URL) -> Void) async {
        guard case .available(let release) = state, case .ready(let item) = transfer else { return }
        transfer = .verifying
        do {
            try await verify(item, release)
            transfer = .ready(item)
            select(item.app)
        } catch { transfer = .failed(.archive) }
    }
}
