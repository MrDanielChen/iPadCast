# Recording with OBS

OBS handles recording, audio routing and file formats. iPadCast supplies a Syphon video feed and an optional local controller. You can use the feed with the controller disconnected.

Open the recording tools with ⇧⌘R. The isolated OBS 33.0.3 integration test passed with the OpenGL renderer. With Metal the plugin reported a zero-sized source on the test Mac. Verify the source before starting a take.

1. In OBS, add a Syphon client source and select iPadCast. Fit the source to the canvas. Check all four corners using the test pattern.
2. Choose the recording drive, audio tracks and encoder in OBS. Use Hybrid MP4 or Hybrid MOV for chapters on a compatible OBS version. Check that your editor imports the chapters you need.
3. To use the controller, enable the WebSocket server under Tools in OBS. Keep authentication enabled. Enter the assigned port (usually 4455) and password in iPadCast, then connect. The client connects only to the loopback interface. It retains the password in memory for automatic reconnection and never saves it to disk.
4. Select your OBS microphone input. Speak at a normal volume and check the meter. Make a short test recording and listen to it. The meter cannot verify which tracks OBS writes.
5. Start a recording in OBS or from iPadCast. Pause and resume require a compatible OBS recording setup. Wait for the state to change before using the next control.

## Audio and disk checks

The meter shows the highest post-fader peak across channels. During recording a muted input triggers an alert, as does eight seconds without a peak of at least −55 dBFS. Pausing suppresses the alert. If you leave the input unselected, no microphone check runs. Input choices may include non-audio sources with older OBS versions.

For manual sync calibration, record several stylus taps. Compare each visible contact with its audio transient in your editor. If sound leads by three frames at 30 fps, add 100 ms to the current microphone offset. A positive offset delays sound. Apply the adjusted offset, then record and measure again. The explicit action edits the selected OBS source and can affect other scenes that use it. Record the original offset before making changes. The OBS protocol accepts values from −950 through 20000 ms.

The free space reading comes from the recording volume reported by OBS. iPadCast converts MiB to decimal GB and updates the value every five seconds while connected. The CSV directory can be on another volume.

## Markers

| Shortcut in iPadCast | Label saved |
| --- | --- |
| ⌥⌘1 | Example 1, Example 2, … |
| ⌥⌘2 | Retake |
| ⌥⌘3 | Slip |

Each mark saves the current session as a UTF-8 CSV under `~/Movies/iPadCast/Markers/`. A successful write atomically replaces the previous version. An error leaves the marks in memory for the next attempt in the same session. Resolve any write error and add another mark before exiting or starting a new session.

The CSV has columns `Timecode` (hours, minutes, seconds and milliseconds), `Milliseconds`, `Marker` and `Clock`. With an active OBS recording, iPadCast also requests a chapter. OBS finalizes chapters when recording ends. Check the actual recording before relying on chapter support. An unsupported format or rejected chapter leaves the CSV available.

- **OBS** uses the latest recording duration plus monotonic time between updates. It synchronizes about once a second. Expect slight differences between the CSV and chapters embedded by OBS.
- **Local** uses the standalone timer. Start it alongside OBS when working offline. It cannot detect pauses or control recording.
- **Estimated** identifies manual marks made after the connection drops. iPadCast retries with backoff and checks actual recording status before restoring controls. It never resends recording commands or offline chapters. Check for pauses, file splits or a new recording during the gap.

Disconnecting the controller or quitting iPadCast leaves OBS recording state unchanged. Stop OBS separately if needed. Loss of the video source can affect what OBS records.

## Automated checks

Run `Tests/Video/obs.sh` to compare the decoded raw OBS source with a synthetic 1080p chart, including its perimeter. The probe uses libobs and the bundled Syphon plugin from OBS 33.0.3 in Applications. It runs with an isolated configuration.

Run `python3 Tests/OBS/test.py` on macOS with Swift, Python 3.10+ and `aiohttp`. Only this development test needs the Python package. It uses a random loopback port and temporary CSV files. The real Swift client exchanges messages with a simulated OBS WebSocket server. Coverage includes authentication, duplicate start suppression, pause and resume, microphone levels, mute, sustained silence, disk conversion, sync, chapters, CSV failure, link loss and reconnection. It never opens OBS, starts an actual recording or changes any source.

The [OBS WebSocket protocol](https://github.com/obsproject/obs-websocket/blob/master/docs/generated/protocol.md) describes the requests. The [server implementation](https://github.com/obsproject/obs-websocket/blob/master/src/utils/Obs_ObjectHelper.cpp) defines free space units. The [volume meter](https://github.com/obsproject/obs-websocket/blob/master/src/utils/Obs_VolumeMeter.cpp) supplies the channel levels. See [OBS chapter and format support](https://obsproject.com/kb/hybrid-mp4) for recording options.
