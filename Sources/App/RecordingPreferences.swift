import SwiftUI
import AVFoundation

extension View {
    func watchInputs() -> some View {
        modifier(InputObserver())
    }
}

private struct InputObserver: ViewModifier {
    @EnvironmentObject private var recorder: LocalRecorder

    func body(content: Content) -> some View {
        content
            .onAppear { recorder.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
                recorder.refresh()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
                recorder.refresh()
            }
    }
}

/// Both overlay and always-visible scroll bars use the existing right
/// margin. The latter already reserve their own width inside the scroll
/// view, so cap the content at the width of the non-scrolling header.
struct SettingsScroll<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { column in
            ScrollView {
                content()
                    .frame(maxWidth: column.size.width, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.trailing, -RecordingColumn.margin)
        }
    }
}

/// One editor for first use, the inspector gear and Settings. Opening it
/// lists devices without starting a capture or requesting microphone access.
struct RecordingPreferences: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var loc: Language
    var done: () -> Void
    @State private var showMicrophone = false
    @State private var padLevels = false
    @State private var options: Bool
    @State private var showingFormat = false
    @State private var showTrackHint = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Section { case files }

    init(options: Bool = false, done: @escaping () -> Void) {
        self.done = done
        _options = State(initialValue: options)
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(loc("Recording defaults")).sectionHeading()
                Spacer()
                Button(loc("Done")) {
                    recorder.saveRecordingDefaults()
                    done()
                }
                .liquidButton(prominent: true)
                .disabled(recorder.active || (!recorder.hasMic && !recorder.includePad))
            }
            ScrollViewReader { proxy in
                SettingsScroll {
                    VStack(alignment: .leading, spacing: 9) {
                        if recorder.checking == .iPad {
                            TestProgress()
                            SoundSourceMeter(source: .iPad, reading: recorder.iPad)
                        }
                        if !recorder.notice.isEmpty { RecorderNotice() }
                        fields.disabled(recorder.active)
                    }
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Source changes replace the affected rows together.
                    // Only the thumb travels between switch positions.
                    .animation(nil, value: recorder.hasMic)
                    .animation(nil, value: recorder.movie)
                    .animation(nil, value: recorder.includePad)
                    .animation(nil, value: recorder.separateTracks)
                }
                .task(id: options) {
                    guard options else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) {
                        proxy.scrollTo(Section.files, anchor: .bottom)
                    }
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 6)
        .sheet(isPresented: $showMicrophone) { MicrophoneView() }
    }

    @ViewBuilder private var fields: some View {
        sources
        if recorder.hasMic {
            MicSetting(loc("Voice processing"), "waveform") { VoiceSelector() }
        }
        captureSwitches
        if !recorder.hasMic && !recorder.includePad {
            caption(loc("Choose at least one sound source."))
        } else if !recorder.micAvailable && recorder.discoveredDevices {
            caption(loc("Device unavailable"))
        }
        folder
        Divider()
        if recorder.includePad { padSettings }
        DisclosureGroup(isExpanded: $options) {
            fileOptions.padding(.top, 4).padding(.bottom, 6).id(Section.files)
        } label: {
            Text(loc("Recording options")).fontWeight(.medium)
        }
    }

    private var sources: some View {
        HStack(spacing: 6) {
            Image(systemName: recorder.hasMic ? "mic.fill" : "mic.slash")
                .font(.system(size: 15)).frame(width: 24)
                .help(loc("Microphone")).accessibilityHidden(true)
            MicrophonePicker().frame(maxWidth: .infinity)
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
        HStack(spacing: 0) {
            Toggle(loc("iPad video"), isOn: $recorder.movie)
                .toggleStyle(SourceSwitch(on: "video.fill", off: "video.slash.fill"))
                .help(loc("iPad video") + "\n" + loc("Turn off video for audio only."))
                .accessibilityHint(loc("Turn off video for audio only."))
            Toggle(loc("Record iPad audio"), isOn: $recorder.includePad)
                .toggleStyle(SourceSwitch(on: "speaker.wave.2.fill", off: "speaker.slash.fill"))
                .help(loc("Record iPad audio"))
        }
        .padding(.leading, 30).padding(.trailing, 32)
        .accessibilityElement(children: .contain)
    }

    private var splitTracks: some View {
        // A temporarily missing input must not erase the stored preference.
        let canSplit = recorder.canSplit
        let enabled = Binding(get: { canSplit && recorder.separateTracks },
                              set: { value in
                                  guard canSplit else { return }
                                  recorder.separateTracks = value
                                  showTrackHint = value
                              })
        let hint = canSplit ? loc("Save the mix, voice and iPad audio in one MOV. Only the mix plays by default.") + "\n" +
                              loc("Edit with track 1 or tracks 2 and 3.")
                            : loc("Enable video and both audio inputs to separate tracks.")
        return Toggle(loc("Separate MOV tracks"), isOn: enabled)
            .disabled(!canSplit).help(hint).accessibilityHint(hint)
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
        .liquidButton(compact: true, bare: true).help(recorder.folder.path)
        .accessibilityLabel(loc("Save to")).accessibilityValue(recorder.folder.path)
    }

    private var formatInfo: some View {
        Button { showingFormat.toggle() } label: {
            HStack(spacing: 5) {
                Text(verbatim: recorder.movie ? "MOV" : "WAV").font(.callout)
                Image(systemName: "info.circle")
            }
            .frame(minHeight: 28).contentShape(Capsule())
        }
        .liquidButton(compact: true, bare: true)
        .help(recorder.fileFormat)
        .accessibilityLabel(loc("File details")).accessibilityValue(recorder.fileFormat)
        .preference(key: GlassMenuOpen.self, value: showingFormat)
        .popover(isPresented: $showingFormat, arrowEdge: .bottom) {
            RecordingFileInfo().onExitCommand { showingFormat = false }
        }
    }

    private var fileOptions: some View {
        VStack(alignment: .leading, spacing: 0) {
            if recorder.movie { splitTracks }
            Toggle(loc("Normalize loudness"), isOn: $recorder.normalize)
                .help(loc("Normalize mix to −16 LUFS") + "\n" + loc("Limits true peaks to −1 dBTP. Separate WAVs keep their original levels."))
                .accessibilityHint(loc("Normalize mix to −16 LUFS"))
            Toggle(loc("Save original WAVs"), isOn: $recorder.keepSources)
                .help(loc("Also saves each selected input before effects and volume changes."))
                .accessibilityHint(loc("Also saves each selected input before effects and volume changes."))
            if showTrackHint && recorder.canSplit && recorder.separateTracks {
                Text(loc("Resolve may play all tracks. Use A1 alone or mute A1 and use A2 + A3."))
                    .supportingText().padding(.top, 4)
            }
            Divider().padding(.top, 10).padding(.bottom, 4)
            VerifyRecordingButton { formatInfo }
        }
        .toggleStyle(PanelSwitchStyle(rowHeight: 34))
        .padding(.leading, 12)
    }

    private func caption(_ text: String) -> some View { Text(text).supportingText() }
}

private extension LocalRecorder {
    var canSplit: Bool { movie && hasMic && micAvailable && includePad }
    var fileFormat: String { (movie ? "MOV  ·  H.264" : "WAV") + "  ·  48 kHz  ·  24-bit PCM" }
}

struct RecordingFileInfo: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: recorder.fileFormat).fontWeight(.medium)
            if recorder.normalize { Text(loc("Normalize mix to −16 LUFS")).supportingText() }
            if recorder.canSplit && recorder.separateTracks {
                Divider()
                Text(loc("1 Mix  ·  2 Voice  ·  3 iPad"))
                Text(loc("Resolve may play all tracks. Use A1 alone or mute A1 and use A2 + A3.")).supportingText()
            }
            if recorder.keepSources {
                Text(loc("Also saves each selected input before effects and volume changes.")).supportingText()
            }
            if let gb = recorder.freeGB {
                Divider()
                HStack {
                    Text(loc("Recording space available"))
                    Spacer(minLength: 6)
                    Text(verbatim: String(format: "%.1f GB", gb)).monospacedDigit().fixedSize()
                }
            }
        }
        .font(.callout)
        .padding(16).frame(width: 280, alignment: .leading).frostedWindow()
    }
}

struct RecordingPreferencesSheet: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @Environment(\.dismiss) private var dismiss
    @State private var menuOpen = false

    var body: some View {
        RecordingPreferences(options: true) { dismiss() }
            .padding(.vertical, 14)
            .frame(width: 400, height: 466)
            .liquidButton().frostedWindow()
            .watchInputs()
            .onPreferenceChange(GlassMenuOpen.self) { menuOpen = $0 }
            .interactiveDismissDisabled(menuOpen || recorder.checking != nil)
            .onDisappear {
                if recorder.checking == .iPad { recorder.stop() }
            }
    }
}

/// The moving thumb carries the source symbol. Position and the slash
/// still distinguish the states with a monochrome accent or reduced motion.
private struct SourceSwitch: ToggleStyle {
    let on: String
    let off: String

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            GlassLens(finish: configuration.isOn ? .accent : .well)
                .frame(width: 64, height: 32)
                .overlay {
                    Capsule().fill(.white)
                        .overlay(Capsule().strokeBorder(.black.opacity(0.14), lineWidth: 0.75))
                        .frame(width: 36, height: 28)
                        .overlay {
                            GlassSymbol(name: configuration.isOn ? on : off, color: Color(white: 0.16))
                                .font(.system(size: 13, weight: .medium))
                                .contentTransition(.identity)
                        }
                        // Composite the symbol and capsule before moving
                        // either. All descendants share the same transform.
                        .compositingGroup()
                        .offset(x: configuration.isOn ? 12 : -12)
                }
                .smoothChange(configuration.isOn)
                .frame(height: 36)
                .contentShape(Capsule())
        }
        .liquidButton(compact: true, bare: true)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
        .frame(maxWidth: .infinity)
    }
}
