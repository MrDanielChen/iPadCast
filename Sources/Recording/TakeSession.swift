import AVFoundation

struct TakePlan {
    enum Mode { case movie, wave, checkMic, checkPad }
    let mode: Mode
    var url: URL?
    var fps: Int32 = 30
    var voice: VoiceSettings?
    var deviceID: String?
    var iPadDB: Double?
    var keepSources = false
    var normalize = false

    var check: SoundSource? {
        switch mode {
        case .checkMic: return .microphone
        case .checkPad: return .iPad
        default: return nil
        }
    }
    var duration: Int? { check.map { ($0 == .microphone ? 7 : 5) * 48_000 } }

    static func freeSpace(_ url: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        let info = try? url.resourceValues(forKeys: keys)
        return info?.volumeAvailableCapacityForImportantUsage ?? info?.volumeAvailableCapacity.map { Int64($0) }
    }
}

struct TakeProgress {
    let seconds: Double
    let reading: CaptureReading
    let capacity: Int64?
}

struct TakeResult {
    enum Interruption { case mirror, microphone, storage, audio, incomplete }
    var url: URL?
    var interruption: Interruption?
    var rawMic: [Float] = []
    var report: SoundCheck.Report?
    var originals = [URL]()
    var loudness: (integrated: Double, peak: Double)?
    var normalizationFailed = false
    var silent = [SoundSource]()
}

/// One serial queue owns all AVFoundation, effects and file state. UI events
/// and receiver callbacks hand off to it. Time is always measured in samples
/// from a monotonic clock, never by counting timer ticks.
final class TakeSession: @unchecked Sendable {
    enum Event {
        case started, paused(Bool), progress(TakeProgress), finishing, complete(Result<TakeResult, Error>)
    }

    private let queue = DispatchQueue(label: "iPadCast.recording", qos: .userInitiated)
    private let feed: RecordingFeed
    let plan: TakePlan
    private let notify: (Event) -> Void
    private let packetSlots = DispatchSemaphore(value: 128)
    private var timer: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var writer: TakeWriter?
    private var micFile: WaveTrack?
    private var padFile: WaveTrack?
    private var microphone: MicrophoneCapture?
    private var micBridge = PCMBridge(channels: 1)
    private var iPadBridge = PCMBridge(channels: 2)
    private var mixer: CaptureMixer
    private var check: SoundCheck?
    private let program: ProgramMeter?
    private var result = TakeResult()
    private var micHeard = false
    private var padHeard = false

    private var origin = 0.0
    private var lastMic = 0.0
    private var nextSpaceCheck = 0.0
    private var capacity: Int64?
    private var generation: UInt64?
    private var sequence: UInt64?
    private var videoFrame = 0
    private let cadence: VideoCadence
    private var segmentBase = 0
    private var meterFrame = 0
    private var paused = false
    private var stopping = false
    private var completed = false
    private var cut: (frame: Int, time: Double)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(plan: TakePlan, feed: RecordingFeed, event: @escaping (Event) -> Void) {
        self.plan = plan
        self.feed = feed
        notify = event
        program = plan.normalize && plan.url != nil ? ProgramMeter() : nil
        cadence = VideoCadence(fps: plan.fps)
        mixer = CaptureMixer(mic: plan.voice, iPadDB: plan.iPadDB)
        check = plan.check.map { SoundCheck(source: $0, start: 0) }
    }

    func start() {
        queue.async {
            do { try self.prepare() }
            catch { self.fail(error) }
        }
    }

    private func prepare() throws {
        if let url = plan.url {
            let parent = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            capacity = TakePlan.freeSpace(parent)
            if let capacity, capacity < 150_000_000 { throw TakeError.storage }
        }
        if let id = plan.deviceID {
            let mic = MicrophoneCapture { [weak self] buffer, timestamp in
                self?.acceptMicrophone(buffer, at: timestamp)
            }
            try mic.start(deviceID: id, queue: queue)
            microphone = mic
        }
        let current = feed.frame
        let first = plan.mode == .movie ? current : nil
        if plan.mode == .movie && first == nil { throw TakeError.noPicture }
        if let url = plan.url {
            writer = try TakeWriter(url: url, first: first?.image, fps: plan.fps)
            if plan.keepSources {
                let parent = url.deletingLastPathComponent()
                let name = url.deletingPathExtension().lastPathComponent
                if plan.voice != nil {
                    let micURL = parent.appendingPathComponent(name + " - Mic.wav")
                    micFile = try WaveTrack(url: micURL, channels: 1)
                    result.originals.append(micURL)
                }
                if plan.iPadDB != nil {
                    let padURL = parent.appendingPathComponent(name + " - iPad.wav")
                    padFile = try WaveTrack(url: padURL, channels: 2)
                    result.originals.append(padURL)
                }
            }
        }
        sequence = first?.sequence
        generation = plan.iPadDB == nil ? first?.generation : current?.generation
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated], reason: "iPadCast recording")
        origin = now
        lastMic = origin
        if plan.iPadDB != nil {
            feed.listen { [weak self] pcm, timestamp, arrival in
                guard let self, self.packetSlots.wait(timeout: .now()) == .success else { return }
                self.queue.async {
                    defer { self.packetSlots.signal() }
                    self.acceptPad(pcm, rtp: timestamp, arrival: arrival)
                }
            }
        }
        notify(.started)
        let clock = DispatchSource.makeTimerSource(queue: queue)
        clock.schedule(deadline: .now(), repeating: .milliseconds(plan.fps == 60 ? 8 : 15),
                       leeway: .milliseconds(2))
        clock.setEventHandler { [weak self] in
            autoreleasepool {
                guard let self, !self.completed else { return }
                do { try self.tick() }
                catch { self.fail(error) }
            }
        }
        timer = clock
        clock.resume()
    }

    private func acceptPad(_ pcm: AVAudioPCMBuffer, rtp: UInt32?, arrival: Double) {
        guard !completed, !paused, arrival >= origin else { return }
        do {
            let samples = try iPadBridge.samples(pcm)
            let start = arrival - origin - Double(pcm.frameLength) / pcm.format.sampleRate
            mixer.iPad?.add(samples, at: start, rtp: rtp, sourceFrames: Int(pcm.frameLength))
        } catch { interrupt(.audio) }
    }

    private func acceptMicrophone(_ buffer: CMSampleBuffer, at time: Double) {
        guard !completed, !paused else { return }
        do {
            let pcm = try PCMBridge.copy(buffer)
            guard time + Double(pcm.frameLength) / pcm.format.sampleRate > origin else { return }
            lastMic = now
            mixer.mic?.add(try micBridge.samples(pcm), at: time - origin)
        } catch { interrupt(.audio) }
    }

    #if CAPTURE_TEST
    // Exercise the same data path as an AVCapture callback on headless Macs.
    func inject(_ sample: CMSampleBuffer, at time: Double) {
        queue.async { self.acceptMicrophone(sample, at: time) }
    }
    #endif

    func setPaused(_ pause: Bool) {
        queue.async {
            guard !self.completed, !self.stopping, self.cut == nil, pause != self.paused else { return }
            if pause {
                self.endSegment(stop: false)
            } else {
                self.mixer = CaptureMixer(mic: self.plan.voice, iPadDB: self.plan.iPadDB)
                self.micBridge = PCMBridge(channels: 1)
                self.iPadBridge = PCMBridge(channels: 2)
                self.origin = self.now
                self.lastMic = self.origin
                self.meterFrame = 0
                self.paused = false
                self.sequence = nil
                self.notify(.paused(false))
            }
        }
    }

    func stop() { queue.async { self.endSegment(stop: true) } }

    private func interrupt(_ reason: TakeResult.Interruption) {
        guard !completed, !stopping else { return }
        result.interruption = reason
        endSegment(stop: true)
    }

    private func endSegment(stop: Bool) {
        guard !completed, !stopping else { return }
        if stop {
            stopping = true
            notify(.finishing)
            if paused { finish(); return }
        }
        let time = now
        if cut == nil {
            let frame = max(1, Int((time - origin) * 48_000))
            cut = (min(frame, plan.duration ?? frame), time)
        }
    }

    private func tick() throws {
        let time = now
        if !stopping {
            if let generation, feed.frame?.generation != generation { interrupt(.mirror) }
            if let microphone, microphone.device?.isConnected != true || (!paused && time - lastMic > 2) {
                interrupt(.microphone)
            }
            if time >= nextSpaceCheck, let url = plan.url {
                nextSpaceCheck = time + 2
                capacity = TakePlan.freeSpace(url.deletingLastPathComponent())
                if let capacity, capacity < 100_000_000 { interrupt(.storage) }
            }
        }
        guard !completed, !paused else { return }
        let elapsed = max(0, Int((time - origin) * 48_000))
        if let duration = plan.duration, elapsed >= duration && cut == nil { endSegment(stop: true) }
        if plan.mode == .movie, cut == nil, let generation, let picture = feed.frame, picture.generation == generation {
            if let frame = cadence.next(at: segmentBase + elapsed, after: videoFrame,
                                        changed: picture.sequence != sequence),
               try writer?.image(picture.image, at: frame) == true {
                sequence = picture.sequence
                videoFrame = frame
            }
        }

        // Delay only the commit to disk, not timestamps. This absorbs network
        // bursts and gives the denoiser its next frame. At a cut allow the
        // final device callback to arrive and pad only the exact missing tail.
        let closing = cut.map { time - $0.time >= 0.06 } ?? false
        let limit = cut?.frame ?? elapsed
        let ready = closing ? limit : max(0, limit - 9_600)
        if ready - mixer.frame > 96_000 { throw TakeError.timeout }
        while mixer.frame < ready && (closing || mixer.frame + VoiceStrip.frames <= ready) {
            if let writer, try !writer.acceptsAudio() {
                if let cut, time - cut.time > 4 { throw TakeError.timeout }
                break
            }
            let samples = mixer.render(until: cut?.frame ?? .max)
            let count = samples.count / 2
            if plan.mode == .checkMic { result.rawMic.append(contentsOf: mixer.rawMic.prefix(count)) }
            try writer?.write(samples)
            program?.add(samples)
            try micFile?.write(mixer.rawMic, frames: count)
            try padFile?.write(mixer.rawPad, frames: count)
            if mixer.frame - meterFrame >= 2_400 {
                let reading = mixer.reading()
                if (reading.mic?.peak ?? -100) >= -55 { micHeard = true }
                if (reading.iPad?.peak ?? -100) >= -55 { padHeard = true }
                let t = Double(mixer.frame - 1) / 48_000
                if let level = plan.mode == .checkMic ? reading.mic : reading.iPad {
                    check?.receive(level, at: t)
                }
                meterFrame = mixer.frame
                let seconds = Double(segmentBase + limit) / 48_000
                notify(.progress(TakeProgress(seconds: seconds, reading: reading, capacity: capacity)))
            }
        }
        if closing, mixer.frame >= limit {
            segmentBase += limit
            cut = nil
            if stopping { finish() }
            else {
                paused = true
                notify(.paused(true))
            }
        }
    }

    private func releaseInputs() {
        completed = true
        timer?.cancel()
        timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        if plan.iPadDB != nil { feed.listen(nil) }
        microphone?.stop()
        microphone = nil
        micFile = nil
        padFile = nil
    }

    private func finish() {
        releaseInputs()
        result.report = check?.report()
        if let writer {
            if plan.voice != nil && !micHeard { result.silent.append(.microphone) }
            if plan.iPadDB != nil && !padHeard { result.silent.append(.iPad) }
            let frames = writer.frames
            writer.finish { [notify, result, program, queue] saved in
                // The WAV writer calls back inline. Let it close the file and
                // keep AVFoundation completion callbacks free of disk work.
                queue.async {
                    notify(.complete(saved.map { url in
                        var copy = result
                        copy.url = url
                        if let program {
                            program.finish()
                            do {
                                let output = try MixLoudness(program).save(url, frames: frames)
                                if let level = output.integrated, let peak = output.truePeak {
                                    copy.loudness = (level, peak)
                                }
                            } catch {
                                // The verified replacement is atomic. Keep the playable original.
                                copy.normalizationFailed = true
                            }
                        }
                        return copy
                    }))
                }
            }
        } else { notify(.complete(.success(result))) }
        writer = nil
    }

    private func fail(_ error: Error) {
        guard !completed else { return }
        if let writer, writer.frames > 0 {
            // An error on an optional source file or a slow disk shouldn't
            // discard an otherwise readable movie. Finish at the last write.
            result.interruption = .incomplete
            result.originals = []
            finish()
            return
        }
        releaseInputs()
        writer = nil
        notify(.complete(.failure(error)))
    }
}
