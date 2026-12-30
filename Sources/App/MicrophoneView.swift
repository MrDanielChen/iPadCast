import SwiftUI

struct MicrophonePicker: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    private var micOptions: [GlassOption<String>] {
        var options = [GlassOption(MicDevice.off, loc("Off")), GlassOption(MicDevice.system, loc("System default"))]
        if !recorder.micAvailable {
            options.append(GlassOption(recorder.deviceID, loc("Device unavailable"), enabled: false))
        }
        return options + recorder.devices.map { GlassOption($0.id, $0.name) }
    }

    var body: some View {
        GlassPicker(title: loc("Input device"), selection: $recorder.deviceID, options: micOptions)
    }
}

/// Use identical side columns for the device, voice and effects rows.
struct MicSetting<Field: View>: View {
    let title: String
    let symbol: String
    let field: Field
    var refresh: (() -> Void)?

    init(_ title: String, _ symbol: String, refresh: (() -> Void)? = nil, @ViewBuilder field: () -> Field) {
        self.title = title
        self.symbol = symbol
        self.refresh = refresh
        self.field = field()
    }

    @EnvironmentObject private var loc: Language

    var body: some View {
        HStack(spacing: RecordingColumn.inputGap) {
            Image(systemName: symbol).font(.system(size: 15))
                .frame(width: RecordingColumn.inputIcon).help(title).accessibilityHidden(true)
            field.frame(maxWidth: .infinity)
            if let refresh {
                SymbolButton(loc("Refresh devices"), "arrow.clockwise", action: refresh)
            } else {
                Color.clear.frame(width: RecordingColumn.button, height: 1).accessibilityHidden(true)
            }
        }
    }
}

struct MicrophoneView: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    @Environment(\.dismiss) private var dismiss
    @State private var tested = false
    @State private var menuOpen = false
    @State private var inspectEffects = false
    private var hasReport: Bool { recorder.checkedSource == .microphone && recorder.report != nil }

    var body: some View {
        VStack(spacing: 14) {
            SettingsScroll {
                VStack(alignment: .leading, spacing: 12) {
                    MicSetting(loc("Input device"), "mic.fill", refresh: recorder.refresh) {
                        MicrophonePicker()
                    }
                    .disabled(recorder.active)
                    if !recorder.micAvailable {
                        Label(loc("Device unavailable"), systemImage: "exclamationmark.triangle")
                    }
                    VoiceControls(compact: hasReport, inspectEffects: $inspectEffects)
                        .disabled(recorder.active || !recorder.hasMic)
                    if tested && !recorder.notice.isEmpty { RecorderNotice() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
            }
            .id(hasReport) // Return to the start of the editor when results arrive.
            .onChange(of: hasReport) { _, _ in inspectEffects = false }
            // Keep the result and A/B controls in view even when the
            // Balanced effect editor above them needs to scroll.
            if recorder.checkedSource == .microphone, recorder.report != nil {
                VStack(alignment: .leading, spacing: 8) { comparison }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
                    let hint = recorder.style == .highFidelity
                        ? loc("Stay quiet for 2 seconds, then use your voice for 5. Only gain adjusts.")
                        : loc("Stay quiet for 2 seconds, then use your voice for 5. Isolation, EQ and compression adjust automatically.")
                    Button {
                        tested = true
                        recorder.start(check: .microphone)
                    } label: {
                        Label(loc("Check & tune"), systemImage: "wand.and.stars")
                    }
                    .accessibilityHint(hint).help(hint)
                    .disabled(!recorder.hasMic || !recorder.micAvailable || recorder.active)
                    Spacer()
                    Button(loc("Done")) { dismiss() }.keyboardShortcut(menuOpen ? nil : .cancelAction)
                }
                .controlSize(.large)
            }
        }
        .padding(20)
        .onPreferenceChange(GlassMenuOpen.self) { menuOpen = $0 }
        .frame(width: 480, height: recorder.style == .highFidelity &&
               recorder.checkedSource != .microphone && recorder.checking == nil ? 254 : 428)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(loc("Microphone Setup"))
        .liquidButton()
        .frostedWindow()
        .interactiveDismissDisabled(menuOpen || recorder.checking != nil)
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
                Label(recorder.style == .highFidelity ? loc("Gain adjusted") : loc("Auto settings applied"), systemImage: "checkmark.circle").fontWeight(.medium)
            }
            if !recorder.tuned || report.advice != .inRange {
                Text(report.advice == .background && recorder.style == .highFidelity ?
                     loc("Background audible. Move closer or try Balanced.") : report.advice.message(loc))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if report.peak != nil || report.roomLevel != nil {
                CheckLevels(peak: report.peak, room: report.roomLevel)
                    .padding(.top, 4)
            }
        }
    }
}

/// Peak is a maximum, room is a median from the quiet phase. Compare
/// their positions on the same dBFS scale without labelling this as SNR.
private struct CheckLevels: View {
    @EnvironmentObject private var loc: Language
    @Environment(\.colorSchemeContrast) private var contrast
    let peak: Double?
    let room: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    private let labelWidth: CGFloat = 36
    private let gap: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let peak, peak.isFinite {
                row(loc("Peak"), value: peak, color: peak >= -1 ? .red : .accentColor)
            }
            if let room, room.isFinite {
                row(loc("Room"), value: room, color: .primary.opacity(0.66))
            }
        }
        .font(.callout)
        .onAppear { revealed = true }
    }

    private func row(_ title: String, value: Double, color: Color) -> some View {
        // SoundLevel clamps the measurement to -100. Show the limit
        // explicitly instead of presenting a floor reading as missing.
        let atFloor = value <= -100
        let text = atFloor ? "≤−100.0" : String(format: "%.1f", value).replacingOccurrences(of: "-", with: "−")
        let reading = title + " " + text + " dBFS"
        return HStack(spacing: gap) {
            Text(title).fontWeight(.medium).frame(width: labelWidth, alignment: .leading)
            GeometryReader { bounds in
                let width = bounds.size.width * CGFloat(min(1, max(0, (value + 100) / 100)))
                Capsule().fill(.primary.opacity(contrast == .increased ? 0.23 : 0.10))
                // Reveal the two results together. Keep exact readings
                // available on demand without another row of figures.
                if atFloor {
                    Circle().strokeBorder(color, lineWidth: 1.5)
                        .frame(width: 8, height: 8).offset(x: -4)
                } else {
                    Capsule().fill(color)
                        .frame(width: revealed || reduceMotion ? width : 0)
                        .animation(reduceMotion ? nil : .timingCurve(0.20, 0.78, 0.22, 1, duration: 0.28),
                                   value: revealed)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 18)
        .contentShape(Rectangle())
        .help(reading)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(title)
        .accessibilityValue(text + " dBFS")
    }
}

struct VoiceSelector: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    var body: some View {
        GlassSegments(title: loc("Voice processing"),
                      selection: Binding(get: { recorder.style }, set: recorder.select),
                      options: [
                        GlassOption(.balanced, loc("Balanced"),
                                    hint: loc("Balanced reduces noise and smooths volume changes.")),
                        GlassOption(.highFidelity, loc("High Fidelity"),
                                    hint: loc("High Fidelity preserves tone and dynamics. Only gain changes."))
                      ])
    }
}

private struct VoiceControls: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    let compact: Bool
    @Binding var inspectEffects: Bool
    private enum Section { case noise, eq, dynamics }
    @State private var section: Section = .noise

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MicSetting(loc("Voice processing"), "waveform") {
                VoiceSelector()
            }
            LevelSlider(title: loc("Gain"), value: $recorder.voice.gain, range: RecordingGain.voice, labelWidth: 88)
            if compact {
                SettingsDisclosure(loc("Effects"), expanded: $inspectEffects) {
                    adjustments.padding(.top, 8)
                }
            } else {
                adjustments
            }
        }
        .toggleStyle(PanelSwitchStyle()).controlSize(.small)
    }

    private var adjustments: some View {
        VStack(alignment: .leading, spacing: 12) {
            if recorder.style == .balanced { effects }
            HStack {
                Button(loc("Reset preset")) { recorder.voice = recorder.style.preset }
                Spacer()
                if recorder.style == .balanced {
                    Button(loc("Bypass Effects")) { recorder.voice.bypass() }
                }
            }.buttonStyle(.link)
        }
    }

    @ViewBuilder private var effects: some View {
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
    }
}
