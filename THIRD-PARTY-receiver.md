# iPadCast receiver

The app builds its receiver from pinned source archives. The script verifies
each SHA-256 digest before extraction. All downloads, logs, and object files
stay under `.build/receiver`. No standalone UxPlay installation or GStreamer
runtime is needed.

| Source | Components | License files in the build |
| --- | --- | --- |
| [UxPlay 026f9ba](https://github.com/FDH2/UxPlay/tree/026f9ba0a59d41002958e32f594c50d4be12c687) | AirPlay mirroring library and bundled dependencies | `UxPlay-GPL-3.0.txt`, `playfair-GPL-3.0.md`, `llhttp-MIT.txt`, `csrp-MIT.txt` |
| [OpenSSL 3.5.10](https://github.com/openssl/openssl/tree/openssl-3.5.10) | libcrypto | `OpenSSL-Apache-2.0.txt` |
| [libplist 2.8.1](https://github.com/libimobiledevice/libplist/tree/2.8.1) | Binary plist handling, libcnary and jsmn | `libplist-LGPL-2.1.txt`, `libplist-authors.txt`, `jsmn-MIT.txt` |

The upstream license texts are collected in `.build/receiver/licenses`.
The source archive URLs, checksums and compile options are in
[build-receiver.sh](Scripts/build-receiver.sh). The script builds the
libraries for the host architecture using the macOS Command Line Tools.
The compiled static archive is `.build/libReceiver.a`. For a clean rebuild,
move the project's `.build/receiver` directory aside and rerun the script.

## Interface selection

[interface.patch](Sources/Receiver/interface.patch) changes UxPlay's network
bindings, Bonjour callbacks and worker cleanup. USB binds only the selected
iPad link-local IPv6 address. Wi-Fi discovery needs a usable IPv4 lease.
The receiver binds IPv4 to that adapter and also opens an IPv6 listener on
the same port. Wi-Fi IPv6 uses a wildcard bind with destination checks on
accepted TCP connections for the chosen adapter or Apple wireless direct
link. Link-local peer checks require a matching interface scope. The app
requests separate Bonjour registrations for those wireless interfaces.
The main AirPlay callback reports the actual name, including any suffix.

The patch also limits the UxPlay audio retransmission wait by the span of
later RTP timestamps and the packet count. [Audio timing](AUDIO.md)
describes the limits and playback behavior.

A route change stops and joins the previous workers, then starts the new
receiver. The control service first tries its previous port. Existing TCP
streams end if the physical interface disappears. The iPad may need to
select the destination again.

Media streams don't use Bonjour. If its registration fails while an iPad is
mirroring, the session continues. The receiver restarts and registers again
after the iPad stops mirroring.

The app uses the upstream PIN pairing flow and stores the receiver ID, key
file and registered client public identifiers under
`~/Library/Application Support/iPadCast/Pairing/`. The directory has mode
0700 and the files have mode 0600.

The patch also changes the PIN flow. Upstream accepted a device key without
checking the code first, and two malformed requests could stop the process.
A code now works only while the Mac shows it, for 90 seconds. After three
wrong codes the receiver refuses to show another for 8 seconds. Each further
wrong code doubles that, up to an hour. A correct code or quitting the app
clears the count. Registered devices don't need a code and are not affected.
Never add the pairing directory or network traces to source control.

## Verification

Run `Tests/Receiver/run.sh` for audio loss and resend tests, loopback TCP and UDP checks, simulated
DNS-SD registration, failure and cleanup, and RTSP checks of display parameters,
codec advertisement, and PIN delivery. A test client pairs over loopback and
checks code order, expiry and waits. It binds both address families
and sends RTSP requests over IPv4 loopback. Set
`IPADCAST_TEST_LINK_LOCAL=1` to exercise RTSP over IPv6 link-local loopback
too. Network filters may require permission for that self-connection.
The DNS-SD stub makes no announcements.

Run `.build/CheckBinding wifi <interface>` or
`.build/CheckBinding usb <interface>` after the test to check a particular
adapter. Each command opens ephemeral TCP and UDP sockets, verifies the
selected interface index and local address, and closes them without sending
traffic. Use the interface names identified on the test Mac.

The tests do not exercise iPad discovery, paired media delivery, or playback.
The resolution, frame rate, and HEVC setting describe the capabilities offered
to the sender. The iPad chooses the stream it delivers.
