import SwiftUI

struct MicrophoneView: View {
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var input: OBSAudioInput
    @State private var profile: MicProfile?
    @State private var loadedSession: UUID?
    @State private var draft = MicSettings()
    @State private var showEffects = false
    @State private var working = false
    @State private var verified = false
    @State private var failure: MicError?

    private var changed: Bool { profile.map { $0.settings != draft } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text(loc("Microphone Setup")).font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if input.available {
                    if working && profile != nil {
                        ProgressView().controlSize(.small)
                            .accessibilityLabel(loc("Updating microphone settings"))
                    }
                    Button { Task { await load() } } label: {
                        Label(loc("Reload from OBS"), systemImage: "arrow.clockwise")
                    }
                    .disabled(working || input.step != nil)
                    .help(loc("Reload from OBS"))
                }
            }
            SoundSourcePicker(input: input, excluding: obs.iPadAudio.name, microphonesOnly: true)
                .disabled(working)

            if let profile, loadedSession == input.session {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        devicePicker(profile)
                        processing(profile)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(working || input.step != nil)
                    .padding(4)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else if !input.available {
                let hasMic = obs.micSources.contains { $0 != obs.iPadAudio.name }
                ContentUnavailableView {
                    Label(hasMic ? loc("Choose a Microphone") : loc("No Microphone Source"), systemImage: "mic")
                } description: {
                    if !hasMic {
                        Text(loc("In OBS, add Audio Input Capture. Select that source here to choose a device and adjust your voice."))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let failure {
                ContentUnavailableView {
                    Label(loc("Microphone Settings Unavailable"), systemImage: "mic.slash")
                } description: {
                    Text(message(failure))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView(loc("Loading microphone settings"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if profile != nil, let failure {
                Label(message(failure), systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else if changed {
                Text(loc("Applying changes affects every OBS scene that uses this microphone."))
                    .supportingText()
            } else if verified {
                Label(loc("OBS settings verified"), systemImage: "checkmark.circle")
                    .font(.callout)
            }
            if input.available { SoundReadout(input: input) }
            actions
        }
        .padding(20)
        .frame(width: 480, height: showEffects ? 560 : 396)
        .liquidButton()
        .frostedWindow()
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
            let missing = !profile.devices.contains { $0.id == draft.device }
            let placeholder = GlassOption(draft.device, loc("Device unavailable"), enabled: false)
            let devices = profile.devices.map { GlassOption($0.id, $0.name) }
            GlassPicker(title: loc("Input device"), selection: $draft.device,
                        options: (missing ? [placeholder] : []) + devices, alignWith: loc("Microphone"))
            if profile.devices.isEmpty {
                Text(loc("No devices found. Check microphone access for OBS in System Settings, then reload."))
                    .supportingText()
            }
        }
    }

    private func processing(_ profile: MicProfile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button(loc("Speech Preset")) {
                    draft.speechPreset(available: profile.available)
                    if !profile.noiseMethods.contains(draft.noiseMethod), let first = profile.noiseMethods.first {
                        draft.noiseMethod = first
                    }
                }
                .disabled(profile.available.isEmpty)
                Button(loc("Bypass Effects")) { draft.enabled.removeAll() }
                    .help(loc("Disable only the filters added by iPadCast."))
                    .disabled(draft.enabled.isEmpty)
            }
            DisclosureGroup(isExpanded: $showEffects) {
                effectControls(profile).padding(.top, 8)
            } label: {
                Text(loc("Adjust effects")).fontWeight(.semibold)
            }
        }
    }

    private func effectControls(_ profile: MicProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            effect(.noise, loc("Noise reduction"), profile)
            if draft.enabled.contains(.noise), profile.available.contains(.noise) {
                HStack {
                    Text(loc("Method")).accessibilityHidden(true)
                    GlassSegments(title: loc("Method"), selection: $draft.noiseMethod,
                                  options: profile.noiseMethods.map {
                                      GlassOption($0, $0 == .speex ? "Speex" : "RNNoise")
                                  })
                }
                .disabled(profile.noiseMethods.count == 1 && profile.noiseMethods.first == draft.noiseMethod)
                .help(draft.noiseMethod == .rnnoise ? loc("For voice with fan noise or hum.") :
                      loc("For steady hiss. Suppression is set to −20 dB."))
            }
            effect(.eq, loc("Three-band EQ"), profile)
            if draft.enabled.contains(.eq), profile.available.contains(.eq) {
                slider(loc("Low"), $draft.low, -20...20)
                slider(loc("Mid"), $draft.mid, -20...20)
                slider(loc("High"), $draft.high, -20...20)
            }
            effect(.compressor, loc("Compressor"), profile)
            if draft.enabled.contains(.compressor), profile.available.contains(.compressor) {
                slider(loc("Threshold"), $draft.threshold, -60...0)
                slider(loc("Ratio"), $draft.ratio, 1...32, ratio: true)
            }
        }
        .smoothChange(draft.enabled)
    }

    private func effect(_ effect: MicEffect, _ title: String, _ profile: MicProfile) -> some View {
        let supported = profile.available.contains(effect)
        return Toggle(isOn: Binding(get: { draft.enabled.contains(effect) }, set: { on in
            if on { draft.enabled.insert(effect) } else { draft.enabled.remove(effect) }
        })) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                if !supported {
                    Text(profile.external.contains(effect) ? loc("Managed in OBS") : loc("Unavailable"))
                        .supportingText()
                }
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .disabled(!supported && !draft.enabled.contains(effect))
        .toggleStyle(PanelSwitchStyle())
        .controlSize(.small)
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        ratio: Bool = false) -> some View {
        let text = String(format: ratio ? "%.1f:1" : "%+.1f dB", value.wrappedValue)
        // Retain half-unit increments without drawing up to 121 tick marks.
        let stepped = Binding(get: { value.wrappedValue }, set: { position in
            value.wrappedValue = (position * 2).rounded() / 2
        })
        return HStack {
            Text(title).frame(width: 88, alignment: .leading).accessibilityHidden(true)
            Slider(value: stepped, in: range)
                .accessibilityLabel(title).accessibilityValue(text)
            Text(text).monospacedDigit().frame(width: 70, alignment: .trailing).accessibilityHidden(true)
        }
        .frame(minHeight: 28)
    }

    private var actions: some View {
        let hint = loc("Stay quiet for 2 seconds, then speak for 5. The check uses OBS levels and saves no audio.")
        return HStack(spacing: 8) {
            Spacer()
            Button(changed ? loc("Cancel") : loc("Done")) { dismiss() }
                .keyboardShortcut(.cancelAction).disabled(working)
            if changed, let profile {
                Button(loc("Apply and Check")) { Task { await apply(profile) } }
                    .liquidButton(prominent: true)
                    .disabled(working || input.adjusting || !profile.supports(draft))
                    .help(hint)
                    .accessibilityHint(hint)
            } else if input.available && input.step == nil {
                Button(loc("Test Mic")) { obs.startCheck(input) }
                    .liquidButton(prominent: true)
                    .disabled(working || input.muted || input.adjusting)
                    .help(hint)
                    .accessibilityHint(hint)
            }
        }
        .controlSize(.large)
    }

    private func load() async {
        let session = input.session
        // Keep the form in place when refreshing the same device. Never
        // display another source's settings while its replacement loads.
        if loadedSession != session {
            profile = nil
            showEffects = false
        }
        failure = nil
        verified = false
        guard input.available else { working = false; return }
        working = true
        defer { if session == input.session { working = false } }
        do {
            let fresh = try await obs.readMicrophone()
            guard !Task.isCancelled, session == input.session else { return }
            loadedSession = session
            profile = fresh
            draft = fresh.settings
        } catch {
            if !Task.isCancelled, session == input.session {
                profile = nil
                failure = error as? MicError ?? .readFailed
            }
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
