import Foundation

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

    private enum Key {
        static let name = "receiverName"
        static let policy = "policy"
        static let height = "height"
        static let fps = "fps"
        static let hevc = "hevc"
    }

    static func load() -> Self {
        let d = UserDefaults.standard
        return Options(customName: d.string(forKey: Key.name) ?? "", policy: Policy(rawValue: d.string(forKey: Key.policy) ?? "") ?? .auto,
                       size: Size(rawValue: Int32(clamping: d.integer(forKey: Key.height))) ?? .qhd,
                       fps: d.integer(forKey: Key.fps) == 60 ? 60 : 30, hevc: d.object(forKey: Key.hevc) as? Bool ?? true)
    }
    func save() {
        let d = UserDefaults.standard
        d.set(customName, forKey: Key.name)
        d.set(policy.rawValue, forKey: Key.policy)
        d.set(Int(size.rawValue), forKey: Key.height)
        d.set(Int(fps), forKey: Key.fps)
        d.set(hevc, forKey: Key.hevc)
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
    var hardware = false
    var frames: UInt64 = 0
    var stale = false
}
