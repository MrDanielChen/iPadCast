import SwiftUI

private extension OBSController {
    var elapsedTime: String {
        let s = Int(max(0, elapsed))
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}

/// Only confirmed recording gets a red dot. A disconnected OBS controller
/// can estimate marker times without knowing whether capture is still live.
struct RecordingStatus: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @EnvironmentObject private var loc: Language

    var prominent = false

    var body: some View {
        if obs.localTimer {
            VStack(alignment: .leading, spacing: 2) {
                Label(obs.estimated ? loc("Estimated") : loc("Timer Only"),
                      systemImage: obs.estimated ? "clock.badge.exclamationmark" : "timer")
                    .labelStyle(.titleAndIcon)
                    .font(.callout.weight(.semibold))
                if prominent {
                    Text(verbatim: obs.elapsedTime)
                        .font(.largeTitle.weight(.medium).monospacedDigit())
                        .lineLimit(1)
                        .accessibilityLabel(loc("Elapsed time"))
                        .accessibilityValue(obs.elapsedTime)
                }
            }
        } else if recorder.recording || obs.recording {
            let paused = recorder.recording ? recorder.paused : obs.paused
            let time = recorder.recording ? recorder.time : obs.elapsedTime
            let state = paused ? loc("Paused") : loc("Recording")
            let size: CGFloat = prominent ? 12 : 8
            HStack(spacing: prominent ? 9 : 6) {
                if paused {
                    Image(systemName: "pause.fill")
                        .font(.system(size: size, weight: .bold))
                        .frame(width: size)
                } else {
                    Circle().fill(.red).frame(width: size, height: size)
                }
                Text(verbatim: time)
                    .font(prominent ? .largeTitle.weight(.medium) : .callout.weight(.semibold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state)
            .accessibilityValue(time)
            .help(state)
        }
    }
}

struct RecordingView: View {
    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @EnvironmentObject private var loc: Language
    @Binding var draft: RecordingDraft
    @Binding var external: Bool
    var visible = true
    var folded = false
    var toggleFold: () -> Void = {}
    let close: () -> Void
    @State private var confirmStop = false
    @State private var showLogin = false
    @State private var showConnection = false
    @FocusState private var focused: Field?
    private enum Field { case port, password }

    private var expanded: Bool { visible && !folded }

    private var mode: Binding<RecordingMode> {
        Binding(get: {
            external ? .obs : recorder.movie ? .video : .audio
        }, set: { selection in
            guard !recorder.active, !obs.active, !obs.busy else { return }
            focused = nil
            if selection == .obs {
                recorder.clearCheck()
                external = true
            } else {
                if obs.connected || obs.connecting { obs.disconnect() }
                recorder.movie = selection == .video
                external = false
            }
        })
    }

    var body: some View {
        // Keep drafts, expanded settings and the scroll position alive when folded.
        ZStack(alignment: .trailing) {
            VStack(spacing: 0) {
                // The rail supplies its own close and expand actions. Remove
                // the duplicate header buttons from keyboard and VoiceOver
                // navigation without unmounting the settings below.
                if !folded { header }
                if external {
                    obsTools.transition(.opacity)
                } else {
                    LocalRecordingView(visible: expanded).transition(.opacity)
                }
            }
            // Keep scrollable rows above the coloured waterline, including
            // when the window is at its minimum height.
            .padding(.bottom, 26)
            .smoothChange(mode.wrappedValue)
            .opacity(folded ? 0 : 1)
            .disabled(!expanded)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
            if folded {
                RecordingRail(mode: mode, canDismiss: visible, toggleFold: toggleFold, close: close)
                    .transition(.opacity)
            }
        }
        .onChange(of: obs.recording) { _, recording in
            if !recording { confirmStop = false }
        }
        .onChange(of: expanded) { _, shown in
            if !shown { focused = nil; confirmStop = false }
        }
        .onExitCommand {
            guard visible else { return }
            if confirmStop { confirmStop = false }
            else if focused != nil { focused = nil }
            else { close() }
        }
    }

    private var obsTools: some View {
        VStack(spacing: 0) {
            if obs.active {
                transport
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !obs.active {
                        transport
                        if !obs.connected { connection }
                    }
                    if obs.active || !obs.markers.isEmpty {
                        RecordingMarkers(items: obs.markers, file: obs.markerFile,
                                         active: obs.active, paused: obs.paused, mark: obs.mark,
                                         chapterAccepted: obs.message == "OBS accepted the chapter")
                    }
                    if !obs.localTimer {
                        RecordingSound(microphone: obs.microphone, iPad: obs.iPadAudio,
                                       microphoneSync: $draft.microphone, iPadSync: $draft.iPad)
                    }
                    if obs.connected || obs.active { connection }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, obs.active ? 0 : 8)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var header: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                RailButton(loc("Hide Recording Tools"), "xmark", hint: "⇧⌘R", action: close)
                    .keyboardShortcut(expanded && focused == nil && !confirmStop ? .cancelAction : nil)
                if obs.active || recorder.recording {
                    RecordingStatus(prominent: true)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    Picker(loc("Recording mode"), selection: mode) {
                        Text(loc("iPad video")).tag(RecordingMode.video)
                        Text(loc("Audio only")).tag(RecordingMode.audio)
                        Text(verbatim: "OBS").tag(RecordingMode.obs)
                            .accessibilityLabel(loc("OBS & Timer"))
                            .help(loc("OBS & Timer"))
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel(loc("Recording mode"))
                    .disabled(recorder.active || obs.busy)
                }
                RailButton(loc("Collapse Recording Tools"), "chevron.right", action: toggleFold)
                    .disabled(recorder.checking != nil || recorder.listening != nil)
            }
            .padding(.horizontal, 8)
            if let gb = external ? obs.freeGB : recorder.freeGB, gb < 5 {
                freeSpace(gb)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func freeSpace(_ gb: Double) -> some View {
        let amount = String(format: "%.1f GB", gb)
        return Label(amount, systemImage: gb < 5 ? "exclamationmark.triangle" : "internaldrive")
            .font(.callout.monospacedDigit())
            .help(loc("Free space on the recording drive"))
            .accessibilityLabel(loc("Free space on the recording drive"))
            .accessibilityValue(amount)
    }

    @ViewBuilder private var connection: some View {
        if obs.connected {
            DisclosureGroup(isExpanded: $showConnection) {
                HStack {
                    if let gb = obs.freeGB, gb >= 5 { freeSpace(gb) }
                    Spacer(minLength: 0)
                    Button(loc("Disconnect")) { obs.disconnect() }
                        .disabled(obs.busy)
                        .help(loc("Disconnecting doesn’t stop a recording in OBS."))
                }
                .padding(.top, 8)
            } label: {
                Text(loc(obs.status)).fontWeight(.semibold)
            }
        } else if obs.connecting {
            // Reconnection can continue in the background during an estimated timer.
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text(loc(obs.status)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(loc("Cancel")) { obs.disconnect() }
            }
        } else if !obs.localTimer {
            DisclosureGroup(isExpanded: $showLogin) {
                login.padding(.top, 8)
            } label: {
                Text(loc("Connect to OBS")).fontWeight(.semibold)
            }
            .onAppear {
                if draft.validPort == nil || !draft.password.isEmpty || obs.status != "OBS disconnected" {
                    showLogin = true
                }
            }
        }
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                input(loc("Port"), field: .port) {
                    TextField("", text: $draft.port)
                        .onSubmit { focused = .password }
                }
                .frame(width: 68)
                input(loc("OBS Password"), field: .password) {
                    SecureField("", text: $draft.password).onSubmit(connect)
                }
                Button(loc("Connect"), action: connect)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.validPort == nil)
            }
            .controlSize(.large)
            if draft.validPort == nil {
                Label(loc("Use a port from 1 to 65535"), systemImage: "exclamationmark.circle")
                    .font(.callout)
            } else if obs.status != "OBS disconnected" {
                Label(loc(obs.status), systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(loc("In OBS, enable the WebSocket server in Tools.")).supportingText()
            }
        }
    }

    private func connect() {
        guard !obs.connecting, let port = draft.validPort else { focused = .port; return }
        focused = nil
        obs.connect(port: port, password: draft.password)
        draft.password = ""
    }

    private func input<Content: View>(_ title: String, field: Field,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).accessibilityHidden(true)
            content()
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .accessibilityLabel(title)
                .focused($focused, equals: field)
        }
    }

    private var transport: some View {
        VStack(alignment: .leading, spacing: 6) {
            transportActions
                .controlSize(.large)
                .disabled(obs.busy)
            if let feedback {
                Text(feedback).supportingText()
            }
            if !obs.active && obs.elapsed > 0 {
                Text(verbatim: obs.elapsedTime).monospacedDigit()
                    .accessibilityLabel(loc("Elapsed time"))
                    .accessibilityValue(obs.elapsedTime)
            }
        }
    }

    private var feedback: String? {
        // Successful writes are shown on the marker row. Avoid shifting the
        // controls on every chapter acknowledgement.
        if !obs.message.isEmpty && obs.message != "CSV saved" && obs.message != "OBS accepted the chapter" {
            return loc(obs.message)
        }
        if obs.paused && obs.recording { return loc("Resume recording to mark") }
        if engine.testing && obs.connected && !obs.recording { return loc("Exit the test card to start recording.") }
        return nil
    }

    @ViewBuilder private var transportActions: some View {
        if obs.localTimer {
            TransportButton(title: loc("Stop Timer"), symbol: "stop.fill", action: obs.stopTimer)
                .frame(maxWidth: .infinity)
        } else if obs.recording {
            if confirmStop {
                Text(loc("Stop recording in OBS?")).sectionHeading()
                HStack(spacing: 8) {
                    // Keep the cancel action under the original Stop button.
                    Button(loc("Stop Recording"), role: .destructive) {
                        confirmStop = false
                        obs.stopRecording()
                    }
                    Spacer(minLength: 0)
                    Button(loc("Cancel"), role: .cancel) { confirmStop = false }
                }
            } else {
                HStack(spacing: 8) {
                    TransportButton(title: obs.paused ? loc("Resume") : loc("Pause"),
                                    symbol: obs.paused ? "play.fill" : "pause.fill", action: obs.togglePause)
                    TransportButton(title: loc("Stop Recording"), symbol: "stop.fill") { confirmStop = true }
                }
                .frame(maxWidth: .infinity)
            }
        } else if obs.connected {
            TransportButton(title: loc("Start Recording"), symbol: "circle.fill", action: obs.startRecording)
                .frame(maxWidth: .infinity)
                .disabled(engine.testing)
                .accessibilityHint(loc("Use Hybrid MP4 or MOV in OBS to save chapters."))
        } else {
            let hint = loc("The timer saves markers without recording video.")
            TransportButton(title: loc("Start Marker Timer"), symbol: "timer", action: obs.startTimer)
                .disabled(obs.connecting)
                .accessibilityHint(hint)
                .help(hint)
            Text(hint).supportingText()
        }
    }
}
