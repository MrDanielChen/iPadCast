import AVFoundation

/// Resolve can ignore MOV playback flags. For an editor that enables every
/// track, make a separate, lossless file that physically omits the mix.
/// The original remains playable and is never opened for writing.
enum EditingMovie {
    static func save(from source: URL, to destination: URL) async throws {
        let files = FileManager.default
        guard source.isFileURL, destination.isFileURL,
              !files.fileExists(atPath: destination.path) else { throw TakeError.saving }
        let asset = AVURLAsset(url: source)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        guard audio.count == 3, video.count == 1 else { throw TakeError.inputFormat }
        let length = try await audio[0].load(.timeRange)
        guard length.start == .zero, length.duration.seconds > 0 else { throw TakeError.inputFormat }
        let composition = AVMutableComposition()
        for sourceTrack in [video[0], audio[1], audio[2]] {
            let range = try await sourceTrack.load(.timeRange)
            guard range.start == .zero, sourceTrack.mediaType == .video || range == length,
                  let target = composition.addMutableTrack(withMediaType: sourceTrack.mediaType,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw TakeError.inputFormat }
            try target.insertTimeRange(range, of: sourceTrack, at: .zero)
            target.isEnabled = true
            if sourceTrack.mediaType == .video {
                target.preferredTransform = try await sourceTrack.load(.preferredTransform)
            }
        }
        let temp = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mov")
        defer { try? files.removeItem(at: temp) }
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
        else { throw TakeError.videoOutput }
        exporter.outputURL = temp
        exporter.outputFileType = .mov
        await exporter.export()
        guard exporter.status == .completed else { throw exporter.error ?? TakeError.saving }
        try Task.checkCancellation()
        let copy = AVURLAsset(url: temp)
        let tracks = try await copy.loadTracks(withMediaType: .audio)
        let pictures = try await copy.loadTracks(withMediaType: .video)
        guard tracks.count == 2, pictures.count == 1 else { throw TakeError.saving }
        for (index, track) in tracks.enumerated() {
            let formats = try await track.load(.formatDescriptions)
            let range = try await track.load(.timeRange)
            guard range == length, let pcm = formats.first?.audioStreamBasicDescription,
                  pcm.mFormatID == kAudioFormatLinearPCM, pcm.mBitsPerChannel == 24,
                  pcm.mSampleRate == 48_000, pcm.mChannelsPerFrame == (index == 0 ? 1 : 2)
            else { throw TakeError.saving }
        }
        try files.moveItem(at: temp, to: destination)
    }
}
