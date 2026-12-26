import Foundation

// Standalone tests for the settings protocol, without a WebSocket or OBS.
typealias OBSData = [String: Any]

@main
struct MicrophoneTests {
    @MainActor
    static func main() async throws {
        var kind = OBSMicrophone.inputKind
        var filters = [OBSData]()
        var devices = [["itemValue": "default", "itemName": "System"],
                       ["itemValue": "usb", "itemName": "External"]]
        var writes = [String]()
        var legacy = true
        var supported = [MicEffect.noise.kind, "noise_suppress_filter", MicEffect.compressor.kind]
        let source = OBSMicrophone(name: "Voice", uuid: nil, session: UUID()) { (command: String, fields: OBSData) async throws -> OBSData in
            switch command {
            case "GetInputSettings":
                precondition(fields["inputName"] as? String == "Voice")
                return ["inputKind": kind, "inputSettings": OBSData()]
            case "GetInputPropertiesListPropertyItems": return ["propertyItems": devices]
            case "GetSourceFilterKindList":
                if legacy { throw MicError.readFailed }
                return ["sourceFilterKinds": supported]
            case "GetSourceFilterDefaultSettings":
                guard let id = fields["filterKind"] as? String, supported.contains(id) else { throw MicError.readFailed }
                let defaults: OBSData = MicEffect.noise.matches(id) ? ["method": "speex"] : [:]
                return ["defaultFilterSettings": defaults]
            case "GetSourceFilterList":
                precondition(fields["sourceName"] as? String == "Voice")
                return ["filters": filters]
            default:
                // Simulate an OBS plugin accepting an edit but not applying it.
                writes.append(command)
                return [:]
            }
        }
        let initial = try await source.read()
        precondition(initial.available == [.noise, .compressor] && initial.noiseMethods == [.speex])
        var desired = initial.settings
        desired.speechPreset(available: initial.available)
        precondition(desired.noiseMethod == .speex && initial.supports(desired))
        desired.noiseMethod = .rnnoise
        precondition(!initial.supports(desired))
        desired.ratio = .infinity
        precondition(!desired.valid)
        desired = initial.settings
        desired.device = "usb"
        devices.removeLast()
        do {
            _ = try await source.apply(desired, to: initial)
            fatalError("Missing device was selected")
        } catch MicError.changed {}
        precondition(writes.isEmpty)

        legacy = false
        supported.append(MicEffect.eq.kind)
        filters = [["filterKind": "noise_suppress_filter", "filterName": "Existing noise suppression",
                    "filterEnabled": true, "filterSettings": OBSData(), "filterIndex": 0]]
        let external = try await source.read()
        precondition(external.external == [.noise] && external.available == [.eq, .compressor])
        desired = external.settings
        desired.enabled = [.noise]
        do {
            _ = try await source.apply(desired, to: external)
            fatalError("Doubled the noise suppression")
        } catch MicError.changed {}
        precondition(writes.isEmpty)
        desired.enabled = [.eq]
        do {
            _ = try await source.apply(desired, to: external)
            fatalError("Missing readback passed")
        } catch MicError.verificationFailed {}
        precondition(writes == ["CreateSourceFilter"])

        filters[0]["filterName"] = MicEffect.compressor.name
        do {
            _ = try await source.read()
            fatalError("Wrong filter type using a managed name")
        } catch MicError.changed {}
        kind = "coreaudio_output_capture"
        do {
            _ = try await source.read()
            fatalError("Allowed edits to an output source")
        } catch MicError.notMicrophone {}
        precondition(writes.count == 1)
        print("Unavailable device, legacy OBS, missing filters, duplicate effects, collisions and failed verification passed.")
    }
}
