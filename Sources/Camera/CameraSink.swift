import CoreMediaIO
import Foundation

protocol CameraDestination: AnyObject {
    func open() -> Bool
    var hasSpace: Bool { get }
    func send(_ sample: CMSampleBuffer) -> Bool
    func close()
}

/// Use exactly one device per build. Never fall back to another virtual
/// camera or to a physical input when the intended device disappears.
enum CameraTarget: Sendable {
    case embedded, virtualCamera4Mac

    var deviceID: UUID {
        switch self {
        case .embedded: return CameraVideo.deviceID
        case .virtualCamera4Mac: return UUID(uuidString: "B9E1C0F2-6A2E-4B7D-9C3A-2F1E7D4A5C6B")!
        }
    }

    var inputName: String {
        self == .embedded ? CameraVideo.inputName : "VirtualCamera4Mac.Input"
    }

    func matches(uid: String, name: String?) -> Bool {
        UUID(uuidString: uid) == deviceID && (self == .embedded || name == "VirtualCamera4Mac")
    }
}

/// CMIO's direction here is from the app's perspective (0 = output).
final class CameraSink: CameraDestination {
    private let target: CameraTarget
    private var device = CMIODeviceID(0)
    private var stream = CMIOStreamID(0)
    private var buffers: CMSimpleQueue?

    init(target: CameraTarget = .embedded) { self.target = target }

    private func address(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: selector, mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private func ids(_ object: CMIOObjectID, _ selector: CMIOObjectPropertySelector) -> [CMIOObjectID] {
        var property = address(selector)
        var size: UInt32 = 0, used: UInt32 = 0
        let stride = UInt32(MemoryLayout<CMIOObjectID>.stride)
        guard CMIOObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr,
              size > 0, size % stride == 0 else { return [] }
        var result = [CMIOObjectID](repeating: 0, count: Int(size / stride))
        let status = result.withUnsafeMutableBytes {
            CMIOObjectGetPropertyData(object, &property, 0, nil, size, &used, $0.baseAddress!)
        }
        guard status == noErr, used <= size else { return [] }
        return Array(result.prefix(Int(used / stride)))
    }

    private func string(_ id: CMIOObjectID, _ selector: CMIOObjectPropertySelector) -> String? {
        var property = address(selector)
        var value: Unmanaged<CFString>?
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout.size(ofValue: value))
        guard CMIOObjectGetPropertyData(id, &property, 0, nil, size, &used, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private func isCamera(_ id: CMIOObjectID) -> Bool {
        guard let uid = string(id, CMIOObjectPropertySelector(kCMIODevicePropertyDeviceUID)) else { return false }
        guard UUID(uuidString: uid) == target.deviceID else { return false }
        return target.matches(uid: uid, name: string(id, CMIOObjectPropertySelector(kCMIOObjectPropertyName)))
    }

    private func isOutput(_ id: CMIOObjectID) -> Bool {
        var property = address(CMIOObjectPropertySelector(kCMIOStreamPropertyDirection))
        var direction: UInt32 = 1, used: UInt32 = 0
        let size = UInt32(MemoryLayout.size(ofValue: direction))
        return CMIOObjectGetPropertyData(id, &property, 0, nil, size, &used, &direction) == noErr &&
            used == size && direction == 0
    }

    /// Discovery is read-only. Never connect or start sending during setup.
    func destination() -> (CMIODeviceID, CMIOStreamID)? {
        guard let camera = ids(CMIOObjectID(kCMIOObjectSystemObject), CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
                .first(where: isCamera) else { return nil }
        let streams = ids(camera, CMIOObjectPropertySelector(kCMIODevicePropertyStreams))
        if let named = streams.first(where: { string($0, CMIOObjectPropertySelector(kCMIOObjectPropertyName)) == target.inputName }) {
            return (camera, named)
        }
        // Some CMIO versions expose only direction on the stream object.
        let outputs = streams.filter(isOutput)
        guard outputs.count == 1 else { return nil }
        return (camera, outputs[0])
    }

    func open() -> Bool {
        guard let (camera, sink) = destination() else { return false }
        var queue: Unmanaged<CMSimpleQueue>?
        guard CMIOStreamCopyBufferQueue(sink, { _, _, _ in }, nil, &queue) == noErr,
              let queue = queue?.takeRetainedValue(),
              CMIODeviceStartStream(camera, sink) == noErr else { return false }
        device = camera
        stream = sink
        buffers = queue
        return true
    }

    var hasSpace: Bool {
        guard let buffers else { return false }
        return CMSimpleQueueGetCount(buffers) < CMSimpleQueueGetCapacity(buffers)
    }

    func send(_ sample: CMSampleBuffer) -> Bool {
        guard let buffers, hasSpace else { return false }
        // The CMIO consumer takes ownership only on successful enqueue.
        let reference = Unmanaged.passRetained(sample)
        guard CMSimpleQueueEnqueue(buffers, element: reference.toOpaque()) == noErr else {
            reference.release()
            return false
        }
        return true
    }

    func close() {
        guard let buffers else { return }
        if CMIODeviceStopStream(device, stream) == noErr {
            // The queue itself does not release leftover elements.
            while let entry = CMSimpleQueueDequeue(buffers) {
                Unmanaged<CMSampleBuffer>.fromOpaque(entry).release()
            }
        }
        self.buffers = nil
    }
}
