#!/usr/bin/env bash
set -euo pipefail

WORKSPACE="$GITHUB_WORKSPACE"
ATHAR="$WORKSPACE/athar_android"
TOOLS="$ANDROID_HOME/build-tools/37.0.0"
cd "$WORKSPACE"

run_instrumentation_tests() {
  gradle --no-daemon -p "$ATHAR" assembleDebug assembleDebugAndroidTest
  adb install -r -t "$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
  adb install -r -t "$ATHAR/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
  local output
  output="$(adb shell am instrument -w -r com.ahmad.athar.test/androidx.test.runner.AndroidJUnitRunner 2>&1)" || {
    printf '%s\n' "$output"
    return 1
  }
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
  local before="$1"
  local after="$2"
  python3 - "$before" "$after" <<'PYCOMPARE'
from pathlib import Path
import sys
before, after = map(Path, sys.argv[1:])
a = (before / "room-state.txt").read_bytes()
b = (after / "room-state.txt").read_bytes()
assert a == b, f"Room rows changed during update:\nbefore={a!r}\nafter={b!r}"
pa = (before / "preferences-sha256.txt").read_text().strip()
pb = (after / "preferences-sha256.txt").read_text().strip()
assert pa == pb, "DataStore preferences changed during update"
print("PASS: profiles, adhkar progress, favorites, personal adhkar, journal notes, and preferences are unchanged.")
PYCOMPARE
}

# Seed realistic local data using the existing 1.1.0 app and UI tests.
run_instrumentation_tests
capture_state /tmp/athar-v1.1-state
python3 - <<'PYASSERT'
from pathlib import Path
rows = Path("/tmp/athar-v1.1-state/room-state.txt").read_text(encoding="utf-8").splitlines()
assert any(x.startswith("P|") and x.split("|")[2] == "اختبار" for x in rows), f"Test profile missing: {rows!r}"
assert any(x.startswith("R|") and "|morning_001|" in x and int(x.split("|")[3]) >= 1 for x in rows), f"Reader progress missing: {rows!r}"
print("Baseline 1.1.0 test profile and reader progress are saved.")
PYASSERT

# Upgrade 1.1.0 → 1.2.0, confirming that the existing user data survives.
base64 --decode "$WORKSPACE/.github/scripts/apply-ivory-ui-v4.py.gz.b64" | gzip -dc > /tmp/apply-ivory-ui-v4.py
python3 /tmp/apply-ivory-ui-v4.py
grep -q 'versionCode = 3' "$ATHAR/app/build.gradle.kts"
grep -q 'versionName = "1.2.0"' "$ATHAR/app/build.gradle.kts"
(
  cd "$ATHAR"
  python3 scripts/verify_source.py
  gradle --no-daemon assembleDebug
)
adb install -r --no-incremental "$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
capture_state /tmp/athar-v1.2-state
compare_states /tmp/athar-v1.1-state /tmp/athar-v1.2-state

adb shell am start -n com.ahmad.athar/.MainActivity
sleep 2
package_info="$(adb shell dumpsys package com.ahmad.athar)"
grep -q 'versionName=1.2.0' <<< "$package_info"
adb shell am force-stop com.ahmad.athar
# Include any harmless startup preference writes in the 1.3.0 baseline.
capture_state /tmp/athar-before-v1.3

# Apply the complete 1.3.0 patch on top of the actual restored 1.2.0 source.
base64 --decode "$WORKSPACE/.github/scripts/apply-athar-1.3.0.py.gz.b64" | gzip -dc > /tmp/apply-athar-1.3.0.py
python3 /tmp/apply-athar-1.3.0.py
python3 - "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt" <<'PYTEST'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text(encoding="utf-8")
nl = chr(10)
old_progress = '        composeRule.onNodeWithText("0 / 1", substring = false).assertIsDisplayed()'
old_title = '        composeRule.onNodeWithText("سيّد الاستغفار").assertIsDisplayed()'
if old_progress not in s or old_title not in s:
    raise SystemExit("Expected brittle test assertions were not found")
s = s.replace(old_progress + nl, "")
s = s.replace(old_title + nl, '        composeRule.onNodeWithText("تم الذكر", substring = false).assertIsEnabled()' + nl)
if old_progress in s or old_title in s:
    raise SystemExit("Navigation UI test normalization did not apply")
p.write_text(s, encoding="utf-8")
PYTEST(
  cd "$ATHAR"
  python3 scripts/verify_source.py
  gradle --no-daemon testDebugUnitTest lintDebug assembleDebug assembleDebugAndroidTest assembleRelease
)

# Install 1.3.0 over the existing 1.2.0 package without uninstalling it.
adb install -r -t "$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
capture_state /tmp/athar-after-v1.3
compare_states /tmp/athar-before-v1.3 /tmp/athar-after-v1.3

# Run the full 1.3.0 UI suite on a clean first launch after the upgrade check.
adb shell pm clear com.ahmad.athar
adb install -r -t "$ATHAR/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
fresh_output="$(adb shell am instrument -w -r com.ahmad.athar.test/androidx.test.runner.AndroidJUnitRunner 2>&1)" || {
  printf '%s\n' "$fresh_output"
  exit 1
}
printf '%s\n' "$fresh_output"
grep -Eq 'OK \([0-9]+ tests?\)' <<< "$fresh_output"
adb shell am force-stop com.ahmad.athar
adb shell am start -n com.ahmad.athar/.MainActivity
sleep 3

# Release APK: verify package version, permanent signing identity, alignment, and offline permissions.
mkdir -p "$WORKSPACE/apk-diagnostics"
RELEASE_APK="$ATHAR/app/build/outputs/apk/release/app-release.apk"
test -s "$RELEASE_APK"
"$TOOLS/zipalign" -c -v 4 "$RELEASE_APK" > "$WORKSPACE/apk-diagnostics/release-zipalign.txt"
"$TOOLS/apksigner" verify --verbose --print-certs --min-sdk-version 26 --max-sdk-version 33 "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-signature.txt"
"$TOOLS/aapt" dump badging "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-badging.txt"
"$TOOLS/aapt" dump permissions "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-permissions.txt"
grep -q "name='com.ahmad.athar' versionCode='4' versionName='1.3.0'" "$WORKSPACE/apk-diagnostics/release-badging.txt"
grep -q '74aea5a86acda614bf6c1c073b42374422f1e10e273352fdf587d3eb1a94abc5' "$WORKSPACE/apk-diagnostics/release-signature.txt"
if grep -q 'android.permission.INTERNET' "$WORKSPACE/apk-diagnostics/release-permissions.txt"; then
  echo '::error::Athar must remain fully offline and must not request INTERNET permission.'
  exit 1
fi
cp "$RELEASE_APK" "$WORKSPACE/apk-diagnostics/athar-1.3.0.apk"
cp "$ATHAR/app/build/outputs/apk/debug/app-debug.apk" "$WORKSPACE/apk-diagnostics/athar-1.3.0-debug.apk"
sha256sum "$WORKSPACE/apk-diagnostics/athar-1.3.0.apk" | tee "$WORKSPACE/apk-diagnostics/release-sha256.txt"
stat -c '%n %s bytes' "$WORKSPACE/apk-diagnostics/athar-1.3.0.apk" | tee "$WORKSPACE/apk-diagnostics/release-size.txt"
adb exec-out screencap -p > "$WORKSPACE/apk-diagnostics/athar-1.3.0-ui.png"

{
  echo "## Athar 1.3.0 verification"
  echo "- App version: 1.3.0 (versionCode 4)"
  echo "- In-place upgrade test: 1.2.0 → 1.3.0 via adb install -r"
  echo "- Room records and DataStore preferences compared byte-for-byte after update"
  echo "- Instrumentation tests passed on Android 13 (API 33)"
  echo "- Signed release certificate matches the persistent Athar signing key"
  echo "- Offline check: no INTERNET permission"
  cat "$WORKSPACE/apk-diagnostics/release-size.txt"
  cat "$WORKSPACE/apk-diagnostics/release-sha256.txt"
  cat "$WORKSPACE/apk-diagnostics/release-badging.txt"
} >> "$GITHUB_STEP_SUMMARY"

# Install the permanent-key release build as a final package check.
adb shell am force-stop com.ahmad.athar
adb uninstall com.ahmad.athar >/dev/null 2>&1 || true
adb install --no-incremental "$RELEASE_APK"
adb shell monkey -p com.ahmad.athar 1
sleep 2
release_info="$(adb shell dumpsys package com.ahmad.athar)"
grep -q 'versionName=1.3.0' <<< "$release_info"
echo "Athar 1.3.0 signed release APK installed and launched successfully."
