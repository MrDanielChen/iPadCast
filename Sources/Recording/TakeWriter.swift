import AVFoundation
import CoreImage

enum TakeError: Error {
    case noPicture, microphone, permission, inputFormat, audioOutput, videoOutput, saving, storage, timeout
}

/// Original tracks for editors are opt-in, unprocessed and frame-aligned
/// with the mix. The mic is mono, preserving stereo for the iPad.
final class WaveTrack {
    private let channels: Int
    private let file: AVAudioFile
    private let buffer: AVAudioPCMBuffer

    static func format(_ channels: Int) -> [String: Any] {
        [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: channels,
         AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false,
         AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
    }

    init(url: URL, channels: Int) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { throw TakeError.saving }
        self.channels = channels
        file = try AVAudioFile(forWriting: url, settings: Self.format(channels),
                               commonFormat: .pcmFormatFloat32, interleaved: true)
        guard let storage = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                             frameCapacity: UInt32(VoiceStrip.frames)) else { throw TakeError.audioOutput }
        buffer = storage
    }

    func write(_ samples: [Float], frames: Int) throws {
        let n = frames * channels
        guard frames > 0, frames <= buffer.frameCapacity, n <= samples.count,
              let data = buffer.floatChannelData else { throw TakeError.audioOutput }
        buffer.frameLength = UInt32(frames)
        samples.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: n) }
        try file.write(from: buffer)
    }
}

/// Keep the mix first and enabled. Editors can solo the two ungrouped
/// tracks, while normal playback doesn't sum the same sources twice.
final class TakeWriter {
    private struct SoundTrack {
        let input: AVAssetWriterInput
        let format: AVAudioFormat
        let samples: KeyPath<TakeAudio, [Float]>

        init(_ writer: AVAssetWriter, _ samples: KeyPath<TakeAudio, [Float]>, channels: Int, title: String) throws {
            self.samples = samples
            guard let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000,
                                          channels: AVAudioChannelCount(channels), interleaved: true) else {
                throw TakeError.audioOutput
            }
            format = pcm
            let track = AVAssetWriterInput(mediaType: .audio, outputSettings: WaveTrack.format(channels),
                                           sourceFormatHint: pcm.formatDescription)
            track.expectsMediaDataInRealTime = true
            track.marksOutputTrackAsEnabled = samples == \TakeAudio.mix
            let name = AVMutableMetadataItem()
            name.identifier = .quickTimeMetadataDisplayName
            name.value = title as NSString
            track.metadata = [name]
            guard writer.canAdd(track) else { throw TakeError.audioOutput }
            writer.add(track)
            input = track
        }
    }

    private let movie: AVAssetWriter?
    private var wave: WaveTrack?
    private let audio: [SoundTrack]
    private var nextTrack = 0
    private let video: AVAssetWriterInput?
    private let pool: CVPixelBufferPool?
    private var format: CMVideoFormatDescription?
    private(set) var lastPicture: CVPixelBuffer?
    private let width: Int, height: Int
    private lazy var context = CIContext(options: [.cacheIntermediates: false])
    private(set) var frames = 0
    private var lastImageTime: CMTime = .invalid
    let url: URL
    var movieFailed: Bool { movie?.status == .failed }

    #if CAPTURE_TEST
    // Bypass the normal monotonic timestamp guard to exercise a terminal
    // AVAssetWriter error with real on-disk fragments.
    var injectLateFrame = false
    var deferAudioTrack: Int?
    #endif

    init(url: URL, first: CVPixelBuffer?, fps: Int32, separate: Bool = false) throws {
        self.url = url
        guard !FileManager.default.fileExists(atPath: url.path) else { throw TakeError.saving }
        guard let first else {
            width = 0
            height = 0
            movie = nil
            audio = []
            video = nil
            pool = nil
            wave = try WaveTrack(url: url, channels: 2)
            return
        }

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        movie = writer
        writer.movieFragmentInterval = CMTime(value: Int64(MovieRecovery.fragmentSeconds), timescale: 1)
        var tracks = [try SoundTrack(writer, \.mix, channels: 2, title: "Mix")]
        if separate {
            tracks.append(try SoundTrack(writer, \.voice, channels: 1, title: "Voice"))
            tracks.append(try SoundTrack(writer, \.iPad, channels: 2, title: "iPad"))
        }
        audio = tracks

        width = (CVPixelBufferGetWidth(first) + 1) & ~1
        height = (CVPixelBufferGetHeight(first) + 1) & ~1
        let bitRate = min(65_000_000, max(3_000_000, width * height * (fps == 60 ? 8 : 5)))
        let compression: [String: Any] = [
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAverageBitRateKey: bitRate, AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: fps,
            AVVideoMaxKeyFrameIntervalDurationKey: MovieRecovery.fragmentSeconds, AVVideoAllowFrameReorderingKey: false
        ]
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression
        ])
        picture.expectsMediaDataInRealTime = true
        guard writer.canAdd(picture) else { throw TakeError.videoOutput }
        writer.add(picture)
        video = picture
        var buffers: CVPixelBufferPool?
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &buffers) == kCVReturnSuccess,
              let buffers else { throw TakeError.videoOutput }
        pool = buffers
        guard writer.startWriting() else { throw writer.error ?? TakeError.saving }
        writer.startSession(atSourceTime: .zero)
        guard try image(first, at: 0) else {
            writer.cancelWriting()
            throw TakeError.videoOutput
        }
    }

    // The decoder and preview share surfaces whose format extensions can
    // change mid-take. Only submit private, fixed-format BGRA images. Never
    // strip metadata from a surface that another consumer can still see.
    private func fitted(_ image: CVPixelBuffer) throws -> CVPixelBuffer {
        let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image)
        var destination: CVPixelBuffer?
        guard let pool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destination) == kCVReturnSuccess,
              let destination else { throw TakeError.videoOutput }
        CVBufferRemoveAllAttachments(destination)
        if width == w, height == h, CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA {
            guard CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else { throw TakeError.inputFormat }
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            guard CVPixelBufferLockBaseAddress(destination, []) == kCVReturnSuccess else { throw TakeError.videoOutput }
            defer { CVPixelBufferUnlockBaseAddress(destination, []) }
            guard let src = CVPixelBufferGetBaseAddress(image),
                  let dst = CVPixelBufferGetBaseAddress(destination) else { throw TakeError.inputFormat }
            let a = CVPixelBufferGetBytesPerRow(image), b = CVPixelBufferGetBytesPerRow(destination)
            if a == b {
                memcpy(dst, src, a * h)
            } else {
                for y in 0..<h { memcpy(dst + y * b, src + y * a, w * 4) }
            }
            return destination
        }
        // Fit a rotation to the original canvas.
        let scale = min(CGFloat(width) / CGFloat(w), CGFloat(height) / CGFloat(h))
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let scaled = CIImage(cvPixelBuffer: image).transformed(by: .init(scaleX: scale, y: scale))
        let centered = scaled.transformed(by: .init(translationX: bounds.midX - scaled.extent.midX,
                                                    y: bounds.midY - scaled.extent.midY))
        let background = CIImage(color: .black).cropped(to: bounds)
        context.render(centered.composited(over: background), to: destination,
                       bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
        CVBufferRemoveAllAttachments(destination)
        return destination
    }

    /// Drop a video frame on encoder backpressure. The next frame still uses
    /// its original clock time, so a busy GPU never shifts audio or markers.
    @discardableResult
    func image(_ image: CVPixelBuffer, at frame: Int) throws -> Bool {
        guard let video, let movie else { return false }
        guard movie.status == .writing else { throw movie.error ?? TakeError.videoOutput }
        let time = CMTime(value: Int64(frame), timescale: 48_000)
        guard !lastImageTime.isValid || time > lastImageTime, video.isReadyForMoreMediaData else { return false }
        let pixel = try fitted(image)
        if format.map({ CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: pixel) }) != true {
            guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixel,
                      formatDescriptionOut: &format) == noErr else { throw TakeError.inputFormat }
        }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        #if CAPTURE_TEST
        if injectLateFrame {
            injectLateFrame = false
            timing.presentationTimeStamp = .zero
        }
        #endif
        var sample: CMSampleBuffer?
        guard let format,
              CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel, formatDescription: format,
                  sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else { throw TakeError.inputFormat }
        guard video.isReadyForMoreMediaData else { return false }
        guard video.append(sample) else {
            // Bound retries if the encoder never accepts another picture.
            if movie.status == .writing && movie.error == nil && (time - lastImageTime).seconds < 2 { return false }
            throw movie.error ?? TakeError.videoOutput
        }
        lastPicture = pixel
        lastImageTime = time
        return true
    }

    func acceptsAudio() throws -> Bool {
        guard let movie else { return wave != nil }
        guard movie.status == .writing else { throw movie.error ?? TakeError.saving }
        return audio[nextTrack].input.isReadyForMoreMediaData
    }

    /// A later input may apply backpressure after an earlier input accepted
    /// this block. Resume at that input, advancing the shared clock only once.
    func write(_ block: TakeAudio) throws -> Bool {
        guard block.frames > 0 else { return true }
        if let wave {
            try wave.write(block.mix, frames: block.frames)
        } else if let movie {
            while nextTrack < audio.count {
                #if CAPTURE_TEST
                if deferAudioTrack == nextTrack {
                    deferAudioTrack = nil
                    return false
                }
                #endif
                let track = audio[nextTrack]
                guard try append(block[keyPath: track.samples], count: block.frames, to: track, movie: movie)
                    else { return false }
                nextTrack += 1
            }
            nextTrack = 0
        } else { throw TakeError.saving }
        frames += block.frames
        return true
    }

    private func append(_ samples: [Float], count: Int, to track: SoundTrack, movie: AVAssetWriter) throws -> Bool {
        guard samples.count == count * Int(track.format.channelCount) else { throw TakeError.audioOutput }
        guard movie.status == .writing else { throw movie.error ?? TakeError.saving }
        guard track.input.isReadyForMoreMediaData else { return false }
        let bytes = samples.count * MemoryLayout<Float>.size
        var storage: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes,
                blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                flags: 0, blockBufferOut: &storage) == noErr, let storage else { throw TakeError.audioOutput }
        let copied = samples.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: storage,
                                          offsetIntoDestination: 0, dataLength: bytes)
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                        presentationTimeStamp: CMTime(value: Int64(frames), timescale: 48_000),
                                        decodeTimeStamp: .invalid)
        var stride = Int(track.format.channelCount) * MemoryLayout<Float>.size
        var buffer: CMSampleBuffer?
        guard copied == noErr,
              CMSampleBufferCreateReady(allocator: nil, dataBuffer: storage, formatDescription: track.format.formatDescription,
                sampleCount: count, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                sampleSizeEntryCount: 1, sampleSizeArray: &stride, sampleBufferOut: &buffer) == noErr,
              let buffer else { throw TakeError.audioOutput }
        guard track.input.isReadyForMoreMediaData else { return false }
        guard track.input.append(buffer) else {
            if movie.status == .writing && movie.error == nil { return false }
            throw movie.error ?? TakeError.audioOutput
        }
        return true
    }

    func finish(_ completion: @escaping (Result<URL, Error>) -> Void) {
        wave = nil // Close the WAV and patch its header before opening it for verification.
        guard let movie else {
            completion(.success(url))
            return
        }
        guard movie.status == .writing else {
            completion(.failure(movie.error ?? TakeError.saving))
            return
        }
        movie.endSession(atSourceTime: CMTime(value: Int64(frames), timescale: 48_000))
        for track in audio { track.input.markAsFinished() }
        video?.markAsFinished()
        movie.finishWriting { [url] in
            if movie.status == .completed { completion(.success(url)) }
            else { completion(.failure(movie.error ?? TakeError.saving)) }
        }
    }
}
