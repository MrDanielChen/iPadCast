import AVFoundation

@main enum TakeTests {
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
            case .paused: transition.signal()
            case .progress(let sample):
                if (sample.reading.mic?.peak ?? -100) > -30 { hasMic = true }
                if (sample.reading.iPad?.peak ?? -100) > -30 { hasPad = true }
            case .finishing: break
            case .complete(let result):
                saved = result
                started.signal()
                finished.signal()
            }
        }
        session.start()
        precondition(started.wait(timeout: .now() + 10) == .success)
        if let saved { return try saved.get() }
        precondition(feed.wantsAudio == (plan.iPadDB != nil))
        let blocks = check ? 700 : 70
        for segment in 0..<(video ? 2 : 1) {
            let first = ProcessInfo.processInfo.systemUptime
            for i in 0..<blocks {
                let time = first + Double(i) / 100
                session.inject(microphone(i * 480, silent: check && i < 205), at: time)
                if video {
                    feed.audio(pad(i * 441), timestamp: UInt32(i * 441), arrival: time + 0.01)
                    if i == 30 { feed.show(image(180, 320, red: true)) }
                }
                let remaining = time + 0.01 - ProcessInfo.processInfo.systemUptime
                if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
            }
            if video && segment == 0 {
                session.setPaused(true)
                precondition(transition.wait(timeout: .now() + 3) == .success)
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
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: sound[0], outputSettings: [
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
        func amplitude(_ hz: Double, _ channel: Int, _ start: Int) -> Double {
            var x = 0.0, y = 0.0
            for i in start..<(start + 14_400) {
                let phase = 2 * Double.pi * hz * Double(i) / rate
                let sample = Double(audio[i * 2 + channel])
                x += sample * cos(phase)
                y += sample * sin(phase)
            }
            return 2 * hypot(x, y) / 14_400
        }
        for start in (video ? [8_000, 44_000] : [8_000]) {
            for c in 0...1 {
                precondition(amplitude(880, c, start) > 0.09)
                precondition(amplitude(c == 0 ? 660 : 440, c, start) < 0.01)
                if video { precondition(amplitude(c == 0 ? 440 : 660, c, start) > 0.09) }
            }
        }
        let tracks = try await asset.loadTracks(withMediaType: .video)
        precondition(tracks.count == (video ? 1 : 0))
        if video {
            let picture = try AVAssetReader(asset: asset)
            let frames = AVAssetReaderTrackOutput(track: tracks[0], outputSettings: [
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
    }

    static func main() async throws {
        setbuf(stdout, nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var original = VoiceSettings()
        original.bypass()
        for video in [false, true] {
            let url = folder.appendingPathComponent(video ? "take.mov" : "take.wav")
            let result = try capture(TakePlan(mode: video ? .movie : .wave, url: url,
                                             voice: original, iPadDB: video ? 0 : nil))
            precondition(result.url == url && result.rawMic.isEmpty)
            try await verify(url, video: video)
            do {
                _ = try TakeWriter(url: url, first: nil, fps: 30)
                fatalError("Replaced a recording")
            } catch TakeError.saving {}
        }
        print("MOV, rotation, WAV, 24-bit stereo, 3 tones, pause, disconnect and overwrite checks passed.")
        let check = try capture(TakePlan(mode: .checkMic, voice: original))
        precondition(check.rawMic.count == 336_000 && check.url == nil && check.report?.advice == .low)
        print("Seven-second in-memory microphone check passed without a device.")
    }
}
