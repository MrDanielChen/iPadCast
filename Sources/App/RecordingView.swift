import SwiftUI

struct RecordingView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var isPresented: Bool
    @State private var expanded = true
    @FocusState private var focused: Field?
    private enum Field { case port, password, offset }
    @State private var port = "4455"
    @State private var password = ""
    @State private var offset = "0"
    @State private var checks = Set<Int>()
    @State private var confirmStop = false

    private var time: String {
        let s = Int(max(0, obs.elapsed))
        return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Text(loc("Recording")).font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if let gb = obs.freeGB {
                        Label(String(format: "%.1f GB", gb), systemImage: "internaldrive")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(gb < 5 ? Color.orange : Color.secondary)
                            .help(loc("Check mic, format and free space"))
                    }
                    Button { isPresented = false } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 28, height: 28)
                            .background(.primary.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(CastButtonStyle())
                    .accessibilityLabel(loc("Close recording tools"))
                    .help(loc("Close recording tools"))
                }
                connection
                transport
                Divider()
                markers
                if obs.connected {
                    Divider()
                    microphone
                }
                Divider()
                checklist
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: isPresented) { _, visible in if !visible { focused = nil } }
        .alert(loc("Stop recording in OBS?"), isPresented: $confirmStop) {
            Button(loc("Cancel"), role: .cancel) {}
            Button(loc("Stop recording"), role: .destructive) { obs.stopRecording() }
        }
        .onChange(of: obs.syncOffset, initial: true) { _, value in offset = String(value ?? 0) }
    }

    private func connect() {
        obs.connect(port: Int(port) ?? 0, password: password)
        password = ""
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                if obs.connecting {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                } else {
                    Image(systemName: obs.connected ? "checkmark.circle.fill" : "link")
                        .foregroundStyle(obs.connected ? Color.green : Color.secondary)
                        .accessibilityHidden(true)
                }
                Text(loc(obs.status))
                    .fontWeight(.medium)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if obs.connected || obs.connecting {
                    Button(obs.connected ? loc("Disconnect") : loc("Cancel")) { obs.disconnect() }
                        .buttonStyle(CastButtonStyle())
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(obs.busy)
                }
            }

            if !obs.connected && !obs.connecting && !obs.localTimer {
                Text(loc("Enable WebSocket Server in OBS → Tools."))
                    .font(.caption)
                    .foregroundStyle(.primary.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .bottom, spacing: 8) {
                    input(loc("Port"), field: .port) {
                        TextField(loc("Port"), text: $port)
                            .onSubmit { focused = .password }
                    }.frame(width: 64)
                    input(loc("Password"), field: .password) {
                        SecureField("", text: $password)
                            .onSubmit(connect)
                    }
                    Button(action: connect) {
                        Text(loc("Connect")).font(.callout.weight(.semibold))
                            .fixedSize().frame(height: 30)
                    }
                    .buttonStyle(CapsuleActionStyle(prominent: true))
                }.padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func input<Content: View>(_ title: String, field: Field,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .accessibilityHidden(true).padding(.leading, 4)
            content()
                .textFieldStyle(.plain).labelsHidden().accessibilityLabel(title)
                .focused($focused, equals: field)
                .padding(.horizontal, 10).frame(height: 30)
                .background(.primary.opacity(0.075), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(focused == field ? Color.accentColor : Color.primary.opacity(0.25),
                                           lineWidth: focused == field ? 2 : 0.75)
                }
        }
    }

    private var transport: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(time)
                    .font(.system(size: 34, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(loc("Timer"))
                    .accessibilityValue(time)
                if obs.active {
                    Label(obs.localTimer ? loc("Timer only") : obs.paused ? loc("Paused") : "REC",
                          systemImage: obs.localTimer ? "timer" : obs.paused ? "pause.fill" : "record.circle.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(obs.recording && !obs.paused ? Color.red : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                if obs.localTimer {
                    Button(action: obs.stopTimer) {
                        Label(loc("Stop timer"), systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                } else if obs.recording {
                    Button(action: obs.togglePause) {
                        Label(obs.paused ? loc("Resume") : loc("Pause"),
                              systemImage: obs.paused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    Button { confirmStop = true } label: {
                        Label(loc("Stop recording"), systemImage: "stop.fill").fixedSize()
                    }
                } else if obs.connected {
                    Button(action: obs.startRecording) {
                        Label(loc("Start recording"), systemImage: "record.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CapsuleActionStyle(prominent: true))
                    .disabled(engine.testing)
                } else {
                    Button(action: obs.startTimer) {
                        Label(loc("Start marker timer"), systemImage: "timer")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(obs.connecting)
                }
            }
            .buttonStyle(CapsuleActionStyle())
            .disabled(obs.busy)

            if !obs.message.isEmpty {
                Text(loc(obs.message))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 2)
    }

    private var markers: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(loc("Markers")).font(.headline).accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                marker(loc("Example"), "1", .example)
                Divider().frame(height: 23)
                marker(loc("Retake"), "2", .retake)
                Divider().frame(height: 23)
                marker(loc("Slip"), "3", .mistake)
            }
            .buttonStyle(CastButtonStyle(radius: 22))
            .padding(2)
            .background(.primary.opacity(0.065), in: Capsule())
            .disabled(!obs.active || obs.paused)

            ForEach(obs.markers.suffix(8).reversed()) { item in
                LabeledContent(loc(item.title)) {
                    Text(item.timecode).monospacedDigit().textSelection(.enabled)
                }
            }
            if let file = obs.markerFile {
                Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                    Label(loc("Show CSV"), systemImage: "folder")
                }
                .buttonStyle(.link)
            }

            if obs.markers.isEmpty {
                Text(loc("Markers are saved to CSV. Use Hybrid MP4 for OBS chapters."))
                    .font(.caption).foregroundStyle(.primary.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    private func marker(_ name: String, _ key: String, _ kind: OBSMarkKind) -> some View {
        Button { obs.mark(kind) } label: {
            VStack(spacing: 3) {
                Text(name).fontWeight(.medium)
                Text("⌥⌘" + key).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .accessibilityLabel(name)
        .accessibilityHint("⌥⌘" + key)
    }

    private var microphone: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(loc("Microphone"), selection: $obs.selectedInput) {
                Text(loc("Off")).tag("")
                ForEach(obs.inputs, id: \.self) { name in
                    Text(name).lineLimit(1).truncationMode(.middle).tag(name)
                }
            }
            .pickerStyle(.menu)
            .help(obs.selectedInput.isEmpty ? loc("Microphone") : obs.selectedInput)

            if !obs.selectedInput.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: min(1, max(0, ((obs.levelDB ?? -60) + 60) / 60)))
                        .tint(obs.silent ? Color.orange : Color.accentColor)
                        .accessibilityLabel(loc("Input level"))
                    if obs.silent {
                        Label(loc("Check microphone · silent or muted"), systemImage: "mic.slash")
                            .font(.callout)
                    }
                }
                DisclosureGroup(loc("Audio sync")) {
                    HStack {
                        input(loc("Offset"), field: .offset) {
                            TextField(loc("Offset"), text: $offset)
                        }.frame(width: 76)
                        Text("ms").foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Button(loc("Apply to OBS")) {
                            if let ms = Int(offset) { obs.setSyncOffset(ms) }
                        }
                        .buttonStyle(CapsuleActionStyle())
                        .disabled(obs.syncOffset == nil || Int(offset) == nil)
                    }
                    Text(loc("Tap the screen in a test recording. If sound comes first, delay the mic by 33 ms per frame at 30 fps."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var checklist: some View {
        let items = [loc("Focus on · notifications hidden"), loc("Split View and Stage Manager off"),
                     loc("Goodnotes presenter page · 16:9"), loc("OBS source fits canvas · no filters"),
                     loc("Check mic, format and free space")]
        return VStack(alignment: .leading, spacing: 7) {
            Button {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Text(loc("Preflight")).font(.headline)
                    Spacer()
                    Text("\(checks.count)/\(items.count)").font(.callout.monospacedDigit())
                        .foregroundStyle(checks.count == items.count ? Color.accentColor : .secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }.frame(minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? loc("Expanded") : loc("Collapsed"))
            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(items.indices, id: \.self) { i in
                        Toggle(items[i], isOn: Binding(get: { checks.contains(i) }, set: { on in
                            if on { checks.insert(i) } else { checks.remove(i) }
                        }))
                        .toggleStyle(PreflightStyle())
                    }
                }
                Text(loc("In OBS, add a Syphon Client and choose iPadCast."))
                    .font(.caption).foregroundStyle(.primary.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PreflightStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    Circle().strokeBorder(.secondary, lineWidth: 1.3)
                    if configuration.isOn {
                        Circle().fill(Color.accentColor)
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
                .frame(width: 17, height: 17)
                .animation(reduceMotion ? nil : .spring(response: 0.23, dampingFraction: 0.82),
                           value: configuration.isOn)
                configuration.label
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }
            .toggleStyle(.checkbox) }
    }
}
