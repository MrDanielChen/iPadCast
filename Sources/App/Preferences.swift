import AppKit
import SwiftUI

struct Preferences: View {
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var recorder: LocalRecorder
    @EnvironmentObject var obs: OBSController
    @EnvironmentObject var loc: Language
    @EnvironmentObject var updates: UpdateChecker
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var options: Options
    @FocusState private var editingName: Bool
    @State private var selection = "auto"

    private var invalidName: Bool { options.customName.utf8.count > 50 }
    private var willRestart: Bool { engine.enabled && !engine.testing && options != engine.options }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(loc("Settings"))
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: versionStatus)
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                updateActions
            }
            .padding(.horizontal, 26)
            .padding(.top, 22)
            .padding(.bottom, 8)

            if let notice = updateNotice {
                Text(verbatim: notice)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 26).padding(.bottom, 8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    language
                    Divider()
                    receiver.disabled(recorder.usesMirror)
                    Divider()
                    video.disabled(recorder.usesMirror)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 26)
                .padding(.top, 12)
                .padding(.bottom, 18)
            }
            .scrollBounceBehavior(.basedOnSize)

            Divider().padding(.horizontal, 26)
            actions
        }
        .frame(width: 524, height: 556)
        .background { CastBackdrop() }
        .onAppear { selection = loc.choice }
    }

    private var versionStatus: String {
        let installed = "iPadCast \(updates.installedVersion)"
        switch updates.state {
        case .idle, .checking: return installed
        case .upToDate: return installed + " · " + loc("Up to date")
        case .available(let release): return installed + " → " + release.version
        case .failed: return installed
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
            ProgressView(loc("Checking for updates…")).controlSize(.small)
        case .available(let release):
            if release.hasInstaller {
                switch updates.transfer {
                case .idle, .failed:
                    Button(loc("Release Notes")) { openURL(release.page) }.buttonStyle(.link)
                    Button(loc("Download Update")) {
                        Task { await updates.download(using: UpdateInstaller.download) }
                    }
                    .buttonStyle(CapsuleActionStyle(prominent: true))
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
                    .buttonStyle(CapsuleActionStyle(prominent: true))
                }
            } else {
                Button(loc("View Release on GitHub")) { openURL(release.page) }
                    .buttonStyle(CapsuleActionStyle(prominent: true))
            }
        case .failed:
            Button(loc("View Release on GitHub")) { openURL(UpdateChecker.latestPage) }.buttonStyle(.link)
            Button(loc("Try Again")) { Task { await updates.check() } }.buttonStyle(CapsuleActionStyle())
        case .idle, .upToDate:
            Button(loc("Check for Updates")) { Task { await updates.check() } }.buttonStyle(CapsuleActionStyle())
        }
    }

    private var language: some View {
        row(loc("Language")) {
            Picker(loc("Language"), selection: $selection) {
                Text(loc("System default")).tag("auto")
                Divider()
                Text("English").tag("en")
                Text(verbatim: loc.nativeName("zh-HK")).tag("zh-HK")
                Text(verbatim: loc.nativeName("zh-Hans")).tag("zh-Hans")
            }
            .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless)
            .padding(.horizontal, 10).frame(height: 30)
            .background(.primary.opacity(0.075), in: Capsule())
        }
    }

    private var receiver: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(loc("Receiver"))
            row(loc("Receiver name")) {
                TextField(loc("Receiver name"), text: $options.customName, prompt: Text(verbatim: macName()))
                    .textFieldStyle(.plain)
                    .accessibilityLabel(loc("Receiver name"))
                    .focused($editingName)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(.primary.opacity(0.075), in: Capsule())
                    .overlay {
                        if editingName { Capsule().strokeBorder(Color.accentColor, lineWidth: 2) }
                    }
                    .help(loc("Leave blank to use the Mac’s computer name."))
            }
            if invalidName {
                Label(loc("Use 50 bytes or fewer for the receiver name."), systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            row(loc("Connection")) {
                segments(Policy.allCases, selection: $options.policy) { loc($0.rawValue) }
            }
            // Reserve a second line so switching the route doesn't move the video controls.
            Text(connectionHint)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: options.policy)
        }
    }

    private var connectionHint: String {
        switch options.policy {
        case .auto: return loc("If USB disconnects, this Mac switches to Wi-Fi. You may need to select it again on your iPad.")
        case .wifi: return loc("Keep both devices on the same Wi-Fi network.")
        case .usb: return loc("Connect your iPad by USB")
        }
    }

    private var video: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(loc("Video Quality"))
            row(loc("Resolution")) {
                segments(Size.allCases, selection: $options.size) { $0.title }
            }
            row(loc("Frame rate")) {
                segments([30, 60], selection: $options.fps) { "\($0) fps" }
            }
            Toggle(isOn: $options.hevc) {
                Text(loc("Allow HEVC when available"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            Text(willRestart ? loc("Applying these changes restarts the receiver.") :
                    loc("The iPad chooses the final resolution and frame rate."))
                .font(.callout)
                .foregroundStyle(willRestart ? Color.primary : .secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: willRestart)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .frame(width: 130, alignment: .leading)
                .accessibilityHidden(true)
            control()
                .accessibilityElement(children: .contain)
                .accessibilityLabel(title)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func segments<T: Hashable>(_ values: [T], selection: Binding<T>,
                                       title: (T) -> String) -> some View {
        CapsulePicker(values: values, titles: values.map(title), selection: selection)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button(engine.enabled ? loc("Turn receiver off") : loc("Start receiver")) {
                engine.toggle()
                dismiss()
            }
            .disabled(recorder.usesMirror)
            Spacer()
            Button(loc("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(loc("Apply")) {
                loc.choice = selection
                engine.apply(options)
                dismiss()
            }
            .buttonStyle(CapsuleActionStyle(prominent: true))
            .keyboardShortcut(.defaultAction)
            .disabled(invalidName || (recorder.usesMirror && options != engine.options))
        }
        .buttonStyle(CapsuleActionStyle())
        .padding(.horizontal, 26)
        .padding(.vertical, 16)
    }
}

/// A moving selection makes changes visible without shifting adjacent rows.
private struct CapsulePicker<Value: Hashable>: View {
    let values: [Value]
    let titles: [String]
    @Binding var selection: Value
    @Namespace private var movement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Value?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(values.indices, id: \.self) { index in
                let value = values[index]
                let active = selection == value
                Button { selection = value } label: {
                    Text(titles[index]).font(.callout.weight(active ? .semibold : .regular))
                        .lineLimit(1).frame(maxWidth: .infinity, minHeight: 26)
                        .contentShape(Capsule())
                        .background {
                            if active {
                                Capsule()
                                    .fill(scheme == .dark ? Color(white: 0.38) : .white)
                                    .overlay {
                                        if contrast == .increased { Capsule().strokeBorder(.primary) }
                                    }
                                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "selection", in: movement)
                            }
                        }
                }
                .buttonStyle(.plain)
                .focused($focused, equals: value)
                .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
                    let next = index + (key.key == .leftArrow ? -1 : 1)
                    guard values.indices.contains(next) else { return .ignored }
                    selection = values[next]
                    focused = selection
                    return .handled
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.primary.opacity(0.085), in: Capsule())
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.92), value: selection)
    }
}
