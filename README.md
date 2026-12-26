# iPadCast

**English** · [繁體中文（香港）](README.zh-HK.md) · [简体中文](README.zh-Hans.md)

![iPadCast mirroring a blue wave from an iPad to a MacBook](Docs/Images/iPadCast.png)

Mirror an iPad on a Mac for presentations, teaching or everyday use. The Mac
displays the AirPlay stream and plays supported iPad audio. For recording,
iPadCast also publishes the full decoded picture to Syphon and offers an
optional OBS controller.

<details>
<summary><strong>Watch iPadCast in 48 seconds</strong></summary>

https://github.com/user-attachments/assets/0a7dd4b3-6734-484b-a886-2367d970920e

[Download the 4K demo](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.2/iPadCast-en.mp4) (MP4, 149 MB)

Sample lesson and marker times. OBS saves the recording.

</details>

## Download for Mac

**[Download the Mac installer (PKG)](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.pkg)** · [ZIP archive](https://github.com/MrDanielChen/iPadCast/releases/latest/download/iPadCast-macOS-arm64.zip) · [Release notes and checksums](https://github.com/MrDanielChen/iPadCast/releases/latest)

Requires a Mac with Apple silicon running macOS 14 or later. Quit iPadCast
before updating. You only need one of the two downloads.

- **PKG** — Open the installer and follow the prompts to install iPadCast in Applications. Updates replace the copy in Applications and keep your settings and paired devices.
- **ZIP** — Double-click the archive in Finder and drag **iPadCast.app** to **Applications**.

iPadCast checks GitHub for the latest stable release at launch. Choose
**iPadCast → Check for Updates…** to check again. If a newer version is
available, click **Update…** in the idle window or open Settings. Use
**Release Notes** to review the changes and checksums, then **Download Update**
to download the installer in your browser. Quit iPadCast before installing.

OBS and developer tools are optional for mirroring. The installer is unsigned.
The app in both downloads is signed ad hoc. Neither download is notarized,
so macOS may block it. Check the SHA-256 checksum on the release page and
read [Apple’s first-open guidance](https://support.apple.com/en-us/102445)
before opening software from a source you trust.

## Start mirroring

1. Launch iPadCast. Allow Local Network access if macOS asks.
2. Connect an unlocked iPad with a data cable and trust the Mac, or join the
   same Wi-Fi network on both devices.
3. On the iPad, choose **Control Center → Screen Mirroring** and select the
   name shown by iPadCast. It defaults to the Mac's computer name. Choose a
   distinct name in Settings if another receiver has the same name.
4. Enter the code displayed on the Mac for the first pairing. The receiver
   remembers registered devices across restarts and route changes. If either
   device forgets the pairing, pair again.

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

## A lesson in iPadCast

![A graph of a tangent line beside the timer and three markers in iPadCast](Docs/Images/Lesson-en.png)

Start the marker timer. Press **⌥⌘1** when you begin an example and
**⌥⌘2** when you need a retake. The timer saves timestamps to CSV even
when OBS is disconnected. To save a video, start recording in OBS.

*This screenshot of iPadCast 0.2 uses a sample lesson, simulated stream
statistics and example timestamps. The panel’s appearance varies by macOS version.*

## Controls

In the 0.2 interface, click the receiver name to open Settings. Use the
info button for stream details or the idle test card. Mute, pin and
full-screen buttons appear when a picture arrives. The rightmost toolbar
button opens recording tools. The inspector slides beside the picture in
wide windows and overlays it in narrow ones. Closing and reopening the
panel preserves the preflight checklist for the current session.

| Action | Shortcut |
| --- | --- |
| Settings | ⌘, |
| Full screen | ⌃⌘F |
| Hide controls | ⇧⌘H |
| Always on top | ⇧⌘P |
| Mute iPad audio | ⇧⌘M |
| Test card while idle | ⇧⌘T |
| Recording tools | ⇧⌘R |
| Mark example, retake or slip | ⌥⌘1, ⌥⌘2, ⌥⌘3 |

The interface follows the system's preferred languages. Settings also offers
English, Traditional Chinese (Hong Kong) and Simplified Chinese. Changing
the language alone keeps the current session running.

By default the receiver offers 2560 × 1440 at up to 30 fps with HEVC
enabled. Other options include 1080p, 4K, 60 fps and H.264. The sender
chooses the actual stream. The status bar reports the received dimensions,
codec, frame rate, video bitrate, decoder drops and Syphon client status.
Static pages can produce very few new frames.

## Use the mirror as a camera

The [camera-enabled Mac build](CAMERA.md) lets you select **iPadCast Camera**
in a video call without installing OBS. The standard ad hoc downloads above
do not include the signed camera extension.

Open iPadCast from Applications. Choose **Mirror → Virtual Camera… →
Enable Camera** and approve the extension in System Settings. Once you see
the mirror or test card, choose **Start Virtual Camera**. In your call,
select **iPadCast Camera** and a separate microphone. The camera fits the
whole picture into 1080p at 30 fps. Use **Mirror → Stop Virtual Camera**
to stop sharing. If the mirror disconnects, start sharing again manually.

## Recording

In OBS add a Syphon client source and select **iPadCast**. The video feed
excludes the Mac window, controls and warnings. OBS writes the recording.
The tested video configuration uses OBS 33.0.3 with OpenGL.

**Sound in the current source build**

1. In OBS use **Audio Input Capture** for your mic and **macOS Audio Capture**
   for iPadCast. Wear headphones and keep iPadCast unmuted.
2. Press **⇧⌘R** and connect to OBS WebSocket on this Mac. Open **Sound →
   Mic setup…**, choose the OBS source and physical device, then try **Speech
   preset** for noise reduction, three-band EQ and compression.
3. Click **Apply and check**. Stay quiet for two seconds, then speak for five.
   Test the iPad separately. Record a short sample, then click **Verify
   recording…** to check the first 30 seconds of each saved audio track.

The controller also offers separate sync offsets, recording and disk alerts,
a checklist and chapter markers with a CSV backup. The standalone marker timer
works without OBS. See [OBS setup](OBS.md) and [audio routing](AUDIO.md).

## Drawing on iPad

Double-click the mirror to hide the controls while you draw. Double-click again to bring them back.

<p align="center">
  <a href="Docs/Images/Victoria-Harbour.png"><img src="Docs/Images/Victoria-Harbour.png" width="420" alt="An artist draws the Victoria Harbour skyline and a Star Ferry on iPad while the Mac shows the same scene."></a>
</p>

[Victoria Harbour illustration](Docs/Images/Victoria-Harbour.png) · [iPadCast banner](Docs/Images/iPadCast.png)

## Build on macOS

Use macOS 14 or later, a Metal-capable Mac, the macOS Command Line Tools
with Swift 6 and a local OBS installation containing Syphon.framework.
The build downloads pinned receiver sources, verifies their checksums
and compiles them under `.build/`. The first build needs internet access.
The resulting app embeds Syphon and can mirror without OBS running.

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

## Verify

Run `Scripts/test.sh` in a logged-in graphical session with Python 3.10+,
aiohttp, FFmpeg with libx264 and libx265, ffprobe and OBS 33.0.3 in
Applications. Tests cover routing, pairing persistence, languages, local
receiver sockets, audio decoding, simulated OBS control, VideoToolbox,
Syphon, the actual OBS Syphon plugin and app signatures.

For a sender-side test, run
`swift Scripts/ColorChart.swift .build/iPadCast-sRGB.png` after building.
Open the original PNG in Photos on the iPad in landscape. The first three
rows contain labeled sRGB values. Compare the centers of the patches, then
check the fine lines separately. The in-app test card exercises the Mac
output path only.

See [handoff and validation](HANDOFF.md), [receiver dependencies and
local storage](THIRD-PARTY-receiver.md) and [Syphon notices](THIRD-PARTY-video.md).
