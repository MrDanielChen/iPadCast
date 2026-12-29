import SwiftUI

struct CameraButton: View {
    @EnvironmentObject var loc: Language
    @ObservedObject var camera: VirtualCamera
    @Binding var showingCamera: Bool

    let hasPicture: Bool

    var body: some View {
        let sharing = camera.state.sharing
        if hasPicture || sharing || camera.failure != nil {
            let label = sharing ? loc("Stop Virtual Camera") : loc("Virtual Camera…")
            Button {
                if sharing { camera.stop() }
                else { showingCamera = true }
            } label: {
                Label(label, systemImage: sharing ? "video.fill" : camera.failure == nil ? "video" : "exclamationmark.triangle")
                    .foregroundStyle(sharing ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            }
            .help(label)
            .accessibilityAddTraits(sharing ? .isSelected : [])
        }
    }
}

struct CameraMenu: View {
    @ObservedObject var camera: VirtualCamera
    @ObservedObject var loc: Language
    @Binding var showingCamera: Bool

    var body: some View {
        if camera.state.sharing {
            Button(loc("Stop Virtual Camera")) { camera.stop() }
        }
        Button(loc("Virtual Camera…")) { showingCamera = true }
    }
}

struct CameraView: View {
    @EnvironmentObject var loc: Language
    @EnvironmentObject var engine: Engine
    @EnvironmentObject private var obs: OBSController
    @EnvironmentObject private var recorder: LocalRecorder
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var camera: VirtualCamera
    @State private var confirmingRemoval = false
    @State private var helperInstalled = false
    private let helper = URL(fileURLWithPath: "/Applications/VirtualCamera4Mac.app")

    private func refresh() {
        if camera.external {
            helperInstalled = Bundle(url: helper)?.bundleIdentifier == "io.github.m96chan.VirtualCamera4Mac"
        }
        camera.check()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: camera.state.sharing ? "video.fill" : "video")
                    .font(.title).foregroundStyle(.tint).accessibilityHidden(true)
                Text(verbatim: camera.external ? "VirtualCamera4Mac" : "iPadCast Camera")
                    .font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    .help("1080p · 30 fps")
                Spacer()
                SymbolButton(loc("Close"), "xmark") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            // The asynchronous device check briefly replaces the status
            // and hides the action. Keep the sheet steady during that probe.
            status.fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 20, alignment: .leading)
            if let failure = camera.failure {
                Label(loc(failure), systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if camera.state == .setup {
                    SymbolButton(loc("Check Again"), "arrow.clockwise") { refresh() }
                } else if camera.state == .ready && !camera.external {
                    Button(loc("Remove Camera…"), role: .destructive) { confirmingRemoval = true }
                        .confirmationDialog(loc("Remove iPadCast Camera from this Mac?"), isPresented: $confirmingRemoval) {
                            Button(loc("Remove Camera"), role: .destructive) { camera.remove() }
                            Button(loc("Cancel"), role: .cancel) {}
                        }
                }
                Spacer()
                action
            }
            .frame(minHeight: 28)
        }
        .padding(20).frame(width: 410)
        .liquidButton()
        .frostedWindow()
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if camera.external && !camera.state.sharing { refresh() }
        }
    }

    @ViewBuilder private var status: some View {
        switch camera.state {
        case .unavailable:
            Text(loc("This build doesn’t include the signed camera extension. Install a camera-enabled build to use this feature."))
        case .setup:
            if helperInstalled {
                VStack(alignment: .leading, spacing: 8) {
                    Text(loc("Choose Install / Activate in the menu bar, then approve the extension in System Settings."))
                    Button(loc("Open System Settings")) { openSettings() }.buttonStyle(.link)
                }
            } else {
                Text(loc("Move VirtualCamera4Mac to Applications and open it."))
            }
        case .checking, .enabling, .removing:
            ProgressView(loc("Updating camera status…")).controlSize(.small)
        case .disabled:
            Text(loc("Open iPadCast from Applications, then enable the camera extension. You’ll choose when to share your picture."))
        case .approval:
            Text(loc("Allow the iPadCast camera extension in System Settings, then return here."))
        case .reboot:
            Text(loc("Restart your Mac to finish updating the camera extension."))
        case .ready:
            if engine.canSharePicture {
                Text(loc("Choose this camera and a separate microphone in your call."))
            } else {
                Text(loc("Mirror your iPad or show a test card."))
            }
        case .starting:
            ProgressView(loc("Starting camera…")).controlSize(.small)
        case .live:
            Text(loc("Sharing video. Disconnecting the mirror stops sharing."))
        }
    }

    private func openSettings() {
        let pane: String
        if #available(macOS 15, *) {
            pane = "com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.system_extension.cmio.extension-point"
        } else {
            pane = "com.apple.preference.security?General"
        }
        if let url = URL(string: "x-apple.systempreferences:" + pane), NSWorkspace.shared.open(url) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }

    @ViewBuilder private var action: some View {
        switch camera.state {
        case .setup:
            if helperInstalled {
                Button(loc("Open VirtualCamera4Mac")) {
                    NSWorkspace.shared.openApplication(at: helper, configuration: .init())
                }.liquidButton(prominent: true)
            } else {
                SwiftUI.Link(loc("Get VirtualCamera4Mac"), destination: URL(string: "https://github.com/m96-chan/VirtualCamera4Mac/releases/tag/v0.0.7")!)
            }
        case .disabled:
            Button(loc("Enable Camera")) { camera.enable() }.liquidButton(prominent: true)
        case .approval:
            Button(loc("Open System Settings")) { openSettings() }
        case .ready:
            if engine.canSharePicture {
                Button(loc("Start Virtual Camera")) { camera.start() }.liquidButton(prominent: true)
            } else if engine.canShowTestCard && !engine.testing {
                Button(loc("Show Test Card")) { engine.toggleTest() }
                    .disabled(obs.recording || recorder.usesMirror)
            }
        case .starting, .live:
            Button(loc("Stop Virtual Camera")) { camera.stop() }
        default: EmptyView()
        }
    }
}
