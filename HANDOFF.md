# iPadCast handoff

## Release 0.2.14 (build 31) · Update summaries and launch preference (#7)

- Keep launch checks in the shared UpdateChecker. Settings stages the switch until Apply. With it off, relaunch must make no update request, and the menu must still check manually. Sparkle only starts after Update & Restart.
- For each language, put the change summary in the first paragraph or list after its Markdown heading. Download links and build details can precede the headings. When anonymous API requests are limited, Settings extracts plain text from the matching GitHub tag page. If GitHub changes the markup, check the release link and update the fallback fixture. Notes never select a package or invalidate a prepared ZIP.
- On 2027-01-02, tested tag pages 0.2.11–0.2.13 and timed 300 warm checks per version with the same in-memory trilingual response on Apple silicon. Median processing rose from 0.010 to 0.013 ms when current and 0.012 to 0.015 ms with an update. Both paths used one request per check. This excludes network time.

## Release 0.2.13 (build 30) · Pause timing on busy writers

- Actions run 52589798683 recorded 1.102 s before a pause requested after 700 ms of input. TakeSession used the time the writer handled the request. Sample the press before dispatch, keep a pending timer from writing past it, and allow 60 ms for input callbacks after the queue accepts the cut. Resume still anchors to live input.
- On 2026-12-30, delaying the first portrait conversion by 730 ms reproduced a cut at 1.108 s for a request at 0.701 s. The fix cut at 0.703 s for a request at 0.703 s and saved a 1.412 s MOV. TakeTests.delayedControls holds a writer callback across Pause and Stop for 400 ms each and checks the saved sample count against the marker clock.
- For the synthetic MOV, send both 700 ms segments as soon as the input tap is live. Waiting for `.started` prepended encoder startup as silence. On 2026-12-30, adding 420 ms between `startTimeline()` and opening the writer gave 2.014 s with the old fixture and 1.417 s after correcting the input timing. Keep the 1.4 ± 0.3 s duration and decoded tone checks. WAV starts after the file opens.

## Release 0.2.12 (build 29)

- In a normal window, ⇧⌘R alternates between the left rail and the expanded tools. The rail’s red circle starts a take directly with the selected sources, even before the first visit to Recording defaults. The red square saves and shows the file. Test the next few transitions in a real window after saving. A detached view can animate correctly when the app window jumps. Keep the rail and picture on one local animation and preserve Reduce Motion.
- Use one native Settings scene. The sidebar level preference is independent of receiver options so applying it cannot restart the stream. Test Off, Only while recording and Always (default) with the same signal. Hidden meters must stop polling. Use a separate monitor counter for each test window.
- Encoder warm-up enables buffering before the first frame. If startup fails, always release that queue even when the recording clock never started. After a failed start, mirroring twelve test frames must leave zero pending for the recorder. Keep the latest frame available for preview.
- The 250 ms iPad audio adjustment is specific to USB AAC-ELD. Compare a flash and short tone on the target device before a long recording. Check both modes, joins and markers across pauses. Verify original and editing-copy tracks separately. Synthetic checks cannot establish hardware sync or editor compatibility.
- For a local 0.2.12 test build, use the release ZIP to move to build 29. The update checker compares the short version. Keep release files and local QA material separate.

## Playback, capture and inspector checks for 0.2.12 (build 28)

- Enter and exit full screen with Stream Details focused in the narrowest test-card window. Test the green button, the menu command and AX separately, including a background window.
- Use arrows, type-to-select, Return and Escape in both input menus with keyboard navigation off. Check the active row and the trigger after dismissal. Repeat in a long list with disabled devices.
- With transparency enabled, compare docked and floating panels in light and dark rooms. Check the one-pixel inner seam, moving outer rim, scroll clearance, switch motion and collapsed effects after calibration. Finish setup at widths 480 and 910 pt with a picture and on the welcome screen.
- Record two sources across pauses. Compare early markers, sustained tones, speech, silent joins, originals and the normalized mix. Inspect the recording diagnostic log for timer delay, rejected video appends and dropped source frames under load.
- Check actual Resolve timelines for both the original three-track MOV and the optional two-track editing copy. Keep synthetic and physical-device evidence separate.

## Recording controls and pause joins for 0.2.12 (build 27)

Check the right column with an ordinary save and with a silent input at
328 and 354 pt. Compare the title chevron, gear, disclosure and CSV button.
Toggle sources quickly with split tracks expanded. Verify the scroller
clears switches, the mic comparison is visible after tuning and Escape
returns to the input picker. With VoiceOver, count the available pause
and marker controls after folding. Verify the mirror stays live.

Record continuous tones through several pauses. Check the isolated tracks,
the stereo mix and the dry WAVs separately. Import into a fresh timeline
and check that only the desired tracks play before exporting. Check sync
with real iPad and microphone input as well as the synthetic fixtures.

## Recording defaults and voice modes for 0.2.12 (build 26)

On first use, test both the toolbar and ⇧⌘R. Verify that the first click
opens defaults without recording. Camera and speaker symbols sit in their
switches. Split tracks and the MOV track order live in Recording options.
Save a valid setup, relaunch and confirm the normal recording view stays
compact. Verify the gear and Settings open the same defaults editor.
Check unplugged inputs and the separate MOV and WAV audio preferences.
Compare one short mic check in both modes. High Fidelity only changes
gain. Inspect the source tracks separately from the normalized mix.

## Simplified recording tools for 0.2.12 (build 25)

Verify the desktop shows through the recording sidebar on a Mac. Place
a window behind the app and move it. The mirror should remain opaque,
including when recording, folding or resizing. Check Reduce Transparency,
Increase Contrast and VoiceOver names. Verify that the video switch changes
MOV to WAV and that toggling either source keeps the remembered split
track preference. Compare the three microphone setup columns, saved
warnings, keyboard markers and the manual CSV timer. In OBS add a Syphon
Client and record there. The production app excludes the OBS controller.

## Liquid Glass candidate for 0.2.12 (build 24)

Compare light and dark mode at 480 × 390. Check the rail, mode selector,
recording controls, source popovers, Settings and camera/microphone sheets.
Move the pointer along the inspector edge, then repeat with Reduce Motion.
With Reduce Transparency enabled, expect an opaque neutral backing.
The actual mirrored frame and recordings must stay free of effects.

Test long names, unplugged devices, OBS source exclusions and keyboard
navigation. Check arrow keys, type-to-find, Return, Escape and click-away.
Verify that changing resolution and frame rate does not commit Settings
until Apply. Confirm the recording transport with both mouse and keyboard.
The red square saves the take. Check the filename, track summary and
warnings in the inspector, then open the file in an editor to solo each
track. For a recovered split take, check both filenames.

## Frosted recording tools and MOV tracks candidate for 0.2.12 (build 23)

Run the interface review on macOS 15 and 26. It opens a muted, synthetic
MOV in the playback view. Check the keyboard ring on the folded chevron
at 480 × 390. Inspect the glass edge, selection and waterline in both
appearances, with Reduce Motion and then Reduce Transparency. Check the
adjacent picture for any tint. Confirm the native menus still work.

Record with both inputs and Separate MOV tracks on. Test playback from
the saved file and import into an editor. Solo track 2 (mono voice) and
track 3 (stereo iPad) on both sides of a pause. Only the mix should play
by default. Check the original WAV option independently.

## Recording controls candidate for 0.2.12 (build 22)

Use system menus and disclosure controls throughout. Device, connection
and language pickers use the macOS menu style. The quality menu groups
its two pickers inline. Verify the native keyboard behavior, checkmarks,
label truncation, VoiceOver names and the expanded OBS offset fields.

The expanded panel uses 328–368 pt with a single mode picker. Verify
the toolbar Record action with live video, a missing input, both sources
off, a paused mirror and OBS. With the panel hidden or folded, Stop and
save should reveal the saved file. Check playback, Finder and silent-file
warnings. The Audio only… shortcut opens settings without starting a take.

Run `python3 Tests/App/review.py` to capture the synthetic interface.
The local take fixtures are only compiled with INTERFACE_REVIEW.

## Recording sidebar candidate for 0.2.12 (build 21)

Use ⇧⌘R to show or hide both sizes. Fold with the arrow, then select a
mode to expand without starting a take. During capture, test Pause,
Resume and all three markers. Confirm the count against the CSV and
the latest marker tooltip. The blue edge reflects the loudest available
input on the inspector scale. It stays still with Reduce Motion.

Run the interface review on the Mac. Check 480 × 390, all three
languages, a live USB mirror, fullscreen and a timer disconnected from
OBS. Confirm a folded panel does not intercept clicks on the picture or
lose an uncommitted sync offset. Verify the app with the Mac's actual
display, mic and Metal device before promoting this build.

## Recording recovery in 0.2.11 (build 20)

The generic error in #4 does not identify the cause. An out-of-order
test frame reproduces an AVFoundation -11800 failure. A failed writer
cannot finish normally. Check the actual fragment tracks before offering
the first file, continue in a new file once, and backfill up to six
seconds of mixed PCM. Never replay raw WAV writes, counters or meters.
The image can freeze at the join. Skip whole-take normalization after a
split. Storage, permission and input failures must still stop the take.

TakeTests exercises a real writer failure and a blocked audio input.
Decode both parts and compare the PCM with the original mic track when
changing timing. Keep fault injection behind CAPTURE_TEST. The local log
keeps the last 20 incident events. Only export known fields and numeric
codes. Never include NSError descriptions, arbitrary domains or userInfo.

The inspector and compact status share one dot and elapsed time. A
paused take has a pause glyph. Keep estimated OBS time and timer-only
mode distinct from active capture. Test all three languages in both sizes.

## Sparkle updates in 0.2.10 (build 19)

A running 0.2.9 can only prepare the verified ZIP in Finder. Replace it
once to bootstrap Sparkle. After that, standard builds discover the stable
release as before and start Sparkle only for an explicit Update & Restart.
Keep the versioned ZIP URL, signed appcast item and bundle build in sync.
GitHub's latest redirect can move after discovery, so reject a different
offer and recheck. Embedded camera builds still use their own ZIP.

The Sparkle ready callback must cancel with .skip if a session began
during download. Dismissing at that point can leave an install pending
on quit. The logged-in Mac test in Scripts/test-sparkle.sh exercises this,
a real process restart, one-use settings restoration and altered artifacts
without a production signing key. Keep ad hoc signing and Apple approval
limitations in release notes.

Run Scripts/package.sh, Scripts/package-virtual-camera.sh and then
Scripts/sign-release.sh. Sign the final ZIP and appcast with the same
release Keychain account. Keep private material out of Git and CI.
Upload the ZIP, camera DMG, appcast.xml and SHA256SUMS together as
Latest. A replacement ZIP breaks the signed feed. Never publish a PKG.

## Finder updates in 0.2.9 (build 18)

The 0.2.8 download matched GitHub's SHA-256, but macOS rejected the
unsigned installer. The synchronous installer open left the Settings window
unresponsive until the system alert closed. Standard builds now accept
only the verified ZIP. Never attach a PKG or include a PKG row in the
public checksum file. Older 0.2.5–0.2.8 clients would offer it immediately.
Recheck to drop a cached offer. The first migration uses the release page.

The user initiates preparation. Keep extraction off the UI thread, retain
quarantine, verify the app and select it in Finder. The user finishes any
recording and replaces the app. There is no automatic quit or launch.
Neither SHA-256 nor the ad hoc signature gives the app Apple notarization.
An embedded camera still needs its dedicated archive.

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
- `LC_ERROR` makes the app restart the receiver and drop the iPad. Hold a
  Bonjour failure until mirroring stops. Don't register again mid-session.
  The RTSP thread reads the same TXT records without a lock.
- UxPlay 026f9ba stores a device key even if the client skipped the proof of
  the code. Keep the `proven` check in the patch until upstream has its own.
  Run `Tests/Receiver/PairingCodes.c` after every dependency upgrade.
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

The 68-second film in each README has a localized poster that links to the
4K file. The 4K files belong to release v0.2.13. Use versioned links because
later releases may only include the installers. `Docs/Film` holds the source.
To embed a player instead, upload the 1080p file as a GitHub attachment and
replace the poster with its URL. Keep the URL on a separate line with blank
lines around it. Check the public links and compare all three asset digests
after changes. The earlier 48-second OBS demo stays in release v0.2.2.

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
silicon with read-only repository access. Verify the workflow commit and
artifact digest. The two video tests require a Mac with Metal and a
graphical session, so run them on hardware.

Run `Scripts/test.sh` and `Scripts/package.sh`. The packaging test runs the
updater on the real ZIP, including rejection of tampering and symlinks.
Do not rebuild the voice library while compiling the interface review.
For the optional DMG, pass the absolute directory containing the verified
ZIP and SHA256SUMS to `Scripts/package-virtual-camera.sh`. The script
checks the helper and license against pinned hashes and regenerates the
manifest. Publish the ZIP, optional DMG and final SHA256SUMS with their
original filenames under a stable numeric tag. Increment both version
and build. Keep the first-open guidance in all three languages.

Test the new checker and older releases against both GitHub metadata
and the public latest redirect plus checksum manifest. Download every
public asset without credentials and compare with the staged files.
Verify both app copies with `codesign --verify --deep --strict`.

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
