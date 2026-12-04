#!/usr/bin/env bash
set -euo pipefail

WORKSPACE="$GITHUB_WORKSPACE"
ATHAR="$WORKSPACE/athar_android"
TOOLS="$ANDROID_HOME/build-tools/37.0.0"
cd "$WORKSPACE"

# Restore and verify the known brand assets; replace the one bad launcher CRC with the verified Athar logo.
ASSET_BUNDLE_B64=/tmp/athar-brand-assets.zip.b64
ASSET_BUNDLE=/tmp/athar-brand-assets.zip
ASSET_DIR=/tmp/athar-brand-assets
cat \
  "$WORKSPACE/.github/scripts/asset-parts/part-00" \
  "$WORKSPACE/.github/scripts/asset-parts/part-01" \
  "$WORKSPACE/.github/scripts/asset-parts/part-02a" \
  "$WORKSPACE/.github/scripts/asset-parts/part-02b" \
  "$WORKSPACE/.github/scripts/asset-parts/part-03" \
  "$WORKSPACE/.github/scripts/asset-parts/part-04" \
  "$WORKSPACE/.github/scripts/asset-parts/part-05" \
  "$WORKSPACE/.github/scripts/asset-parts/part-06" \
  "$WORKSPACE/.github/scripts/asset-parts/part-07" > "$ASSET_BUNDLE_B64"
base64 --decode "$ASSET_BUNDLE_B64" > "$ASSET_BUNDLE"
mkdir -p "$ASSET_DIR" /tmp/assets
if ! unzip -oq "$ASSET_BUNDLE" -d "$ASSET_DIR"; then
  echo "WARN: replacing the archived launcher foreground with the verified Athar wordmark."
fi
cp "$ASSET_DIR/athar_logo.webp" "$ASSET_DIR/athar_launcher_foreground.webp"

for name in athar_home_background athar_reader_background athar_logo athar_launcher_foreground athar_splash_logo; do
  source_asset="$ASSET_DIR/$name.webp"
  decoded="/tmp/assets/$name.webp"
  test -s "$source_asset"
  cp "$source_asset" "$decoded"
  python3 - "$decoded" <<'PYWEBP'
from pathlib import Path
import sys
p = Path(sys.argv[1])
data = p.read_bytes()
if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
    raise SystemExit(f"Invalid artwork: {p}")
if int.from_bytes(data[4:8], "little") + 8 != len(data):
    raise SystemExit(f"WebP length mismatch: {p}")
print(f"PASS: {p.name} is a complete WebP ({len(data)} bytes)")
PYWEBP
  base64 --wrap=0 "$decoded" > "$decoded.b64"
  test -s "$decoded.b64"
done

# Apply the Athar 1.4.0 product/UI layer to the validated Android source scaffold.
python3 - <<'PYPATCH'
import base64, gzip
from pathlib import Path
src = Path(".github/scripts/apply-athar-1.4.0.py.gz.b64").read_bytes()
patch = gzip.decompress(base64.b64decode(src)).decode("utf-8")
old = "if old not in s: raise SystemExit('Cannot find personal wird page block')\ns=s.replace(old,new,1)"
new = """if old in s:
    s=s.replace(old,new,1)
elif 'counts = progress,' in s and 'onOpen = { item -> selectedPersonalId = item.id; page = \\"wird-reader\\" }' in s and 'onUpdate = { item, title, text, target ->' in s:
    pass
else:
    raise SystemExit('Cannot find a recognized personal wird page block')"""
if old in patch:
    patch = patch.replace(old, new, 1)
Path("/tmp/apply-athar-1.4.0.py").write_text(patch, encoding="utf-8")
PYPATCH
python3 -m py_compile /tmp/apply-athar-1.4.0.py
python3 /tmp/apply-athar-1.4.0.py "$ATHAR"
python3 "$WORKSPACE/.github/scripts/apply-athar-icon-only.py" "$ATHAR"
python3 -c "from PIL import Image" 2>/dev/null || python3 -m pip install --user Pillow
python3 "$WORKSPACE/.github/scripts/build-athar-backgrounds.py" "$WORKSPACE" "$ATHAR"
python3 "$WORKSPACE/.github/scripts/apply-athar-registration-background.py" "$ATHAR"
python3 "$WORKSPACE/.github/scripts/apply-athar-ui-improvements.py" "$ATHAR"

# Reopen completed sections as a fresh round and keep Android Back navigation coherent.
python3 - "$ATHAR/app/src/main/java/com/ahmad/athar/ui/AtharApp.kt" <<'PYRESTART'
from pathlib import Path
import re, sys
path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
pattern = re.compile(r"(?ms)^(?P<indent>[ \\t]*)onOpenSection = \\{ id ->.*?^(?P=indent)\\},")
match = pattern.search(source)
if not match:
    raise SystemExit("Could not locate HomeScreen.onOpenSection callback")
i = match.group("indent")
replacement = (
    f"{i}onOpenSection = {{ id ->\\n"
    f"{i}    sectionId = id\\n"
    f"{i}    scope.launch {{ context.atharDataStore.edit {{ it[AtharPreferences.lastSection(profile.id)] = id }} }}\\n"
    f"{i}    val items = AtharCatalog.forSection(id)\\n"
    f"{i}    val isComplete = items.isNotEmpty() && items.all {{ (progress[it.id] ?: 0) >= it.target }}\\n"
    f"{i}    if (isComplete) resetCurrentSection(profile.id)\\n"
    f"{i}    page = \\"section\\"\\n"
    f"{i}}},"
)
source = source[:match.start()] + replacement + source[match.end():]
source = source.replace(
    '"section-complete" -> page = "section"',
    '"section-complete" -> activeProfile?.id?.let { resetCurrentSection(it) }'
)
source = source.replace(
    'onBackToSection = { page = "section" }',
    'onBackToSection = { resetCurrentSection(profile.id) }'
)
if '"section-complete" -> activeProfile?.id?.let { resetCurrentSection(it) }' not in source:
    raise SystemExit("Hardware Back from completion was not connected to section restart")
if 'onBackToSection = { resetCurrentSection(profile.id) }' not in source:
    raise SystemExit("Completion-screen return action is not connected to section restart")
path.write_text(source, encoding="utf-8")
print("PASS: completed section automatically restarts when reopened; Android Back returns through app navigation.")
PYRESTART

# Change package metadata only after the 1.4.0 product layer has been reconstructed.
python3 - "$ATHAR/app/build.gradle.kts" "$ATHAR/scripts/verify_source.py" "$ATHAR/app/src/main/java/com/ahmad/athar/ui/AtharApp.kt" <<'PYVERSION'
from pathlib import Path
import sys
for raw in sys.argv[1:]:
    path = Path(raw)
    source = path.read_text(encoding="utf-8")
    if path.name == "AtharApp.kt":
        if '"الإصدار 1.4.0"' not in source:
            raise SystemExit("Could not find the original in-app version label")
        source = source.replace('"الإصدار 1.4.0"', '"الإصدار 1.4.2"')
    else:
        if 'versionName = "1.4.0"' not in source or "versionCode = 5" not in source:
            raise SystemExit(f"Unexpected base version identity in {path}")
        source = source.replace('versionName = "1.4.0"', 'versionName = "1.4.2"')
        source = source.replace("versionCode = 5", "versionCode = 7")
        source = source.replace("upgrade-safe versionCode 5", "upgrade-safe versionCode 7")
        source = source.replace('"الإصدار 1.4.0"', '"الإصدار 1.4.2"')
        source = source.replace("Package metadata is version 1.4.0 with upgrade-safe versionCode 7", "Package metadata is version 1.4.2 with upgrade-safe versionCode 7")
    path.write_text(source, encoding="utf-8")
print("PASS: package and in-app version set to 1.4.2, versionCode 7.")
PYVERSION

mkdir -p "$WORKSPACE/apk-diagnostics"
tar -czf "$WORKSPACE/athar-1.4.2-source.tar.gz" -C "$WORKSPACE" athar_android
(
  cd "$ATHAR"
  grep -q 'versionName = "1.4.2"' app/build.gradle.kts
  grep -q 'versionCode = 7' app/build.gradle.kts
  python3 scripts/verify_source.py
  gradle --no-daemon clean testDebugUnitTest lintDebug assembleRelease
)

RELEASE_APK="$ATHAR/app/build/outputs/apk/release/app-release.apk"
test -s "$RELEASE_APK"
"$TOOLS/zipalign" -c -v 4 "$RELEASE_APK" > "$WORKSPACE/apk-diagnostics/release-zipalign.txt"
"$TOOLS/apksigner" verify --verbose --print-certs --min-sdk-version 26 --max-sdk-version 37 "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-signature.txt"
"$TOOLS/aapt" dump badging "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-badging.txt"
"$TOOLS/aapt" dump permissions "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-permissions.txt"
grep -q "name='com.ahmad.athar' versionCode='7' versionName='1.4.2'" "$WORKSPACE/apk-diagnostics/release-badging.txt"
grep -q '74aea5a86acda614bf6c1c073b42374422f1e10e273352fdf587d3eb1a94abc5' "$WORKSPACE/apk-diagnostics/release-signature.txt"
if grep -q 'android.permission.INTERNET' "$WORKSPACE/apk-diagnostics/release-permissions.txt"; then
  echo "::error::Athar must remain offline and must not request INTERNET permission."
  exit 1
fi
cp "$RELEASE_APK" "$WORKSPACE/apk-diagnostics/athar-1.4.2-release.apk"
sha256sum "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-sha256.txt"
stat -c '%n %s bytes' "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-size.txt"
{
  echo "## Athar 1.4.2 release-only build"
  echo "- Product source reconstructed from the validated Athar 1.4.0 baseline."
  echo "- Package: com.ahmad.athar, versionCode 7, versionName 1.4.2."
  echo "- Source verification, unit tests, lint, release assembly, zipalign, signing fingerprint and offline permission checks passed."
  echo "- Note: this fast build does not replace the separate 1.4.0 → 1.4.2 emulator data-retention run."
  cat "$WORKSPACE/apk-diagnostics/release-size.txt"
  cat "$WORKSPACE/apk-diagnostics/release-sha256.txt"
} >> "$GITHUB_STEP_SUMMARY"
echo "PASS: signed Athar 1.4.2 Release APK produced."
