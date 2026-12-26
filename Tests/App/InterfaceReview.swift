import AppKit
import SwiftUI

// This executable replaces Engine.swift and Pairing.swift at compile time.
// It can't start a receiver or read a Mac's actual name or pairing information.
func macName() -> String { "Studio Mac" }

@MainActor
final class Engine: ObservableObject {
    let mirror = MirrorLayer()
    let audio = CastAudio()
    var name = macName()
    var options = Options(customName: macName())
    let link: Link? = Link(name: "USB", index: 1, wifi: false, address: Data())
    var status = "Ready to mirror"
    var ready = true
    var pin = ""
    var metrics = Metrics()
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
struct InterfaceReview {
    let engine = Engine()
    let obs: OBSController
    let timer: OBSController
    let updates: UpdateChecker
    let language: Language
    let output: URL
    private var code: String { language.locale.identifier }

    init(directory: URL, output: URL, translations: URL) throws {
        self.output = output
        obs = OBSController(markerDirectory: directory)
        timer = OBSController(markerDirectory: directory)
        let info = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: translations.deletingLastPathComponent().appendingPathComponent("Info.plist")),
            format: nil) as! [String: Any]
        updates = UpdateChecker(installedVersion: info["CFBundleShortVersionString"] as! String)
        language = Language(defaults: UserDefaults(suiteName: "iPadCast.Review.\(UUID())")!,
                            translationURL: translations, preferredLanguages: ["en"])
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let args = CommandLine.arguments
                let review = try Self(directory: URL(fileURLWithPath: args[1]),
                                      output: URL(fileURLWithPath: args[3]),
                                      translations: URL(fileURLWithPath: args[4]))
                try await review.run(port: Int(args[2])!)
                NSApp.terminate(nil)
            } catch {
                fatalError("Interface review failed: \(error)")
            }
        }
        app.run()
    }

    private func run(port: Int) async throws {
        var open = MirrorPresentation()
        open.toggleInspector()
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            try await render("welcome", 1060, 640, MainView(presentation: .constant(open)))
            try await render("settings", 540, 540, Preferences(options: engine.options))
            try await render("connection", 480, 390, MainView(presentation: .constant(open)), dark: true)
        }
        language.choice = "en"
        try await render("details", 300, nil, StreamDetails())
        engine.pin = "0427"
        try await render("pairing", 480, 354, ReceiverWelcome(), dark: true)
        engine.pin = ""
        engine.ready = false
        engine.enabled = false
        engine.status = "Receiver off"
        try await render("off", 480, 354, ReceiverWelcome())
        engine.enabled = true
        engine.ready = true
        engine.status = "Ready to mirror"

        timer.startTimer()
        timer.mark(.example)
        timer.mark(.retake)
        try await render("timer", 328, 540, inspector().environmentObject(timer), dark: true)
        timer.stopTimer()

        obs.connect(port: port, password: "test")
        try await wait { obs.connected && obs.inputs.count == 2 }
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
            try await render("microphone", 480, 560,
                             MicrophoneView(input: obs.microphone), dark: dark)
        }
        obs.startRecording()
        try await wait { obs.recording }
        obs.mark(.example)
        try await wait { obs.message == "OBS accepted the chapter" }
        for locale in ["en", "zh-HK", "zh-Hans"] {
            language.choice = locale
            try await render("recording", 328, 640, inspector(), dark: locale != "zh-Hans")
        }
        obs.togglePause()
        try await wait { obs.paused }
        language.choice = "en"
        try await render("paused", 328, 366, inspector())
        obs.disconnect()
    }

    private func inspector(_ draft: RecordingDraft = RecordingDraft()) -> some View {
        RecordingView(draft: .constant(draft)) {}
    }

    private func wait(until ready: () -> Bool) async throws {
        for _ in 0..<100 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        fatalError("Timed out waiting for simulated OBS")
    }

    // Render only our own view hierarchy. Never copy pixels from the screen.
    private func render<Content: View>(_ name: String, _ width: CGFloat, _ height: CGFloat?,
                                       _ content: Content, dark: Bool = false) async throws {
        let root = content
            .frame(width: width, height: height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environmentObject(engine).environmentObject(obs).environmentObject(language).environmentObject(updates)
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
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        precondition(abs(bounds.width - width) < 1 && abs(bounds.height - size.height) < 1)
        let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds)!
        host.cacheDisplay(in: bounds, to: bitmap)
        let data = bitmap.representation(using: .png, properties: [:])!
        let file = "\(name)-\(code).png"
        try data.write(to: output.appendingPathComponent(file))
        print("\(file) \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
    }
}
