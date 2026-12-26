# iPadCast handoff

## Simplified Mac interface in 0.2.8 (build 17)

This release promotes the interface tested in local build 16 on top of v0.2.7.
Keep the mirror surface and the single inspector mounted while opening and
closing it. Creating the inspector on each open and running microphone and
disk discovery synchronously delayed the first visible change. The hidden
inspector must ignore input, keyboard shortcuts and accessibility navigation.
Only refresh on display, explicit rescan or hardware changes while visible.
Discard stale results after a newer request or a folder change.

A 200 ms easing curve finished sooner and used less CPU than a spring with
a long settling tail. Keep the transition tied to inspector visibility so
meter and timer updates do not retrigger it. Respect Reduce Motion. In a
1060 × 640 synthetic window at 60 Hz with fixture microphone discovery, two
runs of seven warm opens per build gave median first width changes around
117 ms on build 15 and 38 ms on build 16. The callback gaps measure the
test window on this Mac. They do not establish frame rates with live input.

Run the interface review after changing these controls. It checks hidden
device discovery, reversing a transition without replacing the video surface,
compact pairing and three languages including an isolated camera panel.
Test Esc, keyboard focus, icon names and the glass panel in the running app.
The extra disclosure inside the Stream Details popover failed to expand in
repeated accessibility checks. Show available readings in the popover itself.
Selecting Audio only changes mode. Starting a recording, tuning a microphone
and sending camera video each require a separate action.

## VirtualCamera4Mac in 0.2.7

The standard PKG and ZIP support an independently installed VirtualCamera4Mac.
The optional iPadCast-VirtualCamera-macOS-arm64.dmg pairs the same ZIP content
with the unmodified helper. Installation and approval are per Mac. Do not
mark this host as having the embedded extension in the updater.

With recent codesign, requesting entitlements without --xml can produce a
human-readable dictionary. Validate both exported plists before testing for
the absence of microphone access on the embedded extension.

On macOS 26.6.2, launching the menu bar helper alone did not register a device.
Select Install / Activate in VirtualCamera4Mac and approve it in Camera Extensions.
An already-running iPadCast may retain the pre-approval device list even after
Check Again. Launch it after approval or quit and reopen it. No Mac reboot was
needed in this test. The external provider owns its activation and removal.
The ordinary host checks only the expected UID and name. Keep these separate
from the embedded camera capability used by the signed variant and updater.

With 0.2.6 build 14, a Core Media I/O reader saw all 209 moving test-card frames in 7 seconds
at 1920 × 1080 and 30.00 fps. Ending the source switched to standby bands.
A second run with AVFoundation captured 1,258 frames in 42 seconds, including
301 card frames between two standby intervals. No non-increasing timestamps.
The source was a synthetic 4K30 card. No real call or physical iPad test.
The external device accepts other local producers. Verify the preview before use.

## What was checked

On an Apple silicon Mac with a physical iPad, USB mirroring reached
2560 × 1440 HEVC. After the cable was pulled the Mac changed listeners,
and the iPad resumed over IPv6 Wi-Fi after two taps. Both directions
reused the saved pairing. Automatic sender resumption remains open.

In a live Goodnotes comparison the 2560 × 1440 external page reached
Syphon with the editing tools excluded. Matching the Display P3 reference
to sRGB gave matching solid title and background colors. Thin blue strokes
lost saturation. Do not apply a global tint to compensate for edge loss.

A live Photos check used the generated sRGB PNG at 2560 × 1440. The median
RGB of each 20 × 20 patch center was compared with its reference in Lab
using CIEDE2000. Across 48 patches the mean was 0.08 and the maximum was
0.71. The 24 neutral medians matched exactly. A three-pixel blue line
retained the source color at its center. One- and two-pixel lines did not.
These measurements cover this digital feed. Display calibration and
encoded recordings require separate measurements.

The OBS 33.0.3 OpenGL probe matched all 2,073,600 synthetic BGRA pixels,
including the 5,996 perimeter pixels. The Metal probe returned a zero-sized
source on this host. The WebSocket tests use a simulated server. Live
recording, microphone routing and sync within one frame, a one-hour
soak, sustained 4K output and an AirServer performance comparison
remain open. A short video benchmark measures decode through Syphon
publication only. Run it again on the target machine before a long take.

## Window and controls in 0.2

- A binary linked with the 15.5 SDK kept the tighter legacy corners on
  macOS 26. Rebuilding with the 26.5 SDK and a standard unified toolbar
  restored the larger system window curvature. Check the binary with
  `xcrun vtool -show-build`. Avoid hard-coding a window mask. See
  [Apple’s AppKit guidance](https://developer.apple.com/videos/play/wwdc2025/310/).
- Grouped forms introduced redundant borders inside the glass. Keep one
  inspector with 12 pt insets and a concentric clip and material. Check
  both appearances, the keyboard focus ring and VoiceOver checkbox roles.
  Test opening the panel twice and toggling presentation mode. Neither
  should clear pending sync edits. Avoid applying glass to the mirror.
- Short local comparison with optimized builds and the same synthetic
  1440p30 test card, inspector closed, receiver discovery disabled.
  Median process CPU and RSS across 15 samples went from 8.6% of one core
  and 141.3 MiB to 9.8% and 149.5 MiB. These figures include the visible
  window. They do not measure the cost of a live iPad or a long recording.

## Reviewing the macOS interface

Use Apple's [macOS design guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos),
[Settings](https://developer.apple.com/design/human-interface-guidelines/settings)
and [accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility).
Keep the receiver and update preferences in the system Settings scene.
The mirror has a single recording inspector. Audio sync, file results and
stop confirmation stay inline. Microphone and virtual camera setup use
separate sheets.

Run `python3 Tests/App/review.py` on a Mac with Xcode and aiohttp to render
the actual views with a synthetic receiver and the loopback OBS fixture.
The images go in `.build/interface-review/`. They cover the unified toolbar,
pairing in a narrow window, content layout and localized labels. The test
captures the fixture's own views and doesn't display live video.
Keep the generated images out of the app, release packages and source tree.

On a Mac, also check the following interactions.

- Open Settings with **⌘,** while the mirror is pinned. Change only the
  language, cancel a receiver change and check the restart warning.
- Resize the mirror through the inspector transition. Press **⌘I** from
  presentation mode. Check keyboard navigation, VoiceOver, Reduce Motion,
  Reduce Transparency and Increase Contrast in light and dark appearances.
- Scroll with the timer running. Pause, cancel a stop, copy a marker and
  check both independent sync fields after hiding and reopening the tools.
  The mock server covers data flow. Use a disposable OBS scene for live tests.

## Full-screen regression in 0.2.1

The unified toolbar obscured the top 52 points (104 pixels on a 2× 4K
display) even though the mirror already filled the window. Hiding the
controls after entry left the toolbar background in place. On macOS 15
and later, set the [full-screen toolbar policy](https://developer.apple.com/documentation/swiftui/view/windowtoolbarfullscreenvisibility(_:))
to `.onHover` before entry. Match notifications to the mirror's host window.
The main window can change during a Spaces transition. Preserve the
previous control state on exit. Do not offset, crop or scale the stream.

Run the app with `--idle --test-card -height 1440`. Enter full screen on
a 16:9 display with the pointer away from the menu bar. Capture only
the test window and run `swift Tests/App/FullScreenCheck.swift shot.png`.
The chart has a thin white outline by design. The check samples the colour
bars inside it and the four edges. A raw Syphon capture misses this bug.
Show and hide the controls, repeat with the recording panel open and
verify the original state on exit. Keep test images outside the repository.

## Implementation notes

- The USB link is an IPv6 network interface. Do not hard-code a BSD
  name. Inspect the USB device ancestor and exclude the auxiliary
  DIRECTLINK interface. A new adapter can take a moment to stabilize.
- The first Wi-Fi implementation accepted only IPv4. The iPad's retry
  never reached it. A dual-stack listener accepted the same iPad on IPv6.
  Preserve the receiver identity and try the previous port on rebind.
  Keep a live Wi-Fi session when a cable is reattached.
- The original receiver dependency failed after PIN entry on this iPad.
  The pinned UxPlay revision completed pairing. Persist the receiver ID,
  upstream key file and client registrations together. Bonjour can add
  a suffix on name conflicts. Display the registered name.
- The mirror worker discarded the accepted descriptor on clean EOF.
  Close it before returning to accept. The regression test failed on the
  first disconnect before the fix and passed 20 cycles afterward. Stop
  and join workers before freeing callback state. Recheck the patch
  against the extracted sources on dependency upgrades.
- The SwiftUI preview and Syphon use the decoded buffer. Keep the Syphon
  server alive on reset and clear the previous image. Test the OBS row
  order and all four corners after rendering changes.
- Set `IPADCAST_TRACE=1` for fixed receiver stage labels on standard error.
  Never log codes, protocol payloads or device identity files. Keep
  user media, marker CSVs and local pairing data outside the repository.

## README images and translations

The three READMEs link to each other. Keep the download target, pairing
instructions and Wi-Fi reconnection caveat in sync. The banner and Victoria
Harbour poster are generated illustrations. The lesson screenshots use
the 0.2 window and a local H.264 fixture through VideoToolbox and Syphon.
The fixture supplies sample connection data and marker times. The local
timer wrote the CSV without a running OBS session. Capture only the
fixture window and check all three languages. Avoid live desktop captures
that can include a receiver name, pairing code or private teaching material.

The 48-second demo in each README uses a localized GitHub video attachment.
Keep the attachment URL on a separate line with blank lines around it so
GitHub embeds the player. The 4K originals belong to release v0.2.2. Use
versioned links because later releases may only include the installers.
Check the public players and compare all three asset digests after changes.

## Hong Kong localization

Keep UI copy in the zh-HK column and the network prompt in zh-HK.lproj.
The installer uses zh-Hant.lproj for the Traditional Chinese script.
Use 錄影 for recording. The standalone timer only stores markers and
disabling microphone checks has no effect on the OBS mute state. Preserve
the English keys, numeric placeholders, CSV values and OBS chapter names.
Refresh the Hong Kong lesson screenshot when visible labels change.

## Packaging a release

The **Verify macOS packages** workflow runs on pushes to `release/**`
and by manual dispatch. It runs `Scripts/test.sh --headless` on Apple
silicon and uploads a PKG, ZIP and SHA256SUMS from the same build. It
has read-only repository access. Check the workflow commit against the
release commit before publishing. The two video tests require a Mac with
Metal and a graphical session, so run them on hardware.

Run `Scripts/test.sh` from a clean checkout, then `Scripts/package.sh`.
For the optional image, run `Scripts/package-virtual-camera.sh` on a Mac.
Pass the absolute directory containing the verified workflow assets to
reuse the CI build. The script checks the helper and its license against
pinned hashes, verifies both apps and updates SHA256SUMS for all three
downloads. Publish that manifest together with the DMG, PKG and ZIP.
The three READMEs use the stable asset names generated under
`.build/releases/<version>/`. Attach the PKG, ZIP and the
generated SHA256SUMS file to every stable release. Keep the asset names
unchanged and publish a numeric version tag such as v0.2.5. The updater
checks the latest stable release via the GitHub API. If that fails, it
checks the public latest redirect and the version-specific SHA256SUMS.
Downloads require the GitHub asset digest or that manifest. macOS
quarantine stays enabled. Before publishing, test an older version and
the new release against the same response. After publishing, verify that
the public API and release page both report the new stable version.
The packaging script strips local debug paths, signs the staged app ad hoc
and packages the same app twice. The PKG itself is unsigned. Neither
download is notarized. Retain the first-open guidance. Validate the PKG
with `installer -showChoicesXML -pkg "$pkg" -target /` and inspect its
Distribution and PackageInfo with `pkgutil --expand-full`. Never enable
relocation. A previously opened copy outside Applications could otherwise
be updated instead. Increment the bundle build and release version together.

Download both public assets without credentials and compare the SHA-256
digests with the staged files. Check both extracted copies with
`codesign --verify --deep --strict`. A valid ad hoc signature still fails
Gatekeeper assessment.

When comparing the staged bundle with the extracted ZIP, compare each
symlink target without following it. Recursive diff can report a directory
loop for Syphon’s Versions/Current even when the links are intact.
Check the packaged app with `--idle --test-card` and confirm that it
loads Syphon from its own Frameworks directory.

## In-app recorder

The default recording inspector uses LocalRecorder and TakeSession. It receives full decoded video and stereo PCM before monitor mute. The mix, optional original WAVs and CSV use one recording timeline. The native tests exercise the writer, reader and effects with generated signals. Physical microphone routing, permissions, real iPad sync, sustained 4K capture and listening tests still need hardware. For a quick check use **Audio recording…** without connecting an iPad. See [Recording inside iPadCast](AUDIO.md).

## Optional OBS recording controls

The OBS controller uses the selected macOS Audio Input Capture source for
device and filter writes. Keep the three managed filter names stable across
languages. Level checks use WebSocket events. File checks run only on the
local file the user selects. See [OBS setup](OBS.md) and [audio timing](AUDIO.md).

Linux checks for these changes used Swift 6.2.3 in Swift 5 mode. Meter,
profile, microphone, file statistics and queue simulations ran directly.
The loopback OBS test used OpenCombine and a test-only WebSocket transport
adapter. The real filter probe used libobs 30.2.3 and also ran with the
EQ, compressor and RNNoise sources from OBS 33.0.3. One separate 48 kHz
synthetic speech fixture with fan noise and hum measured −40.05 dBFS
background RMS before processing and −73.74 dBFS with the RNNoise speech
preset. Its processed speech peak was −6.67 dBFS. These measurements apply
to that fixture. Real rooms, voices and devices will differ.

The headless Apple silicon build exercised the AVFoundation reader on a
generated WAV file and the Swift OBS client against a loopback server.
The interface review rendered the mic setup views in all three languages.
Live sheet interaction, device switching and end-to-end capture still
need a Mac with OBS. Run `Scripts/test.sh` with OBS and FFmpeg installed.
Use a temporary OBS scene collection and an isolated mic source. Compare
**Speech Preset** and **Bypass Effects**, switch devices, and check both
the mixer and saved channels. Temporarily deselect all recording tracks
fed by one source to verify that the warning appears. Check the narrow
recording tools and microphone sheet in all three languages.

## Next live check

Use a moving pen and a static page, rotate the iPad and switch apps.
Start an OBS test recording with a microphone and routed iPad audio.
Measure tap alignment before and after an hour. Check the actual file for
the four borders, chapters and any gaps around a cable pull. Capture CPU,
GPU, memory and drop counts under the same workload on each receiver.

## Local interface integration on 2026-12-26

The interface branch at d46dd3d predates the v0.2.5 recording and updater
work. This local 0.2.5 build 10 combines it with 296a783. Preserve the shared
RecordingFeed, LocalRecorder, installer verification and recording guards
in both the mirror and the SwiftUI Settings scene. The recording inspector
opens on iPad video and also offers Audio only and OBS & Timer. The display
name and build number identify a local build, not a new public version.

Run Scripts/test.sh and python3 Tests/App/review.py with a current SDK.
The latter includes simulated updater states and a separate preferences
suite. AppKit cacheDisplay can return a false-color rectangle for live glass
on macOS 26. Check the inspector in the running app. On this Mac the native
panel and keyboard focus rendered correctly. The test suite passed, including
synthetic recordings and the OBS plugin probe. Live inputs remain untested.

## Speech hiss in local build 11

The original dry mix restored hiss under speech even with quiet pauses.
VoiceNoise now masks stationary noise before both sides of the RNNoise
blend. Keep the 20 ms lookahead inside the existing 200 ms write queue.
Tune saves only noise power by frequency. Changing the selected mic clears
it. Older settings learn from quiet frames until the next mic check.
Scripts/test.sh covers voiced noise, consonants, first word, bypass,
persistence, raw tracks and sample parity between calibration and recording.
The full suite passed on macOS 26. Compare matched speech in addition to
the room reading. The system playback test excludes live capture.

## Natural speech and final mix levels in local build 12

The earlier Speech preset boosted presence and highs, cut bass and reacted
too quickly to peaks. Use the smaller presence lift, mild bass shelf and
soft-knee compressor. Keep build 11's room spectrum and denoiser. The gain
slider controls headroom before mixing. Check the sound at matched levels.

A mic check cannot predict the integrated level of a whole take. With
Normalize mix enabled, TakeSession meters the stereo sum across pauses
and MixLoudness targets −16 LUFS with a −1 dBTP ceiling. The 8× detector
and the measured 24-bit copy leave a small peak margin. Tune applies the
same treatment to its dual-mono preview before matching playback levels.
The app preserves the separate WAVs and only changes validated PCM ranges
in the temporary copy. Low disk space or an unsupported audio layout leaves
the original mix in place with a warning. A job needs room for the copy.
Short clips with no complete 400 ms block and levels at or below −50 LUFS
are protected from automatic boosts. Full mix and input peaks refer to
different stages.

Scripts/test.sh includes WAV and MOV normalization, short tails, silence,
intersample peaks, failed validation, manual levels, mic switches and pause.
Give fixtures with separate tracks distinct stems even across extensions
to avoid triggering the original-file overwrite protection. Compare with
FFmpeg ebur128 at 48 kHz and check video packet hashes and timestamps.
A 210 s synthetic stereo take added about 0.10 percentage point of one
CPU core for live metering and 0.32 s of final processing on this test Mac.
Long lessons, live mic capture and live iPad sync still need device tests.
