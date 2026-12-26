import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main struct UpdateTests {
    @MainActor static func main() async {
        let endpoint = URL(string: "https://api.github.com/repos/MrDanielChen/iPadCast/releases/latest")!
        let releases = "https://github.com/MrDanielChen/iPadCast/releases"
        let pkg = "iPadCast-macOS-arm64.pkg"
        let zip = "iPadCast-macOS-arm64.zip"
        let camera = "iPadCast-Camera-macOS-arm64.zip"

        func response(_ tag: String, draft: Bool = false, prerelease: Bool = false,
                      assets: [String] = []) -> String {
            let files = assets.map { #"{"name":"\#($0)","state":"uploaded"}"# }.joined(separator: ",")
            return """
            {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(prerelease),"assets":[\(files)],
             "html_url":"https://example.org/untrusted"}
            """
        }

        @MainActor func check(_ installed: String, _ json: String, _ expected: UpdateChecker.State,
                              status: Int = 200, cameraEnabled: Bool = false) async {
            let checker = UpdateChecker(installedVersion: installed, cameraEnabled: cameraEnabled)
            precondition(checker.state == .idle)
            await checker.check { request in
                precondition(checker.state == .checking)
                precondition(request.url == endpoint && request.httpMethod == "GET")
                precondition(request.value(forHTTPHeaderField: "User-Agent") == "iPadCast")
                await checker.check { _ in fatalError("Overlapping checks must share one request") }
                return (Data(json.utf8), HTTPURLResponse(url: endpoint, statusCode: status,
                                                         httpVersion: nil, headerFields: nil)!)
            }
            precondition(checker.state == expected, "Unexpected result for \(installed), \(json): \(checker.state)")
        }

        await check("0.2.1", response("v0.2.2", assets: ["video.mp4", zip, pkg]), .available(.init(
            version: "0.2.2", page: URL(string: "\(releases)/tag/v0.2.2")!,
            download: URL(string: "\(releases)/download/v0.2.2/\(pkg)")!)))
        await check("0.9.9", response("0.10.0", assets: [zip]), .available(.init(
            version: "0.10.0", page: URL(string: "\(releases)/tag/0.10.0")!,
            download: URL(string: "\(releases)/download/0.10.0/\(zip)")!)))
        await check("1.2.9", response("V1.2.10", assets: ["other.pkg"]), .available(.init(
            version: "1.2.10", page: URL(string: "\(releases)/tag/V1.2.10")!, download: nil)))
        await check("0.2.1", response("v0.2.2", assets: [pkg, zip, camera]), .available(.init(
            version: "0.2.2", page: URL(string: "\(releases)/tag/v0.2.2")!,
            download: URL(string: "\(releases)/download/v0.2.2/\(camera)")!)), cameraEnabled: true)
        await check("0.2.1", response("v0.2.2", assets: [pkg, zip]), .available(.init(
            version: "0.2.2", page: URL(string: "\(releases)/tag/v0.2.2")!, download: nil)), cameraEnabled: true)
        await check("0.2.1", response("v0.2.2", assets: [camera]), .available(.init(
            version: "0.2.2", page: URL(string: "\(releases)/tag/v0.2.2")!, download: nil)))
        await check("0.2.2", response("v0.2.2"), .upToDate)
        await check("1.0", response("v1.0.0"), .upToDate)
        await check("2.0.0", response("v1.99.9"), .upToDate)
        await check("1.0", response("v2.0", draft: true), .failed)
        await check("1.0", response("v2.0", prerelease: true), .failed)
        for invalid in ["", "v", "v1..2", "v2.0-beta", "1.2.3.4", "-1.2", "2/../evil", "v999999999999999999999"] {
            await check("1.0", response(invalid), .failed)
        }
        await check("unknown", response("v1.0"), .failed)
        await check("1.0", "{}", .failed)
        await check("1.0", response("v2.0"), .failed, status: 403)

        let checker = UpdateChecker(installedVersion: "1.0")
        await checker.check { _ in throw URLError(.notConnectedToInternet) }
        precondition(checker.state == .failed)
        await checker.check { _ in
            (Data(response("v1.0").utf8), HTTPURLResponse(url: endpoint, statusCode: 200,
                                                         httpVersion: nil, headerFields: nil)!)
        }
        precondition(checker.state == .upToDate)
        print("Update version, GitHub release, download selection and retry checks passed.")
    }
}
