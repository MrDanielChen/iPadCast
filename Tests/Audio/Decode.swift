import Foundation
import AVFAudio
import AudioToolbox

#if !AUDIO_OFFLINE_TEST
#error("Run with Tests/Audio/test.py to disable hardware playback.")
#endif

@main
struct OfflineAudio {
    private static func checkPeak() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480)!
        pcm.frameLength = 480
        let data = pcm.floatChannelData!
        for channel in 0..<2 { data[channel].update(repeating: 0, count: 480) }
        var meter = PlaybackPeak()
        meter.observe(PlaybackPeak.measure(pcm), at: 0)
        precondition(meter.decibels(at: 0) == nil)
        data[0][0] = 0.25
        data[1][479] = -0.5
        meter.observe(PlaybackPeak.measure(pcm), at: 1)
        precondition(abs(meter.decibels(at: 1)! + 6.0206) < 0.001)
        data[1][479] = 0
        meter.observe(PlaybackPeak.measure(pcm), at: 1.02)
        precondition(abs(meter.decibels(at: 1.07)! + 6.0206) < 0.001)
        meter.observe(PlaybackPeak.measure(pcm), at: 1.10)
        precondition(abs(meter.decibels(at: 1.27)! + 12.0412) < 0.001)
        precondition(meter.decibels(at: 1.29) == nil)
        print("Stereo sample peaks, silence, transient hold and stall expiry OK")
    }

    private static func checkPlayback(_ packet: [UInt8]) async throws {
        let feed = RecordingFeed()
        let audio = CastAudio(feed: feed)
        func play() async throws {
            audio.push(packet, length: packet.count, ct: 2)
            for _ in 0..<200 {
                if let db = audio.playbackDB {
                    precondition(abs(db + 12.0412) < 0.01)
                    return
                }
                try await Task.sleep(for: .milliseconds(5))
            }
            fatalError("No peak from queued ALAC playback")
        }
        try await play()
        feed.listen { _, _, _, _ in }
        audio.muted = true
        precondition(audio.playbackDB == nil)
        audio.muted = false
        precondition(audio.playbackDB == nil)
        feed.listen(nil)
        try await play()
        audio.reset()
        precondition(audio.playbackDB == nil)
        print("Queued ALAC peak, mute with active recording feed and playback reset OK")
    }

    // Pull the same total number of samples in device-sized render cycles.
    // A single maximum-size pull can return silence for the primed AAC-LC
    // player on a headless Mac. Every cycle must render its full frame count.
    private static func peak(_ engine: AVAudioEngine, frames: AVAudioFrameCount) throws -> Float {
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 512)!
        var remaining = frames
        var peak: Float = 0
        while remaining > 0 {
            let count = min(remaining, buffer.frameCapacity)
            let state = try engine.renderOffline(count, to: buffer)
            precondition(state == .success && buffer.frameLength == count)
            let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(count))
            peak = max(peak, samples.map(abs).max()!)
            remaining -= count
        }
        return peak
    }

    static func main() async throws {
        setbuf(stdout, nil)
        checkPeak()
        let audio = CastAudio()
        audio.muted = true
        audio.push([0, 1, 2], length: 3, ct: 8)
        precondition(audio.status == "Muted")
        audio.reset()
        precondition(audio.status.isEmpty && audio.muted)
        let silenceFeed = RecordingFeed()
        let silent = CastAudio(feed: silenceFeed)
        silent.muted = true
        let gotSilence = DispatchSemaphore(value: 0)
        silenceFeed.listen { pcm, timestamp, _, _ in
            precondition(timestamp == 480 && pcm.frameLength == 480 && pcm.format.sampleRate == 44_100)
            for c in 0..<2 {
                precondition(UnsafeBufferPointer(start: pcm.floatChannelData![c], count: 480).allSatisfy { $0 == 0 })
            }
            gotSilence.signal()
        }
        silent.push([0], length: 0, ct: 8, timestamp: 480)
        precondition(gotSilence.wait(timeout: .now() + 2) == .success)
        print("Explicit AAC-ELD silence preserved the 480-sample packet and its RTP timestamp.")
        for (index, ct) in [8, 4, 2].enumerated() {
            let url = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            var opened: AudioFileID?
            precondition(AudioFileOpenURL(url as CFURL, .readPermission, 0, &opened) == noErr)
            let file = opened!
            defer { AudioFileClose(file) }
            let decoder = CastAudioDecoder(ct: ct)!
            let feed = RecordingFeed()
            let monitor = CastAudio(feed: feed)
            let delivered = DispatchSemaphore(value: 0)
            monitor.muted = true
            feed.listen { pcm, timestamp, _, _ in
                precondition(pcm.frameLength > 0 && timestamp != nil)
                let left = UnsafeBufferPointer(start: pcm.floatChannelData![0], count: Int(pcm.frameLength))
                if left.contains(where: { abs($0) > 0.15 }) { delivered.signal() }
            }
            var compressed = [UInt8](repeating: 0, count: 8_192)
            var meterPacket = [UInt8]()
            var packet: Int64 = 0
            var buffers = [AVAudioPCMBuffer]()
            var samples = [[Float]](repeating: [], count: 2)
            let start = ProcessInfo.processInfo.systemUptime
            while true {
                var desc = AudioStreamPacketDescription()
                var bytes = UInt32(compressed.count)
                var packets: UInt32 = 1
                let err = AudioFileReadPacketData(file, false, &bytes, &desc, packet, &packets, &compressed)
                if packets == 0 { break }
                precondition(err == noErr)
                let chunk = Data(compressed.prefix(Int(bytes)))
                if ct == 2 && packet == 12 { meterPacket = Array(chunk) }
                if packet < 12 { monitor.push(compressed, length: Int(bytes), ct: ct, timestamp: UInt32(packet)) }
                guard let pcm = decoder.decode(chunk) else { fatalError("Decode failed \(ct) packet \(packet)") }
                // AAC encoders insert a variable number of priming samples.
                // Verify onset separately and exercise the mixer with four
                // consecutive packets from the steady portion of the tone.
                if packet >= 12 && buffers.count < 4 { buffers.append(pcm) }
                for ch in 0..<2 {
                    samples[ch] += UnsafeBufferPointer(start: pcm.floatChannelData![ch], count: Int(pcm.frameLength))
                }
                packet += 1
            }
            let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
            precondition(delivered.wait(timeout: .now() + 2) == .success)
            precondition(monitor.playbackDB == nil)
            feed.listen(nil)
            monitor.reset()
            print("Muted speakers preserved the native recording feed for \(decoder.label).")
            print("\(decoder.label): \(packet) packets, \(samples[0].count) frames, \(String(format: "%.1f", ms)) ms")
            if ct == 2 { try await checkPlayback(meterPacket) }
            precondition(abs(samples[0].count - 88_200) < 4_096)
            precondition(samples[0].prefix(8_192).contains { abs($0) > 0.15 })
            precondition(buffers.count == 4)
            let format = buffers[0].format
            let worker = DispatchQueue(label: "iPadCast.offline")
            let player = CastPlayback(format: format, mode: .live, worker: worker)!
            precondition(player.engine.isInManualRenderingMode)
            worker.sync { for pcm in buffers { precondition(player.enqueue(pcm)) } }
            let count = buffers.reduce(UInt32.zero) { $0 + $1.frameLength }
            let decoded = samples[0].prefix(Int(count)).map(abs).max()!
            print("  Queued PCM peak: \(decoded)")
            let livePeak = try peak(player.engine, frames: count)
            print("  Offline mixer peak: \(livePeak)")
            precondition(livePeak > 0.15 && livePeak < 0.31)
            let recording = CastPlayback(format: format, mode: .recording, worker: worker)!
            precondition(recording.engine.isInManualRenderingMode)
            worker.sync {
                var time: UInt32 = 0
                for i in 0..<32 {
                    let pcm = buffers[i % 4]
                    if i == 4 { time += pcm.frameLength }
                    precondition(recording.enqueue(pcm, timestamp: time))
                    time += pcm.frameLength
                    if time >= 9_000 { break }
                }
            }
            let bufferedPeak = try peak(recording.engine, frames: 4096)
            precondition(bufferedPeak > 0.1 && bufferedPeak < 0.4)
            print("  Buffered mixer peak: \(bufferedPeak)")
            for ch in 0..<2 {
                let span = samples[ch][5000..<80000]
                let crossings = zip(span, span.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
                let hz = Double(crossings) * 44100 / Double(span.count)
                let amplitude = span.map(abs).max()!
                print("  channel \(ch): \(hz) Hz, peak \(amplitude)")
                precondition(abs(hz - (ch == 0 ? 440 : 660)) < 2)
                precondition(amplitude > 0.09 && amplitude < 0.31)
            }
        }

        let wav = URL(fileURLWithPath: CommandLine.arguments[4])
        let levels = try await RecordingProbe.analyze(wav)
        precondition(levels.count == 1 && levels[0].result == .signal)
        precondition(abs(levels[0].peak! + 12.0412) < 0.01 && abs(levels[0].rms! + 17.093) < 0.02)
        print("WAV sample peak and RMS OK")
        if CommandLine.arguments.count == 7 {
            let multi = URL(fileURLWithPath: CommandLine.arguments[5])
            let tracks = try await RecordingProbe.analyze(multi)
            precondition(tracks.map(\.result) == [.signal, .silent, .silent])
            let video = URL(fileURLWithPath: CommandLine.arguments[6])
            do {
                _ = try await RecordingProbe.analyze(video)
                fatalError("Video without audio passed verification")
            } catch RecordingProbe.Failure.noTracks {}
            print("Separate recording tracks, 30-second cutoff and video without audio OK")
        }
    }
}
