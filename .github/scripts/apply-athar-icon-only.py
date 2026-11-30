#!/usr/bin/env python3
"""Replace only Athar's adaptive launcher icon artwork. Keep version and app data unchanged."""
from pathlib import Path
import base64, sys

workspace = Path.cwd()
athar = Path(sys.argv[1]).resolve()
res = athar / "app/src/main/res"
asset_dir = workspace / ".github/scripts/assets"
drawable = res / "drawable-nodpi"
drawable.mkdir(parents=True, exist_ok=True)

for resource, source in (
    ("athar_launcher_foreground", "athar_launcher_foreground_custom.webp.b64"),
    ("athar_launcher_background", "athar_launcher_background_custom.webp.b64"),
):
    encoded = (asset_dir / source).read_text(encoding="ascii").strip()
    data = base64.b64decode(encoded, validate=True)
    if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise SystemExit(f"Invalid launcher WebP artwork: {source}")
    expected_length = int.from_bytes(data[4:8], "little") + 8
    if expected_length != len(data):
        raise SystemExit(f"WebP length mismatch: {source}")
    for old in res.rglob(resource + ".*"):
        if old.is_file() and old != drawable / (resource + ".webp"):
            old.unlink()
    (drawable / (resource + ".webp")).write_bytes(data)

adaptive = res / "mipmap-anydpi-v26"
adaptive.mkdir(parents=True, exist_ok=True)
(adaptive / "ic_athar.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@drawable/athar_launcher_background" />\n'
    '    <foreground android:drawable="@drawable/athar_launcher_foreground" />\n'
    '</adaptive-icon>\n',
    encoding="utf-8",
)

gradle = (athar / "app/build.gradle.kts").read_text(encoding="utf-8")
if 'versionName = "1.4.0"' not in gradle or "versionCode = 5" not in gradle:
    raise SystemExit("Expected Athar 1.4.0 metadata (versionCode 5); no version bump is allowed.")
manifest_files = list((athar / "app/src/main").rglob("AndroidManifest.xml"))
manifest = "\n".join(p.read_text(encoding="utf-8") for p in manifest_files)
if '@mipmap/ic_athar' not in manifest:
    raise SystemExit("AndroidManifest does not reference the adaptive Athar launcher icon.")
xml = (adaptive / "ic_athar.xml").read_text(encoding="utf-8")
for required in ("athar_launcher_background", "athar_launcher_foreground"):
    if required not in xml or not (drawable / (required + ".webp")).is_file():
        raise SystemExit(f"Adaptive icon resource missing: {required}")

print("PASS: replaced only the Athar adaptive launcher icon. versionName=1.4.0 and versionCode=5 unchanged.")
