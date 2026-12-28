import SwiftUI

extension OBSAudioInput {
    func title(_ loc: Language) -> String {
        source == .microphone ? loc("Microphone") : loc("iPad audio")
    }

    func warning(_ loc: Language, engine: Engine, recording: Bool) -> String? {
        guard let issue = issue(recording: recording, playbackMuted: engine.muted,
                                playing: engine.audio.hasSound, dropped: engine.audio.droppedRecently) else { return nil }
        let reason: String
        switch issue {
        case .missing: reason = loc("Source missing. Select another input.")
        case .muted: reason = loc("Muted in OBS")
        case .faderDown: reason = loc("Raise the fader in OBS.")
        case .monitorOnly: reason = loc("Monitor Only is on in OBS.")
        case .noTracks: reason = loc("Assign an audio track in OBS.")
        case .notRecorded: reason = loc("OBS isn’t recording any of this source’s tracks. Check Output settings.")
        case .inputHot: reason = loc("Input at full scale. Lower the mic gain.")
        case .hot: reason = loc("Near clipping. Lower the OBS fader.")
        case .noMeter: reason = loc("No meter data. Check the OBS source.")
        case .silent:
            reason = source == .microphone ? loc("No sound for 8 seconds.") : loc("OBS is silent. Reselect iPadCast in OBS.")
        case .playbackMuted: reason = loc("Unmute iPadCast for app capture.")
        case .playbackDrops: reason = loc("Audio packets dropped. Check the connection.")
        }
        return title(loc) + " · " + reason
    }
}

/// Every level meter shows the top 60 dB. A peak of −100 is digital silence.
enum MeterScale {
    static func fraction(_ db: Double) -> Double { min(1, max(0, (db + 60) / 60)) }
    static func label(_ db: Double) -> String { db > -100 ? String(format: "%.1f dBFS", db) : "−∞ dBFS" }
}

struct RecordingSound: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @ObservedObject var microphone: OBSAudioInput
    @ObservedObject var iPad: OBSAudioInput
    @Binding var microphoneSync: SyncDraft
    @Binding var iPadSync: SyncDraft
    @State private var setup = false
    @State private var showTools = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if obs.connected {
                if !obs.active {
                    HStack {
                        Text(loc("Sound")).sectionHeading()
                        Spacer()
                        SymbolButton(loc("Mic Setup…"), "slider.horizontal.3",
                                     hint: loc("Microphone, noise reduction, EQ and compressor")) { setup = true }
                            .disabled(obs.busy || microphone.adjusting || microphone.step != nil)
                    }
                }
                SourceControls(input: microphone, excluding: iPad.name, sync: $microphoneSync)
                SourceControls(input: iPad, excluding: microphone.name, sync: $iPadSync)
            }
            if !obs.active {
                DisclosureGroup(isExpanded: $showTools) {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(loc("Buffer iPad audio for recording"), isOn: $engine.recordingBuffer)
                            .toggleStyle(PanelSwitchStyle())
                            .disabled(obs.busy)
                        if engine.recordingBuffer {
                            Text(loc("Adds about 180 ms to absorb dropouts. Check iPad sync before recording."))
                                .supportingText()
                        }
                        VerifyRecordingButton(external: true)
                    }
                    .padding(.top, 8)
                } label: {
                    HStack {
                        Text(loc("Audio tools")).fontWeight(.semibold)
                        if engine.recordingBuffer && !showTools {
                            Spacer()
                            Label("+180 ms", systemImage: "clock")
                                .font(.callout.monospacedDigit())
                                .help(loc("Adds about 180 ms to absorb dropouts. Check iPad sync before recording."))
                                .accessibilityLabel(loc("Buffer iPad audio for recording"))
                                .accessibilityValue("+180 ms")
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $setup) { MicrophoneView(input: microphone) }
    }
}

struct SoundSourcePicker: View {
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @ObservedObject var input: OBSAudioInput
    let excluding: String
    var microphonesOnly = false

    private var choices: [String] {
        microphonesOnly ? obs.inputs.filter(obs.micSources.contains) : obs.inputs
    }

    var body: some View {
        Picker(input.title(loc), selection: Binding(get: { input.name }, set: { obs.select($0, for: input) })) {
            Text(loc("Checks off")).tag("")
            if !input.name.isEmpty && !choices.contains(input.name) {
                Text(verbatim: input.name).tag(input.name)
            }
            ForEach(choices, id: \.self) { name in
                Text(verbatim: name).lineLimit(1).truncationMode(.middle).tag(name)
                    .disabled(name == excluding)
            }
        }
        .pickerStyle(.menu)
        .disabled(obs.busy || input.adjusting)
        .help(input.name.isEmpty ? (input.source == .iPad
              ? loc("For iPad sound, add macOS Audio Capture in OBS and choose iPadCast.")
              : loc("Choose an OBS audio source to check.")) : input.name)
    }
}

private struct SourceControls: View {
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @ObservedObject var input: OBSAudioInput
    let excluding: String
    @Binding var sync: SyncDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SoundSourcePicker(input: input, excluding: excluding)
            if !input.name.isEmpty {
                SoundReadout(input: input)
                HStack(spacing: 8) {
                    if !obs.active && input.step == nil {
                        SymbolButton(input.source == .microphone ? loc("Test Mic") : loc("Test iPad"), "waveform") {
                            obs.startCheck(input)
                        }
                        .disabled(!input.available || input.muted || input.adjusting || obs.busy)
                    }
                    Spacer(minLength: 0)
                    Toggle(isOn: $sync.expanded) {
                        Label(loc("Tracks & Sync"), systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
                    }
                    .toggleStyle(.button)
                    .help(loc("Tracks & Sync"))
                        .accessibilityLabel(input.title(loc) + " · " + loc("Tracks & Sync"))
                }
                if sync.expanded { syncControls }
            }
        }
        .smoothChange(sync.expanded)
        .onChange(of: input.session, initial: true) { _, _ in updateOffset() }
        .onChange(of: input.syncOffset) { _, _ in updateOffset() }
    }

    private func updateOffset() {
        sync.updateOffset(input: input.session, milliseconds: input.syncOffset)
    }

    private var syncControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let tracks = input.recordedTracks ?? input.tracks, !tracks.isEmpty {
                let title = input.recordedTracks == nil
                    ? (tracks.count == 1 ? loc("Mixer track") : loc("Mixer tracks"))
                    : (tracks.count == 1 ? loc("Recording track") : loc("Recording tracks"))
                Text(title + " " + tracks.map(String.init).joined(separator: ", "))
                    .font(.callout.monospacedDigit()).foregroundStyle(.supportingLabel)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(loc("Check which tracks OBS writes in Output settings."))
            }
            if input.syncOffset == nil {
                Text(loc("Audio offset unavailable")).supportingText()
            } else {
                HStack(spacing: 8) {
                    Text(loc("Offset (ms)")).font(.callout).accessibilityHidden(true)
                    TextField(loc("Offset (ms)"), text: $sync.offset)
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 68)
                        .monospacedDigit()
                        .accessibilityLabel(loc("Offset (ms)"))
                    Spacer(minLength: 0)
                    Button(loc("Apply to OBS")) {
                        guard let value = sync.validOffset else { return }
                        obs.setSyncOffset(value, for: input)
                    }
                    .disabled(obs.busy || sync.validOffset == nil || sync.validOffset == input.syncOffset)
                }
                .disabled(input.offsetChange == .applying)
                offsetFeedback
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
            }
        }
    }

    @ViewBuilder private var offsetFeedback: some View {
        switch input.offsetChange {
        case .applying:
            Text(loc("Checking the offset in OBS…")).foregroundStyle(.supportingLabel)
        case .verified(let value) where value == sync.validOffset:
            Label(loc("Offset verified in OBS"), systemImage: "checkmark.circle")
        case .failed(let value) where value == sync.validOffset:
            Label(loc("Offset not confirmed. Check the source in OBS."), systemImage: "exclamationmark.triangle")
        default:
            if sync.validOffset == nil {
                Label(loc("Offset range is −950 to 20000 ms"), systemImage: "exclamationmark.circle")
            } else {
                Text(loc("Add time if the sound is early. Subtract time if it’s late.")).supportingText()
            }
        }
    }
}

/// Shared by the recording inspector and the microphone setup sheet.
struct SoundReadout: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @ObservedObject var input: OBSAudioInput

    private func level(_ db: Double?) -> String {
        db.map(MeterScale.label) ?? loc("No meter")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let db = input.reading.db
            let reading = input.muted ? loc("Muted") : level(db)
            HStack(spacing: 8) {
                if let db, !input.muted {
                    ProgressView(value: MeterScale.fraction(db))
                        .tint(input.reading.hot ? Color.red : Color.accentColor)
                } else {
                    Spacer(minLength: 0)
                }
                Text(verbatim: reading).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
            }
            .frame(minHeight: 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(input.title(loc) + " " + loc("Input level"))
            .accessibilityValue(reading)
            if !obs.paused, let warning = input.warning(loc, engine: engine, recording: obs.recording) {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let step = input.step {
                HStack {
                    Text(step.phase.prompt(loc)).fontWeight(.medium)
                    Text("\(step.secondsLeft) s").monospacedDigit()
                    Spacer(minLength: 0)
                    Button(loc("Cancel")) { input.cancelCheck() }
                }
            } else if let report = input.report {
                Text(report.advice.message(loc, external: true)).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if let peak = report.peak {
                        Text(loc("Peak") + " " + level(peak))
                    }
                    if let room = report.roomLevel {
                        Text(loc("Room") + " " + level(room))
                    }
                }
                .font(.callout.monospacedDigit()).foregroundStyle(.supportingLabel)
            }
            if !obs.active {
                if let target = input.suggestedDB, let original = input.volumeDB {
                    Text(loc("OBS Fader") + String(format: " %.1f dB", original)).monospacedDigit()
                    Button(loc("Set OBS fader") + String(format: " %.1f dB", target)) {
                        obs.adjust(input)
                    }
                    .disabled(input.adjusting || obs.busy)
                }
                if let undo = input.undoDB {
                    if input.step == nil && input.report == nil && !input.adjustmentFailed {
                        Text(loc("OBS fader verified. Test again to check the new level."))
                            .foregroundStyle(.supportingLabel).fixedSize(horizontal: false, vertical: true)
                    }
                    Button(loc("Restore OBS fader") + String(format: " %.1f dB", undo)) {
                        obs.adjust(input, undo: true)
                    }
                    .disabled(input.adjusting || input.muted || obs.busy || input.step != nil)
                }
                if input.adjustmentFailed {
                    Label(loc("Fader change not confirmed. Check OBS."), systemImage: "exclamationmark.triangle")
                }
            }
        }
        .font(.callout)
    }
}

extension SoundCheck.Phase {
    func prompt(_ loc: Language) -> String {
        switch self {
        case .room: return loc("Stay quiet")
        case .speech: return loc("Speak normally")
        case .playback: return loc("Play iPad audio")
        }
    }
}

extension SoundCheck.Advice {
    func message(_ loc: Language, external: Bool = false) -> String {
        switch self {
        case .noMeter: return external ? loc("No meter data. Check the OBS source.") : loc("No sound detected. Check the input.")
        case .noSignal: return loc("No sound detected. Check the input.")
        case .tooBrief: return loc("Too little sound. Test again.")
        case .reduceInput: return loc("Input at full scale. Lower the mic gain.")
        case .noisyRoom: return loc("Voice close to room level. Move nearer the mic and retest.")
        case .background: return loc("Background audible. Try noise reduction and retest.")
        case .low: return loc("Low peak. Check the source level.")
        case .high: return loc("High peak. Leave more headroom.")
        case .inRange: return loc("Peak in range")
        }
    }
}
