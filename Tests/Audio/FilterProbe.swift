import Foundation

typealias OBSData = [String: Any]

/// Real OBS filters, synthetic samples. This process never loads a scene,
/// creates a capture device, or talks to a running copy of OBS.
@main
struct FilterProbe {
    static let rate = 48_000

    static func input() -> [Float] {
        var seed: UInt32 = 367
        var fan = 0.0
        return (0..<(7 * rate)).map { i in
            let phase = Double(i) * 2 * Double.pi / Double(rate)
            let second = i / rate
            if second < 3 {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                fan = 0.94 * fan + 0.06 * (Double(seed) / Double(UInt32.max) - 0.5)
                return Float(fan * 0.16 + 0.005 * sin(120 * phase) + 0.003 * sin(60 * phase))
            }
            let hz = [100.0, 2400, 10000, 1000][second - 3]
            return Float(sin(hz * phase) * (second == 6 ? 0.8 : 0.1))
        }
    }

    static func probe(_ effects: Set<MicEffect>, _ settings: MicSettings, _ samples: [Float]) -> [Double] {
        // A neutral private source hosts the chain. Its own filter callback
        // never runs because it is not attached to another source.
        let source = obs_source_create_private(MicEffect.eq.kind, "Synthetic input", nil)!
        defer { obs_source_release(source) }
        for effect in MicEffect.allCases where effects.contains(effect) {
            let data = try! JSONSerialization.data(withJSONObject: settings.parameters(effect))
            let config = obs_data_create_from_json(String(decoding: data, as: UTF8.self))!
            let filter = obs_source_create_private(effect.kind, effect.name, config)!
            obs_data_release(config)
            obs_source_filter_add(source, filter)
            obs_source_release(filter)
        }
        var result = [Float](repeating: 0, count: samples.count)
        precondition(processAudio(source, samples, &result, UInt32(samples.count)))
        precondition(result.allSatisfy(\.isFinite))
        return (2...6).map { second in
            var levels = RecordingLevels()
            let start = second * rate + rate / 3
            levels.add(Array(result[start..<((second + 1) * rate)]))
            return levels.rms!
        }
    }

    static func main() {
        precondition(startFilters(CommandLine.arguments[1], CommandLine.arguments[2]))
        defer { obs_shutdown() }
        var settings = MicSettings()
        settings.speechPreset(available: Set(MicEffect.allCases))
        let samples = input()
        let dry = probe([], settings, samples)
        let eq = probe([.eq], settings, samples)
        let compressor = probe([.compressor], settings, samples)
        precondition(abs(dry[1] + 23.01) < 0.02)
        precondition(eq[1] < dry[1] - 1 && eq[2] > dry[2] + 0.5 && eq[3] > dry[3] + 0.5)
        precondition(compressor[4] < dry[4] - 6 && compressor[4] > dry[4] - 20)
        print("EQ and compressor passed. Loud tone RMS \(dry[4]) → \(compressor[4]) dBFS")
        var tested = Set<MicSettings.NoiseMethod>()
        for kind in [MicEffect.noise.kind, "noise_suppress_filter"] {
            guard let defaults = obs_get_source_defaults(kind) else { continue }
            defer { obs_data_release(defaults) }
            let name = String(cString: obs_data_get_string(defaults, "method"))
            guard let method = MicSettings.NoiseMethod(rawValue: name), tested.insert(method).inserted else { continue }
            settings.noiseMethod = method
            let noise = probe([.noise], settings, samples)
            let full = probe(settings.enabled, settings, samples)
            precondition(noise[0] < dry[0] - 6 && full[0] < dry[0] - 6)
            precondition(full[4] < -6 && full[4] > -45)
            print("\(name) and speech preset passed. Fan RMS \(dry[0]) → \(full[0]) dBFS")
        }
        precondition(!tested.isEmpty)
    }
}
