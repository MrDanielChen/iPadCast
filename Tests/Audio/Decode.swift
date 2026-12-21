import Foundation
import AVFAudio
import AudioToolbox

#if !AUDIO_OFFLINE_TEST
#error("Run with Tests/Audio/test.py to disable hardware playback.")
#endif

@main
struct OfflineAudio {
    static func main() {
        setbuf(stdout, nil)
        let audio = CastAudio()
        audio.muted = true
        audio.push([0, 1, 2], length: 3, ct: 8)
        precondition(audio.status == "Muted")
        audio.reset()
        precondition(audio.status.isEmpty && audio.muted)
        for (index, ct) in [8, 4, 2].enumerated() {
            let url = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            var opened: AudioFileID?
            precondition(AudioFileOpenURL(url as CFURL, .readPermission, 0, &opened) == noErr)
            let file = opened!
            defer { AudioFileClose(file) }
            let decoder = CastAudioDecoder(ct: ct)!
            var compressed = [UInt8](repeating: 0, count: 8_192)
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
                guard let pcm = decoder.decode(chunk) else { fatalError("Decode failed \(ct) packet \(packet)") }
                if buffers.count < 4 { buffers.append(pcm) }
                for ch in 0..<2 {
                    samples[ch] += UnsafeBufferPointer(start: pcm.floatChannelData![ch], count: Int(pcm.frameLength))
                }
                packet += 1
            }
            let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
            print("\(decoder.label): \(packet) packets, \(samples[0].count) frames, \(String(format: "%.1f", ms)) ms")
            precondition(abs(samples[0].count - 88_200) < 4_096)
            let format = buffers[0].format
            let player = CastPlayback(format: format)!
            precondition(player.engine.isInManualRenderingMode)
            buffers.forEach(player.enqueue)
            let count = buffers.reduce(UInt32.zero) { $0 + $1.frameLength }
            let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
            let state = try! player.engine.renderOffline(count, to: out)
            precondition(state == .success && out.frameLength == count)
            let peak = UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(count)).map(abs).max()!
            print("  Offline mixer peak: \(peak)")
            precondition(peak > 0.15 && peak < 0.31)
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
    }
}
