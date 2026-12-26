#!/usr/bin/env python3
"""Check the actual cold-start recording of the isolated iPhone 16 Pro sample app.

Capture in light mode, stock tab selected, with the synthetic preview ledger;
never record a real account. The yellow selected pill is a stable visual anchor.
Run: python3 ios/Design/check-startup-dock.py recording.mov
Requires ffmpeg and Pillow. Frames obscured by the splash are ignored only when
there is no essentially complete pill. A successful run must see the pill both
as the splash reveals it and in the settled UI, with no vertical displacement.
"""
import argparse
import subprocess
from pathlib import Path

from PIL import Image

WIDTH, HEIGHT, FPS = 402, 874, 30
FRAME_BYTES = WIDTH * HEIGHT * 3


def inspect(path: Path) -> list[tuple[int, int, int]]:
    command = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(path),
               "-vf", f"fps={FPS},scale={WIDTH}:{HEIGHT}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    visible = []
    with subprocess.Popen(command, stdout=subprocess.PIPE) as pipe:
        assert pipe.stdout is not None
        index = 0
        while frame := pipe.stdout.read(FRAME_BYTES):
            if len(frame) != FRAME_BYTES:
                raise RuntimeError("Incomplete video frame")
            index += 1
            pixels = Image.frombytes("RGB", (WIDTH, HEIGHT), frame).load()
            rows = []
            for y in range(int(HEIGHT * 0.82), HEIGHT - 10):
                n = sum(1 for x in range(15, 180)
                        if (p := pixels[x, y])[0] > 220 and p[1] > 185 and p[2] < 150 and p[1] - p[2] > 60)
                if n > 55:
                    rows.append(y)
            if len(rows) >= 36:
                visible.append((index, min(rows), max(rows)))
        if pipe.wait() != 0:
            raise RuntimeError("ffmpeg failed to decode recording")
    return visible


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording", type=Path)
    args = parser.parse_args()
    frames = inspect(args.recording)
    # The recorder may briefly see the previous app snapshot before the launcher
    # shows the opaque splash. Ignore those pre-launch pixels, but require an
    # actual obscured interval followed by the revealed dock.
    if frames and frames[0][0] < 12:
        start = next((i for i in range(1, len(frames)) if frames[i][0] - frames[i - 1][0] >= 12), None)
        if start is None:
            print("Invalid recording: no obscured startup interval")
            return 2
        frames = frames[start:]
    if len(frames) < 20:
        print(f"Invalid recording: only {len(frames)} usable dock frames")
        return 2
    first, last = frames[0], frames[-1]
    bottoms = [HEIGHT - row[2] for row in frames]
    print(f"Visible dock frames: {len(frames)}, first frame {first}, last frame {last}")
    print(f"Pill bottom gap: {min(bottoms)}–{max(bottoms)}pt; settled {bottoms[-1]}pt")
    if abs(bottoms[-1] - 27) > 2 or max(bottoms) - min(bottoms) > 2:
        print("FAIL: startup dock position differs from settled position")
        return 1
    print("PASS: dock stable throughout visible startup")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
