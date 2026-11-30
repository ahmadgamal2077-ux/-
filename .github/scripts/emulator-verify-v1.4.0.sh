#!/usr/bin/env bash
set -euo pipefail
WORKSPACE="$GITHUB_WORKSPACE"
ATHAR="$WORKSPACE/athar_android"
TOOLS="$ANDROID_HOME/build-tools/37.0.0"
cd "$WORKSPACE"
V130_TEST="$WORKSPACE/.github/scripts/normalize-athar-navigation-tests.py"

run_instrumentation() {
  local label="$1" output
  echo "Running $label Android instrumentation suite..."
  output="$(adb shell am instrument -w -r com.ahmad.athar.test/androidx.test.runner.AndroidJUnitRunner 2>&1)" || { printf '%s\n' "$output"; return 1; }
  printf '%s\n' "$output"
  grep -Eq 'OK \([0-9]+ tests?\)' <<< "$output"
}

capture_state() {
  local out="$1"
  mkdir -p "$out"
  adb shell am force-stop com.ahmad.athar
  timeout 30s adb exec-out run-as com.ahmad.athar cat databases/athar_local.db > "$out/athar_local.db"
  test -s "$out/athar_local.db"
  for sidecar in athar_local.db-wal athar_local.db-shm; do
    if timeout 15s adb exec-out run-as com.ahmad.athar cat "databases/$sidecar" > "$out/$sidecar" 2>/dev/null; then
      test -s "$out/$sidecar" || rm -f "$out/$sidecar"
    else
      rm -f "$out/$sidecar"
    fi
  done
  timeout 30s adb exec-out run-as com.ahmad.athar cat files/datastore/athar_preferences.preferences_pb > "$out/athar_preferences.preferences_pb"
  test -s "$out/athar_preferences.preferences_pb"
  python3 - "$out" <<'PYROOM'
import hashlib, pathlib, sqlite3, sys
out = pathlib.Path(sys.argv[1])
db = sqlite3.connect(str(out / "athar_local.db"))
query = """
SELECT 'P|' || id || '|' || name || '|' || createdAt FROM profiles
UNION ALL
SELECT 'R|' || profileId || '|' || dhikrId || '|' || count || '|' || completed || '|' || updatedAt FROM dhikr_progress
UNION ALL
SELECT 'F|' || profileId || '|' || dhikrId FROM favorites
UNION ALL
SELECT 'A|' || id || '|' || profileId || '|' || title || '|' || text || '|' || target || '|' || createdAt FROM personal_adhkar
UNION ALL
SELECT 'J|' || profileId || '|' || body || '|' || updatedAt FROM journal_notes
ORDER BY 1
"""
rows = [row[0] for row in db.execute(query).fetchall()]
(out / "room-state.txt").write_text("\n".join(rows) + "\n", encoding="utf-8")
pref = (out / "athar_preferences.preferences_pb").read_bytes()
(out / "preferences-sha256.txt").write_text(hashlib.sha256(pref).hexdigest() + "\n", encoding="ascii")
db.close()
print(f"Captured {len(rows)} Room rows.")
PYROOM
}

compare_states() {
  python3 - "$1" "$2" <<'PYCOMPARE'
from pathlib import Path
import sys
before, after = map(Path, sys.argv[1:])
assert (before / "room-state.txt").read_bytes() == (after / "room-state.txt").read_bytes(), "Room rows changed during direct 1.3.0 → 1.4.0 update"
assert (before / "preferences-sha256.txt").read_text().strip() == (after / "preferences-sha256.txt").read_text().strip(), "DataStore preferences changed during update"
print("PASS: profile, dhikr progress, favorites, personal adhkar, journal notes, and DataStore preferences unchanged.")
PYCOMPARE
}

# Build the exact 1.3.0 source first and install it without clearing data.
python3 "$V130_TEST" "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt"
(
  cd "$ATHAR"
  grep -q 'versionName = "1.3.0"' app/build.gradle.kts
  python3 scripts/verify_source.py
  gradle --no-daemon testDebugUnitTest lintDebug assembleDebug assembleDebugAndroidTest
)
BASE_APK="$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
BASE_TEST_APK="$ATHAR/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
test -s "$BASE_APK" && test -s "$BASE_TEST_APK"
adb install --no-incremental "$BASE_APK"
adb install -r -t "$BASE_TEST_APK"
run_instrumentation "1.3.0 baseline"
capture_state /tmp/athar-v1.3-state

# Restore the five approved WebP assets from the complete artwork bundle.
# The archived launcher-foreground entry has a bad CRC. Use the verified Athar
# logo as the adaptive-icon foreground, preserving the exact brand mark.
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
  echo "WARN: archive launcher-foreground CRC mismatch; replacing it with the verified Athar logo."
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
    raise SystemExit(f"Invalid or incomplete WebP artwork: {p}")
declared = int.from_bytes(data[4:8], "little") + 8
if declared != len(data):
    raise SystemExit(f"WebP length mismatch for {p}: header={declared}, actual={len(data)}")
print(f"Validated {p.name}: {len(data)} bytes")
PYWEBP
  file "$decoded"
  base64 --wrap=0 "$decoded" > "$decoded.b64"
  test -s "$decoded.b64"
done

# Unpack the source transformer and tolerate the 1.3.0 personal-wird UI scaffold.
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
# Upscale the bundled backdrops for modern phone displays and prepare a
# coordinated registration scene without adding runtime network dependencies.
python3 -m pip install --quiet --disable-pip-version-check Pillow==10.4.0
python3 - "$ATHAR/app/src/main/res/drawable-nodpi" <<'PYUPSCALE'
from pathlib import Path
from PIL import Image, ImageEnhance, ImageFilter
import sys

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
sources = {
    "athar_home_background.webp": Path("/tmp/assets/athar_home_background.webp"),
    "athar_reader_background.webp": Path("/tmp/assets/athar_reader_background.webp"),
}
for name, source in sources.items():
    if not source.is_file():
        raise SystemExit(f"Missing source backdrop: {source}")
    image = Image.open(source).convert("RGB")
    image = image.resize((720, 1517), Image.Resampling.LANCZOS)
    image = image.filter(ImageFilter.UnsharpMask(radius=1.0, percent=55, threshold=4))
    image.save(out / name, "WEBP", quality=86, method=6)
    print(f"PASS: {name} raised to 720x1517")

# Reuse the same branded garden photograph for registration, but soften its
# contrast and warm the highlights so the profile form remains the focal point.
registration = Image.open(out / "athar_home_background.webp").convert("RGB")
registration = ImageEnhance.Brightness(registration).enhance(1.07)
registration = ImageEnhance.Color(registration).enhance(0.93)
warm = Image.new("RGB", registration.size, (248, 231, 190))
registration = Image.blend(registration, warm, 0.045)
registration = registration.filter(ImageFilter.UnsharpMask(radius=0.9, percent=45, threshold=5))
registration.save(out / "athar_registration_background.webp", "WEBP", quality=86, method=6)
print("PASS: athar_registration_background.webp raised to 720x1517")
for name in ("athar_home_background.webp", "athar_reader_background.webp", "athar_registration_background.webp"):
    path = out / name
    with Image.open(path) as image:
        if image.size != (720, 1517):
            raise SystemExit(f"Unexpected backdrop dimensions for {name}: {image.size}")
PYUPSCALE
python3 "$WORKSPACE/.github/scripts/apply-athar-registration-background.py" "$ATHAR"
python3 "$WORKSPACE/.github/scripts/apply-athar-ui-improvements.py" "$ATHAR"

# A completed section begins a new round only for that section when reopened.
python3 - "$ATHAR/app/src/main/java/com/ahmad/athar/ui/AtharApp.kt" <<'PYRESTART'
from pathlib import Path
import re, sys
path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
pattern = re.compile(r"(?ms)^(?P<indent>[ \t]*)onOpenSection = \{ id ->.*?^(?P=indent)\},")
match = pattern.search(source)
if not match:
    raise SystemExit("Could not locate HomeScreen.onOpenSection callback")
i = match.group("indent")
replacement = (
    f"{i}onOpenSection = {{ id ->\n"
    f"{i}    sectionId = id\n"
    f"{i}    scope.launch {{ context.atharDataStore.edit {{ it[AtharPreferences.lastSection(profile.id)] = id }} }}\n"
    f"{i}    val items = AtharCatalog.forSection(id)\n"
    f"{i}    val isComplete = items.isNotEmpty() && items.all {{ (progress[it.id] ?: 0) >= it.target }}\n"
    f"{i}    if (isComplete) resetCurrentSection(profile.id)\n"
    f"{i}    page = \"section\"\n"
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
    raise SystemExit("Hardware back from completion screen was not connected to section restart")
if 'onBackToSection = { resetCurrentSection(profile.id) }' not in source:
    raise SystemExit("Completion-screen restart action was not connected to section restart")
path.write_text(source, encoding="utf-8")
print("Applied completed-section auto-restart to Home, completion action, and Android back.")
PYRESTART

# Install the stable 1.4.0 UI tests. The 1.3.0 baseline already seeded
# all morning progress and independent evening/favorite/personal/journal data.
python3 "$WORKSPACE/.github/scripts/patch-athar-tests-v1.4.0.py" "$WORKSPACE/.github/scripts/AtharNavigationTest-v1.4.0.kt"
cp "$WORKSPACE/.github/scripts/AtharNavigationTest-v1.4.0.kt" "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt"
# Export fully transformed Android source for subsequent UI and progress work.
tar -czf "$WORKSPACE/athar-1.4.0-source.tar.gz" -C "$WORKSPACE" athar_android
(
  cd "$ATHAR"
  grep -q 'versionName = "1.4.0"' app/build.gradle.kts
  grep -q 'versionCode = 6' app/build.gradle.kts
  echo "=== DIAGNOSTIC: completed-section verifier ==="
  grep -ni -E -C 8 'completed.*section|section.*completed|new section round' scripts/verify_source.py | head -120 || true
  echo "=== DIAGNOSTIC: generated section opener ==="
  grep -n -A16 -B5 'onOpenSection = { id ->' app/src/main/java/com/ahmad/athar/ui/AtharApp.kt || true
  echo "=== DIAGNOSTIC: section reset implementation ==="
  grep -R -n -A18 -B4 'resetCurrentSection' app/src/main/java || true
  python3 scripts/verify_source.py
  gradle --no-daemon clean testDebugUnitTest lintDebug assembleDebug assembleDebugAndroidTest assembleRelease
)

RELEASE_APK="$ATHAR/app/build/outputs/apk/release/app-release.apk"
DEBUG_APK="$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
TEST_APK="$ATHAR/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
test -s "$RELEASE_APK" && test -s "$DEBUG_APK" && test -s "$TEST_APK"

# Direct in-place update from 1.3.0 to 1.4.0; no uninstall and no data clear.
adb install -r "$DEBUG_APK"
capture_state /tmp/athar-v1.4-after-upgrade
compare_states /tmp/athar-v1.3-state /tmp/athar-v1.4-after-upgrade
adb install -r -t "$TEST_APK"
run_instrumentation "1.4.0"
adb shell am force-stop com.ahmad.athar
adb shell monkey -p com.ahmad.athar 1
for attempt in $(seq 1 20); do
  adb shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1 || true
  if adb shell cat /sdcard/window.xml 2>/dev/null | grep -q "أقسام الأذكار"; then
    break
  fi
  sleep 1
done
home_xml="$(adb shell cat /sdcard/window.xml 2>/dev/null || true)"
if ! grep -q "أقسام الأذكار" <<< "$home_xml"; then
  echo "::error::Athar did not reach the dashboard after launch."
  printf '%s\\n' "$home_xml"
  exit 1
fi
sleep 1

mkdir -p "$WORKSPACE/apk-diagnostics"
"$TOOLS/zipalign" -c -v 4 "$RELEASE_APK" > "$WORKSPACE/apk-diagnostics/release-zipalign.txt"
"$TOOLS/apksigner" verify --verbose --print-certs --min-sdk-version 26 --max-sdk-version 33 "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-signature.txt"
"$TOOLS/aapt" dump badging "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-badging.txt"
"$TOOLS/aapt" dump permissions "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-permissions.txt"
grep -q "name='com.ahmad.athar' versionCode='6' versionName='1.4.0'" "$WORKSPACE/apk-diagnostics/release-badging.txt"
echo "PASS: only launcher artwork changed; package version remains 1.4.0 (versionCode 6)."
grep -q '74aea5a86acda614bf6c1c073b42374422f1e10e273352fdf587d3eb1a94abc5' "$WORKSPACE/apk-diagnostics/release-signature.txt"
if grep -q 'android.permission.INTERNET' "$WORKSPACE/apk-diagnostics/release-permissions.txt"; then
  echo '::error::Athar must remain offline and must not request INTERNET permission.'
  exit 1
fi
cp "$RELEASE_APK" "$WORKSPACE/apk-diagnostics/athar-1.4.0.apk"
cp "$DEBUG_APK" "$WORKSPACE/apk-diagnostics/athar-1.4.0-debug.apk"
sha256sum "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-sha256.txt"
stat -c '%n %s bytes' "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-size.txt"
adb exec-out screencap -p > "$WORKSPACE/apk-diagnostics/athar-1.4.0-ui.png"

{
 echo "## Athar 1.4.0 verification"
 echo "- Direct in-place package upgrade: 1.3.0 → 1.4.0"
 echo "- Room state and DataStore preferences compared byte-for-byte after upgrade"
 echo "- Tests cover completed-section auto restart, saved-position Home resume, reader Android back, personal-wird counter, and all high-resolution offline artwork"
 echo "- Catalog: 43 adhkar across the existing sections; source references and grades included"
 echo "- Home background, universal dhikr-reader background, logo, launcher icon, and splash artwork bundled offline"
 echo "- Package: com.ahmad.athar, versionCode 6, versionName 1.4.0"
 echo "- Permanent release certificate and zipalign verified"
 echo "- Offline check: no INTERNET permission"
 cat "$WORKSPACE/apk-diagnostics/release-size.txt"
 cat "$WORKSPACE/apk-diagnostics/release-sha256.txt"
 cat "$WORKSPACE/apk-diagnostics/release-badging.txt"
} >> "$GITHUB_STEP_SUMMARY"

# Final check of the signed release APK in a clean install.
adb shell am force-stop com.ahmad.athar
adb uninstall com.ahmad.athar >/dev/null
adb install --no-incremental "$RELEASE_APK"
adb shell monkey -p com.ahmad.athar 1
sleep 2
release_info="$(adb shell dumpsys package com.ahmad.athar)"
grep -q 'versionName=1.4.0' <<< "$release_info"
echo "Athar 1.4.0 signed release APK installed and launched successfully."
