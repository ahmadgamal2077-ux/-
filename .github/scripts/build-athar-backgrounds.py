#!/usr/bin/env python3
"""Create robust vertical Athar backgrounds from verified bundled source scenes."""
from pathlib import Path
import sys

from PIL import Image, ImageEnhance

workspace = Path(sys.argv[1]).resolve()
athar = Path(sys.argv[2]).resolve()
drawable = athar / "app/src/main/res/drawable-nodpi"
morning_path = drawable / "athar_bg_morning.jpg"
evening_path = drawable / "athar_bg_evening.jpg"
for path in (morning_path, evening_path):
    if not path.is_file() or path.stat().st_size < 1000:
        raise SystemExit(f"Missing or suspicious source photography: {path}")

target_size = (1440, 3120)
target_ratio = target_size[0] / target_size[1]

def make_portrait(path: Path, brightness: float, contrast: float, name: str) -> None:
    with Image.open(path) as opened:
        image = opened.convert("RGB")
    width, height = image.size
    if width < 500 or height < 900:
        raise SystemExit(f"Source photo resolution is too small: {path.name} {width}x{height}")
    ratio = width / height
    if ratio > target_ratio:
        crop_width = int(height * target_ratio)
        left = (width - crop_width) // 2
        image = image.crop((left, 0, left + crop_width, height))
    else:
        crop_height = int(width / target_ratio)
        top = (height - crop_height) // 2
        image = image.crop((0, top, width, top + crop_height))
    image = image.resize(target_size, Image.Resampling.LANCZOS)
    image = ImageEnhance.Brightness(image).enhance(brightness)
    image = ImageEnhance.Contrast(image).enhance(contrast)
    output = drawable / name
    image.save(output, "WEBP", quality=92, method=6)
    with Image.open(output) as check:
        check.load()
        if check.format != "WEBP" or check.size != target_size:
            raise SystemExit(f"Invalid generated background: {output.name} {check.size}")
    print(f"PASS: {output.name} at {target_size[0]}x{target_size[1]} ({output.stat().st_size} bytes)")

# Use the verified, offline source photography already shipped with the app.
make_portrait(morning_path, 0.98, 1.04, "athar_registration_background.webp")
make_portrait(evening_path, 0.80, 1.06, "athar_home_background.webp")
make_portrait(morning_path, 0.52, 1.08, "athar_reader_background.webp")
print("PASS: three dedicated 1440x3120 vertical backgrounds generated from bundled source scenes.")
