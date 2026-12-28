# Recording with OBS

For direct recording, see [Recording inside iPadCast](AUDIO.md). This page covers the optional **OBS** mode, where OBS saves the recording. iPadCast supplies the Syphon picture and plays the iPad audio on the Mac. Its optional controller can set up an OBS microphone, check both sound sources and inspect a saved file.

## Set up the scene once

1. Add a **Syphon Client** source and select **iPadCast**. Fit it to the canvas. Check all four corners using the test card. The isolated video probe passed with OBS 33.0.3 and OpenGL. With Metal the Syphon plugin reported a zero-sized source on the test Mac.
2. For your voice, use an existing Mac microphone source or add **Audio Input Capture**. Give OBS microphone permission. Avoid capturing the same device through both this source and the global Mic/Aux setting.
3. For iPad sound, add **macOS Audio Capture** in OBS 30 or newer. Choose application audio and select **iPadCast**. Grant OBS the requested macOS capture permission. Keep iPadCast unmuted and wear headphones. Check that a second desktop or screen source isn't capturing the same audio.
4. Set the OBS audio sample rate to **48 kHz**. For easy playback and editing, include both sources on track 1, the mic alone on track 2 and iPad alone on track 3 in **Advanced Audio Properties**. In **Settings → Output → Recording** select all three tracks. Use Advanced output mode if needed. Choose the recording drive, format and encoder. Hybrid MP4 and Hybrid MOV support chapters on compatible versions of OBS.
5. To use the controller, enable the WebSocket server under **Tools** in OBS. Keep authentication enabled. Open the recording tools with **⇧⌘R**, choose **OBS → Connect to OBS**, enter the port (usually 4455) and password, then connect. iPadCast connects only to loopback. It keeps the password in memory for reconnection and never writes it to disk.

## Set up the mic before recording

1. Under **Sound → Mic Setup…** choose your OBS microphone source, then select the physical **Input device** or the system default. If you plugged in a new mic, choose **Reload from OBS**. Other OBS audio sources can be metered from the main panel. Only macOS Audio Input Capture sources support device and filter edits.
2. Try **Speech Preset** or open **Adjust effects** to enable each effect individually. These run in OBS on the microphone in the following order.

| Effect | Starting point | Adjustment |
| --- | --- | --- |
| Noise reduction | RNNoise when available | Try RNNoise for fan noise or hum. Try Speex at −20 dB for steady hiss. Listen for softened consonants. |
| Three-band EQ | Low −2 dB, mid +1 dB, high +1 dB | Use small changes. Reduce low for rumble or high for harshness. |
| Compressor | Threshold −18 dB, ratio 3∶1 | Lower the threshold to compress more of the voice. Attack is 6 ms, release 120 ms and output trim −1 dB. |

3. Click **Apply and Check**. This writes the device and the enabled effects to OBS and reads back the settings, including filter order. Stay quiet for two seconds, then speak normally for five seconds. Use **Test Mic** to repeat the check without changing the settings.
4. Watch the measured room level and peak. Aim for voice peaks from **−12 to −6 dBFS**. If the voice barely rises above the room, move closer to the mic and repeat the test. If the input reaches full scale, lower the mic gain. The OBS meter samples audio after filters, so it can miss distortion earlier in the signal path.

Changes persist in OBS and affect every scene that shares the source. iPadCast manages filters named `iPadCast · Noise reduction`, `iPadCast · EQ` and `iPadCast · Compressor`. **Managed in OBS** means another enabled filter of that kind is present. iPadCast avoids adding a second copy. **Bypass Effects** followed by **Apply and Check** disables the iPadCast filters without deleting them. If an apply fails halfway through, some changes can already be active. Reload and inspect OBS.

## Check both sources

- Choose the iPad capture source under **iPad audio**. Click **Test** beside the iPad source and play a typical clip for five seconds. The target of **−18 to −12 dBFS** leaves room for narration. If playback is arriving in iPadCast but OBS stays silent, reselect the app in the OBS capture source.
- **Set OBS fader** is an optional adjustment. iPadCast checks the original level before writing, then reads back the result. Retest after applying. **Restore OBS fader** undoes the last adjustment for that selection. A gain increase is limited to 6 dB per step and a final fader value of +6 dB. The app avoids boosting very weak signals or loud backgrounds.
- **Recording tracks** lists the source's mixer tracks that are also selected for recording in the current OBS profile. **Mixer tracks** means iPadCast could only check the source assignments. Verify Output settings manually for custom outputs. Monitor Only, no assigned tracks and a known mismatch with the recording profile all trigger warnings.
- Select **Checks off** for any unused source. This stops its checks and leaves OBS settings, filters and mute state alone. The live checks use numerical OBS levels. In OBS mode the microphone and recording are handled by OBS.

If Wi-Fi playback is uneven, enable **Audio tools → Buffer iPad audio for recording** before the test take. It adds about 180 ms compared with normal playback. Check sync again after toggling it. See [iPad audio buffering](AUDIO.md).

## Verify a test take

Start a short recording in OBS or iPadCast. Speak, play an iPad clip and make a visible tap with an audible click in the first 30 seconds. Stop the recording and wait for OBS to finish writing the file. Choose **Audio tools → Verify Recording…** and select the file. Track results appear below the button. Use **Clear** to remove them. This also works offline. If macOS cannot read an MKV, use **File → Remux Recordings** in OBS to make an MP4.

iPadCast decodes the first 30 seconds of each audio track locally. It shows sample peak and RMS across channels, including pauses. It flags missing samples, silence below −55 dBFS, very brief sound, low peaks below −24 dBFS and peaks at or above −1 dBFS. Track numbers follow the order in the file. **Signal present** confirms measurable audio in that interval. Listen to the individual tracks to check the source, clarity, echo and sync. A mixed track can hide a missing mic.

To adjust sync, compare several visible taps with their audio transients in an editor. Click **Tracks & Sync** on the relevant source to edit its offset in milliseconds. If sound leads by three frames at 30 fps, add 100 ms to its current offset. If it lags by 180 ms, subtract 180 ms. Record the original setting first. OBS accepts −950 through 20000 ms. **Apply to OBS** affects all scenes that use the source. Wait for iPadCast to verify the offset with OBS, then record and measure again.

## During a recording

Each meter shows the highest sampled post-fader peak across channels. A muted source or a peak near clipping triggers a warning. The mic also warns after eight seconds without a peak of at least −55 dBFS. iPad silence triggers a warning only when iPadCast is receiving sustained audible playback. Pausing suppresses recording alerts. Pause and resume require compatible OBS output settings. Wait for the state to change before using the next control.

The free space reading comes from the recording volume reported by OBS. iPadCast converts MiB to decimal GB and updates the value every five seconds while connected. The CSV directory can be on another volume.

## Markers

| Shortcut in iPadCast | Label saved |
| --- | --- |
| ⌥⌘1 | Example 1, Example 2, … |
| ⌥⌘2 | Retake |
| ⌥⌘3 | Slip |

Click a marker to copy its timecode. **Show CSV** reveals the file in Finder. Each mark saves the current session as a UTF-8 CSV under `~/Movies/iPadCast/Markers/`. A successful write atomically replaces the previous version. An error leaves the marks in memory for the next attempt in the same session. Resolve any write error and add another mark before exiting or starting a new session.

The CSV has columns `Timecode` (hours, minutes, seconds and milliseconds), `Milliseconds`, `Marker` and `Clock`. With an active OBS recording, iPadCast also requests a chapter. OBS finalizes chapters when recording ends. Check the actual recording before relying on chapter support. An unsupported format or rejected chapter leaves the CSV available.

- **OBS** uses the latest recording duration plus monotonic time between updates. It synchronizes about once a second. Expect slight differences between the CSV and chapters embedded by OBS.
- **Local** uses the standalone timer. Start it alongside OBS when working offline. It cannot detect pauses or control recording.
- **Estimated** identifies manual marks made after the connection drops. iPadCast retries with backoff and checks actual recording status before restoring controls. It never resends recording commands or offline chapters. Check for pauses, file splits or a new recording during the gap.

Disconnecting the controller or quitting iPadCast leaves OBS recording state unchanged. Stop OBS separately if needed. Loss of the video source can affect what OBS records.

## Automated checks

Run `Tests/Video/obs.sh` to compare the decoded raw OBS source with a synthetic 1080p chart, including its perimeter. The probe uses libobs and the bundled Syphon plugin from OBS 33.0.3 in Applications. It runs with an isolated configuration.

Run `python3 Tests/OBS/test.py` on macOS with Swift, Python 3.10+ and `aiohttp`. Only this development test needs the Python package. It uses a random loopback port and temporary CSV files. The real Swift client exchanges messages with a simulated OBS WebSocket server. Coverage includes authentication, duplicate start suppression, pause and resume, microphone devices, filter readback, live checks, dual meters, recording tracks, mute, sustained silence, disk conversion, independent sync, fader undo, chapters, CSV failure, link loss and reconnection. It never opens OBS, starts an actual recording or changes any source.

The [OBS WebSocket protocol](https://github.com/obsproject/obs-websocket/blob/master/docs/generated/protocol.md) describes the requests. The [server implementation](https://github.com/obsproject/obs-websocket/blob/master/src/utils/Obs_ObjectHelper.cpp) defines free space units. The [volume meter](https://github.com/obsproject/obs-websocket/blob/master/src/utils/Obs_VolumeMeter.cpp) supplies the channel levels. See [OBS chapter and format support](https://obsproject.com/kb/hybrid-mp4) for recording options.
