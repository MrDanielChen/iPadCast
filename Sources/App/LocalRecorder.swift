import AppKit
import AVFoundation
import Combine

@MainActor
final class LocalRecorder: ObservableObject {
    enum State { case idle, starting, recording, pausing, paused, checking, tuning, saving }
    enum Listen { case original, processed }

    private let feed: RecordingFeed
    private let defaults: UserDefaults
    private var session: TakeSession?
    private var token = UUID()
    private var quit: (() -> Void)?
    private var cancelCheck = false
    private var micMeter = SoundMeter(now: 0)
    private var padMeter = SoundMeter(now: 0)
    private var raw: [Float] = []
    private var processed: [Float] = []
    private var previewPlayer: AVAudioPlayer?
    private var previewTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var verification: Task<Void, Never>?
    private var scanning = false
    private var refreshRequested = false
    @Published private(set) var discoveredDevices = false
    // Only a requested start/resume can queue markers. Pausing and paused
    // takes reject them, even while a previous menu state is still visible.
    private var pendingMarkers: [(MarkerKind, TimeInterval)]?

    @Published private(set) var state = State.idle
    @Published private(set) var checking: SoundSource?
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var devices: [MicDevice] = []
    @Published private(set) var folder: URL
    @Published private(set) var freeGB: Double?
    @Published private(set) var mic = SoundMeter.Reading()
    @Published private(set) var iPad = SoundMeter.Reading()
    @Published private(set) var dropped = false
    @Published private(set) var step: SoundCheck.Step?
    @Published private(set) var report: SoundCheck.Report?
    @Published private(set) var checkedSource: SoundSource?
    private var previous: (style: VoiceStyle, voice: VoiceSettings)?
    @Published private(set) var listening: Listen?
    @Published private(set) var rendering = false
    @Published private(set) var tuned = false
    @Published var matchVolume = true { didSet { stopListening() } }
    @Published private(set) var lastFile: URL?
    @Published private(set) var savedWithTracks = false
    @Published private(set) var editingCopyBusy = false
    @Published private(set) var editingCopy: URL?
    @Published private(set) var editingCopyFailed = false
    @Published private(set) var earlierMovie: URL?
    @Published private(set) var originals: [URL] = []
    @Published private(set) var silent: [SoundSource] = []
    @Published private(set) var verified: RecordingLevels?
    @Published private(set) var loudness: (integrated: Double, peak: Double)?
    @Published private(set) var normalizationFailed = false
    @Published private(set) var verifying = false
    @Published private var markerLog = MarkerLog(directory: RecordingMarker.defaultDirectory)
    var markers: [RecordingMarker] { markerLog.markers }
    var markerFile: URL? { markerLog.file }
    var markerWriteFailed: Bool { markerLog.writeFailed }
    @Published private(set) var notice = "" {
        didSet { noticeDetail = nil }
    }
    @Published private(set) var noticeDetail: String?
    @Published private(set) var permissionDenied = false

    @Published private(set) var configured: Bool
    @Published var movie = true
    @Published var movieSound = true
    @Published var waveSound = false
    @Published var separateTracks: Bool {
        didSet { defaults.set(separateTracks, forKey: "separateMovieTracks") }
    }
    @Published var keepSources = false
    @Published var normalize = true {
        didSet {
            defaults.set(normalize, forKey: "normalizeMix")
            if canListen && !active { updateSample() }
        }
    }
    @Published var iPadDB = -6.0 {
        didSet {
            defaults.set(iPadDB, forKey: "localPadDB")
            if checkedSource == .iPad { report = nil }
        }
    }
    @Published var deviceID: String {
        didSet {
            guard deviceID != oldValue else { return }
            defaults.set(deviceID, forKey: "localMic")
            clearCheck()
            // A room profile is specific to the signal that was measured.
            var balanced = VoiceStyle.balanced.settings(in: defaults)
            if balanced.roomSpectrum != nil {
                balanced.roomSpectrum = nil
                VoiceStyle.balanced.save(balanced, in: defaults)
            }
            if voice.roomSpectrum != nil { voice.roomSpectrum = nil }
            permissionDenied = false
            notice = ""
        }
    }
    @Published private(set) var style: VoiceStyle
    @Published var voice: VoiceSettings {
        didSet {
            style.save(voice, in: defaults)
            if voice != oldValue && !active && checkedSource == .microphone { updateSample() }
        }
    }

    init(feed: RecordingFeed, defaults: UserDefaults = .standard) {
        self.feed = feed
        self.defaults = defaults
        deviceID = defaults.string(forKey: "localMic") ?? MicDevice.system
        separateTracks = defaults.bool(forKey: "separateMovieTracks")
        let current = VoiceStyle.restore(from: defaults)
        style = current
        voice = current.settings(in: defaults)
        configured = defaults.bool(forKey: "recordingConfigured")
        movie = defaults.object(forKey: "recordVideo") as? Bool ?? true
        movieSound = defaults.object(forKey: "recordMovieSound") as? Bool ?? true
        waveSound = defaults.bool(forKey: "recordWaveSound")
        keepSources = defaults.bool(forKey: "saveSourceWAVs")
        normalize = defaults.object(forKey: "normalizeMix") as? Bool ?? true
        if let level = defaults.object(forKey: "localPadDB") as? Double { iPadDB = RecordingGain.clamp(level, to: RecordingGain.pad) }
        folder = defaults.url(forKey: "localRecordingDirectory") ??
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/iPadCast", isDirectory: true)
    }

    // Only the preferences editor commits the file defaults. “Audio only”
    // on the welcome screen is a session shortcut, not a preference change.
    func saveRecordingDefaults() {
        guard !active, hasMic || includePad else { return }
        defaults.set(movie, forKey: "recordVideo")
        defaults.set(movieSound, forKey: "recordMovieSound")
        defaults.set(waveSound, forKey: "recordWaveSound")
        defaults.set(keepSources, forKey: "saveSourceWAVs")
        defaults.set(true, forKey: "recordingConfigured")
        configured = true
    }

    var active: Bool { state != .idle }
    var recording: Bool { state == .recording || state == .pausing || state == .paused }
    var paused: Bool { state == .paused || state == .pausing }
    var canMark: Bool {
        state == .recording || ((state == .starting || state == .pausing) && pendingMarkers != nil)
    }
    var usesMirror: Bool { active && (checking == .iPad || (checking == nil && (movie || includePad))) }
    var hasMic: Bool { deviceID != MicDevice.off }
    var includePad: Bool {
        get { movie ? movieSound : waveSound }
        set { if movie { movieSound = newValue } else { waveSound = newValue } }
    }
    var micAvailable: Bool {
        !hasMic || deviceID == MicDevice.system || devices.contains { $0.id == deviceID }
    }
    var canListen: Bool { !raw.isEmpty && !processed.isEmpty }
    var time: String { RecordingMarker.clock(Int(max(0, elapsed))) }

    // Multiple windows observe the same notifications. Coalesce bursts and
    // never run two blocking scans concurrently. Changes during a scan
    // invalidate its result and request one fresh snapshot.
    func refresh() {
        refreshRequested = true
        guard !scanning else { return }
        scanning = true
        Task { [weak self] in
            guard let self else { return }
            defer { scanning = false }
            while refreshRequested {
                refreshRequested = false
                let destination = folder
                let (inputs, space) = await Task.detached(priority: .userInitiated) {
                    let inputs = MicDevice.devices()
                    var parent = destination
                    while !FileManager.default.fileExists(atPath: parent.path) && parent.path.count > 1 {
                        parent.deleteLastPathComponent()
                    }
                    return (inputs, TakePlan.freeSpace(parent).map { Double($0) / 1e9 })
                }.value
                guard !refreshRequested, folder == destination else { continue }
                if devices != inputs { devices = inputs }
                if !discoveredDevices { discoveredDevices = true }
                if !active && freeGB != space { freeGB = space }
            }
        }
    }

    private func selectedFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseFolder() {
        if let url = selectedFolder() {
            folder = url
            defaults.set(url, forKey: "localRecordingDirectory")
            refresh()
        }
    }

    func select(_ preset: VoiceStyle) {
        guard !active, style != preset else { return }
        if !canListen { clearCheck() }
        style = preset
        defaults.set(style.rawValue, forKey: "localStyle")
        // A successful check can be compared across both modes without
        // recording twice. The voice observer re-renders the same sample.
        voice = style.settings(in: defaults)
    }

    func start(check: SoundSource? = nil, fps: Int32 = 30) {
        guard !active, quit == nil else { return }
        if check == nil && markerWriteFailed {
            retryMarkers()
            guard !markerWriteFailed else { return }
        }
        let needMic = check == .microphone || (check == nil && hasMic)
        let needPad = check == .iPad || (check == nil && includePad)
        guard needMic || needPad else {
            notice = "Choose at least one sound source."
            return
        }
        guard !(check == nil && movie && feed.frame == nil) else {
            notice = "Connect an iPad or select Audio only."
            return
        }
        clearCheck()
        token = UUID()
        let id = token
        cancelCheck = false
        permissionDenied = false
        notice = ""
        elapsed = 0
        checking = check
        // Publish marker availability with the start request itself. The
        // command menu may receive the first key before the Task below runs.
        // Do not collect key presses while a permission sheet is outstanding.
        let awaitingConsent = needMic && AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
        pendingMarkers = check == nil && !awaitingConsent ? [] : nil
        state = .starting
        let mode: TakePlan.Mode = check == .microphone ? .checkMic : check == .iPad ? .checkPad : movie ? .movie : .wave
        let target = check == nil ? newFile() : nil
        var settings = voice
        if check == .microphone { settings.bypass() } // measure the room before applying effects
        let plan = TakePlan(mode: mode, url: target, fps: fps, voice: needMic ? settings : nil,
                            deviceID: needMic ? deviceID : nil, iPadDB: needPad ? iPadDB : nil,
                            keepSources: check == nil && keepSources, normalize: check == nil && normalize,
                            separateTracks: separateTracks)
        Task {
            if needMic {
                let access = AVCaptureDevice.authorizationStatus(for: .audio)
                let granted: Bool
                if access == .notDetermined { granted = await AVCaptureDevice.requestAccess(for: .audio) }
                else { granted = access == .authorized }
                guard token == id else { return }
                if !granted {
                    complete(.failure(TakeError.permission))
                    return
                }
            }
            guard token == id else { return }
            let log = check == nil ? RecordingDiagnostics(defaults: defaults) : nil
            let capture = TakeSession(plan: plan, feed: feed, diagnostics: log) { [weak self] event in
                DispatchQueue.main.async { [weak self] in
                    guard let self, id == self.token else { return }
                    self.handle(event)
                }
            }
            session = capture
            if check == nil && pendingMarkers == nil { pendingMarkers = [] }
            capture.start()
        }
    }

    private func newFile() -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return folder.appendingPathComponent("iPadCast \(formatter.string(from: Date())) \(UUID().uuidString.prefix(6))")
            .appendingPathExtension(movie ? "mov" : "wav")
    }

    private func handle(_ event: TakeSession.Event) {
        switch event {
        case .started:
            if state == .saving { return }
            if let checking {
                state = .checking
                step = SoundCheck(source: checking, start: 0).step(at: 0)
            } else {
                state = .recording
                verification?.cancel()
                verifying = false
                verified = nil
                lastFile = nil
                savedWithTracks = false
                editingCopy = nil
                editingCopyFailed = false
                earlierMovie = nil
                originals = []
                loudness = nil
                normalizationFailed = false
                silent = []
                markerLog = MarkerLog(directory: folder)
                flushMarkers()
            }
            resetMeters()
        case .continued(let detail):
            notice = "Recording switched to a new file. Check for a gap after saving."
            noticeDetail = detail
        case .paused(let paused):
            if state != .saving { state = paused ? .paused : .recording }
            if !paused {
                flushMarkers()
                resetMeters()
            }
        case .progress(let progress):
            elapsed = progress.seconds
            if let capacity = progress.capacity {
                let available = Double(capacity) / 1e9
                if available != freeGB { freeGB = available }
            }
            if let level = progress.reading.mic { micMeter.receive(level, at: elapsed) }
            if let level = progress.reading.iPad { padMeter.receive(level, at: elapsed) }
            if let checking {
                let next = SoundCheck(source: checking, start: 0).step(at: elapsed)
                if next != step { step = next }
            }
            if progress.reading.dropped && !dropped { dropped = true }
            let microphone = micMeter.read(at: elapsed)
            let pad = padMeter.read(at: elapsed)
            if mic != microphone { mic = microphone }
            if iPad != pad { iPad = pad }
        case .finishing: state = checking == nil ? .saving : .tuning
        case .complete(let outcome): complete(outcome)
        }
    }

    private func resetMeters() {
        micMeter = SoundMeter(now: elapsed)
        padMeter = SoundMeter(now: elapsed)
        mic = .init()
        iPad = .init()
        dropped = false
    }

    func togglePause() {
        guard state == .recording || state == .paused else { return }
        let pause = state == .recording
        pendingMarkers = pause ? nil : []
        state = .pausing
        session?.setPaused(pause)
    }

    func stop() {
        if checking != nil { cancelCheck = true }
        guard let session else {
            token = UUID()
            becomeIdle()
            return
        }
        state = .saving
        session.stop()
    }

    /// A take and a previous editing export may finish in either order.
    func finishForQuit(_ reply: @escaping () -> Void) -> Bool {
        stopListening()
        if session == nil { token = UUID() }
        guard session != nil || editingCopyBusy else { return false }
        quit = reply
        if session != nil { stop() }
        return true
    }

    private func replyWhenFinished() {
        guard session == nil, !editingCopyBusy, let reply = quit else { return }
        quit = nil
        reply()
    }

    private func complete(_ outcome: Result<TakeResult, Error>) {
        session = nil
        if markerWriteFailed { retryMarkers() }
        step = nil
        switch outcome {
        case .failure(let error):
            if let issue = error as? TakeError {
                switch issue {
                case .noPicture: notice = "Connect an iPad or select Audio only."
                case .permission:
                    permissionDenied = true
                    notice = "Allow microphone access for iPadCast in System Settings."
                case .microphone: notice = "Couldn’t open the microphone. Check the device and try again."
                case .inputFormat: notice = "Couldn’t read audio from this device."
                case .storage: notice = "Not enough free space. Choose another folder."
                default: notice = "Couldn’t save the recording. Check space and folder access."
                }
            } else if checking == nil, (error as NSError).domain == AVFoundationErrorDomain {
                let message = (error as NSError).code == AVError.diskFull.rawValue
                    ? "Not enough free space. Choose another folder."
                    : "Recording failed. Check the recording folder."
                notice = message
                noticeDetail = MovieRecovery.diagnostic(error)
            } else { notice = error.localizedDescription }
        case .success(let take):
            if let reason = take.interruption {
                switch reason {
                case .mirror: notice = "iPad disconnected. Recording stopped."
                case .microphone: notice = "Microphone disconnected. Capture stopped."
                case .storage: notice = "Low disk space. Recording stopped."
                case .audio: notice = "Couldn’t read audio from this device."
                case .incomplete: notice = "Recording interrupted. Check the saved portion and available disk space."
                }
            }
            if let detail = take.writerDiagnostic {
                if take.interruption == nil {
                    notice = "Recording continued in a new file. Check for a gap."
                }
                noticeDetail = detail
            }
            if let url = take.url {
                loudness = take.loudness
                normalizationFailed = take.normalizationFailed
                originals = take.originals
                earlierMovie = take.earlierMovie
                silent = take.silent
                verify(url)
            } else if !cancelCheck && take.interruption == nil {
                checkedSource = checking
                if checking == .microphone {
                    tune(take.rawMic)
                    return
                }
                report = take.report
            }
        }
        becomeIdle()
    }

    private func becomeIdle() {
        pendingMarkers = nil
        state = .idle
        checking = nil
        step = nil
        resetMeters()
        replyWhenFinished()
    }

    private func verify(_ url: URL) {
        verification?.cancel()
        lastFile = url
        verified = nil
        verifying = true
        verification = Task {
            let stats = try? await RecordingProbe.analyze(url)
            guard !Task.isCancelled, lastFile == url else { return }
            savedWithTracks = stats?.count == 3 && url.pathExtension.lowercased() == "mov"
            verified = stats?.first
            verifying = false
        }
    }

    /// An explicit export only. Do not double storage on normal takes.
    func exportEditingCopy() {
        guard let source = lastFile, savedWithTracks, !active, !editingCopyBusy, quit == nil else { return }
        let name = source.deletingPathExtension().lastPathComponent
        let output = source.deletingLastPathComponent().appendingPathComponent(name + " - Resolve.mov")
        editingCopyBusy = true
        editingCopyFailed = false
        Task {
            defer {
                editingCopyBusy = false
                replyWhenFinished()
            }
            do {
                try await EditingMovie.save(from: source, to: output)
                if source == lastFile { editingCopy = output }
            } catch {
                if source == lastFile { editingCopyFailed = true }
            }
        }
    }

    private func tune(_ samples: [Float]) {
        state = .tuning
        let current = token
        let original = voice
        let mode = style
        let normalize = self.normalize
        Task {
            let (calibration, playback) = await Task.detached(priority: .userInitiated) {
                let result = VoiceCalibration.run(samples, style: mode, existing: original)
                let audio = normalize && result.adjusted ? MixLoudness.preview(result.output) : result.output
                return (result, audio)
            }.value
            guard current == token else { return }
            if !cancelCheck {
                if calibration.adjusted {
                    previous = (mode, original)
                    voice = calibration.settings
                    raw = samples
                    processed = playback
                    tuned = true
                }
                report = calibration.report
            }
            becomeIdle()
        }
    }

    func clearCheck() {
        stopListening()
        renderTask?.cancel()
        renderTask = nil
        rendering = false
        tuned = false
        raw = []
        processed = []
        report = nil
        previous = nil
        checkedSource = nil
    }

    /// Re-render the same phrase after a slider settles. A late result
    /// cannot overwrite a new test, device selection, or subsequent change.
    private func updateSample() {
        stopListening()
        renderTask?.cancel()
        guard !raw.isEmpty else {
            clearCheck()
            return
        }
        let sample = raw
        let settings = voice
        let normalize = self.normalize
        tuned = false
        rendering = true
        renderTask = Task {
            try? await Task.sleep(nanoseconds: 170_000_000)
            guard !Task.isCancelled else { return }
            let (preview, playback) = await Task.detached(priority: .userInitiated) {
                let result = VoiceCalibration.preview(sample, with: settings)
                return (result, normalize ? MixLoudness.preview(result.output) : result.output)
            }.value
            guard !Task.isCancelled else { return }
            processed = playback
            report = preview.report
            rendering = false
        }
    }

    func undo() {
        let saved = previous
        clearCheck()
        if let saved {
            select(saved.style)
            voice = saved.voice
        }
    }

    func listen(_ version: Listen) {
        let playing = listening
        stopListening()
        guard playing != version, canListen, !active, !rendering else { return }
        do {
            let audio = version == .original ? raw : processed
            let other = version == .original ? processed : raw
            let data = Self.wave(matchVolume ? VoiceCalibration.match(audio, to: other) : audio)
            let player = try AVAudioPlayer(data: data)
            guard player.play() else { throw TakeError.audioOutput }
            previewPlayer = player
            listening = version
            previewTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(player.duration * 1e9) + 100_000_000)
                if !Task.isCancelled { stopListening() }
            }
        } catch { notice = "Couldn’t play the sound check." }
    }

    func stopListening() {
        previewTask?.cancel()
        previewTask = nil
        previewPlayer?.stop()
        previewPlayer = nil
        listening = nil
    }

    /// In-memory preview only. Saved takes use 24-bit PCM in TakeWriter.
    private static func wave(_ samples: [Float]) -> Data {
        var data = Data()
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let size = UInt32(samples.count * 2)
        data.append(contentsOf: "RIFF".utf8)
        number(size + 36)
        data.append(contentsOf: "WAVEfmt ".utf8)
        number(UInt32(16))
        number(UInt16(1))
        number(UInt16(1))
        number(UInt32(48_000))
        number(UInt32(96_000))
        number(UInt16(2))
        number(UInt16(16))
        data.append(contentsOf: "data".utf8)
        number(size)
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * 32_767).littleEndian }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    func markShortcut(_ key: String?, at time: TimeInterval) -> Bool {
        guard canMark, let key, let kind = MarkerKind(rawValue: key) else { return false }
        mark(kind, at: time)
        return true
    }

    func mark(_ kind: MarkerKind) {
        mark(kind, at: ProcessInfo.processInfo.systemUptime)
    }

    private func mark(_ kind: MarkerKind, at time: TimeInterval) {
        guard canMark else { return }
        if state != .recording {
            pendingMarkers?.append((kind, time))
            return
        }
        guard let session else { return }
        markerLog.append(kind, seconds: session.markerClock.seconds(at: time), source: "iPadCast")
        markerLog.save()
    }

    // Interpret the original key times against the new 48 kHz anchor,
    // never against a frozen clock or the time the UI caught up.
    private func flushMarkers() {
        guard let queued = pendingMarkers, let session else { return }
        pendingMarkers = nil
        guard !queued.isEmpty else { return }
        for (kind, time) in queued {
            markerLog.append(kind, seconds: session.markerClock.seconds(at: time), source: "iPadCast")
        }
        markerLog.save()
    }

    func retryMarkers() { markerLog.save() }

    func saveMarkersElsewhere() {
        guard let directory = selectedFolder(), markerWriteFailed else { return }
        markerLog.save(in: directory)
    }
}

#if INTERFACE_REVIEW
// Tests/App/review.py only. Exercise the real views without starting a session,
// opening a microphone or reading a recording from the user's Mac.
extension LocalRecorder {
    func previewMicResult(peak: Double = -7, room: Double = -48) {
        checkedSource = .microphone
        raw = [0]
        processed = [0]
        tuned = true
        report = SoundCheck.Report(advice: .inRange, peak: peak, roomLevel: room)
    }

    func previewLevels(mic micDB: Double, pad padDB: Double, seconds: Double = 83) {
        elapsed = seconds
        mic = SoundMeter.Reading(db: micDB)
        iPad = SoundMeter.Reading(db: padDB)
    }

    func previewTake(_ phase: State, silent: Bool = false, multiple: Bool = false, padSilent: Bool = false) {
        state = phase
        elapsed = 83
        mic = SoundMeter.Reading(db: silent ? -100 : -14, quiet: silent)
        iPad = SoundMeter.Reading(db: -26, hot: silent)
        self.silent = multiple ? [.microphone, .iPad] : (padSilent ? [.iPad] : [])
        normalizationFailed = multiple
        markerLog = MarkerLog(directory: folder, file: padSilent ? nil : folder.appendingPathComponent("Sample.csv"))
        if !padSilent { markerLog.append(.example, seconds: 74.2, source: "iPadCast") }
        if phase == .idle {
            savedWithTracks = separateTracks && movie && includePad && hasMic
            lastFile = folder.appendingPathComponent("iPadCast 2026-12-28 14-30-00.mov")
            var levels = RecordingLevels()
            levels.add([silent ? 0 : 0.5])
            verified = levels
            loudness = silent ? nil : (-16, -1.6)
        }
    }
}
#endif
