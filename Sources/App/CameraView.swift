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

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: camera.state.sharing ? "video.fill" : "video")
                    .font(.title).foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc("Virtual Camera")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: "iPadCast Camera · 1080p · 30 fps").foregroundStyle(.secondary)
                }
            }
            status.fixedSize(horizontal: false, vertical: true)
            if let failure = camera.failure {
                Label(loc(failure), systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                if camera.state == .ready {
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
        .padding(24).frame(width: 450)
        .onAppear { camera.check() }
    }

    @ViewBuilder private var status: some View {
        switch camera.state {
        case .unavailable:
            Text(loc("This build doesn’t include the signed camera extension. Install a camera-enabled build to use this feature."))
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
                Text(loc("Share the mirror with apps that use iPadCast Camera. Only video is sent. Choose a microphone separately in your call."))
            } else {
                Text(loc("Mirror your iPad or show the test card before starting the camera."))
            }
        case .starting:
            ProgressView(loc("Starting camera…")).controlSize(.small)
        case .live:
            Text(loc("Sharing video. Select iPadCast Camera in your call. Sharing stops when the mirror disconnects."))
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
