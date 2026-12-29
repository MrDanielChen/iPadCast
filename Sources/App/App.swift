import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var markerKeys: Any?
    var engine: Engine?
    var recorder: LocalRecorder?
    var updates: UpdateChecker?
    var idleForUpdate: (() -> Bool)?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if updates?.installation == .restarting, idleForUpdate?() != true {
            updates?.installation = .busy
            return .terminateCancel
        }
        if recorder?.finishForQuit({ sender.reply(toApplicationShouldTerminate: true) }) == true {
            return .terminateLater
        }
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        if let markerKeys { NSEvent.removeMonitor(markerKeys) }
        engine?.shutdown()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        // SwiftUI can still have a disabled menu item on the first key
        // after Resume. Only claim the mirror's own live marker shortcuts.
        markerKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let recorder = self?.recorder, recorder.canMark,
                  let window = self?.engine?.mirror.surface?.window, window.isKeyWindow,
                  (event.window ?? NSApp.keyWindow) === window, window.attachedSheet == nil,
                  NSApp.modalWindow == nil,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == [.command, .option],
                  recorder.markShortcut(event.charactersIgnoringModifiers, at: event.timestamp)
            else { return event }
            return nil
        }
    }
}

@main
struct IPadCastApp: App {
    private static let repository = URL(string: "https://github.com/MrDanielChen/iPadCast")!
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var engine: Engine
    @StateObject private var recorder: LocalRecorder
    @StateObject private var timer = MarkerTimer()
    @StateObject private var loc = Language()
    @StateObject private var updates = UpdateChecker(cameraEnabled: VirtualCamera.identifier != nil)
    @State private var presentation = MirrorPresentation()
    @State private var settingsVisible = false

    init() {
        let feed = RecordingFeed()
        _engine = StateObject(wrappedValue: Engine(feed: feed))
        _recorder = StateObject(wrappedValue: LocalRecorder(feed: feed))
    }

    private var canMark: Bool { recorder.canMark || (!recorder.active && timer.active && !timer.paused) }

    private func mark(_ kind: OBSMarkKind) {
        if recorder.canMark { recorder.mark(kind) }
        else if !recorder.active { timer.mark(kind) }
    }

    private func exportRecordingLog() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "iPadCast-Diagnostics.txt"
        panel.canCreateDirectories = true
        panel.prompt = loc("Export")
        panel.message = loc("The log contains no audio, video, or personal file paths. iPadCast saves it only where you choose.")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let report = RecordingDiagnostics.report()
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try report.write(to: url, atomically: true, encoding: .utf8)
                }.value
            } catch {
                let alert = NSAlert()
                alert.messageText = loc("Couldn’t save the diagnostic log.")
                alert.informativeText = loc("Check the available space or choose another folder.")
                alert.addButton(withTitle: loc("Close"))
                alert.runModal()
            }
        }
    }

    var body: some Scene {
        Window("iPadCast", id: "mirror") {
            MainView(presentation: $presentation)
                .environmentObject(engine).environmentObject(timer).environmentObject(loc)
                .environmentObject(updates).environmentObject(recorder)
                .environment(\.locale, loc.locale)
                .disabled(updates.installation == .restarting)
                .onAppear {
                    delegate.engine = engine
                    delegate.recorder = recorder
                    if updates.installHandler == nil {
                        let idle = { [engine, recorder, timer, weak updates] in
                            updates?.editingSettings == false &&
                            !recorder.active && !recorder.verifying && !recorder.rendering && recorder.listening == nil &&
                            !timer.active && !engine.active && !engine.testing &&
                            engine.pin.isEmpty && !engine.camera.state.sharing
                        }
                        delegate.updates = updates
                        delegate.idleForUpdate = idle
                        let installer = SparkleUpdate(updates: updates, canRestart: idle)
                        updates.installHandler = installer.start
                    }
                    engine.launch()
                }
                // Don't let a pinned mirror cover its own Settings window.
                .onChange(of: presentation.pinned && !settingsVisible) { _, pin in
                    engine.mirror.surface?.window?.level = pin ? .floating : .normal
                }
                .task {
                    if updates.state == .idle { await updates.check() }
                }
        }
        .mirrorWindowStyle()
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdates(title: loc("Check for Updates…"), updates: updates)
            }
            CommandGroup(after: .toolbar) {
                Button(presentation.hidesControls ? loc("Show Controls") : loc("Hide Controls")) {
                    presentation.toggleControls()
                }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button(loc("Stream Details")) { presentation.toggleDetails() }.keyboardShortcut("i")
                Button(presentation.showsInspector ? loc("Collapse Recording Tools") : loc("Expand Recording Tools")) {
                    presentation.toggleInspector()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(presentation.showsInspector && (recorder.checking != nil || recorder.listening != nil))
                Toggle(loc("Always on Top"), isOn: $presentation.pinned)
                    .keyboardShortcut("p", modifiers: [.command, .shift])
            }
            CommandMenu(loc("Mirror")) {
                CameraMenu(camera: engine.camera, loc: loc, showingCamera: $presentation.showingCamera)
                Divider()
                Button(engine.enabled ? loc("Turn Receiver Off") : loc("Start Receiver")) { engine.toggle() }
                    .disabled(!engine.videoAvailable || engine.testing || recorder.usesMirror)
                Button(loc("Restart Receiver")) { engine.restart() }.disabled(!engine.enabled || engine.testing || recorder.usesMirror)
                Divider()
                Button(engine.testing ? loc("Exit Test Card") : loc("Show Test Card")) { engine.toggleTest() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(recorder.usesMirror || (!engine.testing && !engine.canShowTestCard))
                Button(engine.muted ? loc("Unmute iPad Audio") : loc("Mute iPad Audio")) { engine.muted.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button(presentation.fullScreen ? loc("Exit Full Screen") : loc("Enter Full Screen")) {
                    guard let window = engine.mirror.surface?.window else { return }
                    window.releaseMirrorFocus()
                    window.toggleFullScreen(nil)
                }.keyboardShortcut("f", modifiers: [.command, .control])
            }
            CommandMenu(loc("Recording")) {
                if recorder.recording {
                    Button(recorder.paused ? loc("Resume") : loc("Pause")) { recorder.togglePause() }
                        .keyboardShortcut("p", modifiers: [.command, .option])
                        .disabled(recorder.state == .pausing)
                    Button(loc("Stop and save")) {
                        recorder.stop()
                        presentation.showInspector()
                    }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    Divider()
                }
                Button(loc("Mark Example")) { mark(.example) }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                    .disabled(!canMark)
                Button(loc("Mark Retake")) { mark(.retake) }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                    .disabled(!canMark)
                Button(loc("Mark Slip")) { mark(.mistake) }
                    .keyboardShortcut("3", modifiers: [.command, .option])
                    .disabled(!canMark)
            }
            CommandGroup(replacing: .help) {
                Button(loc("Export Recording Diagnostic Log…")) { exportRecordingLog() }
                Divider()
                Button(loc("Star iPadCast on GitHub")) { NSWorkspace.shared.open(Self.repository) }
                Button(loc("View or Report Issues on GitHub")) {
                    NSWorkspace.shared.open(Self.repository.appendingPathComponent("issues"))
                }
            }
        }

        // The native scene also supplies the app menu item and Command-comma.
        Settings {
            Preferences(options: engine.options)
                .environmentObject(recorder).environmentObject(timer)
                .environmentObject(engine).environmentObject(loc).environmentObject(updates)
                .environment(\.locale, loc.locale)
                .disabled(updates.installation == .restarting)
                .onAppear { settingsVisible = true }
                .onDisappear { settingsVisible = false }
        }
        .windowResizability(.contentSize)
    }
}

private struct CheckForUpdates: View {
    @Environment(\.openSettings) private var openSettings
    let title: String
    let updates: UpdateChecker

    var body: some View {
        Button(title) {
            openSettings()
            Task { await updates.check() }
        }
    }
}
