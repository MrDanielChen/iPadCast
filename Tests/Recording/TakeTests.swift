import AVFoundation

#if !INTERFACE_REVIEW
@main
#endif
enum TakeTests {
    static let rate = 48_000.0
    static func tone(_ i: Int, _ hz: Double, _ rate: Double) -> Float {
        Float(0.12 * sin(2 * Double.pi * hz * Double(i) / rate))
    }

    static func image(_ width: Int, _ height: Int, red: Bool = false) -> CVPixelBuffer {
        var pixel: CVPixelBuffer?
        let properties = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
        precondition(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                                         properties as CFDictionary, &pixel) == 0)
        let result = pixel!
        CVPixelBufferLockBaseAddress(result, [])
        let pixels = CVPixelBufferGetBaseAddress(result)!.assumingMemoryBound(to: UInt32.self)
        pixels.update(repeating: red ? 0xffed2222 : 0xff1111cc, count: CVPixelBufferGetDataSize(result) / 4)
        CVPixelBufferUnlockBaseAddress(result, [])
        return result
    }

    static func microphone(_ start: Int, silent: Bool = false) -> CMSampleBuffer {
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480)!
        buffer.frameLength = 480
        for i in 0..<480 {
            buffer.int16ChannelData![0][i] = silent ? 0 : Int16(32_767 * tone(start + i, 880, rate))
        }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                        presentationTimeStamp: CMTime(value: Int64(start), timescale: 48_000),
                                        decodeTimeStamp: .invalid)
        var size = 2
        precondition(CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription,
            sampleCount: 480, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
            sampleSizeArray: &size, sampleBufferOut: &sample) == noErr)
        precondition(CMSampleBufferSetDataBufferFromAudioBufferList(sample!, blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil, flags: 0, bufferList: buffer.audioBufferList) == noErr)
        precondition(CMSampleBufferSetDataReady(sample!) == noErr)
        return sample!
    }

    static func pad(_ start: Int) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441)!
        pcm.frameLength = 441
        for i in 0..<441 {
            pcm.floatChannelData![0][i] = tone(start + i, 440, 44_100)
            pcm.floatChannelData![1][i] = tone(start + i, 660, 44_100)
        }
        return pcm
    }

    static func capture(_ plan: TakePlan) throws -> TakeResult {
        let feed = RecordingFeed()
        let video = plan.mode == .movie
        let check = plan.mode == .checkMic
        if video { feed.show(image(320, 180)) }
        let started = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
        let transition = DispatchSemaphore(value: 0)
        var saved: Result<TakeResult, Error>?
        var hasMic = false, hasPad = false
        let session = TakeSession(plan: plan, feed: feed) { event in
            switch event {
            case .started: started.signal()
            case .continued: fatalError("Unexpected movie recovery")
            case .paused: transition.signal()
            case .progress(let sample):
                if (sample.reading.mic?.peak ?? -100) > -30 { hasMic = true }
                if (sample.reading.iPad?.peak ?? -100) > -30 { hasPad = true }
            case .finishing: break
            case .complete(let result):
                saved = result
                finished.signal()
                started.signal()
            }
        }
        session.start()
        let deadline = DispatchTime.now() + 10
        if video {
            // Live inputs run while the MOV encoder opens. Waiting for .started
            // here would prepend the entire cold start as silence to our tones.
            precondition(plan.iPadDB != nil)
            while !feed.wantsAudio {
                if finished.wait(timeout: .now() + .milliseconds(1)) == .success {
                    return try saved!.get()
                }
                precondition(DispatchTime.now() < deadline, "Movie input did not open")
            }
        } else {
            precondition(started.wait(timeout: deadline) == .success)
            if finished.wait(timeout: .now()) == .success { return try saved!.get() }
        }
        precondition(feed.wantsAudio == (plan.iPadDB != nil))
        let blocks = check ? 700 : 70
        for segment in 0..<(video ? 2 : 1) {
            let first = ProcessInfo.processInfo.systemUptime
            for i in 0..<blocks {
                let time = first + Double(i) / 100
                // Keep the tone well away from zero at the join so a hard
                // splice is detectable in the decoded MOV, even after mastering.
                let phase = plan.embedsTracks ? 9 : 0
                session.inject(microphone(i * 480 + phase, silent: check && i < 205), at: time)
                if video {
                    // Simulate backpressure after the mix or voice already committed.
                    if plan.embedsTracks && i == 37 { session.deferNextAudio(track: segment + 1) }
                    feed.audio(pad(i * 441 + phase), timestamp: UInt32(i * 441), arrival: time + 0.01)
                    if i == 30 { feed.show(image(180, 320, red: true)) }
                }
                let remaining = time + 0.01 - ProcessInfo.processInfo.systemUptime
                if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
            }
            if video && segment == 0 {
                // Request the cut on the source timeline, even on a cold writer.
                session.setPaused(true)
                precondition(started.wait(timeout: deadline) == .success)
                if finished.wait(timeout: .now()) == .success { return try saved!.get() }
                precondition(transition.wait(timeout: .now() + 3) == .success)
                let recorded = session.markerClock.seconds()
                print("First movie segment: \(recorded)s")
                precondition(abs(recorded - Double(blocks) / 100) < 0.3, "Unexpected duration before pause")
                Thread.sleep(forTimeInterval: 0.5)
                session.setPaused(false)
                precondition(transition.wait(timeout: .now() + 3) == .success)
            }
        }
        if video { feed.clear() } else if !check { session.stop() }
        precondition(finished.wait(timeout: .now() + 10) == .success)
        let result = try saved!.get()
        precondition(!feed.wantsAudio && hasMic && hasPad == video)
        precondition(result.interruption == (video ? .mirror : nil))
        return result
    }

    static func amplitude(_ audio: [Float], _ channels: Int, _ hz: Double, _ channel: Int, _ start: Int) -> Double {
        var x = 0.0, y = 0.0
        for i in start..<(start + 14_400) {
            let phase = 2 * Double.pi * hz * Double(i) / rate
            let sample = Double(audio[i * channels + channel])
            x += sample * cos(phase)
            y += sample * sin(phase)
        }
        return 2 * hypot(x, y) / 14_400
    }

    /// Also supplies the muted playback fixture in the SwiftUI review.
    static func editingMovie(_ folder: URL) async throws -> URL {
        var voice = VoiceSettings()
        voice.bypass()
        voice.gain = -3
        let url = folder.appendingPathComponent("Tracks.mov")
        let plan = TakePlan(mode: .movie, url: url, voice: voice, iPadDB: -6, normalize: true, separateTracks: true)
        precondition(plan.embedsTracks)
        precondition(!TakePlan(mode: .wave, voice: voice, iPadDB: 0, separateTracks: true).embedsTracks)
        precondition(!TakePlan(mode: .movie, voice: voice, separateTracks: true).embedsTracks)
        precondition(!TakePlan(mode: .movie, iPadDB: 0, separateTracks: true).embedsTracks)
        let result = try capture(plan)
        precondition(result.url == url && result.originals.isEmpty && !result.normalizationFailed)
        guard let loudness = result.loudness else { fatalError("Expected the mastered playback mix") }
        precondition(abs(loudness.integrated + 16) < 0.1 && loudness.peak <= -1)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let levels = try await RecordingProbe.analyze(url)
        precondition(tracks.count == 3 && levels.count == 3 && levels.allSatisfy { ($0.peak ?? -100) > -30 })
        let length = try await tracks[0].load(.timeRange)
        precondition(length.start == .zero && abs(length.duration.seconds - 1.4) < 0.3)
        var decoded = [[Float]]()
        for (i, track) in tracks.enumerated() {
            let enabled = try await track.load(.isEnabled)
            let range = try await track.load(.timeRange)
            let formats = try await track.load(.formatDescriptions)
            let format = CMAudioFormatDescriptionGetStreamBasicDescription(formats[0])!.pointee
            let channels = i == 1 ? 1 : 2
            precondition(enabled == (i == 0) && range == length)
            precondition(format.mChannelsPerFrame == UInt32(channels) && format.mSampleRate == rate)
            precondition(format.mBitsPerChannel == 24 && format.mFormatID == kAudioFormatLinearPCM)
            let audio = try readMix(asset, track)
            precondition(CMTime(value: Int64(audio.count / channels), timescale: 48_000) == length.duration)
            // Check the full join region, including any padded input gap.
            // Ignore the two file boundaries. Normalized and dry levels differ.
            func maxStep(_ region: Range<Int>) -> Float {
                var peak: Float = 0
                for f in region {
                    for c in 0..<channels {
                        let j = f * channels + c
                        peak = max(peak, abs(audio[j] - audio[j - channels]))
                    }
                }
                return peak
            }
            let steady = maxStep(8_000..<22_400)
            let join = maxStep(25_000..<45_000)
            print("Decoded pause track \(i + 1) peak step \(join), steady \(steady)")
            precondition(steady > 0 && join <= steady * 1.2)
            decoded.append(audio)
        }
        // Check both sides of the pause, including gain and cross-talk.
        for start in [8_000, 44_000] {
            precondition(abs(amplitude(decoded[1], 1, 880, 0, start) - 0.085) < 0.005)
            for c in 0...1 {
                let hz = c == 0 ? 440.0 : 660.0
                precondition(amplitude(decoded[0], 2, 880, c, start) > 0.08)
                precondition(amplitude(decoded[0], 2, hz, c, start) > 0.05)
                precondition(amplitude(decoded[1], 1, hz, 0, start) < 0.001)
                precondition(abs(amplitude(decoded[2], 2, hz, c, start) - 0.060) < 0.005)
                precondition(amplitude(decoded[2], 2, 880, c, start) < 0.001)
                precondition(amplitude(decoded[2], 2, c == 0 ? 660 : 440, c, start) < 0.001)
            }
        }
        let picture = try await asset.loadTracks(withMediaType: .video)
        precondition(picture.count == 1)
        try checkPicture(asset, picture[0])
        let editURL = folder.appendingPathComponent("Resolve.mov")
        try await EditingMovie.save(from: url, to: editURL)
        let copy = AVURLAsset(url: editURL)
        let stems = try await copy.loadTracks(withMediaType: .audio)
        precondition(stems.count == 2)
        for (i, stem) in stems.enumerated() {
            let audio = try readMix(copy, stem)
            precondition(audio == decoded[i + 1], "Editing copy changed the source samples")
        }
        let copiedPicture = try await copy.loadTracks(withMediaType: .video)
        precondition(copiedPicture.count == 1)
        try checkPicture(copy, copiedPicture[0])
        do {
            try await EditingMovie.save(from: url, to: editURL)
            fatalError("Unexpected overwrite")
        } catch TakeError.saving {}
        print("Two-track editing copy retained video, mono voice and stereo iPad without the mix.")
        print("MOV Mix, Voice and iPad tracks passed playback flags, sync, isolation, gain, pause, retry and normalization.")
        return url
    }

    static func verify(_ url: URL, video: Bool) async throws {
        let probe = try await RecordingProbe.analyze(url)
        precondition(probe.count == 1 && probe.first?.result == .signal)
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        print("Saved \(url.pathExtension) \(seconds)s peak \(probe[0].peak!) dBFS")
        precondition(abs(seconds - (video ? 1.4 : 0.7)) < 0.3)
        let sound = try await asset.loadTracks(withMediaType: .audio)
        let desc = try await sound[0].load(.formatDescriptions)
        let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc[0])!.pointee
        precondition(asbd.mFormatID == kAudioFormatLinearPCM && asbd.mSampleRate == rate)
        precondition(asbd.mChannelsPerFrame == 2 && asbd.mBitsPerChannel == 24)
        let audio = try readMix(asset, sound[0])
        for start in (video ? [8_000, 44_000] : [8_000]) {
            for c in 0...1 {
                precondition(amplitude(audio, 2, 880, c, start) > 0.09)
                precondition(amplitude(audio, 2, c == 0 ? 660 : 440, c, start) < 0.01)
                if video { precondition(amplitude(audio, 2, c == 0 ? 440 : 660, c, start) > 0.09) }
            }
        }
        let tracks = try await asset.loadTracks(withMediaType: .video)
        precondition(tracks.count == (video ? 1 : 0))
        if video { try checkPicture(asset, tracks[0]) }
    }

    static func readMix(_ asset: AVAsset, _ sound: AVAssetTrack) throws -> [Float] {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: sound, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        precondition(reader.startReading())
        var audio = [Float]()
        while let sample = output.copyNextSampleBuffer() {
            let block = CMSampleBufferGetDataBuffer(sample)!
            let bytes = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: bytes / 4)
            let status = chunk.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!)
            }
            precondition(status == noErr)
            audio += chunk
        }
        precondition(reader.status == .completed)
        return audio
    }

    static func checkPicture(_ asset: AVAsset, _ track: AVAssetTrack) throws {
        let picture = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        picture.add(frames)
        precondition(picture.startReading())
        var blue = false, red = false
        while let sample = frames.copyNextSampleBuffer() {
            let pixel = CMSampleBufferGetImageBuffer(sample)!
            precondition(CVPixelBufferGetWidth(pixel) == 320 && CVPixelBufferGetHeight(pixel) == 180)
            CVPixelBufferLockBaseAddress(pixel, .readOnly)
            let center = CVPixelBufferGetBaseAddress(pixel)!.advanced(by: CVPixelBufferGetBytesPerRow(pixel)*90 + 4*160)
            let color = center.assumingMemoryBound(to: UInt8.self)
            if color[0] > 140 && color[2] < 100 { blue = true }
            if color[2] > 140 && color[0] < 100 { red = true }
            CVPixelBufferUnlockBaseAddress(pixel, .readOnly)
        }
        precondition(picture.status == .completed && red && blue)
    }

    static func interruptedMovie(_ folder: URL) async throws {
        let disk = NSError(domain: AVFoundationErrorDomain, code: AVError.diskFull.rawValue)
        precondition(!MovieRecovery.canContinue(disk))
        let io = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let wrapped = NSError(domain: AVFoundationErrorDomain, code: AVError.unknown.rawValue,
                              userInfo: [NSUnderlyingErrorKey: io, NSFilePathErrorKey: "private-path"])
        precondition(!MovieRecovery.canContinue(wrapped))
        let nested = NSError(domain: AVFoundationErrorDomain, code: AVError.unknown.rawValue,
                             userInfo: [NSUnderlyingErrorKey: wrapped])
        precondition(!MovieRecovery.canContinue(nested))
        precondition(!MovieRecovery.diagnostic(wrapped).contains("private-path"))

        let suite = "iPadCast.Test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = RecordingDiagnostics(defaults: defaults)
        precondition(RecordingDiagnostics.report(defaults: defaults).contains("No recording incidents"))
        let privateError = NSError(domain: "secret-device-id", code: -9, userInfo: [
            NSLocalizedDescriptionKey: "pairing-code", NSUnderlyingErrorKey: wrapped
        ])
        for i in 0...20 {
            log.record(.interrupted, frames: (i + 1) * 48_000, reason: .storage, error: privateError)
        }
        let history = RecordingDiagnostics.report(defaults: defaults)
        precondition(history.components(separatedBy: "outcome=").count == 21)
        precondition(!history.contains("elapsed_ms=1000 |") && history.contains("elapsed_ms=21000 |"))
        precondition(history.contains("reason=storage") && history.contains("Error -9 (AVFoundation -11800)"))
        for key in ["pairing-code", "secret-device-id", "private-path"] { precondition(!history.contains(key)) }
        defaults.removePersistentDomain(forName: suite)

        let burst = RecordingFeed()
        burst.bufferVideo(true)
        let testFrame = image(320, 180)
        for _ in 0..<16 { burst.show(testFrame) }
        let pending = burst.pendingVideo(after: nil)
        precondition(pending.pictures.count == 12 && pending.dropped == 4)
        let retry = burst.pendingVideo(after: pending.pictures[4].sequence)
        precondition(retry.pictures.count == 7 && retry.dropped == 0)
        burst.bufferVideo(false)
        precondition(burst.pendingVideo(after: nil).pictures.isEmpty && burst.frame != nil)
        burst.clear()
        precondition(burst.frame == nil)

        // 1080p BGRA needs more than 64 MiB for twelve arrivals.
        // Resume and steady state continue to use the normal budget.
        let hd = image(1920, 1080)
        let bytes = CVPixelBufferGetDataSize(hd)
        burst.bufferVideo(true, warmingEncoder: true)
        for _ in 0..<12 { burst.show(hd) }
        let firstDrain = burst.pendingVideo(after: nil)
        precondition(firstDrain.pictures.count == min(12, 96 * 1024 * 1024 / bytes))
        _ = burst.pendingVideo(after: firstDrain.pictures.last!.sequence)
        for _ in 0..<12 { burst.show(hd) }
        precondition(burst.pendingVideo(after: nil).pictures.count == min(12, 64 * 1024 * 1024 / bytes))
        burst.bufferVideo(false)
        burst.clear()

        let url = folder.appendingPathComponent("interrupted.mov")
        var dry = VoiceSettings()
        dry.bypass()
        let plan = TakePlan(mode: .movie, url: url, voice: dry, keepSources: true, normalize: true)
        let feed = RecordingFeed()
        let blue = image(320, 180), red = image(320, 180, red: true)
        feed.show(blue)
        let started = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
        var saved: Result<TakeResult, Error>?
        var resumes = 0, progress = 0.0
        let session = TakeSession(plan: plan, feed: feed, diagnostics: log) { event in
            switch event {
            case .started: started.signal()
            case .progress(let p):
                precondition(p.seconds >= progress)
                progress = p.seconds
            case .continued(let detail):
                precondition(detail.hasPrefix("AVFoundation "))
                resumes += 1
            case .complete(let value):
                saved = value
                finished.signal()
            default: break
            }
        }
        session.start()
        precondition(started.wait(timeout: .now() + 10) == .success)
        let start = ProcessInfo.processInfo.systemUptime
        for i in 0..<810 {
            let time = start + Double(i) / 100
            session.inject(microphone(i * 480), at: time)
            if i == 100 { feed.show(red) }
            if i == 205 || i == 775 { session.deferNextAudio() }
            if (450..<745).contains(i) && i % 4 == 0 { feed.show(i % 8 == 0 ? red : blue) }
            if i == 650 { session.injectLateFrame(); feed.show(red) }
            if i == 745 { feed.show(blue) }
            let remaining = time + 0.01 - ProcessInfo.processInfo.systemUptime
            if remaining > 0 { try await Task.sleep(nanoseconds: UInt64(remaining * 1e9)) }
        }
        session.stop()
        precondition(finished.wait(timeout: .now() + 10) == .success)
        let take = try saved!.get()
        precondition(resumes == 1 && progress > 8 && take.interruption == nil)
        precondition(take.earlierMovie == url && take.url?.lastPathComponent == "interrupted - Part 2.mov")
        precondition(take.writerDiagnostic != nil && take.loudness == nil && take.normalizationFailed)
        let report = RecordingDiagnostics.report(defaults: UserDefaults(suiteName: suite)!)
        precondition(report.contains("outcome=continuedInNewFile") && report.contains("outcome=savedAfterRecovery"))
        precondition(report.contains("macOS") && report.contains("error=\(take.writerDiagnostic!)"))
        precondition(!report.contains(folder.path) && !report.contains(url.lastPathComponent))
        print("Local diagnostics preserved timing, recovery and error codes without recording paths or device details.")
        let mic = try AVAudioFile(forReading: take.originals[0])
        let raw = AVAudioPCMBuffer(pcmFormat: mic.processingFormat, frameCapacity: UInt32(mic.length))!
        try mic.read(into: raw)
        var mix = [Float]()
        for part in [url, take.url!] {
            let asset = AVURLAsset(url: part)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            let video = try await asset.loadTracks(withMediaType: .video)
            try checkPicture(asset, video[0])
            if part == take.url {
                let reader = try AVAssetReader(asset: asset)
                // A compressed MOV reader also emits zero-sample edit
                // markers. Measure actual decoded pictures.
                let track = AVAssetReaderTrackOutput(track: video[0], outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ])
                reader.add(track)
                precondition(reader.startReading())
                var times = [Double]()
                while let sample = track.copyNextSampleBuffer() {
                    times.append(sample.presentationTimeStamp.seconds)
                }
                precondition(reader.status == .completed && times.count > 2 && times[0] == 0)
                precondition(times[1] > 0 && times[1] < 0.2)
                precondition(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
                print("Recovered part second picture at \(times[1]) s.")
            }
            mix += try readMix(asset, audio[0])
        }
        precondition(mix.count == Int(raw.frameLength) * 2)
        for i in 0..<Int(raw.frameLength) {
            precondition(abs(mix[i * 2] - raw.floatChannelData![0][i]) < 0.00001)
        }
        print("Continued after writer failure, both movies decoded and \(raw.frameLength) mixed frames matched the mic.")
    }

    static func mastering(_ folder: URL) throws {
        let empty = ProgramMeter()
        empty.add([Float](repeating: 0, count: 96_000))
        empty.finish()
        precondition(empty.integrated == nil && empty.peaks.max() == 0)
        let samples = (0..<48_000).map { i in Float(0.1 * sin(2 * Double.pi * Double(i) / 48)) }
        let reference = ProgramMeter()
        reference.add(samples.flatMap { [$0, $0] })
        reference.finish()
        precondition(abs(reference.integrated! + 20) < 0.05)
        // The 12 kHz burst has about 3 dB of intersample overshoot.
        var burst = [Float]()
        for i in 0..<4_817 {
            let a: Float = (1_001...2_000).contains(i) ? (i % 4 < 2 ? 0.73 : -0.73) : 0
            burst += [a, -a]
        }
        let fast = ProgramMeter()
        for i in stride(from: 0, to: burst.count, by: 451) {
            fast.add(Array(burst[i..<min(i + 451, burst.count)]))
        }
        fast.finish()
        precondition(fast.integrated == nil && fast.peaks.count == 21 && fast.peaks.max()! > 1)
        var voice = samples + samples
        voice[43_210] = 0.78
        let playback = MixLoudness.preview(voice)
        let preview = ProgramMeter()
        preview.add(playback.flatMap { [$0, $0] })
        preview.finish()
        precondition(abs(preview.integrated! + 16) < 0.1 && preview.peaks.max()! <= 0.891251)

        for video in [false, true] {
            let url = folder.appendingPathComponent(video ? "video-program.mov" : "audio-program.wav")
            var dry = VoiceSettings()
            dry.bypass()
            let result = try capture(TakePlan(mode: video ? .movie : .wave, url: url, voice: dry,
                                              iPadDB: video ? 0 : nil, keepSources: true, normalize: true))
            precondition(!result.normalizationFailed && result.loudness != nil)
            let file = ProgramMeter()
            try TakeMaster.read(url, consume: file.add)
            file.finish()
            let level = MixLoudness(file)
            print("Normalized \(url.pathExtension)", level.integrated!, "LUFS", level.truePeak!, "dBTP")
            precondition(abs(level.integrated! + 16) < 0.1 && level.truePeak! <= -1)
            let mic = try AVAudioFile(forReading: result.originals[0])
            let original = try Data(contentsOf: url)
            var attempted = false
            do {
                try TakeMaster.process(url, frames: Int(mic.length), validate: { _ in
                    attempted = true
                    throw TakeError.saving
                }) { _ in 0.25 }
                fatalError("A failed validation replaced the mix")
            } catch TakeError.saving {}
            let unchanged = try Data(contentsOf: url)
            precondition(attempted && original == unchanged)
        }
        print("Integrated level, intersample peaks, short tail, silence, preview, save and rollback passed.")
    }

    @MainActor static func controller(_ folder: URL) async throws {
        let name = "iPadCast.RecordingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(folder, forKey: "localRecordingDirectory")
        defaults.set(MicDevice.off, forKey: "localMic")
        let feed = RecordingFeed()
        let controls = LocalRecorder(feed: feed, defaults: defaults)
        precondition(!controls.configured && !controls.keepSources && controls.style == .balanced)
        controls.voice.roomSpectrum = [Float](repeating: 0.01, count: 513)
        controls.voice.gain = 4
        controls.select(.highFidelity)
        precondition(controls.voice == .highFidelity)
        controls.voice.gain = 2
        controls.deviceID = MicDevice.system
        controls.select(.balanced)
        precondition(controls.voice.roomSpectrum == nil && controls.voice.gain == 4)
        controls.select(.highFidelity)
        precondition(controls.voice.gain == 2 && !controls.voice.denoise)
        controls.voice = controls.style.preset
        controls.deviceID = MicDevice.off
        func waitFor(_ condition: () -> Bool) async throws {
            for _ in 0..<500 {
                if condition() { return }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            fatalError("Timed out waiting for \(controls.state) \(controls.notice)")
        }
        precondition(!controls.hasMic && controls.movie && controls.includePad)
        controls.start()
        precondition(!controls.active && !controls.notice.isEmpty)
        controls.movie = false
        precondition(!controls.includePad)
        controls.saveRecordingDefaults()
        precondition(!controls.configured)
        controls.includePad = true
        // The test tone peaks at -18.42 dBFS. Use an explicit fader value
        // well clear of the -24 dBFS warning boundary and verify both sides.
        precondition(controls.normalize)
        precondition(!controls.separateTracks)
        controls.separateTracks = true
        controls.normalize = false // Exercise the unchanged manual fader path.
        controls.iPadDB = 0
        controls.keepSources = true
        controls.movieSound = false
        controls.saveRecordingDefaults()
        precondition(controls.configured && !controls.active && !feed.wantsAudio)
        let saved = LocalRecorder(feed: feed, defaults: defaults)
        precondition(!saved.normalize && saved.separateTracks)
        precondition(saved.voice == .highFidelity && saved.style == .highFidelity && !saved.hasMic && saved.iPadDB == 0)
        precondition(saved.configured && !saved.movie && !saved.movieSound && saved.includePad && saved.keepSources)
        controls.keepSources = false
        controls.movie = true
        controls.includePad = true
        controls.saveRecordingDefaults()
        controls.movie = false // Welcome shortcut does not change the saved file format.
        let again = LocalRecorder(feed: feed, defaults: defaults)
        precondition(again.configured && again.movie && again.movieSound && again.waveSound && !again.keepSources)
        print("First use, valid defaults, audio shortcut, per-mode gains and device changes passed.")
        controls.start()
        // Still on the caller's main-actor turn, before session creation.
        precondition(controls.state == .starting && controls.canMark)
        precondition(controls.markShortcut("3", at: ProcessInfo.processInfo.systemUptime))
        try await waitFor { controls.state == .recording }
        precondition(controls.markers.count == 1 && controls.markers.first?.title == "Slip")
        precondition(controls.markers.first?.seconds == 0)
        try await Task.sleep(nanoseconds: 30_000_000)
        controls.mark(.example)
        try await Task.sleep(nanoseconds: 65_000_000)
        controls.mark(.retake)
        precondition(controls.markers.count == 3 && controls.markers[1].seconds >= 0.025)
        precondition(controls.markers[2].seconds - controls.markers[1].seconds >= 0.055)
        for i in 0..<55 {
            feed.audio(pad(i * 441), timestamp: UInt32(i * 441), arrival: ProcessInfo.processInfo.systemUptime)
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        controls.mark(.example)
        precondition(controls.elapsed > 0 && controls.markerFile != nil && controls.markers.count == 4)
        controls.togglePause()
        precondition(!controls.markShortcut("2", at: ProcessInfo.processInfo.systemUptime))
        try await waitFor { controls.state == .paused }
        controls.mark(.retake)
        precondition(controls.markers.count == 4)
        for _ in 0..<3 {
            let count = controls.markers.count
            precondition(!controls.markShortcut("1", at: ProcessInfo.processInfo.systemUptime))
            controls.togglePause()
            let resume = ProcessInfo.processInfo.systemUptime
            // Keep the main actor busy until two key events have arrived.
            // The capture queue can resume before its UI callback runs.
            usleep(110_000)
            precondition(controls.state == .pausing && controls.canMark)
            precondition(!controls.markShortcut("4", at: resume + 0.020))
            precondition(controls.markShortcut("1", at: resume + 0.030))
            precondition(controls.markShortcut("2", at: resume + 0.100))
            try await waitFor { controls.state == .recording }
            precondition(controls.markers.count == count + 2)
            let first = controls.markers[count], second = controls.markers[count + 1]
            precondition(first.title.hasPrefix("Example ") && second.title == "Retake")
            precondition(abs(second.seconds - first.seconds - 0.070) < 0.001)
            precondition(controls.markShortcut("3", at: ProcessInfo.processInfo.systemUptime))
            controls.togglePause()
            try await waitFor { controls.state == .paused }
            precondition(!controls.canMark && controls.markers.count == count + 3)
            let csv = try String(contentsOf: controls.markerFile!, encoding: .utf8)
            precondition(csv.split(whereSeparator: \.isNewline).count == controls.markers.count + 1)
        }
        var replied = false
        precondition(controls.finishForQuit { replied = true })
        try await waitFor { replied && !controls.active && !controls.verifying }
        precondition(!feed.wantsAudio && controls.lastFile?.pathExtension == "wav")
        let first = controls.lastFile
        print("Controller mix with unity gain: \(String(describing: controls.verified?.peak)) dBFS")
        precondition(controls.verified?.result == .signal && abs(controls.verified!.peak! + 18.42) < 0.5)
        precondition(controls.silent.isEmpty && controls.originals.isEmpty)
        controls.iPadDB = -9
        controls.start()
        try await waitFor { controls.state == .recording }
        precondition(controls.markers.isEmpty && controls.markerFile == nil)
        for i in 0..<35 {
            feed.audio(pad(i * 441), timestamp: UInt32(i * 441), arrival: ProcessInfo.processInfo.systemUptime)
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        controls.stop()
        try await waitFor { !controls.active && !controls.verifying }
        print("Controller mix with -9 dB gain: \(String(describing: controls.verified?.peak)) dBFS")
        precondition(controls.lastFile != first && controls.verified?.result == .low)
        precondition(abs(controls.verified!.peak! + 27.42) < 0.5 && controls.silent.isEmpty)
        print("In-app controls, mic off, persistence, markers, quit while paused and automatic file verification passed.")
    }

    static func movieTiming() {
        precondition(RecordingFeed.presentation(usb: false, codec: 8, at: 100) == nil)
        precondition(RecordingFeed.presentation(usb: true, codec: 2, at: 100) == nil)
        precondition(RecordingFeed.presentation(usb: true, codec: 8, at: 100) == 100.25)
        let feed = RecordingFeed()
        let packet = pad(0)
        feed.audio(packet, timestamp: 1, arrival: 100, presentation: 100.25)
        var live = 0
        let early = feed.listen { _, _, _, _ in live += 1 }
        precondition(early.count == 1 && early.first?.start == 100.25 && live == 0)
        feed.audio(packet, timestamp: 2, arrival: 100.01, presentation: 100.26)
        precondition(live == 1)
        feed.listen(nil)
        feed.audio(packet, timestamp: 3, arrival: 101, presentation: 101.25)
        let resumed = feed.listen { _, _, _, _ in live += 1 }
        precondition(resumed.count == 1 && resumed[0].timestamp == 3)
        feed.flushAudio()
        precondition(feed.listen { _, _, _, _ in }.isEmpty)
        print("USB movie timing, early iPad audio at start/resume, stream reset and other routes passed.")
    }

    // Hold a real writer tick across each control request, like a slow
    // first image conversion. No assumptions about encoder or runner speed.
    static func delayedControls(_ folder: URL) throws {
        let url = folder.appendingPathComponent("delayed-controls.wav")
        let plan = TakePlan(mode: .wave, url: url, iPadDB: 0)
        let occupied = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let paused = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
        var holdNextTick = true
        var progress = 0.0
        var saved: Result<TakeResult, Error>?
        let session = TakeSession(plan: plan, feed: RecordingFeed()) { event in
            switch event {
            case .progress(let sample):
                progress = sample.seconds
                guard holdNextTick else { break }
                holdNextTick = false
                occupied.signal()
                precondition(release.wait(timeout: .now() + 5) == .success)
            case .paused(true): paused.signal()
            case .paused(false): holdNextTick = true
            case .complete(let result):
                saved = result
                finished.signal()
            default: break
            }
        }
        session.start()
        for stop in [false, true] {
            precondition(occupied.wait(timeout: .now() + 5) == .success)
            Thread.sleep(forTimeInterval: 0.04) // Let the next timer tick become due.
            let before = session.markerClock.seconds()
            if stop { session.stop() } else { session.setPaused(true) }
            let after = session.markerClock.seconds()
            Thread.sleep(forTimeInterval: 0.4)
            release.signal()
            precondition((stop ? finished : paused).wait(timeout: .now() + 5) == .success)
            let cut = session.markerClock.seconds()
            precondition(progress == cut, "Progress did not reach the confirmed cut")
            precondition((before...after).contains(cut), "Delayed control moved the cut to \(cut)s")
            if !stop { session.setPaused(false) }
        }
        let result = try saved!.get()
        let audio = try AVAudioFile(forReading: url)
        precondition(result.url == url && audio.length == Int64((session.markerClock.seconds() * rate).rounded()))
        print("Pause and stop held their requested sample positions across 400 ms writer stalls.")
    }

    static func disconnectedBeforeStart() {
        let feed = RecordingFeed()
        let failed = DispatchSemaphore(value: 0)
        let session = TakeSession(plan: TakePlan(mode: .movie), feed: feed) { event in
            if case .complete(.failure(TakeError.noPicture)) = event { failed.signal() }
        }
        session.start()
        precondition(failed.wait(timeout: .now() + 3) == .success)
        // Mirroring can resume without starting another recording.
        feed.show(image(320, 180))
        precondition(feed.frame != nil && feed.pendingVideo(after: nil).pictures.isEmpty)
        print("Failed movie start released the recording queue and kept the preview available.")
    }

    static func main() async throws {
        movieTiming()
        setbuf(stdout, nil)
        disconnectedBeforeStart()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try delayedControls(folder)
        var original = VoiceSettings()
        original.bypass()
        for video in [false, true] {
            let url = folder.appendingPathComponent(video ? "take.mov" : "take.wav")
            let result = try capture(TakePlan(mode: video ? .movie : .wave, url: url,
                                             voice: original, iPadDB: video ? 0 : nil, keepSources: video))
            precondition(result.url == url && result.rawMic.isEmpty && result.silent.isEmpty)
            try await verify(url, video: video)
            precondition(result.originals.count == (video ? 2 : 0))
            if video {
                let main = AVURLAsset(url: url)
                let length = try await main.load(.duration).seconds
                for (i, audio) in result.originals.enumerated() {
                    let source = try AVAudioFile(forReading: audio)
                    precondition(source.processingFormat.channelCount == i + 1)
                    precondition(abs(Double(source.length) / rate - length) < 0.005)
                    let levels = try await RecordingProbe.analyze(audio)
                    precondition(levels.count == 1 && abs(levels[0].peak! + 18.42) < 0.5)
                }
                print("Separate mono microphone and stereo iPad WAVs aligned with the mixed movie.")
            }
            do {
                _ = try TakeWriter(url: url, first: nil, fps: 30)
                fatalError("Replaced a recording")
            } catch TakeError.saving {}
        }
        print("MOV, rotation, WAV, 24-bit stereo, 3 tones, pause, disconnect and overwrite checks passed.")
        let check = try capture(TakePlan(mode: .checkMic, voice: original))
        precondition(check.rawMic.count == 336_000 && check.url == nil && check.report?.advice == .low)
        print("Seven-second in-memory microphone check passed without a device.")
        _ = try await editingMovie(folder)
        try mastering(folder)
        try await interruptedMovie(folder)
        try await controller(folder)
    }
}
