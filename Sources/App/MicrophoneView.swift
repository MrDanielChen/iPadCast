import SwiftUI

struct MicrophonePicker: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    private var micOptions: [GlassOption<String>] {
        var options = [GlassOption(MicDevice.off, loc("Mic off")), GlassOption(MicDevice.system, loc("System default"))]
        if !recorder.micAvailable {
            options.append(GlassOption(recorder.deviceID, loc("Choose a Microphone"), enabled: false))
        }
        return options + recorder.devices.map { GlassOption($0.id, $0.name) }
    }

    var body: some View {
        GlassPicker(title: loc("Input device"), selection: $recorder.deviceID, options: micOptions)
    }
}

/// Labels and fields share the same left edges, including the gain slider.
/// Keep scrolling inside the sheet, with no extra inset on individual rows.
private struct MicSetting<Field: View>: View {
    let title: String
    let symbol: String
    let field: Field

    init(_ title: String, _ symbol: String, @ViewBuilder field: () -> Field) {
        self.title = title
        self.symbol = symbol
        self.field = field()
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 15))
                .frame(width: 24).help(title).accessibilityHidden(true)
            field.frame(maxWidth: .infinity)
            Color.clear.frame(width: 26, height: 1).accessibilityHidden(true)
        }
    }
}

struct MicrophoneView: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    @Environment(\.dismiss) private var dismiss
    @State private var tested = false

    var body: some View {
        VStack(spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "mic.fill").font(.system(size: 17))
                            .frame(width: 24)
                            .accessibilityLabel(loc("Input device"))
                        MicrophonePicker()
                        SymbolButton(loc("Refresh devices"), "arrow.clockwise", action: recorder.refresh)
                    }
                    .disabled(recorder.active)
                    if !recorder.micAvailable {
                        Label(loc("Device unavailable"), systemImage: "exclamationmark.triangle")
                    }
                    VoiceControls().disabled(recorder.active || !recorder.hasMic)
                    if tested && !recorder.notice.isEmpty { RecorderNotice() }
                    comparison
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            if recorder.checking == .microphone {
                if recorder.state == .checking {
                    TestProgress()
                    SoundSourceMeter(source: .microphone, reading: recorder.mic)
                } else {
                    ProgressView(loc("Checking audio…")).controlSize(.small)
                }
            } else {
                HStack {
                    let hint = loc("Stay quiet for 2 seconds, then use your voice for 5. Isolation, EQ and compression adjust automatically.")
                    Button { tested = true; recorder.start(check: .microphone) } label: {
                        Label(loc("Check & tune"), systemImage: "wand.and.stars")
                    }
                    .accessibilityHint(hint).help(hint)
                    .disabled(!recorder.hasMic || !recorder.micAvailable || recorder.active)
                    Spacer()
                    Button(loc("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
                .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 480, height: 428)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(loc("Microphone Setup"))
        .liquidButton()
        .frostedWindow()
        .interactiveDismissDisabled(recorder.checking != nil)
        .onDisappear {
            if recorder.checking == .microphone && recorder.state != .saving { recorder.stop() }
            recorder.stopListening()
        }
    }

    @ViewBuilder private var comparison: some View {
        if recorder.checkedSource == .microphone, let report = recorder.report {
            if recorder.rendering {
                ProgressView(loc("Checking audio…")).controlSize(.small)
            } else { CheckReport(report: report) }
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
    }

    private func listenButton(_ kind: LocalRecorder.Listen, _ title: String) -> some View {
        Button { recorder.listen(kind) } label: {
            Label(title, systemImage: recorder.listening == kind ? "stop.fill" : "play.fill")
        }.disabled(recorder.rendering)
    }
}

struct CheckReport: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    let report: SoundCheck.Report

    var body: some View {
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

    private func db(_ value: Double) -> String { String(format: "%.1f dBFS", value) }
}

private struct VoiceControls: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    private enum Section { case noise, eq, dynamics }
    @State private var section: Section = .noise

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MicSetting(loc("Voice processing"), "waveform") {
                GlassSegments(title: loc("Voice processing"),
                              selection: Binding(get: { recorder.style }, set: recorder.select),
                              options: [GlassOption(.speech, loc("Speech")), GlassOption(.singing, loc("Singing"))])
            }
            LevelSlider(title: loc("Gain"), value: $recorder.voice.gain, range: -24...18, labelWidth: 88)
            Divider()
            MicSetting(loc("Effects"), "slider.horizontal.3") {
                GlassSegments(title: loc("Effects"), selection: $section, options: [
                    GlassOption(.noise, loc("Noise")), GlassOption(.eq, loc("EQ")),
                    GlassOption(.dynamics, loc("Compressor"))
                ])
            }
            VStack(alignment: .leading, spacing: 8) {
                switch section {
                case .noise:
                    Toggle(loc("Noise reduction"), isOn: $recorder.voice.denoise)
                    if recorder.voice.denoise {
                        LevelSlider(title: loc("Isolation"), value: $recorder.voice.isolation,
                                    range: 0...1, step: 0.01, unit: "%", labelWidth: 88)
                    }
                    Toggle(loc("Low cut") + "  ·  75 Hz", isOn: $recorder.voice.lowCut)
                case .eq:
                    Toggle(loc("Three-band EQ"), isOn: $recorder.voice.equalize)
                    if recorder.voice.equalize {
                        LevelSlider(title: loc("Low"), value: $recorder.voice.low, range: -9...9, labelWidth: 88)
                        LevelSlider(title: loc("Mid"), value: $recorder.voice.mid, range: -9...9, labelWidth: 88)
                        LevelSlider(title: loc("High"), value: $recorder.voice.high, range: -9...9, labelWidth: 88)
                    }
                case .dynamics:
                    Toggle(loc("Compressor"), isOn: $recorder.voice.compress)
                    if recorder.voice.compress {
                        LevelSlider(title: loc("Threshold"), value: $recorder.voice.threshold, range: -36 ... -6, labelWidth: 88)
                        LevelSlider(title: loc("Ratio"), value: $recorder.voice.ratio, range: 1.5...8, unit: ":1", labelWidth: 88)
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
