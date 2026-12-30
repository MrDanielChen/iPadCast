import SwiftUI
import AVFoundation

extension View {
    func watchInputs(enabled: Bool = true) -> some View {
        modifier(InputObserver(enabled: enabled))
    }
}

private struct InputObserver: ViewModifier {
    @EnvironmentObject private var recorder: LocalRecorder
    let enabled: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: enabled, initial: true) { _, watch in
                if watch { recorder.refresh() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
                if enabled { recorder.refresh() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
                if enabled { recorder.refresh() }
            }
    }
}

/// Reserve both ends of the row capsule inside the scroll viewport. A
/// permanent scroll bar can narrow the column, but never cover the ring.
struct SettingsScroll<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { column in
            ScrollView {
                content()
                    .frame(maxWidth: column.size.width, alignment: .leading)
                    .padding(.horizontal, RecordingColumn.rowInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .padding(.leading, -RecordingColumn.rowInset)
            .padding(.trailing, -RecordingColumn.margin)
        }
    }
}

/// DisclosureGroup clips its children at the right edge independently of
/// the surrounding scroll view. Reserve the row halo inside that clip, then
/// extend the group itself to keep controls on the shared trailing guide.
struct SettingsDisclosure<Content: View>: View {
    let title: String
    @Binding var expanded: Bool
    @ViewBuilder let content: () -> Content

    init(_ title: String, expanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self._expanded = expanded
        self.content = content
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            content()
                .padding(.leading, 12)
                .padding(.trailing, RecordingColumn.rowInset + 1)
        } label: {
            Text(title).fontWeight(.medium)
        }
        .padding(.trailing, -RecordingColumn.rowInset - 1)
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
                        if !recorder.notice.isEmpty || recorder.markerWriteFailed { RecorderNotice() }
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
        .padding(.horizontal, RecordingColumn.margin).padding(.top, 6)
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
        SettingsDisclosure(loc("Recording options"), expanded: $options) {
            fileOptions.padding(.top, 4).padding(.bottom, 6).id(Section.files)
        }
    }

    private var sources: some View {
        HStack(spacing: RecordingColumn.inputGap) {
            Image(systemName: recorder.hasMic ? "mic.fill" : "mic.slash")
                .font(.system(size: 15)).frame(width: RecordingColumn.inputIcon)
                .help(loc("Microphone")).accessibilityHidden(true)
            MicrophonePicker().frame(maxWidth: .infinity)
            SymbolButton(loc("Microphone Setup"), "slider.horizontal.3") { showMicrophone = true }
        }
        .frame(minHeight: 32)
    }

    private func rowLabel(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: RecordingColumn.inputGap) {
            Image(systemName: symbol).frame(width: RecordingColumn.inputIcon).foregroundStyle(.supportingLabel)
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
        .padding(.leading, RecordingColumn.inputIcon + RecordingColumn.inputGap)
        .padding(.trailing, RecordingColumn.button + RecordingColumn.inputGap)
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
                LevelSlider(title: loc("Volume"), value: $recorder.iPadDB, range: RecordingGain.pad)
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
                        let new = RecordingGain.clamp(recorder.iPadDB + change, to: RecordingGain.pad)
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
            .settingRowLabel(height: 32)
        }
        .settingRowButton().help(recorder.folder.path)
        .accessibilityLabel(loc("Save to")).accessibilityValue(recorder.folder.path)
    }

    private var formatInfo: some View {
        Button { showingFormat.toggle() } label: {
            HStack(spacing: 5) {
                Text(verbatim: recorder.movie ? "MOV" : "WAV").font(.callout)
                Image(systemName: "info.circle")
            }
            .settingRowLabel(height: 28)
        }
        .settingRowButton(extending: .trailing)
        .help(recorder.fileFormat)
        .accessibilityLabel(loc("File details")).accessibilityValue(recorder.fileFormat)
        .preference(key: GlassMenuOpen.self, value: showingFormat)
        .popover(isPresented: $showingFormat, arrowEdge: .bottom) {
            RecordingFileInfo().onExitCommand { showingFormat = false }
        }
    }

    private var fileOptions: some View {
        VStack(alignment: .leading, spacing: 3) {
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
                    Thumb(symbol: configuration.isOn ? on : off, offset: configuration.isOn ? 12 : -12)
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

    // SwiftUI can animate the old and new symbol masks in different
    // positions. Use a single animated coordinate for the entire thumb.
    private struct Thumb: View, Animatable {
        let symbol: String
        var offset: CGFloat

        var animatableData: CGFloat {
            get { offset }
            set { offset = newValue }
        }

        var body: some View {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2 + offset, y: size.height / 2)
                let bounds = CGRect(x: center.x - 18, y: center.y - 14, width: 36, height: 28)
                let capsule = Capsule()
                let border: CGFloat = 0.75
                context.fill(capsule.path(in: bounds), with: .color(.white))
                context.stroke(capsule.inset(by: border / 2).path(in: bounds),
                               with: .color(.black.opacity(0.14)), lineWidth: border)
                var icon = context.resolve(Image(systemName: symbol).symbolRenderingMode(.monochrome))
                icon.shading = .color(Color(white: 0.16))
                context.draw(icon, at: center)
            }
            .font(.system(size: 13, weight: .medium))
            .accessibilityHidden(true)
        }
    }
}
