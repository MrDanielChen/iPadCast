import SwiftUI
import AVKit

struct LocalRecordingView: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language
    var visible = true
    @State private var effects = false
    @State private var options = false
    @State private var padLevels = false
    @State private var measurements = false
    @State private var replay = false

    private var waitingForVideo: Bool { recorder.movie && engine.metrics.frames == 0 }

    private var blocked: String? {
        if !recorder.micAvailable { return recorder.discoveredDevices ? loc("Device unavailable") : loc("Checking devices…") }
        if !recorder.hasMic && !recorder.includePad { return loc("Choose at least one sound source.") }
        if !recorder.movie && recorder.includePad && !engine.active {
            return loc("Connect an iPad or turn off iPad audio.")
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            // The primary action stays put while checking levels or older markers.
            controls.padding(.horizontal, 20).padding(.vertical, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !recorder.notice.isEmpty { notice }
                    if !recorder.active, let file = recorder.lastFile { saved(file) }
                    if recorder.recording || (!recorder.active && !recorder.markers.isEmpty) {
                        RecordingMarkers(items: recorder.markers, file: recorder.markerFile,
                                         active: recorder.recording, paused: recorder.paused, mark: recorder.mark)
                    }
                    if recorder.active {
                        liveSound
                    } else {
                        VStack(spacing: 6) {
                            microphone
                            if recorder.movie || engine.active || recorder.includePad { pad }
                            folder
                        }
                        Divider()
                        VStack(spacing: 6) {
                            if recorder.hasMic { voiceSettings }
                            DisclosureGroup(isExpanded: $options) {
                                fileOptions.padding(.top, 8)
                            } label: {
                                Text(loc("Recording options")).fontWeight(.medium)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 20)
                .smoothChange(effects)
                .smoothChange(options)
                .smoothChange(padLevels)
                .smoothChange(recorder.hasMic)
                .smoothChange(recorder.includePad)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onChange(of: visible, initial: true) { _, shown in
            if shown { recorder.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            if visible { recorder.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            if visible { recorder.refresh() }
        }
    }

    private var notice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(loc(recorder.notice).replacingOccurrences(of: " · ", with: "\n"), systemImage: "exclamationmark.triangle")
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
            if waitingForVideo {
                Label(loc("Waiting for iPad"), systemImage: "rectangle.on.rectangle")
                    .foregroundStyle(.supportingLabel)
                    .frame(maxWidth: .infinity, minHeight: 36)
            } else {
                TransportButton(title: recorder.movie ? loc("Start Recording") : loc("Start Audio Recording"),
                                symbol: "circle.fill") {
                    recorder.start(fps: engine.options.fps)
                }
                .disabled(blocked != nil)
                if let blocked { caption(blocked) }
            }
        case .recording, .paused, .pausing:
            HStack(spacing: 8) {
                TransportButton(title: recorder.paused ? loc("Resume") : loc("Pause"),
                                symbol: recorder.paused ? "play.fill" : "pause.fill",
                                shortcut: "⌥⌘P", action: recorder.togglePause)
                    .disabled(recorder.state == .pausing)
                TransportButton(title: loc("Stop and save"), symbol: "stop.fill",
                                shortcut: "⇧⌘S", action: recorder.stop)
            }
            .frame(maxWidth: .infinity)
        case .checking:
            if let step = recorder.step {
                HStack {
                    Text(step.phase == .speech && recorder.style == .singing ?
                         loc("Sing normally") : step.phase.prompt(loc)).font(.headline)
                    Spacer()
                    Text("\(step.secondsLeft) s").monospacedDigit()
                    SymbolButton(loc("Cancel"), "xmark.circle", action: recorder.stop).controlSize(.regular)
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
        HStack(spacing: 8) {
            rowLabel(loc("Microphone"), recorder.hasMic ? "mic" : "mic.slash")
                .accessibilityHidden(true)
            Picker(loc("Input device"), selection: $recorder.deviceID) {
                Text(loc("Mic off")).tag(MicDevice.off)
                Text(loc("System default")).tag(MicDevice.system)
                if !recorder.micAvailable {
                    Text(recorder.discoveredDevices ? loc("Device unavailable") : loc("Checking devices…"))
                        .tag(recorder.deviceID)
                }
                ForEach(recorder.devices) { device in Text(verbatim: device.name).tag(device.id) }
            }
            .labelsHidden().accessibilityLabel(loc("Input device"))
            .frame(maxWidth: .infinity).lineLimit(1).truncationMode(.middle)
            if !recorder.micAvailable {
                SymbolButton(loc("Refresh devices"), "arrow.clockwise", action: recorder.refresh)
            }
        }
        .frame(minHeight: 32)
    }

    private func rowLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16).foregroundStyle(.supportingLabel)
            Text(title).lineLimit(1).fixedSize()
        }
    }

    private var voiceSettings: some View {
        DisclosureGroup(isExpanded: $effects) {
            VStack(alignment: .leading, spacing: 10) {
                let hint = loc("Stay quiet for 2 seconds, then use your voice for 5. Isolation, EQ and compression adjust automatically.")
                HStack {
                    Button { recorder.start(check: .microphone) } label: {
                        Label(loc("Check & tune mic"), systemImage: "wand.and.stars")
                    }
                    .accessibilityHint(hint)
                    .help(hint)
                    .disabled(!recorder.micAvailable)
                    Spacer()
                    if recorder.micAvailable {
                        SymbolButton(loc("Refresh devices"), "arrow.clockwise", action: recorder.refresh)
                    }
                }
                if recorder.checkedSource == .microphone, let report = recorder.report {
                    if recorder.rendering {
                        ProgressView(loc("Checking audio…")).controlSize(.small)
                    } else { checkReport(report) }
                    if recorder.canListen {
                        HStack {
                            listenButton(.original, loc("Original"))
                            listenButton(.processed, recorder.tuned ? loc("Tuned") : loc("Adjusted"))
                            Spacer(minLength: 0)
                            SymbolButton(loc("Undo"), "arrow.uturn.backward", action: recorder.undo)
                        }.buttonStyle(.link)
                        Toggle(loc("Match playback volume"), isOn: $recorder.matchVolume)
                            .toggleStyle(PanelSwitchStyle())
                            .help(loc("Only affects playback during the comparison."))
                    }
                }
                VoiceControls()
            }
            .padding(.top, 8)
        } label: {
            HStack {
                Text(loc("Voice processing")).fontWeight(.medium)
                Spacer()
                if !effects {
                    Text(recorder.style == .speech ? loc("Speech") : loc("Singing"))
                        .foregroundStyle(.supportingLabel)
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
            HStack {
                rowLabel(loc("iPad audio"), "speaker.wave.2").accessibilityHidden(true)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { recorder.includePad.toggle() }
                if recorder.includePad {
                    Button {
                        padLevels.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .frame(width: 28, height: 28).contentShape(Rectangle())
                            .foregroundStyle(padLevels ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(loc("iPad audio") + " · " + loc("Volume"))
                    .accessibilityValue(String(format: "%+.1f dB", recorder.iPadDB))
                    .accessibilityAddTraits(padLevels ? .isSelected : [])
                    .help(loc("Volume"))
                }
                Toggle(loc("iPad audio"), isOn: $recorder.includePad)
                    .labelsHidden().accessibilityLabel(loc("iPad audio"))
                    .toggleStyle(.switch).controlSize(.small)
            }
            if recorder.includePad && padLevels {
                LevelSlider(title: loc("Volume"), value: $recorder.iPadDB, range: -36...6)
                HStack {
                    Button { recorder.start(check: .iPad) } label: {
                        Label(loc("Test iPad"), systemImage: "waveform")
                    }
                    .disabled(!engine.active)
                    Spacer()
                    SymbolButton(engine.muted ? loc("Unmute speakers") : loc("Mute speakers"),
                                 engine.muted ? "speaker.slash" : "speaker.wave.2",
                                 hint: loc("Speaker mute only affects listening. iPad audio still records.")) { engine.muted.toggle() }
                }.buttonStyle(.link)
                if engine.muted { caption(loc("Speaker mute only affects listening. iPad audio still records.")) }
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
                Label(loc("Auto settings applied"), systemImage: "checkmark.circle").fontWeight(.medium)
            }
            if !recorder.tuned || report.advice != .inRange {
                Text(report.advice.message(loc)).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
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

    private var folder: some View {
        Button(action: recorder.chooseFolder) {
            HStack(spacing: 8) {
                rowLabel(loc("Save to"), "folder")
                Spacer(minLength: 4)
                Text(verbatim: recorder.folder.lastPathComponent)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.tint)
                    .privacySensitive()
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(recorder.folder.path)
        .accessibilityLabel(loc("Save to")).accessibilityValue(recorder.folder.path)
    }

    private var fileOptions: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                caption(format)
                Spacer(minLength: 2)
                if let gb = recorder.freeGB, gb >= 5 {
                    Text(verbatim: String(format: "%.1f GB", gb)).monospacedDigit().supportingText()
                        .help(loc("Free space on the recording drive"))
                        .accessibilityLabel(loc("Free space on the recording drive"))
                        .accessibilityValue(String(format: "%.1f GB", gb))
                }
            }
            Toggle(loc("Normalize mix to −16 LUFS"), isOn: $recorder.normalize)
                .toggleStyle(PanelSwitchStyle())
                .help(loc("Limits true peaks to −1 dBTP. Separate WAVs keep their original levels."))
            Toggle(loc("Save separate WAVs"), isOn: $recorder.keepSources)
                .toggleStyle(PanelSwitchStyle())
            if recorder.keepSources {
                caption(loc("Also saves each selected input before effects and volume changes."))
            }
            VerifyRecordingButton()
        }
    }

    private func saved(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label {
                Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    .privacySensitive().help(url.path)
            } icon: { Image(systemName: "checkmark.circle") }
            .accessibilityLabel(loc("Recording saved")).accessibilityValue(url.lastPathComponent)
            HStack(spacing: 10) {
                Button { recorder.stopListening(); replay = true } label: {
                    Label(loc("Play"), systemImage: "play.fill")
                }
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url, recorder.earlierMovie].compactMap { $0 } + recorder.originals)
                } label: {
                    Label(loc("Show in Finder"), systemImage: "folder")
                }
            }
            .controlSize(.large)
            if recorder.normalizationFailed {
                caption(loc("Saved the original mix. Loudness adjustment could not finish."))
            }
            if recorder.verified?.result != .signal { mixLevels }
            if recorder.verifying {
                ProgressView(loc("Checking audio…")).controlSize(.small)
            } else if let checked = recorder.verified {
                if checked.result != .signal {
                    Label(checked.result.label(loc) + " · " + db(checked.peak), systemImage: "exclamationmark.triangle")
                        .font(.callout.monospacedDigit())
                    caption(loc("Mix checked for the first 30 seconds."))
                } else {
                    DisclosureGroup(loc("Signal present"), isExpanded: $measurements) {
                        VStack(alignment: .leading, spacing: 4) {
                            caption(loc("Mix checked for the first 30 seconds.") + " " + loc("Peak") + " " + db(checked.peak))
                            mixLevels
                        }
                    }
                }
            } else { caption(loc("Couldn’t verify audio. Play the file to check.")) }
            ForEach(recorder.silent, id: \.self) { source in
                Label((source == .microphone ? loc("Microphone") : loc("iPad audio")) +
                      " · " + loc("No sound detected. Check the input."), systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if recorder.earlierMovie != nil { caption(loc("Show in Finder selects both video files.")) }
            if !recorder.originals.isEmpty { caption(loc("Original WAVs saved beside the mix.")) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $replay) { TakePlayback(url: url) }
    }

    @ViewBuilder private var mixLevels: some View {
        if let levels = recorder.loudness {
            Text(loc("Full mix") + String(format: "  %.1f LUFS  ·  %.1f dBTP", levels.integrated, levels.peak))
                .font(.callout.monospacedDigit()).fixedSize(horizontal: false, vertical: true)
        }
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

    private enum Section { case noise, eq, dynamics }
    @State private var section: Section = .noise

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(loc("Voice processing"), selection: Binding(get: { recorder.style }, set: recorder.select)) {
                Text(loc("Speech")).tag(VoiceStyle.speech)
                Text(loc("Singing")).tag(VoiceStyle.singing)
            }
            .pickerStyle(.segmented).labelsHidden().accessibilityLabel(loc("Voice processing"))
            LevelSlider(title: loc("Mic gain"), value: $recorder.voice.gain, range: -24...18)
            Picker(loc("Effects"), selection: $section) {
                Text(loc("Noise")).tag(Section.noise)
                Text(loc("EQ")).tag(Section.eq)
                Text(loc("Compressor")).tag(Section.dynamics)
            }
            .pickerStyle(.segmented).labelsHidden().accessibilityLabel(loc("Effects"))
            VStack(alignment: .leading, spacing: 8) {
                switch section {
                case .noise:
                    Toggle(loc("Noise reduction"), isOn: $recorder.voice.denoise)
                    if recorder.voice.denoise {
                        LevelSlider(title: loc("Isolation"), value: $recorder.voice.isolation,
                                    range: 0...1, step: 0.01, unit: "%")
                    }
                    Toggle(loc("Low cut") + "  ·  75 Hz", isOn: $recorder.voice.lowCut)
                case .eq:
                    Toggle(loc("Three-band EQ"), isOn: $recorder.voice.equalize)
                    if recorder.voice.equalize {
                        LevelSlider(title: loc("Low"), value: $recorder.voice.low, range: -9...9)
                        LevelSlider(title: loc("Mid"), value: $recorder.voice.mid, range: -9...9)
                        LevelSlider(title: loc("High"), value: $recorder.voice.high, range: -9...9)
                    }
                case .dynamics:
                    Toggle(loc("Compressor"), isOn: $recorder.voice.compress)
                    if recorder.voice.compress {
                        LevelSlider(title: loc("Threshold"), value: $recorder.voice.threshold, range: -36 ... -6)
                        LevelSlider(title: loc("Ratio"), value: $recorder.voice.ratio, range: 1.5...8, unit: ":1")
                    }
                }
            }
            .smoothChange(section)
            .smoothChange(recorder.voice.denoise)
            .smoothChange(recorder.voice.equalize)
            .smoothChange(recorder.voice.compress)
            HStack {
                Button(loc("Reset preset")) { recorder.select(recorder.style) }
                Spacer()
                Button(loc("Bypass Effects")) { recorder.voice.bypass() }
            }.buttonStyle(.link)
        }
        .toggleStyle(PanelSwitchStyle()).controlSize(.small)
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
                SymbolButton(loc("Done"), "xmark") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            VideoPlayer(player: player).frame(height: url.pathExtension == "wav" ? 100 : 360)
        }
        .padding(20).frame(width: 600)
        .onAppear { player = AVPlayer(url: url); player?.play() }
        .onDisappear { player?.pause(); player = nil }
    }
}
