# Recording and audio

## Recording inside iPadCast

Click **Audio only…** on the welcome screen to set up a microphone, or **⇧⌘R** for all recording tools. The packaged app records directly on your Mac. It does not need OBS, a virtual audio device or permission to record the Mac screen.

1. On first use, choose **Recording defaults**. The camera switch selects an H.264 MOV when on or a WAV when off. The speaker switch controls iPad audio for the current format. Select your physical microphone or the current system default. **Off** skips microphone access. When using a mic, macOS will ask for permission on the first check or recording.
2. Click the sliders beside the input device. Choose **Balanced** to control noise and volume changes or **High Fidelity** to keep the original tone and dynamics. Use **Check & tune** at your normal working distance. Stay quiet for two seconds. Speak or sing at your normal level for five seconds, including a louder phrase.
3. Compare **Original** and **Tuned**. Matching the playback volume reduces the louder preview to the quieter clip's RMS over the five-second voice interval. Turn this off to compare actual output levels. Adjust **Voice processing** to preview the same phrase again. **Undo** restores the settings from before the check. A usable check applies the settings to subsequent takes.
4. For tablet audio, enable **iPad audio**. Open **iPad volume** and use **Test iPad** to test a representative clip. Speaker mute affects local monitoring. You can record an iPad soundtrack while the Mac speakers are muted. Turn the source off in the inspector to exclude it from the mix. The mic is never sent to the speakers during capture.
5. Choose a destination under **Save to**. Use the info button beside MOV or WAV to see the file format, available space and track order. **Normalize loudness** is on by default and targets −16 LUFS. It sets the loudness of the entire stereo recording after capture and limits true peaks to −1 dBTP. Turn it off to keep manual mix levels.
   - For one editable MOV, switch on **Recording options → Separate MOV tracks** with both inputs selected. This preference starts off and is remembered. Track 1 is the stereo mix enabled for playback. In an editor that supports multiple audio tracks, mute track 1 and enable **Voice** (2, mono) and **iPad** (3, stereo). Both editing tracks use 48 kHz, 24-bit PCM and include their own processing and volume settings. Normalization only changes the mix. The two extra tracks add about 1.56 GB per hour. Anyone with the movie can listen to the sources separately.
   - For originals before effects and volume changes, **Save original WAVs** writes each selected source beside the mix. Mic is mono and iPad is stereo. These originals include sound before effects and volume changes, so they may include background conversations. The option is off by default. If enabled and saved, it remains enabled for later takes, including after a restart.
6. Click **Done** to save the defaults. Use the gear or **Settings → Recording → Recording defaults** to edit them later. Record a short test, pause and resume if needed, then press the red square to stop and save. The filename and audio check appear in the inspector. Open the take from the selected recording folder. Compare a few visible taps with their sound in your editor. When using the separate WAVs in an edit, align their starts with the movie and mute the corresponding mix to avoid doubling.

**Editing a split MOV.** Some editors, including DaVinci Resolve 19, can turn on all three tracks when creating a timeline. This duplicates the signal and can clip the export. Check the mixer after import. Keep only track 1 for the finished mix, or mute track 1 and use tracks 2 and 3 for an independent remix. The default playback flag in a MOV cannot override the editor’s timeline settings.

**Editing copy.** After checking a three-track recording, iPadCast can save a second MOV alongside it on request. This copy carries the original picture, mono voice and stereo iPad audio. Import the copy by itself in Resolve. There is no mix track to mute. The two sources keep their individual levels. Mix loudness normalization applies only to the original mix. Allow space for another copy of the video.

**Pausing during sound.** The processed mix and editing tracks fade down and back up for 5 ms on each side of a pause. This smooths the phase change without inserting time, moving markers or altering the original source WAVs. Balanced keeps its noise estimates and compressor envelope across pauses within one take. Audio buffers, overlap, filter delay and pitch samples are cleared. When editing those raw files, check the joins and add short fades as needed.

A mic check keeps a short sample in memory for comparison. Closing the panel, changing devices, starting a new check or recording, and quitting release it. Preferences include device selection, processing and destination. Audio processing runs locally. The recorder never uploads audio.

## How the sound check works

The check measures 50 ms windows and compares typical room RMS with the louder portions of the voice. A silent, clipped, interrupted or too-short sample, or a voice too close to the room level, calls for a repeat. Move closer to the mic, change the input gain or lower room noise. A filter cannot restore clipped samples.

- Noise reduction uses the quiet part of the mic check to measure background energy by frequency. It reduces steady hiss even while you speak, then blends in [RNNoise](THIRD-PARTY-voice.md). Isolation controls both stages. With no saved profile, the filter learns from quiet intervals in the take. For immediate filtering from the first word, run **Check & tune** with two quiet seconds before speaking. Repeat after changing microphones or moving rooms. The saved profile contains estimated noise power by frequency, with no playable audio.
- The optional low cut is at 75 Hz. Measured bass and upper-band energy guide small adjustments to the 150 Hz low shelf, 2.2 kHz presence band and 5 kHz high shelf.
- **Balanced** uses a gentle bass shelf, a small presence lift and soft-knee compression. The compressor threshold follows the voice level. Its ratio depends on the difference between peak and typical voice level. The app runs the actual effects, estimates makeup gain with headroom for peaks, then renders and measures the adjusted sample again. Aim for peaks around −12 to −6 dBFS. Sound check reports sample peaks.
- **High Fidelity** starts at 0 dB with noise reduction, low cut, EQ and compression off. A successful check only sets one constant gain, reserving at least 6 dB of peak headroom on the test sample. Switch profiles to compare the same phrase. Adjustments are stored separately. Earlier unmodified Singing presets migrate to High Fidelity. Custom and tuned profiles keep their values under Balanced, where all effects remain editable.
- Only the mic passes through these effects. iPad sound retains its stereo channels and has its own level. The capture limiter leaves about 2 dB of sample headroom before final loudness adjustment. The optional WAV originals bypass both stages.

## Final loudness

When normalization is on, iPadCast measures the complete mixed program with K weighting, overlapping 400 ms blocks and absolute and relative gates. One gain applies to both channels. A linked limiter controls true peaks with 8× interpolation and a small safety margin. The mic preview uses the same target with the voice on both channels. **Match playback volume** lowers the louder preview for listening. Input meters and the mic check report levels before the final mix adjustment.

On save, the app adjusts the PCM in a temporary copy beside the WAV or MOV, verifies the result and replaces the take. Video packets and timestamps stay unchanged. Allow space for a second copy and wait for saving to finish. If the copy or verification fails, the app keeps the original mix and shows a warning. The **Full mix** reading covers the whole file, separate from the first 30 seconds of signal checks. Clips under 400 ms and silence have no integrated reading. The app avoids boosting material at or below −50 LUFS and prioritizes peak safety if both targets cannot be met.

The recorder writes 48 kHz, 24-bit PCM. Each stereo stream uses about 1.04 GB per hour, each mono stream about 0.52 GB per hour, plus H.264 video if included. A test card can be used as a video source when a physical iPad is unavailable. The recording excludes Mac controls and status overlays.

The recorder samples the current decoded picture and aligns both audio inputs to a monotonic sample timeline. It commits audio about 200 ms behind the live edge to absorb short bursts without moving the saved audio timestamps. RTP gaps preserve missing time. A new segment on resume excludes paused time. The MOV keeps its initial canvas if the iPad rotates. A source disconnect ends the take. Stop normally so the writer can finish its header.

If the video writer fails during capture, iPadCast can continue once in a **Part 2.mov** file. Keep recording until you want to stop. The inspector lists both filenames if the first has a playable portion. Check the join for missing or frozen video. iPadCast keeps up to six seconds of each MOV audio track in memory to restore sound from the unfinished fragment. When editing, align the second file to the end of the first file’s audio. The timer, markers and separate WAVs continue across the split. Split recordings keep the original mix levels. If recording stops, note the error codes shown in the inspector.

After saving, iPadCast checks up to the first 30 seconds of the mix for silent, clipped, low or unusually brief signals. It separately flags an enabled input that never registered sound during capture. **Verify Recording…** also checks a file you choose. A successful signal check does not establish intelligibility, sync or absence of room echo. Listen to confirm those.

## Optional OBS routing

iPadCast plays supported iPad audio on the Mac’s current output device. The local mute control clears pending audio and leaves system volume unchanged. No microphone access is needed for this playback path.

Syphon sends video. In OBS 30 or newer, add **macOS Audio Capture** and select the iPadCast application. Use headphones to keep speaker sound out of the mic. Keep iPadCast unmuted so the app capture receives audio. Add **Audio Input Capture** in OBS for the microphone. Configure audio, switch scenes and record directly in OBS. See [Syphon setup](OBS.md).

## Audio path

The receiver hands each compressed audio access unit to a serial worker. Apple's AudioConverter decodes the payload to stereo floating-point PCM. AVAudioEngine mixes it at the Mac’s output sample rate. These are the formats implemented for the [UxPlay stream types](https://github.com/FDH2/UxPlay/blob/026f9ba0a59d41002958e32f594c50d4be12c687/renderers/audio_renderer.c).

| Type | Codec | Sample rate | Frames per packet |
| --- | --- | --- | --- |
| 8 | AAC-ELD | 44.1 kHz | 480 |
| 4 | AAC-LC | 44.1 kHz | 1024 |
| 2 | Apple Lossless | 44.1 kHz | 352 |

The AAC decoder uses a complete MPEG-4 elementary stream descriptor. Passing raw AudioSpecificConfig bytes directly to AudioConverter can return `!dat`. Apple Lossless uses the 24-byte configuration with a 352-frame block size.

## Speaker and OBS playback timing

| Setting | Pending packets | Startup target | Queue limit |
| --- | --- | --- | --- |
| Normal playback | 8 | 960 frames (22 ms) | 4608 frames (104 ms) |
| Buffer iPad audio for recording | 52 | 8820 frames (200 ms) | 17640 frames (400 ms) |

Build 25 uses normal playback. If needed, measure sync with a tap and adjust the audio offset in OBS. Starting or stopping a local recording does not change playback delay.

The receiver passes RTP timestamps through to playback. After a missing packet, it waits for retransmission while less than 150 ms of later media has accumulated, with a fallback limit of 24 sequence slots. This measures buffered media, so it cannot make sound arrive during a network outage. Without a resend channel it proceeds to the next available packet.

With recording buffering enabled, short timestamp gaps up to 200 ms are filled with silence and a brief ramp at each edge when the queue still has room and audio in it. A rate adjustment of at most ±0.1% compensates for slow clock drift based on average queue depth. Bursts beyond the limits can still drop packets. Actual latency depends on the sender, network and output device. Playback does not lock to video timecodes. The app releases the output device after a quiet interval with no incoming packets.

## Offline checks

On macOS, `Scripts/test.sh --headless` checks the native effects and calibration, writes WAV and MOV files with synthetic PCM, decodes their picture and audio, and verifies the mono mic and stereo iPad frequencies. It exercises pause, rotation, disconnect, marker saving and quit while paused. These checks require no microphone or recording permission.

Run `python3 Tests/Audio/test.py` with macOS Command Line Tools. The test generates two seconds of stereo sine waves at 440 and 660 Hz in a temporary directory. Apple's `afconvert` encodes three CAF files. The Swift test checks decoding, mute, reset, both playback modes and WAV levels in offline mode. If FFmpeg is installed, it also checks a video without audio and three MOV tracks including one with sound only after 30 seconds. It never sends sound to the speakers.

`Scripts/test.sh` also exercises the patched receiver queue, simulates a 150 ms burst and hour-long clock differences for each packet size, and checks the level calculations and OBS controller. The simulation tests queue accounting without real audio hardware.

Run `Tests/Audio/filters.sh` to exercise the actual filters bundled with OBS 33.0.3 in Applications. This probe loads the filters in a separate process with an isolated configuration and passes synthetic fan noise and calibrated tones through the app's settings. It checks the three EQ bands, compression, each available noise method and the full preset. It never loads a user's scene or opens a mic. The regular test suite runs it outside headless mode.

Confirm actual iPad playback, output device changes, wireless dropouts, recorded audio tracks and lip sync with your own equipment.
