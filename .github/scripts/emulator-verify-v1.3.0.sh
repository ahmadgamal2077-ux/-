#!/usr/bin/env bash
set -euo pipefail

WORKSPACE="$GITHUB_WORKSPACE"
ATHAR="$WORKSPACE/athar_android"
TOOLS="$ANDROID_HOME/build-tools/37.0.0"
cd "$WORKSPACE"

BASELINE_TEST="$WORKSPACE/.github/scripts/normalize-athar-baseline-tests.py"
V130_TEST="$WORKSPACE/.github/scripts/normalize-athar-navigation-tests.py"

run_instrumentation() {
  local label="$1"
  local output
  echo "Running $label Android instrumentation suite..."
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
assert a == b, f"Room data changed during direct 1.1.0 → 1.3.0 update:\nbefore={a!r}\nafter={b!r}"
pa = (before / "preferences-sha256.txt").read_text().strip()
pb = (after / "preferences-sha256.txt").read_text().strip()
assert pa == pb, "DataStore preferences changed during update"
print("PASS: profile, dhikr progress, favorites, personal adhkar, journal notes, and DataStore preferences are unchanged.")
PYCOMPARE
}

# Phase 1: restore and build the exact 1.1.0 baseline, using its original test fixture.
python3 "$BASELINE_TEST" "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt"
(
  cd "$ATHAR"
  python3 scripts/verify_source.py
  gradle --no-daemon testUpgradeTestUnitTest lintUpgradeTest assembleRelease assembleUpgradeTest assembleUpgradeTestAndroidTest
)

BASELINE_APK="$ATHAR/app/build/outputs/apk/upgradeTest/app-upgradeTest.apk"
BASELINE_TEST_APK="$ATHAR/app/build/outputs/apk/androidTest/upgradeTest/app-upgradeTest-androidTest.apk"
test -s "$BASELINE_APK"
test -s "$BASELINE_TEST_APK"
APP_CERT="$("$TOOLS/apksigner" verify --print-certs "$BASELINE_APK" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')"
TEST_CERT="$("$TOOLS/apksigner" verify --print-certs "$BASELINE_TEST_APK" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')"
if [[ -z "$APP_CERT" || "$APP_CERT" != "$TEST_CERT" ]]; then
  echo "::error::Release instrumentation APK does not share the permanent app signing certificate."
  echo "app=$APP_CERT"
  echo "test=$TEST_CERT"
  exit 1
fi

# Install a debuggable upgrade-test variant using the same permanent release key.
adb install --no-incremental "$BASELINE_APK"
adb install -r -t "$BASELINE_TEST_APK"
run_instrumentation "1.1.0 baseline"
capture_state /tmp/athar-v1.1-state

python3 - <<'PYASSERT'
from pathlib import Path
rows = Path("/tmp/athar-v1.1-state/room-state.txt").read_text(encoding="utf-8").splitlines()
assert any(x.startswith("P|") and x.split("|")[2] == "اختبار" for x in rows), f"Baseline test profile missing: {rows!r}"
assert any(x.startswith("R|") and "|morning_001|" in x and int(x.split("|")[3]) >= 1 for x in rows), f"Baseline reading progress missing: {rows!r}"
print("PASS: original 1.1.0 has a saved profile and completed reading progress before the update.")
PYASSERT

# Phase 2: apply only the direct 1.1.0 → 1.3.0 patch. No 1.2.0 overlay or intermediate APK.
base64 --decode "$WORKSPACE/.github/scripts/apply-athar-1.3.0-from-1.1.0.py.gz.b64" | gzip -dc > /tmp/apply-athar-1.3.0-from-1.1.0.py
python3 /tmp/apply-athar-1.3.0-from-1.1.0.py
python3 "$WORKSPACE/.github/scripts/fix-athar-section-reset-signature.py" "$ATHAR/app/src/main/java/com/ahmad/athar/ui/AtharApp.kt"
python3 "$V130_TEST" "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt"

(
  cd "$ATHAR"
  python3 scripts/verify_source.py
  gradle --no-daemon clean testUpgradeTestUnitTest lintUpgradeTest assembleDebug assembleRelease assembleUpgradeTest assembleUpgradeTestAndroidTest
)

RELEASE_APK="$ATHAR/app/build/outputs/apk/release/app-release.apk"
TEST_APK="$ATHAR/app/build/outputs/apk/androidTest/upgradeTest/app-upgradeTest-androidTest.apk"
DEBUG_APK="$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
test -s "$RELEASE_APK"
test -s "$TEST_APK"
test -s "$DEBUG_APK"
UPGRADE_APK="$ATHAR/app/build/outputs/apk/upgradeTest/app-upgradeTest.apk"
test -s "$UPGRADE_APK"
NEW_APP_CERT="$("$TOOLS/apksigner" verify --print-certs "$UPGRADE_APK" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')"
NEW_TEST_CERT="$("$TOOLS/apksigner" verify --print-certs "$TEST_APK" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')"
if [[ -z "$NEW_APP_CERT" || "$NEW_APP_CERT" != "$NEW_TEST_CERT" ]]; then
  echo "::error::1.3.0 release test APK is not signed with the app release certificate."
  echo "app=$NEW_APP_CERT"
  echo "test=$NEW_TEST_CERT"
  exit 1
fi

# Phase 3: update the installed 1.1.0 app in place. Never uninstall or clear app data.
adb install -r "$UPGRADE_APK"
capture_state /tmp/athar-v1.3-after-upgrade
compare_states /tmp/athar-v1.1-state /tmp/athar-v1.3-after-upgrade

# Phase 4: exercise the 1.3.0 UI against the upgraded release installation.
adb install -r -t "$TEST_APK"
run_instrumentation "1.3.0"
adb shell am start -n com.ahmad.athar/.MainActivity
sleep 3

# Phase 5: verify the installable release package and its offline behavior.
mkdir -p "$WORKSPACE/apk-diagnostics"
"$TOOLS/zipalign" -c -v 4 "$RELEASE_APK" > "$WORKSPACE/apk-diagnostics/release-zipalign.txt"
"$TOOLS/apksigner" verify --verbose --print-certs --min-sdk-version 26 --max-sdk-version 33 "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-signature.txt"
"$TOOLS/aapt" dump badging "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-badging.txt"
"$TOOLS/aapt" dump permissions "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-permissions.txt"

grep -q "name='com.ahmad.athar' versionCode='4' versionName='1.3.0'" "$WORKSPACE/apk-diagnostics/release-badging.txt"
grep -q '74aea5a86acda614bf6c1c073b42374422f1e10e273352fdf587d3eb1a94abc5' "$WORKSPACE/apk-diagnostics/release-signature.txt"
if grep -q 'android.permission.INTERNET' "$WORKSPACE/apk-diagnostics/release-permissions.txt"; then
  echo '::error::Athar must remain offline and must not request INTERNET permission.'
  exit 1
fi

cp "$RELEASE_APK" "$WORKSPACE/apk-diagnostics/athar-1.3.0.apk"
cp "$DEBUG_APK" "$WORKSPACE/apk-diagnostics/athar-1.3.0-debug.apk"
sha256sum "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-sha256.txt"
stat -c '%n %s bytes' "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-size.txt"
adb exec-out screencap -p > "$WORKSPACE/apk-diagnostics/athar-1.3.0-ui.png"

{
  echo "## Athar 1.3.0 verification"
  echo "- Source baseline: original 1.1.0"
  echo "- Direct package upgrade: 1.1.0 → 1.3.0 using adb install -r"
  echo "- Room rows and DataStore preferences preserved byte-for-byte"
  echo "- Adhkar reset, hardware back, tasbih, and bundled imagery instrumentation tests passed"
  echo "- Release package: com.ahmad.athar, versionCode 4, versionName 1.3.0"
  echo "- Permanent signing certificate verified"
  echo "- Offline check: no INTERNET permission"
  cat "$WORKSPACE/apk-diagnostics/release-size.txt"
  cat "$WORKSPACE/apk-diagnostics/release-sha256.txt"
  cat "$WORKSPACE/apk-diagnostics/release-badging.txt"
} >> "$GITHUB_STEP_SUMMARY"

# Final package launch check: data retention has already been compared after the in-place upgrade.
adb shell am force-stop com.ahmad.athar
adb uninstall com.ahmad.athar >/dev/null
adb install --no-incremental "$RELEASE_APK"
adb shell monkey -p com.ahmad.athar 1
sleep 2
release_info="$(adb shell dumpsys package com.ahmad.athar)"
grep -q 'versionName=1.3.0' <<< "$release_info"
echo "Athar 1.3.0 signed release APK installed and launched successfully."
