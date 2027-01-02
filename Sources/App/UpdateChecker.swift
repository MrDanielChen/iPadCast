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
        var notes: String? = nil

        func samePackage(as other: Release) -> Bool {
            version == other.version && download == other.download && sha256 == other.sha256
        }

        var hasArchive: Bool { download?.lastPathComponent == "iPadCast-macOS-arm64.zip" && sha256 != nil }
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

    func install() {
        guard !installation.running, !cameraEnabled, !editingSettings,
              case .available(let release) = state, release.hasArchive,
              transfer != .downloading, transfer != .verifying else { return }
        if case .ready = transfer { return }
        transfer = .idle
        installHandler?(release)
    }

    enum DownloadProblem: Error { case network, checksum, save, archive }
    enum Transfer: Equatable {
        case idle, downloading, ready(Prepared), verifying, failed(DownloadProblem)
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
            let digest: String?
        }
        let tag_name: String
        let body: String?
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
        cameraEnabled ? "iPadCast-Camera-macOS-arm64.zip" : "iPadCast-macOS-arm64.zip"
    }

    private static let launchKey = "checkForUpdatesAtLaunch"
    private let defaults: UserDefaults
    @Published var checksAtLaunch: Bool {
        didSet { defaults.set(checksAtLaunch, forKey: Self.launchKey) }
    }
    let installedVersion: String
    let cameraEnabled: Bool
    @Published private(set) var state = State.idle
    @Published private(set) var transfer = Transfer.idle

    init(installedVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—",
         cameraEnabled: Bool = false, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        checksAtLaunch = defaults.object(forKey: Self.launchKey) as? Bool ?? true
        self.installedVersion = installedVersion
        self.cameraEnabled = cameraEnabled
    }

    typealias Fetch = (URLRequest) async throws -> (Data, URLResponse)

    func checkAtLaunch(fetch: Fetch = { try await URLSession.shared.data(for: $0) }) async {
        guard checksAtLaunch, state == .idle else { return }
        await check(fetch: fetch)
    }

    func check(fetch: Fetch = { try await URLSession.shared.data(for: $0) }) async {
        guard !installation.running, state != .checking, transfer != .downloading, transfer != .verifying else { return }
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
            result = try compare(tag: release.tag_name, asset: asset?.name, digest: digest, notes: release.body)
        } catch {
            guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else { state = previous; return }
            let apiError = Self.problem(error)
            do {
                // The public stable-release redirect is independent of the anonymous API quota.
                result = try await publicRelease(fetch: fetch)
            } catch {
                guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else { state = previous; return }
                result = .failed(apiError == .rateLimited ? apiError : Self.problem(error))
            }
        }
        guard !Task.isCancelled else { state = previous; return }
        // Editing the release notes does not invalidate a verified download.
        if case .available(let old) = previous, case .available(let new) = result {
            if !old.samePackage(as: new) { transfer = .idle }
        } else if result != previous {
            transfer = .idle
        }
        state = result
    }

    nonisolated private static func request(_ url: URL) -> URLRequest {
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

    private func compare(tag: String, asset: String?, digest: String?, notes: String? = nil) throws -> State {
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        guard let current = Self.components(installedVersion),
              let latest = Self.components(version) else { throw Problem.invalid }
        guard current.lexicographicallyPrecedes(latest) else { return .upToDate }
        // Ignore server-provided links. Only use this repository, the checked tag and a known filename.
        let page = Self.base.appendingPathComponent("tag/\(tag)")
        let download = asset.map { Self.base.appendingPathComponent("download/\(tag)/\($0)") }
        return .available(Release(version: version, page: page, download: download, sha256: digest, notes: notes))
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
        guard !installation.running, case .available(let release) = state, !cameraEnabled, release.hasArchive,
              transfer != .downloading, transfer != .verifying else { return }
        if case .ready = transfer { return }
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

extension UpdateChecker.Release {
    // Only the Settings view needs the notes. Do not parse Markdown or fetch
    // an HTML page during launch, and never use links in the notes for updates.
    func summary(for language: String,
                 fetch: UpdateChecker.Fetch = { try await URLSession.shared.data(for: $0) }) async -> String? {
        if let notes { return Self.excerpt(notes, language: language) }
        // The API quota fallback only supplies the tag and manifest. Read the
        // public release text on demand, without rendering HTML or loading media.
        guard let (data, response) = try? await fetch(UpdateChecker.request(page)),
              response.url == page, (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 1_048_576, let html = String(data: data, encoding: .utf8),
              let marker = html.range(of: #"data-test-selector="body-content""#)?.upperBound,
              let start = html[marker...].range(of: ">")?.upperBound,
              let end = html[start...].range(of: "</div>")?.lowerBound else { return nil }
        let body = String(html[start..<end].prefix(65_536))
            .replacingOccurrences(of: "<h[1-6][^>]*>", with: "\n## ", options: .regularExpression)
            .replacingOccurrences(of: "<li[^>]*>", with: "\n- ", options: .regularExpression)
            .replacingOccurrences(of: "<p[^>]*>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        return Self.excerpt(body, language: language)
    }

    // Releases typically start with download links, followed by one heading
    // per language. Prefer the first paragraph or list in the selected script.
    private static func excerpt(_ markdown: String, language: String) -> String? {
        var sections: [[String]] = [[]]
        for raw in markdown.prefix(16_384).split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#"), line.drop(while: { $0 == "#" }).first == " " {
                sections.append([])
            } else {
                sections[sections.count - 1].append(line)
            }
        }
        if sections.count > 1 { sections.removeFirst() }
        var fallback: String?
        var chinese: String?
        for section in sections where !section.isEmpty {
            let list = section.prefix(4).prefix { $0.hasPrefix("- ") || $0.hasPrefix("* ") }
            let source = list.isEmpty ? section[0] : list.map { String($0.dropFirst(2)) }.joined(separator: "\n")
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            guard let parsed = try? AttributedString(markdown: String(source.prefix(1024)), options: options) else { continue }
            let text = String(parsed.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            var summary = text
            if text.count > 320 {
                let prefix = text.prefix(319)
                if let end = prefix.lastIndex(where: { ".!?。！？".contains($0) }), prefix[...end].count >= 100 {
                    summary = String(prefix[...end])
                } else {
                    summary = String(prefix) + "…"
                }
            }
            if fallback == nil { fallback = summary }
            if summary.unicodeScalars.contains(where: { $0.properties.isIdeographic }) {
                if language == "en" { continue }
                if chinese == nil { chinese = summary }
                let traditional = summary.applyingTransform(StringTransform("Hant-Hans"), reverse: false) != summary
                if traditional == (language == "zh-HK") { return summary }
            } else if language == "en" { return summary }
        }
        return chinese ?? fallback
    }
}
