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
    var separateTracks = false

    var embedsTracks: Bool {
        separateTracks && mode == .movie && voice != nil && iPadDB != nil
    }

    var check: SoundSource? {
        switch mode {
        case .checkMic: return .microphone
        case .checkPad: return .iPad
        default: return nil
        }
    }
    var duration: Int? { check.map { $0.checkFrames } }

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
    var earlierMovie: URL?
    var writerDiagnostic: String?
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
        case continued(String)
    }

    private let queue = DispatchQueue(label: "iPadCast.recording", qos: .userInitiated)
    private let pendingControls = DispatchGroup()
    private let feed: RecordingFeed
    let plan: TakePlan
    let markerClock = MarkerClock()
    private let diagnostics: RecordingDiagnostics?
    private let notify: (Event) -> Void
    private let packetSlots = DispatchSemaphore(value: 128)
    private var timer: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var writer: TakeWriter?
    private var recovery: MovieRecovery?
    private var movieBase = 0
    private var replayAudio: TakeAudio?
    private var pendingAudio: TakeAudio?
    private var micFile: WaveTrack?
    private var padFile: WaveTrack?
    private var microphone: MicrophoneCapture?
    private var replayPictures = [MovieRecovery.Picture]()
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
    private var lastVideoTick: Double?
    private var videoStats = VideoTiming()
    private let cadence: VideoCadence
    private var segmentBase = 0
    private var paused = false
    private var stopping = false
    private var completed = false
    private var cut: (frame: Int, drainStart: Double, pause: Bool)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(plan: TakePlan, feed: RecordingFeed, diagnostics: RecordingDiagnostics? = nil,
         event: @escaping (Event) -> Void) {
        self.plan = plan
        self.feed = feed
        self.diagnostics = diagnostics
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
        // Movie inputs are already playing during encoder warm-up. Keep their
        // real frames, audio and marker times. A standalone WAV instead starts
        // when its file is ready, so a slow open cannot prepend silent time.
        func startTimeline() {
            origin = now
            nextSpaceCheck = origin + 2 // prepare() just checked this volume.
            markerClock.start(at: origin, base: segmentBase)
            lastMic = origin
            listenForPad()
        }
        if plan.mode == .movie { feed.bufferVideo(true, warmingEncoder: true) }
        let current = feed.frame
        let first = plan.mode == .movie ? current : nil
        if plan.mode == .movie && first == nil { throw TakeError.noPicture }
        generation = plan.iPadDB == nil ? first?.generation : current?.generation
        sequence = first?.sequence
        if first != nil { startTimeline() }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated], reason: "iPadCast recording")
        if let url = plan.url {
            writer = try TakeWriter(url: url, first: first?.image, fps: plan.fps, separate: plan.embedsTracks)
            if let picture = writer?.lastPicture {
                recovery = MovieRecovery(separate: plan.embedsTracks)
                recovery?.remember(picture, at: 0)
            }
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
        if first == nil { startTimeline() }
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

    private func listenForPad() {
        guard plan.iPadDB != nil else { return }
        let segment = origin
        // Registration and the snapshot are atomic. Live callbacks enqueue
        // behind this method, so an early packet is processed exactly once.
        let pending = feed.listen { [weak self] pcm, timestamp, arrival, presentation in
            guard let self, self.packetSlots.wait(timeout: .now()) == .success else { return }
            self.queue.async {
                defer { self.packetSlots.signal() }
                guard self.origin == segment else { return }
                self.acceptPad(pcm, rtp: timestamp, arrival: arrival, presentation: presentation)
            }
        }
        if plan.mode == .movie {
            for p in pending where p.end > origin {
                acceptPad(p.pcm, rtp: p.timestamp, arrival: p.arrival, presentation: p.start)
            }
        }
    }

    private func acceptPad(_ pcm: AVAudioPCMBuffer, rtp: UInt32?, arrival: Double, presentation: Double?) {
        guard !completed, !paused else { return }
        let duration = Double(pcm.frameLength) / pcm.format.sampleRate
        let scheduled = plan.mode == .movie ? presentation : nil
        let start = scheduled ?? (arrival - duration)
        guard start + duration >= origin else { return }
        if scheduled != nil { videoStats.sync(lead: start - arrival) }
        do {
            let samples = try iPadBridge.samples(pcm)
            mixer.iPad?.add(samples, at: start - origin, rtp: rtp, sourceFrames: Int(pcm.frameLength))
        } catch { interrupt(.audio, error: error) }
    }

    private func acceptMicrophone(_ buffer: CMSampleBuffer, at time: Double) {
        guard !completed, !paused else { return }
        do {
            let pcm = try PCMBridge.copy(buffer)
            guard time + Double(pcm.frameLength) / pcm.format.sampleRate > origin else { return }
            lastMic = now
            mixer.mic?.add(try micBridge.samples(pcm), at: time - origin)
        } catch { interrupt(.audio, error: error) }
    }

    #if CAPTURE_TEST
    // Exercise the same data path as an AVCapture callback on headless Macs.
    func inject(_ sample: CMSampleBuffer, at time: Double) {
        queue.async { self.acceptMicrophone(sample, at: time) }
    }

    func injectLateFrame() { queue.async { self.writer?.injectLateFrame = true } }
    func deferNextAudio(track: Int = 0) { queue.async { self.writer?.deferAudioTrack = track } }
    #endif

    // A cold image conversion can occupy the writer queue across a button
    // press. Capture the cut on the caller's clock before waiting for the queue.
    private func enqueueControl(_ apply: @escaping (Double) -> Void) {
        pendingControls.enter()
        let requested = now
        queue.async {
            defer { self.pendingControls.leave() }
            apply(requested)
        }
    }

    func setPaused(_ pause: Bool) {
        enqueueControl { requested in
            guard !self.completed, !self.stopping, self.cut == nil, pause != self.paused else { return }
            if pause {
                self.endSegment(stop: false, requested: requested)
            } else {
                self.mixer = self.mixer.resumed()
                self.micBridge = PCMBridge(channels: 1)
                self.iPadBridge = PCMBridge(channels: 2)
                self.origin = self.now
                self.markerClock.start(at: self.origin, base: self.segmentBase)
                self.lastMic = self.origin
                self.paused = false
                self.sequence = nil
                self.lastVideoTick = nil
                if self.plan.mode == .movie { self.feed.bufferVideo(true) }
                self.listenForPad()
                self.notify(.paused(false))
            }
        }
    }

    func stop() { enqueueControl { self.endSegment(stop: true, requested: $0) } }

    private var elapsedFrames: Int {
        if paused || origin == 0 { return segmentBase }
        return segmentBase + (cut?.frame ?? max(0, Int((now - origin) * 48_000)))
    }

    private func interrupt(_ reason: TakeResult.Interruption, error: Error? = nil) {
        guard !completed, !stopping else { return }
        diagnostics?.record(.interrupted, frames: elapsedFrames, reason: reason, error: error)
        result.interruption = reason
        endSegment(stop: true)
    }

    private func endSegment(stop: Bool, requested: Double? = nil) {
        guard !completed, !stopping else { return }
        if stop {
            stopping = true
            notify(.finishing)
            if paused {
                finish()
                return
            }
        }
        if cut == nil {
            // Give queued input callbacks their full drain window even when
            // the requested media boundary is already in the past.
            let drainStart = now
            let frame = max(1, Int(((requested ?? drainStart) - origin) * 48_000))
            let end = min(frame, plan.duration ?? frame)
            markerClock.freeze(at: segmentBase + end)
            cut = (end, drainStart, !stop)
        }
    }

    private func tick() throws {
        let time = now
        // Sample time first. A timer already queued ahead of a control must
        // not write past its cutoff. Yield this tick without blocking the queue.
        guard pendingControls.wait(timeout: .now()) == .success else { return }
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
        if let writer {
            while let picture = replayPictures.first {
                let slot = picture.frame - movieBase
                // The playable audio prefix can end a fraction of a frame
                // before the next historical image. Do not round both to
                // PTS 0 in the MOV video track.
                if slot - videoFrame >= cadence.interval / 2 {
                    guard try writer.image(picture.image, at: slot) else {
                        if let cut, time - cut.drainStart > 4 { throw TakeError.timeout }
                        if elapsed + segmentBase - movieBase - writer.frames > 96_000 { throw TakeError.timeout }
                        return
                    }
                    videoFrame = slot
                }
                replayPictures.removeFirst()
            }
        }
        if plan.mode == .movie, let generation {
            if let cut {
                // Consume the lookahead up to the cut, never a paused frame.
                // Keep a full MOV tick (1/600 s) for the last image so
                // the session end cannot round to its presentation time.
                let boundary = origin + Double(cut.frame) / 48_000
                try writePictures(at: boundary, elapsed: cut.frame - 80, generation: generation, draining: true)
                feed.bufferVideo(false)
            } else {
                try writePictures(at: time, elapsed: elapsed, generation: generation)
            }
        }

        // Delay only the commit to disk, not timestamps. This absorbs network
        // bursts and gives the denoiser its next frame. At a cut allow the
        // final device callback to arrive and pad only the exact missing tail.
        let closing = cut.map { time - $0.drainStart >= 0.06 } ?? false
        let limit = cut?.frame ?? elapsed
        let ready = closing ? limit : max(0, limit - 9_600)
        if ready - mixer.frame > 96_000 { throw TakeError.timeout }
        if let cut, time - cut.drainStart > 4 { throw TakeError.timeout }
        // Backfill the new part before live audio. These samples already went
        // to the meter and original WAVs. Respect backpressure on this input too.
        if let replayAudio, let writer {
            guard try writer.acceptsAudio(), try writer.write(replayAudio) else { return }
            self.replayAudio = nil
        }
        while pendingAudio != nil || (mixer.frame < ready && (closing || mixer.frame + VoiceStrip.frames <= ready)) {
            if let writer, try !writer.acceptsAudio() { break }
            // Rendering advances the mixer. Commit this exact block (including
            // the raw tracks and meter) once, even if append needs a retry.
            let block = pendingAudio ?? mixer.renderBlock(until: cut?.frame ?? .max, separate: plan.embedsTracks,
                                                           drainingPause: closing && cut?.pause == true)
            if let writer {
                pendingAudio = block
                guard try writer.write(block) else { break }
                pendingAudio = nil
                recovery?.remember(block)
            }
            try commitAudio(block, limit: limit, closing: closing)
        }
        if closing, pendingAudio == nil, mixer.frame >= limit {
            segmentBase += limit
            cut = nil
            if stopping { finish() }
            else {
                paused = true
                if plan.iPadDB != nil { feed.listen(nil) }
                notify(.paused(true))
            }
        }
    }

    private func commitAudio(_ block: TakeAudio, limit: Int, closing: Bool) throws {
        let count = block.frames
        if plan.mode == .checkMic { result.rawMic.append(contentsOf: mixer.rawMic.prefix(count)) }
        program?.add(block.mix)
        try micFile?.write(mixer.rawMic, frames: count)
        try padFile?.write(mixer.rawPad, frames: count)
        if let reading = mixer.reading(ending: closing && mixer.frame == limit) {
            if (reading.mic?.peak ?? -100) >= -55 { micHeard = true }
            if (reading.iPad?.peak ?? -100) >= -55 { padHeard = true }
            let t = Double(mixer.frame - 1) / 48_000
            if let level = plan.mode == .checkMic ? reading.mic : reading.iPad {
                check?.receive(level, at: t)
            }
            let seconds = Double(segmentBase + limit) / 48_000
            notify(.progress(TakeProgress(seconds: seconds, reading: reading, capacity: capacity)))
        }
    }

    private func writePictures(at time: Double, elapsed: Int, generation: UInt64, draining: Bool = false) throws {
        guard let writer else { return }
        // Wait half a period for candidates on both sides of a slot.
        // The timestamp itself is unchanged, even on the last partial tick.
        let position = segmentBase + elapsed - movieBase - (draining ? 0 : cadence.interval / 2)
        if let lastVideoTick { videoStats.tick(time - lastVideoTick) }
        lastVideoTick = time
        let burst = feed.pendingVideo(after: sequence)
        videoStats.dropped += burst.dropped
        if burst.pictures.isEmpty {
            guard !draining else { return }
            // A static source needs occasional keyframes. Do not turn
            // missing images into a synthetic high frame rate.
            guard let picture = feed.frame, picture.generation == generation,
                  let slot = cadence.next(at: position, after: videoFrame,
                                         changed: picture.sequence != sequence) else { return }
            _ = try append(picture, at: slot)
            return
        }
        var pending = burst.pictures.prefix { !draining || $0.arrival <= time }
        func arrival(_ picture: RecordingFeed.Frame) -> Int {
            segmentBase + Int((picture.arrival - origin) * 48_000) - movieBase
        }
        while let due = cadence.buffered(pending, at: position, after: videoFrame, arrival: arrival) {
            let picture = pending[due.index]
            guard picture.generation == generation, try append(picture, at: due.slot) else { break }
            pending = pending[(due.index + 1)...]
        }

        func append(_ picture: RecordingFeed.Frame, at slot: Int) throws -> Bool {
            guard try writer.image(picture.image, at: slot) else {
                videoStats.retries += 1
                return false
            }
            if let saved = writer.lastPicture { recovery?.remember(saved, at: slot) }
            videoStats.append(sequence: picture.sequence, previous: sequence, frames: slot - videoFrame)
            sequence = picture.sequence
            videoFrame = slot
            return true
        }
    }

    private func releaseInputs() {
        completed = true
        if plan.mode == .movie {
            // Encoder warm-up can start buffering before the first frame exists.
            feed.bufferVideo(false)
            if origin > 0 { diagnostics?.recordVideo(videoStats, fps: plan.fps) }
        }
        recovery = nil
        replayAudio = nil
        pendingAudio = nil
        replayPictures.removeAll()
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
            writer.finish { [self, url = writer.url] saved in
                // The WAV writer calls back inline. Let it close the file and
                // keep AVFoundation completion callbacks free of disk work.
                queue.async { [self] in
                    notify(.complete(finalize(saved, at: url, frames: frames)))
                }
            }
        } else { notify(.complete(.success(result))) }
        writer = nil
    }

    private func finalize(_ saved: Result<URL, Error>, at url: URL, frames: Int) -> Result<TakeResult, Error> {
        let duration = movieBase + frames
        switch saved {
        case .success(let file):
            result.url = file
            if let reason = result.interruption {
                diagnostics?.record(.savedPartial, frames: duration, reason: reason)
            } else if result.writerDiagnostic != nil {
                diagnostics?.record(.savedAfterRecovery, frames: duration)
            }
        case .failure(let error):
            // Never overwrite a failed file. Only offer playable fragments.
            if plan.mode == .movie, MovieRecovery.playableFrames(url) != nil {
                result.url = url
            } else if let earlier = result.earlierMovie {
                result.url = earlier
                result.earlierMovie = nil
            } else {
                diagnostics?.record(.failed, frames: duration, reason: result.interruption, error: error)
                return .failure(error)
            }
            result.interruption = result.interruption ?? .incomplete
            result.writerDiagnostic = MovieRecovery.diagnostic(error)
            diagnostics?.record(.savedPartial, frames: duration, reason: result.interruption, error: error)
        }
        guard let program else { return .success(result) }
        // A whole-take gain curve cannot be applied to one part. Keep the
        // original mix consistent across the split and any surviving fragment.
        guard result.writerDiagnostic == nil else {
            result.normalizationFailed = true
            return .success(result)
        }
        program.finish()
        do {
            let output = try MixLoudness(program).save(url, frames: frames)
            if let level = output.integrated, let peak = output.truePeak {
                result.loudness = (level, peak)
            }
        } catch {
            // The verified replacement is atomic. Keep the playable original.
            result.normalizationFailed = true
        }
        return .success(result)
    }

    /// A failed AVAssetWriter is terminal. Continue once in a sibling MOV
    /// without restarting inputs, effects, pause accounting, markers or WAVs.
    private func continueMovie(_ old: TakeWriter, after error: Error) -> Bool {
        guard let recovery, !stopping, !paused, cut == nil, old.frames > 0,
              MovieRecovery.canContinue(error),
              let picture = feed.frame, picture.generation == generation else { return false }
        let folder = old.url.deletingLastPathComponent()
        if let free = TakePlan.freeSpace(folder), free < 150_000_000 { return false }
        let prefix = MovieRecovery.playableFrames(old.url)
        let audio = recovery.tail(frames: old.frames - (prefix ?? 0))
        let name = old.url.deletingPathExtension().lastPathComponent
        let url = folder.appendingPathComponent(name + " - Part 2.mov")
        let base = old.frames - audio.frames
        let history = recovery.replay(from: base)
        let next: TakeWriter
        do { next = try TakeWriter(url: url, first: history.first?.image ?? picture.image, fps: plan.fps, separate: plan.embedsTracks) }
        catch {
            diagnostics?.record(.couldNotContinue, frames: elapsedFrames, error: error)
            return false
        }

        // Rebase both histories to the end of the playable audio. Reuse
        // actual pictures from the lost fragment at their original offsets.
        movieBase = base
        replayPictures = Array(history.dropFirst())
        replayAudio = audio.frames == 0 ? nil : audio
        videoFrame = 0
        if history.isEmpty { sequence = picture.sequence }
        writer = next
        self.recovery = nil
        if prefix != nil { result.earlierMovie = old.url }
        let detail = MovieRecovery.diagnostic(error)
        result.writerDiagnostic = detail
        diagnostics?.record(.continuedInNewFile, frames: elapsedFrames, error: error)
        notify(.continued(detail))
        return true
    }

    private func fail(_ error: Error) {
        guard !completed else { return }
        if let writer, writer.movieFailed, continueMovie(writer, after: error) { return }
        if let writer, writer.frames > 0 || result.earlierMovie != nil {
            // An error on an optional source file or a slow disk shouldn't
            // discard an otherwise readable movie. Finish at the last write.
            result.interruption = result.interruption ?? .incomplete
            diagnostics?.record(.interrupted, frames: elapsedFrames, reason: result.interruption, error: error)
            if !writer.movieFailed { result.originals = [] }
            finish()
            return
        }
        diagnostics?.record(.failed, frames: elapsedFrames, error: error)
        releaseInputs()
        writer = nil
        notify(.complete(.failure(error)))
    }
}
