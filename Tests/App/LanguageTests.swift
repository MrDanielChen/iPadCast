import Foundation

@main struct LanguageTests {
    static func main() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("Resources/Translations.tsv")
        let text = try String(contentsOf: file, encoding: .utf8)
        let lines = text.split(whereSeparator: \.isNewline)
        precondition(lines.first == "en\tzh-HK\tzh-Hans")
        var rows = [String: [String]]()
        for line in lines.dropFirst() {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            precondition(fields.count == 3 && fields.allSatisfy { !$0.isEmpty }, "Invalid row: \(line)")
            precondition(rows[fields[0]] == nil, "Duplicate key: \(fields[0])")
            let placeholders = fields.map { $0.components(separatedBy: "{}").count - 1 }
            precondition(Set(placeholders).count == 1, "Inconsistent placeholders: \(line)")
            rows[fields[0]] = fields
        }

        // Catch untranslated UI additions without importing SwiftUI or starting the receiver.
        let directory = root.appendingPathComponent("Sources/App")
        let sources = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let literal = try NSRegularExpression(pattern: #"\bloc\("([^"]+)"\)"#)
        var missing = Set<String>()
        for source in sources where source.pathExtension == "swift" {
            let code = try String(contentsOf: source, encoding: .utf8) as NSString
            for match in literal.matches(in: code as String, range: NSRange(location: 0, length: code.length)) {
                let key = code.substring(with: match.range(at: 1))
                if !key.contains("\\("), rows[key] == nil { missing.insert(key) }
            }
        }
        precondition(missing.isEmpty, "Missing translations: \(missing.sorted())")

        let suite = "iPadCast.LanguageTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for (preferred, choice) in [
            (["zh-Hans-CN"], "zh-Hans"), (["zh-Hant-HK"], "zh-HK"),
            (["zh-Hant-CN"], "zh-HK"), (["zh-Hans-HK"], "zh-Hans"),
            (["zh_TW"], "zh-HK"), (["yue-HK"], "zh-HK"),
            (["en-US", "zh-CN"], "en"), (["fr", "zh-CN"], "zh-Hans"), (["de"], "en")
        ] {
            let loc = Language(defaults: defaults, translationURL: file, preferredLanguages: preferred)
            precondition(loc.choice == "auto" && loc.locale.identifier == choice)
        }

        let loc = Language(defaults: defaults, translationURL: file, preferredLanguages: ["en"])
        for (index, language) in ["en", "zh-HK", "zh-Hans"].enumerated() {
            loc.choice = language
            precondition(Language(defaults: defaults, translationURL: file).choice == language)
            for (key, fields) in rows {
                precondition(loc(key) == fields[index], "Wrong language for \(key)")
            }
            precondition(loc.nativeName("zh-HK") == rows["English"]?[1])
            precondition(loc.nativeName("zh-Hans") == rows["English"]?[2])
            let export = loc("Export Recording Diagnostic Log…")
            precondition(export.hasPrefix(loc("Export")) && export.hasSuffix("…"))
            let star = loc("Star iPadCast on GitHub")
            let issues = loc("View or Report Issues on GitHub")
            precondition(star.contains("iPadCast") && star.contains("GitHub") && issues.contains("GitHub"))
            precondition(star != issues && !star.hasSuffix("…") && !issues.hasSuffix("…"))
            func expected(_ key: String) -> String { rows[key]![index] }
            let example = expected("Example {}").replacingOccurrences(of: "{}", with: "17")
            let retry = expected("Retrying in {}s").replacingOccurrences(of: "{}", with: "15")
            precondition(loc("Example 17 · CSV saved") == example + " · " + expected("CSV saved"))
            precondition(loc("Slip · CSV only · OBS rejected the chapter") ==
                         [expected("Slip"), expected("CSV only"), expected("OBS rejected the chapter")].joined(separator: " · "))
            precondition(loc("OBS timed out · Retrying in 15s") == expected("OBS timed out") + " · " + retry)
            for message in ["Recording switched to a new file. Check for a gap after saving.",
                            "Recording continued in a new file. Check for a gap.",
                            "Recording failed. Check the recording folder."] {
                let detail = " · AVFoundation -11800 (OSStatus -16364)"
                precondition(loc(message + detail) == expected(message) + detail)
            }
            precondition(loc("Example external") == "Example external" && loc("HEVC") == "HEVC")
        }
        loc.choice = "auto"
        precondition(loc.locale.identifier == "en")
        defaults.set("unavailable", forKey: "language")
        let fallback = Language(defaults: defaults, translationURL: nil, preferredLanguages: ["zh-HK"])
        precondition(fallback.choice == "auto" && fallback("Settings") == "Settings")
        print("Language tests passed. \(rows.count) strings checked across 3 languages.")
    }
}
