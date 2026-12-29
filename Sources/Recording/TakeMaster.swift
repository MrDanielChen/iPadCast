import AVFoundation
import Darwin

/// The first track is the playable stereo mix. Only its 24-bit PCM extents
/// are changed in the copy, preserving editing tracks, video and timestamps.
enum TakeMaster {
    static func read(_ url: URL, consume: ([Float]) -> Void) throws {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try visit(url) { offset, _, count in
            let bytes = try block(file, offset, count)
            var samples = [Float](repeating: 0, count: count * 2)
            bytes.withUnsafeBytes { (data: UnsafeRawBufferPointer) in
                for i in samples.indices {
                    samples[i] = Float(decode(data, i * 3)) / 8_388_608
                }
            }
            consume(samples)
        }
    }

    static func process(_ url: URL, frames: Int, validate: (URL) throws -> Void = { _ in },
                        gain: (Int) -> Float) throws {
        let manager = FileManager.default
        let folder = url.deletingLastPathComponent()
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard frames > 0, info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, frames <= size / 6 else { throw TakeError.inputFormat }
        if let free = TakePlan.freeSpace(folder), free < Int64(size) + 100_000_000 {
            throw TakeError.storage
        }

        let temp = folder.appendingPathComponent(".\(UUID().uuidString).\(url.pathExtension)")
        defer { try? manager.removeItem(at: temp) }
        try manager.copyItem(at: url, to: temp)
        let output = try FileHandle(forUpdating: temp)
        do {
            try visit(url, expected: frames) { offset, start, count in
                var bytes = try block(output, offset, count)
                try bytes.withUnsafeMutableBytes { (data: UnsafeMutableRawBufferPointer) in
                    for i in 0..<count {
                        let scale = gain(start + i)
                        guard scale.isFinite, scale >= 0 else { throw TakeError.audioOutput }
                        for channel in 0..<2 {
                            let pos = i * 6 + channel * 3
                            let sample = Float(decode(UnsafeRawBufferPointer(data), pos)) * scale
                            let value = Int32(min(8_388_607, max(-8_388_608, sample.rounded())))
                            data[pos] = UInt8(truncatingIfNeeded: value)
                            data[pos + 1] = UInt8(truncatingIfNeeded: value >> 8)
                            data[pos + 2] = UInt8(truncatingIfNeeded: value >> 16)
                        }
                    }
                }
                try output.seek(toOffset: offset)
                try output.write(contentsOf: bytes)
            }
            try output.synchronize()
            try output.close()
        } catch {
            try? output.close()
            throw error
        }
        // Reopen the finished copy and check every PCM extent before the
        // same-directory rename. A failed write or rename leaves the take intact.
        guard try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize == size else { throw TakeError.saving }
        try visit(temp, expected: frames) { _, _, _ in }
        try validate(temp)
        guard rename(temp.path, url.path) == 0 else { throw TakeError.saving }
    }

    private static func decode(_ data: UnsafeRawBufferPointer, _ pos: Int) -> Int32 {
        let high = Int32(Int8(bitPattern: data[pos + 2]))
        return (high << 16) | (Int32(data[pos + 1]) << 8) | Int32(data[pos])
    }

    private static func block(_ file: FileHandle, _ offset: UInt64, _ count: Int) throws -> Data {
        try file.seek(toOffset: offset)
        guard let data = try file.read(upToCount: count * 6), data.count == count * 6 else {
            throw TakeError.saving
        }
        return data
    }

    private static func visit(_ url: URL, expected: Int? = nil,
                              body: (UInt64, Int, Int) throws -> Void) throws {
        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .audio)
        guard let track = tracks.first, tracks.count == 1 || (
                tracks.count == 3 && track.isEnabled &&
                tracks.dropFirst().allSatisfy { !$0.isEnabled && $0.timeRange == track.timeRange }),
              let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder(),
              let format = cursor.copyCurrentSampleFormatDescription().audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM, format.mSampleRate == 48_000,
              format.mChannelsPerFrame == 2, format.mBitsPerChannel == 24, format.mBytesPerFrame == 6,
              format.mFormatFlags & (kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsSignedInteger)
                == kAudioFormatFlagIsSignedInteger,
              let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            throw TakeError.inputFormat
        }
        let duration = track.timeRange.duration
        var start = 0
        var previousEnd: Int64 = 0
        while true {
            let range = cursor.currentChunkStorageRange
            let count = cursor.currentChunkInfo.chunkSampleCount
            guard count > 0, count <= size / 6, range.length == count * 6,
                  range.offset >= previousEnd, range.offset <= Int64(size) - range.length,
                  cursor.currentSampleIndexInChunk == 0, cursor.currentSampleStorageRange.length == 6,
                  cursor.presentationTimeStamp == CMTime(value: Int64(start), timescale: 48_000),
                  start + Int(count) <= (expected ?? Int.max) else { throw TakeError.inputFormat }
            previousEnd = range.offset + range.length
            for i in stride(from: 0, to: Int(count), by: 16_384) {
                try autoreleasepool {
                    try body(UInt64(range.offset) + UInt64(i * 6), start + i, min(16_384, Int(count) - i))
                }
            }
            start += Int(count)
            let step = cursor.stepInDecodeOrder(byCount: count)
            if step == count - 1 { break }
            guard step == count else { throw TakeError.inputFormat }
        }
        guard duration == CMTime(value: Int64(start), timescale: 48_000),
              expected == nil || start == expected else { throw TakeError.inputFormat }
    }
}
