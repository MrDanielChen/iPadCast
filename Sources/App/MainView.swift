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
                                         timer: MarkerTimer, markerTools: Bool) -> Bool {
        guard !hidesControls, !showsInspector, !markerTools, !timer.active, !recorder.active, recorder.movie,
              !engine.testing, engine.canSharePicture, !engine.metrics.stale else { return false }
        return recorder.micAvailable && (recorder.hasMic || recorder.includePad)
    }
}

struct MainView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var recorder: LocalRecorder
    @EnvironmentObject var timer: MarkerTimer
    @EnvironmentObject var loc: Language
    @EnvironmentObject var updates: UpdateChecker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var presentation: MirrorPresentation
    @State private var windowFit = WindowFit()
    @State private var saveFailed = false
    @State private var markerTools = false

    private var focus: Bool { presentation.hidesControls }
    private var fullscreen: Bool { presentation.fullScreen }
    private var hasPicture: Bool { engine.metrics.frames > 0 }
    private var fitPicture: Bool { focus && hasPicture }
    private var audioStage: Bool {
        !hasPicture && engine.pin.isEmpty &&
            (recorder.checking == .microphone || (!recorder.movie && recorder.recording))
    }
    private var canQuickRecord: Bool {
        presentation.offersVideoRecording(engine: engine, recorder: recorder, timer: timer, markerTools: markerTools)
    }

    private var warning: String? {
        if recorder.state == .recording {
            if (recorder.freeGB ?? 100) < 5 { return loc("Less than 5 GB left on the recording drive") }
            if let sound = recorder.liveAlerts.first?.title(loc, live: true), !presentation.showsInspector { return sound }
            if recorder.movie && engine.metrics.stale { return loc("No new frames for 6 seconds") }
        }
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
            // A sliver of the welcome instructions is unreadable behind a
            // narrow inspector. Keep the live surface mounted throughout.
            let compactIdle = layout.overlaysPicture && !hasPicture
            let covered = presentation.showsInspector && compactIdle
            ZStack(alignment: compactIdle ? .center : .trailing) {
                picture
                    .background {
                        // Never put a blur or vibrancy view behind the video layer.
                        if fitPicture { Color.black.ignoresSafeArea() }
                        else { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
                    }
                    .padding(.trailing, presentation.showsTools ? layout.pictureInset(hasPicture: hasPicture) : 0)
                    .opacity(covered ? 0 : 1)
                    .disabled(covered)
                    .accessibilityHidden(covered)
                if covered {
                    Color(nsColor: .windowBackgroundColor)
                        .contentShape(Rectangle())
                        .onTapGesture { presentation.toggleInspector() }
                        .accessibilityHidden(true)
                }
                // Keep the panel surface and video mounted across toggles.
                // RecordingView owns just the currently visible controls.
                let visible = presentation.showsTools
                RecordingView(markerTools: $markerTools, visible: visible,
                              folded: folded, toggleFold: { presentation.toggleRail() },
                              finishedEditing: {
                                  presentation.finishedEditing(in: layout, hasPicture: hasPicture)
                              }) {
                    if presentation.showsTools { presentation.toggleInspector() }
                }
                .frame(width: layout.editorWidth)
                .frame(width: layout.inspectorWidth, alignment: .trailing)
                .padding(.horizontal, layout.overlaysPicture ? 0 : MirrorLayout.inset)
                .padding(.vertical, compactIdle ? 0 : MirrorLayout.inset)
                .recordingPanel(visible: visible && folded, docked: !compactIdle)
                .padding(.vertical, compactIdle ? MirrorLayout.inset : 0)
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
            SidebarWindowGround(enabled: presentation.showsTools && !fullscreen)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .navigationTitle(engine.testing ? loc("Test Card") : loc("Screen Mirroring"))
        .navigationSubtitle(subtitle)
        .toolbar { tools }
        .sheet(isPresented: $presentation.showingCamera) { CameraView(camera: engine.camera) }
        .toolbarBackground(presentation.showsTools ? .visible : .hidden, for: .windowToolbar)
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
                          keepSources: recorder.keepSources, external: markerTools, inspector: presentation.wantsInspector,
                          folded: presentation.folded)
                .save(for: targetBuild)
        }
        .onAppear {
            guard let session = UpdateSession.consume(), !recorder.active, !timer.active else { return }
            recorder.movie = session.movie
            recorder.movieSound = session.movieSound
            recorder.waveSound = session.waveSound
            recorder.keepSources = session.keepSources
            markerTools = session.external
            if session.inspector {
                presentation.showInspector()
                if session.folded == true { presentation.toggleRail() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pairingSaveFailed)) { _ in saveFailed = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window else { return }
            // AppKit can hide a focused toolbar item before didEnter. Give
            // the stable window responder the focus before it walks its key
            // views. This also covers the green button and AX entry paths.
            window.releaseMirrorFocus()
            if windowFit.original != nil { window.resizeIncrements = NSSize(width: 1, height: 1) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window else { return }
            window.releaseMirrorFocus()
            presentation.enterFullScreen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { event in
            guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window else { return }
            presentation.exitFullScreen()
        }
        .onChange(of: warning ?? recorder.liveAlerts.first?.title(loc, live: true)) { _, value in
            if recorder.recording && value != nil { NSApp.requestUserAttention(.informationalRequest) }
        }
        .onChange(of: recorder.notice) { _, value in
            if !value.isEmpty && !presentation.showsInspector { presentation.showInspector() }
        }
        .onChange(of: timer.writeFailed) { _, failed in
            if failed && !presentation.showsInspector {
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
                            markerTools = false
                            recorder.movie = false
                            presentation.toggleInspector()
                        }
                    }
                }
                if focus && recorder.recording {
                    RecordingStatus()
                        .padding(8)
                        .background { LiquidBackdrop(shape: Capsule()) }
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

    @ViewBuilder private var recordingAction: some View {
        if recorder.recording {
            Button {
                guard recorder.recording else { return }
                recorder.stop()
                presentation.showInspector()
            } label: {
                Label(loc("Stop and save"), systemImage: "stop.fill")
                    .labelStyle(.iconOnly).foregroundStyle(.red)
            }
            .accessibilityLabel(loc("Stop and save"))
            .help(loc("Stop and save") + "  ⇧⌘S")
        } else if canQuickRecord {
            Button {
                guard canQuickRecord else { return }
                guard recorder.configured else {
                    presentation.showInspector()
                    return
                }
                recorder.start(fps: engine.options.fps)
            } label: {
                Label {
                    Text(loc("Record"))
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(.red)
                }
                .labelStyle(.titleAndIcon)
            }
            .help(recorder.configured ? recordHint : loc("Recording defaults"))
            .accessibilityLabel(recorder.configured ? loc("Start Recording") : loc("Recording defaults"))
            .accessibilityHint(recordHint)
        } else if recorder.state == .starting || recorder.state == .saving {
            ProgressView().controlSize(.small)
                .accessibilityLabel(recorder.state == .saving ? loc("Saving…") : loc("Preparing…"))
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        if case .available = updates.state, !hasPicture, !engine.active, !engine.testing,
           engine.pin.isEmpty, !timer.active, !recorder.active {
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
        if (recorder.recording || timer.active) && !presentation.showsInspector && !audioStage {
            ToolbarItem(placement: .status) { RecordingStatus() }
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
        ToolbarItemGroup(placement: .primaryAction) {
            if !presentation.showsInspector { recordingAction }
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

extension NSWindow {
    @MainActor func releaseMirrorFocus() {
        guard attachedSheet == nil, firstResponder !== self else { return }
        makeFirstResponder(nil)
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
