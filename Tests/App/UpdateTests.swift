import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main struct UpdateTests {
    @MainActor static func main() async {
        let endpoint = URL(string: "https://api.github.com/repos/MrDanielChen/iPadCast/releases/latest")!
        let releases = "https://github.com/MrDanielChen/iPadCast/releases"
        let latest = URL(string: "\(releases)/latest")!
        let pkg = "iPadCast-macOS-arm64.pkg"
        let zip = "iPadCast-macOS-arm64.zip"
        let camera = "iPadCast-Camera-macOS-arm64.zip"
        let digest = String(repeating: "a1", count: 32)
        let target = UpdateChecker.Release(version: "0.2.5", page: URL(string: "\(releases)/tag/v0.2.5")!,
            download: URL(string: "\(releases)/download/v0.2.5/\(zip)")!, sha256: digest)

        func response(_ tag: String, draft: Bool = false, prerelease: Bool = false,
                      assets: [String] = [], checksum: String = "", body: String? = nil) -> String {
            let files = assets.map { #"{"name":"\#($0)","state":"uploaded","digest":"\#(checksum)"}"# }.joined(separator: ",")
            let notes = body.map { "\"body\":" + String(decoding: try! JSONEncoder().encode($0), as: UTF8.self) + "," } ?? ""
            return """
            {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(prerelease),"assets":[\(files)],\(notes)
             "html_url":"https://example.org/untrusted"}
            """
        }

        func reply(_ url: URL, _ status: Int = 200, _ data: String = "", headers: [String: String]? = nil) -> (Data, URLResponse) {
            (Data(data.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }

        @MainActor func check(_ installed: String, _ json: String, _ expected: UpdateChecker.State,
                              cameraEnabled: Bool = false) async {
            let checker = UpdateChecker(installedVersion: installed, cameraEnabled: cameraEnabled)
            precondition(checker.state == .idle)
            var calls = 0
            await checker.check { request in
                precondition(checker.state == .checking)
                precondition(request.value(forHTTPHeaderField: "User-Agent") == "iPadCast")
                precondition(!request.httpShouldHandleCookies)
                await checker.check { _ in fatalError("Overlapping checks must share one request") }
                calls += 1
                if calls == 1 {
                    precondition(request.url == endpoint && request.httpMethod == "GET")
                    return reply(endpoint, 200, json)
                }
                precondition(request.url == latest && request.httpMethod == "HEAD")
                return reply(latest) // No redirect to a stable release.
            }
            precondition(calls == (expected == .failed(.invalid) ? 2 : 1))
            precondition(checker.state == expected, "Unexpected result for \(installed), \(json): \(checker.state)")
        }

        await check("0.2.1", response("v0.2.2", assets: ["video.mp4", zip, pkg]), .available(.init(
            version: "0.2.2", page: URL(string: "\(releases)/tag/v0.2.2")!,
            download: URL(string: "\(releases)/download/v0.2.2/\(zip)")!)))
        await check("0.9.9", response("0.10.0", assets: [zip], checksum: "sha256:invalid"), .available(.init(
            version: "0.10.0", page: URL(string: "\(releases)/tag/0.10.0")!,
            download: URL(string: "\(releases)/download/0.10.0/\(zip)")!)))
        await check("1.2.9", response("V1.2.10", assets: ["other.pkg"]), .available(.init(
            version: "1.2.10", page: URL(string: "\(releases)/tag/V1.2.10")!, download: nil)))
        await check("0.2.2", response("v0.2.2"), .upToDate)
        await check("1.0", response("v1.0.0"), .upToDate)
        await check("2.0.0", response("v1.99.9"), .upToDate)
        await check("1.0", response("v2.0", draft: true), .failed(.invalid))
        await check("1.0", response("v2.0", prerelease: true), .failed(.invalid))
        for invalid in ["", "v", "v1..2", "v2.0-beta", "1.2.3.4", "-1.2", "2/../evil", "v999999999999999999999"] {
            await check("1.0", response(invalid), .failed(.invalid))
        }
        await check("unknown", response("v1.0"), .failed(.invalid))
        await check("1.0", "{}", .failed(.invalid))
        let json = response("v0.2.5", assets: [zip], checksum: "sha256:" + digest.uppercased())
        await check("0.2.4", json, .available(target))

        // A new checker models a new launch. Reappearing windows must not poll again.
        let suite = "iPadCast.UpdateTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UpdateChecker(installedVersion: "0.2.4", defaults: defaults)
        precondition(first.checksAtLaunch)
        first.installHandler = { _ in fatalError("Launch checks must not install updates") }
        let notes = response("v0.2.5", assets: [zip], checksum: "sha256:" + digest,
                             body: "## What's new\n\n- Fixed **audio** timing.\n- Improved recording.")
        var requests = 0
        await first.checkAtLaunch { request in
            requests += 1
            precondition(request.url == endpoint)
            return reply(endpoint, 200, notes)
        }
        await first.checkAtLaunch { _ in fatalError("Duplicate launch check") }
        guard case .available(let offer) = first.state, let summary = await offer.summary(for: "en", fetch: { _ in fatalError("Unexpected fetch") }) else {
            fatalError("Missing in-app release summary")
        }
        precondition(requests == 1 && offer.hasArchive && offer.page == target.page)
        precondition(summary.contains("audio") && summary.contains("recording"))
        precondition(!summary.contains("##") && !summary.contains("**"))
        for blank in [nil, "", " \r\n\t"] {
            let empty = response("v0.2.5", assets: [zip], checksum: "sha256:" + digest, body: blank)
            await first.check { _ in reply(endpoint, 200, empty) }
            guard case .available(let release) = first.state else { fatalError("Missing release without notes") }
            let emptySummary = await release.summary(for: "en") { _ in reply(target.page, 404) }
            precondition(release.samePackage(as: target) && emptySummary == nil)
        }

        let multilingual = """
        **[Download ZIP](https://example.org)** · SHA-256
        Build 21 · Apple silicon
        ### 暫停
        暫停錄影的時間更準確。
        ### 暂停
        暂停录制的时间更准确。
        ### Pause
        Stop at the **right** time.
        See the [guide](https://example.org).
        """
        var localized = target
        localized.notes = multilingual
        for (language, expected) in [("en", "Stop at the right time."), ("zh-HK", "暫停錄影的時間更準確。"),
                                     ("zh-Hans", "暂停录制的时间更准确。")] {
            let actual = await localized.summary(for: language) { _ in fatalError("Notes are already present") }
            precondition(actual == expected, "Unexpected \(language) notes: \(String(describing: actual))")
        }
        let html = #"<div data-test-selector="body-content" class="markdown-body"><p>ZIP</p><h3>Audio</h3><p>Fix <strong>sound</strong> &amp; video.</p></div>"#
        let fallback = await target.summary(for: "en") { request in
            precondition(request.url == target.page && !request.httpShouldHandleCookies)
            return reply(target.page, 200, html)
        }
        precondition(fallback == "Fix sound & video.")
        let redirected = await target.summary(for: "en") { _ in reply(latest, 200, html) }
        precondition(redirected == nil)
        localized.notes = String(repeating: "a", count: 5000)
        let long = await localized.summary(for: "en")
        precondition(long?.count == 320 && long?.last == "…")

        first.checksAtLaunch = false
        let manual = UpdateChecker(installedVersion: "0.2.4", defaults: defaults)
        precondition(!manual.checksAtLaunch)
        await manual.checkAtLaunch { _ in fatalError("Disabled launch check made a request") }
        precondition(manual.state == .idle)
        await manual.check { _ in reply(endpoint, 200, json) }
        precondition(manual.state == .available(target) && !manual.checksAtLaunch)
        manual.checksAtLaunch = true
        let next = UpdateChecker(installedVersion: "0.2.5", defaults: defaults)
        await next.checkAtLaunch { _ in reply(endpoint, 200, notes) }
        precondition(next.checksAtLaunch && next.state == .upToDate)

        // Neither a successful API call nor a fallback may swap app editions.
        let cameraRelease = UpdateChecker.Release(version: "0.2.5", page: target.page,
            download: URL(string: "\(releases)/download/v0.2.5/\(camera)")!, sha256: digest)
        let pageOnly = UpdateChecker.Release(version: "0.2.5", page: target.page, download: nil)
        await check("0.2.4", response("v0.2.5", assets: [pkg], checksum: "sha256:" + digest), .available(pageOnly))
        await check("0.2.4", response("v0.2.5", assets: [zip, zip], checksum: "sha256:" + digest), .available(pageOnly))
        precondition(target.hasArchive)
        let both = response("v0.2.5", assets: [camera, pkg, zip], checksum: "sha256:" + digest)
        await check("0.2.4", both, .available(target))
        await check("0.2.4", both, .available(cameraRelease), cameraEnabled: true)
        await check("0.2.4", json, .available(pageOnly), cameraEnabled: true)
        await check("0.2.4", response("v0.2.5", assets: [camera]), .available(pageOnly))
        precondition(!cameraRelease.hasArchive)
        let signed = UpdateChecker(installedVersion: "0.2.4", cameraEnabled: true)
        for includeCamera in [true, false] {
            await signed.check { req in
                if req.url == endpoint { return reply(endpoint, 429) }
                if req.url == latest { return reply(target.page) }
                precondition(req.url?.absoluteString == "\(releases)/download/v0.2.5/SHA256SUMS")
                let manifest = "\(digest)  \(pkg)\n\(digest)  \(zip)\n" + (includeCamera ? "\(digest)  \(camera)\n" : "")
                return reply(req.url!, 200, manifest)
            }
            precondition(signed.state == .available(includeCamera ? cameraRelease : pageOnly))
            await signed.prepare { _ in fatalError("Never install the regular PKG over a camera build") }
        }

        let oneClick = UpdateChecker(installedVersion: "0.2.4")
        var starts = 0
        signed.installHandler = { _ in fatalError("Never replace an embedded camera") }
        signed.install()
        oneClick.installHandler = { release in
            precondition(release == target)
            starts += 1
        }
        oneClick.install()
        await oneClick.check { _ in reply(endpoint, 200, json) }
        precondition(starts == 0) // Discovery alone must not download or quit.
        oneClick.editingSettings = true
        oneClick.install()
        precondition(starts == 0)
        oneClick.editingSettings = false
        oneClick.install()
        for stage in [UpdateChecker.Installation.checking, .downloading, .extracting, .restarting] {
            oneClick.installation = stage
            oneClick.install()
            await oneClick.check { _ in fatalError("Cannot replace an active update") }
            await oneClick.prepare { _ in fatalError("Cannot start a competing download") }
        }
        precondition(starts == 1)
        oneClick.installation = .failed
        oneClick.install()
        precondition(starts == 2)

        let checker = UpdateChecker(installedVersion: "0.2.4")
        for code in [403, 429, 500, 502, 200, -1] {
            var calls = 0
            await checker.check { req in
                calls += 1
                if req.url == endpoint {
                    if code == -1 { throw URLError(.timedOut) }
                    return reply(endpoint, code, "<html>Bad gateway</html>")
                }
                if req.url == latest {
                    if code == 502 && req.httpMethod == "HEAD" { return reply(latest, 405) }
                    precondition(req.httpMethod == (code == 502 ? "GET" : "HEAD"))
                    return reply(target.page)
                }
                precondition(req.url?.absoluteString == "\(releases)/download/v0.2.5/SHA256SUMS")
                return reply(URL(string: "https://release-assets.githubusercontent.com/object")!, 200,
                             "\(digest)  \(pkg)\n\(digest)  \(zip)\n")
            }
            precondition(calls == (code == 502 ? 4 : 3) && checker.state == .available(target))
        }
        await checker.check { req in
            if req.url == endpoint { return reply(endpoint, 403) }
            precondition(req.url == latest)
            return reply(URL(string: "\(releases)/tag/v0.2.4")!)
        }
        precondition(checker.state == .upToDate)
        for wrong in ["https://example.org/tag/v0.2.5", "https://github.com/other/repo/releases/tag/v0.2.5",
                      "\(releases)/tag/v0.2.5?auth=1", "\(releases)/tag/v0.2.5%2Fextra",
                      "\(releases)/tag/v0.2.5-beta", "\(releases)/tag/v0.2.5/anything"] {
            await checker.check { req in
                if req.url == endpoint { return reply(endpoint, 503) }
                precondition(req.url == latest)
                return reply(URL(string: wrong)!)
            }
            precondition(checker.state == .failed(.invalid))
        }
        for manifest in ["", "\(digest)  \(pkg)\n\(digest)  \(pkg)\n", "\(digest)  \(zip)\n\(digest)  \(zip)\n", "\(digest)  \(pkg)", "bogus  \(zip)"] {
            await checker.check { req in
                if req.url == endpoint { return reply(endpoint, 429) }
                if req.url == latest { return reply(target.page) }
                return reply(req.url!, 200, manifest)
            }
            precondition(checker.state == .available(.init(version: "0.2.5", page: target.page, download: nil)))
            await checker.prepare { _ in fatalError("No trusted checksum") }
        }
        for host in ["http://github.com", "https://github.com.example.org", "https://a@github.com", "https://github.com:123"] {
            precondition(!UpdateChecker.isAssetResponse(URL(string: host)))
        }
        await checker.check { _ in throw URLError(.notConnectedToInternet) }
        precondition(checker.state == .failed(.offline))
        await checker.check { _ in throw URLError(.timedOut) }
        precondition(checker.state == .failed(.timeout))
        await checker.check { _ in throw URLError(.cannotFindHost) }
        precondition(checker.state == .failed(.connection))
        await checker.check { req in reply(req.url!, 503) }
        precondition(checker.state == .failed(.unavailable))
        await checker.check { req in
            req.url == endpoint ? reply(endpoint, 403, headers: ["X-RateLimit-Remaining": "0"]) : reply(latest, 503)
        }
        precondition(checker.state == .failed(.rateLimited))
        await checker.check { _ in throw URLError(.cancelled) }
        precondition(checker.state == .failed(.rateLimited))
        await checker.check { _ in reply(endpoint, 200, json) }
        precondition(checker.state == .available(target))

        let local = UpdateChecker.Prepared(app: URL(fileURLWithPath: "/tmp/iPadCast.app"), executableSHA256: digest)
        await checker.prepare { _ in throw URLError(.timedOut) }
        precondition(checker.transfer == .failed(.network))
        await checker.prepare { release in
            precondition(release == target && checker.transfer == .downloading)
            await checker.prepare { _ in fatalError("Duplicate transfer") }
            await checker.check { _ in fatalError("Check while downloading") }
            return local
        }
        await checker.check { _ in reply(endpoint, 200, json) }
        await checker.check { _ in reply(endpoint, 200, notes) }
        precondition(checker.transfer == .ready(local))
        await checker.check { _ in reply(endpoint, 200, json) }
        await checker.prepare { _ in fatalError("Already prepared") }
        precondition(checker.transfer == .ready(local))
        var selected = false
        await checker.reveal(verify: { item, release in
            precondition(checker.transfer == .verifying && item == local && release == target)
            await checker.check { _ in fatalError("Check while verifying") }
        }, select: { selected = $0 == local.app })
        precondition(selected)
        await checker.reveal(verify: { _,_ in throw UpdateChecker.DownloadProblem.checksum },
                             select: { _ in fatalError("Unverified app") })
        precondition(checker.transfer == .failed(.archive))
        await checker.prepare { _ in local }
        await checker.check { _ in reply(endpoint, 200, response("v0.2.6", assets: [pkg])) }
        precondition(checker.transfer == .idle)
        await checker.prepare { _ in fatalError("Unsigned PKG") }
        print("Launch checks, release summaries, update API, redirect, manifest, ZIP selection, retry and Finder safeguards passed.")
    }
}
