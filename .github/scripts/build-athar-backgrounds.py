#!/usr/bin/env python3
"""Recover and optimize the approved Athar portrait backdrop from archived base64 chunks."""
from __future__ import annotations
import base64
import binascii
from io import BytesIO
from pathlib import Path
import sys

from PIL import Image, ImageEnhance

workspace = Path(sys.argv[1]).resolve()
athar = Path(sys.argv[2]).resolve()
parts_dir = workspace / ".github/scripts/asset-parts/final-background"
parts = sorted(parts_dir.glob("part-*"))
if len(parts) != 11:
    raise SystemExit(f"Expected 11 archived background chunks, found {len(parts)}")

# Parts 00–09 contain the WebP stream. Part 10 is a 918-byte trailing fragment
# beyond the RIFF-declared image length, not part of the WebP.
ordered = {p.name: p.read_bytes().strip() for p in parts}
required = [f"part-{i:02d}" for i in range(10)]
if any(name not in ordered for name in required):
    raise SystemExit("One or more required background chunks are missing")
if len(ordered["part-05"]) != 9001:
    raise SystemExit("Unexpected archived part-05 length; refusing unsafe repair")
prefix = b"".join(ordered[name] for name in required[:5])
broken = ordered["part-05"]
suffix = b"".join(ordered[name] for name in required[6:])
if len(prefix + broken + suffix) != 91225:
    raise SystemExit("Archived background chunk lengths changed; expected the known one-character overrun")

source = None
repair_index = None
for index in range(len(broken)):
    candidate = prefix + broken[:index] + broken[index + 1:] + suffix
    try:
        raw = base64.b64decode(candidate, validate=True)
    except (binascii.Error, ValueError):
        continue
    if len(raw) < 20 or raw[:4] != b"RIFF" or raw[8:12] != b"WEBP":
        continue
    if int.from_bytes(raw[4:8], "little") + 8 != len(raw):
        continue
    try:
        with Image.open(BytesIO(raw)) as probe:
            if probe.format != "WEBP" or probe.width < 700 or probe.height < 1400:
                continue
            if probe.height / probe.width < 1.9:
                continue
            probe.verify()
        with Image.open(BytesIO(raw)) as probe:
            probe.load()
            if probe.width < 700 or probe.height < 1400:
                continue
    except Exception:
        continue
    source = raw
    repair_index = index
    break

if source is None:
    raise SystemExit("Could not recover a complete, decodable WebP from the corrupted one-character chunk")
print(f"PASS: recovered WebP by removing the duplicated base64 character at part-05 offset {repair_index}.")

with Image.open(BytesIO(source)) as opened:
    base = opened.convert("RGB")
    width, height = base.size

out_dir = athar / "app/src/main/res/drawable-nodpi"
out_dir.mkdir(parents=True, exist_ok=True)
home = ImageEnhance.Contrast(ImageEnhance.Brightness(base).enhance(0.79)).enhance(1.06)
reader = ImageEnhance.Contrast(ImageEnhance.Brightness(base).enhance(0.52)).enhance(1.08)

for name, image in (
    ("athar_registration_background.webp", base),
    ("athar_home_background.webp", home),
    ("athar_reader_background.webp", reader),
):
    target = out_dir / name
    image.save(target, "WEBP", quality=90, method=6)
    with Image.open(target) as check:
        check.load()
        if check.format != "WEBP" or check.width < 700 or check.height < 1400:
            raise SystemExit(f"Generated background failed validation: {name} {check.size}")
    print(f"PASS: {name} generated at {width}x{height} ({target.stat().st_size} bytes)")
print(f"PASS: registration source image validated ({len(source)} bytes).")
