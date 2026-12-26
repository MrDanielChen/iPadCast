import SwiftUI

struct Preferences: View {
    static let windowSize = CGSize(width: 540, height: 580)

    @EnvironmentObject private var engine: Engine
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

                receiver
                video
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
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "iPadCast \(updates.installedVersion)").monospacedDigit()
                if let updateStatus { Text(verbatim: updateStatus).supportingText() }
            }
            Spacer(minLength: 0)
            updateActions
        }
        .frame(minHeight: 36)
    }

    private var updateStatus: String? {
        switch updates.state {
        case .idle: return nil
        case .checking: return loc("Checking for updates…")
        case .upToDate: return loc("Up to date")
        case .available(let release): return loc("Version {} is available").replacingOccurrences(of: "{}", with: release.version)
        case .failed: return loc("Couldn’t check for updates")
        }
    }

    @ViewBuilder private var updateActions: some View {
        switch updates.state {
        case .available(let release):
            if let download = release.download {
                Button(loc("Release Notes")) { openURL(release.page) }
                    .buttonStyle(.link)
                Button(loc("Download Update")) { openURL(download) }
                    .help(loc("Quit iPadCast before installing the update."))
            } else {
                Button(loc("View Release on GitHub")) { openURL(release.page) }
            }
        default:
            if updates.state == .checking {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            }
            Button(loc("Check for Updates")) {
                Task { await updates.check() }
            }
            .disabled(updates.state == .checking)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if engine.testing {
                Button(loc("Exit Test Card")) { engine.toggleTest() }.disabled(changed)
            } else {
                Button(engine.enabled ? loc("Turn Receiver Off") : loc("Start Receiver")) {
                    engine.toggle()
                }
                .disabled(!engine.videoAvailable || changed)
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
            .disabled(!changed || invalidName)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }
}
