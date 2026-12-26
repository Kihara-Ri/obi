#!/usr/bin/env python3
"""Check visible spinning of the label on an isolated iPhone 16 Pro cold-start recording.

Use the 402×874 light-mode synthetic ledger, with Reduce Motion off. No actual
account or recordings. The central label's short dark line is the rotating
reference. This checks movement in actual recorded frames, not just model state.
Requires ffmpeg and Pillow; usage: python3 ios/Design/check-startup-spin.py movie.mov
"""
import argparse
import math
import subprocess
from pathlib import Path

from PIL import Image

WIDTH, HEIGHT, FPS = 402, 874, 30
CX, CY = WIDTH / 2, HEIGHT / 2 - 21
FRAME_BYTES = WIDTH * HEIGHT * 3


def measure(path: Path) -> list[tuple[int, float]]:
    command = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", str(path),
               "-vf", f"fps={FPS},scale={WIDTH}:{HEIGHT}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    annulus = [(x, y, x + 0.5 - CX, y + 0.5 - CY)
               for x in range(int(CX)-14, int(CX)+14) for y in range(int(CY)-14, int(CY)+14)
               if 5.5 <= math.hypot(x + 0.5 - CX, y + 0.5 - CY) <= 12.2]
    frames = []
    with subprocess.Popen(command, stdout=subprocess.PIPE) as pipe:
        assert pipe.stdout is not None
        index = 0
        while frame := pipe.stdout.read(FRAME_BYTES):
            if len(frame) != FRAME_BYTES:
                raise RuntimeError("Incomplete video frame")
            index += 1
            pixels = Image.frombytes("RGB", (WIDTH, HEIGHT), frame).load()
            yellow, dark = 0, []
            for x, y, dx, dy in annulus:
                r, g, b = pixels[x, y]
                if r > 195 and g > 165 and b < 155:
                    yellow += 1
                elif r < 150 and g < 150 and b < 115:
                    dark.append((dx, dy))
            if yellow < len(annulus) * 0.75 or len(dark) < 4:
                continue
            mx = sum(p[0] for p in dark) / len(dark)
            my = sum(p[1] for p in dark) / len(dark)
            if math.hypot(mx, my) > 5:
                frames.append((index, math.degrees(math.atan2(my, mx)) % 360))
        if pipe.wait() != 0:
            raise RuntimeError("ffmpeg failed")
    return frames


def summarize(frames: list[tuple[int, float]]) -> tuple[int, float, float]:
    if not frames:
        return 0, 0, 0
    # Unwrap each short angular step; new capture may skip frames under load.
    angles = [frames[0][1]]
    longest_still = 0
    still_start = frames[0][0]
    reference = frames[0][1]
    for (previous_frame, previous_angle), (index, angle) in zip(frames, frames[1:]):
        delta = (angle - previous_angle + 180) % 360 - 180
        angles.append(angles[-1] + delta)
        if index - previous_frame > 3 or abs((angle-reference+180)%360-180) > 4:
            still_start = index
            reference = angle
        longest_still = max(longest_still, index - still_start)
    return len(frames), max(angles) - min(angles), longest_still / FPS


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording", type=Path)
    args = parser.parse_args()
    frames = measure(args.recording)
    count, travel, still = summarize(frames)
    print(f"Measured frames: {count}, angular travel: {travel:.1f}°, longest stationary run: {still:.2f}s")
    if count < 12 or travel < 90 or still > 0.5:
        print("FAIL: no clearly visible continuous vinyl rotation")
        return 1
    print("PASS: visible label rotation with no long freeze in measured frames")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
