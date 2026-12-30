import SwiftUI
import AVFoundation

extension LocalRecorder {
    /// One set of source checks for both ways of starting a take. The test
    /// card supplies actual frames, while microphone-only WAV needs none.
    func startIssue(for engine: Engine) -> String? {
        if markerWriteFailed { return "CSV write failed. Check space and Movies access." }
        if movie {
            if engine.metrics.stale { return "No new frames for 6 seconds" }
            if !engine.canSharePicture { return "Waiting for iPad" }
        }
        if !micAvailable { return discoveredDevices ? "Device unavailable" : "Checking devices…" }
        if !hasMic && !includePad { return "Choose at least one sound source." }
        if !movie && includePad && !engine.active { return "Connect an iPad or turn off iPad audio." }
        return nil
    }
}

struct LocalRecordingView: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language
    @State private var editing = false
    var finishedEditing: () -> Void = {}

    private var waitingForVideo: Bool { recorder.movie && engine.metrics.frames == 0 }

    private var blocked: String? {
        waitingForVideo ? nil : recorder.startIssue(for: engine).map { loc($0) }
    }

    var body: some View {
        Group {
            // A first take started directly on the rail has no saved preferences.
            // Its result must still be visible without committing defaults.
            if (editing || (!recorder.configured && recorder.lastFile == nil)) &&
                (!recorder.active || recorder.checking != nil) {
                RecordingPreferences {
                    editing = false
                    finishedEditing()
                }
            } else {
                session
            }
        }
        .watchInputs()
    }

    private var session: some View {
        VStack(spacing: 0) {
            // The primary action stays put while checking levels or older markers.
            controls.padding(.horizontal, RecordingColumn.margin).padding(.top, 6)
            SettingsScroll {
                VStack(alignment: .leading, spacing: recorder.active ? 12 : 9) {
                    if !recorder.notice.isEmpty || recorder.markerWriteFailed { RecorderNotice() }
                    if !recorder.active, let file = recorder.lastFile { saved(file) }
                    if recorder.active { liveSound }
                    if recorder.recording || !recorder.active {
                        RecordingMarkers(items: recorder.markers, file: recorder.markerFile)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, RecordingColumn.gap)
                .padding(.bottom, 4)
            }
            .padding(.horizontal, RecordingColumn.margin)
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
            HStack(spacing: 8) {
                if waitingForVideo {
                    Label(loc("Waiting for iPad"), systemImage: "rectangle.on.rectangle")
                        .foregroundStyle(.supportingLabel)
                        .frame(maxWidth: .infinity, minHeight: 42)
                } else {
                    TransportButton(title: recorder.movie ? loc("Start Recording") : loc("Start Audio Recording"),
                                    symbol: "circle.fill") {
                        recorder.start(fps: engine.options.fps)
                    }
                    .disabled(blocked != nil)
                }
                SymbolButton(loc("Recording settings"), "gearshape") { editing = true }
                    .frame(width: RecordingColumn.button)
            }
            if let blocked { caption(blocked) }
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

    private func saved(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: RecordingColumn.gap) {
            HStack(spacing: RecordingColumn.gap) {
                Image(systemName: "checkmark.circle").frame(width: RecordingColumn.button)
                Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    .privacySensitive().help(url.path)
            }
            .frame(minHeight: 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(loc("Recording saved")).accessibilityValue(url.lastPathComponent)
            if let part = recorder.earlierMovie {
                Text(verbatim: part.lastPathComponent).supportingText().privacySensitive().help(part.path)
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
            if recorder.savedWithTracks { editingTracks }
            if !recorder.originals.isEmpty { caption(loc("Original WAVs saved beside the mix.")) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var editingTracks: some View {
        if let file = recorder.editingCopy {
            Label(file.lastPathComponent, systemImage: "checkmark.circle")
                .lineLimit(1).truncationMode(.middle).privacySensitive()
                .help(file.path).font(.callout)
        } else {
            HStack(spacing: 6) {
                Text(loc("Resolve may play all tracks. Use A1 alone or mute A1 and use A2 + A3."))
                    .supportingText()
                Spacer(minLength: 0)
                if recorder.editingCopyBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Button(loc("Editing copy")) { recorder.exportEditingCopy() }
                        .buttonStyle(.link).font(.callout).fixedSize()
                        .help(loc("Save a Resolve MOV with just voice and iPad audio next to the original."))
                        .accessibilityHint(loc("Save a Resolve MOV with just voice and iPad audio next to the original."))
                }
            }
            if recorder.editingCopyFailed {
                caption(loc("Couldn’t save the editing copy. Check free space and the destination file name."))
            }
        }
    }

    @ViewBuilder private var mixLevels: some View {
        if let levels = recorder.loudness {
            Text(loc("Full mix") + String(format: "  %.1f LUFS  ·  %.1f dBTP", levels.integrated, levels.peak))
                .font(.callout.monospacedDigit()).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func db(_ value: Double?) -> String {
        MeterDisplay.text(value ?? -100)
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
            if let step = recorder.step, let source = recorder.checking {
                HStack {
                    Text(step.phase.prompt(loc)).font(.headline)
                    Spacer()
                    Text("\(step.secondsLeft) s").monospacedDigit()
                    SymbolButton(loc("Cancel"), "xmark.circle", action: recorder.stop).controlSize(.regular)
                }
                ProgressView(value: min(recorder.elapsed / Double(source.checkSeconds), 1))
            }
        }
    }
}

struct RecorderNotice: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if recorder.markerWriteFailed {
                Label(loc("CSV write failed. Check space and Movies access."), systemImage: "exclamationmark.triangle")
                HStack {
                    Button(loc("Try Again"), action: recorder.retryMarkers)
                    Button(loc("Save CSV Elsewhere…"), action: recorder.saveMarkersElsewhere)
                }
            }
            if !recorder.notice.isEmpty {
                Label(loc(recorder.notice), systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            if let detail = recorder.noticeDetail {
                DisclosureGroup(loc("Recording details"), isExpanded: $expanded) {
                    Text(verbatim: detail).supportingText()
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
