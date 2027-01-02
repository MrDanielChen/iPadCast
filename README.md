# iPadCast

**English** · [繁體中文（香港）](README.zh-HK.md) · [简体中文](README.zh-Hans.md)

![iPadCast mirroring a blue wave from an iPad to a MacBook](Docs/Images/iPadCast.png)

Mirror an iPad on a Mac for presentations, teaching or everyday use.
iPadCast records the iPad picture, its sound and a Mac microphone
directly. You can also record a voice-only WAV with no iPad connected.
OBS remains optional.

## Watch iPadCast in 68 seconds

https://github.com/user-attachments/assets/0226feaf-5362-4798-bca6-c6217ab89d7b

[Download the 4K film](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.13/iPadCast-0.2.13-en-4K.mp4) (MP4, 181 MB)

The film introduces iPadCast 0.2.13. Its app window is redrawn from the
source code, and the names and files are samples. See the
[film source](Docs/Film/README.md).

The [lesson screenshot](Docs/Images/Lesson-en.png) shows the optional OBS
workflow in an earlier version, with sample stream data and marker times.

## Download for Mac

**[Download iPadCast for Mac (ZIP)](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip)** · [Release notes](https://github.com/MrDanielChen/iPadCast/releases/latest) · [SHA256SUMS](https://github.com/MrDanielChen/iPadCast/releases/latest/download/SHA256SUMS)

iPadCast 0.2.14 (build 31) requires Apple silicon and macOS 14 or later.
Double-click the ZIP in Finder and drag **iPadCast.app** to **Applications**.
Mirroring and recording work without OBS or developer tools.

For video calls, the optional [DMG](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.14/iPadCast-VirtualCamera-macOS-arm64.dmg) includes both iPadCast and
VirtualCamera4Mac. Drag both apps to **Applications** and [activate the camera](CAMERA.md) on each Mac.

### Update iPadCast

**Standard iPadCast 0.2.10 or later** checks GitHub for stable releases
at launch by default. Starting in 0.2.14, Settings shows a summary of
what’s new when an update is available. Click **Release Notes** for details.

To check manually, choose **iPadCast → Check for Updates…**. To skip
automatic checks in 0.2.14 or later, turn off **Check for updates at launch**
in Settings and click **Apply Changes**.

Before installing, finish recording, stop mirroring and stop camera sharing.
Click **Update & Restart** once in the toolbar or Settings.
Sparkle verifies the signed update feed and ZIP before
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

Click the red circle on the narrow left sidebar to start recording with
the current settings, even on first use. Hover over it to check the selected
sources. Video needs a live picture or the test card. For microphone-only
audio, select a microphone and turn off video and iPad audio. If the
circle is grey, press **⇧⌘R** to check the inputs and recording settings.

Press **⌥⌘1** for an example, **⌥⌘2** for a retake or **⌥⌘3** for a slip.
iPadCast saves the markers as a CSV beside your recording.

For timestamps alone, select the timer icon and click **Start Marker Timer**.
Start, pause and stop this clock manually alongside an external recording.
Click a timecode to copy it, the count to see earlier markers, or the folder
to locate the CSV in Finder.

## Controls

Click the receiver name while waiting for an iPad, or press **⌘,** to open
Settings. For **Stream Details**, click the source icon on the left or
press **⌘I**. When idle, choose **Show Test Card** there. Use the speaker
button to mute playback, **View → Always on Top** to pin the window and
the green window button to enter full screen.

Use the arrow at the top of the left sidebar or **⇧⌘R** to expand or
collapse the recording tools. You can pause, resume, mark a moment or
stop a recording without expanding the sidebar. The red square stops
and saves the take, then shows the result.

In **Settings → Sidebar volume meter**, choose **Off**,
**Only while recording** or **Always** (default), then click **Apply Changes**.
The water level in the narrow sidebar follows iPad playback while
mirroring and the louder enabled input while recording. Changing this
display setting during a take keeps the audio and connection unchanged.

The sidebar uses the desktop material when transparency is available.
The mirror and all recorded frames remain opaque.

| Action | Shortcut |
| --- | --- |
| Settings | ⌘, |
| Stream details | ⌘I |
| Full screen | ⌃⌘F |
| Hide or show controls | ⇧⌘H |
| Always on top | ⇧⌘P |
| Mute iPad audio | ⇧⌘M |
| Test card while idle | ⇧⌘T |
| Expand or collapse recording tools | ⇧⌘R |
| Pause or resume recording | ⌥⌘P |
| Stop and save | ⇧⌘S |
| Mark example, retake or slip | ⌥⌘1, ⌥⌘2, ⌥⌘3 |

The interface follows the system's preferred languages. Settings also offers
English, Traditional Chinese (Hong Kong) and Simplified Chinese. Changing
the language alone keeps the current session running. Applying changes to
the receiver name, connection or video settings restarts an enabled receiver
and disconnects any mirrored iPad.

By default the receiver offers 2560 × 1440 at up to 30 fps with HEVC
enabled. Other options include 1080p, 4K, 60 fps and H.264. The sender
chooses the actual stream. Open **Stream Details** to check the resolution,
frame rate, codec, bitrate, dropped frames and Syphon status. Static pages
can produce very few new frames.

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

1. To set up a take, expand the sidebar with **⇧⌘R** or choose **Audio only…**
   on the welcome screen. Open **Recording defaults** with the gear if needed.
   Use the camera switch to select MOV or WAV and the speaker switch to
   include iPad sound. The symbol moves to the right when on and shows a
   slash when off. Select an input and a folder.
   **Done** saves the defaults without starting a recording. Change them
   later with the gear or **Settings → Recording → Recording defaults**.
2. **Balanced** reduces noise and controls dynamics. **High Fidelity** keeps
   the mic signal at unity gain until you change it or run **Check & tune**.
   Open the sliders beside the input to test. Allow microphone access,
   stay quiet for two seconds, then use your normal voice for five seconds.
   Compare **Original** with **Tuned** or switch modes on the same phrase.
   Each mode remembers its own settings. **Undo** restores the pre-check mode
   and settings. High Fidelity adjusts gain only. Safety limiting and optional
   mix normalization still apply.
3. Turn **iPad audio** on if needed. Open **iPad volume** and play a clip during **Test iPad**. Muting
   the speakers prevents feedback while iPadCast still records that source.
   Select **Off** to record iPad audio by itself. With the mic and **iPad audio**
   on, use **Recording options → Separate MOV tracks** to edit the sources in one movie. Track 1
   plays the mix. Editors such as Resolve may enable all three tracks on import.
   To avoid doubling or clipping, keep track 1 alone or mute it and enable **Voice** (2) and **iPad** (3).
   For a new Resolve timeline you can also select **Editing copy** after the check. Import the
   resulting `- Resolve.mov` alone for two independent tracks, voice and iPad. The original stays in place.
4. Check **Save to**. In **Recording options**, enable **Save original WAVs** if you also want the
   original inputs before effects and volume changes. Click **Done**, then **Start Recording** or **Start Audio Recording**.
   If the sidebar folds, click its red circle instead.
   Use **⌥⌘P** to pause or resume.
   Press the red square (**⇧⌘S**) to stop and save. iPadCast checks up to the
   first 30 seconds of audio. Expand the audio result for peaks, other warnings and troubleshooting. Open the take from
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

## Multi-scene recording in OBS

Add a Syphon Client in OBS and select iPadCast. Switch scenes, set
audio levels and record in OBS. The optional CSV timer in iPadCast
runs independently. See the [Syphon setup guide](OBS.md).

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
