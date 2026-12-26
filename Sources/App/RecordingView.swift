import SwiftUI

/// The toolbar and inspector report the same confirmed state. A disconnected
/// controller can estimate marker times, but it can't say OBS is recording.
struct RecordingStatus: View {
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @EnvironmentObject private var loc: Language

    var showElapsed = true

    var body: some View {
        HStack(spacing: 6) {
            if obs.estimated {
                Label(loc("Estimated"), systemImage: "clock.badge.exclamationmark")
            } else if obs.localTimer {
                Label(loc("Timer Only"), systemImage: "timer")
            } else if recorder.recording ? recorder.paused : obs.paused {
                Label(loc("Paused"), systemImage: "pause.fill")
            } else if recorder.recording || obs.recording {
                Label {
                    Text(loc("Recording"))
                } icon: {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                }
            }
            if showElapsed && recorder.recording {
                Text(verbatim: recorder.time).monospacedDigit()
                    .accessibilityLabel(loc("Elapsed time"))
                    .accessibilityValue(recorder.time)
            }
        }
        .labelStyle(.titleAndIcon)
        .font(.callout.weight(.semibold))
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
    let close: () -> Void
    @State private var confirmStop = false
    @State private var showLogin = false
    @State private var showConnection = false
    @FocusState private var focused: Field?
    private enum Field { case port, password }

    private enum Mode { case video, audio, obs }

    private var mode: Binding<Mode> {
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
        VStack(spacing: 0) {
            header
            VStack(spacing: 0) {
                if external {
                    obsTools.transition(.opacity)
                } else {
                    LocalRecordingView(visible: visible).transition(.opacity)
                }
            }
            .smoothChange(mode.wrappedValue)
        }
        .disclosureGroupStyle(PanelDisclosureStyle())
        .onChange(of: obs.recording) { _, recording in
            if !recording { confirmStop = false }
        }
        .onChange(of: visible) { _, shown in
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
        HStack(spacing: 8) {
            if obs.active || recorder.recording {
                VStack(alignment: .leading, spacing: 2) {
                    RecordingStatus(showElapsed: false).accessibilityAddTraits(.isHeader)
                    clock
                }
            } else {
                Text(external ? loc("OBS & Timer") : recorder.movie ? loc("iPad video") : loc("Audio only"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .lineLimit(1).minimumScaleFactor(0.9)
                    .contentTransition(.opacity)
                    .smoothChange(mode.wrappedValue)
            }
            Spacer(minLength: 0)
            if !obs.active && !recorder.active {
                Picker(loc("Recording mode"), selection: mode) {
                    Label(loc("iPad video"), systemImage: "ipad.landscape").labelStyle(.iconOnly)
                        .help(loc("iPad video")).tag(Mode.video)
                    Label(loc("Audio only"), systemImage: "mic").labelStyle(.iconOnly)
                        .help(loc("Audio only")).tag(Mode.audio)
                    Label(loc("OBS & Timer"), systemImage: "timer").labelStyle(.iconOnly)
                        .help(loc("OBS & Timer")).tag(Mode.obs)
                }
                .pickerStyle(.segmented).labelsHidden().accessibilityLabel(loc("Recording mode"))
                .frame(width: 126)
                .disabled(obs.busy)
            }
            if let gb = external ? obs.freeGB : recorder.freeGB, gb < 5 {
                freeSpace(gb)
            }
            Button(action: close) {
                Label(loc("Hide Recording Tools"), systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(visible && focused == nil && !confirmStop ? .cancelAction : nil)
            .help(loc("Hide Recording Tools") + "  ⇧⌘R")
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.top, 12)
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
                Text(verbatim: time).monospacedDigit()
                    .accessibilityLabel(loc("Elapsed time"))
                    .accessibilityValue(time)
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

    private var clock: some View {
        Text(verbatim: time)
            .font(.largeTitle.weight(.medium).monospacedDigit())
            .lineLimit(1)
            .accessibilityLabel(loc("Elapsed time"))
            .accessibilityValue(time)
    }

    private var time: String {
        if !external { return recorder.time }
        let s = Int(max(0, obs.elapsed))
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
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
                HStack(spacing: 20) {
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
            Button(action: obs.startTimer) {
                Label(loc("Start Marker Timer"), systemImage: "play.fill")
            }
            .frame(maxWidth: .infinity, minHeight: 42)
            .disabled(obs.connecting)
            .accessibilityHint(hint)
            .help(hint)
        }
    }
}
