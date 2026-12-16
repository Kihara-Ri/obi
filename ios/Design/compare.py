"""Compare fixed-sample 402pt browser/simulator captures. Never read a ledger."""
import argparse
from pathlib import Path

from PIL import Image, ImageChops, ImageStat


def compare(web, phone, output, top):
    reference = Image.open(web).convert("RGB")
    screen = Image.open(phone).convert("RGB")
    width, height = reference.size
    scale = screen.width / width
    if width != 402 or height != 778 or scale not in (1, 2, 3) or screen.height < (height + top) * scale:
        raise ValueError("Expected a 402x778 mobile reference and matching iPhone capture")
    actual = screen.crop((0, top * scale, screen.width, (top + height) * scale))
    actual = actual.resize(reference.size, Image.Resampling.LANCZOS)
    pair = Image.new("RGB", (2 * width + 12, height), "#dadee5")
    pair.paste(reference)
    pair.paste(actual, (width + 12, 0))
    diff = ImageChops.difference(reference, actual)
    output.parent.mkdir(parents=True, exist_ok=True)
    pair.save(output)
    diff.point(lambda v: min(255, v * 3)).save(output.with_suffix(".diff.png"))
    for area, y, end in [("header", 0, 68), ("controls", 68, 444), ("rows", 444, 709), ("dock", 709, 778)]:
        mean = ImageStat.Stat(diff.crop((0, y, width, end))).mean
        print(area, "mean absolute channel delta /255", round(sum(mean) / 3, 2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("web", "phone", "output"):
        parser.add_argument(key, type=Path)
    parser.add_argument("--top", type=int, default=62)
    args = parser.parse_args()
    compare(args.web, args.phone, args.output, args.top)
