import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var engine: Engine?
    var recorder: LocalRecorder?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if recorder?.finishForQuit({ sender.reply(toApplicationShouldTerminate: true) }) == true {
            return .terminateLater
        }
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { engine?.shutdown() }
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }
}

@main
struct IPadCastApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var engine: Engine
    @StateObject private var recorder: LocalRecorder
    @StateObject private var obs = OBSController()
    @StateObject private var loc = Language()
    @StateObject private var updates = UpdateChecker()
    @State private var controls = false
    @State private var settings = false
    @State private var focus = false
    @State private var pinned = false

    init() {
        let feed = RecordingFeed()
        _engine = StateObject(wrappedValue: Engine(feed: feed))
        _recorder = StateObject(wrappedValue: LocalRecorder(feed: feed))
    }

    private var canMark: Bool { recorder.state == .recording || (obs.active && !obs.paused) }

    private func mark(_ kind: OBSMarkKind) {
        if recorder.recording { recorder.mark(kind) }
        else { obs.mark(kind) }
    }

    var body: some Scene {
        Window("iPadCast", id: "mirror") {
            MainView(controls: $controls, settings: $settings, focus: $focus, pinned: $pinned)
                .environmentObject(engine).environmentObject(obs).environmentObject(loc)
                .environmentObject(updates).environmentObject(recorder)
                .environment(\.locale, loc.locale)
                .onAppear {
                    delegate.engine = engine
                    delegate.recorder = recorder
                    engine.launch()
                }
                .task {
                    if updates.state == .idle { await updates.check() }
                }
        }
        .defaultSize(width: 1060, height: 698)
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(loc("Check for Updates…")) {
                    settings = true
                    Task { await updates.check() }
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button(loc("Settings…")) { settings = true }.keyboardShortcut(",")
            }
            CommandMenu(loc("Mirror")) {
                Button(engine.enabled ? loc("Turn receiver off") : loc("Start receiver")) { engine.toggle() }
                    .disabled(recorder.usesMirror)
                Button(loc("Restart receiver")) { engine.restart() }
                    .disabled(!engine.enabled || engine.testing || recorder.usesMirror)
                Divider()
                Button(engine.testing ? loc("Exit test card") : loc("Show test card")) { engine.toggleTest() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(engine.active || obs.recording || recorder.usesMirror)
                Button(engine.muted ? loc("Unmute") : loc("Mute")) { engine.muted.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Toggle(loc("Always on top"), isOn: $pinned).keyboardShortcut("p", modifiers: [.command, .shift])
                Toggle(loc("Hide controls"), isOn: $focus).keyboardShortcut("h", modifiers: [.command, .shift])
                Button(loc("Full screen")) { NSApp.mainWindow?.toggleFullScreen(nil) }
                    .keyboardShortcut("f", modifiers: [.command, .control])
            }
            CommandMenu(loc("Recording")) {
                Button(loc("Recording tools")) { controls.toggle(); focus = false }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                if recorder.recording {
                    Button(recorder.paused ? loc("Resume") : loc("Pause")) { recorder.togglePause() }
                        .keyboardShortcut("p", modifiers: [.command, .option])
                        .disabled(recorder.state == .pausing)
                    Button(loc("Stop and save")) { recorder.stop(); controls = true; focus = false }
                        .keyboardShortcut("s", modifiers: [.command, .shift])
                }
                Divider()
                Button(loc("Example")) { mark(.example) }.keyboardShortcut("1", modifiers: [.command, .option])
                    .disabled(!canMark)
                Button(loc("Retake")) { mark(.retake) }.keyboardShortcut("2", modifiers: [.command, .option])
                    .disabled(!canMark)
                Button(loc("Slip")) { mark(.mistake) }.keyboardShortcut("3", modifiers: [.command, .option])
                    .disabled(!canMark)
            }
        }
    }
}
