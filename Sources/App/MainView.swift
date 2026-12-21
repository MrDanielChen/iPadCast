import SwiftUI

extension Notification.Name { static let pairingSaveFailed = Notification.Name("PairingSaveFailed") }

extension Color {
    static let ink = Color(red: 0.064, green: 0.076, blue: 0.094)
    static let frost = Color(red: 0.41, green: 0.91, blue: 0.82)
    static let mist = Color(red: 0.68, green: 0.72, blue: 0.77)
}

struct MainView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @Binding var controls: Bool
    @Binding var settings: Bool
    @Binding var focus: Bool
    @Binding var pinned: Bool
    @State private var fullscreen = false
    @State private var lastFocus = false
    @State private var saveFailed = false

    private var warning: String? {
        if obs.recording && engine.metrics.stale { return loc("No new frames for 6 seconds") }
        if obs.recording && !engine.active && !engine.testing { return loc("Recording without a mirror signal") }
        if obs.silent { return loc("Check microphone · silent or muted") }
        if let gb = obs.freeGB, gb < 5 { return loc("Less than 5 GB left on the recording drive") }
        if engine.metrics.errors > 0 && engine.metrics.frames == 0 { return loc("Cannot decode video. Try H.264.") }
        return nil
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if !focus { toolbar }
                ZStack {
                    Color.black
                    MirrorSurface(mirror: engine.mirror).accessibilityLabel(loc("iPad display"))
                    if engine.metrics.frames == 0 { waiting }
                    if !focus, let warning {
                        VStack {
                            Spacer()
                            Label(warning, systemImage: "exclamationmark.triangle.fill").font(.headline)
                                .foregroundStyle(Color.orange).padding(12).background(.black.opacity(0.85), in: Capsule())
                                .padding(.bottom, 20)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { focus.toggle() }
                .onExitCommand { focus = false }
                .accessibilityAction(named: Text(loc("Hide controls"))) { focus.toggle() }
                if !focus { footer }
            }.frame(minWidth: 580, minHeight: 404)
            if controls && !focus {
                Divider()
                RecordingView().frame(width: 330)
            }
        }
        .background(Color.ink).tint(.frost)
        .sheet(isPresented: $settings) { Preferences(options: engine.options) }
        .toolbar(focus ? .hidden : .visible, for: .windowToolbar)
        .onReceive(NotificationCenter.default.publisher(for: .pairingSaveFailed)) { _ in saveFailed = true }
        .alert(loc("Could not remember this iPad. You may need a code next time."), isPresented: $saveFailed) {
            Button(loc("OK")) { }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            fullscreen = true
            lastFocus = focus
            focus = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            fullscreen = false
            focus = lastFocus
        }
        .onChange(of: pinned) { _, pin in
            NSApp.mainWindow?.level = pin ? .floating : .normal
        }
        .onChange(of: warning) { _, value in
            if obs.recording && value != nil { NSApp.requestUserAttention(.informationalRequest) }
        }
    }

    private func tool(_ label: String, _ icon: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .frame(width: 30, height: 28).contentShape(Rectangle()) }
            .foregroundStyle(selected ? Color.frost : .white)
            .buttonStyle(.borderless)
            .accessibilityLabel(label).help(label)
    }
    private var toolbar: some View {
        HStack(spacing: 8) {
            Circle().fill(engine.active || engine.testing ? Color.frost : engine.ready ? .blue : Color.mist)
                .frame(width: 8, height: 8)
            Text(engine.active ? loc("Mirroring") : loc(engine.status)).font(.headline).lineLimit(1)
            if let link = engine.link {
                Label(link.title, systemImage: link.wifi ? "wifi" : "cable.connector")
                    .font(.callout.weight(.medium)).foregroundStyle(Color.frost).fixedSize()
                    .help(link.name)
            }
            if obs.recording || obs.localTimer {
                Text(obs.paused ? loc("Paused") : obs.recording ? "REC" : loc("Timer"))
                    .font(.caption.bold()).foregroundStyle(obs.recording ? Color.red : Color.orange)
            }
            Spacer(minLength: 0)
            if engine.testing {
                Button(loc("Exit test card")) { engine.toggleTest() }
            }
            tool(engine.muted ? loc("Unmute") : loc("Mute"), engine.muted ? "speaker.slash.fill" : "speaker.wave.2", selected: engine.muted) { engine.muted.toggle() }
            tool(loc("Always on top"), pinned ? "pin.fill" : "pin", selected: pinned) { pinned.toggle() }
            tool(loc("Full screen"), fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { NSApp.mainWindow?.toggleFullScreen(nil) }
            tool(loc("Settings…"), "gearshape") { settings = true }
            Divider().frame(height: 19).padding(.horizontal, 3)
            Button { controls.toggle() } label: {
                Label(loc("Recording"), systemImage: "record.circle").font(.system(size: 13, weight: .medium))
                    .foregroundStyle(controls ? Color.frost : .white)
                    .padding(.horizontal, 9).frame(height: 28)
                    .background(.white.opacity(controls ? 0.12 : 0.07), in: RoundedRectangle(cornerRadius: 7))
            }.buttonStyle(.plain).help(loc("Recording tools"))
        }
        .padding(.horizontal, 18).frame(height: 52)
    }

    private var waiting: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.075, green: 0.155, blue: 0.18), Color(red: 0.028, green: 0.045, blue: 0.064)],
                           center: .center, startRadius: 10, endRadius: 450)
            VStack(spacing: 16) {
                if engine.pin.isEmpty {
                    CastGlyph().frame(width: 156, height: 110).accessibilityHidden(true)
                } else {
                    Text(engine.pin).font(.system(size: 58, weight: .semibold, design: .rounded))
                        .monospacedDigit().tracking(10).foregroundStyle(Color.frost).textSelection(.enabled)
                }
                Text(engine.pin.isEmpty && engine.ready ? loc("Mirror your iPad") : loc(engine.status))
                    .font(.system(size: 26, weight: .semibold)).multilineTextAlignment(.center)
                if engine.pin.isEmpty && engine.ready {
                    VStack(spacing: 7) {
                        Text(loc("On your iPad, open Control Center and tap Screen Mirroring."))
                        Text(verbatim: engine.name).font(.title2.bold()).foregroundStyle(Color.frost).textSelection(.enabled)
                        if engine.fallback { Text(loc("USB disconnected. Wi-Fi is ready. Select this Mac again if needed.")).foregroundStyle(Color.orange) }
                        else if engine.link?.wifi == true { Text(loc("Keep both devices on the same Wi-Fi network.")) }
                    }.font(.system(size: 15)).foregroundStyle(Color.mist).multilineTextAlignment(.center)
                } else if !engine.enabled && !engine.testing {
                    Button(loc("Start receiver")) { engine.toggle() }.controlSize(.large)
                }
                if engine.pin.isEmpty && !engine.active && !engine.testing {
                    HStack(spacing: 22) {
                        Button { settings = true } label: { Label(loc("Connection settings"), systemImage: "slider.horizontal.3") }
                        Button { engine.toggleTest() } label: { Label(loc("Show test card"), systemImage: "rectangle.split.3x1") }
                            .disabled(obs.recording)
                    }.buttonStyle(.borderless).foregroundStyle(Color.frost).padding(.top, 8)
                }
            }.padding(18)
        }
    }
    private var footer: some View {
        let m = engine.metrics
        return HStack(spacing: 13) {
            if m.frames == 0 {
                Text(loc(engine.options.policy.rawValue))
                Text("·")
                Text(loc("Requested") + "  \(engine.options.size.title) / \(engine.options.fps) fps")
            } else {
                Text(m.dimensions).foregroundStyle(Color.white)
                Text(m.codec)
                Text(String(format: "%.1f fps", m.fps))
                if !engine.testing { Text(String(format: "%.2f Mbps", m.mbps)) }
                Text(loc("Dropped") + " \(m.drops)").foregroundStyle(m.drops > 0 ? .orange : Color.mist)
                if !engine.audio.status.isEmpty { Text(loc(engine.audio.status)).layoutPriority(-1) }
            }
            Spacer(minLength: 0)
            Label(m.client ? loc("Syphon connected") : loc("Syphon ready"), systemImage: "rectangle.connected.to.line.below")
                .foregroundStyle(m.client ? Color.frost : Color.mist)
                .help(loc("In OBS, add a Syphon Client and choose iPadCast."))
        }.font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Color.mist)
            .lineLimit(1).padding(.horizontal, 18).frame(height: 37)
    }
}

struct CastGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11).fill(LinearGradient(colors: [.frost.opacity(0.2), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.frost, lineWidth: 3))
                .frame(width: 127, height: 80).offset(x: 11, y: -7)
            Image(systemName: "airplayvideo").font(.system(size: 30, weight: .medium))
                .foregroundStyle(Color.frost).offset(x: 11, y: -6)
            Capsule().fill(Color.frost).frame(width: 70, height: 3).offset(x: 11, y: 42)
            RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.085, green: 0.18, blue: 0.20))
                .frame(width: 49, height: 70)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white, lineWidth: 3))
                .overlay(alignment: .bottom) { Capsule().fill(.white).frame(width: 15, height: 2).padding(5) }
                .rotationEffect(.degrees(-12)).offset(x: -48, y: 14)
        }
    }
}
