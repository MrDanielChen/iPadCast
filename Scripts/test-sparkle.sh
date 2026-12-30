#!/bin/bash
# Opt-in native install and relaunch check. Requires a logged-in macOS session.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/build-config.sh
umask 077
[[ -x .build/sparkle/bin/generate_appcast ]] || Scripts/build-sparkle.sh
stage=$(mktemp -d "$PWD/.build/sparkle-smoke.XXXXXX")
trap 'rm -rf "$stage"' EXIT
xcrun swiftc -swift-version 5 -target "$swift_target" \
    -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    Sources/App/{SparkleUpdate,UpdateSession,UpdateChecker}.swift Tests/App/SparkleSmoke.swift -o "$stage/SparkleSmoke"

python3 -I - "$stage" <<'PY'
import hashlib, http.server, os, plistlib, subprocess, sys, threading, time, uuid
from pathlib import Path
from urllib.parse import urlsplit

root = Path(sys.argv[1])
sparkle = Path(".build/sparkle")
archive = "iPadCast-macOS-arm64.zip"
run = subprocess.check_call

class Fixture(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlsplit(self.path).path
        if path not in ("/appcast.xml", "/" + archive):
            self.send_response(404)
            self.end_headers()
            return
        data = (feed / path[1:]).read_bytes()
        if case == "feed" and path == "/appcast.xml":
            # Keep valid XML but alter a signed field.
            changed = data.replace(b"<title>", b"<title>modified ", 1)
            assert changed != data
            data = changed
        if path == "/" + archive:
            if case == "tamper":
                data = data[:-1] + bytes([data[-1] ^ 1])
            if case == "busy":
                (work / "occupied").touch()
        self.send_response(200)
        self.send_header("Content-Type", "application/xml" if path.endswith(".xml") else "application/zip")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        fetched.add(path)

def bundle(parent, build):
    app = parent / "SparkleSmoke.app"
    contents = app / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    (contents / "Frameworks").mkdir()
    binary = contents / "MacOS/SparkleSmoke"
    run(["ditto", root / "SparkleSmoke", binary])
    run(["ditto", sparkle / "Sparkle.framework", contents / "Frameworks/Sparkle.framework"])
    info = dict(CFBundleName="SparkleSmoke", CFBundleExecutable="SparkleSmoke",
                CFBundleIdentifier=identifier, CFBundlePackageType="APPL", LSUIElement=True,
                CFBundleVersion=str(build), CFBundleShortVersionString="0.2.9" if build == 18 else "0.2.10",
                LSMinimumSystemVersion="14.0", NSAppTransportSecurity=dict(NSAllowsLocalNetworking=True),
                SUFeedURL=prefix + "appcast.xml", SUPublicEDKey=public,
                SURequireSignedFeed=True, SURequireFeedBundleIdentifier=True, SUVerifyUpdateBeforeExtraction=True,
                SUAllowsPackageUpdates=False, SUEnableAutomaticChecks=False, SUAllowsAutomaticUpdates=False,
                SUAutomaticallyUpdate=False)
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    run(["codesign", "--force", "-s", "-", app])
    run(["codesign", "--verify", "--deep", "--strict", app])
    return app

def exercise():
    live, new = bundle(work, 18), bundle(work / "candidate", 19)
    feed.mkdir()
    run(["ditto", "-c", "-k", "--keepParent", new, feed / archive])
    run([sparkle / "bin/generate_appcast", "--ed-key-file", key, "--maximum-deltas", "0",
         "--download-url-prefix", prefix, feed])
    (work / "sha256").write_text(hashlib.sha256((feed / archive).read_bytes()).hexdigest())
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    t0 = time.monotonic()
    with subprocess.Popen([live / "Contents/MacOS/SparkleSmoke"]) as original:
        try:
            while not (work / "result").exists() and time.monotonic() - t0 < 40:
                assert original.poll() in (None, 0), original.returncode
                time.sleep(0.05)
            assert (work / "result").is_file(), f"{case} timeout, files {list(work.iterdir())}"
            result = (work / "result").read_text()
            pid = int((work / "pid").read_text())
            assert original.wait(timeout=5) == 0
            assert result == expected, (case, result, [p.name for p in work.iterdir()])
            assert (pid != original.pid) == (case == "success")
        finally:
            if original.poll() is None:
                original.terminate()
            server.shutdown()
    if case == "feed":
        assert fetched == {"/appcast.xml"} and not (work / "downloading").exists()
        assert not (work / "restarting").exists()
        assert plistlib.loads((live / "Contents/Info.plist").read_bytes())["CFBundleVersion"] == "18"
        print("PASS modified feed rejected before ZIP request", flush=True)
        return
    assert fetched == {"/appcast.xml", "/" + archive}
    assert (work / "downloading").exists() and ((work / "restarting").exists() == (case == "success"))
    if case != "tamper":
        assert (work / "extracting").exists()
    if case == "busy":
        time.sleep(1)  # Catch any incorrect deferred install on quit.
    info = plistlib.loads((live / "Contents/Info.plist").read_bytes())
    assert info["CFBundleVersion"] == ("19" if case == "success" else "18")
    run(["codesign", "--verify", "--deep", "--strict", live])
    print(f"PASS {case}: {result}, PID {original.pid} → {pid}, {time.monotonic()-t0:.2f}s", flush=True)

key = root / "fixture-key"
public = subprocess.check_output([root / "SparkleSmoke", "--fixture-key", key], text=True,
                                 env=dict(os.environ, DYLD_FRAMEWORK_PATH=str(sparkle.resolve()))).strip()
for case, expected in [("success", "restarted"), ("feed", "failed"), ("tamper", "failed"), ("busy", "busy")]:
    identifier = "org.example.SparkleSmoke." + uuid.uuid4().hex
    work = root / case
    feed = work / "feed"
    fetched = set()
    with http.server.HTTPServer(("127.0.0.1", 0), Fixture) as server:
        prefix = f"http://127.0.0.1:{server.server_port}/"
        try:
            exercise()
        finally:
            subprocess.run(["defaults", "delete", identifier], stderr=subprocess.DEVNULL)
PY
