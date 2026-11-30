#!/usr/bin/env python3
"""Replace only Athar's adaptive launcher artwork. Verify exact approved image bytes."""
from pathlib import Path
import base64, hashlib, sys

workspace = Path.cwd()
athar = Path(sys.argv[1]).resolve()
res = athar / "app/src/main/res"
assets = workspace / ".github/scripts/assets"
drawable = res / "drawable-nodpi"
drawable.mkdir(parents=True, exist_ok=True)

items = {
    "athar_launcher_foreground.webp": ("athar_launcher_foreground_custom.webp", "da16389c670120e24aa1b5a0eaea7108d2eb7c1f245e0127d0814157003d0cfc"),
    "athar_launcher_background.webp": ("athar_launcher_background_custom.webp", "2c2af9c7be2b02227cf708fd850628a151b9f02c3d915105e361322b69b93197"),
}
for target, (source, expected_sha) in items.items():
    data = (assets / source).read_bytes()
    if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise SystemExit(f"Invalid WebP artwork: {source}")
    if int.from_bytes(data[4:8], "little") + 8 != len(data):
        raise SystemExit(f"Truncated WebP artwork: {source}")
    actual_sha = hashlib.sha256(data).hexdigest()
    if actual_sha != expected_sha:
        raise SystemExit(f"Artwork checksum mismatch for {source}: {actual_sha}")
    (drawable / target).write_bytes(data)
    print(f"PASS: verified {target} SHA-256 {actual_sha}")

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

print("PASS: only the adaptive launcher icon is replaced; versionName=1.4.0 and versionCode=5 unchanged.")
