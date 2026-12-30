import AVFoundation

enum RecordingProbe {
    enum Failure: Error { case unreadable, noTracks }

    /// Analyze the first 30 seconds of a user-chosen local file, off the UI
    /// actor. Decode tracks independently so a loud mix can't mask a silent mic.
    static func analyze(_ url: URL) async throws -> [RecordingLevels] {
        guard url.isFileURL else { throw Failure.unreadable }
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw Failure.noTracks }
        var results: [RecordingLevels] = []
        var samples: [Float] = []
        for track in tracks {
            try Task.checkCancellation()
            let reader = try AVAssetReader(asset: asset)
            reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(value: 30, timescale: 1))
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ])
            guard reader.canAdd(output) else { throw Failure.unreadable }
            reader.add(output)
            guard reader.startReading() else { throw Failure.unreadable }
            var levels = RecordingLevels()
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
                let bytes = CMBlockBufferGetDataLength(block)
                guard bytes > 0 else { continue }
                let size = MemoryLayout<Float>.size
                guard bytes.isMultiple(of: size), bytes <= 16_777_216 else { throw Failure.unreadable }
                let count = bytes / size
                if samples.count < count { samples = [Float](repeating: 0, count: count) }
                let status = samples.withUnsafeMutableBytes {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!)
                }
                guard status == noErr else { throw Failure.unreadable }
                levels.add(samples.prefix(count))
            }
            guard reader.status == .completed else { throw Failure.unreadable }
            results.append(levels)
        }
        return results
    }
}
