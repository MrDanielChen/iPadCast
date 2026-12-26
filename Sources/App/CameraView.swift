import SwiftUI

struct CameraButton: View {
    @EnvironmentObject var loc: Language
    @ObservedObject var camera: VirtualCamera
    @Binding var showingCamera: Bool

    var body: some View {
        let sharing = camera.state.sharing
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc("Virtual Camera")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: camera.external ? "VirtualCamera4Mac · 1080p · 30 fps" : "iPadCast Camera · 1080p · 30 fps")
                        .foregroundStyle(.secondary)
                }
            }
            status.fixedSize(horizontal: false, vertical: true)
            if let failure = camera.failure {
                Label(loc(failure), systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if camera.state == .setup {
                    Button(loc("Check Again")) { refresh() }
                } else if camera.state == .ready && !camera.external {
                    Button(loc("Remove Camera…"), role: .destructive) { confirmingRemoval = true }
                        .confirmationDialog(loc("Remove iPadCast Camera from this Mac?"), isPresented: $confirmingRemoval) {
                            Button(loc("Remove Camera"), role: .destructive) { camera.remove() }
                            Button(loc("Cancel"), role: .cancel) {}
                        }
                }
                Spacer()
                Button(loc("Done")) { dismiss() }.keyboardShortcut(.cancelAction)
                action
            }
        }
        .padding(24).frame(width: 480)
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
                    Text(loc("Choose Install / Activate from the VirtualCamera4Mac menu bar icon. Allow the extension in System Settings. If the camera is still missing, quit and reopen iPadCast."))
                    Button(loc("Open System Settings")) { openSettings() }.buttonStyle(.link)
                }
            } else {
                Text(loc("Move VirtualCamera4Mac to Applications to set up this camera. You can find it on the iPadCast disk image or download it separately."))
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
                if camera.external {
                    Text(loc("Select VirtualCamera4Mac in your call. Choose a microphone separately."))
                } else {
                    Text(loc("Share the mirror with apps that use iPadCast Camera. Only video is sent. Choose a microphone separately in your call."))
                }
            } else {
                Text(loc("Mirror your iPad or show the test card before starting the camera."))
            }
        case .starting:
            ProgressView(loc("Starting camera…")).controlSize(.small)
        case .live:
            if camera.external {
                Text(loc("Sharing video through VirtualCamera4Mac. Disconnecting the mirror stops sharing."))
            } else {
                Text(loc("Sharing video. Select iPadCast Camera in your call. Sharing stops when the mirror disconnects."))
            }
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
                }.buttonStyle(.borderedProminent)
            } else {
                SwiftUI.Link(loc("Get VirtualCamera4Mac"), destination: URL(string: "https://github.com/m96-chan/VirtualCamera4Mac/releases/tag/v0.0.7")!)
            }
        case .disabled:
            Button(loc("Enable Camera")) { camera.enable() }.buttonStyle(.borderedProminent)
        case .approval:
            Button(loc("Open System Settings")) { openSettings() }
        case .ready:
            Button(loc("Start Virtual Camera")) { camera.start() }
                .buttonStyle(.borderedProminent).disabled(!engine.canSharePicture)
        case .starting, .live:
            Button(loc("Stop Virtual Camera")) { camera.stop() }
        default: EmptyView()
        }
    }
}
