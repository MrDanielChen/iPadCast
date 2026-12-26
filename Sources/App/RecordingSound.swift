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

struct RecordingSound: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @ObservedObject var microphone: OBSAudioInput
    @ObservedObject var iPad: OBSAudioInput
    @State private var setup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(loc("Sound")).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if obs.connected && !obs.active {
                    Button { setup = true } label: {
                        Label(loc("Mic setup…"), systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(.link)
                    .disabled(obs.busy || microphone.adjusting)
                    .help(loc("Microphone, noise reduction, EQ and compressor"))
                }
            }
            if obs.connected {
                SourceControls(input: microphone, excluding: iPad.name)
                SourceControls(input: iPad, excluding: microphone.name)
                if iPad.name.isEmpty && !obs.active {
                    Text(loc("For iPad sound, add macOS Audio Capture in OBS and choose iPadCast."))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(loc("Connect to OBS to choose a mic, reduce noise and check levels."))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !obs.active {
                Toggle(loc("Buffer iPad audio for recording"), isOn: $engine.recordingBuffer)
                    .toggleStyle(.switch).controlSize(.small)
                    .disabled(obs.busy)
                if engine.recordingBuffer {
                    Text(loc("Adds about 180 ms to absorb dropouts. Check iPad sync before recording."))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VerifyRecordingButton()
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
        .help(input.name.isEmpty ? loc("Choose an OBS audio source to check.") : input.name)
    }
}

private struct SourceControls: View {
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @ObservedObject var input: OBSAudioInput
    let excluding: String
    @State private var sync = false
    @State private var offset = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            SoundSourcePicker(input: input, excluding: excluding)
            if !input.name.isEmpty {
                SoundReadout(input: input)
                HStack(spacing: 10) {
                    if let tracks = input.recordedTracks ?? input.tracks, !tracks.isEmpty {
                        let title = input.recordedTracks == nil ? loc("Mixer tracks") : loc("Recording tracks")
                        Text(title + " " + tracks.map(String.init).joined(separator: ", "))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .help(loc("Check which tracks OBS writes in Output settings."))
                    }
                    Spacer(minLength: 0)
                    if !obs.active && input.step == nil {
                        Button(input.source == .microphone ? loc("Test mic") : loc("Test iPad")) {
                            obs.startCheck(input)
                        }
                        .disabled(!input.available || input.muted || input.adjusting || obs.busy)
                    }
                    Button(loc("Sync…")) {
                        offset = String(input.syncOffset ?? 0)
                        sync = true
                    }
                    .disabled(input.syncOffset == nil)
                    .popover(isPresented: $sync) { syncControls }
                }
                .buttonStyle(.link).font(.callout)
            }
        }
        .onChange(of: input.name) { _, _ in sync = false }
    }

    private var syncControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(input.title(loc) + " · " + loc("Audio sync")).font(.headline)
            Text(verbatim: input.name).lineLimit(1).truncationMode(.middle)
            HStack {
                TextField(loc("Offset"), text: $offset).monospacedDigit()
                Text("ms").foregroundStyle(.secondary)
                Button(loc("Apply to OBS")) {
                    if let value = Int(offset) {
                        obs.setSyncOffset(value, for: input)
                        sync = false
                    }
                }
                .disabled(Int(offset).map { !(-950...20_000).contains($0) } ?? true)
            }
            Text(loc("If sound is early, add time. If late, subtract time. One frame is 33 ms at 30 fps or 17 ms at 60 fps."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 280).padding(16)
    }
}

/// Shared by the recording inspector and the microphone setup sheet.
struct SoundReadout: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @ObservedObject var input: OBSAudioInput

    private func level(_ db: Double?) -> String {
        guard let db else { return loc("No meter") }
        return db <= -100 ? "−∞ dBFS" : String(format: "%.1f dBFS", db)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                let db = input.reading.db
                let tint: Color = input.reading.hot ? .red : (db ?? -100) > -6 ? .orange : .green
                ProgressView(value: min(1, max(0, ((db ?? -60) + 60) / 60)))
                    .tint(tint)
                Text(input.muted ? loc("Muted") : level(db))
                    .font(.caption.monospacedDigit()).frame(minWidth: 72, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(input.title(loc) + " · " + loc("Input level"))
            .accessibilityValue(input.muted ? loc("Muted") : level(input.reading.db))
            if !obs.paused, let warning = input.warning(loc, engine: engine, recording: obs.recording) {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let step = input.step {
                HStack {
                    Text(step.phase.prompt(loc)).fontWeight(.medium)
                    Text("\(step.secondsLeft) s").monospacedDigit()
                    Spacer(minLength: 0)
                    Button(loc("Cancel")) { input.cancelCheck() }.buttonStyle(.link)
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
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if !obs.active {
                if let target = input.suggestedDB, let original = input.volumeDB {
                    Button(loc("Set OBS fader") + String(format: "  %.1f → %.1f dB", original, target)) {
                        obs.adjust(input)
                    }
                    .buttonStyle(.link).disabled(input.adjusting || obs.busy)
                }
                if let undo = input.undoDB {
                    if input.step == nil && input.report == nil && !input.adjustmentFailed {
                        Text(loc("OBS fader verified. Test again to check the new level."))
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Button(loc("Restore OBS fader") + String(format: "  %.1f dB", undo)) {
                        obs.adjust(input, undo: true)
                    }
                    .buttonStyle(.link).disabled(input.adjusting || input.muted || obs.busy || input.step != nil)
                }
                if input.adjustmentFailed {
                    Text(loc("Fader change not confirmed. Check OBS.")).foregroundStyle(.orange)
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
