import SwiftUI

extension Notification.Name { static let pairingSaveFailed = Notification.Name("PairingSaveFailed") }

struct MainView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var recorder: LocalRecorder
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @EnvironmentObject var updates: UpdateChecker
    @Binding var controls: Bool
    @Binding var settings: Bool
    @Binding var focus: Bool
    @Binding var pinned: Bool
    @State private var fullscreen = false
    @State private var windowFit = WindowFit()
    @State private var lastFocus = false
    @State private var saveFailed = false
    @State private var details = false
    @State private var loadedPanel = false
    @State private var externalTools = false

    private var warning: String? {
        if recorder.state == .recording {
            if (recorder.freeGB ?? 100) < 5 { return loc("Less than 5 GB left on the recording drive") }
            if recorder.hasMic {
                if recorder.mic.inputHot { return loc("Input at full scale. Lower the mic gain.") }
                if recorder.mic.hot { return loc("Microphone") + " · " + loc("Near clipping") }
                if recorder.mic.quiet { return loc("Microphone") + " · " + loc("No sound for 8 seconds.") }
            }
            if recorder.movie && engine.metrics.stale { return loc("No new frames for 6 seconds") }
        }
        if obs.recording && !obs.paused {
            if !engine.active && !engine.testing { return loc("Recording without a mirror signal") }
            if let mic = obs.microphone.warning(loc, engine: engine, recording: true) { return mic }
            if let iPad = obs.iPadAudio.warning(loc, engine: engine, recording: true) { return iPad }
        }
        if let gb = obs.freeGB, gb < 5 { return loc("Less than 5 GB left on the recording drive") }
        if obs.recording && !obs.paused && engine.metrics.stale { return loc("No new frames for 6 seconds") }
        if engine.metrics.errors > 0 && engine.metrics.frames == 0 { return loc("Cannot decode video. Try H.264.") }
        return nil
    }

    private var subtitle: String {
        let state = engine.testing ? loc("Test card") : engine.active ? loc("Mirroring") :
            engine.ready ? loc("Ready to mirror") : loc(engine.status)
        guard let link = engine.link else { return state }
        return state + " · " + link.title
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var showPanel: Bool { controls && !focus }
    private var hasPicture: Bool { engine.metrics.frames > 0 }
    private var fitPicture: Bool { focus && hasPicture }

    var body: some View {
        GeometryReader { geometry in
            let narrow = geometry.size.width < 820
            let width = min(372, max(332, geometry.size.width * 0.33))
            ZStack(alignment: .trailing) {
                picture
                    .padding(.trailing, showPanel && !narrow ? width + 8 : 0)
                    .accessibilityHidden(showPanel && narrow)
                if narrow && showPanel {
                    Color.black.opacity(0.13)
                        .onTapGesture { controls = false }
                }
                // Load on first use, then keep the checklist and draft fields between visits.
                if showPanel || loadedPanel {
                    RecordingView(isPresented: $controls, external: $externalTools)
                        .frame(width: width - 16)
                        .frame(maxHeight: .infinity)
                        .recordingPanel()
                        .padding(.trailing, 12)
                        .padding(.vertical, 12)
                        .offset(x: showPanel || reduceMotion ? 0 : width + 16)
                        .opacity(showPanel ? 1 : 0)
                        .allowsHitTesting(showPanel)
                        .disabled(!showPanel)
                        .accessibilityHidden(!showPanel)
                        .transition(reduceMotion ? .identity : .move(edge: .trailing).combined(with: .opacity))
                        .onAppear { loadedPanel = true }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 1), value: showPanel)
        }
        .ignoresSafeArea(.container, edges: focus ? .top : [])
        .frame(minWidth: fitPicture ? 96 : 480, minHeight: fitPicture ? 96 : 390)
        .background {
            if focus && hasPicture { Color.black.ignoresSafeArea() }
            else { CastBackdrop() }
        }
        .navigationSubtitle(subtitle)
        .toolbar { tools }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar(focus ? .hidden : .visible, for: .windowToolbar)
        .autoHideFullScreenToolbar()
        .task(id: fullscreen ? nil : (fitPicture ? engine.metrics.pictureSize : CGSize.zero)) {
            // Let SwiftUI update the toolbar and content minimum before resizing.
            await Task.yield()
            if !Task.isCancelled && !fullscreen { fitMirrorWindow() }
        }
        .sheet(isPresented: $settings) { Preferences(options: engine.options) }
        .onReceive(NotificationCenter.default.publisher(for: .pairingSaveFailed)) { _ in saveFailed = true }
        .alert(loc("Could not remember this iPad. You may need a code next time."), isPresented: $saveFailed) {
            Button(loc("OK")) { }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window,
                  windowFit.original != nil else { return }
            window.resizeIncrements = NSSize(width: 1, height: 1)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window, !fullscreen else { return }
            fullscreen = true
            lastFocus = focus
            focus = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window, fullscreen else { return }
            fullscreen = false
            focus = lastFocus
        }
        .onChange(of: pinned) { _, pin in
            NSApp.mainWindow?.level = pin ? .floating : .normal
        }
        .onChange(of: warning) { _, value in
            if (recorder.recording || obs.recording) && value != nil { NSApp.requestUserAttention(.informationalRequest) }
        }
        .onChange(of: recorder.notice) { _, value in
            if !value.isEmpty && !showPanel {
                focus = false
                controls = true
            }
        }
        .onChange(of: showPanel) { _, visible in
            if visible { recorder.refresh() }
            else {
                if recorder.checking != nil { recorder.stop() }
                recorder.clearCheck()
            }
        }
    }

    private func fitMirrorWindow() {
        guard let window = engine.mirror.surface?.window, !window.styleMask.contains(.fullScreen),
              let screen = window.screen else { return }
        let size = fitPicture ? engine.metrics.pictureSize : .zero
        guard let frame = windowFit.frame(for: size, current: window.frame, screen: screen.visibleFrame) else { return }
        // Setting unit increments clears the previous aspect constraint in AppKit.
        window.resizeIncrements = NSSize(width: 1, height: 1)
        window.setFrame(frame, display: true)
        if windowFit.original != nil { window.aspectRatio = size }
    }

    private var picture: some View {
        VStack(spacing: 0) {
            ZStack {
                MirrorSurface(mirror: engine.mirror)
                    .accessibilityLabel(loc("iPad display"))
                    .accessibilityHidden(!hasPicture)
                    .opacity(hasPicture ? 1 : 0)
                if !hasPicture {
                    if recorder.checking == .microphone || (!recorder.movie && recorder.recording) {
                        AudioStage().transition(.opacity)
                    } else {
                        ReceiverWelcome(settings: $settings, controls: $controls, externalTools: $externalTools)
                            .transition(.opacity)
                    }
                }
                if focus && recorder.recording {
                    VStack {
                        HStack {
                            recordingBadge.padding(8).background(.regularMaterial, in: Capsule()).padding(12)
                            Spacer()
                        }
                        Spacer()
                    }.allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { focus.toggle() }
            .onExitCommand { focus = false }
            .accessibilityAction(named: Text(focus ? loc("Show controls") : loc("Hide controls"))) { focus.toggle() }
            if !focus, let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout.weight(.medium)).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule()).padding(6)
            }
            if !focus && hasPicture {
                StreamStatus()
            }
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        if case .available = updates.state, !hasPicture, !engine.active, !engine.testing,
           engine.pin.isEmpty, !obs.active, !recorder.active {
            ToolbarItem(placement: .primaryAction) {
                Button(loc("Update…")) { settings = true }
            }
        }
        if engine.testing {
            ToolbarItem(placement: .primaryAction) {
                Button(loc("Exit test card")) { engine.toggleTest() }
                    .disabled(recorder.usesMirror)
            }
        }
        if recorder.recording {
            ToolbarItem(placement: .status) { recordingBadge }
        } else if obs.recording || obs.localTimer {
            ToolbarItem(placement: .status) {
                Label(obs.paused ? loc("Paused") : obs.recording ? "REC" : loc("Timer"),
                      systemImage: obs.paused ? "pause.fill" : obs.recording ? "record.circle.fill" : "timer")
                    .labelStyle(.titleAndIcon).font(.callout.weight(.semibold))
                    .foregroundStyle(obs.recording ? Color.red : .primary)
            }
        }
        if hasPicture {
            ToolbarItemGroup(placement: .primaryAction) {
                tool(engine.muted ? loc("Unmute") : loc("Mute"),
                     engine.muted ? "speaker.slash.fill" : "speaker.wave.2", active: engine.muted) { engine.muted.toggle() }
                tool(loc("Always on top"), pinned ? "pin.fill" : "pin", active: pinned) { pinned.toggle() }
                tool(fullscreen ? loc("Exit full screen") : loc("Full screen"),
                     fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    NSApp.mainWindow?.toggleFullScreen(nil)
                }
            }
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            #endif
        }
        ToolbarItemGroup(placement: .primaryAction) {
            tool(loc("Stream details"), "info.circle", active: details) { details.toggle() }
                .popover(isPresented: $details) { StreamDetails() }
            tool(loc("Settings…"), "gearshape") { settings = true }
            tool(loc("Recording tools"), "record.circle", active: controls) { controls.toggle() }
        }
    }

    private var recordingBadge: some View {
        Label((recorder.paused ? loc("Paused") : "REC") + "  " + recorder.time,
              systemImage: recorder.paused ? "pause.fill" : "record.circle.fill")
            .labelStyle(.titleAndIcon).font(.callout.weight(.semibold)).monospacedDigit()
            .foregroundStyle(recorder.paused ? Color.secondary : Color.red)
    }

    private func tool(_ title: String, _ symbol: String, active: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .help(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private extension View {
    @ViewBuilder func autoHideFullScreenToolbar() -> some View {
        // Set the policy before entry. Hiding the controls in didEnterFullScreen
        // alone can leave the unified toolbar's background over the video.
        if #available(macOS 15, *) {
            windowToolbarFullScreenVisibility(.onHover)
        } else {
            self
        }
    }
}

private struct ReceiverWelcome: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var recorder: LocalRecorder
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var settings: Bool
    @Binding var controls: Bool
    @Binding var externalTools: Bool
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 10) {
            if !engine.pin.isEmpty {
                Text(loc("Enter this code on your iPad")).font(.title2.weight(.semibold))
                Text(verbatim: engine.pin).font(.system(size: 62, weight: .semibold, design: .rounded))
                    .monospacedDigit().tracking(10).textSelection(.enabled)
                    .privacySensitive()
            } else if engine.testing || engine.active || engine.status == "Starting receiver" {
                ProgressView(loc(engine.status))
            } else if engine.ready {
                DeviceArtwork()
                    .frame(maxHeight: 148)
                    .padding(.bottom, 10)
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.96)
                    .offset(y: appeared || reduceMotion ? 0 : 6)
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1), value: appeared)
                    .onAppear { appeared = true }
                Button { settings = true } label: {
                    Text(verbatim: engine.name)
                        .font(.system(size: 28, weight: .semibold))
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint(loc("Connection Settings…"))
                .help(loc("Connection Settings…"))
                Text(engine.fallback ? loc("USB disconnected. Wi-Fi is ready. Select this Mac again if needed.") :
                         loc("On your iPad, select this Mac in Control Center → Screen Mirroring."))
                    .font(.system(size: 15)).foregroundStyle(.primary.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            } else {
                Text(loc(engine.status)).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                if engine.enabled {
                    Button(loc("Connection Settings…")) { settings = true }
                        .buttonStyle(CapsuleActionStyle())
                } else {
                    Button(loc("Start receiver")) { engine.toggle() }
                        .buttonStyle(CapsuleActionStyle(prominent: true))
                }
            }
            if !controls && engine.pin.isEmpty && !engine.active && !engine.testing &&
                !recorder.active && !obs.connected && !obs.connecting && !obs.active {
                Button {
                    externalTools = false
                    recorder.movie = false
                    controls = true
                } label: {
                    Label(loc("Audio recording…"), systemImage: "mic")
                }
                .buttonStyle(CapsuleActionStyle()).padding(.top, 6)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 26)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: engine.pin.isEmpty)
    }
}

private struct StreamStatus: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var loc: Language
    var body: some View {
        let m = engine.metrics
        HStack(spacing: 14) {
            Text(m.dimensions).foregroundStyle(.primary)
            Text(m.codec)
            Text(String(format: "%.1f fps", m.fps))
            if !engine.testing { Text(String(format: "%.2f Mbps", m.mbps)) }
            Text(loc("Dropped") + " \(m.drops)").foregroundStyle(m.drops > 0 ? Color.orange : .secondary)
            if !engine.audio.status.isEmpty { Text(loc(engine.audio.status)).layoutPriority(-1) }
            Spacer(minLength: 0)
            Image(systemName: m.client ? "checkmark.circle.fill" : "display")
                .foregroundStyle(m.client ? Color.green : .secondary)
                .accessibilityLabel(m.client ? loc("Syphon connected") : loc("Syphon ready"))
                .help(m.client ? loc("Syphon connected") : loc("Syphon ready"))
        }
        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        .lineLimit(1).padding(.horizontal, 16).frame(height: 31)

    }
}

private struct StreamDetails: View {
    @EnvironmentObject var recorder: LocalRecorder
    private func row(_ label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium)
        }
    }
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var loc: Language
    @EnvironmentObject var obs: OBSController
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let m = engine.metrics
        VStack(alignment: .leading, spacing: 10) {
            Text(loc("Stream details")).font(.headline)
            row(loc("Connection"), value: engine.link?.title ?? loc(engine.options.policy.rawValue))
            row(loc("Requested"), value: "\(engine.options.size.title) · \(engine.options.fps) fps")
            if m.frames > 0 {
                Divider()
                row(loc("Resolution"), value: m.dimensions)
                row(loc("Codec"), value: m.codec)
                row(loc("Frame rate"), value: String(format: "%.1f fps", m.fps))
                if !engine.testing {
                    row(loc("Bitrate"), value: String(format: "%.2f Mbps", m.mbps))
                }
                row(loc("Dropped"), value: "\(m.drops)")
                if !engine.audio.status.isEmpty { Text(loc(engine.audio.status)) }
            }
            if !engine.active && !engine.testing {
                Button {
                    dismiss()
                    engine.toggleTest()
                } label: {
                    Label(loc("Show test card"), systemImage: "rectangle.split.3x1")
                }
                .buttonStyle(CapsuleActionStyle())
                .disabled(obs.recording || recorder.usesMirror)
            }
            Divider()
            Label(m.client ? loc("Syphon connected") : loc("Syphon ready"),
                  systemImage: m.client ? "checkmark.circle.fill" : "display")
        }.monospacedDigit().padding(18).frame(width: 280)
    }
}
