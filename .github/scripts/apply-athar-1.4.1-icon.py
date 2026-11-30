#!/usr/bin/env python3
from pathlib import Path
import base64, re, sys

workspace = Path.cwd()
athar = Path(sys.argv[1]).resolve()
res = athar / "app/src/main/res"
asset_dir = workspace / ".github/scripts/assets"
drawable = res / "drawable-nodpi"
drawable.mkdir(parents=True, exist_ok=True)

for stem, source in (
    ("athar_launcher_foreground", "athar_launcher_foreground_custom.webp.b64"),
    ("athar_launcher_background", "athar_launcher_background_custom.webp.b64"),
):
    encoded = (asset_dir / source).read_text(encoding="ascii").strip()
    data = base64.b64decode(encoded, validate=True)
    if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise SystemExit(f"Invalid WebP launcher artwork: {source}")
    # Remove older same-name resources before writing the final nodpi copy.
    for old in res.rglob(stem + ".*"):
        if old != drawable / (stem + ".webp") and old.is_file():
            old.unlink()
    (drawable / (stem + ".webp")).write_bytes(data)

adaptive_dir = res / "mipmap-anydpi-v26"
adaptive_dir.mkdir(parents=True, exist_ok=True)
adaptive_xml = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/athar_launcher_background" />
    <foreground android:drawable="@drawable/athar_launcher_foreground" />
</adaptive-icon>
'''
(adaptive_dir / "ic_athar.xml").write_text(adaptive_xml, encoding="utf-8")

# Bump only the Android version metadata; the app's package and signing identity stay unchanged.
gradle_file = athar / "app/build.gradle.kts"
gradle = gradle_file.read_text(encoding="utf-8")
gradle, n_code = re.subn(r"versionCode\s*=\s*\d+", "versionCode = 6", gradle, count=1)
gradle, n_name = re.subn(r'versionName\s*=\s*"[^"]+"', 'versionName = "1.4.1"', gradle, count=1)
if n_code != 1 or n_name != 1:
    raise SystemExit("Could not bump versionCode/versionName to 6 / 1.4.1")
gradle_file.write_text(gradle, encoding="utf-8")

# Keep the visible in-app version label synchronized.
main_src = athar / "app/src/main"
for path in main_src.rglob("*"):
    if path.is_file() and path.suffix in {".kt", ".xml"}:
        try:
            old = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        new = old.replace("1.4.0", "1.4.1")
        if new != old:
            path.write_text(new, encoding="utf-8")

# Update the source verifier's release metadata expectations.
verify = athar / "scripts/verify_source.py"
if verify.is_file():
    text = verify.read_text(encoding="utf-8")
    text = text.replace("versionCode = 5", "versionCode = 6")
    text = text.replace('versionName = "1.4.0"', 'versionName = "1.4.1"')
    text = text.replace("1.4.0", "1.4.1")
    verify.write_text(text, encoding="utf-8")

manifest_files = list((athar / "app/src/main").rglob("AndroidManifest.xml"))
manifest = "\n".join(p.read_text(encoding="utf-8") for p in manifest_files)
if "@mipmap/ic_athar" not in manifest:
    raise SystemExit("Launcher manifest does not reference @mipmap/ic_athar")
if not (drawable / "athar_launcher_foreground.webp").is_file():
    raise SystemExit("Launcher foreground artwork missing")
if not (drawable / "athar_launcher_background.webp").is_file():
    raise SystemExit("Launcher background artwork missing")
print("Installed the new two-layer Athar adaptive launcher icon and bumped package version to 1.4.1 (code 6).")
