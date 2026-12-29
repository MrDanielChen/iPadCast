import AVFoundation

/// Resolve can ignore MOV playback flags. For an editor that enables every
/// track, make a separate lossless file that physically omits the mix.
/// The original remains playable and is never opened for writing.
enum EditingMovie {
    enum Failure: Error {
        case invalidLayout, missingFormat, cannotCopyTrack, readerStopped, writerStopped
        case invalidTrackCount, invalidDuration, invalidPCM
    }

    static func save(from source: URL, to destination: URL) async throws {
        let files = FileManager.default
        guard source.isFileURL, destination.isFileURL,
              !files.fileExists(atPath: destination.path) else { throw TakeError.saving }
        let asset = AVURLAsset(url: source)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        guard audio.count == 3, video.count == 1 else { throw Failure.invalidLayout }
        let length = try await audio[0].load(.timeRange)
        guard length.start == .zero, length.duration.seconds > 0 else { throw Failure.invalidDuration }

        let temp = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mov")
        defer { try? files.removeItem(at: temp) }
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: temp, fileType: .mov)
        writer.movieTimeScale = 48_000
        // No composition timeline or encoder. Submit the existing H.264
        // and PCM sample buffers with their original time bases intact.
        var pipes = [(AVAssetReaderTrackOutput, AVAssetWriterInput)]()
        for track in [video[0], audio[1], audio[2]] {
            let range = try await track.load(.timeRange)
            guard range.start == .zero, track.mediaType == .video || range == length else {
                throw Failure.invalidDuration
            }
            let formats = try await track.load(.formatDescriptions)
            guard let format = formats.first else { throw Failure.missingFormat }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            output.alwaysCopiesSampleData = false
            let input = AVAssetWriterInput(mediaType: track.mediaType, outputSettings: nil, sourceFormatHint: format)
            input.marksOutputTrackAsEnabled = true
            if track.mediaType == .video {
                input.mediaTimeScale = try await track.load(.naturalTimeScale)
                input.transform = try await track.load(.preferredTransform)
            } else {
                let label = AVMutableMetadataItem()
                label.identifier = .quickTimeMetadataDisplayName
                label.value = (pipes.count == 1 ? "Voice" : "iPad") as NSString
                input.metadata = [label]
            }
            guard reader.canAdd(output), writer.canAdd(input) else { throw Failure.cannotCopyTrack }
            reader.add(output)
            writer.add(input)
            pipes.append((output, input))
        }
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard reader.startReading() else { throw reader.error ?? Failure.readerStopped }
        guard writer.startWriting() else { throw writer.error ?? Failure.writerStopped }
        writer.startSession(atSourceTime: .zero)
        // Drain inputs fairly. Don't read the next sample if its destination
        // is applying backpressure, and bound the wait for a stalled writer.
        var progress = ProcessInfo.processInfo.systemUptime
        while !pipes.isEmpty {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? Failure.writerStopped }
            var advanced = false
            for i in pipes.indices.reversed() {
                let (output, input) = pipes[i]
                guard input.isReadyForMoreMediaData else { continue }
                advanced = true
                try autoreleasepool {
                    if let buffer = output.copyNextSampleBuffer() {
                        guard input.append(buffer) else { throw writer.error ?? Failure.writerStopped }
                    } else {
                        guard reader.status == .reading || reader.status == .completed else {
                            throw reader.error ?? Failure.readerStopped
                        }
                        input.markAsFinished()
                        pipes.remove(at: i)
                    }
                }
            }
            if advanced { progress = ProcessInfo.processInfo.systemUptime }
            else {
                guard ProcessInfo.processInfo.systemUptime - progress < 15 else { throw TakeError.timeout }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
        }
        guard reader.status == .completed else { throw reader.error ?? Failure.readerStopped }
        writer.endSession(atSourceTime: length.end)
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.writerStopped }
        try Task.checkCancellation()

        let copy = AVURLAsset(url: temp)
        let tracks = try await copy.loadTracks(withMediaType: .audio)
        let pictures = try await copy.loadTracks(withMediaType: .video)
        guard tracks.count == 2, pictures.count == 1 else { throw Failure.invalidTrackCount }
        for (index, track) in tracks.enumerated() {
            let formats = try await track.load(.formatDescriptions)
            let range = try await track.load(.timeRange)
            guard range == length else { throw Failure.invalidDuration }
            guard let pcm = formats.first?.audioStreamBasicDescription,
                  pcm.mFormatID == kAudioFormatLinearPCM, pcm.mBitsPerChannel == 24,
                  pcm.mSampleRate == 48_000, pcm.mChannelsPerFrame == (index == 0 ? 1 : 2)
            else { throw Failure.invalidPCM }
        }
        try files.moveItem(at: temp, to: destination)
    }
}
