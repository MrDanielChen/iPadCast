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
    @Published private(set) var levelDB: Double?
    @Published private(set) var silent = false
    @Published private(set) var syncOffset: Int?
    @Published private(set) var markers: [OBSMarker] = []
    @Published private(set) var markerFile: URL?
    @Published private(set) var message = ""
    @Published private(set) var busy = false
    @Published var selectedInput = "" {
        didSet {
            guard selectedInput != oldValue else { return }
            clearMeter()
            link?.meter(!selectedInput.isEmpty)
            readAudio()
        }
    }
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
    private var muted = false
    private var lastAudible = 0.0
    private var lastSample = 0.0
    private var peak: Double?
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
            self.readAudio()
            self.readStats()
        }
        link.onClose = { [weak self] reason, retry in self?.lostLink(reason, retrying: retry) }
        link.onEvent = { [weak self] type, fields in self?.event(type, fields) }
        link.open(port: port, password: password, meter: !selectedInput.isEmpty)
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
        clearMeter()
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
        lastAudible = now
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
        if running {
            if !wasActive || (fallback && seconds + 2 < elapsed) {
                resetSession()
            } else if fallback {
                message = "Reconnected. Review markers made offline."
            }
            if paused != hold { lastAudible = now }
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
            var names = list.compactMap { item -> String? in
                // Older versions lack capability flags. Include those sources for manual selection.
                if let caps = item["inputKindCaps"] as? Int, caps & 2 == 0 { return nil }
                return item["inputName"] as? String
            }.sorted()
            if !self.selectedInput.isEmpty && !names.contains(self.selectedInput) {
                names.append(self.selectedInput)
                self.clearMeter()
                self.message = "Input missing. Select a microphone in OBS."
            }
            self.inputs = names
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

    private func readAudio() {
        let input = selectedInput
        guard !input.isEmpty else { return }
        let fields = ["inputName": input]
        link?.request("GetInputAudioSyncOffset", fields) { [weak self] ok, data in
            guard let self, self.selectedInput == input else { return }
            self.syncOffset = ok ? data["inputAudioSyncOffset"] as? Int : nil
        }
        link?.request("GetInputMute", fields) { [weak self] ok, data in
            guard let self, self.selectedInput == input, ok else { return }
            self.muted = data["inputMuted"] as? Bool ?? false
        }
    }

    func setSyncOffset(_ milliseconds: Int) {
        guard connected, !selectedInput.isEmpty, syncOffset != nil else {
            message = "Choose an available OBS audio input first"
            return
        }
        guard (-950...20_000).contains(milliseconds) else {
            message = "Offset range is −950 to 20000 ms"
            return
        }
        let input = selectedInput
        link?.request("SetInputAudioSyncOffset", ["inputName": input, "inputAudioSyncOffset": milliseconds]) {
            [weak self] ok, _ in
            guard let self, self.selectedInput == input else { return }
            self.message = ok ? "OBS accepted the audio offset" : "OBS could not set the audio offset"
            self.readAudio()
        }
    }

    private func clearMeter() {
        levelDB = nil
        syncOffset = nil
        silent = false
        muted = false
        lastAudible = now
        peak = nil
        lastSample = 0
    }

    private func event(_ type: String, _ data: OBSData) {
        switch type {
        case "RecordStateChanged": readStatus()
        case "InputCreated", "InputRemoved", "InputNameChanged": readInputs(); readAudio()
        case "InputMuteStateChanged":
            if data["inputName"] as? String == selectedInput {
                muted = data["inputMuted"] as? Bool ?? false
                lastAudible = now
            }
        case "InputAudioSyncOffsetChanged":
            if data["inputName"] as? String == selectedInput {
                syncOffset = data["inputAudioSyncOffset"] as? Int
            }
        case "InputVolumeMeters":
            guard !selectedInput.isEmpty, let list = data["inputs"] as? [OBSData],
                  let input = list.first(where: { $0["inputName"] as? String == selectedInput }),
                  let channels = input["inputLevelsMul"] as? [[Double]],
                  let value = channels.compactMap({ $0.count > 1 ? $0[1] : nil }).max() else { return }
            // Channel index 1 is the post-fader peak. Index 2 can show a signal
            // even when the fader is at zero.
            let db = 20 * log10(max(0.00001, value))
            if db >= -55 && !muted { lastAudible = now }
            peak = max(peak ?? -100, db)
            lastSample = now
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
        if t - lastStats >= 5 { readStats() }
        guard !selectedInput.isEmpty else { return }
        let db = t - lastSample < 1 ? (muted ? -100 : (peak ?? levelDB)) : nil
        if db != levelDB { levelDB = db }
        peak = nil
        let noSignal = recording && !paused && (muted || t - lastAudible >= 8)
        if silent != noSignal { silent = noSignal }
    }
}
