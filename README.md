# iPadCast

**English** · [繁體中文（香港）](README.zh-HK.md) · [简体中文](README.zh-Hans.md)

![iPadCast mirroring a blue wave from an iPad to a MacBook](Docs/Images/iPadCast.png)

Mirror an iPad on a Mac for presentations, teaching or everyday use.
iPadCast records the iPad picture, its sound and a Mac microphone
directly. You can also record a voice-only WAV with no iPad connected.
OBS remains optional.

<details>
<summary><strong>Watch iPadCast in 48 seconds</strong></summary>

https://github.com/user-attachments/assets/0a7dd4b3-6734-484b-a886-2367d970920e

[Download the 4K demo](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.2/iPadCast-en.mp4) (MP4, 149 MB)

The demo and [lesson screenshot](Docs/Images/Lesson-en.png) show the
optional OBS workflow in an earlier version, with sample stream data and
marker times.

</details>

## Download for Mac

**[Download iPadCast for Mac (ZIP)](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)** · [Release notes](https://github.com/MrDanielChen/iPadCast/releases/latest) · [SHA256SUMS](https://github.com/MrDanielChen/iPadCast/releases/latest/download/SHA256SUMS)

iPadCast 0.2.11 (build 20) requires Apple silicon and macOS 14 or later.
Double-click the ZIP in Finder and drag **iPadCast.app** to **Applications**.
Mirroring and recording work without OBS or developer tools.

For video calls, the optional [DMG](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.11/iPadCast-VirtualCamera-macOS-arm64.dmg) includes both iPadCast and
VirtualCamera4Mac. Drag both apps to **Applications** and [activate the camera](CAMERA.md) on each Mac.

### Update iPadCast

**Standard iPadCast 0.2.10 or later** checks GitHub for stable releases
at launch. When an update is available, finish recording, stop mirroring
and stop camera sharing. Click **Update & Restart** once in the toolbar
or Settings. Sparkle verifies the signed update feed and ZIP before
extracting the app, then installs it and reopens iPadCast. macOS may ask
for permission.

**Upgrading from an earlier standard version** requires one last manual
replacement in Finder.

- **On 0.2.9**, open Settings and click **Prepare Update**, then **Show in Finder**.
- **On 0.2.8 or earlier**, download the [Mac ZIP](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)
  and double-click it in Finder. If you see an old PKG offer, choose
  **iPadCast → Check for Updates…** again to refresh it.

Finish recording and quit iPadCast. Drag the new **iPadCast.app** to
**Applications**, choose **Replace** and reopen the app. Your settings
and paired devices carry over.

If you use the [embedded iPadCast Camera](CAMERA.md#embedded-ipadcast-camera),
update only with its dedicated camera ZIP. VirtualCamera4Mac users can
update standard iPadCast and keep the helper installed.

iPadCast is signed ad hoc and has not been notarized by Apple. macOS may
still block it. Check the source and SHA-256 checksum and follow
[Apple’s first-open guidance](https://support.apple.com/en-us/102445).

## Start mirroring

1. Launch iPadCast. Allow Local Network access if macOS asks.
2. Connect an unlocked iPad with a data cable and trust the Mac, or join the
   same Wi-Fi network on both devices.
3. On the iPad, choose **Control Center → Screen Mirroring** and select the
   name shown by iPadCast. It defaults to the Mac's computer name. Choose a
   distinct name in Settings if another receiver has the same name.
4. Enter the code displayed on the Mac for the first pairing. It expires after
   90 seconds. After three wrong codes, wait for the time shown on the Mac.
   The receiver remembers registered devices across restarts and route
   changes. If either device forgets the pairing, pair again.

Double-click the picture or press **⇧⌘H** to hide the controls. The window
fits the incoming picture and adjusts when the iPad or iPhone rotates.
Show the controls again to restore the previous window size. In full screen,
the picture stays centered at its original aspect ratio.

To present a clean page, use the presentation options in the sending app. Goodnotes can send a
16:9 page while leaving its editing tools on the iPad. Other apps can send
the whole iPad display. iPadCast preserves the aspect ratio.

**Prefer USB** uses AirPlay over the iPad's USB network interface. When that
link disappears, iPadCast automatically starts listening on Wi-Fi. The
existing video session can end. If the picture stops, reselect the same
Mac from Screen Mirroring. A live wireless presentation continues if you
plug the cable back in. Choose **Wi-Fi only** before connecting if you
expect to move around with the iPad. **USB only** disables wireless fallback.

## Mark a lesson

When mirroring with a sound source selected, click **Record** in the
toolbar to start a video. Press **⇧⌘R** to change inputs or the save folder.
Press **⌥⌘1** for an example, **⌥⌘2** for a retake or **⌥⌘3** for a slip.
iPadCast saves the markers as a CSV beside your recording.

For timestamps alone, choose **OBS → Start Marker Timer** while
disconnected from OBS. With OBS connected, the timer starts when OBS
begins recording. In either mode of the OBS tools, click a marker to copy
its timecode or **Show CSV** to locate the file in Finder.

## Controls

Click the receiver name while waiting for an iPad, or press **⌘,** at any
time to open Settings. Use the info button for **Stream Details** and the
idle test card. Mute appears with the picture. Use **View → Always on Top**
to pin the window and the green window button to enter full screen.

The rightmost toolbar button opens the recording tools beside the picture
in wide windows or over it in narrow ones. The clock and recording controls
stay visible while you scroll. Hiding the tools preserves pending
connection and audio sync edits for the current session. Pick a mode at the
top. Click the arrow at the top right to fold the panel into a narrow strip.
Select a mode to reopen it. During a recording, the strip offers pause,
resume and three marker buttons. The count shows how many markers you have
added. The blue wave at the bottom follows the input level. Use **Stop and
save** in the toolbar to finish a local take while the tools are folded.

| Action | Shortcut |
| --- | --- |
| Settings | ⌘, |
| Stream details | ⌘I |
| Full screen | ⌃⌘F |
| Hide controls | ⇧⌘H |
| Always on top | ⇧⌘P |
| Mute iPad audio | ⇧⌘M |
| Test card while idle | ⇧⌘T |
| Recording tools | ⇧⌘R |
| Mark example, retake or slip | ⌥⌘1, ⌥⌘2, ⌥⌘3 |

The interface follows the system's preferred languages. Settings also offers
English, Traditional Chinese (Hong Kong) and Simplified Chinese. Changing
the language alone keeps the current session running. Applying changes to
the receiver name, connection or video settings restarts an enabled receiver
and disconnects any mirrored iPad.

By default the receiver offers 2560 × 1440 at up to 30 fps with HEVC
enabled. Other options include 1080p, 4K, 60 fps and H.264. The sender
chooses the actual stream. The status bar adjusts to the window width and
flags dropped frames. Click the readout for resolution, frame rate, codec,
bitrate and Syphon status. Static pages can
produce very few new frames.

## Use the mirror as a camera

iPadCast supports the third-party camera app
[VirtualCamera4Mac v0.0.7](https://github.com/m96-chan/VirtualCamera4Mac/releases/tag/v0.0.7).
If you installed the ZIP, download the helper separately and put it in
**Applications**. The optional DMG includes both apps. You can use the camera
without OBS or a paid Apple Developer account.

1. Open VirtualCamera4Mac. Click its menu bar icon, choose **Install / Activate**
   and approve the camera extension in **System Settings** on each Mac.
2. Open iPadCast. If it was already running, click **Check Again** in
   **Mirror → Virtual Camera…**. If setup still appears, finish any recording,
   quit iPadCast and reopen it.
3. Mirror your iPad or press **⇧⌘T** while idle to show a test card.
   Choose **Mirror → Virtual Camera… → Start Virtual Camera**.
4. In your call, select **VirtualCamera4Mac** and a separate microphone.
   Check the preview before joining. When done, choose **Mirror → Stop Virtual
   Camera**. Closing the call alone can leave sharing active.

See [camera setup and troubleshooting](CAMERA.md) for permissions and removal.

### Separate build with an embedded extension

The [separately signed edition](CAMERA.md#embedded-ipadcast-camera) provides
its own device, **iPadCast Camera**. The standard ZIP and DMG use
VirtualCamera4Mac instead.

## Recording in iPadCast

1. Click **Audio only…** on the welcome screen to set up a mic, or use
   **⇧⌘R** for all tools. Choose **iPad video** for a MOV or
   **Audio only** for a WAV. Audio only works with just your Mac and a mic.
2. Select the mic. Choose **Speech** or **Singing** in **Voice processing**. **Check & tune mic**
   requests permission, measures two quiet seconds, then takes five seconds
   of your normal speaking or singing. Compare **Original** with **Tuned**.
   Use **Undo** to restore the previous settings. You can adjust isolation,
   low cut, three-band EQ, the compressor and gain under **Voice processing**.
3. Turn **iPad audio** on if needed. Open **iPad volume** and play a clip during **Test iPad**. Muting
   the speakers prevents feedback while iPadCast still records that source.
   Select **Mic off** to record iPad audio by itself. With the mic and **iPad audio**
   on, turn on **Separate MOV tracks** to edit the sources in one movie. Track 1
   plays the mix. In your editor, mute it and enable **Voice** (2) and **iPad** (3).
4. Check **Save to**. In **Recording options**, enable **Save separate WAVs** if you also want the
   original inputs before effects and volume changes. Choose **Start Recording** or **Start Audio Recording**.
   Use **⌥⌘P** to pause or resume.
   Press the red square (**⇧⌘S**) to stop and save. iPadCast checks up to the
   first 30 seconds of audio. The inspector shows the filename. Open the take from
   the selected recording folder. The default folder is `~/Movies/iPadCast`.

The MOV contains the decoded iPad image in H.264, without the Mac desktop
or controls. Both formats use a 48 kHz, 24-bit PCM stereo mix. For a first
test, speak while playing a short iPad clip and check timing by ear.
[Audio routing and checks](AUDIO.md) explains what the meters measure.

If a MOV writer fails during recording, iPadCast tries once to continue in
**Part 2.mov**. Look for both files in the recording folder. Check the
join for a still frame or missing video. A disconnected device or low disk
space can still stop recording.

To troubleshoot an interruption, choose **Help → Export Recording Diagnostic
Log…**. The last 20 events are kept locally. The log includes times, elapsed
recording time, versions, error codes and outcomes. It excludes audio, video,
paths and device identifiers. Review it before sharing it in a GitHub issue.
iPadCast never uploads it automatically.

## Optional OBS recording

Press **⇧⌘R** and choose **OBS → Connect to OBS** to control OBS on this Mac.
In this mode, OBS saves the video. The [OBS setup guide](OBS.md) covers
Syphon, microphone setup, audio sync, recording alerts and chapter markers.

## Drawing on iPad

Double-click the mirror to hide the controls while you draw. Double-click again to bring them back.

<p align="center">
  <a href="Docs/Images/Victoria-Harbour.png"><img src="Docs/Images/Victoria-Harbour.png" width="420" alt="An artist draws the Victoria Harbour skyline and a Star Ferry on iPad while the Mac shows the same scene."></a>
</p>

[Victoria Harbour illustration](Docs/Images/Victoria-Harbour.png) · [iPadCast banner](Docs/Images/iPadCast.png)

## Build on macOS

Use macOS 14 or later, a Metal-capable Mac, the macOS Command Line Tools
with Swift 6 and a local OBS installation containing Syphon.framework.
The build downloads pinned receiver and RNNoise sources, verifies their checksums
and compiles them under `.build/`. The first build needs internet access.
The resulting app embeds Syphon and can mirror and record without OBS installed.

For native Liquid Glass and the new window corners, use the macOS 26 SDK
with Swift 6.2 or later. Check the active SDK with `xcrun --show-sdk-version`.
The deployment target stays at macOS 14. Earlier systems use a standard
material for the inspector. The video and Syphon output have no glass
effects or corner masks.

```sh
Scripts/build.sh
open .build/iPadCast.app
```

The script signs the local build ad hoc. It is intended for development
on the build Mac. For an alternative framework directory, set
`OBS_FRAMEWORKS` to the folder containing Syphon.framework.

`Scripts/build.sh` runs `Scripts/build-sparkle.sh` to verify and embed
Sparkle 2.11.1. Ordinary builds need no update signing key.

### Publish a standard release

After testing the build, run these scripts in order on the release Mac.

```sh
Scripts/package.sh
Scripts/package-virtual-camera.sh
Scripts/sign-release.sh
```

`Scripts/sign-release.sh [dist-dir]` signs the final ZIP and update feed
using the `com.mrdanielchen.iPadCast` account in the release maintainer’s
login Keychain. Keep the private key in Keychain and out of the repository
and release files.

Upload only `iPadCast-macOS-arm64.zip`, `iPadCast-VirtualCamera-macOS-arm64.dmg`,
`appcast.xml` and `SHA256SUMS` to the matching GitHub release.
Publish it as **Latest** so the installed app can find `appcast.xml`.
Keep the ZIP unchanged after signing. Adding a PKG would make older
versions offer the blocked installer again.

## Verify

Run `Scripts/test.sh` in a logged-in graphical session with Python 3.10+,
aiohttp, FFmpeg with libx264 and libx265, ffprobe and OBS 33.0.3 in
Applications. Tests cover routing, pairing persistence, languages, local
receiver sockets, audio decoding, voice calibration, native MOV and WAV
recording, simulated OBS control, VideoToolbox,
Syphon, the actual OBS Syphon plugin and app signatures.

In a logged-in session, run `Scripts/test-sparkle.sh` to check a real
install and relaunch using disposable apps, an ephemeral signing key and
a loopback feed. It also checks that altered feeds and ZIPs are rejected
and a session starting during a download prevents installation.

For a sender-side test, run
`swift Scripts/ColorChart.swift .build/iPadCast-sRGB.png` after building.
Open the original PNG in Photos on the iPad in landscape. The first three
rows contain labeled sRGB values. Compare the centers of the patches, then
check the fine lines separately. The in-app test card exercises the Mac
output path only.

See [handoff and validation](HANDOFF.md), [receiver dependencies and
local storage](THIRD-PARTY-receiver.md) and [Syphon notices](THIRD-PARTY-video.md).
