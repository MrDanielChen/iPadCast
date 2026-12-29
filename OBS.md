# Using iPadCast with OBS

Use [local recording](AUDIO.md) for a single iPad. For a multi-scene production, add the iPadCast picture via Syphon. Build 25 leaves recording, scene changes, microphone filters, monitoring and sync in OBS. No WebSocket setup is needed.

## Set up the scene once

1. Add a **Syphon Client** source and select **iPadCast**. Fit it to the canvas. Check all four corners using the test card. The isolated video probe passed with OBS 33.0.3 and OpenGL. With Metal the Syphon plugin reported a zero-sized source on the test Mac.
2. For your voice, use an existing Mac microphone source or add **Audio Input Capture**. Give OBS microphone permission. Avoid capturing the same device through both this source and the global Mic/Aux setting.
3. For iPad sound, add **macOS Audio Capture** in OBS 30 or newer. Choose application audio and select **iPadCast**. Grant OBS the requested macOS capture permission. Keep iPadCast unmuted and wear headphones. Check that a second desktop or screen source isn't capturing the same audio.
4. Set the OBS audio sample rate to **48 kHz**. For easy playback and editing, include both sources on track 1, the mic alone on track 2 and iPad alone on track 3 in **Advanced Audio Properties**. In **Settings → Output → Recording** select all three tracks. Use Advanced output mode if needed. Choose the recording drive, format and encoder. Hybrid MP4 and Hybrid MOV support chapters on compatible versions of OBS.
5. Start and stop the recording in OBS. Check a short take for sync with a visible tap and audible click. Change offsets in OBS if needed.

## Optional CSV markers

In iPadCast press **⇧⌘R**, select the timer and start it when you start recording in OBS. Pause and resume it manually. Use **⌥⌘1**, **⌥⌘2** and **⌥⌘3** to mark an example, retake or slip. Each marker is timed from this independent clock. It does not create chapters in OBS. The CSV is saved in `~/Movies/iPadCast/Markers`. Click the folder icon beside a timecode to locate it.

## Check the finished file

In the iPadCast recording panel open **Recording options → Verify Recording…**. Choose the saved file. The app analyzes up to 30 seconds of each readable audio track locally. For an unsupported MKV, use **File → Remux Recordings** in OBS to make an MP4. Listen to each source in your editor to check timing and clarity.
