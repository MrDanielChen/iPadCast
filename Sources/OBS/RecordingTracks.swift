/// OBS's profile contains the output track selection. The mixer separately
/// describes the tracks each source feeds. Only their intersection is useful.
/// Leave custom outputs and unknown profile formats unverified.
enum RecordingTracks {
    static func read(_ value: (String, String) async -> String?) async -> [Int]? {
        let section: String
        switch await value("Output", "Mode")?.lowercased() {
        case "simple":
            section = "SimpleOutput"
            guard let quality = await value(section, "RecQuality") else { return nil }
            if quality == "Stream" { return [1] }
            if quality != "Lossless" {
                guard let format = await value(section, "RecFormat2") else { return nil }
                if format == "flv" { return [1] }
            }
        case "advanced":
            section = "AdvOut"
            guard await value(section, "RecType") == "Standard",
                  let format = await value(section, "RecFormat2") else { return nil }
            if format == "flv" {
                guard let raw = await value(section, "FLVTrack"), let track = Int(raw),
                      (1...6).contains(track) else { return nil }
                return [track]
            }
        default: return nil
        }
        guard let raw = await value(section, "RecTracks"), let mask = Int(raw), (1...63).contains(mask) else {
            return nil
        }
        return (1...6).filter { mask & (1 << ($0 - 1)) != 0 }
    }
}
