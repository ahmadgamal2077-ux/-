#!/usr/bin/env python3
"""Replace only Athar's Android adaptive launcher icon; preserve 1.4.0 package metadata."""
from pathlib import Path
import hashlib
import sys

workspace = Path.cwd()
athar = Path(sys.argv[1]).resolve()
res = athar / "app/src/main/res"
assets = workspace / ".github/scripts/assets"
drawable = res / "drawable-nodpi"
drawable.mkdir(parents=True, exist_ok=True)

items = {
    "athar_launcher_foreground.webp": "athar_launcher_foreground_custom.webp",
    "athar_launcher_background.webp": "athar_launcher_background_custom.webp",
}
for target, source in items.items():
    data = (assets / source).read_bytes()
    if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise SystemExit(f"Invalid WebP artwork: {source}")
    if int.from_bytes(data[4:8], "little") + 8 != len(data):
        raise SystemExit(f"Truncated WebP artwork: {source}")
    destination = drawable / target
    for previous in res.rglob(target):
        if previous != destination and previous.is_file():
            previous.unlink()
    destination.write_bytes(data)
    print(f"Installed {target}: {len(data)} bytes, SHA-256 {hashlib.sha256(data).hexdigest()}")

adaptive = res / "mipmap-anydpi-v26" / "ic_athar.xml"
adaptive.parent.mkdir(parents=True, exist_ok=True)
adaptive.write_text('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/athar_launcher_background" />
    <foreground android:drawable="@drawable/athar_launcher_foreground" />
</adaptive-icon>
''', encoding="utf-8")

manifest = "\\n".join(p.read_text(encoding="utf-8") for p in (athar / "app/src/main").rglob("AndroidManifest.xml"))
if "@mipmap/ic_athar" not in manifest:
    raise SystemExit("The app manifest no longer references @mipmap/ic_athar")

gradle = (athar / "app/build.gradle.kts").read_text(encoding="utf-8")
if 'versionName = "1.4.0"' not in gradle or "versionCode = 5" not in gradle:
    raise SystemExit("Refusing to build: this must remain exactly Athar 1.4.0, versionCode 5")

if not adaptive.is_file() or not (drawable / "athar_launcher_foreground.webp").is_file() or not (drawable / "athar_launcher_background.webp").is_file():
    raise SystemExit("Adaptive icon resource files were not installed")
print("PASS: adaptive launcher icon replaced; app version, versionCode, package, and features untouched.")
