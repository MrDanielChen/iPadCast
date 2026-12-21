# Mirrored iPad audio

iPadCast plays supported iPad audio on the Mac’s current output device. The local mute control clears pending audio and leaves system volume unchanged. No microphone access is needed for this playback path.

Syphon sends video. To include app audio in a recording, configure a separate audio source in OBS that captures the iPadCast app output and record a short sample. Use headphones when recording a live microphone to avoid speaker bleed. Muting playback can also silence that OBS audio source. Verify routing, levels and synchronization before a long take.

## Audio path

The receiver hands each compressed audio access unit to a serial worker. Apple's AudioConverter decodes the payload to stereo floating-point PCM. AVAudioEngine mixes it at the Mac’s output sample rate. These are the formats implemented for the [UxPlay stream types](https://github.com/FDH2/UxPlay/blob/026f9ba0a59d41002958e32f594c50d4be12c687/renderers/audio_renderer.c).

| Type | Codec | Sample rate | Frames per packet |
| --- | --- | --- | --- |
| 8 | AAC-ELD | 44.1 kHz | 480 |
| 4 | AAC-LC | 44.1 kHz | 1024 |
| 2 | Apple Lossless | 44.1 kHz | 352 |

The AAC decoder uses a complete MPEG-4 elementary stream descriptor. Passing raw AudioSpecificConfig bytes directly to AudioConverter can return `!dat`. Apple Lossless uses the 24-byte configuration with a 352-frame block size.

The worker accepts up to eight outstanding packets. Playback starts after at least 960 decoded frames and queues at most 4608 frames (about 104 ms at 44.1 kHz). Bursts beyond these limits can drop packets. These limits describe internal buffering. Actual sound latency also depends on the sender, network, device and output route. Monitoring follows packet arrival and does not lock to video timecodes. The output device is released after a quiet interval with no incoming audio packets.

## Offline checks

Run `python3 Tests/Audio/test.py` with macOS Command Line Tools. The test generates two seconds of stereo sine waves at 440 and 660 Hz in a temporary directory. Apple's `afconvert` encodes three CAF files. The Swift test reads individual packets and checks decoded frame counts, channel frequencies and peak amplitudes. It also checks mute and reset, then renders the first four packets through the player and mixer in offline mode. This test never sends sound to the speakers.

Confirm actual iPad playback, output device changes, wireless dropouts, recorded audio tracks and lip sync with your own equipment.
