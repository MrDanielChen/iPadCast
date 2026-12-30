import SwiftUI

extension Notification.Name { static let pairingSaveFailed = Notification.Name("PairingSaveFailed") }

extension Scene {
    func mirrorWindowStyle() -> some Scene {
        defaultSize(width: 1060, height: 698)
            .windowToolbarStyle(.unified(showsTitle: false))
            .windowResizability(.contentMinSize)
    }
}

extension MirrorPresentation {
    /// The folded record button is a transport action, independent of
    /// the last inspector tab. An active timer still owns the transport.
    @MainActor func offersRecording(engine: Engine, recorder: LocalRecorder, timer: MarkerTimer) -> Bool {
        visibleTools == .rail && !timer.active && !recorder.active && recorder.startIssue(for: engine) == nil
    }
}

struct MainView: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var recorder: LocalRecorder
    @EnvironmentObject var timer: MarkerTimer
    @EnvironmentObject var loc: Language
    @EnvironmentObject var updates: UpdateChecker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Binding var presentation: MirrorPresentation
    // A scene command can commit the native toolbar and window contents
    // without animating either. Drive the panel and picture locally instead.
    @State private var displayedFold: Bool
    init(presentation: Binding<MirrorPresentation>) {
        _presentation = presentation
        _displayedFold = State(initialValue: presentation.wrappedValue.folded)
    }

    @State private var windowFit = WindowFit()
    @State private var statusEdge = MirrorLayout(width: 1060).statusEdge
    // The unified toolbar starts after the native lights and item insets.
    // Give its host a stable width. Resizing the toolbar item itself lags
    // one layout pass behind the sidebar when crossing the compact boundary.
    private static let toolbarLeading: CGFloat = 96
    @State private var saveFailed = false
    @State private var markerTools = false
    @State private var closingDetails = false

    private var live: Bool { recorder.recording || timer.active }
    private var focus: Bool { presentation.hidesControls }
    private var fullscreen: Bool { presentation.fullScreen }
    private var hasPicture: Bool { engine.metrics.frames > 0 }
    private var canvas: Color {
        guard hasPicture else { return Color(nsColor: .windowBackgroundColor) }
        return scheme == .light ? .white : Color(nsColor: .textBackgroundColor)
    }
    private var fitPicture: Bool { focus && hasPicture }
    private var audioStage: Bool {
        !hasPicture && engine.pin.isEmpty &&
            (recorder.checking == .microphone || (!recorder.movie && recorder.recording))
    }
    private var canQuickRecord: Bool {
        presentation.offersRecording(engine: engine, recorder: recorder, timer: timer)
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
        if engine.status == .paused { return loc("Paused") }
        if engine.active { return link.wifi ? loc("Mirroring over Wi-Fi") : loc("Mirroring over USB") }
        return link.wifi ? loc("Ready on Wi-Fi") : loc("Ready on USB")
    }

    private func mirrorWindow(_ event: Notification) -> NSWindow? {
        guard let window = event.object as? NSWindow, window === engine.mirror.surface?.window else { return nil }
        return window
    }

    var body: some View {
        GeometryReader { geometry in
            let folded = displayedFold
            let layout = MirrorLayout(width: geometry.size.width, folded: folded)
            // A sliver of the welcome instructions is unreadable behind a
            // narrow inspector. Keep the live surface mounted throughout.
            let margin = layout.pictureMargin(hasPicture: hasPicture, fullscreen: fullscreen, focus: focus)
            let inset = MirrorLayout.panelInset
            let trim = layout.overlaysPicture ? inset : 0
            let compactIdle = layout.overlaysPicture && !hasPicture
            let covered = presentation.showsTools && compactIdle
            ZStack(alignment: .leading) {
                picture
                    .padding([.top, .bottom, .trailing], margin)
                    .padding(.leading, presentation.showsTools ? layout.pictureInset(hasPicture: hasPicture) : 0)
                    .opacity(covered ? 0 : 1)
                    .disabled(covered)
                    .accessibilityHidden(covered)
                if covered {
                    Color(nsColor: .windowBackgroundColor)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if recorder.checking == nil && recorder.listening == nil { presentation.collapseInspector() }
                        }
                        .accessibilityHidden(true)
                }
                // Keep the panel surface and video mounted across toggles.
                // RecordingView owns just the currently visible controls.
                let visible = presentation.showsTools
                RecordingView(markerTools: $markerTools, visible: visible,
                              folded: folded, detailsOpen: presentation.details || closingDetails,
                              toggleFold: { presentation.toggleInspector() },
                              finishedEditing: {
                                  presentation.finishedEditing(in: layout, hasPicture: hasPicture)
                              }, editorWidth: layout.editorContentWidth) {
                    if fullscreen {
                        // The system hides the toolbar when the pointer leaves it.
                        RecordingStatus(prominent: true)
                    } else {
                        streamActions(vertical: false).labelStyle(.iconOnly).buttonStyle(MirrorToolStyle())
                    }
                } rail: { mode in
                    RecordingRail(mode: mode, expand: { presentation.showInspector() }) {
                        windowStatus(vertical: true)
                    } record: {
                        recordingAction
                    } stream: {
                        streamActions(vertical: true)
                    }
                    .font(.system(size: 15))
                    .labelStyle(.iconOnly)
                    .buttonStyle(MirrorToolStyle())
                }
                .frame(width: layout.inspectorWidth - trim, alignment: .leading)
                .padding(.horizontal, layout.overlaysPicture ? 0 : MirrorLayout.innerInset)
                .padding(.top, folded ? 4 : 44)
                .padding(.bottom, 4)
                .recordingPanel(visible: visible && folded, rail: folded)
                .padding(.leading, layout.panelLeading)
                .padding(.vertical, inset)
                .padding(.top, folded ? MirrorLayout.railTop - inset : 0)
                .offset(x: visible || reduceMotion ? 0 : -layout.inspectorWidth - layout.panelLeading - 2 * MirrorLayout.innerInset)
                .opacity(visible ? 1 : 0)
                .disabled(!visible)
                .allowsHitTesting(visible)
                .accessibilityHidden(!visible)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .background(canvas)
            .onChange(of: layout.statusEdge, initial: true) { _, edge in statusEdge = edge }
            .onChange(of: presentation.folded) { _, target in
                DispatchQueue.main.async {
                    guard presentation.folded == target, displayedFold != target else { return }
                    let motion: Animation? = reduceMotion || focus ? nil : .spring(duration: 0.27, bounce: 0)
                    withAnimation(motion) { displayedFold = target }
                }
            }
            .onChange(of: presentation.showsInspector && layout.compactEditor && !engine.pin.isEmpty,
                      initial: true) { _, needsCode in
                if needsCode { presentation.collapseInspector() }
            }
        }
        .modifier(MirrorOutline(fullScreen: fullscreen))
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: fitPicture ? 96 : MirrorLayout.minimumWidth, minHeight: fitPicture ? 96 : 390)
        .background {
            SidebarWindowGround(enabled: !fullscreen)
                .allowsHitTesting(false).accessibilityHidden(true)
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
                          keepSources: recorder.keepSources, external: markerTools, inspector: true,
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
            // Older sessions could hide the panel completely. Restore those
            // sessions into the compact column, preserving explicit expansion.
            if session.inspector && session.folded != true { presentation.showInspector() }
            else { presentation.collapseInspector() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pairingSaveFailed)) { _ in saveFailed = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { event in
            guard let window = mirrorWindow(event) else { return }
            // AppKit can hide a focused toolbar item before didEnter. Give
            // the stable window responder the focus before it walks its key
            // views. This also covers the green button and AX entry paths.
            window.releaseMirrorFocus()
            if windowFit.original != nil { window.resizeIncrements = NSSize(width: 1, height: 1) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { event in
            guard let window = mirrorWindow(event) else { return }
            window.releaseMirrorFocus()
            presentation.enterFullScreen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { event in
            guard mirrorWindow(event) != nil else { return }
            presentation.exitFullScreen()
        }
        .onChange(of: warning ?? recorder.liveAlerts.first?.title(loc, live: true)) { _, value in
            if recorder.recording && value != nil { NSApp.requestUserAttention(.informationalRequest) }
        }
        .onChange(of: recorder.markerWriteFailed) { _, failed in
            if failed && !presentation.showsInspector { presentation.showInspector() }
        }
        .onChange(of: recorder.notice) { _, value in
            if !value.isEmpty && !presentation.showsInspector { presentation.showInspector() }
        }
        .onChange(of: timer.writeFailed) { _, failed in
            if failed && !presentation.showsInspector {
                presentation.showInspector()
            }
        }
        .onChange(of: presentation.showsInspector) { _, visible in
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
        ZStack {
            MirrorSurface(mirror: engine.mirror)
                .accessibilityLabel(loc("iPad display"))
                .accessibilityHidden(!hasPicture)
                .opacity(hasPicture ? 1 : 0)
            if !hasPicture {
                if audioStage {
                    AudioStage(showTime: !presentation.showsInspector && !focus)
                } else {
                    ReceiverWelcome(showAudio: !presentation.showsInspector) {
                        markerTools = false
                        recorder.movie = false
                        presentation.showInspector()
                    }
                }
            }
            if live && focus {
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

    }

    private var sourceTitle: String {
        if engine.testing { return loc("Test Card") }
        return subtitle.isEmpty ? loc("Screen Mirroring") : subtitle
    }

    private var statusWarning: String? {
        if let warning { return warning }
        if saveFailed { return loc("This iPad may need a pairing code again next time.") }
        let audio = engine.audio.status
        if hasPicture && ["Unsupported audio", "Audio decode error", "Audio output unavailable"].contains(audio) {
            return loc(audio)
        }
        if hasPicture && !live && engine.metrics.drops > 0 {
            return loc("Dropped") + " \(engine.metrics.drops)"
        }
        return nil
    }

    private var statusValue: String {
        [sourceTitle, statusWarning].compactMap { $0 }.joined(separator: ", ")
    }

    private func windowStatus(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            Button { presentation.toggleDetails() } label: {
                Label {
                    Text(loc("Stream Details"))
                } icon: {
                    HStack(spacing: 5) {
                        StreamStatus()
                        if let statusWarning {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange).help(statusWarning)
                        }
                    }
                }
                .labelStyle(.iconOnly)
                .padding(.horizontal, vertical ? 1 : 5)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .help([sourceTitle, statusWarning, loc("Stream Details") + "  ⌘I"].compactMap { $0 }.joined(separator: "\n"))
            .accessibilityLabel(loc("Stream Details"))
            .accessibilityValue(statusValue)
            .popover(isPresented: $presentation.details) {
                StreamDetails(warning: statusWarning)
                    .onExitCommand { presentation.details = false }
            }
            .onChange(of: presentation.details) { _, shown in
                guard !shown else { return }
                // Leave Escape with the popover for the entire key event.
                closingDetails = true
                DispatchQueue.main.async { closingDetails = false }
            }
            if live && (vertical || !fullscreen) && (!audioStage || !vertical) {
                RecordingStatus(prominent: !vertical, compact: vertical)
                    .fixedSize(horizontal: !vertical, vertical: true)
                    .padding(.trailing, vertical ? 0 : 6)
            }
            if saveFailed && warning == nil {
                SymbolButton(loc("Dismiss Warning"), "xmark") { saveFailed = false }
            }
        }
    }

    private var recordHint: String {
        let sources = [recorder.hasMic ? loc("Microphone") : nil, recorder.includePad ? loc("iPad audio") : nil]
        let picture = recorder.movie ? [engine.testing ? loc("Test Card") : loc("iPad video")] : []
        return (picture + sources.compactMap { $0 }).joined(separator: " · ")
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
        } else if recorder.active {
            ProgressView().controlSize(.small)
                .frame(width: RecordingColumn.railButton, height: RecordingColumn.railButton)
                .accessibilityLabel(recorder.state == .saving ? loc("Saving…") : loc("Preparing…"))
        } else {
            let title = recorder.movie ? loc("Start Recording") : loc("Start Audio Recording")
            let issue = recorder.startIssue(for: engine)
            let hint = issue.map { loc($0) } ?? recordHint
            Button {
                guard canQuickRecord else { return }
                markerTools = false
                recorder.start(fps: engine.options.fps)
            } label: {
                Image(systemName: "record.circle")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(issue == nil ? Color.red : Color.secondary)
                    .frame(width: RecordingColumn.railButton, height: RecordingColumn.railButton)
                    .contentShape(Circle())
            }
            .disabled(issue != nil || timer.active)
            .accessibilityLabel(title)
            .accessibilityHint(hint)
            .help(title + "\n" + hint)
        }
    }

    private func streamActions(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: live ? 12 : 0))
        return layout {
            if engine.testing && !recorder.usesMirror {
                SymbolButton(loc("Exit Test Card"), "xmark.circle", hint: "⇧⌘T") { engine.toggleTest() }
            }
            if hasPicture {
                tool(engine.muted ? loc("Unmute iPad Audio") : loc("Mute iPad Audio"),
                     engine.muted ? "speaker.slash.fill" : "speaker.wave.2",
                     active: engine.muted, shortcut: "⇧⌘M") { engine.muted.toggle() }
                if presentation.pinned && (!engine.testing || live) {
                    tool(loc("Always on Top"), "pin.fill", active: true, shortcut: "⇧⌘P") { presentation.pinned = false }
                }
            }
            CameraButton(camera: engine.camera, showingCamera: $presentation.showingCamera, hasPicture: hasPicture)
        }
    }

    private var mirrorToolbar: some View {
        HStack(spacing: 7) {
            windowStatus(vertical: false)
                .padding(.horizontal, 5)
            if (!live || fullscreen) &&
                (hasPicture || engine.testing || engine.camera.state.sharing || engine.camera.failure != nil) {
                streamActions(vertical: false)
                    .labelStyle(.iconOnly)
                    .padding(.horizontal, 5)
            }
        }
        .frame(height: 36)
        .buttonStyle(MirrorToolStyle())
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(loc("Screen Mirroring"))
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        // Never move an AppKit toolbar group across the video. In compact
        // mode the same actions live vertically inside the left column.
        ToolbarItem(placement: .navigation) {
            if presentation.showsInspector {
                mirrorToolbar
                    // Allow the panel edge to reach the toolbar before
                    // revealing its actions. A direct transition here can
                    // leave two copies over the picture during the first frames.
                    .opacity(displayedFold ? 0 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.11).delay(0.12),
                               value: displayedFold)
                    .padding(.trailing, MirrorLayout.maximumEditorWidth - statusEdge)
                    .frame(width: MirrorLayout.maximumEditorWidth - Self.toolbarLeading, alignment: .trailing)
            } else {
                Color.clear.frame(width: 1, height: 32)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .standaloneMirrorItem()
        if case .available = updates.state, !hasPicture, !engine.active, !engine.testing,
           engine.pin.isEmpty, !timer.active, !recorder.active {
            ToolbarItem(placement: .navigation) {
                if updates.standardRelease != nil,
                   updates.installation != .failed, updates.installation != .busy, updates.transfer == .idle {
                    InstallUpdateButton()
                } else {
                    SettingsLink { Text(loc("Update…")) }
                }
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

private extension ToolbarContent {
    // The expanded sidebar already supplies the entire toolbar background.
    @ToolbarContentBuilder
    func standaloneMirrorItem() -> some ToolbarContent {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
