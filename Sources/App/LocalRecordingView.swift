import SwiftUI
import AVKit

struct LocalRecordingView: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language
    @State private var effects = false
    @State private var replay = false

    private var blocked: String? {
        if !recorder.micAvailable { return loc("Device unavailable") }
        if !recorder.hasMic && !recorder.includePad { return loc("Choose at least one sound source.") }
        if recorder.movie && engine.metrics.frames == 0 { return loc("Connect an iPad or select Audio only.") }
        if !recorder.movie && recorder.includePad && !engine.active {
            return loc("Connect an iPad or turn off iPad audio.")
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            // Keep Pause and Stop available while reviewing older markers.
            if recorder.active {
                controls.padding(.horizontal, 20).padding(.vertical, 8)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !recorder.active { controls }
                    if !recorder.notice.isEmpty { notice }
                    if !recorder.active, let file = recorder.lastFile { saved(file) }
                    if recorder.recording || (!recorder.active && !recorder.markers.isEmpty) {
                        RecordingMarkers(items: recorder.markers, file: recorder.markerFile,
                                         active: recorder.recording, paused: recorder.paused, mark: recorder.mark)
                    }
                    if recorder.active {
                        liveSound
                    } else {
                        microphone
                        pad
                        destination
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, recorder.active ? 0 : 8)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear { recorder.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            recorder.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            recorder.refresh()
        }
    }

    private var notice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(loc(recorder.notice), systemImage: "exclamationmark.triangle")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            if recorder.permissionDenied {
                Button(loc("Open microphone settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) { transport }
            .frame(maxWidth: .infinity, alignment: .leading)
            .controlSize(.large)
    }

    @ViewBuilder private var transport: some View {
        switch recorder.state {
        case .idle:
            Button { recorder.start(fps: engine.options.fps) } label: {
                Label(loc("Start Recording"), systemImage: "record.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(blocked != nil)
            if let blocked { caption(blocked) }
        case .recording, .paused, .pausing:
            HStack(spacing: 8) {
                Button(action: recorder.togglePause) {
                    Label(recorder.paused ? loc("Resume") : loc("Pause"),
                          systemImage: recorder.paused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }.disabled(recorder.state == .pausing)
                Button(action: recorder.stop) {
                    Label(loc("Stop and save"), systemImage: "stop.fill").fixedSize()
                }
            }
            caption(recorder.paused ? loc("Resume recording to mark") : format)
        case .checking:
            if let step = recorder.step {
                HStack {
                    Text(step.phase == .speech && recorder.style == .singing ?
                         loc("Sing normally") : step.phase.prompt(loc)).font(.headline)
                    Spacer()
                    Text("\(step.secondsLeft) s").monospacedDigit()
                    Button(loc("Cancel"), action: recorder.stop).controlSize(.regular)
                }
                ProgressView(value: min(recorder.elapsed / (recorder.checking == .microphone ? 7 : 5), 1))
            }
        case .saving, .starting, .tuning:
            let label = recorder.state == .saving ? loc("Saving…") :
                recorder.state == .tuning ? loc("Checking audio…") : loc("Preparing…")
            ProgressView(label).controlSize(.small)
        }
    }

    @ViewBuilder private var liveSound: some View {
        if recorder.state == .checking || recorder.recording {
            if recorder.checking == .microphone || (recorder.recording && recorder.hasMic) {
                meter(loc("Microphone"), reading: recorder.mic)
            }
            if recorder.checking == .iPad || (recorder.recording && recorder.includePad) {
                meter(loc("iPad audio"), reading: recorder.iPad)
            }
            if recorder.dropped {
                Label(loc("Audio packets dropped. Check the connection."), systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func meter(_ title: String, reading: SoundMeter.Reading) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                Text(db(reading.db)).monospacedDigit().foregroundStyle(.supportingLabel)
            }
            ProgressView(value: min(1, max(0, ((reading.db ?? -60) + 60) / 60)))
                .tint(reading.hot || reading.inputHot ? Color.red : Color.accentColor)
                .accessibilityHidden(true)
            if !recorder.paused && (reading.hot || reading.inputHot || reading.quiet) {
                Label(reading.quiet ? loc("No sound for 8 seconds.") : loc("Near clipping"),
                      systemImage: "exclamationmark.triangle").font(.callout)
            }
        }.accessibilityElement(children: .combine)
    }

    private var microphone: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(loc("Microphone")).sectionHeading()
                Spacer()
                Button(action: recorder.refresh) {
                    Label(loc("Refresh devices"), systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(loc("Refresh devices"))
            }
            Picker(loc("Input device"), selection: $recorder.deviceID) {
                Text(loc("Mic off")).tag(MicDevice.off)
                Text(loc("System default")).tag(MicDevice.system)
                if !recorder.micAvailable { Text(loc("Device unavailable")).tag(recorder.deviceID) }
                ForEach(recorder.devices) { device in Text(verbatim: device.name).tag(device.id) }
            }
            .labelsHidden().accessibilityLabel(loc("Input device"))
            .frame(maxWidth: .infinity).lineLimit(1).truncationMode(.middle)
            if recorder.hasMic {
                Picker(loc("Voice processing"), selection: Binding(get: { recorder.style }, set: recorder.select)) {
                    Text(loc("Speech")).tag(VoiceStyle.speech)
                    Text(loc("Singing")).tag(VoiceStyle.singing)
                }
                .pickerStyle(.segmented).labelsHidden().accessibilityLabel(loc("Voice processing"))
                Button { recorder.start(check: .microphone) } label: {
                    Label(loc("Check & tune mic"), systemImage: "waveform.circle")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!recorder.micAvailable)
                if recorder.checkedSource == .microphone, let report = recorder.report {
                    if recorder.rendering {
                        ProgressView(loc("Checking audio…")).controlSize(.small)
                    } else { checkReport(report) }
                    if recorder.canListen {
                        HStack {
                            listenButton(.original, loc("Original"))
                            listenButton(.processed, recorder.tuned ? loc("Tuned") : loc("Adjusted"))
                            Spacer(minLength: 0)
                            Button(loc("Undo"), action: recorder.undo)
                        }.buttonStyle(.link)
                        Toggle(loc("Match playback volume"), isOn: $recorder.matchVolume)
                            .toggleStyle(.switch).controlSize(.small)
                            .help(loc("Only affects playback during the comparison."))
                    }
                } else {
                    caption(loc("Stay quiet for 2 seconds, then use your voice for 5. Isolation, EQ and compression adjust automatically."))
                }
                DisclosureGroup(isExpanded: $effects) {
                    VoiceControls().padding(.top, 6)
                } label: {
                    Text(loc("Voice processing")).fontWeight(.medium)
                }
            }
        }
    }

    private func listenButton(_ kind: LocalRecorder.Listen, _ title: String) -> some View {
        Button { recorder.listen(kind) } label: {
            Label(title, systemImage: recorder.listening == kind ? "stop.fill" : "play.fill")
        }.disabled(recorder.rendering)
    }

    private var pad: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(loc("iPad audio"), isOn: $recorder.includePad)
                .font(.body.weight(.semibold)).toggleStyle(.switch).controlSize(.small)
            if recorder.includePad {
                LevelSlider(title: loc("Volume"), value: $recorder.iPadDB, range: -36...6)
                HStack {
                    Button(loc("Test iPad")) { recorder.start(check: .iPad) }
                        .disabled(!engine.active)
                    Spacer()
                    Button(engine.muted ? loc("Unmute speakers") : loc("Mute speakers")) { engine.muted.toggle() }
                }.buttonStyle(.link)
                caption(loc("Speaker mute only affects listening. iPad audio still records."))
                if recorder.checkedSource == .iPad, let report = recorder.report {
                    checkReport(report)
                    if let change = report.adjustment {
                        let new = max(-36, min(6, recorder.iPadDB + change))
                        if new != recorder.iPadDB {
                            Button(loc("Set volume") + String(format: "  %+.1f dB", new)) { recorder.iPadDB = new }
                                .buttonStyle(.link)
                        }
                    }
                }
            }
        }
    }

    private func checkReport(_ report: SoundCheck.Report) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if recorder.tuned {
                Label(loc("Auto settings applied"), systemImage: "slider.horizontal.3").fontWeight(.medium)
            }
            Text(report.advice.message(loc)).font(.callout).fixedSize(horizontal: false, vertical: true)
            if let peak = report.peak {
                HStack {
                    Text(loc("Peak") + " " + db(peak))
                    if let room = report.roomLevel { Text(loc("Room") + " " + db(room)) }
                }.font(.callout.monospacedDigit()).foregroundStyle(.supportingLabel)
            }
        }
    }

    private var format: String {
        (recorder.movie ? "MOV  ·  H.264" : "WAV") + "  ·  48 kHz  ·  24-bit PCM"
    }

    private var destination: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(loc("Save to")).sectionHeading()
                Spacer()
                Button(action: recorder.chooseFolder) {
                    Label(recorder.folder.lastPathComponent, systemImage: "folder")
                        .lineLimit(1).truncationMode(.middle)
                }
                .buttonStyle(.link).help(recorder.folder.path)
                .accessibilityLabel(loc("Save to")).accessibilityValue(recorder.folder.path)
            }
            caption(format)
            Toggle(loc("Normalize mix to −16 LUFS"), isOn: $recorder.normalize)
                .toggleStyle(.switch).controlSize(.small)
                .help(loc("Limits true peaks to −1 dBTP. Separate WAVs keep their original levels."))
            Toggle(loc("Save separate WAVs"), isOn: $recorder.keepSources)
                .toggleStyle(.switch).controlSize(.small)
            if recorder.keepSources {
                caption(loc("Also saves each selected input before effects and volume changes."))
            }
            VerifyRecordingButton()
        }
    }

    private func saved(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(loc("Recording saved"), systemImage: "checkmark.circle").sectionHeading()
            Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                .privacySensitive().help(url.path)
            if let levels = recorder.loudness {
                Text(loc("Full mix") + String(format: "  %.1f LUFS  ·  %.1f dBTP", levels.integrated, levels.peak))
                    .font(.callout.monospacedDigit()).fixedSize(horizontal: false, vertical: true)
            } else if recorder.normalizationFailed {
                caption(loc("Saved the original mix. Loudness adjustment could not finish."))
            }
            if recorder.verifying {
                ProgressView(loc("Checking audio…")).controlSize(.small)
            } else if let checked = recorder.verified {
                HStack(spacing: 6) {
                    if checked.result != .signal {
                        Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                    }
                    Text(checked.result.label(loc) + " · " + db(checked.peak)).monospacedDigit()
                }
                caption(loc("Mix checked for the first 30 seconds."))
            } else { caption(loc("Couldn’t verify audio. Play the file to check.")) }
            ForEach(recorder.silent, id: \.self) { source in
                Label((source == .microphone ? loc("Microphone") : loc("iPad audio")) +
                      " · " + loc("No sound detected. Check the input."), systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if !recorder.originals.isEmpty { caption(loc("Original WAVs saved beside the mix.")) }
            HStack {
                Button { recorder.stopListening(); replay = true } label: {
                    Label(loc("Play"), systemImage: "play.fill")
                }
                Spacer()
                Button(loc("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url] + recorder.originals) }
            }.buttonStyle(.link)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $replay) { TakePlayback(url: url) }
    }

    private func db(_ value: Double?) -> String {
        guard let value, value > -100 else { return "−∞ dBFS" }
        return String(format: "%.1f dBFS", value)
    }

    private func caption(_ text: String) -> some View {
        Text(text).supportingText()
    }
}

private struct VoiceControls: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(loc("Noise reduction"), isOn: $recorder.voice.denoise)
            if recorder.voice.denoise {
                LevelSlider(title: loc("Isolation"), value: $recorder.voice.isolation,
                            range: 0...1, step: 0.01, unit: "%")
            }
            Toggle(loc("Low cut") + "  ·  75 Hz", isOn: $recorder.voice.lowCut)
            Toggle(loc("Three-band EQ"), isOn: $recorder.voice.equalize)
            if recorder.voice.equalize {
                LevelSlider(title: loc("Low"), value: $recorder.voice.low, range: -9...9)
                LevelSlider(title: loc("Mid"), value: $recorder.voice.mid, range: -9...9)
                LevelSlider(title: loc("High"), value: $recorder.voice.high, range: -9...9)
            }
            Toggle(loc("Compressor"), isOn: $recorder.voice.compress)
            if recorder.voice.compress {
                LevelSlider(title: loc("Threshold"), value: $recorder.voice.threshold, range: -36 ... -6)
                LevelSlider(title: loc("Ratio"), value: $recorder.voice.ratio, range: 1.5...8, unit: ":1")
            }
            LevelSlider(title: loc("Mic gain"), value: $recorder.voice.gain, range: -24...18)
            HStack {
                Button(loc("Reset preset")) { recorder.select(recorder.style) }
                Spacer()
                Button(loc("Bypass Effects")) { recorder.voice.bypass() }
            }.buttonStyle(.link)
        }
        .toggleStyle(.switch).controlSize(.small)
    }
}

private struct LevelSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.5
    var unit = "dB"

    private var label: String {
        if unit == "%" { return String(format: "%.0f%%", value * 100) }
        if unit == ":1" { return String(format: "%.1f:1", value) }
        return String(format: "%+.1f dB", value)
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).frame(minWidth: 54, alignment: .leading).accessibilityHidden(true)
            Slider(value: $value, in: range, step: step) { Text(title) }
                .labelsHidden().accessibilityLabel(title).accessibilityValue(label).controlSize(.small)
            Text(label).monospacedDigit().frame(width: 64, alignment: .trailing).accessibilityHidden(true)
        }
        .font(.callout).frame(minHeight: 28)
    }
}

private struct TakePlayback: View {
    @EnvironmentObject private var loc: Language
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(loc("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            VideoPlayer(player: player).frame(height: url.pathExtension == "wav" ? 100 : 360)
        }
        .padding(20).frame(width: 600)
        .onAppear { player = AVPlayer(url: url); player?.play() }
        .onDisappear { player?.pause(); player = nil }
    }
}
