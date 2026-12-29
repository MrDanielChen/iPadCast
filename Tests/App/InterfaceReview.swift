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

@MainActor
final class Engine: ObservableObject {
    let mirror = MirrorLayer(feed: RecordingFeed())
    let audio = CastAudio()
    let camera = VirtualCamera(frames: nil)
    var canSharePicture: Bool {
        metrics.frames > 0 && (testing || (active && ready && pin.isEmpty && status != "iPad paused mirroring."))
    }
    var name = macName()
    var options = Options(customName: macName())
    let link: Link? = Link(name: "USB", index: 1, wifi: false, address: Data())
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
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let review = try InterfaceReview()
                try await review.run(port: Int(CommandLine.arguments[2])!)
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
    let obs: OBSController
    let timer: OBSController
    let updates: UpdateChecker
    let language: Language
    let output: URL
    private let preferenceSuite = "iPadCast.Review.\(UUID())"
    private var code: String { language.locale.identifier }

    init() throws {
        let args = CommandLine.arguments
        let directory = URL(fileURLWithPath: args[1])
        output = URL(fileURLWithPath: args[3])
        let translations = URL(fileURLWithPath: args[4])
        recorder = LocalRecorder(feed: RecordingFeed(), defaults: UserDefaults(suiteName: preferenceSuite)!)
        obs = OBSController(markerDirectory: directory)
        timer = OBSController(markerDirectory: directory)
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
        precondition(!recorder.discoveredDevices, "Hidden tools should not scan for microphones")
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
        presentation.wrappedValue.toggleRail()
        try await capture("rail")
        precondition(shell.mirror.surface === surface && presentation.wrappedValue.visibleTools == .rail)
        presentation.wrappedValue.toggleRail()
        try await Task.sleep(for: .milliseconds(70))
        presentation.wrappedValue.toggleRail()
        window.setContentSize(NSSize(width: 480, height: 390))
        try await capture("rail-compact")
        let previousAppearance = window.appearance
        window.appearance = NSAppearance(named: .darkAqua)
        try await capture("rail-compact-dark")
        window.appearance = previousAppearance
        precondition(shell.mirror.surface === surface && presentation.wrappedValue.visibleTools == .rail)
        presentation.wrappedValue.toggleRail()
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
        recorder.previewTake(.recording)
        try await capture("take-compact")
        window.setContentSize(NSSize(width: 1060, height: 640))
        language.choice = "zh-HK"
        try await capture("take")
        presentation.wrappedValue.showInspector()
        try await capture("take-tools")
        recorder.previewTake(.idle)
        try await capture("take-saved")
        precondition(shell.mirror.surface === surface)
    }

    func run(port: Int) async throws {
        defer { UserDefaults.standard.removePersistentDomain(forName: preferenceSuite) }
        var open = MirrorPresentation()
        open.toggleInspector()
        var rail = open
        rail.toggleRail()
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
            try await render("quality", 292, nil,
                             VideoQualityMenu(options: .constant(engine.options)).frostedWindow(),
                             dark: locale == "zh-Hans")
            let camera = VirtualCamera(frames: CameraFrames(), extensionID: nil, probe: { true })
            camera.check()
            try await wait("camera fixture") { camera.state == .ready }
            try await render("camera", 410, nil, CameraView(camera: camera))
            try await render("video-tools", 328, 366, inspector(external: false), dark: true)
            try await render("video-compact", 480, 390, MainView(presentation: .constant(open)), dark: true)
            recorder.movie = false
            try await render("audio", 328, 640, inspector(external: false))
            recorder.movie = true
            try await render("connection", 328, 540, inspector(), dark: true)
        }
        language.choice = "en"
        try await updateViews()
        try await render("rail-dark", 480, 390, MainView(presentation: .constant(rail)), dark: true)
        for dark in [false, true] {
            try await render(dark ? "rail-focus-dark" : "rail-focus", 480, 390,
                             MainView(presentation: .constant(rail)).environment(\.reviewRailFocus, true),
                             dark: dark)
        }
        var invalid = RecordingDraft()
        invalid.port = "70000"
        try await render("invalid-port", 328, 366, inspector(invalid))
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
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            let local = LocalRecorder(feed: RecordingFeed(), defaults: UserDefaults(suiteName: preferenceSuite)!)
            local.separateTracks = false
            let panel = inspector(external: false).environmentObject(local)
            try await render("ready", 328, 366, panel)
            local.separateTracks = true
            try await render("tracks", 328, 540, panel, dark: locale == "en")
            local.deviceID = "missing-input"
            try await render("missing-input", 328, 366, panel, dark: true)
            local.deviceID = MicDevice.off
            local.includePad = false
            try await render("no-input", 328, 366, panel)
            local.includePad = true
            local.deviceID = MicDevice.system
            local.previewTake(.recording)
            try await render("local", 328, 366, panel, dark: true)
            local.previewTake(.paused)
            try await render("local-paused", 328, 366, panel)
            local.previewTake(.idle)
            try await render("saved", 328, 640, panel)
            local.previewTake(.idle, silent: true)
            try await render("silent", 328, 366, panel, dark: true)
            local.separateTracks = false
        }
        language.choice = "en"
        try await render("readout", 480, 36, StreamStatus().font(.callout))
        engine.metrics.drops = 3
        engine.metrics.client = true
        try await render("stream", 300, nil, StreamDetails(), dark: true)
        try await render("drops", 480, 36, StreamStatus().font(.callout), dark: true)
        engine.metrics = Metrics()
        engine.active = false

        timer.startTimer()
        try await render("timer-empty", 328, 540, inspector().environmentObject(timer), dark: true)
        timer.mark(.example)
        try await render("first-marker", 328, 540, inspector().environmentObject(timer), dark: true)
        timer.mark(.retake)
        try await render("timer", 328, 540, inspector().environmentObject(timer), dark: true)
        try await render("rail-timer", 480, 390, MainView(presentation: .constant(rail)).environmentObject(timer))
        timer.stopTimer()

        obs.connect(port: port, password: "test")
        try await wait { obs.connected && obs.inputs.count == 2 }
        try await render("choose-mic", 480, 396, MicrophoneView(input: obs.microphone))
        obs.select("Course mic", for: obs.microphone)
        obs.select("iPad capture", for: obs.iPadAudio)
        try await wait { obs.microphone.syncOffset == -20 && obs.iPadAudio.syncOffset == 0
            && obs.microphone.reading.db != nil && obs.iPadAudio.reading.db != nil }
        var draft = RecordingDraft()
        draft.microphone.updateOffset(input: obs.microphone.session, milliseconds: -20)
        draft.microphone.expanded = true
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            let dark = locale == "zh-HK"
            try await render("sound", 328, 785, inspector(draft), dark: dark)
            try await render("microphone", 480, 396,
                             MicrophoneView(input: obs.microphone), dark: dark)
        }
        language.choice = "en"
        let initial = try await obs.readMicrophone()
        var preset = initial.settings
        preset.speechPreset(available: initial.available)
        _ = try await obs.applyMicrophone(preset, to: initial)
        try await wait { obs.microphone.reading.db != nil }
        try await render("speech-preset", 480, 396, MicrophoneView(input: obs.microphone), dark: true)
        obs.startRecording()
        try await wait { obs.recording }
        obs.mark(.example)
        try await wait { obs.message == "OBS accepted the chapter" }
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            try await render("rail-recording", 1060, 640, MainView(presentation: .constant(rail)), dark: locale != "zh-Hans")
            try await render("recording", 328, 640, inspector(), dark: locale != "zh-Hans")
        }
        obs.togglePause()
        try await wait { obs.paused }
        language.choice = "en"
        try await render("rail-paused", 480, 390, MainView(presentation: .constant(rail)))
        try await render("paused", 328, 366, inspector())
        obs.disconnect()
        let fixture = try await TakeTests.editingMovie(URL(fileURLWithPath: CommandLine.arguments[1]))
        try Data(contentsOf: fixture).write(to: output.appendingPathComponent("Tracks.mov"), options: .atomic)
    }

    private func checkToolbar() {
        var tools = MirrorPresentation()
        let local = LocalRecorder(feed: RecordingFeed(), defaults: UserDefaults(suiteName: preferenceSuite)!)
        func offered(external: Bool = false) -> Bool {
            tools.offersVideoRecording(engine: engine, recorder: local, obs: obs, external: external)
        }
        precondition(offered() && !offered(external: true))
        tools.showInspector()
        precondition(!offered())
        tools.toggleRail()
        precondition(offered())
        tools.toggleControls()
        precondition(!offered())
        tools.toggleControls()
        engine.testing = true
        precondition(!offered())
        engine.testing = false
        engine.metrics.stale = true
        precondition(!offered())
        engine.metrics.stale = false
        engine.status = "iPad paused mirroring."
        precondition(!offered())
        engine.status = "Ready to mirror"
        local.movie = false
        precondition(!offered())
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
        print("Verified toolbar actions for live, unavailable, hidden and busy states")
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

    private func inspector(_ draft: RecordingDraft = RecordingDraft(), external: Bool = true) -> some View {
        RecordingView(draft: .constant(draft), external: .constant(external), close: {})
            .recordingPanel()
    }

    private func wait(_ state: String = "simulated OBS", until ready: () -> Bool) async throws {
        for _ in 0..<100 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        fatalError("Timed out waiting for \(state)")
    }

    // Render only our own view hierarchy. Never copy pixels from the screen.
    private func render<Content: View>(_ name: String, _ width: CGFloat, _ height: CGFloat?,
                                       _ content: Content, dark: Bool = false) async throws {
        let root = content
            .frame(width: width, height: height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environmentObject(engine).environmentObject(obs).environmentObject(language).environmentObject(updates)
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
        try await Task.sleep(for: .milliseconds(350))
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
    }

    private func save(_ host: NSView, name: String) throws {
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds)!
        host.cacheDisplay(in: bounds, to: bitmap)
        let data = bitmap.representation(using: .png, properties: [:])!
        let file = "\(name)-\(code).png"
        try data.write(to: output.appendingPathComponent(file))
        print("\(file) \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
    }
}
