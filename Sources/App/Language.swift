import Combine
import Foundation

/// Translate only when presenting a string. OBS payloads, recording metadata,
/// preferences and user-supplied device names remain stable across languages.
final class Language: ObservableObject {
    private static let preference = "language"
    private static let choices = ["auto", "en", "zh-HK", "zh-Hans"]
    private let defaults: UserDefaults
    private let automatic: String
    private let rows: [String: [String]]

    @Published var choice: String {
        didSet {
            guard Self.choices.contains(choice) else { choice = "auto"; return }
            defaults.set(choice, forKey: Self.preference)
        }
    }

    private var current: String { choice == "auto" ? automatic : choice }
    var locale: Locale { Locale(identifier: current) }

    init(defaults: UserDefaults = .standard,
         translationURL: URL? = Bundle.main.url(forResource: "Translations", withExtension: "tsv"),
         preferredLanguages: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        automatic = Self.preferred(preferredLanguages)
        let stored = defaults.string(forKey: Self.preference) ?? "auto"
        choice = Self.choices.contains(stored) ? stored : "auto"
        var table = [String: [String]]()
        if let translationURL, let text = try? String(contentsOf: translationURL, encoding: .utf8) {
            for line in text.split(whereSeparator: \.isNewline).dropFirst() {
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                if fields.count == 3, fields.allSatisfy({ !$0.isEmpty }) { table[fields[0]] = fields }
            }
        }
        rows = table
    }

    private static func preferred(_ languages: [String]) -> String {
        for id in languages {
            let tags = id.lowercased().split { $0 == "-" || $0 == "_" }
            switch tags.first {
            case "en": return "en"
            case "zh", "yue":
                // Explicit script takes precedence over region.
                if tags.contains("hans") { return "zh-Hans" }
                if tags.contains(where: { ["hant", "hk", "mo", "tw", "yue"].contains($0) }) {
                    return "zh-HK"
                }
                return "zh-Hans"
            default: continue
            }
        }
        return "en"
    }

    /// Always use each language's own name in the picker.
    func nativeName(_ code: String) -> String {
        let index = code == "zh-HK" ? 1 : code == "zh-Hans" ? 2 : 0
        return rows["English"]?[index] ?? (code == "en" ? "English" : code)
    }

    func callAsFunction(_ key: String) -> String {
        let language = current
        guard language != "en", !key.isEmpty else { return key }
        let index = language == "zh-HK" ? 1 : 2
        if let row = rows[key] { return row[index] }
        // Composite OBS notices include chapter names and retry timers.
        if key.contains(" · ") {
            return key.components(separatedBy: " · ").map(callAsFunction).joined(separator: " · ")
        }
        for (prefix, suffix) in [("Example ", ""), ("Retrying in ", "s")] {
            guard key.hasPrefix(prefix), key.hasSuffix(suffix) else { continue }
            let number = key.dropFirst(prefix.count).dropLast(suffix.count)
            guard !number.isEmpty, number.allSatisfy(\.isNumber),
                  let row = rows[prefix + "{}" + suffix] else { continue }
            return row[index].replacingOccurrences(of: "{}", with: number)
        }
        return key
    }
}
