# Mirrored iPad audio

iPadCast plays supported iPad audio on the Mac’s current output device. The local mute control clears pending audio and leaves system volume unchanged. No microphone access is needed for this playback path.

Syphon sends video. In OBS 30 or newer, add **macOS Audio Capture** and select the iPadCast application. Use headphones to keep speaker sound out of the mic. Keep iPadCast unmuted so the app capture receives audio. For a microphone, add **Audio Input Capture** in OBS, connect with **⇧⌘R**, then open **Sound → Mic setup…**. See [OBS setup and sound checks](OBS.md) for device selection, noise reduction, EQ, compression and file verification.

## Audio path

The receiver hands each compressed audio access unit to a serial worker. Apple's AudioConverter decodes the payload to stereo floating-point PCM. AVAudioEngine mixes it at the Mac’s output sample rate. These are the formats implemented for the [UxPlay stream types](https://github.com/FDH2/UxPlay/blob/026f9ba0a59d41002958e32f594c50d4be12c687/renderers/audio_renderer.c).

| Type | Codec | Sample rate | Frames per packet |
| --- | --- | --- | --- |
| 8 | AAC-ELD | 44.1 kHz | 480 |
| 4 | AAC-LC | 44.1 kHz | 1024 |
| 2 | Apple Lossless | 44.1 kHz | 352 |

The AAC decoder uses a complete MPEG-4 elementary stream descriptor. Passing raw AudioSpecificConfig bytes directly to AudioConverter can return `!dat`. Apple Lossless uses the 24-byte configuration with a 352-frame block size.

## Playback timing

| Setting | Pending packets | Startup target | Queue limit |
| --- | --- | --- | --- |
| Normal playback | 8 | 960 frames (22 ms) | 4608 frames (104 ms) |
| Buffer iPad audio for recording | 52 | 8820 frames (200 ms) | 17640 frames (400 ms) |

Normal playback is the default. Toggle **Buffer iPad audio for recording** in the recording tools before a take to absorb short network stalls. Changing the setting clears queued sound. It stays in effect for the session, including an OBS reconnect. Starting and stopping recording does not change the delay. Use **Sync…** on the iPad source to correct any measured offset. A short sound can start at the startup deadline even if the buffer never fills.

The receiver passes RTP timestamps through to playback. After a missing packet, it waits for retransmission while less than 150 ms of later media has accumulated, with a fallback limit of 24 sequence slots. This measures buffered media, so it cannot make sound arrive during a network outage. Without a resend channel it proceeds to the next available packet.

With recording buffering enabled, short timestamp gaps up to 200 ms are filled with silence and a brief ramp at each edge when the queue still has room and audio in it. A rate adjustment of at most ±0.1% compensates for slow clock drift based on average queue depth. Bursts beyond the limits can still drop packets. Actual latency depends on the sender, network and output device. Playback does not lock to video timecodes. The app releases the output device after a quiet interval with no incoming packets.

## Offline checks

Run `python3 Tests/Audio/test.py` with macOS Command Line Tools. The test generates two seconds of stereo sine waves at 440 and 660 Hz in a temporary directory. Apple's `afconvert` encodes three CAF files. The Swift test checks decoding, mute, reset, both playback modes and WAV levels in offline mode. If FFmpeg is installed, it also checks a video without audio and three MOV tracks including one with sound only after 30 seconds. It never sends sound to the speakers.

`Scripts/test.sh` also exercises the patched receiver queue, simulates a 150 ms burst and hour-long clock differences for each packet size, and checks the level calculations and OBS controller. The simulation tests queue accounting without real audio hardware.

Run `Tests/Audio/filters.sh` to exercise the actual filters bundled with OBS 33.0.3 in Applications. This probe loads the filters in a separate process with an isolated configuration and passes synthetic fan noise and calibrated tones through the app's settings. It checks the three EQ bands, compression, each available noise method and the full preset. It never loads a user's scene or opens a mic. The regular test suite runs it outside headless mode.

Confirm actual iPad playback, output device changes, wireless dropouts, recorded audio tracks and lip sync with your own equipment.
