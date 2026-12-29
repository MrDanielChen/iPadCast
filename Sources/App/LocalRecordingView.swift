import SwiftUI
import AVFoundation

struct LocalRecordingView: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language
    var visible = true
    @State private var showMicrophone = false
    @State private var options = false
    @State private var padLevels = false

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
            controls.padding(.horizontal, 20).padding(.vertical, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: recorder.active ? 12 : 9) {
                    if !recorder.notice.isEmpty { RecorderNotice() }
                    if !recorder.active, let file = recorder.lastFile { saved(file) }
                    if recorder.active { liveSound }
                    if recorder.recording || !recorder.active {
                        RecordingMarkers(items: recorder.markers, file: recorder.markerFile)
                    }
                    if !recorder.active {
                        VStack(spacing: 3) {
                            sources
                            captureSwitches
                            folder
                        }
                        Divider()
                        VStack(alignment: .leading, spacing: 9) {
                            if recorder.includePad { padSettings }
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
                .padding(.top, 2)
                .padding(.bottom, 4)
                .smoothChange(options)
                .smoothChange(padLevels)
                .smoothChange(recorder.hasMic)
                .smoothChange(recorder.includePad)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sheet(isPresented: $showMicrophone) { MicrophoneView() }
        .onChange(of: visible, initial: true) { _, shown in
            if shown { recorder.refresh() } else { showMicrophone = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            if visible { recorder.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            if visible { recorder.refresh() }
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
            TakeActions(paused: recorder.paused, pausing: recorder.state == .pausing,
                        toggle: recorder.togglePause, stop: recorder.stop, mark: recorder.mark)
        case .checking:
            TestProgress()
        case .saving, .starting, .tuning:
            let label = recorder.state == .saving ? loc("Saving…") :
                recorder.state == .tuning ? loc("Checking audio…") : loc("Preparing…")
            ProgressView(label).controlSize(.small)
        }
    }

    @ViewBuilder private var liveSound: some View {
        if recorder.state == .checking || recorder.recording {
            if !recorder.liveAlerts.isEmpty {
                SoundSummary(alerts: recorder.liveAlerts, live: true) {
                    if recorder.hasMic { Label(db(recorder.mic.db), systemImage: "mic.fill").accessibilityLabel(loc("Microphone")).accessibilityValue(db(recorder.mic.db)) }
                    if recorder.includePad { Label(db(recorder.iPad.db), systemImage: "ipad.landscape").accessibilityLabel(loc("iPad audio")).accessibilityValue(db(recorder.iPad.db)) }
                }
            }
            VStack(spacing: 5) {
                if recorder.checking == .microphone || (recorder.recording && recorder.hasMic) {
                    SoundSourceMeter(source: .microphone, reading: recorder.mic)
                }
                if recorder.checking == .iPad || (recorder.recording && recorder.includePad) {
                    SoundSourceMeter(source: .iPad, reading: recorder.iPad)
                }
            }
        }
    }

    private var sources: some View {
        HStack(spacing: 8) {
            Image(systemName: recorder.hasMic ? "mic.fill" : "mic.slash")
                .frame(width: 16).foregroundStyle(.supportingLabel)
                .help(loc("Microphone")).accessibilityHidden(true)
            MicrophonePicker()
            SymbolButton(loc("Microphone Setup"), "slider.horizontal.3") { showMicrophone = true }
        }
        .frame(minHeight: 32)
    }

    private func rowLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16).foregroundStyle(.supportingLabel)
            Text(title).lineLimit(1).fixedSize()
        }
    }

    private var captureSwitches: some View {
        let available = recorder.movie && recorder.hasMic && recorder.micAvailable && recorder.includePad
        // Keep the saved separation preference when an input is temporarily off.
        let separate = Binding(get: { available && recorder.separateTracks },
                               set: { enabled in if available { recorder.separateTracks = enabled } })
        return HStack(spacing: 8) {
            sourceToggle(loc("iPad video"), recorder.movie ? "video.fill" : "video.slash", $recorder.movie,
                         hint: loc("Turn off video for audio only."))
            Divider().frame(height: 16)
            sourceToggle(loc("iPad audio"), recorder.includePad ? "speaker.wave.2" : "speaker.slash",
                         $recorder.includePad)
            Divider().frame(height: 16)
            sourceToggle(loc("Separate MOV tracks"), "square.stack.3d.up", separate,
                         hint: available ? loc("Save the mix, voice and iPad audio in one MOV. Only the mix plays by default.")
                             : loc("Enable video and both audio inputs to separate tracks."))
                .disabled(!available)
        }
        .frame(minHeight: 34)
        .accessibilityElement(children: .contain)
    }

    private func sourceToggle(_ title: String, _ symbol: String, _ value: Binding<Bool>,
                              hint: String? = nil) -> some View {
        Toggle(isOn: value) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .frame(width: 20).accessibilityLabel(title)
        }
        .toggleStyle(PanelSwitchStyle())
        .frame(maxWidth: .infinity)
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? "")
        .help(hint.map { title + "\n" + $0 } ?? title)
    }

    private var padSettings: some View {
        DisclosureGroup(isExpanded: $padLevels) {
            VStack(alignment: .leading, spacing: 8) {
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
                    CheckReport(report: report)
                    if let change = report.adjustment {
                        let new = max(-36, min(6, recorder.iPadDB + change))
                        if new != recorder.iPadDB {
                            Button(loc("Set volume") + String(format: "  %+.1f dB", new)) { recorder.iPadDB = new }
                                .buttonStyle(.link)
                        }
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            Text(loc("iPad volume")).fontWeight(.medium)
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
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.supportingLabel)
                    .privacySensitive()
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .liquidButton(compact: true, bare: true, radius: 9).help(recorder.folder.path)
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
            if let part = recorder.earlierMovie {
                Text(verbatim: part.lastPathComponent).supportingText().privacySensitive().help(part.path)
            }
            if recorder.savedSeparateTracks {
                caption(loc("MOV  ·  1 Mix  ·  2 Voice  ·  3 iPad"))
            }
            if recorder.verifying && recorder.savedAlerts.isEmpty {
                ProgressView(loc("Checking audio…")).controlSize(.small)
            } else {
                SoundSummary(alerts: recorder.savedAlerts) {
                    if let checked = recorder.verified {
                        Text(loc("Mix checked for the first 30 seconds.")).supportingText()
                        Text(loc("Peak") + "  " + db(checked.peak)).monospacedDigit()
                    }
                    mixLevels
                }
                .id(url)
            }
            if !recorder.originals.isEmpty { caption(loc("Original WAVs saved beside the mix.")) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

struct LevelSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.5
    var unit = "dB"
    var labelWidth: CGFloat = 64

    private var label: String {
        if unit == "%" { return String(format: "%.0f%%", value * 100) }
        if unit == ":1" { return String(format: "%.1f:1", value) }
        return String(format: "%+.1f dB", value)
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).frame(width: labelWidth, alignment: .leading).accessibilityHidden(true)
            Slider(value: $value, in: range, step: step) { Text(title) }
                .labelsHidden().accessibilityLabel(title).accessibilityValue(label).controlSize(.small)
            Text(label).monospacedDigit().frame(width: 64, alignment: .trailing).accessibilityHidden(true)
        }
        .font(.callout).frame(minHeight: 28)
    }
}

struct TestProgress: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
        }
    }
}

struct RecorderNotice: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    @State private var expanded = false

    var body: some View {
        let parts = loc(recorder.notice).components(separatedBy: " · ")
        VStack(alignment: .leading, spacing: 6) {
            Label(parts[0], systemImage: "exclamationmark.triangle")
                .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            if parts.count > 1 {
                DisclosureGroup(loc("Recording details"), isExpanded: $expanded) {
                    Text(verbatim: parts.dropFirst().joined(separator: " · ")).supportingText()
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.callout)
            }
            if recorder.permissionDenied {
                Button(loc("Open microphone settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }
}
