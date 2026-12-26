import SwiftUI

struct MicrophoneView: View {
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var input: OBSAudioInput
    @State private var profile: MicProfile?
    @State private var draft = MicSettings()
    @State private var working = false
    @State private var verified = false
    @State private var failure: MicError?

    private var changed: Bool { profile.map { $0.settings != draft } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(loc("Microphone setup")).font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button(loc("Reload from OBS")) { Task { await load() } }
                    .disabled(working || !input.available || input.step != nil)
            }
            SoundSourcePicker(input: input, excluding: obs.iPadAudio.name, microphonesOnly: true)
                .disabled(working)
            if let profile {
                devicePicker(profile)
                Divider()
                ScrollView {
                    processing(profile)
                        .disabled(working || input.step != nil)
                        .padding(.horizontal, 3).padding(.vertical, 2)
                }
                .scrollBounceBehavior(.basedOnSize)
                Divider()
            } else {
                Spacer(minLength: 0)
                if failure == nil && !working {
                    Text(loc("In OBS, add Audio Input Capture. Select that source here to choose a device and adjust your voice."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if let failure {
                Label(message(failure), systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if verified && !changed {
                Label(loc("OBS settings verified"), systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium)).foregroundStyle(.green)
            }
            if input.available {
                SoundReadout(input: input)
                if input.step == nil {
                    Text(loc("Stay quiet for 2 seconds, then speak for 5. The check uses OBS levels and saves no audio."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            actions
        }
        .padding(24).frame(width: 500, height: 600)
        .background { CastBackdrop() }
        .interactiveDismissDisabled(working)
        .task(id: input.session) { await load() }
        .onChange(of: obs.connected) { _, on in if !on { dismiss() } }
        .onChange(of: obs.active) { _, on in if on { dismiss() } }
        .onChange(of: draft) { _, _ in
            if changed {
                verified = false
                input.cancelCheck()
            }
        }
    }

    private func devicePicker(_ profile: MicProfile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(loc("Input device"), selection: $draft.device) {
                if !profile.devices.contains(where: { $0.id == draft.device }) {
                    Text(loc("Device unavailable")).tag(draft.device)
                }
                ForEach(profile.devices) { device in
                    Text(verbatim: device.name).lineLimit(1).truncationMode(.middle).tag(device.id)
                }
            }
            .disabled(working || input.step != nil)
            Text(profile.devices.isEmpty ? loc("No devices found. Check microphone access for OBS in System Settings, then reload.") :
                 loc("Applying changes affects every OBS scene that uses this microphone."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func processing(_ profile: MicProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(loc("Voice processing")).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(loc("Speech preset")) {
                    draft.speechPreset(available: profile.available)
                    if !profile.noiseMethods.contains(draft.noiseMethod), let first = profile.noiseMethods.first {
                        draft.noiseMethod = first
                    }
                }
                .disabled(profile.available.isEmpty)
                Button(loc("Bypass effects")) { draft.enabled.removeAll() }
                    .help(loc("Disable only the filters added by iPadCast."))
                    .disabled(draft.enabled.isEmpty)
            }
            .buttonStyle(.link)
            effect(.noise, loc("Noise reduction"), profile)
            if draft.enabled.contains(.noise), profile.available.contains(.noise) {
                Picker(loc("Method"), selection: $draft.noiseMethod) {
                    ForEach(profile.noiseMethods, id: \.self) { method in
                        Text(verbatim: method == .speex ? "Speex" : "RNNoise").tag(method)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(profile.noiseMethods.count == 1 && profile.noiseMethods.first == draft.noiseMethod)
                Text(draft.noiseMethod == .rnnoise ? loc("For voice with fan noise or hum.") :
                     loc("For steady hiss. Suppression is set to −20 dB."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            effect(.eq, loc("Three-band EQ"), profile)
            if draft.enabled.contains(.eq) {
                slider(loc("Low"), $draft.low, -20...20)
                slider(loc("Mid"), $draft.mid, -20...20)
                slider(loc("High"), $draft.high, -20...20)
            }
            effect(.compressor, loc("Compressor"), profile)
            if draft.enabled.contains(.compressor) {
                slider(loc("Threshold"), $draft.threshold, -60...0)
                slider(loc("Ratio"), $draft.ratio, 1...32, ratio: true)
            }
        }
    }

    private func effect(_ effect: MicEffect, _ title: String, _ profile: MicProfile) -> some View {
        let supported = profile.available.contains(effect)
        return HStack {
            Toggle(isOn: Binding(get: { draft.enabled.contains(effect) }, set: { on in
                if on { draft.enabled.insert(effect) } else { draft.enabled.remove(effect) }
            })) {
                HStack {
                    Text(title).fontWeight(.medium)
                    Spacer()
                    if !supported {
                        Text(profile.external.contains(effect) ? loc("Managed in OBS") : loc("Unavailable"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!supported && !draft.enabled.contains(effect))
            .toggleStyle(.switch).controlSize(.small)
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        ratio: Bool = false) -> some View {
        let text = String(format: ratio ? "%.1f∶1" : "%+.1f dB", value.wrappedValue)
        return HStack {
            Text(title).frame(width: 88, alignment: .leading).accessibilityHidden(true)
            Slider(value: value, in: range, step: 0.5)
                .accessibilityLabel(title).accessibilityValue(text)
            Text(text).monospacedDigit().frame(width: 70, alignment: .trailing).accessibilityHidden(true)
        }
        .font(.callout)
    }

    private var actions: some View {
        HStack {
            Button(changed ? loc("Cancel") : loc("Done")) { dismiss() }
                .keyboardShortcut(.cancelAction).disabled(working)
            Spacer()
            if changed, let profile {
                Button(loc("Apply and check")) { Task { await apply(profile) } }
                    .buttonStyle(CapsuleActionStyle(prominent: true))
                    .disabled(working || input.adjusting || !profile.supports(draft))
            } else if input.available && input.step == nil {
                Button(loc("Test mic")) { obs.startCheck(input) }
                    .buttonStyle(CapsuleActionStyle(prominent: true))
                    .disabled(working || input.muted || input.adjusting)
            }
        }
        .buttonStyle(CapsuleActionStyle())
    }

    private func load() async {
        let session = input.session
        profile = nil
        failure = nil
        verified = false
        guard input.available else { working = false; return }
        working = true
        defer { if session == input.session { working = false } }
        do {
            let fresh = try await obs.readMicrophone()
            guard session == input.session else { return }
            profile = fresh
            draft = fresh.settings
        } catch {
            if session == input.session { failure = error as? MicError ?? .readFailed }
        }
    }

    private func apply(_ original: MicProfile) async {
        failure = nil
        working = true
        defer { working = false }
        do {
            let confirmed = try await obs.applyMicrophone(draft, to: original)
            profile = confirmed
            draft = confirmed.settings
            verified = true
            obs.startCheck(input)
        } catch {
            verified = false
            failure = error as? MicError ?? .applyFailed
        }
    }

    private func message(_ error: MicError) -> String {
        switch error {
        case .notMicrophone: return loc("Select an OBS Audio Input Capture source to edit the mic.")
        case .unavailable: return loc("Reconnect to OBS and stop recording before editing the mic.")
        case .readFailed: return loc("Could not read mic settings. Check OBS and reload.")
        case .changed: return loc("Device or filters changed in OBS. Reload before applying.")
        case .applyFailed, .verificationFailed:
            return loc("Could not verify all changes. Some may be active. Reload and check OBS.")
        }
    }
}
