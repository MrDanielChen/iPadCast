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
    @StateObject private var updates = UpdateChecker(cameraEnabled: VirtualCamera.identifier != nil)
    @State private var showingCamera = false
    @State private var controls = false
    @State private var settings = false
    @State private var focus = false
    @State private var pinned = false

    var body: some Scene {
        Window("iPadCast", id: "mirror") {
            MainView(controls: $controls, settings: $settings, focus: $focus, pinned: $pinned)
                .toolbar {
                    if VirtualCamera.identifier != nil {
                        ToolbarItem(placement: .primaryAction) {
                            CameraButton(camera: engine.camera, showingCamera: $showingCamera)
                        }
                    }
                }
                .sheet(isPresented: $showingCamera) { CameraView(camera: engine.camera) }
                .environmentObject(engine).environmentObject(obs).environmentObject(loc)
                .environmentObject(updates)
                .environment(\.locale, loc.locale)
                .onAppear {
                    delegate.engine = engine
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
                CameraMenu(camera: engine.camera, loc: loc, showingCamera: $showingCamera)
                Divider()
                Button(engine.enabled ? loc("Turn receiver off") : loc("Start receiver")) { engine.toggle() }
                Button(loc("Restart receiver")) { engine.restart() }.disabled(!engine.enabled || engine.testing)
                Divider()
                Button(engine.testing ? loc("Exit test card") : loc("Show test card")) { engine.toggleTest() }
                    .keyboardShortcut("t", modifiers: [.command, .shift]).disabled(engine.active || obs.recording)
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
                Divider()
                Button(loc("Example")) { obs.mark(.example) }.keyboardShortcut("1", modifiers: [.command, .option])
                    .disabled(!obs.active || obs.paused)
                Button(loc("Retake")) { obs.mark(.retake) }.keyboardShortcut("2", modifiers: [.command, .option])
                    .disabled(!obs.active || obs.paused)
                Button(loc("Slip")) { obs.mark(.mistake) }.keyboardShortcut("3", modifiers: [.command, .option])
                    .disabled(!obs.active || obs.paused)
            }
        }
    }
}
