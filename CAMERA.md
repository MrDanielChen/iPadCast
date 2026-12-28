# Use the mirror as a Mac camera

## Standard iPadCast with VirtualCamera4Mac

iPadCast 0.2.11 (build 20) sends your mirrored iPad or a test card to
**VirtualCamera4Mac** at 1080p and 30 fps. This third-party app manages
its own signed camera extension. You can use the two apps without OBS,
a paid Apple Developer account or signing tools.

### Install and approve the camera

- **Already have standard iPadCast?** Download [VirtualCamera4Mac v0.0.7](https://github.com/m96-chan/VirtualCamera4Mac/releases/tag/v0.0.7)
  separately and drag **VirtualCamera4Mac.app** to **Applications**.
- **Installing both apps?** Open the [iPadCast 0.2.11 disk image](https://github.com/MrDanielChen/iPadCast/releases/download/v0.2.11/iPadCast-VirtualCamera-macOS-arm64.dmg)
  and drag both apps to **Applications**.

1. Open **VirtualCamera4Mac** from **Applications**. Click its menu bar
   icon and choose **Install / Activate**. Opening the app alone leaves
   the camera unregistered.
2. Approve the extension on each Mac. Follow the prompt in **System
   Settings**. On macOS 15 and later, go to **General → Login Items &
   Extensions → Camera Extensions** and enable VirtualCamera4Mac. On
   macOS 14, look in **Privacy & Security**. You may need an administrator.
3. Open iPadCast and choose **Mirror → Virtual Camera…**. If the window
   still shows setup instructions, click **Check Again**. If iPadCast was
   open during approval and the camera is still missing, finish any
   recording, then quit and reopen iPadCast.

### Share and stop sharing

1. Mirror an iPad or press **⇧⌘T** while idle to show the test card.
   Click the camera button or choose **Mirror → Virtual Camera…**, then
   click **Start Virtual Camera**.
2. In your calling app, choose **VirtualCamera4Mac** and select a
   microphone separately. The camera carries video only. Grant camera
   access to the calling app if prompted. Reopen its camera picker or
   relaunch it if the device is missing.
3. Check the video preview before joining. The picture includes any
   notifications visible in the mirror. Other apps with camera access
   can see this feed. Other local apps can also send video to the
   [same device](https://github.com/m96-chan/VirtualCamera4Mac/tree/v0.0.7#avatacam-integration).
   If the picture is wrong or sharing fails, stop any other video source
   feeding VirtualCamera4Mac, check the extension and try again.
4. Click the filled camera button or choose **Mirror → Stop Virtual
   Camera**. Closing the call alone can leave sharing active. Disconnecting
   the mirror stops sharing. Start the camera again after reconnecting.
   With no video source, the device displays standby bands.

To remove the extension, stop sharing and choose **Uninstall** in the
VirtualCamera4Mac menu.

Stop sharing before you [update iPadCast](README.md#update-ipadcast).
The standard app in the DMG uses the same **Update & Restart** action as
the ZIP. It leaves VirtualCamera4Mac installed. Update the helper separately.

## Embedded iPadCast Camera

**iPadCast Camera** sends the iPad picture to apps with a camera picker.
You can use it with OBS closed or uninstalled. It requires the separate
signed build described below. The standard Sparkle update is unavailable
in this edition. Update it only with a matching
`iPadCast-Camera-macOS-arm64.zip`. If none is available, keep your current
version. The standard ZIP and DMG use VirtualCamera4Mac and would replace
the app that contains the embedded camera extension.

### Start a call with iPadCast Camera

1. Put the camera-enabled **iPadCast.app** in **Applications** and launch
   it there. Choose **Mirror → Virtual Camera… → Enable Camera**.
2. Follow the macOS prompt. An administrator may need to allow the camera
   extension in **System Settings**. On newer systems look in **General →
   Login Items & Extensions → Camera Extensions**. On macOS 14 check
   **Privacy & Security**. Restart the Mac if requested.
3. Mirror an iPad or use **⇧⌘T** to show the test card while idle. Open the
   camera button or **Mirror → Virtual Camera…** and choose **Start Virtual
   Camera**. Enabling the extension alone leaves the output black.
4. In your call, select **iPadCast Camera** and choose a microphone
   separately. Grant camera access to the calling app if prompted. Reopen
   its camera picker or restart that app if the device was just enabled.
5. Click the filled camera button or choose **Mirror → Stop Virtual Camera**.
   To uninstall the extension, stop sharing, then choose **Mirror → Virtual
   Camera… → Remove Camera…** and confirm.

Any app allowed to use this camera can see the same video while sharing.
The feed includes everything the iPad sends, including any notifications
visible there. Mac windows, pairing codes, controls, desktop and audio
are outside the video path. Pausing mirroring, changing receiver settings,
losing the mirror or quitting stops sharing. Start again explicitly after
reconnecting. Closing the call alone can leave the camera running.

### Build the embedded edition

Use the [Mac build prerequisites](README.md#build-on-macos). The existing
app embeds Syphon.framework. Set `OBS_FRAMEWORKS` to its containing folder
to build without an OBS installation. The extension uses only system
frameworks.

Use a Mac with an Apple Developer team, a signing identity in Keychain and
matching macOS provisioning profiles. Keep credentials and profiles outside
the checkout.

- Register an explicit app identifier such as `com.mrdanielchen.iPadCast`
  on the owning team, or use your own app identifier. Enable **System
  Extension** on the host.
- Register the same identifier with `.Camera` appended for the camera
  extension. Configure **App Groups** for both targets with the same macOS
  group, `TEAMID.<host bundle identifier>`. The script reads the team and
  host ID from the app profile. Both profiles must match those identifiers.
- Use Apple Development profiles for a registered test Mac or Developer ID
  profiles for external distribution. Keep the host and extension on the
  same signing team. Increment the host build number when updating the
  extension. The script copies both version fields from the host.

```sh
export IPADCAST_SIGN_IDENTITY='Apple Development: Your Name (XXXXXXXXXX)'
export IPADCAST_APP_PROFILE="$HOME/Profiles/iPadCast.provisionprofile"
export IPADCAST_CAMERA_PROFILE="$HOME/Profiles/iPadCastCamera.provisionprofile"
Scripts/build-camera.sh
```

Unzip `.build/iPadCast-Camera-macOS-arm64.zip` and move **iPadCast.app** to
**Applications**. For public distribution, use Developer ID Application
signing and [notarize with Apple](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
The build script checks signatures but does not submit software to Apple.
`Scripts/package.sh` produces the regular ad hoc edition. Installing it
over the embedded edition switches camera output to VirtualCamera4Mac.
To keep using **iPadCast Camera**, install a matching camera-enabled ZIP
when available.

See [Apple’s camera extension guide](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o)
for the capabilities and approval flow.

### Verify the embedded edition

`Tests/Camera/run.sh` runs native frame and stream checks independently of
OBS. It also exercises the real writer with a simulated camera destination
and checks approval, stopping and reconnecting without submitting a system
request. `Scripts/test.sh --headless` also builds the host, embeds the camera
in a disposable copy, extracts the ZIP and verifies the nested signatures.
It leaves the installed cameras and the regular app bundle untouched.

For a live check, use the signed build on a Mac and quit OBS.

1. Enable the extension. Open **iPadCast Camera** in a video preview before
   sharing. It should show black. Use the test card to check top bars, bottom
   ramp, moving mark and all four edges at 1920 × 1080 and 30 fps. Some
   calling apps flip self-view. Check a recording or a second participant.
2. Stop the test card. Confirm black output. Mirror a page, start the camera,
   rotate the iPad and leave a static slide up for a minute. Check that the
   image stays upright and complete, with black bars where needed. Resize
   the window, hide the controls, then minimize iPadCast and keep drawing.
   The camera should keep showing the entire updated picture.
3. Open a second camera reader and close the first. Stop and restart sharing,
   disconnect the iPad, reconnect and quit iPadCast with the preview open.
   Each stop should clear the picture. A new mirror must stay private until
   you start sharing again.
4. In the camera-enabled app, run **Voice processing → Check & tune mic** and allow microphone
   access for local recording. Record a short MOV while sharing the test
   card. Check that stopping the camera leaves the recording running and
   that the saved MOV includes the microphone. The extension sends only video.
5. Remove the extension and reopen the camera picker. Check the ordinary
   mirror, audio and Syphon paths separately.
