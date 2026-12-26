import AppKit
import SwiftUI

struct Preferences: View {
    static let windowSize = CGSize(width: 540, height: 580)

    @EnvironmentObject private var engine: Engine
    @EnvironmentObject private var recorder: LocalRecorder
    @EnvironmentObject private var obs: OBSController
    @EnvironmentObject private var loc: Language
    @EnvironmentObject private var updates: UpdateChecker
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State var options: Options
    @State private var language = "auto"

    private var invalidName: Bool { options.customName.utf8.count > 50 }
    private var changed: Bool { options != engine.options || language != loc.choice }
    private var willRestart: Bool { engine.enabled && !engine.testing && options != engine.options }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    softwareUpdate
                    Picker(loc("Language"), selection: $language) {
                        Text(loc("System default")).tag("auto")
                        Text(verbatim: "English").tag("en")
                        Text(verbatim: loc.nativeName("zh-HK")).tag("zh-HK")
                        Text(verbatim: loc.nativeName("zh-Hans")).tag("zh-Hans")
                    }
                    .pickerStyle(.menu)
                }

                receiver.disabled(recorder.usesMirror)
                video.disabled(recorder.usesMirror)
            }
            .formStyle(.grouped)
            .scrollBounceBehavior(.basedOnSize)

            actions
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .navigationTitle(loc("iPadCast Settings"))
        .onAppear {
            options = engine.options
            language = loc.choice
        }
    }

    private var receiver: some View {
        Section {
            TextField(loc("Name"), text: $options.customName, prompt: Text(verbatim: macName()))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(loc("Receiver name"))
                .help(loc("Leave blank to use the Mac’s computer name."))
            Picker(loc("Connection"), selection: $options.policy) {
                ForEach(Policy.allCases, id: \.self) { policy in
                    Text(loc(policy.rawValue)).tag(policy)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(loc("Receiver"))
        } footer: {
            Group {
                if invalidName {
                    Label(loc("Use 50 bytes or fewer for the receiver name."), systemImage: "exclamationmark.circle")
                        .foregroundStyle(.primary)
                } else {
                    Text(connectionHint).foregroundStyle(.supportingLabel)
                }
            }
            .font(.callout)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var connectionHint: String {
        switch options.policy {
        case .auto: return loc("If USB disconnects, this Mac switches to Wi-Fi. Select it again if needed.")
        case .wifi: return loc("Keep both devices on the same Wi-Fi network.")
        case .usb: return loc("Connect your iPad by USB")
        }
    }

    private var video: some View {
        Section {
            Picker(loc("Resolution"), selection: $options.size) {
                ForEach(Size.allCases, id: \.self) { size in
                    Text(verbatim: size.title).tag(size)
                }
            }
            .pickerStyle(.segmented)
            Picker(loc("Frame Rate"), selection: $options.fps) {
                Text(verbatim: "30 fps").tag(Int32(30))
                Text(verbatim: "60 fps").tag(Int32(60))
            }
            .pickerStyle(.segmented)
            Toggle(isOn: $options.hevc) {
                Text(loc("Allow HEVC when available"))
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .toggleStyle(.checkbox)
        } header: {
            Text(loc("Video"))
        } footer: {
            Group {
                if willRestart && (engine.active || !engine.pin.isEmpty) {
                    Label(loc("Restarting the receiver disconnects your iPad."), systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.primary)
                } else {
                    Text(loc("The iPad chooses the final resolution and frame rate.")).supportingText()
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var softwareUpdate: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "iPadCast \(updates.installedVersion)").monospacedDigit()
                    if let updateStatus { Text(verbatim: updateStatus).supportingText() }
                }
                Spacer(minLength: 0)
                updateActions
            }
            if let updateNotice { Text(verbatim: updateNotice).supportingText() }
        }
        .frame(minHeight: 36)
    }

    private var updateStatus: String? {
        switch updates.state {
        case .idle: return nil
        case .checking: return loc("Checking for updates…")
        case .upToDate: return loc("Up to date")
        case .available(let release): return loc("Version {} is available").replacingOccurrences(of: "{}", with: release.version)
        case .failed: return nil
        }
    }

    private var canInstall: Bool { !recorder.active && !obs.recording }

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
            return loc("Use the camera-enabled ZIP to keep the built-in iPadCast Camera extension. The regular installer removes this extension.")
        }
        switch updates.transfer {
        case .ready:
            return canInstall ? loc("Installer verified. macOS will ask you to confirm installation.") :
                loc("Finish recording or checking sound before installing.")
        case .failed(.checksum): return loc("Installer verification failed. Download a fresh copy.")
        case .failed(.save): return loc("Couldn’t save the installer. Check Downloads access and free space.")
        case .failed(.network): return loc("Download failed. Try again or use the release page.")
        case .failed(.open): return loc("Couldn’t open the installer. Check the installation notes on GitHub.")
        default: return nil
        }
    }

    @ViewBuilder private var updateActions: some View {
        switch updates.state {
        case .checking:
            ProgressView().controlSize(.small).accessibilityHidden(true)
        case .available(let release):
            if release.hasInstaller {
                switch updates.transfer {
                case .idle, .failed:
                    Button(loc("Release Notes")) { openURL(release.page) }.buttonStyle(.link)
                    Button(loc("Download Update")) {
                        Task { await updates.download(using: UpdateInstaller.download) }
                    }
                    .buttonStyle(.borderedProminent)
                case .downloading:
                    ProgressView(loc("Downloading installer…")).controlSize(.small)
                case .verifying:
                    ProgressView(loc("Verifying installer…")).controlSize(.small)
                case .ready(let file):
                    Button(loc("Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }.buttonStyle(.link)
                    Button(loc("Quit & Install…")) {
                        Task {
                            await updates.install(verify: UpdateInstaller.verify, canQuit: { canInstall }) { url in
                                guard NSWorkspace.shared.open(url) else { return false }
                                NSApp.terminate(nil)
                                return true
                            }
                        }
                    }
                    .disabled(!canInstall)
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
            if engine.testing {
                Button(loc("Exit Test Card")) { engine.toggleTest() }.disabled(changed || recorder.usesMirror)
            } else {
                Button(engine.enabled ? loc("Turn Receiver Off") : loc("Start Receiver")) {
                    engine.toggle()
                }
                .disabled(!engine.videoAvailable || changed || recorder.usesMirror)
            }
            Spacer(minLength: 8)
            Button(changed ? loc("Cancel") : loc("Close")) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(willRestart ? loc("Apply and Restart Receiver") : loc("Apply Changes")) {
                loc.choice = language
                engine.apply(options)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!changed || invalidName || (recorder.usesMirror && options != engine.options))
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }
}
