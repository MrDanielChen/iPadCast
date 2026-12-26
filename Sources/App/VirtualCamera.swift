import Combine
import Foundation
import SystemExtensions

/// Installation and sharing are deliberately separate. A system approval (or
/// a late completion after a disconnect) must never start sending a picture.
@MainActor
final class VirtualCamera: NSObject, ObservableObject, @preconcurrency OSSystemExtensionRequestDelegate {
    enum State {
        case unavailable, setup, checking, disabled, enabling, approval, removing, reboot, ready, starting, live
        var sharing: Bool { self == .starting || self == .live }
    }

    nonisolated static let identifier: String? = {
        guard let host = Bundle.main.bundleIdentifier else { return nil }
        let identifier = host + ".Camera"
        let path = "Contents/Library/SystemExtensions/\(identifier).systemextension"
        guard FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appendingPathComponent(path).path)
        else { return nil }
        return identifier
    }()

    @Published private(set) var state: State
    @Published private(set) var failure: String?
    private var request: OSSystemExtensionRequest?
    private var generation = 0
    private let frames: CameraFrames?
    private let writer: CameraWriter
    private let extensionID: String?
    var external: Bool { extensionID == nil }
    private let probe: @Sendable () -> Bool
    private let submitRequest: (OSSystemExtensionRequest) -> Void

    init(frames: CameraFrames?, writer: CameraWriter? = nil, extensionID: String? = VirtualCamera.identifier,
         probe: @escaping @Sendable () -> Bool = { CameraSink(target: .virtualCamera4Mac).destination() != nil },
         submitRequest: @escaping (OSSystemExtensionRequest) -> Void = { OSSystemExtensionManager.shared.submitRequest($0) }) {
        let target: CameraTarget = extensionID == nil ? .virtualCamera4Mac : .embedded
        self.writer = writer ?? CameraWriter(sink: CameraSink(target: target))
        self.probe = probe
        self.extensionID = extensionID
        self.submitRequest = submitRequest
        self.frames = frames
        state = frames == nil ? .unavailable : extensionID == nil ? .setup : .disabled
        super.init()
    }

    func check() {
        if external {
            guard state == .setup || state == .ready else { return }
            // Only the separately signed host can request extension approval.
            // A check here only discovers its output queue.
            state = .checking
            Task { [weak self, probe] in
                let found = await Task.detached(priority: .userInitiated, operation: probe).value
                guard let self, self.state == .checking else { return }
                self.state = found ? .ready : .setup
                if !found { self.failure = nil }
            }
            return
        }
        guard let id = extensionID, state == .ready || state == .disabled else { return }
        state = .checking
        submit(.propertiesRequest(forExtensionWithIdentifier: id, queue: .main))
    }

    func enable() {
        guard let id = extensionID, state == .disabled else { return }
        failure = nil
        state = .enabling
        submit(.activationRequest(forExtensionWithIdentifier: id, queue: .main))
    }

    func remove() {
        guard let id = extensionID, state == .ready else { return }
        failure = nil
        state = .removing
        submit(.deactivationRequest(forExtensionWithIdentifier: id, queue: .main))
    }

    private func submit(_ next: OSSystemExtensionRequest) {
        request = next
        next.delegate = self
        submitRequest(next)
    }

    func request(_ request: OSSystemExtensionRequest, foundProperties properties: [OSSystemExtensionProperties]) {
        guard request === self.request, state == .checking else { return }
        self.request = nil
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        state = properties.contains {
            $0.isEnabled && !$0.isUninstalling && $0.bundleVersion == version
        } ? .ready : .disabled
    }

    func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
                 withExtension replacement: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction {
        guard request === self.request,
              replacement.bundleVersion.compare(existing.bundleVersion, options: .numeric) != .orderedAscending
        else { return .cancel }
        return .replace
    }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        if request === self.request && state == .enabling { state = .approval }
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        guard request === self.request else { return }
        self.request = nil
        if result == .willCompleteAfterReboot { state = .reboot }
        else { state = state == .removing || state == .checking ? .disabled : .ready }
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        guard request === self.request else { return }
        self.request = nil
        failure = error.localizedDescription
        state = state == .removing ? .ready : .disabled
    }

    func start() {
        guard state == .ready, let frames, frames.read() != nil else { return }
        failure = nil
        state = .starting
        generation += 1
        let token = generation
        writer.start(frames: frames) { [weak self] running in
            DispatchQueue.main.async {
                guard let self, token == self.generation else { return }
                self.state = running ? .live : .ready
                if !running {
                    self.failure = self.external
                        ? "Couldn’t send video to VirtualCamera4Mac. Check the extension and stop any other video source before retrying."
                        : "Camera output stopped. Check the extension in System Settings and try again."
                    if self.external { self.check() }
                }
            }
        }
    }

    func stop() {
        guard state.sharing else { return }
        generation += 1
        writer.stop()
        state = .ready
    }

    func sourceEnded() {
        stop()
        frames?.set(nil)
    }
}
