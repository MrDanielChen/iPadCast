import AppKit
import SwiftUI

struct Preferences: View {
    static let windowSize = CGSize(width: 500, height: 324)

    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var loc: Language
    @EnvironmentObject private var updates: UpdateChecker
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State var options: Options
    @State private var language = "auto"

    private var invalidName: Bool { options.customName.utf8.count > 50 }
    private var changed: Bool { options != engine.options || language != loc.choice }
    private var willDisconnect: Bool { willRestart && (engine.active || !engine.pin.isEmpty) }
    private var willRestart: Bool { engine.enabled && !engine.testing && options != engine.options }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                receiver.disabled(recorder.usesMirror)
                Section {
                    Picker(loc("Language"), selection: $language) {
                        Text(loc("System default")).tag("auto")
                        Text(verbatim: "English").tag("en")
                        Text(verbatim: loc.nativeName("zh-HK")).tag("zh-HK")
                        Text(verbatim: loc.nativeName("zh-Hans")).tag("zh-Hans")
                    }
                    .pickerStyle(.menu)
                    softwareUpdate
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .smoothChange(invalidName)
            .smoothChange(willDisconnect)

            actions
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .frostedWindow()
        .navigationTitle(loc("iPadCast Settings"))
        .onChange(of: changed) { _, value in updates.editingSettings = value }
        .onDisappear { updates.editingSettings = false }
        .onAppear {
            options = engine.options
            language = loc.choice
        }
    }

    private var receiver: some View {
        Section {
            TextField(loc("Receiver name"), text: $options.customName, prompt: Text(verbatim: macName()))
                .textFieldStyle(.roundedBorder)
                .help(loc("Leave blank to use the Mac’s computer name."))
                .accessibilityHint(loc("Leave blank to use the Mac’s computer name."))
            Picker(loc("Connection"), selection: $options.policy) {
                ForEach(Policy.allCases, id: \.self) { policy in
                    Text(loc(policy.rawValue)).tag(policy)
                }
            }
            .pickerStyle(.menu)
            .help(connectionHint)
            .accessibilityHint(connectionHint)
            video
        } footer: {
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

    private var video: some View {
        let summary = options.requestedFormat + (options.hevc ? "" : " · H.264")
        return LabeledContent(loc("Video Quality")) {
            Menu {
                Picker(loc("Resolution"), selection: $options.size) {
                    ForEach(Size.allCases, id: \.self) { size in
                        Text(verbatim: size.title).tag(size)
                    }
                }
                .pickerStyle(.inline)
                Picker(loc("Frame Rate"), selection: $options.fps) {
                    Text(verbatim: "30 fps").tag(Int32(30))
                    Text(verbatim: "60 fps").tag(Int32(60))
                }
                .pickerStyle(.inline)
                Divider()
                Toggle(loc("Allow HEVC when available"), isOn: $options.hevc)
            } label: {
                Text(verbatim: summary).monospacedDigit()
            }
            .fixedSize()
            .accessibilityLabel(loc("Video Quality"))
            .accessibilityValue(summary)
            .help(loc("The iPad chooses the final resolution and frame rate."))
            .accessibilityHint(loc("The iPad chooses the final resolution and frame rate."))
        }
    }

    private var softwareUpdate: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(verbatim: updateStatus)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .help("iPadCast \(updates.installedVersion)")
                Spacer(minLength: 0)
                updateActions
            }
            if let updateNotice { Text(verbatim: updateNotice).supportingText() }
        }
        .frame(minHeight: 28)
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
                    InstallUpdateButton().buttonStyle(.borderedProminent)
                    if updates.installation == .failed {
                        Menu {
                            Button(loc("Prepare Update")) {
                                Task { await updates.prepare(using: UpdateInstaller.download) }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .fixedSize()
                        .accessibilityLabel(loc("Prepare Update"))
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
                    .buttonStyle(.borderedProminent)
                }
            } else if updates.cameraEnabled, let archive = release.download, release.sha256 != nil {
                Button(loc("Release Notes")) { openURL(release.page) }.buttonStyle(.link)
                Button(loc("Download Camera ZIP")) { openURL(archive) }.buttonStyle(.borderedProminent)
            } else {
                Button(loc("View Release on GitHub")) { openURL(release.page) }
                    .buttonStyle(.borderedProminent)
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
                    loc.choice = language
                    engine.apply(options)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(invalidName || (recorder.usesMirror && options != engine.options))
            }
        }
        .smoothChange(changed)
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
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
