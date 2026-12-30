import Foundation

enum ReceiverStatus: Equatable {
    case starting, paused, receiving, message(String)

    var title: String {
        switch self {
        case .starting: return "Starting receiver"
        case .paused: return "iPad paused mirroring."
        case .receiving: return "Receiving video"
        case .message(let value): return value
        }
    }
}

enum Size: Int32, CaseIterable {
    case hd = 1080, qhd = 1440, uhd = 2160
    var width: Int32 { rawValue / 9 * 16 }
    var title: String { self == .uhd ? "4K" : "\(rawValue)p" }
}

struct Options: Equatable {
    var customName: String = ""
    var policy: Policy = .auto
    var size: Size = .qhd
    var fps: Int32 = 30
    var hevc = true

    var requestedFormat: String { "\(size.title) · \(fps) fps" }

    static func load() -> Self {
        let d = UserDefaults.standard
        return Options(customName: d.string(forKey: "receiverName") ?? "", policy: Policy(rawValue: d.string(forKey: "policy") ?? "") ?? .auto,
                       size: Size(rawValue: Int32(clamping: d.integer(forKey: "height"))) ?? .qhd,
                       fps: d.integer(forKey: "fps") == 60 ? 60 : 30, hevc: d.object(forKey: "hevc") as? Bool ?? true)
    }
    func save() {
        let d = UserDefaults.standard
        d.set(customName, forKey: "receiverName")
        d.set(policy.rawValue, forKey: "policy")
        d.set(Int(size.rawValue), forKey: "height")
        d.set(Int(fps), forKey: "fps")
        d.set(hevc, forKey: "hevc")
    }
}

struct Metrics {
    var pictureSize: CGSize = .zero
    var dimensions: String { "\(Int(pictureSize.width)) × \(Int(pictureSize.height))" }
    var codec = ""
    var fps = 0.0
    var mbps = 0.0
    var drops: UInt64 = 0
    var errors: UInt64 = 0
    var client = false
    var frames: UInt64 = 0
    var stale = false
}
