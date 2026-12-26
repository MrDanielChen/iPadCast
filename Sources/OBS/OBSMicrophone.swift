import Foundation

/// The filter names are persistent identifiers in OBS, independent of UI language.
enum MicEffect: Int, CaseIterable {
    case noise, eq, compressor

    var name: String {
        switch self {
        case .noise: return "iPadCast · Noise reduction"
        case .eq: return "iPadCast · EQ"
        case .compressor: return "iPadCast · Compressor"
        }
    }

    var kind: String {
        switch self {
        case .noise: return "noise_suppress_filter_v2"
        case .eq: return "basic_eq_filter"
        case .compressor: return "compressor_filter"
        }
    }

    func matches(_ kind: String) -> Bool {
        self.kind == kind || (self == .noise && kind == "noise_suppress_filter")
    }
}

struct MicSettings: Equatable {
    enum NoiseMethod: String { case rnnoise, speex }

    var device = "default"
    var enabled: Set<MicEffect> = []
    var noiseMethod = NoiseMethod.rnnoise
    var low = 0.0
    var mid = 0.0
    var high = 0.0
    var threshold = -18.0
    var ratio = 3.0

    mutating func speechPreset(available: Set<MicEffect>) {
        enabled = available
        low = -2
        mid = 1
        high = 1
        threshold = -18
        ratio = 3
    }

    func parameters(_ effect: MicEffect) -> OBSData {
        switch effect {
        case .noise:
            return noiseMethod == .speex ? ["method": "speex", "suppress_level": -20] : ["method": "rnnoise"]
        case .eq: return ["low": low, "mid": mid, "high": high]
        case .compressor:
            // Leave 1 dB for transients during the attack and the preset's EQ lift.
            return ["threshold": threshold, "ratio": ratio, "attack_time": 6, "release_time": 120,
                    "output_gain": -1.0, "sidechain_source": "none"]
        }
    }

    static func contains(_ actual: OBSData, values: OBSData) -> Bool {
        values.allSatisfy { key, value in
            (actual[key] as? NSObject)?.isEqual(value as AnyObject) == true
        }
    }

    var valid: Bool {
        [low, mid, high].allSatisfy { (-20...20).contains($0) } &&
            (-60...0).contains(threshold) && (1...32).contains(ratio)
    }
}

enum MicError: Error {
    case unavailable, notMicrophone, readFailed, changed, applyFailed, verificationFailed
}

struct MicProfile {
    struct Device: Identifiable {
        let id: String
        let name: String
    }

    let source: String
    let devices: [Device]
    let noiseMethods: [MicSettings.NoiseMethod]
    let available: Set<MicEffect>
    let external: Set<MicEffect>
    let settings: MicSettings
    fileprivate let filters: [OBSData]
    fileprivate let session: UUID

    fileprivate func filter(_ effect: MicEffect) -> OBSData? {
        filters.first { $0["filterName"] as? String == effect.name }
    }

    func supports(_ desired: MicSettings) -> Bool {
        desired.valid && devices.contains { $0.id == desired.device } &&
            desired.enabled.isSubset(of: available) &&
            (!desired.enabled.contains(.noise) || noiseMethods.contains(desired.noiseMethod))
    }

    fileprivate func matches(_ desired: MicSettings) -> Bool {
        guard desired.device == settings.device, settings.enabled == desired.enabled else { return false }
        var previous = -1
        for effect in MicEffect.allCases where desired.enabled.contains(effect) {
            guard let filter = filter(effect), let actual = filter["filterSettings"] as? OBSData,
                  let index = filter["filterIndex"] as? Int, index > previous else { return false }
            previous = index
            let expected = desired.parameters(effect)
            guard MicSettings.contains(actual, values: expected) else { return false }
        }
        return true
    }
}

/// The only writable hardware source is OBS's macOS Audio Input Capture.
/// Read back the device, filter kinds, order, enable flags and parameters.
@MainActor
struct OBSMicrophone {
    static let inputKind = "coreaudio_input_capture"
    let name: String
    let uuid: String?
    let session: UUID
    let request: (String, OBSData) async throws -> OBSData

    private var input: OBSData { uuid.map { ["inputUuid": $0] } ?? ["inputName": name] }
    private var source: OBSData { uuid.map { ["sourceUuid": $0] } ?? ["sourceName": name] }

    private func capabilities() async throws -> (effects: Set<MicEffect>, methods: [MicSettings.NoiseMethod]) {
        // GetSourceFilterKindList arrived in obs-websocket 5.4. On older
        // servers probe only our known kinds with the read-only defaults API.
        let kinds: [String]?
        do {
            let result = try await request("GetSourceFilterKindList", [:])
            kinds = result["sourceFilterKinds"] as? [String]
        } catch MicError.readFailed {
            kinds = nil
        }
        var available = Set<MicEffect>()
        var methods = [MicSettings.NoiseMethod]()
        for kind in MicEffect.allCases.map(\.kind) + ["noise_suppress_filter"] {
            if let kinds, !kinds.contains(kind) { continue }
            let effect = MicEffect.allCases.first { $0.kind == kind }
            if kinds == nil || MicEffect.noise.matches(kind) {
                let result: OBSData
                do {
                    result = try await request("GetSourceFilterDefaultSettings", ["filterKind": kind])
                } catch MicError.readFailed { continue }
                guard let defaults = result["defaultFilterSettings"] as? OBSData else { continue }
                // The v2 default prefers RNNoise and legacy prefers Speex.
                // Builds with a single library use the same default for both.
                if MicEffect.noise.matches(kind), let raw = defaults["method"] as? String,
                   let method = MicSettings.NoiseMethod(rawValue: raw), !methods.contains(method) {
                    methods.append(method)
                }
            }
            if let effect { available.insert(effect) }
        }
        if methods.isEmpty { available.remove(.noise) }
        return (available, methods)
    }

    func read() async throws -> MicProfile {
        let info = try await request("GetInputSettings", input)
        guard info["inputKind"] as? String == Self.inputKind else { throw MicError.notMicrophone }
        guard let deviceSettings = info["inputSettings"] as? OBSData else { throw MicError.readFailed }
        var properties = input
        properties["propertyName"] = "device_id"
        let list = try await request("GetInputPropertiesListPropertyItems", properties)
        let support = try await capabilities()
        let chain = try await request("GetSourceFilterList", source)
        guard let items = list["propertyItems"] as? [OBSData],
              let filters = chain["filters"] as? [OBSData] else { throw MicError.readFailed }
        let devices = items.compactMap { row -> MicProfile.Device? in
            guard let id = row["itemValue"] as? String, let label = row["itemName"] as? String,
                  !id.isEmpty, row["itemEnabled"] as? Bool != false else { return nil }
            return MicProfile.Device(id: id, name: label)
        }
        var available = support.effects
        let methods = support.methods
        var settings = MicSettings(device: deviceSettings["device_id"] as? String ?? "default")
        if let method = methods.first { settings.noiseMethod = method }
        var external: Set<MicEffect> = []
        for row in filters {
            guard let kind = row["filterKind"] as? String, let label = row["filterName"] as? String,
                  let on = row["filterEnabled"] as? Bool else { throw MicError.readFailed }
            if let effect = MicEffect.allCases.first(where: { $0.name == label }) {
                guard effect.kind == kind, let data = row["filterSettings"] as? OBSData else {
                    throw MicError.changed
                }
                if on { settings.enabled.insert(effect) }
                switch effect {
                case .noise:
                    if let raw = data["method"] as? String, let method = MicSettings.NoiseMethod(rawValue: raw) {
                        settings.noiseMethod = method
                    }
                case .eq:
                    settings.low = data["low"] as? Double ?? 0
                    settings.mid = data["mid"] as? Double ?? 0
                    settings.high = data["high"] as? Double ?? 0
                case .compressor:
                    settings.threshold = data["threshold"] as? Double ?? -18
                    settings.ratio = data["ratio"] as? Double ?? 3
                }
            } else if on, let effect = MicEffect.allCases.first(where: { $0.matches(kind) }) {
                external.insert(effect)
                available.remove(effect)
            }
        }
        guard settings.valid else { throw MicError.readFailed }
        return MicProfile(source: name, devices: devices, noiseMethods: methods, available: available,
                          external: external, settings: settings, filters: filters, session: session)
    }

    func apply(_ desired: MicSettings, to original: MicProfile) async throws -> MicProfile {
        guard original.source == name, original.session == session, desired.valid else { throw MicError.changed }
        // Catch edits made directly in OBS while the sheet was open.
        let current = try await read()
        guard current.settings == original.settings, (current.filters as NSArray).isEqual(original.filters as NSArray),
              current.supports(desired) else { throw MicError.changed }

        if desired.device != current.settings.device {
            var fields = input
            fields["inputSettings"] = ["device_id": desired.device]
            fields["overlay"] = true
            _ = try await request("SetInputSettings", fields)
        }
        var names = current.filters.compactMap { $0["filterName"] as? String }
        for effect in MicEffect.allCases {
            let enabled = desired.enabled.contains(effect)
            let existing = current.filter(effect)
            guard enabled || existing != nil else { continue }
            var fields = source
            fields["filterName"] = effect.name
            if enabled {
                var values = fields
                let params = desired.parameters(effect)
                values["filterSettings"] = params
                if let existing {
                    let actual = existing["filterSettings"] as? OBSData ?? [:]
                    if !MicSettings.contains(actual, values: params) {
                        values["overlay"] = true
                        _ = try await request("SetSourceFilterSettings", values)
                    }
                } else {
                    values["filterKind"] = effect.kind
                    _ = try await request("CreateSourceFilter", values)
                    names.append(effect.name)
                }
                // OBS appends new filters. If noise reduction was added later,
                // move just our new stage ahead of the following stages.
                let later = MicEffect.allCases.filter { $0.rawValue > effect.rawValue }.map(\.name)
                if let i = names.firstIndex(of: effect.name), let j = names.firstIndex(where: later.contains), i > j {
                    var move = fields
                    move["filterIndex"] = j
                    _ = try await request("SetSourceFilterIndex", move)
                    names.insert(names.remove(at: i), at: j)
                }
            }
            if let existing, existing["filterEnabled"] as? Bool != enabled {
                fields["filterEnabled"] = enabled
                _ = try await request("SetSourceFilterEnabled", fields)
            }
        }
        let verified = try await read()
        guard verified.supports(desired), verified.matches(desired) else { throw MicError.verificationFailed }
        return verified
    }
}
