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
IPAD = "iPad capture"
MIC_UUID = "3bb6b9cd-e0d7-4999-9a27-3e99788596b2"


def digest(text):
    return base64.b64encode(hashlib.sha256(text.encode()).digest()).decode()


class Mock:
    def __init__(self):
        self.started = None
        self.paused = None
        self.offset = {MIC: -20, IPAD: 0}
        self.volume = {MIC: -3, IPAD: -8}
        self.quiet_until = 0
        self.edits = []
        self.subscriptions = []
        self.mic_settings = {"device_id": "default", "enable_downmix": True}
        self.filters = [dict(filterName="Existing gain", filterKind="gain_filter", filterEnabled=True,
                             filterSettings={"db": -1})]
        self.connections = self.starts = self.stops = 0
        self.chapters = []

    async def handle(self, request):
        socket = web.WebSocketResponse(protocols=("obswebsocket.json",))

        async def send(op, **kwargs):
            await socket.send_json({"op": op, "d": kwargs})

        async def event(name, **data):
            await send(5, eventType=name, eventData=data)

        async def meters():
            while not socket.closed:
                mic = 0.5 if self.connections == 1 else 0
                if time.monotonic() < self.quiet_until:
                    mic = 0.001
                ipad = 0.2 * 10 ** (self.volume[IPAD] / 20) if self.connections == 1 else 0
                await event("InputVolumeMeters", inputs=[
                    {"inputName": MIC, "inputUuid": MIC_UUID, "inputLevelsMul": [[mic / 4, mic, 0.7], [0, 0, 0]]},
                    {"inputName": IPAD, "inputLevelsMul": [[0, 0, 0], [ipad / 4, ipad, 0.2]]},
                ])
                await asyncio.sleep(0.05)

        task = None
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
                enabled = bool(fields["eventSubscriptions"] & (1 << 16))
                assert bool(fields["eventSubscriptions"] & (1 << 5)) == enabled
                self.subscriptions.append(enabled)
                if task:
                    task.cancel()
                task = asyncio.create_task(meters()) if enabled else None
                continue
            assert op == 6, frame
            cmd, args = fields["requestType"], fields["requestData"]
            # Modern OBS accepts UUIDs. Exercise name-only fallback with the iPad.
            for key in ("input", "source"):
                if key + "Uuid" in args:
                    assert key + "Name" not in args and args.pop(key + "Uuid") == MIC_UUID
                    args[key + "Name"] = MIC
                elif key + "Name" in args:
                    assert args[key + "Name"] == IPAD
            ok, result = True, {}
            if cmd == "GetRecordStatus":
                length = 0 if not self.started else int(((self.paused or time.monotonic()) - self.started) * 1000)
                result = dict(outputActive=bool(self.started), outputPaused=bool(self.paused), outputDuration=length)
            elif cmd == "GetStats":
                result = dict(availableDiskSpace=10240)
            elif cmd == "GetProfileParameter":
                profile = {"Output": {"Mode": "Advanced"},
                           "AdvOut": {"RecType": "Standard", "RecFormat2": "hybrid_mp4", "RecTracks": "6"}}
                result = dict(parameterValue=profile[args["parameterCategory"]][args["parameterName"]])
            elif cmd == "GetInputList":
                result = dict(inputs=[dict(inputName="Video", inputKindCaps=1),
                                      dict(inputName=MIC, inputKind="coreaudio_input_capture",
                                           inputUuid=MIC_UUID, inputKindCaps=2), dict(inputName=IPAD)])
            elif cmd == "GetInputMute":
                result = dict(inputMuted=False)
            elif cmd == "GetInputSettings":
                assert args["inputName"] == MIC
                result = dict(inputKind="coreaudio_input_capture", inputSettings=self.mic_settings)
            elif cmd == "GetInputPropertiesListPropertyItems":
                assert args == dict(inputName=MIC, propertyName="device_id")
                result = dict(propertyItems=[dict(itemName="Default", itemValue="default", itemEnabled=True),
                                             dict(itemName="Desk mic", itemValue="usb", itemEnabled=True),
                                             dict(itemName="Unavailable", itemValue="invalid", itemEnabled=False)])
            elif cmd == "SetInputSettings":
                assert args["inputName"] == MIC and args["overlay"] and self.started is None
                assert args["inputSettings"] == {"device_id": "usb"}
                self.mic_settings.update(args["inputSettings"])
                await event("InputSettingsChanged", inputName=MIC, inputUuid=MIC_UUID, inputSettings=self.mic_settings)
            elif cmd == "GetSourceFilterKindList":
                result = dict(sourceFilterKinds=["noise_suppress_filter_v2", "noise_suppress_filter",
                                                 "basic_eq_filter", "compressor_filter"])
            elif cmd == "GetSourceFilterDefaultSettings":
                method = {"noise_suppress_filter_v2": "rnnoise", "noise_suppress_filter": "speex"}
                result = dict(defaultFilterSettings={"method": method[args["filterKind"]]})
            elif cmd == "GetSourceFilterList":
                assert args["sourceName"] == MIC
                result = dict(filters=[dict(f, filterIndex=i) for i, f in enumerate(self.filters)])
            elif cmd in {"CreateSourceFilter", "SetSourceFilterSettings", "SetSourceFilterEnabled", "SetSourceFilterIndex"}:
                assert args["sourceName"] == MIC and self.started is None
                label = args["filterName"]
                assert label.startswith("iPadCast · ")
                item = next((f for f in self.filters if f["filterName"] == label), None)
                if cmd == "CreateSourceFilter":
                    assert item is None
                    self.filters.append(dict(filterName=label, filterKind=args["filterKind"],
                                             filterSettings=args["filterSettings"], filterEnabled=True))
                elif cmd == "SetSourceFilterEnabled":
                    item["filterEnabled"] = args["filterEnabled"]
                elif cmd == "SetSourceFilterIndex":
                    self.filters.remove(item)
                    self.filters.insert(args["filterIndex"], item)
                else:
                    assert args["overlay"]
                    item["filterSettings"].update(args["filterSettings"])
                await event("SourceFilterListReindexed", sourceName=MIC, filters=self.filters)
            elif cmd == "GetInputAudioTracks":
                result = dict(inputAudioTracks={"1": True, "2": args["inputName"] == MIC,
                                                "3": args["inputName"] == IPAD})
            elif cmd == "GetInputAudioMonitorType":
                result = dict(monitorType="OBS_MONITORING_TYPE_NONE")
            elif cmd == "GetInputVolume":
                result = dict(inputVolumeDb=self.volume[args["inputName"]])
            elif cmd == "SetInputVolume":
                assert args["inputName"] == IPAD and self.started is None
                self.edits.append(args["inputVolumeDb"])
                self.volume[IPAD] = args["inputVolumeDb"]
                await event("InputVolumeChanged", **args)
            elif cmd == "GetInputAudioSyncOffset":
                result = dict(inputAudioSyncOffset=self.offset[args["inputName"]])
            elif cmd == "SetInputAudioSyncOffset":
                name = args["inputName"]
                target = args["inputAudioSyncOffset"]
                if name == MIC and target == 84:
                    # A successful response alone doesn't prove the offset changed.
                    self.offset[name] = -21
                else:
                    assert target == (83 if name == MIC else -180)
                    self.offset[name] = target
                    if name == MIC:
                        self.quiet_until = time.monotonic() + 2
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
            if cmd == "PauseRecord":
                await event("InputMuteStateChanged", inputName=IPAD, inputMuted=True)
            if cmd == "ResumeRecord":
                await event("InputMuteStateChanged", inputName=IPAD, inputMuted=False)
        if task:
            task.cancel()
        return socket


async def main():
    with tempfile.TemporaryDirectory() as tmp:
        exe = pathlib.Path(tmp) / "integration"
        subprocess.run(["swiftc", "-swift-version", "5", *sorted((ROOT / "Tests/OBS/Support").glob("*.swift")),
                        ROOT / "Sources/Recording/RecordingMarker.swift", ROOT / "Sources/Recording/SoundCheck.swift",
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
            assert mock.edits == [-2, -8]
            assert mock.subscriptions == [False, True, False, True, True]
            assert mock.mic_settings == {"device_id": "usb", "enable_downmix": True}
            assert [f["filterKind"] for f in mock.filters] == [
                "gain_filter", "noise_suppress_filter_v2", "basic_eq_filter", "compressor_filter"]
            assert mock.filters[0]["filterSettings"] == {"db": -1}
            assert mock.filters[1]["filterSettings"] == {"method": "speex", "suppress_level": -20}
            assert mock.filters[2]["filterSettings"] == {"low": -3, "mid": 1, "high": 1}
            assert mock.filters[3]["filterSettings"] == {
                "ratio": 3, "threshold": -18, "attack_time": 6, "release_time": 120,
                "output_gain": -1, "sidechain_source": "none"}
            assert all(f["filterEnabled"] for f in mock.filters)
        finally:
            await runner.cleanup()


if __name__ == "__main__":
    asyncio.run(main())
