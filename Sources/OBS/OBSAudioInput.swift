import Foundation
import Combine

/// One explicitly selected OBS source. The microphone and iPad share a
/// WebSocket subscription but never share levels, sync offsets or fader edits.
@MainActor
final class OBSAudioInput: ObservableObject {
    enum Issue {
        case missing, muted, faderDown, monitorOnly, noTracks, notRecorded, inputHot, hot, noMeter, silent
        case playbackMuted, playbackDrops
    }
    enum OffsetChange: Equatable {
        case idle, applying, verified(Int), failed(Int)
    }

    let source: SoundSource
    @Published private(set) var name = ""
    @Published private(set) var available = false
    @Published private(set) var muted = false
    @Published private(set) var monitorOnly = false
    @Published private(set) var tracks: [Int]?
    @Published var outputTracks: [Int]?
    var recordedTracks: [Int]? {
        guard let tracks, let outputTracks else { return nil }
        return tracks.filter(outputTracks.contains)
    }
    @Published private(set) var volumeDB: Double?
    @Published private(set) var syncOffset: Int?
    @Published private(set) var offsetChange: OffsetChange = .idle
    @Published private(set) var reading = SoundMeter.Reading()
    @Published private(set) var step: SoundCheck.Step?
    @Published private(set) var report: SoundCheck.Report?
    @Published private(set) var undoDB: Double?
    @Published private(set) var adjusting = false
    @Published private(set) var adjustmentFailed = false

    private weak var link: OBSLink?
    private(set) var session = UUID()
    private(set) var uuid: String?
    private var meter = SoundMeter(now: 0)
    private var check: SoundCheck?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ source: SoundSource) { self.source = source }

    func bind(_ name: String, uuid: String? = nil, link: OBSLink?, available: Bool) {
        guard name != self.name || uuid != self.uuid || link !== self.link || available != self.available else { return }
        session = UUID()
        self.uuid = uuid
        self.link = link
        self.name = name
        self.available = available
        muted = false
        monitorOnly = false
        tracks = nil
        outputTracks = nil
        volumeDB = nil
        syncOffset = nil
        offsetChange = .idle
        undoDB = nil
        adjusting = false
        resetMeter()
        guard available else { return }
        for type in ["Mute", "AudioSyncOffset", "Volume", "AudioTracks", "AudioMonitorType"] {
            request("GetInput" + type) { [weak self] ok, fields in
                if ok { self?.update(fields) }
            }
        }
    }

    func matches(_ data: OBSData) -> Bool {
        if let uuid, let id = data["inputUuid"] as? String { return id == uuid }
        return name == data["inputName"] as? String
    }

    // Ignore replies to an earlier selection, even after switching away and back.
    private func request(_ type: String, _ fields: OBSData = [:], completion: @escaping OBSLink.Completion) {
        var data = fields
        if let uuid { data["inputUuid"] = uuid } else { data["inputName"] = name }
        let token = session
        link?.request(type, data) { [weak self] ok, response in
            guard self?.session == token else { return }
            completion(ok, response)
        }
    }

    func update(_ data: OBSData) {
        if let value = data["inputMuted"] as? Bool, value != muted {
            muted = value
            resetMeter()
        }
        if let value = data["inputAudioSyncOffset"] as? Int, value != syncOffset {
            syncOffset = value
            if offsetChange != .applying { offsetChange = .idle }
        }
        if let value = data["monitorType"] as? String {
            monitorOnly = value == "OBS_MONITORING_TYPE_MONITOR_ONLY"
        } else if let value = data["monitorType"] as? Int {
            monitorOnly = value == 1
        }
        if let values = data["inputAudioTracks"] as? [String: Bool], !values.isEmpty {
            tracks = values.compactMap { $1 ? Int($0) : nil }.sorted()
        }
        if let db = Self.volume(data), abs((volumeDB ?? -200) - db) > 0.01 {
            if volumeDB != nil {
                resetMeter()
                undoDB = nil
            }
            volumeDB = db
        }
    }

    private static func volume(_ data: OBSData) -> Double? {
        if data["inputVolumeMul"] as? Double == 0 { return -100 }
        guard let db = data["inputVolumeDb"] as? Double, (-100...26).contains(db) else { return nil }
        return db
    }

    func resetMeter() {
        meter = SoundMeter(now: now)
        reading = SoundMeter.Reading()
        cancelCheck()
    }

    func sample(_ channels: [[Double]], at now: Double) {
        guard available, !muted, let level = SoundLevel(channels) else { return }
        meter.receive(level, at: now)
        check?.receive(level, at: now)
    }

    func tick(at now: Double) {
        guard available else { return }
        let value = meter.read(at: now)
        if value != reading { reading = value }
        guard let check else { return }
        let next = check.step(at: now)
        if next != step { step = next }
        if next == nil {
            report = check.report()
            self.check = nil
        }
    }

    func issue(recording: Bool, playbackMuted: Bool = false, playing: Bool = false,
               dropped: Bool = false) -> Issue? {
        guard !name.isEmpty else { return nil }
        if !available { return .missing }
        if muted { return .muted }
        if source == .iPad && playbackMuted { return .playbackMuted }
        if monitorOnly { return .monitorOnly }
        if tracks?.isEmpty == true { return .noTracks }
        if recordedTracks?.isEmpty == true { return .notRecorded }
        if volumeDB == -100 { return .faderDown }
        if source == .microphone && reading.inputHot { return .inputHot }
        if reading.hot { return .hot }
        if recording && reading.quiet && (source == .microphone || playing) {
            return reading.db == nil ? .noMeter : .silent
        }
        if source == .iPad && dropped { return .playbackDrops }
        return nil
    }

    func beginCheck() {
        guard available, !muted, !adjusting else { return }
        cancelCheck()
        let test = SoundCheck(source: source, start: now)
        check = test
        step = test.step(at: test.start)
    }

    func cancelCheck() {
        check = nil
        step = nil
        report = nil
        adjustmentFailed = false
    }

    var suggestedDB: Double? {
        guard let volumeDB, let change = report?.adjustment, volumeDB > -100 else { return nil }
        // Keep positive gain conservative even after repeated checks.
        let target = change > 0 ? min(6, volumeDB + change) : max(-100, volumeDB + change)
        guard (target - volumeDB) * change > 0 else { return nil }
        return target
    }

    // Only called from an explicit button. Verify the original fader just
    // before writing, then read it back. Never replay edits across reconnects.
    func adjust(undo: Bool, allowed: @escaping () -> Bool) {
        guard available, !adjusting, !muted, allowed(), let original = volumeDB,
              let target = undo ? undoDB : suggestedDB else { return }
        adjusting = true
        adjustmentFailed = false
        request("GetInputVolume") { [weak self] ok, data in
            guard let self else { return }
            guard ok, allowed(), !self.muted, let actual = Self.volume(data), abs(actual - original) < 0.01,
                  (undo ? self.undoDB : self.suggestedDB) == target else {
                if ok { self.update(data) }
                self.adjusting = false
                self.adjustmentFailed = true
                return
            }
            self.request("SetInputVolume", ["inputVolumeDb": target]) { [weak self] accepted, _ in
                guard let self else { return }
                self.request("GetInputVolume") { [weak self] ok, data in
                    guard let self else { return }
                    self.adjusting = false
                    if ok { self.update(data) }
                    guard accepted, ok, let db = Self.volume(data), abs(db - target) < 0.01 else {
                        self.adjustmentFailed = true
                        return
                    }
                    self.undoDB = undo ? nil : original
                }
            }
        }
    }

    func setOffset(_ ms: Int) {
        guard link != nil, offsetChange != .applying else { return }
        offsetChange = .applying
        request("SetInputAudioSyncOffset", ["inputAudioSyncOffset": ms]) { [weak self] accepted, _ in
            self?.request("GetInputAudioSyncOffset") { [weak self] ok, data in
                guard let self else { return }
                if ok { self.update(data) }
                let confirmed = accepted && ok && data["inputAudioSyncOffset"] as? Int == ms
                self.offsetChange = confirmed ? .verified(ms) : .failed(ms)
            }
        }
    }
}
