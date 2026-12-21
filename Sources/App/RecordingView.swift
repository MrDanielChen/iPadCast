import SwiftUI

struct RecordingView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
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
            VStack(alignment: .leading, spacing: 17) {
                HStack {
                    Label(loc("Recording"), systemImage: "record.circle")
                        .font(.title3.weight(.semibold))
                    Spacer()
                    if let gb = obs.freeGB { Text(String(format: "%.1f GB", gb)).foregroundStyle(gb < 5 ? Color.orange : Color.mist) }
                }
                Text(loc("In OBS, add a Syphon Client and choose iPadCast."))
                    .font(.callout).foregroundStyle(Color.mist).fixedSize(horizontal: false, vertical: true)
                connection
                Divider()
                timer
                if obs.connected { microphone }
                Divider()
                markers
                Divider()
                checklist
            }.padding(18)
        }.background(Color.white.opacity(0.025))
            .alert(loc("Stop recording in OBS?"), isPresented: $confirmStop) {
                Button(loc("Cancel"), role: .cancel) {}
                Button(loc("Stop recording"), role: .destructive) { obs.stopRecording() }
            }
            .onChange(of: obs.syncOffset, initial: true) { _, value in offset = String(value ?? 0) }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(loc(obs.status)).font(.callout.weight(.medium)).foregroundStyle(obs.connected ? Color.frost : Color.mist)
                Spacer()
                if obs.connected || obs.connecting {
                    Button(obs.connected ? loc("Disconnect") : loc("Cancel")) { obs.disconnect() }
                        .buttonStyle(.borderless).disabled(obs.busy)
                }
            }
            if !obs.connected && !obs.connecting && !obs.localTimer {
                Text(loc("Enable WebSocket Server in OBS → Tools."))
                    .font(.callout).foregroundStyle(Color.mist)
                HStack {
                    TextField(loc("Port"), text: $port).frame(width: 56)
                    SecureField(loc("Password"), text: $password)
                    Button(loc("Connect")) {
                        obs.connect(port: Int(port) ?? 0, password: password)
                        password = ""
                    }
                }.textFieldStyle(.roundedBorder)
            }
        }
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(time).font(.system(size: 30, weight: .medium, design: .rounded)).monospacedDigit()
                Spacer()
                if obs.active { Text(obs.localTimer ? loc("Timer only") : obs.paused ? loc("Paused") : "REC")
                        .foregroundStyle(obs.recording ? Color.red : Color.orange).font(.headline) }
            }
            HStack {
                if obs.localTimer {
                    Button(loc("Stop timer")) { obs.stopTimer() }
                } else if obs.connected {
                    if obs.recording {
                        Button(obs.paused ? loc("Resume") : loc("Pause")) { obs.togglePause() }
                        Button(loc("Stop recording")) { confirmStop = true }
                    } else {
                        Button { obs.startRecording() } label: {
                            Label(loc("Start recording"), systemImage: "record.circle")
                        }.disabled(engine.testing)
                    }
                } else {
                    Button(loc("Start marker timer")) { obs.startTimer() }.disabled(obs.connecting)
                }
            }.controlSize(.large).disabled(obs.busy)
            if !obs.message.isEmpty {
                Text(loc(obs.message)).font(.callout).foregroundStyle(Color.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var microphone: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker(loc("Microphone"), selection: $obs.selectedInput) {
                Text(loc("Off")).tag("")
                ForEach(obs.inputs, id: \.self) { name in Text(name).tag(name) }
            }
            if !obs.selectedInput.isEmpty {
                ProgressView(value: min(1, max(0, ((obs.levelDB ?? -60) + 60) / 60)))
                    .tint(obs.silent ? .orange : .frost).accessibilityLabel(loc("Input level"))
                DisclosureGroup(loc("Audio sync")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(loc("Tap the screen in a test recording. If sound comes first, delay the mic by 33 ms per frame at 30 fps."))
                            .font(.callout).foregroundStyle(Color.mist).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            TextField(loc("Offset"), text: $offset).frame(width: 72)
                            Text("ms")
                            Button(loc("Apply to OBS")) { if let ms = Int(offset) { obs.setSyncOffset(ms) } }
                                .disabled(obs.syncOffset == nil || Int(offset) == nil)
                        }
                    }.padding(.top, 6)
                }
            }
        }
    }
    private var markers: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(loc("Markers")).font(.headline)
                Spacer()
                if let file = obs.markerFile {
                    Button(loc("Show CSV")) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        .buttonStyle(.borderless)
                }
            }
            HStack(spacing: 7) {
                marker(loc("Example"), "1", .example)
                marker(loc("Retake"), "2", .retake)
                marker(loc("Slip"), "3", .mistake)
            }.disabled(!obs.active || obs.paused)
            if obs.markers.isEmpty {
                Text(loc("Markers are saved to CSV. Use Hybrid MP4 for OBS chapters."))
                    .font(.callout).foregroundStyle(Color.mist).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(obs.markers.suffix(8).reversed()) { item in
                HStack {
                    Text(loc(item.title))
                    Spacer()
                    Text(item.timecode).monospacedDigit().foregroundStyle(Color.mist)
                }
            }
        }
    }
    private func marker(_ name: String, _ key: String, _ kind: OBSMarkKind) -> some View {
        Button { obs.mark(kind) } label: {
            VStack(spacing: 3) {
                Text(name).fontWeight(.medium)
                Text("⌥⌘" + key).font(.caption).foregroundStyle(Color.mist)
            }.frame(maxWidth: .infinity).padding(.vertical, 5)
        }
    }
    private var checklist: some View {
        let items = [loc("Focus on · notifications hidden"), loc("Split View and Stage Manager off"),
                     loc("Goodnotes presenter page · 16:9"), loc("OBS source fits canvas · no filters"),
                     loc("Check mic, format and free space")]
        return DisclosureGroup(loc("Preflight") + "   \(checks.count)/\(items.count)") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items.indices, id: \.self) { i in
                    Toggle(items[i], isOn: Binding(get: { checks.contains(i) }, set: { on in
                        if on { checks.insert(i) } else { checks.remove(i) }
                    })).toggleStyle(.checkbox)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        }
    }
}
