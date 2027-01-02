import AppKit
import SwiftUI

// This executable replaces Engine.swift and Pairing.swift at compile time.
// It can't start a receiver or read a Mac's actual name or pairing information.
func macName() -> String { "Studio Mac" }

// A headless host may decline a key-window focus request. Keep separate
// snapshots of the rendering state and the actual window's focus behaviour.
private struct ReviewRailFocus: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var reviewRailFocus: Bool {
        get { self[ReviewRailFocus.self] }
        set { self[ReviewRailFocus.self] = newValue }
    }
}

// Exercise every row in the same synthetic sample so edge padding can
// be compared at a fixed width without relying on the mouse position.
enum ReviewRowState { case normal, hover, focus }
private struct ReviewRows: EnvironmentKey {
    static let defaultValue = ReviewRowState.normal
}
private struct ReviewIsRow: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var reviewRows: ReviewRowState {
        get { self[ReviewRows.self] }
        set { self[ReviewRows.self] = newValue }
    }
    var reviewIsRow: Bool {
        get { self[ReviewIsRow.self] }
        set { self[ReviewIsRow.self] = newValue }
    }
}

@MainActor
final class Engine: ObservableObject {
    let mirror = MirrorLayer(feed: RecordingFeed())
    // A known monitor level lets us check idle visibility without an audio device.
    final class Monitor {
        let status = ""
        var sample: Double?
        private(set) var reads = 0
        var playbackDB: Double? { reads += 1; return sample }
    }
    let audio = Monitor()
    let camera = VirtualCamera(frames: nil)
    var canSharePicture: Bool {
        metrics.frames > 0 && (testing || (active && ready && pin.isEmpty && status != "iPad paused mirroring."))
    }
    var name = macName()
    var options = Options(customName: macName())
    var link: Link? = Link(name: "USB", index: 1, wifi: false, address: Data())
    var status = "Ready to mirror"
    var ready = true
    @Published var pin = ""
    var pairingWait = 0
    @Published var metrics = Metrics()
    var active = false
    var testing = false
    var enabled = true
    var fallback = false
    var videoAvailable = true
    var canShowTestCard: Bool { !active && pin.isEmpty }
    var muted = false
    var recordingBuffer = false

    func toggle() { enabled.toggle() }
    func toggleTest() { testing.toggle() }
    func apply(_ next: Options) { options = next }
}

@main @MainActor
struct ReviewRunner {
    static func main() {
        setbuf(stdout, nil)
        if CommandLine.arguments.contains("--window") {
            print("Starting the SwiftUI window review")
            ReviewApp.main()
            return
        }
        let app = NSApplication.shared
        print("Reduce Transparency", NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
              "Increase Contrast", NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        print("Scroller style", NSScroller.preferredScrollerStyle == .overlay ? "overlay" : "legacy")
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let review = try InterfaceReview()
                try await review.run()
                NSApp.terminate(nil)
            } catch {
                fatalError("Interface review failed: \(error)")
            }
        }
        app.run()
    }
}

final class ReviewDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // Direct execution from a test runner may not send the launch event
        // that normally opens the first window. Use the app's own Window menu.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) else { return }
            if let menu = NSApp.windowsMenu, let item = menu.item(withTitle: "iPadCast") {
                menu.performActionForItem(at: menu.index(of: item))
            } else {
                _ = NSApp.delegate?.applicationOpenUntitledFile?(NSApp)
            }
        }
    }
}

/// Keep the system window separate from the fixed-size content checks.
@MainActor
struct ReviewApp: App {
    @NSApplicationDelegateAdaptor(ReviewDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var phase
    @StateObject private var shell = Engine()
    @State private var presentation = MirrorPresentation()
    @State private var started = false
    private let review = try! InterfaceReview()

    var body: some Scene {
        Window("iPadCast", id: "mirror") {
            MainView(presentation: $presentation)
                .environmentObject(shell).environmentObject(review.timer).environmentObject(review.recorder)
                .environmentObject(review.language).environmentObject(review.updates)
                .environment(\.locale, review.language.locale)
                .task {
                    guard !started else { return }
                    started = true
                    print("The test mirror is visible")
                    do {
                        try await review.window(shell, presentation: $presentation)
                        NSApp.terminate(nil)
                    } catch {
                        fatalError("Interface review failed: \(error)")
                    }
                }
        }
        .mirrorWindowStyle()
        .onChange(of: phase, initial: true) { _, _ in
            if !started { openWindow(id: "mirror") }
        }
    }
}

@MainActor
struct InterfaceReview {
    let engine = Engine()
    let recorder: LocalRecorder
    let timer: MarkerTimer
    let updates: UpdateChecker
    let language: Language
    let output: URL
    private let preferenceSuite = "iPadCast.Review.\(UUID())"
    private var code: String { language.locale.identifier }

    init() throws {
        let args = CommandLine.arguments
        let directory = URL(fileURLWithPath: args[1])
        output = URL(fileURLWithPath: args[2])
        let translations = URL(fileURLWithPath: args[3])
        recorder = LocalRecorder(feed: RecordingFeed(), defaults: UserDefaults(suiteName: preferenceSuite)!)
        timer = MarkerTimer(directory: directory)
        let info = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: translations.deletingLastPathComponent().appendingPathComponent("Info.plist")),
            format: nil) as! [String: Any]
        updates = UpdateChecker(installedVersion: info["CFBundleShortVersionString"] as! String)
        language = Language(defaults: UserDefaults(suiteName: preferenceSuite)!,
                            translationURL: translations, preferredLanguages: ["en"])
    }

    func window(_ shell: Engine, presentation: Binding<MirrorPresentation>) async throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: preferenceSuite) }
        try await wait("mirror window") { shell.mirror.surface?.window != nil }
        let window = shell.mirror.surface!.window!
        window.makeKeyAndOrderFront(nil)
        func capture(_ name: String) async throws {
            try await Task.sleep(for: .milliseconds(500))
            guard let frame = window.contentView?.superview, frame.window === window else {
                fatalError("Expected the review window's own frame")
            }
            try save(frame, name: name)
        }
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            try await capture("window")
        }
        language.choice = "en"
        let surface = shell.mirror.surface!
        precondition(!recorder.discoveredDevices, "The initial rail should not scan for microphones")
        presentation.wrappedValue.toggleInspector()
        try await wait("device discovery") { recorder.discoveredDevices }
        // Reverse an in-flight transition. Recreating the surface can interrupt live video.
        presentation.wrappedValue.toggleInspector()
        try await Task.sleep(for: .milliseconds(70))
        presentation.wrappedValue.toggleInspector()
        try await capture("tools")
        language.choice = "zh-HK"
        try await capture("tools")
        language.choice = "en"
        precondition(shell.mirror.surface === surface && presentation.wrappedValue.showsInspector)
        presentation.wrappedValue.toggleInspector()
        try await capture("rail")
        precondition(shell.mirror.surface === surface && presentation.wrappedValue.visibleTools == .rail)
        presentation.wrappedValue.toggleInspector()
        try await Task.sleep(for: .milliseconds(70))
        presentation.wrappedValue.toggleInspector()
        window.setContentSize(NSSize(width: 480, height: 390))
        try await capture("rail-compact")
        let previousAppearance = window.appearance
        window.appearance = NSAppearance(named: .darkAqua)
        try await capture("rail-compact-dark")
        window.appearance = previousAppearance
        precondition(shell.mirror.surface === surface && presentation.wrappedValue.visibleTools == .rail)
        presentation.wrappedValue.toggleInspector()
        try await capture("tools-compact")
        precondition(presentation.wrappedValue.showsInspector)
        shell.pin = "0427"
        try await capture("pairing-compact")
        precondition(!presentation.wrappedValue.showsInspector, "The inspector obscured the pairing code")
        shell.pin = ""
        shell.active = true
        shell.metrics = Metrics(pictureSize: CGSize(width: 1920, height: 1080), fps: 30, frames: 90)
        try await capture("mirror-compact")
        language.choice = "zh-HK"
        window.setContentSize(NSSize(width: 1060, height: 640))
        try await capture("mirror")
        window.setContentSize(NSSize(width: 480, height: 390))
        language.choice = "en"
        recorder.saveRecordingDefaults()
        recorder.previewTake(.recording)
        try await capture("take-compact")
        window.setContentSize(NSSize(width: 1060, height: 640))
        language.choice = "zh-HK"
        try await capture("take")
        presentation.wrappedValue.showInspector()
        try await capture("take-tools")
        recorder.previewTake(.idle)
        try await capture("take-saved")
        // Test an App/Window scene binding after save. A stand-alone
        // NSHostingView can animate even when the real window snaps.
        let content = window.contentView!
        func pictureX() -> CGFloat {
            if let layer = surface.layer?.presentation(),
               let parent = content.layer?.presentation() {
                return layer.convert(layer.bounds, to: parent).minX
            }
            return surface.convert(surface.bounds, to: content).minX
        }
        for _ in 0..<2 {
            let origin = pictureX()
            presentation.wrappedValue.toggleInspector()
            let layout = MirrorLayout(width: content.bounds.width, folded: presentation.wrappedValue.folded)
            let dest = layout.pictureInset(hasPicture: true)
            var positions = Set<Int>()
            let start = ProcessInfo.processInfo.systemUptime
            while ProcessInfo.processInfo.systemUptime - start < 0.65 {
                try await Task.sleep(for: .milliseconds(10))
                let x = pictureX()
                if min(origin, dest) + 1 < x && x < max(origin, dest) - 1 {
                    positions.insert(Int(x.rounded()))
                }
            }
            precondition(abs(pictureX() - dest) < 1 && shell.mirror.surface === surface)
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && window.occlusionState.contains(.visible) {
                precondition(positions.count > 1, "Saved recording panel jumped directly to target")
            }
            print("Post-save window motion", origin, dest, positions.count, "intermediate positions")
        }
        precondition(presentation.wrappedValue.showsInspector && shell.mirror.surface === surface)
    }

    func run() async throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: preferenceSuite) }
        checkWindowBacking()
        var open = MirrorPresentation()
        open.toggleInspector()
        var rail = open
        rail.toggleInspector()
        try await render("idle", 1060, 640, MainView(presentation: .constant(MirrorPresentation())))
        try await render("idle-compact", 480, 390, MainView(presentation: .constant(MirrorPresentation())), dark: true)
        engine.name = "Classroom 3 — Projector for the afternoon session"
        try await render("long-name", 480, 354, ReceiverWelcome())
        engine.name = macName()
        engine.status = "Starting receiver"
        engine.ready = false
        try await render("loading", 480, 354, ReceiverWelcome())
        engine.status = "Ready to mirror"
        engine.ready = true
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            try await render("welcome", 1060, 640, MainView(presentation: .constant(open)))
            try await render("rail-idle", 480, 390, MainView(presentation: .constant(rail)), dark: locale != "en")
            try await render("settings", Preferences.windowSize.width, Preferences.windowSize.height,
                             Preferences(options: engine.options))
            let inputs = [GlassOption("default", language("System default")),
                          GlassOption("built-in", "Studio Mac · USB Audio Input 1"),
                          GlassOption("missing", language("Device unavailable"), enabled: false),
                          GlassOption("long", "Field recorder · Studio USB Audio Interface · Left and Right")]
            try await render("devices", 264, nil,
                             GlassMenuList(options: inputs, selection: .constant("built-in"), dismiss: {})
                                 .frostedWindow(), dark: locale == "en")
            let extra = (1...10).map { GlassOption("device\($0)", "External audio interface · channel \($0)") }
            try await render("devices-long", 264, nil,
                             GlassMenuList(options: inputs + extra, selection: .constant("device8"), dismiss: {})
                                 .frostedWindow(), dark: locale == "zh-HK")
            try await render("quality", 292, nil,
                             VideoQualityMenu(options: .constant(engine.options)).frostedWindow(),
                             dark: locale == "zh-Hans")
            let camera = VirtualCamera(frames: CameraFrames(), extensionID: nil, probe: { true })
            camera.check()
            try await wait("camera fixture") { camera.state == .ready }
            try await render("camera", 410, nil, CameraView(camera: camera))
            try await render("video-tools", 328, 366, inspector(), dark: true)
            try await render("video-compact", 480, 390, MainView(presentation: .constant(open)), dark: true)
            recorder.movie = false
            try await render("audio", 328, 640, inspector())
            recorder.movie = true
            try await render("marker-tools", 328, 366, inspector(markers: true), dark: true)
            try await render("microphone", 480, 428, MicrophoneView(), dark: locale == "zh-HK")
            if locale == "en" {
                try await render("mic-hover", 480, 428, MicrophoneView().environment(\.reviewRows, .hover))
                try await render("mic-focus", 480, 428, MicrophoneView().environment(\.reviewRows, .focus), dark: true)
            }
            recorder.previewMicResult()
            try await render("tuned", 480, 428, MicrophoneView(), dark: locale == "zh-HK")
            recorder.previewMicResult(peak: -9.2, room: -100)
            try await render("levels-floor", 480, 428, MicrophoneView(), dark: locale == "zh-Hans")
            recorder.clearCheck()
            recorder.select(.highFidelity)
            try await render("fidelity", 480, 254, MicrophoneView(), dark: locale == "zh-HK")
            recorder.select(.balanced)
        }
        language.choice = "en"
        try await updateViews()
        try await render("rail-dark", 480, 390, MainView(presentation: .constant(rail)), dark: true)
        for dark in [false, true] {
            try await render(dark ? "rail-focus-dark" : "rail-focus", 480, 390,
                             MainView(presentation: .constant(rail)).environment(\.reviewRailFocus, true),
                             dark: dark)
        }
        try await render("details", 300, nil, StreamDetails())
        engine.pin = "0427"
        try await render("pairing", 480, 354, ReceiverWelcome(), dark: true)
        engine.pin = ""
        engine.pairingWait = 128
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            try await render("pairing-wait", 480, 354, ReceiverWelcome())
        }
        language.choice = "en"
        engine.pairingWait = 0
        engine.ready = false
        engine.enabled = false
        engine.status = "Receiver off"
        try await render("off", 480, 354, ReceiverWelcome())
        engine.enabled = true
        engine.ready = true
        engine.status = "Ready to mirror"
        // Synthetic stream data for width and truncation checks only.
        engine.active = true
        engine.metrics = Metrics(pictureSize: CGSize(width: 2560, height: 1440), codec: "HEVC",
                                 fps: 29.8, mbps: 12.4, frames: 100)
        checkToolbar()
        engine.testing = true
        try await render("rail-test", 1060, 596, MainView(presentation: .constant(rail)))
        try await render("rail-test-short", 480, 390, MainView(presentation: .constant(rail)), dark: true)
        engine.testing = false
        try await checkMeter(rail)
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            let suite = "iPadCast.FirstUse.\(UUID())"
            defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
            let defaults = UserDefaults(suiteName: suite)!
            let local = LocalRecorder(feed: RecordingFeed(), defaults: defaults)
            let panel = inspector().environmentObject(local)
            precondition(!local.configured && !local.active)
            try await render("first-use", 328, 366, panel)
            local.includePad = false
            try await render("video-only", 328, 366, panel, dark: true)
            local.includePad = true
            local.separateTracks = true
            try await render("tracks", 328, 540, RecordingPreferences(options: true, done: {})
                                .recordingPanel().environmentObject(local), dark: locale == "en",
                             switching: locale == "zh-Hans" ? nil : local)
            if locale != "zh-Hans" {
                let sample = RecordingPreferences(options: true, done: {}).recordingPanel().environmentObject(local)
                try await render("options-hover", 320, 540, sample.environment(\.reviewRows, .hover), dark: locale != "en")
                try await render("options-focus", 353, 540, sample.environment(\.reviewRows, .focus), dark: locale == "en")
            }
            try await render("track-order", 400, 466,
                             RecordingPreferencesSheet().environmentObject(local), dark: locale == "zh-HK")
            try await render("file-info", 280, nil,
                             RecordingFileInfo().environmentObject(local), dark: locale == "zh-HK")
            try await render("options-small", 328, 302,
                             RecordingPreferences(options: true, done: {}).recordingPanel().environmentObject(local),
                             dark: locale == "zh-HK")
            local.saveRecordingDefaults()
            let reopened = LocalRecorder(feed: RecordingFeed(), defaults: defaults)
            precondition(reopened.configured && reopened.separateTracks && !reopened.active)
            try await render("ready", 328, 366, inspector().environmentObject(reopened))
            try await render("compact-picture", 480, 390, MainView(presentation: .constant(open))
                .environmentObject(local), dark: locale == "en")
            local.deviceID = "missing-input"
            try await render("missing-input", 328, 366, panel, dark: true)
            local.deviceID = MicDevice.off
            local.includePad = false
            try await render("no-input", 328, 366, panel)
            local.includePad = true
            local.deviceID = MicDevice.system
            local.previewTake(.recording)
            try await render("local", 328, 366, panel, dark: true)
            try await render("rail-recording", 1060, 640, MainView(presentation: .constant(rail))
                .environmentObject(local), dark: locale != "zh-Hans")
            if locale == "en" {
                let compact = MainView(presentation: .constant(rail)).environmentObject(local)
                for db in [-60, -45, -30, -15, -3] {
                    local.previewLevels(mic: db == -30 ? -70 : Double(db), pad: db == -30 ? -30 : -70)
                    try await render("water-\(-db)", 480, 540, compact)
                }
                local.previewLevels(mic: -51, pad: -18, seconds: 4523)
                try await render("water-hour", 480, 390, compact)
            }
            local.previewTake(.recording, silent: true)
            try await render("live-alert", 328, 366, panel)
            local.previewTake(.paused)
            try await render("local-paused", 328, 366, panel)
            if locale == "en" {
                try await render("rail-paused", 480, 390, MainView(presentation: .constant(rail)).environmentObject(local))
            }
            local.previewTake(.idle)
            try await render("saved", 328, 640, panel)
            try await render("saved-wide", 354, 366, panel, dark: true)
            local.previewTake(.idle, silent: true)
            try await render("silent", 328, 366, panel, dark: true)
            local.previewTake(.idle, silent: true, multiple: true)
            try await render("multi-alert", 328, 366, panel)
            try await render("warning-wide", 354, 366, panel, dark: true)
            local.previewTake(.idle, padSilent: true)
            try await render("ipad-silent", 328, 366, panel)
            try await render("ipad-silent-dark", 328, 366, panel, dark: true)
            local.movie = false
            precondition(!local.includePad && local.separateTracks)
            local.movie = true
            precondition(local.includePad && local.separateTracks)
            local.separateTracks = false
        }
        language.choice = "en"
        try await render("readout", 480, 36, StreamStatus().font(.callout))
        // A decoded preview and a recording share one icon-sized button.
        // Measure its intrinsic size before adding the recording clock.
        precondition(engine.metrics.frames > 0)
        let status = NSHostingView(rootView: StreamStatus().environmentObject(engine).environmentObject(language))
        precondition(status.fittingSize == NSSize(width: 20, height: 20))
        // With details closed, a recording shows just its source and one clock.
        let storedLink = engine.link
        let storedTest = engine.testing
        recorder.previewTake(.recording)
        for source in ["usb", "wifi", "test"] {
            engine.testing = source == "test"
            engine.link = Link(name: source, index: 1, wifi: source == "wifi", address: Data())
            try await render("live-source-" + source, 200, 36, HStack(spacing: 8) {
                StreamStatus()
                RecordingStatus(prominent: true)
            }, dark: source == "wifi")
        }
        recorder.previewTake(.idle)
        engine.link = storedLink
        engine.testing = storedTest
        engine.metrics.drops = 3
        engine.metrics.client = true
        try await render("stream", 300, nil, StreamDetails(), dark: true)
        try await render("drops", 480, 36, StreamStatus().font(.callout), dark: true)
        engine.metrics = Metrics()
        engine.active = false

        timer.start()
        try await render("timer-empty", 328, 540, inspector(markers: true), dark: true)
        timer.mark(.example)
        try await render("first-marker", 328, 540, inspector(markers: true), dark: true)
        timer.mark(.retake)
        try await render("timer", 328, 540, inspector(markers: true), dark: true)
        try await render("rail-timer", 480, 390, MainView(presentation: .constant(rail)).environmentObject(timer))
        timer.togglePause()
        try await render("timer-paused", 328, 366, inspector(markers: true))
        timer.stop()

        let fixture = try await TakeTests.editingMovie(URL(fileURLWithPath: CommandLine.arguments[1]))
        try Data(contentsOf: fixture).write(to: output.appendingPathComponent("Tracks.mov"), options: .atomic)
        let stems = fixture.deletingLastPathComponent().appendingPathComponent("Resolve.mov")
        try Data(contentsOf: stems).write(to: output.appendingPathComponent("Resolve.mov"), options: .atomic)
    }

    private func checkWindowBacking() {
        // Exercise window lifecycle independently of the runner's own
        // transparency preference, without capturing the desktop.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 160),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.backgroundColor = .black
        window.isOpaque = true
        let anchor = SidebarWindowGround.Anchor(frame: .zero)
        window.contentView!.addSubview(anchor)
        for _ in 0..<3 {
            anchor.transparent = true
            precondition(!window.isOpaque && window.backgroundColor == .clear)
            anchor.transparent = false
            precondition(window.isOpaque && window.backgroundColor == .black)
        }
        anchor.transparent = true
        anchor.removeFromSuperview()
        precondition(window.isOpaque && window.backgroundColor == .black)
        print("Window backing passed open, close and detach checks")
    }

    private func checkToolbar() {
        var tools = MirrorPresentation()
        let local = LocalRecorder(feed: RecordingFeed(), defaults: UserDefaults(suiteName: preferenceSuite)!)
        func offered() -> Bool {
            tools.offersRecording(engine: engine, recorder: local, timer: timer)
        }
        precondition(offered())
        timer.start()
        precondition(!offered())
        timer.stop()
        tools.showInspector()
        precondition(!offered())
        tools.toggleInspector()
        precondition(offered())
        tools.toggleControls()
        precondition(!offered())
        tools.toggleControls()
        engine.testing = true
        engine.active = false
        precondition(offered(), "Test card is recordable without a live receiver")
        let frames = engine.metrics
        engine.metrics = Metrics()
        precondition(!offered())
        engine.metrics = frames
        engine.active = true
        engine.testing = false
        engine.metrics.stale = true
        precondition(!offered())
        engine.metrics.stale = false
        engine.status = "iPad paused mirroring."
        precondition(!offered())
        engine.status = "Ready to mirror"
        local.movie = false
        engine.active = false
        local.includePad = false
        precondition(offered(), "Microphone-only WAV does not need a picture")
        local.includePad = true
        precondition(!offered(), "An enabled iPad track needs a live source")
        engine.active = true
        precondition(offered())
        local.movie = true
        local.deviceID = "missing-input"
        precondition(!offered())
        local.deviceID = MicDevice.off
        local.includePad = false
        precondition(!offered())
        local.includePad = true
        precondition(offered())
        local.deviceID = MicDevice.system
        local.previewTake(.recording)
        precondition(!offered())
        local.previewTake(.paused)
        precondition(!offered())
        print("Verified quick record for real and test video, audio-only, hidden, missing inputs and busy states")
    }

    // Use an isolated checker with a simulated release. Exercise both actions
    // without a network request, downloading an archive or opening Finder.
    private func updateViews() async throws {
        let sample = UpdateChecker(installedVersion: "0.2.10")
        let digest = String(repeating: "ab", count: 32)
        let package = "iPadCast-macOS-arm64.zip"
        await sample.check { req in
            let json = """
            {"tag_name":"v0.2.11","draft":false,"prerelease":false,
             "body":"### 錄影\\n錄影中斷時，iPadCast 會嘗試自動續錄一次。\\n### 录制\\n录制中断时，iPadCast 会尝试自动续录一次。\\n### Recording\\nIf the video writer stops during a recording, iPadCast can try once to continue in a new file.",
             "assets":[{"name":"\(package)","state":"uploaded","digest":"sha256:\(digest)"}]}
            """
            return (Data(json.utf8), HTTPURLResponse(url: req.url!, statusCode: 200,
                                                   httpVersion: nil, headerFields: nil)!)
        }
        guard case .available(let release) = sample.state, release.hasArchive else {
            fatalError("Missing ZIP update controls in the Settings fixture")
        }
        for state in ["download", "updating", "update-error", "install"] {
            sample.installation = state == "updating" ? .downloading : state == "update-error" ? .failed : .idle
            if state == "install" {
                await sample.prepare { _ in
                    .init(app: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("iPadCast.app"),
                          executableSHA256: digest)
                }
                guard case .ready = sample.transfer else { fatalError("Expected Finder action") }
            }
            for locale in ["en", "zh-HK", "zh-Hans"] {
                language.choice = locale
                try await render(state, Preferences.windowSize.width, Preferences.windowSize.height,
                                 Preferences(options: engine.options).environmentObject(sample), dark: locale == "zh-HK")
            }
        }
        language.choice = "en"
    }

    private func inspector(markers: Bool = false) -> some View {
        RecordingView(markerTools: .constant(markers)) { RecordingStatus(prominent: true) } rail: { _ in EmptyView() }
            .recordingPanel()
    }

    private func wait(_ state: String = "fixture", until ready: () -> Bool) async throws {
        for _ in 0..<100 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        fatalError("Timed out waiting for \(state)")
    }

    private func checkMeter(_ rail: MirrorPresentation) async throws {
        let store = UserDefaults(suiteName: preferenceSuite)!
        let local = LocalRecorder(feed: RecordingFeed(), defaults: store)
        defer { store.removeObject(forKey: RailMeterMode.key) }
        for phase in ["mirror", "take"] {
            if phase == "take" {
                local.previewTake(.recording)
                local.previewLevels(mic: -24, pad: -24)
            }
            for mode in [RailMeterMode.off, .recording, .always] {
                store.set(mode.rawValue, forKey: RailMeterMode.key)
                // A previous hosting window can finish drawing as it closes.
                // Count only accesses belonging to the newly mounted view.
                let source = Engine()
                source.active = true
                source.metrics = engine.metrics
                source.audio.sample = -24
                let view = MainView(presentation: .constant(rail))
                    .environmentObject(local).environmentObject(source)
                try await render("meter-\(phase)-\(mode.rawValue)", 480, 540, view)
                let count = source.audio.reads
                print("Meter \(phase) \(mode.rawValue) monitor reads \(count)")
                precondition((count > 0) == (phase == "mirror" && mode == .always))
            }
        }
    }

    // Render only our own view hierarchy. Never copy pixels from the screen.
    private func render<Content: View>(_ name: String, _ width: CGFloat, _ height: CGFloat?,
                                       _ content: Content, dark: Bool = false,
                                       switching: LocalRecorder? = nil) async throws {
        let root = content
            .defaultAppStorage(UserDefaults(suiteName: preferenceSuite)!)
            .frame(width: width, height: height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environmentObject(engine).environmentObject(timer).environmentObject(language).environmentObject(updates)
            .environmentObject(recorder)
            .environment(\.locale, language.locale)
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        let size = NSSize(width: width, height: height ?? host.fittingSize.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.close() }
        if name == "tuned" {
            try await Task.sleep(for: .milliseconds(75))
            try save(host, name: "levels-early")
            try await Task.sleep(for: .milliseconds(75))
            try save(host, name: "levels-middle")
            try await Task.sleep(for: .milliseconds(220))
        } else {
            try await Task.sleep(for: .milliseconds(350))
        }
        // A sheet can refresh its content when attached to a window (for
        // example while probing the camera). Match the final intrinsic
        // height for self-sizing views, keeping fixed fixtures unchanged.
        host.layoutSubtreeIfNeeded()
        let expectedHeight = height ?? host.fittingSize.height
        if height == nil && abs(expectedHeight - size.height) >= 1 {
            print("\(name) content height settled at \(expectedHeight), initially \(size.height)")
            window.setContentSize(NSSize(width: width, height: expectedHeight))
            await Task.yield()
            host.layoutSubtreeIfNeeded()
        }
        let bounds = host.bounds
        precondition(abs(bounds.width - width) < 1 && abs(bounds.height - expectedHeight) < 1,
                     "\(name) expected \(width) × \(expectedHeight), got \(bounds.size)")
        try save(host, name: name)
        if let switching {
            // Same mounted view. Sample at the previous overlap and again
            // after rapid changes to catch an incorrect final source state.
            for action in ["speaker-off", "speaker-on", "wave", "movie"] {
                if action.hasPrefix("speaker") { switching.includePad.toggle() }
                else { switching.movie.toggle() }
                try await Task.sleep(for: .milliseconds(90))
                try save(host, name: "switch-" + action)
                try await Task.sleep(for: .milliseconds(200))
            }
            for _ in 0..<6 {
                switching.includePad.toggle()
                try await Task.sleep(for: .milliseconds(35))
            }
            try await Task.sleep(for: .milliseconds(320))
            precondition(switching.movie && switching.includePad && switching.separateTracks)
            try save(host, name: "switch-settled")
        }
    }

    private func save(_ host: NSView, name: String) throws {
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds)!
        host.cacheDisplay(in: bounds, to: bitmap)
        let data = bitmap.representation(using: .png, properties: [:])!
        let file = "\(name)-\(code).png"
        try data.write(to: output.appendingPathComponent(file))
        checkIcons(bitmap, name: name, scale: CGFloat(bitmap.pixelsWide) / bounds.width)
        print("\(file) \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
    }

    // Sample only the symbol interiors of the fixtures. The
    // surrounding button outline must not make an invisible symbol pass.
    private func checkIcons(_ bitmap: NSBitmapImageRep, name: String, scale: CGFloat) {
        func grayscale(_ x: CGFloat, _ y: CGFloat, width: Int, height: Int) -> [UInt8] {
            let rect = CGRect(x: (x - CGFloat(width) / 2) * scale, y: (y - CGFloat(height) / 2) * scale,
                              width: CGFloat(width) * scale, height: CGFloat(height) * scale)
            let patch = bitmap.cgImage!.cropping(to: rect)!
            var samples = [UInt8](repeating: 0, count: width * height)
            samples.withUnsafeMutableBytes { data in
                let context = CGContext(data: data.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                        bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                context.draw(patch, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            return samples
        }
        func visible(_ x: CGFloat, _ y: CGFloat, height: Int = 18, contrast: UInt8 = 45) {
            let samples = grayscale(x, y, width: 18, height: height)
            precondition(samples.max()! - samples.min()! >= contrast,
                         "Low symbol contrast in \(name) at \(x), \(y)")
        }
        func intactThumb(_ x: CGFloat) {
            // Locate the moving thumb at any animation phase, including reduced motion.
            let row = grayscale(x, 142, width: 60, height: 1)
            guard let left = row.firstIndex(where: { $0 > 240 }),
                  let right = row.lastIndex(where: { $0 > 240 }), right - left >= 28 else {
                preconditionFailure("Missing white thumb in \(name) at \(x)")
            }
            let center = (left + right) / 2
            let ink = (center - 12...center + 12).filter { row[$0] < 225 }
            guard let first = ink.first, let last = ink.last else {
                preconditionFailure("Missing switch symbol in \(name) at \(x)")
            }
            // The speaker waves have small gaps. Split masks in B28 left 8–13 pt.
            let gap = zip(ink, ink.dropFirst()).map { $1 - $0 - 1 }.max() ?? 0
            precondition(gap <= 6 && abs((first + last) / 2 - center) <= 4,
                         "Split or displaced symbol in \(name) at \(x), gap \(gap) pt")
        }
        switch name {
        case "switch-speaker-off", "switch-speaker-on", "switch-wave", "switch-movie", "switch-settled":
            intactThumb(106.5)
            intactThumb(219.5)
        case "devices-long":
            // Row 12 of 14 should open on-screen, with its checkmark.
            visible(23, 133, height: 254, contrast: 75)
        case "first-use", "video-only", "audio", "ready", "marker-tools":
            visible(137, 28)
            visible(191, 28)
            if name == "first-use" || name == "video-only" || name == "audio" {
                visible(name == "audio" ? 95 : 119, 194)
                visible(name == "first-use" ? 232 : 208, 194)
            }
        case "local", "local-paused", "live-alert":
            for x: CGFloat in [51, 103, 174, 226, 278] { visible(x, 79) }
        case "saved", "multi-alert", "saved-wide", "warning-wide", "ipad-silent", "ipad-silent-dark":
            let column = CGFloat(bitmap.pixelsWide) / scale - 33
            visible(column, 28)
            visible(column, 79)
            visible(column, 148)
        default: break
        }
    }
}
