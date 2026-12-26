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
    let close: () -> Void
    @State private var confirmStop = false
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
            if !obs.active && !recorder.active {
                Picker(loc("Recording mode"), selection: mode) {
                    Text(loc("iPad video")).tag(Mode.video)
                    Text(loc("Audio only")).tag(Mode.audio)
                    Text(loc("OBS & Timer")).tag(Mode.obs)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(loc("Recording mode"))
                .disabled(obs.busy)
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
            }
            if external { obsTools } else { LocalRecordingView() }
        }
        .onChange(of: obs.recording) { _, recording in
            if !recording { confirmStop = false }
        }
        .onExitCommand {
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
                VStack(alignment: .leading, spacing: 20) {
                    if !obs.active {
                        connection
                        transport
                    }
                    if obs.active || !obs.markers.isEmpty {
                        RecordingMarkers(items: obs.markers, file: obs.markerFile,
                                         active: obs.active, paused: obs.paused, mark: obs.mark)
                    }
                    if !obs.localTimer {
                        RecordingSound(microphone: obs.microphone, iPad: obs.iPadAudio,
                                       microphoneSync: $draft.microphone, iPadSync: $draft.iPad)
                    }
                    if obs.active { connection }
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
                Text(loc("Recording"))
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if let gb = external ? obs.freeGB : recorder.freeGB {
                let amount = String(format: "%.1f GB", gb)
                Label(amount, systemImage: gb < 5 ? "exclamationmark.triangle" : "internaldrive")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(gb < 5 ? AnyShapeStyle(.primary) : AnyShapeStyle(.supportingLabel))
                    .help(loc("Free space on the recording drive"))
                    .accessibilityLabel(loc("Free space on the recording drive"))
                    .accessibilityValue(amount)
            }
            Button(action: close) {
                Label(loc("Hide Recording Tools"), systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(loc("Hide Recording Tools"))
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    @ViewBuilder private var connection: some View {
        if obs.connected || (obs.localTimer && obs.connecting) {
            HStack(spacing: 8) {
                if obs.connecting {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                }
                Text(loc(obs.status)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(obs.connected ? loc("Disconnect") : loc("Cancel")) { obs.disconnect() }
                    .disabled(obs.busy)
                    .help(loc("Disconnecting doesn’t stop a recording in OBS."))
            }
            .frame(minHeight: 28)
        } else if !obs.localTimer {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .bottom, spacing: 8) {
                    input(loc("Port"), field: .port) {
                        TextField("", text: $draft.port)
                            .onSubmit { focused = .password }
                    }
                    .frame(width: 68)
                    .disabled(obs.connecting)
                    input(loc("OBS Password"), field: .password) {
                        SecureField("", text: $draft.password)
                            .onSubmit(connect)
                    }
                    .disabled(obs.connecting)
                    if obs.connecting {
                        Button { obs.disconnect() } label: {
                            Text(loc("Cancel")).frame(minWidth: 56)
                        }
                    } else {
                        Button(action: connect) {
                            Text(loc("Connect")).frame(minWidth: 56)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(draft.validPort == nil)
                    }
                }
                .controlSize(.large)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if obs.connecting {
                        ProgressView().controlSize(.small).accessibilityHidden(true)
                    }
                    if draft.validPort == nil {
                        Label(loc("Use a port from 1 to 65535"), systemImage: "exclamationmark.circle")
                    } else if obs.status == "OBS disconnected" {
                        Text(loc("In OBS, enable the WebSocket server in Tools.")).foregroundStyle(.supportingLabel)
                    } else {
                        Text(loc(obs.status))
                    }
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 18, alignment: .topLeading)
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
            if !obs.active && obs.elapsed > 0 { clock }
            transportActions
                .controlSize(.large)
                .disabled(obs.busy)
            if let feedback {
                Text(feedback).supportingText()
                    .frame(maxWidth: .infinity, minHeight: obs.active ? 32 : 0, alignment: .topLeading)
            }
        }
    }

    private var feedback: String? {
        if !obs.message.isEmpty { return loc(obs.message) }
        if obs.paused && obs.recording { return loc("Resume recording to mark") }
        if obs.recording { return loc("Use Hybrid MP4 or MOV in OBS to save chapters.") }
        if obs.localTimer { return loc("Markers are saved to a CSV file.") }
        if engine.testing && obs.connected { return loc("Exit the test card to start recording.") }
        if !obs.connected { return loc("The timer saves markers without recording video.") }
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
            Button(action: obs.stopTimer) {
                Label(loc("Stop Timer"), systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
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
                    Button(action: obs.togglePause) {
                        Label(obs.paused ? loc("Resume") : loc("Pause"),
                              systemImage: obs.paused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    Button { confirmStop = true } label: {
                        Label(loc("Stop Recording"), systemImage: "stop.fill").fixedSize()
                    }
                }
            }
        } else if obs.connected {
            Button(action: obs.startRecording) {
                Label(loc("Start Recording"), systemImage: "record.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(engine.testing)
        } else {
            Button(action: obs.startTimer) {
                Label(loc("Start Marker Timer"), systemImage: "timer")
                    .frame(maxWidth: .infinity)
            }
            .disabled(obs.connecting)
        }
    }
}
