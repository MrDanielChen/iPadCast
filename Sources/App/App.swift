import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var engine: Engine?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { engine?.shutdown() }
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }
}

@main
struct IPadCastApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var engine = Engine()
    @StateObject private var obs = OBSController()
    @StateObject private var loc = Language()
    @StateObject private var updates = UpdateChecker()
    @State private var presentation = MirrorPresentation()
    @State private var settingsVisible = false

    var body: some Scene {
        Window("iPadCast", id: "mirror") {
            MainView(presentation: $presentation)
                .environmentObject(engine).environmentObject(obs).environmentObject(loc)
                .environmentObject(updates)
                .environment(\.locale, loc.locale)
                .onAppear {
                    delegate.engine = engine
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
        .defaultSize(width: 1060, height: 698)
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdates(title: loc("Check for Updates…"), updates: updates)
            }
            CommandGroup(replacing: .appSettings) {
                SettingsLink { Text(loc("Settings…")) }.keyboardShortcut(",")
            }
            CommandGroup(after: .toolbar) {
                Button(presentation.hidesControls ? loc("Show Controls") : loc("Hide Controls")) {
                    presentation.toggleControls()
                }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button(loc("Stream Details")) { presentation.toggleDetails() }.keyboardShortcut("i")
                Button(presentation.showsInspector ? loc("Hide Recording Tools") : loc("Show Recording Tools")) {
                    presentation.toggleInspector()
                }.keyboardShortcut("r", modifiers: [.command, .shift])
                Toggle(loc("Always on Top"), isOn: $presentation.pinned)
                    .keyboardShortcut("p", modifiers: [.command, .shift])
            }
            CommandMenu(loc("Mirror")) {
                Button(engine.enabled ? loc("Turn Receiver Off") : loc("Start Receiver")) { engine.toggle() }
                    .disabled(!engine.videoAvailable || engine.testing)
                Button(loc("Restart Receiver")) { engine.restart() }.disabled(!engine.enabled || engine.testing)
                Divider()
                Button(engine.testing ? loc("Exit Test Card") : loc("Show Test Card")) { engine.toggleTest() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(!engine.testing && (!engine.canShowTestCard || obs.recording))
                Button(engine.muted ? loc("Unmute iPad Audio") : loc("Mute iPad Audio")) { engine.muted.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button(presentation.fullScreen ? loc("Exit Full Screen") : loc("Enter Full Screen")) {
                    engine.mirror.surface?.window?.toggleFullScreen(nil)
                }.keyboardShortcut("f", modifiers: [.command, .control])
            }
            CommandMenu(loc("Recording")) {
                Button(loc("Mark Example")) { obs.mark(.example) }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                    .disabled(!obs.active || obs.paused)
                Button(loc("Mark Retake")) { obs.mark(.retake) }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                    .disabled(!obs.active || obs.paused)
                Button(loc("Mark Slip")) { obs.mark(.mistake) }
                    .keyboardShortcut("3", modifiers: [.command, .option])
                    .disabled(!obs.active || obs.paused)
            }
        }

        Settings {
            Preferences(options: engine.options)
                .environmentObject(engine).environmentObject(loc).environmentObject(updates)
                .environment(\.locale, loc.locale)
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
