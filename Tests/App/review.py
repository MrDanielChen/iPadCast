"""Render SwiftUI views on macOS using the OBS test server and a synthetic receiver.

Run python3 Tests/App/review.py on macOS 14+ with Xcode and aiohttp installed.
Only the test windows' own views are rendered, including the unified toolbar.
No screen capture, pairing store, active receiver, application preferences
or real OBS session is used.
"""

import asyncio
from pathlib import Path
import platform
import plistlib
import runpy
import subprocess
import tempfile

from aiohttp import web

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / "Sources"
OUTPUT = ROOT / ".build/interface-review"


async def review():
    # Compile the actual SwiftUI views with the receiver fixture in InterfaceReview.
    # The production app target never links these fixtures.
    sources = [f for f in sorted((SOURCES / "App").glob("*.swift"))
               if f.name not in {"App.swift", "Engine.swift", "Pairing.swift"}]
    for name in ("Audio", "OBS", "Recording", "Camera"):
        sources.extend(sorted((SOURCES / name).glob("*.swift")))
    voice = ROOT / ".build/voice"
    if not (voice / "libVoice.a").exists():
        subprocess.run([ROOT / "Scripts/build-denoiser.sh"], check=True)
    sparkle = ROOT / ".build/sparkle"
    subprocess.run([ROOT / "Scripts/build-sparkle.sh"], check=True)
    mock = runpy.run_path(str(ROOT / "Tests/OBS/test.py"))["Mock"]()
    with tempfile.TemporaryDirectory() as tmp:
        # Launching a bare command line executable doesn't reliably create a
        # SwiftUI Window scene. Give the fixture its own temporary app bundle.
        contents = Path(tmp) / "Review.app/Contents"
        exe = contents / "MacOS/Review"
        exe.parent.mkdir(parents=True)
        (contents / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "dev.ipadcast.InterfaceReview",
            "CFBundleExecutable": exe.name,
            "CFBundlePackageType": "APPL",
            "CFBundleName": "Review",
            "CFBundleVersion": "1",
            "NSPrincipalClass": "NSApplication",
        }))
        subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-D", "INTERFACE_REVIEW", "-D", "CAPTURE_TEST",
                        "-target", f"{platform.machine()}-apple-macos14.0", "-framework", "AVKit",
                        "-F", sparkle, "-framework", "Sparkle",
                        "-Xlinker", "-rpath", "-Xlinker", sparkle, "-import-objc-header",
                        voice / "include/rnnoise.h", *sources, voice / "libVoice.a",
                        ROOT / "Tests/Recording/TakeTests.swift", ROOT / "Tests/App/InterfaceReview.swift",
                        "-o", exe], check=True)
        app = web.Application()
        app.router.add_get("/", mock.handle)
        runner = web.AppRunner(app)
        await runner.setup()
        try:
            await web.TCPSite(runner, "127.0.0.1", 0).start()
            OUTPUT.mkdir(parents=True, exist_ok=True)
            for extra in [[], ["--window"]]:
                proc = await asyncio.create_subprocess_exec(
                    exe, tmp, str(runner.addresses[0][1]), OUTPUT, ROOT / "Resources/Translations.tsv", *extra)
                try:
                    status = await asyncio.wait_for(proc.wait(), timeout=30 if extra else 90)
                except asyncio.TimeoutError:
                    proc.kill()
                    await proc.wait()
                    raise
                if status:
                    raise RuntimeError(f"Interface review exited with status {status}")
            print(f"Rendered synthetic interface samples in {OUTPUT}")
        finally:
            await runner.cleanup()


if __name__ == "__main__":
    asyncio.run(review())
