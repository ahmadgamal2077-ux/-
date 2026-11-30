#!/usr/bin/env python3
"""Reconstruct and optimize Athar 1.4.0 bundled photographic backdrops."""
from __future__ import annotations
import base64
import binascii
from pathlib import Path
import sys

from PIL import Image, ImageEnhance, ImageFilter

workspace = Path(sys.argv[1]).resolve()
athar = Path(sys.argv[2]).resolve()
parts_dir = workspace / ".github/scripts/asset-parts/final-background"
parts = sorted(parts_dir.glob("part-*"))
if len(parts) != 11:
    raise SystemExit(f"Expected 11 background asset parts, found {len(parts)}")
encoded = b"".join(p.read_bytes().strip() for p in parts)
try:
    source = base64.b64decode(encoded, validate=True)
except binascii.Error as exc:
    raise SystemExit(f"Bundled background base64 is invalid: {exc}")
if len(source) < 20 or source[:4] != b"RIFF" or source[8:12] != b"WEBP":
    raise SystemExit("Decoded backdrop is not a WebP image")
declared = int.from_bytes(source[4:8], "little") + 8
if declared != len(source):
    raise SystemExit(f"WebP byte count mismatch: header={declared}, decoded={len(source)}")

with Image.open(__import__("io").BytesIO(source)) as opened:
    base = opened.convert("RGB")
    width, height = base.size
if width < 700 or height < 1400:
    raise SystemExit(f"Registration backdrop resolution is too small: {width}x{height}")
if height / width < 1.9:
    raise SystemExit(f"Expected a portrait backdrop, got {width}x{height}")

out_dir = athar / "app/src/main/res/drawable-nodpi"
out_dir.mkdir(parents=True, exist_ok=True)
registration = base
home = ImageEnhance.Brightness(base).enhance(0.79)
home = ImageEnhance.Contrast(home).enhance(1.06)
reader = ImageEnhance.Brightness(base).enhance(0.52)
reader = ImageEnhance.Contrast(reader).enhance(1.08)

for name, image in (
    ("athar_registration_background.webp", registration),
    ("athar_home_background.webp", home),
    ("athar_reader_background.webp", reader),
):
    path = out_dir / name
    image.save(path, "WEBP", quality=90, method=6)
    check = path.read_bytes()
    if check[:4] != b"RIFF" or check[8:12] != b"WEBP":
        raise SystemExit(f"Failed to write valid WebP image: {name}")
    with Image.open(path) as decoded:
        decoded.load()
        if decoded.width < 700 or decoded.height < 1400:
            raise SystemExit(f"Generated background dimensions are too small: {name} {decoded.size}")
    print(f"PASS: {name} generated at {width}x{height} ({len(check)} bytes)")
print(f"PASS: original bundled backdrop decoded successfully ({len(source)} bytes)")
