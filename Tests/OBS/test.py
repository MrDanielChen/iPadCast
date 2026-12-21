"""Run a real Swift client against a mock server on a random loopback port.

Requires macOS Command Line Tools and Python 3.10+ with aiohttp. No running OBS
or existing recordings are used; all marker files are in a temporary directory.
"""
import asyncio
import base64
import hashlib
import pathlib
import subprocess
import tempfile
import time

from aiohttp import web

ROOT = pathlib.Path(__file__).resolve().parents[2]
MIC = "Course mic"


def digest(text):
    return base64.b64encode(hashlib.sha256(text.encode()).digest()).decode()


class Mock:
    def __init__(self):
        self.started = None
        self.paused = None
        self.offset = -20
        self.connections = self.starts = self.stops = 0
        self.chapters = []

    async def handle(self, request):
        socket = web.WebSocketResponse(protocols=("obswebsocket.json",))

        async def send(op, **kwargs):
            await socket.send_json({"op": op, "d": kwargs})

        async def event(name, **data):
            await send(5, eventType=name, eventData=data)

        await socket.prepare(request)
        await send(0, rpcVersion=1, authentication={"challenge": "c", "salt": "s"})
        async for message in socket:
            frame = message.json()
            op, fields = frame["op"], frame["d"]
            if op in {1, 3}:
                if op == 1:
                    if fields.get("authentication") != digest(digest("tests") + "c"):
                        await socket.close(code=4009)
                        break
                    self.connections += 1
                await send(2, negotiatedRpcVersion=1)
                if fields["eventSubscriptions"] & (1 << 16):
                    post = 0.5 if self.connections == 1 else 0
                    await event("InputVolumeMeters", inputs=[
                        {"inputName": MIC, "inputLevelsMul": [[0.04, post, 1], [0, 0, 0]]}
                    ])
                continue
            assert op == 6, frame
            cmd, args = fields["requestType"], fields["requestData"]
            ok, result = True, {}
            if cmd == "GetRecordStatus":
                length = 0 if not self.started else int(((self.paused or time.monotonic()) - self.started) * 1000)
                result = dict(outputActive=bool(self.started), outputPaused=bool(self.paused), outputDuration=length)
            elif cmd == "GetStats":
                result = dict(availableDiskSpace=10240)
            elif cmd == "GetInputList":
                result = dict(inputs=[dict(inputName="Video", inputKindCaps=1), dict(inputName=MIC, inputKindCaps=2)])
            elif cmd == "GetInputMute":
                result = dict(inputMuted=False)
            elif cmd == "GetInputAudioSyncOffset":
                assert args["inputName"] == MIC
                result = dict(inputAudioSyncOffset=self.offset)
            elif cmd == "SetInputAudioSyncOffset":
                assert args == dict(inputName=MIC, inputAudioSyncOffset=83)
                self.offset = args["inputAudioSyncOffset"]
            elif cmd == "StartRecord":
                self.starts += 1
                self.started = time.monotonic()
            elif cmd == "StopRecord":
                self.stops += 1
                self.started = None
            elif cmd == "PauseRecord":
                self.paused = time.monotonic()
            elif cmd == "ResumeRecord":
                self.started += time.monotonic() - self.paused
                self.paused = None
            elif cmd == "CreateRecordChapter":
                title = args["chapterName"]
                self.chapters.append(title)
                ok = title != "Slip"
                if not ok:
                    await event("InputMuteStateChanged", inputName=MIC, inputMuted=True)
                if title == "Retake":
                    await socket.close(code=1001)
                    break
            else:
                raise AssertionError(cmd)
            await send(7, requestId=fields["requestId"], requestType=cmd,
                       requestStatus=dict(result=ok, code=100 if ok else 703), responseData=result)
            if cmd in {"StartRecord", "StopRecord", "PauseRecord", "ResumeRecord"}:
                await event("RecordStateChanged", outputActive=bool(self.started))
        return socket


async def main():
    with tempfile.TemporaryDirectory() as tmp:
        exe = pathlib.Path(tmp) / "integration"
        subprocess.run(["swiftc", "-swift-version", "5", *sorted((ROOT / "Sources/OBS").glob("*.swift")),
                        ROOT / "Tests/OBS/Integration.swift", "-o", exe], check=True)
        mock = Mock()
        app = web.Application()
        app.router.add_get("/", mock.handle)
        runner = web.AppRunner(app)
        await runner.setup()
        await web.TCPSite(runner, "127.0.0.1", 0).start()
        try:
            proc = await asyncio.create_subprocess_exec(exe, tmp, str(runner.addresses[0][1]))
            assert (await proc.wait()) == 0
            assert mock.starts == mock.stops == 1
            assert mock.chapters == ["Example 1", "Slip", "Retake"]
            assert mock.connections == 2
        finally:
            await runner.cleanup()


if __name__ == "__main__":
    asyncio.run(main())
