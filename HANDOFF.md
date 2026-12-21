# iPadCast handoff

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

## Packaging a release

The README download link expects `iPadCast-macOS-arm64.zip` on the latest
GitHub release. Build the tagged source in a clean directory. The linker
leaves local paths in debug symbols, so run `xcrun strip -S` on the staged
`Contents/MacOS/iPadCast` before signing the app again. Use
`ditto -c -k --keepParent --norsrc` to preserve Syphon's symlinks.
Download the published ZIP without credentials, compare its SHA-256 with
the upload and run `codesign --verify --deep --strict` on the extracted app.
The v0.1.0 ad hoc signature passes that check but fails Gatekeeper assessment.
Keep the first-open guidance until a Developer ID build is notarized.

## Next live check

Use a moving pen and a static page, rotate the iPad and switch apps.
Start an OBS test recording with a microphone and routed iPad audio.
Measure tap alignment before and after an hour. Check the actual file for
the four borders, chapters and any gaps around a cable pull. Capture CPU,
GPU, memory and drop counts under the same workload on each receiver.
