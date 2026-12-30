import Foundation
import AVFAudio
import AudioToolbox

/// One access unit per callback. Match UxPlay's 44.1 kHz stereo stream formats.
final class CastAudioDecoder {
    let ct: Int
    let label: String
    private let converter: AudioConverterRef
    private let outputFormat: AVAudioFormat
    private let accessUnit: AVAudioCompressedBuffer
    private var pending: Data?
    private let frames: UInt32

    init?(ct: Int) {
        self.ct = ct
        var format = AudioStreamBasicDescription()
        format.mSampleRate = 44_100
        format.mChannelsPerFrame = 2
        let cookie: Data
        // AudioConverter expects a complete MPEG-4 ES_Descriptor including
        // DecoderConfigDescriptor, AudioSpecificConfig and SLConfigDescriptor.
        func aacCookie(_ config: [UInt8]) -> Data {
            let n = UInt8(config.count)
            return Data([3, 23 + n, 0, 0, 0, 4, 15 + n, 0x40, 0x15, 0, 24, 0,
                         0, 0, 0, 0, 0, 0, 0, 0, 5, n] + config + [6, 1, 2])
        }
        switch ct {
        case 8:
            label = "AAC-ELD"
            format.mFormatID = kAudioFormatMPEG4AAC_ELD
            frames = 480
            cookie = aacCookie([0xf8, 0xe8, 0x50, 0x00])
        case 4:
            label = "AAC-LC"
            format.mFormatID = kAudioFormatMPEG4AAC
            frames = 1024
            cookie = aacCookie([0x12, 0x10])
        case 2:
            label = "ALAC"
            format.mFormatID = kAudioFormatAppleLossless
            format.mFormatFlags = kAppleLosslessFormatFlag_16BitSourceData
            frames = 352
            cookie = Data([0, 0, 1, 0x60, 0, 16, 40, 10, 14, 2, 0, 255,
                           0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xac, 0x44])
        default:
            return nil
        }
        format.mFramesPerPacket = frames
        var ref: AudioConverterRef?
        guard let compressed = AVAudioFormat(streamDescription: &format),
              let output = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2),
              AudioConverterNew(&format, output.streamDescription, &ref) == noErr,
              let converter = ref else { return nil }
        self.converter = converter
        outputFormat = output
        accessUnit = AVAudioCompressedBuffer(format: compressed, packetCapacity: 1, maximumPacketSize: 8192)
        let result = cookie.withUnsafeBytes {
            AudioConverterSetProperty(converter, kAudioConverterDecompressionMagicCookie,
                                      UInt32($0.count), $0.baseAddress!)
        }
        guard result == noErr else { return nil }
    }

    deinit { AudioConverterDispose(converter) }

    // AudioConverter retains the supplied bytes until the next input callback.
    // Reuse the same storage and change its contents only inside the callback.
    private func supply(_ requested: UnsafeMutablePointer<UInt32>,
                        _ buffers: UnsafeMutablePointer<AudioBufferList>,
                        _ descriptions: UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?) -> OSStatus {
        guard let packet = pending else {
            requested.pointee = 0
            return noErr
        }
        pending = nil
        packet.copyBytes(to: accessUnit.data.assumingMemoryBound(to: UInt8.self), count: packet.count)
        let length = UInt32(packet.count)
        accessUnit.packetDescriptions?.pointee = AudioStreamPacketDescription(
            mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: length)
        requested.pointee = 1
        buffers.pointee.mNumberBuffers = 1
        buffers.pointee.mBuffers = AudioBuffer(mNumberChannels: 2, mDataByteSize: length, mData: accessUnit.data)
        descriptions?.pointee = accessUnit.packetDescriptions
        return noErr
    }

    func decode(_ data: Data) -> AVAudioPCMBuffer? {
        // Most senders deliver raw AAC. Accept a single ADTS-wrapped LC frame too.
        var packet = data
        if ct == 4, data.count >= 7, data.first == 0xff, data[data.startIndex + 1] & 0xf6 == 0xf0 {
            let header = data[data.startIndex + 1] & 1 == 0 ? 9 : 7
            guard data.count > header else { return nil }
            packet = data.dropFirst(header)
        }
        guard !packet.isEmpty, packet.count <= 8192,
              let pcm = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: frames) else { return nil }
        pending = packet
        var count = frames
        pcm.frameLength = frames
        let result = AudioConverterFillComplexBuffer(converter, { _, requested, buffers, descriptions, context in
            let decoder = Unmanaged<CastAudioDecoder>.fromOpaque(context!).takeUnretainedValue()
            return decoder.supply(requested, buffers, descriptions)
        }, Unmanaged.passUnretained(self).toOpaque(), &count, pcm.mutableAudioBufferList, nil)
        guard result == noErr, count <= frames else { return nil }
        pcm.frameLength = count
        return pcm
    }
}
