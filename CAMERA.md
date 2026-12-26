# Use the mirror as a Mac camera

**iPadCast Camera** sends the iPad picture to apps with a camera picker.
You can use it with OBS closed or uninstalled. It requires the separate
Apple-signed build described below. The regular ad hoc PKG and ZIP support
mirroring, recording and Syphon output. They omit the camera extension.

## Start a call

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

## Build the camera edition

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
over a camera-enabled copy removes the host's camera controls. The camera
edition offers a direct update only when a matching camera ZIP is available.

See [Apple’s camera extension guide](https://developer.apple.com/documentation/coremediaio/creating-a-camera-extension-with-core-media-i-o)
for the capabilities and approval flow.

## Verify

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
4. In the camera-enabled app, run **Check & tune mic** and allow microphone
   access for local recording. Record a short MOV while sharing the test
   card. Check that stopping the camera leaves the recording running and
   that the saved MOV includes the microphone. The extension sends only video.
5. Remove the extension and reopen the camera picker. Check the ordinary
   mirror, audio and Syphon paths separately.
