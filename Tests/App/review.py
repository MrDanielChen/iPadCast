"""Render SwiftUI views on macOS using the OBS test server and a synthetic receiver.

Run python3 Tests/App/review.py on macOS 14+ with Xcode and aiohttp installed.
Only the test windows' own views are rendered, including the unified toolbar.
No screen capture, pairing store, active receiver, application preferences
or real OBS session is used.
"""

import asyncio
from pathlib import Path
import platform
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
    for name in ("Audio", "OBS"):
        sources.extend(sorted((SOURCES / name).glob("*.swift")))
    mock = runpy.run_path(str(ROOT / "Tests/OBS/test.py"))["Mock"]()
    with tempfile.TemporaryDirectory() as tmp:
        exe = Path(tmp) / "interface-review"
        subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-target",
                        f"{platform.machine()}-apple-macos14.0", *sources,
                        ROOT / "Tests/App/InterfaceReview.swift", "-o", exe], check=True)
        app = web.Application()
        app.router.add_get("/", mock.handle)
        runner = web.AppRunner(app)
        await runner.setup()
        try:
            await web.TCPSite(runner, "127.0.0.1", 0).start()
            OUTPUT.mkdir(parents=True, exist_ok=True)
            proc = await asyncio.create_subprocess_exec(
                exe, tmp, str(runner.addresses[0][1]), OUTPUT, ROOT / "Resources/Translations.tsv")
            try:
                status = await asyncio.wait_for(proc.wait(), timeout=90)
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
