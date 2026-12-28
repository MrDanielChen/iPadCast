import SwiftUI

extension Notification.Name { static let pairingSaveFailed = Notification.Name("PairingSaveFailed") }

extension Scene {
    func mirrorWindowStyle() -> some Scene {
        defaultSize(width: 1060, height: 698)
            .windowToolbarStyle(.unified)
            .windowResizability(.contentMinSize)
    }
}

extension MirrorPresentation {
    /// The toolbar shortcut is for a live, local video take. Mode changes
    /// and device selection stay in the inspector and never start capture.
    @MainActor func offersVideoRecording(engine: Engine, recorder: LocalRecorder,
                                         obs: OBSController, external: Bool) -> Bool {
        guard !hidesControls, !showsInspector, !external, !obs.active, !obs.busy,
              !obs.connected, !obs.connecting, !recorder.active, recorder.movie,
              !engine.testing, engine.canSharePicture, !engine.metrics.stale else { return false }
        return recorder.micAvailable && (recorder.hasMic || recorder.includePad)
    }
}

struct MainView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var recorder: LocalRecorder
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @EnvironmentObject var updates: UpdateChecker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var presentation: MirrorPresentation
    @State private var windowFit = WindowFit()
    @State private var saveFailed = false
    @State private var externalTools = false
    @State private var draft = RecordingDraft()

    private var focus: Bool { presentation.hidesControls }
    private var fullscreen: Bool { presentation.fullScreen }
    private var hasPicture: Bool { engine.metrics.frames > 0 }
    private var fitPicture: Bool { focus && hasPicture }
    private var audioStage: Bool {
        !hasPicture && engine.pin.isEmpty &&
            (recorder.checking == .microphone || (!recorder.movie && recorder.recording))
    }
    private var canQuickRecord: Bool {
        presentation.offersVideoRecording(engine: engine, recorder: recorder, obs: obs, external: externalTools)
    }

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
        if engine.metrics.errors > 0 && !hasPicture { return loc("Cannot decode video. Try H.264.") }
        return nil
    }

    private var subtitle: String {
        guard engine.ready, let link = engine.link else { return "" }
        if engine.status == "iPad paused mirroring." { return loc("Paused") }
        if engine.active { return link.wifi ? loc("Mirroring over Wi-Fi") : loc("Mirroring over USB") }
        return link.wifi ? loc("Ready on Wi-Fi") : loc("Ready on USB")
    }

    var body: some View {
        GeometryReader { geometry in
            let folded = presentation.folded
            let layout = MirrorLayout(width: geometry.size.width, folded: folded)
            let covered = presentation.showsInspector && layout.overlaysPicture
            // A sliver of the welcome instructions is unreadable behind a
            // narrow inspector. Keep the live surface mounted throughout.
            let compactIdle = layout.overlaysPicture && !hasPicture
            ZStack(alignment: compactIdle ? .center : .trailing) {
                picture
                    .padding(.trailing, presentation.showsTools ? layout.pictureInset : 0)
                    .opacity(covered && compactIdle ? 0 : 1)
                    .disabled(covered)
                    .accessibilityHidden(covered)
                if covered {
                    Color.black.opacity(compactIdle ? 0 : 0.16)
                        .contentShape(Rectangle())
                        .onTapGesture { presentation.toggleInspector() }
                        .accessibilityHidden(true)
                }
                // Keep the inspector's layout and controls alive across toggles. Moving
                // a stable surface also lets a second click reverse an in-flight slide.
                let visible = presentation.showsTools
                RecordingView(draft: $draft, external: $externalTools, visible: visible,
                              folded: folded, toggleFold: { presentation.toggleRail() }) {
                    if presentation.showsTools { presentation.toggleInspector() }
                }
                .frame(width: layout.editorWidth)
                .frame(width: layout.inspectorWidth, alignment: .trailing)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .background(alignment: .bottom) {
                    if visible { RecordingWaterline() }
                }
                .recordingPanel()
                .padding(.trailing, compactIdle ? 0 : MirrorLayout.inset)
                .padding(.vertical, MirrorLayout.inset)
                .offset(x: visible || compactIdle || reduceMotion ? 0 : layout.inspectorWidth + MirrorLayout.inset)
                .opacity(visible ? 1 : 0)
                .disabled(!visible)
                .allowsHitTesting(visible)
                .accessibilityHidden(!visible)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(reduceMotion || focus ? nil : .timingCurve(0.22, 0.72, 0.25, 1, duration: 0.20), value: presentation.visibleTools)
            .onChange(of: layout.overlaysPicture && !engine.pin.isEmpty, initial: true) { _, needsCode in
                if needsCode && presentation.showsInspector { presentation.toggleInspector() }
            }
        }
        .ignoresSafeArea(.container, edges: focus ? .top : [])
        .frame(minWidth: fitPicture ? 96 : MirrorLayout.minimumWidth, minHeight: fitPicture ? 96 : 390)
        .background {
            if fitPicture { Color.black.ignoresSafeArea() }
            else { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
        }
        .navigationTitle(engine.testing ? loc("Test Card") : loc("Screen Mirroring"))
        .navigationSubtitle(subtitle)
        .toolbar { tools }
        .sheet(isPresented: $presentation.showingCamera) { CameraView(camera: engine.camera) }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar(focus ? .hidden : .visible, for: .windowToolbar)
        .autoHideFullScreenToolbar()
        .task(id: fullscreen ? nil : (fitPicture ? engine.metrics.pictureSize : CGSize.zero)) {
            // Let SwiftUI update the toolbar and content minimum before resizing.
            await Task.yield()
            if !Task.isCancelled && !fullscreen { fitMirrorWindow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UpdateSession.willRelaunch)) { event in
            guard let targetBuild = event.object as? String else { return }
            UpdateSession(movie: recorder.movie, movieSound: recorder.movieSound, waveSound: recorder.waveSound,
                          keepSources: recorder.keepSources, external: externalTools, inspector: presentation.wantsInspector,
                          folded: presentation.folded)
                .save(for: targetBuild)
        }
        .onAppear {
            guard let session = UpdateSession.consume(), !recorder.active, !obs.active else { return }
            recorder.movie = session.movie
            recorder.movieSound = session.movieSound
            recorder.waveSound = session.waveSound
            recorder.keepSources = session.keepSources
            externalTools = session.external
            if session.inspector {
                presentation.showInspector()
                if session.folded == true { presentation.toggleRail() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pairingSaveFailed)) { _ in saveFailed = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window,
                  windowFit.original != nil else { return }
            window.resizeIncrements = NSSize(width: 1, height: 1)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window else { return }
            presentation.enterFullScreen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window else { return }
            presentation.exitFullScreen()
        }
        .onChange(of: warning) { _, value in
            if (recorder.recording || obs.recording) && value != nil { NSApp.requestUserAttention(.informationalRequest) }
        }
        .onChange(of: recorder.notice) { _, value in
            if !value.isEmpty && !presentation.showsInspector { presentation.showInspector() }
        }
        .onChange(of: obs.message) { _, message in
            if presentation.visibleTools == .rail && message.hasPrefix("CSV write failed") {
                presentation.showInspector()
            }
        }
        .onChange(of: presentation.showsTools) { _, visible in
            if !visible {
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
                    if audioStage {
                        AudioStage(showTime: !presentation.showsInspector && !focus)
                    } else {
                        ReceiverWelcome(showAudio: !presentation.showsTools) {
                            externalTools = false
                            recorder.movie = false
                            presentation.toggleInspector()
                        }
                    }
                }
                if focus && recorder.recording {
                    RecordingStatus()
                        .padding(8)
                        .background(.regularMaterial, in: Capsule())
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { presentation.toggleControls() }
            .onExitCommand { if focus { presentation.toggleControls() } }
            .accessibilityAction(named: Text(focus ? loc("Show Controls") : loc("Hide Controls"))) {
                presentation.toggleControls()
            }
            if !focus { statusBar }
        }
    }

    // Warnings replace the readout in place. Never cover a frame or resize the
    // picture when the microphone gets quiet or the disk runs low.
    private var statusBar: some View {
        ZStack {
            if warning != nil || saveFailed {
                HStack(spacing: 8) {
                    if let warning {
                        statusWarning(warning)
                    } else {
                        statusWarning(loc("This iPad may need a pairing code again next time."))
                        Button { saveFailed = false } label: {
                            Label(loc("Dismiss Warning"), systemImage: "xmark").labelStyle(.iconOnly)
                                .frame(width: 28, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(loc("Dismiss Warning"))
                    }
                }
                .padding(.horizontal, 16)
            } else if hasPicture {
                Button { presentation.toggleDetails() } label: { StreamStatus() }
                    .buttonStyle(.plain)
                    .help(loc("Stream Details"))
                    .accessibilityHint(loc("Show stream details"))
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, minHeight: 36)
    }

    private func statusWarning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .fontWeight(.medium)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var recordHint: String {
        let sources = [recorder.hasMic ? loc("Microphone") : nil, recorder.includePad ? loc("iPad audio") : nil]
        return ([loc("iPad video")] + sources.compactMap { $0 }).joined(separator: " · ")
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        if case .available = updates.state, !hasPicture, !engine.active, !engine.testing,
           engine.pin.isEmpty, !obs.active, !recorder.active {
            ToolbarItem(placement: .primaryAction) {
                if case .available(let release) = updates.state, release.hasArchive, !updates.cameraEnabled,
                   updates.installation != .failed, updates.installation != .busy, updates.transfer == .idle {
                    InstallUpdateButton()
                } else {
                    SettingsLink { Text(loc("Update…")) }
                }
            }
        }
        if engine.testing {
            ToolbarItem(placement: .primaryAction) {
                SymbolButton(loc("Exit Test Card"), "xmark.circle", hint: "⇧⌘T") { engine.toggleTest() }
                    .disabled(recorder.usesMirror)
            }
        }
        if (recorder.recording || obs.active) && !presentation.showsInspector && !audioStage {
            ToolbarItem(placement: .status) { RecordingStatus() }
        }
        if !presentation.showsInspector {
            if recorder.recording {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        guard recorder.recording else { return }
                        recorder.stop()
                        presentation.showInspector()
                    } label: {
                        Label(loc("Stop and save"), systemImage: "stop.fill").labelStyle(.titleAndIcon)
                    }
                    .help(loc("Stop and save") + "  ⇧⌘S")
                }
            } else if canQuickRecord {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        guard canQuickRecord else { return }
                        recorder.start(fps: engine.options.fps)
                    } label: {
                        Label {
                            Text(loc("Record"))
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(.red)
                        }
                        .labelStyle(.titleAndIcon)
                    }
                    .help(recordHint)
                    .accessibilityLabel(loc("Start Recording"))
                    .accessibilityHint(recordHint)
                }
            } else if recorder.state == .starting || recorder.state == .saving {
                ToolbarItem(placement: .status) {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(recorder.state == .saving ? loc("Saving…") : loc("Preparing…"))
                }
            }
        }
        if hasPicture {
            ToolbarItemGroup(placement: .primaryAction) {
                tool(engine.muted ? loc("Unmute iPad Audio") : loc("Mute iPad Audio"),
                     engine.muted ? "speaker.slash.fill" : "speaker.wave.2", active: engine.muted, shortcut: "⇧⌘M") { engine.muted.toggle() }
                if presentation.pinned {
                    tool(loc("Always on Top"), "pin.fill", active: true, shortcut: "⇧⌘P") { presentation.pinned = false }
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            CameraButton(camera: engine.camera, showingCamera: $presentation.showingCamera, hasPicture: hasPicture)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            tool(loc("Stream Details"), "info.circle", active: presentation.details, shortcut: "⌘I") { presentation.toggleDetails() }
                .popover(isPresented: $presentation.details) { StreamDetails() }
            tool(presentation.showsTools ? loc("Hide Recording Tools") : loc("Show Recording Tools"),
                 "sidebar.right", active: presentation.showsTools, shortcut: "⇧⌘R") {
                    presentation.toggleInspector()
                }
        }
    }

    private func tool(_ title: String, _ symbol: String, active: Bool = false, shortcut: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        .help(title + "  " + shortcut)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private extension View {
    @ViewBuilder func autoHideFullScreenToolbar() -> some View {
        // Set this before entry to prevent the unified toolbar from obscuring video.
        if #available(macOS 15, *) {
            windowToolbarFullScreenVisibility(.onHover)
        } else {
            self
        }
    }
}
