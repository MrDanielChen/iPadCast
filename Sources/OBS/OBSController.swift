import Foundation
import Combine

/// OBS is the sole recorder. The optional offline timer only creates marker files.
@MainActor
final class OBSController: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var connecting = false
    @Published private(set) var status = "OBS disconnected"
    @Published private(set) var recording = false
    @Published private(set) var paused = false
    @Published private(set) var localTimer = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var freeGB: Double?
    @Published private(set) var inputs: [String] = []
    private(set) var micSources: [String] = []
    private var inputIDs = [String: String]()
    private var readingTracks = false
    let microphone = OBSAudioInput(.microphone)
    let iPadAudio = OBSAudioInput(.iPad)
    private var audioInputs: [OBSAudioInput] { [microphone, iPadAudio] }
    private var wantsMeter: Bool { audioInputs.contains { !$0.name.isEmpty } }
    @Published private(set) var markers: [OBSMarker] = []
    @Published private(set) var markerFile: URL?
    @Published private(set) var message = ""
    @Published private(set) var busy = false
    var active: Bool { recording || localTimer }

    private let markerDirectory: URL
    private var port = 4455
    private var password = ""
    private var link: OBSLink?
    private var retry: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var backoff = 1
    private var lastStatus = 0.0
    private var lastStats = 0.0
    private var pendingStatus = false
    private var expected: (command: String, deadline: Double)?
    private var started = 0.0
    private var exampleNumber = 0
    private var fallback = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(markerDirectory: URL = OBSMarker.defaultDirectory) {
        self.markerDirectory = markerDirectory
    }

    func connect(port: Int = 4455, password: String) {
        guard !connected, !connecting, !active else { return }
        guard (1...65535).contains(port) else { status = "Use a port from 1 to 65535"; return }
        self.port = port
        self.password = password
        backoff = 1
        message = ""
        openLink()
    }

    func disconnect() {
        retry?.cancel()
        link?.close()
        lostLink("OBS disconnected", retrying: false)
    }

    private func openLink() {
        let link = OBSLink()
        self.link = link
        connecting = true
        status = "Connecting to OBS…"
        link.onReady = { [weak self] in
            guard let self else { return }
            self.status = "Checking recording status…"
            self.readStatus()
            self.readInputs()
            self.readStats()
        }
        link.onClose = { [weak self] reason, retry in self?.lostLink(reason, retrying: retry) }
        link.onEvent = { [weak self] type, fields in self?.event(type, fields) }
        link.open(port: port, password: password, meter: wantsMeter)
        startTicker()
    }

    private func lostLink(_ reason: String, retrying: Bool) {
        link = nil
        connected = false
        connecting = retrying
        pendingStatus = false
        busy = false
        expected = nil
        if recording {
            recording = false
            localTimer = true
            fallback = true
            message = "Connection lost. New markers use estimated times."
        }
        freeGB = nil
        inputs = []
        inputIDs = [:]
        readingTracks = false
        micSources = []
        for input in audioInputs { input.bind(input.name, link: nil, available: false) }
        if retrying {
            let delay = backoff
            backoff = min(15, delay * 2)
            status = "\(reason) · Retrying in \(delay)s"
            retry = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.openLink()
            }
        } else {
            password = ""
            status = reason
            if !active { stopTicker() }
        }
    }

    func startTimer() {
        guard !connected, !connecting, !active else { return }
        resetSession()
        localTimer = true
        fallback = false
        started = now
        paused = false
        elapsed = 0
        message = "Timer only. Start recording separately in OBS."
        startTicker()
    }

    func stopTimer() {
        guard localTimer else { return }
        if !paused { elapsed = now - started }
        localTimer = false
        paused = false
        fallback = false
        if connecting { disconnect() }
        stopTicker()
        message = "Timer stopped. OBS recording is unchanged."
    }

    private func resetSession() {
        exampleNumber = 0
        markers = []
        markerFile = nil
        message = ""
    }

    func mark(_ kind: OBSMarkKind) {
        guard active else { message = "Start a recording or timer first"; return }
        guard !paused else { message = "Resume recording to mark"; return }
        let title: String
        switch kind {
        case .example:
            exampleNumber += 1
            title = "Example \(exampleNumber)"
        case .retake: title = "Retake"
        case .mistake: title = "Slip"
        }
        let marker = OBSMarker(title: title, seconds: max(0, now - started),
                               source: recording ? "OBS" : (fallback ? "Estimated" : "Local"))
        markers.append(marker)
        let saved: Bool
        do {
            markerFile = try OBSMarker.save(markers, in: markerDirectory, file: markerFile)
            saved = true
            message = "\(title) · CSV saved"
        } catch {
            saved = false
            message = "CSV write failed. Check space and Movies access."
        }
        guard connected, recording else { return }
        link?.request("CreateRecordChapter", ["chapterName": title]) { [weak self] ok, _ in
            guard let self, self.markers.last?.id == marker.id, saved else { return }
            self.message = ok ? "\(title) · OBS accepted the chapter · CSV saved"
                              : "\(title) · CSV only · OBS rejected the chapter"
        }
    }

    func startRecording() { if !active { control("StartRecord") } }
    func stopRecording() { if recording { control("StopRecord") } }
    func togglePause() { if recording { control(paused ? "ResumeRecord" : "PauseRecord") } }

    private func control(_ command: String) {
        guard connected, !busy else { return }
        busy = true
        message = ""
        link?.request(command) { [weak self] ok, _ in
            guard let self else { return }
            if ok {
                // Acknowledgement only queues the command. A status poll confirms it.
                self.expected = (command, self.now + 6)
            } else {
                self.busy = false
                self.message = "OBS rejected the command. Check recording settings."
            }
            self.readStatus()
        }
    }

    private func readStatus() {
        guard let link, !pendingStatus else { return }
        pendingStatus = true
        lastStatus = now
        link.request("GetRecordStatus") { [weak self] ok, data in
            guard let self else { return }
            self.pendingStatus = false
            guard ok, let running = data["outputActive"] as? Bool,
                  let hold = data["outputPaused"] as? Bool,
                  let duration = data["outputDuration"] as? Double,
                  duration.isFinite, duration >= 0, duration < 1e13 else {
                self.link?.close("Cannot read OBS recording status")
                return
            }
            if !self.connected {
                self.connected = true
                self.connecting = false
                self.backoff = 1
                self.status = "OBS connected"
            }
            self.updateRecording(running, paused: hold, seconds: duration / 1_000)
        }
    }

    private func updateRecording(_ running: Bool, paused hold: Bool, seconds: Double) {
        let wasActive = active
        if recording != running || paused != (running && hold) {
            for input in audioInputs { input.resetMeter() }
            if running { readRecordingTracks() }
        }
        if running {
            if !wasActive || (fallback && seconds + 2 < elapsed) {
                resetSession()
            } else if fallback {
                message = "Reconnected. Review markers made offline."
            }
            elapsed = seconds
            started = now - seconds
        } else if wasActive {
            message = fallback ? "OBS is idle. Timer stopped." : "OBS recording stopped"
        }
        recording = running
        paused = running && hold
        if fallback { localTimer = false; fallback = false }
        if let expected {
            let confirmed: Bool
            switch expected.command {
            case "StartRecord": confirmed = running
            case "StopRecord": confirmed = !running
            case "PauseRecord": confirmed = running && hold
            default: confirmed = running && !hold
            }
            if confirmed || now >= expected.deadline {
                busy = false
                self.expected = nil
                if !confirmed { message = "No change detected. Check OBS." }
            }
        }
    }

    private func readInputs() {
        link?.request("GetInputList") { [weak self] ok, data in
            guard let self, ok, let list = data["inputs"] as? [OBSData] else { return }
            let names = list.compactMap { item -> String? in
                // Older versions lack capability flags. Include those sources for manual selection.
                if let caps = item["inputKindCaps"] as? Int, caps & 2 == 0 { return nil }
                return item["inputName"] as? String
            }.sorted()
            self.inputIDs.removeAll()
            self.micSources = []
            for item in list {
                guard let name = item["inputName"] as? String else { continue }
                self.inputIDs[name] = item["inputUuid"] as? String
                if item["inputKind"] as? String == OBSMicrophone.inputKind { self.micSources.append(name) }
            }
            self.inputs = names
            for input in self.audioInputs {
                input.bind(input.name, uuid: self.inputIDs[input.name], link: self.link, available: names.contains(input.name))
            }
            self.readRecordingTracks()
        }
    }

    func select(_ name: String, for input: OBSAudioInput) {
        guard name != input.name, name.isEmpty || (inputs.contains(name) &&
              !audioInputs.contains(where: { $0.name == name })) else { return }
        input.bind(name, uuid: inputIDs[name], link: link, available: !name.isEmpty)
        link?.meter(wantsMeter)
        readRecordingTracks()
    }

    func startCheck(_ input: OBSAudioInput) {
        guard connected, !active, !busy else { return }
        for other in audioInputs where other !== input && other.step != nil { other.cancelCheck() }
        readRecordingTracks()
        input.beginCheck()
    }

    func adjust(_ input: OBSAudioInput, undo: Bool = false) {
        input.adjust(undo: undo) { [weak self] in
            guard let self else { return false }
            return self.connected && !self.active && !self.busy
        }
    }

    private func micConnection() throws -> OBSMicrophone {
        guard connected, let link, microphone.available, !active, !busy, !microphone.adjusting else {
            throw MicError.unavailable
        }
        let session = microphone.session
        let name = microphone.name
        return OBSMicrophone(name: name, uuid: microphone.uuid, session: session) { [weak self, weak link] type, fields in
            guard let self, let link, self.link === link, !self.active, self.microphone.available,
                  session == self.microphone.session, !Task.isCancelled else { throw MicError.unavailable }
            guard let response = await link.response(type, fields) else {
                throw type.hasPrefix("Get") ? MicError.readFailed : MicError.applyFailed
            }
            guard self.link === link, !self.active, session == self.microphone.session else { throw MicError.unavailable }
            return response
        }
    }

    func readMicrophone() async throws -> MicProfile {
        try await micConnection().read()
    }

    func applyMicrophone(_ settings: MicSettings, to profile: MicProfile) async throws -> MicProfile {
        let connection = try micConnection()
        let originalLink = link
        busy = true
        microphone.cancelCheck()
        defer {
            if originalLink === link { busy = false }
            if microphone.session == connection.session { microphone.resetMeter() }
        }
        return try await connection.apply(settings, to: profile)
    }

    private func readRecordingTracks() {
        guard wantsMeter, !readingTracks, let link else { return }
        readingTracks = true
        Task { [weak self, weak link] in
            guard let link else { return }
            let tracks = await RecordingTracks.read { section, name in
                let response = await link.response("GetProfileParameter",
                                                   ["parameterCategory": section, "parameterName": name])
                return response?["parameterValue"] as? String
            }
            guard let self, self.link === link else { return }
            self.readingTracks = false
            for input in self.audioInputs where input.available && input.outputTracks != tracks {
                input.outputTracks = tracks
            }
        }
    }

    private func readStats() {
        lastStats = now
        link?.request("GetStats") { [weak self] ok, data in
            // OBS reports MiB. Convert to decimal GB for consistency with Finder.
            let mib = data["availableDiskSpace"] as? Double
            self?.freeGB = ok ? mib.map { $0 * 1_048_576 / 1_000_000_000 } : nil
        }
    }

    func setSyncOffset(_ milliseconds: Int, for input: OBSAudioInput) {
        guard connected, input.available, input.syncOffset != nil else {
            message = "Choose an available OBS audio input first"
            return
        }
        guard (-950...20_000).contains(milliseconds) else {
            message = "Offset range is −950 to 20000 ms"
            return
        }
        input.setOffset(milliseconds) { [weak self] ok in
            self?.message = ok ? "OBS accepted the audio offset" : "OBS could not set the audio offset"
        }
    }

    private func event(_ type: String, _ data: OBSData) {
        switch type {
        case "RecordStateChanged": readStatus()
        case "InputCreated", "InputRemoved", "InputNameChanged": readInputs()
        case "InputSettingsChanged":
            for input in audioInputs where input.available && input.matches(data) {
                input.resetMeter()
            }
        case "SourceFilterListReindexed", "SourceFilterCreated", "SourceFilterRemoved",
             "SourceFilterNameChanged", "SourceFilterSettingsChanged", "SourceFilterEnableStateChanged":
            for input in audioInputs where input.available && input.name == data["sourceName"] as? String {
                input.resetMeter()
            }
        case "InputMuteStateChanged", "InputAudioSyncOffsetChanged", "InputVolumeChanged",
             "InputAudioTracksChanged", "InputAudioMonitorTypeChanged":
            for input in audioInputs where input.available && input.matches(data) {
                input.update(data)
            }
        case "InputVolumeMeters":
            guard wantsMeter, let list = data["inputs"] as? [OBSData] else { return }
            let t = now
            for input in audioInputs where input.available {
                guard let row = list.first(where: input.matches),
                      let channels = row["inputLevelsMul"] as? [[Double]] else { continue }
                input.sample(channels, at: t)
            }
        default: break
        }
    }

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    private func stopTicker() {
        ticker?.cancel()
        ticker = nil
    }

    private func tick() {
        let t = now
        link?.checkTimeout(t)
        if active && !paused { elapsed = max(0, t - started) }
        guard connected else { return }
        if t - lastStatus >= 1 { readStatus() }
        if t - lastStats >= 5 {
            readStats()
            readRecordingTracks()
        }
        for input in audioInputs { input.tick(at: t) }
    }
}
