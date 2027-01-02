import AppKit
import SwiftUI

struct Preferences: View {
    static let windowSize = CGSize(width: 500, height: 475)

    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    @EnvironmentObject private var updates: UpdateChecker
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State var options: Options
    @State private var language = "auto"
    @AppStorage(RailMeterMode.key) private var savedMeter = RailMeterMode.defaultValue
    @State private var meter = RailMeterMode.defaultValue
    @State private var checksAtLaunch = true
    @FocusState private var launchSwitchFocused: Bool
    @State private var quality = false
    @State private var recording = false

    private var invalidName: Bool { options.customName.utf8.count > 50 }
    private var changed: Bool {
        options != engine.options || language != loc.choice || meter != savedMeter || checksAtLaunch != updates.checksAtLaunch
    }
    private var willDisconnect: Bool { willRestart && (engine.active || !engine.pin.isEmpty) }
    private var willRestart: Bool { engine.enabled && !engine.testing && options != engine.options }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    receiver.disabled(recorder.usesMirror)
                    VStack(spacing: 5) {
                        setting(loc("Recording")) {
                            Button { recording = true } label: {
                                HStack {
                                    Text(loc("Recording defaults"))
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.weight(.medium))
                                }
                                .padding(.horizontal, 11).frame(minHeight: 28)
                            }
                            .liquidButton(compact: true)
                            .disabled(recorder.active)
                            .accessibilityLabel(loc("Recording settings"))
                        }
                        Divider()
                        setting(loc("Sidebar volume meter")) {
                            GlassPicker(title: loc("Sidebar volume meter"), selection: $meter, options: [
                                GlassOption(.off, loc("Off")),
                                GlassOption(.recording, loc("Only while recording")),
                                GlassOption(.always, loc("Always"))
                            ])
                        }
                        Divider()
                        setting(loc("Language")) {
                            GlassPicker(title: loc("Language"), selection: $language, options: [
                                GlassOption("auto", loc("System default")), GlassOption("en", "English"),
                                GlassOption("zh-HK", loc.nativeName("zh-HK")),
                                GlassOption("zh-Hans", loc.nativeName("zh-Hans"))
                            ])
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background { GlassLens(radius: 16) }
                    softwareUpdate
                }
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .smoothChange(invalidName)
            .smoothChange(willDisconnect)

            actions
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .frostedWindow()
        .navigationTitle(loc("iPadCast Settings"))
        .sheet(isPresented: $recording) { RecordingPreferencesSheet() }
        .onChange(of: changed) { _, value in updates.editingSettings = value }
        .onDisappear { updates.editingSettings = false }
        .onAppear {
            options = engine.options
            language = loc.choice
            meter = savedMeter
            checksAtLaunch = updates.checksAtLaunch
        }
    }

    private var receiver: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 5) {
                setting(loc("Receiver name")) {
                    TextField(loc("Receiver name"), text: $options.customName, prompt: Text(verbatim: macName()))
                        .labelsHidden().glassField()
                        .help(loc("Leave blank to use the Mac’s computer name."))
                        .accessibilityHint(loc("Leave blank to use the Mac’s computer name."))
                }
                Divider()
                setting(loc("Connection")) {
                    GlassPicker(title: loc("Connection"), selection: $options.policy,
                                options: Policy.allCases.map { GlassOption($0, loc($0.rawValue)) })
                        .help(connectionHint)
                        .accessibilityHint(connectionHint)
                }
                Divider()
                video
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background { GlassLens(radius: 16) }
            if invalidName {
                warning(loc("Use 50 bytes or fewer for the receiver name."))
            } else if willDisconnect {
                warning(loc("Restarting the receiver disconnects your iPad."))
            }
        }
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectionHint: String {
        switch options.policy {
        case .auto: return loc("If USB disconnects, this Mac switches to Wi-Fi. Select it again if needed.")
        case .wifi: return loc("Keep both devices on the same Wi-Fi network.")
        case .usb: return loc("Connect your iPad by USB")
        }
    }

    private func setting<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        HStack(spacing: 12) {
            Text(title).accessibilityHidden(true)
            Spacer(minLength: 0)
            field().frame(width: 228)
        }
    }

    private var video: some View {
        let summary = options.requestedFormat + (options.hevc ? "" : " · H.264")
        return setting(loc("Video Quality")) {
            GlassMenuButton(title: loc("Video Quality"), value: summary, presented: $quality) {
                VideoQualityMenu(options: $options)
            }
            .help(loc("The iPad chooses the final resolution and frame rate."))
            .accessibilityHint(loc("The iPad chooses the final resolution and frame rate."))
        }
    }

    private var softwareUpdate: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(loc("Check for updates at launch"), isOn: $checksAtLaunch)
                .toggleStyle(PanelSwitchStyle())
                .focusable(true, interactions: .edit)
                .focused($launchSwitchFocused)
                .focusEffectDisabled()
                .overlay {
                    if launchSwitchFocused {
                        Capsule().strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
                            .padding(.horizontal, -8).allowsHitTesting(false)
                    }
                }
                .onKeyPress(.space, phases: .down) { _ in
                    checksAtLaunch.toggle()
                    return .handled
                }
            HStack(spacing: 12) {
                Text(verbatim: updateStatus)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .help("iPadCast \(updates.installedVersion)")
                Spacer(minLength: 0)
                updateActions.liquidButton()
            }
            if let updateNotice { Text(verbatim: updateNotice).supportingText() }
            if case .available(let release) = updates.state {
                ReleaseSummary(release: release).id(loc.locale.identifier)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background { GlassLens(radius: 16) }
    }

    private var updateStatus: String {
        let version = "iPadCast \(updates.installedVersion)"
        switch updates.state {
        case .idle, .failed: return version
        case .checking: return loc("Checking for updates…")
        case .upToDate: return version + " · " + loc("Up to date")
        case .available(let release): return loc("Version {} is available").replacingOccurrences(of: "{}", with: release.version)
        }
    }

    private var updateNotice: String? {
        if case .failed(let problem) = updates.state {
            switch problem {
            case .offline: return loc("You’re offline. Reconnect to check for updates.")
            case .timeout: return loc("GitHub timed out. Try again or check the release page.")
            case .rateLimited: return loc("GitHub’s request limit was reached. Try again later.")
            case .connection: return loc("Can’t reach GitHub. Check your network connection.")
            case .unavailable: return loc("GitHub couldn’t serve the latest release. Try again later.")
            case .invalid: return loc("Couldn’t verify the release details. Check GitHub for updates.")
            }
        }
        guard case .available = updates.state else { return nil }
        if updates.cameraEnabled {
            return loc("Use only the camera ZIP to keep the built-in iPadCast Camera extension.")
        }
        if changed { return loc("Apply or cancel changes before updating.") }
        if updates.installation == .busy { return loc("Finish the current session before updating.") }
        if updates.installation == .failed && updates.transfer == .idle {
            return loc("Update failed. Try again or check the release on GitHub.")
        }
        switch updates.transfer {
        case .ready:
            return loc("Quit iPadCast, then drag the new app to Applications and choose Replace.")
        case .failed(.checksum): return loc("ZIP verification failed. Download a fresh copy.")
        case .failed(.save): return loc("Check Downloads access and free space, then try again.")
        case .failed(.network): return loc("Download failed. Try again or use the release page.")
        case .failed(.archive): return loc("Couldn’t verify the app. Prepare the update again or visit GitHub.")
        default: return nil
        }
    }

    @ViewBuilder private var updateActions: some View {
        switch updates.state {
        case .checking:
            ProgressView().controlSize(.small).accessibilityHidden(true)
        case .available(let release):
            if release.hasArchive && !updates.cameraEnabled {
                switch updates.transfer {
                case .idle, .failed:
                    if !updates.installation.running {
                        Button(loc("Release Notes")) { openURL(release.page) }.buttonStyle(.link)
                    }
                    InstallUpdateButton().liquidButton(prominent: true)
                    if updates.installation == .failed {
                        SymbolButton(loc("Prepare Update"), "arrow.down.circle") {
                            Task { await updates.prepare(using: UpdateInstaller.download) }
                        }
                    }
                case .downloading:
                    ProgressView(loc("Preparing update…")).controlSize(.small)
                case .verifying:
                    ProgressView(loc("Checking app…")).controlSize(.small)
                case .ready:
                    Button(loc("Show in Finder")) {
                        Task {
                            await updates.reveal(verify: UpdateInstaller.verify) { app in
                                NSWorkspace.shared.activateFileViewerSelecting([app])
                            }
                        }
                    }
                    .liquidButton(prominent: true)
                }
            } else if updates.cameraEnabled, let archive = release.download, release.sha256 != nil {
                Button(loc("Release Notes")) { openURL(release.page) }.buttonStyle(.link)
                Button(loc("Download Camera ZIP")) { openURL(archive) }.liquidButton(prominent: true)
            } else {
                Button(loc("View Release on GitHub")) { openURL(release.page) }
                    .liquidButton(prominent: true)
            }
        case .failed:
            Button(loc("View Release on GitHub")) { openURL(UpdateChecker.latestPage) }.buttonStyle(.link)
            Button(loc("Try Again")) { Task { await updates.check() } }
        case .idle, .upToDate:
            Button(loc("Check for Updates")) { Task { await updates.check() } }
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if !changed {
                if engine.testing {
                    Button(loc("Exit Test Card")) { engine.toggleTest() }.disabled(recorder.usesMirror)
                } else {
                    Button(engine.enabled ? loc("Turn Receiver Off") : loc("Start Receiver")) {
                        engine.toggle()
                    }
                    .disabled(!engine.videoAvailable || recorder.usesMirror)
                }
            }
            Spacer(minLength: 8)
            Button(changed ? loc("Cancel") : loc("Close")) { dismiss() }
                .keyboardShortcut(.cancelAction)
            if changed {
                Button(willRestart ? loc("Apply and Restart Receiver") : loc("Apply Changes")) {
                    if checksAtLaunch != updates.checksAtLaunch { updates.checksAtLaunch = checksAtLaunch }
                    if meter != savedMeter { savedMeter = meter }
                    if language != loc.choice { loc.choice = language }
                    engine.apply(options)
                    dismiss()
                }
                .liquidButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(invalidName || (recorder.usesMirror && options != engine.options))
            }
        }
        .liquidButton()
        .smoothChange(changed)
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }
}

struct VideoQualityMenu: View {
    @EnvironmentObject private var loc: Language
    @Binding var options: Options
    @State private var advanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(loc("Video Quality")).sectionHeading()
                Spacer()
                SymbolButton(loc("Allow HEVC when available"), advanced ? "chevron.up" : "ellipsis") {
                    advanced.toggle()
                }
                .accessibilityAddTraits(advanced ? .isSelected : [])
            }
            GlassSegments(title: loc("Resolution"), selection: $options.size,
                          options: Size.allCases.map { GlassOption($0, $0.title) })
            GlassSegments(title: loc("Frame Rate"), selection: $options.fps, options: [
                GlassOption(Int32(30), "30 fps"), GlassOption(Int32(60), "60 fps")
            ])
            if advanced {
                Toggle(loc("Allow HEVC when available"), isOn: $options.hevc)
                    .toggleStyle(PanelSwitchStyle()).padding(.top, 4)
            }
        }
        .padding(16).frame(width: 292)
    }
}

private struct ReleaseSummary: View {
    @EnvironmentObject private var loc: Language
    let release: UpdateChecker.Release
    @State private var summary: String?

    var body: some View {
        VStack(alignment: .leading) {
            if let summary { Text(verbatim: summary).supportingText() }
        }
        .task(id: release) {
            summary = nil
            let text = await release.summary(for: loc.locale.identifier)
            if !Task.isCancelled { summary = text }
        }
    }
}

/// The same explicit action is available in Settings and on the idle toolbar.
struct InstallUpdateButton: View {
    @EnvironmentObject private var updates: UpdateChecker
    @EnvironmentObject private var loc: Language

    var body: some View {
        if updates.installation.running {
            ProgressView(progress).controlSize(.small)
        } else {
            Button(loc("Update & Restart")) { updates.install() }
                .disabled(updates.editingSettings)
        }
    }

    private var progress: String {
        switch updates.installation {
        case .checking: return loc("Checking for updates…")
        case .downloading: return loc("Downloading update…")
        case .restarting: return loc("Restarting…")
        default: return loc("Preparing update…")
        }
    }
}
