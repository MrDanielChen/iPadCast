import AVFoundation

/// Hold the same six-second window for every requested MOV track. A failed
/// writer can lose its last fragment. Recovery never retains video surfaces.
final class MovieRecovery {
    static let fragmentSeconds = 5
    private let mix = History(channels: 2)
    private let voice: History?
    private let pad: History?

    init(separate: Bool) {
        voice = separate ? History(channels: 1) : nil
        pad = separate ? History(channels: 2) : nil
    }

    func remember(_ audio: TakeAudio) {
        mix.append(audio.mix)
        voice?.append(audio.voice)
        pad?.append(audio.iPad)
    }

    func tail(frames: Int) -> TakeAudio {
        TakeAudio(mix: mix.tail(frames), voice: voice?.tail(frames) ?? [], iPad: pad?.tail(frames) ?? [])
    }

    private final class History {
        private let channels: Int
        private var pcm: [Float]
        private var next = 0
        private var available = 0

        init(channels: Int) {
            self.channels = channels
            pcm = .init(repeating: 0, count: (MovieRecovery.fragmentSeconds + 1) * 48_000 * channels)
        }

        func append(_ samples: [Float]) {
            let count = min(pcm.count - next, samples.count)
            pcm.replaceSubrange(next..<(next + count), with: samples.prefix(count))
            if count < samples.count {
                pcm.replaceSubrange(0..<(samples.count - count), with: samples.dropFirst(count))
            }
            next = (next + samples.count) % pcm.count
            available = min(pcm.count, available + samples.count)
        }

        func tail(_ frames: Int) -> [Float] {
            let count = min(available, max(0, frames) * channels)
            if count <= next { return Array(pcm[(next - count)..<next]) }
            return Array(pcm.suffix(count - next)) + pcm.prefix(next)
        }
    }

    /// Only inspect a failed writer's local file, on the recorder queue.
    /// A fragmented MOV's last video frame can outlast its PCM track.
    static func playableFrames(_ url: URL) -> Int? {
        let asset = AVMutableMovie(url: url)
        guard asset.isPlayable, let video = asset.tracks(withMediaType: .video).first,
              video.timeRange.duration.seconds > 0,
              let audio = asset.tracks(withMediaType: .audio).first else { return nil }
        let duration = audio.timeRange.duration.convertScale(48_000, method: .roundTowardZero)
        guard duration.isNumeric, duration.value > 0 else { return nil }
        return Int(duration.value)
    }

    static func canContinue(_ error: Error) -> Bool {
        let error = error as NSError
        guard error.domain == AVFoundationErrorDomain else { return false }
        // A storage or access failure can be wrapped by multiple media errors.
        var cause = error
        for _ in 0..<5 {
            guard let underlying = cause.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            if underlying.domain == NSPOSIXErrorDomain || underlying.domain == NSCocoaErrorDomain ||
                (underlying.domain == NSOSStatusErrorDomain && underlying.code == Int(dskFulErr)) ||
                (underlying.domain == AVFoundationErrorDomain && underlying.code == AVError.diskFull.rawValue) {
                return false
            }
            cause = underlying
        }
        switch AVError.Code(rawValue: error.code) {
        case .unknown, .encodeFailed, .encoderTemporarilyUnavailable, .mediaDiscontinuity: return true
        default: return false
        }
    }

    // AVError.unknown's description alone says only "The operation could not
    // be completed". Never expose paths or capture details from userInfo.
    static func diagnostic(_ error: Error) -> String {
        func code(_ error: NSError) -> String {
            switch error.domain {
            case AVFoundationErrorDomain: return "AVFoundation \(error.code)"
            case NSOSStatusErrorDomain: return "OSStatus \(error.code)"
            case NSPOSIXErrorDomain: return "POSIX \(error.code)"
            case NSCocoaErrorDomain: return "Cocoa \(error.code)"
            default: return "Error \(error.code)"
            }
        }
        if let issue = error as? TakeError { return "TakeError \(issue)" }
        let error = error as NSError
        guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError else { return code(error) }
        return "\(code(error)) (\(code(underlying)))"
    }
}
