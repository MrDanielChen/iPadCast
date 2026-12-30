"""Render SwiftUI views on macOS with a synthetic receiver and local markers.

Run python3 Tests/App/review.py on macOS 14+ with Xcode installed.
Only the test windows' own views are rendered, including the unified toolbar.
No screen capture, pairing store, active receiver, application preferences
or real OBS session is used.
"""

import asyncio
from pathlib import Path
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / ".build/interface-review"


async def review():
    # Compile the actual SwiftUI views with the receiver fixture in InterfaceReview.
    # The production app target never links these fixtures.
    config = subprocess.check_output(["bash", "Scripts/build-config.sh"], cwd=ROOT, text=True)
    target, *paths = config.splitlines()
    fixtures = {"Sources/App/App.swift", "Sources/App/Engine.swift", "Sources/App/Pairing.swift"}
    sources = [ROOT / path for path in paths if path not in fixtures]
    voice = ROOT / ".build/voice"
    subprocess.run([ROOT / "Scripts/build-denoiser.sh"], check=True)
    sparkle = ROOT / ".build/sparkle"
    subprocess.run([ROOT / "Scripts/build-sparkle.sh"], check=True)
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
                        "-target", target,
                        "-F", sparkle, "-framework", "Sparkle",
                        "-Xlinker", "-rpath", "-Xlinker", sparkle, "-import-objc-header",
                        voice / "include/rnnoise.h", *sources, voice / "libVoice.a",
                        ROOT / "Tests/Recording/TakeTests.swift", ROOT / "Tests/App/InterfaceReview.swift",
                        "-o", exe], check=True)
        OUTPUT.mkdir(parents=True, exist_ok=True)
        for extra in [[], ["--window"]]:
            proc = await asyncio.create_subprocess_exec(
                exe, tmp, OUTPUT, ROOT / "Resources/Translations.tsv", *extra)
            try:
                status = await asyncio.wait_for(proc.wait(), timeout=30 if extra else 90)
            except asyncio.TimeoutError:
                proc.kill()
                await proc.wait()
                raise
            if status:
                raise RuntimeError(f"Interface review exited with status {status}")
        print(f"Rendered synthetic interface samples in {OUTPUT}")


if __name__ == "__main__":
    asyncio.run(review())
