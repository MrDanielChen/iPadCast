"""Generate synthetic packets and test decoding and manual mixing without using speakers."""
import math
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[2]

with tempfile.TemporaryDirectory() as tmp:
    directory = Path(tmp)
    source = directory / "stereo.wav"
    with wave.open(str(source), "w") as wav:
        wav.setparams((2, 2, 44_100, 0, "NONE", ""))
        wav.writeframes(b"".join(
            struct.pack("<hh", int(8192 * math.sin(2 * math.pi * i * 440 / 44_100)),
                        int(4096 * math.sin(2 * math.pi * i * 660 / 44_100)))
            for i in range(88_200)))
    files = []
    for codec in ("aace#480", "aac ", "alac#352"):
        output = directory / f"test{len(files)}.caf"
        subprocess.run(["afconvert", "-d", codec, "-f", "caff", "-c", "2", source, output], check=True)
        files.append(output)
    exe = directory / "check"
    subprocess.run(["swiftc", "-swift-version", "5", "-O", "-D", "AUDIO_OFFLINE_TEST",
                    *sorted((ROOT / "Sources/Audio").glob("*.swift")), ROOT / "Tests/Audio/Decode.swift",
                    "-o", exe], check=True)
    probes = [source]
    if shutil.which("ffmpeg"):
        video = directory / "video.mov"
        multi = directory / "multi.mov"
        ffmpeg = ["ffmpeg", "-loglevel", "error"]
        subprocess.run([*ffmpeg, "-f", "lavfi", "-i", "color=c=black:s=64x64:r=5:d=1",
                        "-an", "-c:v", "mpeg4", video], check=True)
        # The third track has a tone, but only after the 30-second probe.
        subprocess.run([*ffmpeg, "-i", video, "-i", source, "-f", "lavfi", "-i",
                        "anullsrc=r=44100:cl=stereo:d=31", "-filter_complex", "[1:a]adelay=30500:all=1[late]",
                        "-map", "0:v", "-map", "1:a", "-map", "2:a", "-map", "[late]",
                        "-c:v", "copy", "-c:a", "pcm_s16le", multi], check=True)
        probes.extend([multi, video])
    subprocess.run([exe, *files, *probes], check=True)
