#!/usr/bin/env bash
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:?GITHUB_WORKSPACE is required}"
ATHAR="$WORKSPACE/athar_android"
cd "$WORKSPACE"

gradle --no-daemon -p "$ATHAR" connectedDebugAndroidTest
adb shell am force-stop com.ahmad.athar

capture_state() {
  local out="$1"
  mkdir -p "$out"
  adb exec-out run-as com.ahmad.athar cat databases/athar_local.db > "$out/athar_local.db"
  test -s "$out/athar_local.db"
  for sidecar in athar_local.db-wal athar_local.db-shm; do
    if adb exec-out run-as com.ahmad.athar cat "databases/$sidecar" > "$out/$sidecar" 2>/dev/null; then
      test -s "$out/$sidecar" || rm -f "$out/$sidecar"
    else
      rm -f "$out/$sidecar"
    fi
  done
  adb exec-out run-as com.ahmad.athar cat files/datastore/athar_preferences.preferences_pb > "$out/athar_preferences.preferences_pb"
  test -s "$out/athar_preferences.preferences_pb"
}

capture_state /tmp/athar-before-upgrade
python3 - <<'PY'
import json, sqlite3
db = sqlite3.connect('/tmp/athar-before-upgrade/athar_local.db')
profiles = db.execute('SELECT id, name FROM profiles ORDER BY id').fetchall()
progress = db.execute('SELECT profileId, dhikrId, count, completed FROM dhikr_progress ORDER BY profileId, dhikrId').fetchall()
assert any(name == 'اختبار' for _, name in profiles), f'Expected test profile was not saved: {profiles!r}'
assert any(dhikr == 'morning_001' and count >= 1 for _, dhikr, count, _ in progress), f'Expected reader progress was not saved: {progress!r}'
with open('/tmp/athar-before-upgrade/state.json', 'w', encoding='utf-8') as file:
    json.dump({'profiles': profiles, 'progress': progress}, file, ensure_ascii=False)
print('Previous 1.1.0 app data captured: profile and reader progress are present.')
PY

base64 --decode "$WORKSPACE/.github/scripts/apply-ivory-ui-v4.py.gz.b64" | gzip -dc > /tmp/apply-ivory-ui-v4.py
python3 /tmp/apply-ivory-ui-v4.py
tar -czf /tmp/athar-source-inspection.tar.gz -C "$WORKSPACE" athar_android
python3 "$ATHAR/scripts/verify_source.py"
gradle --no-daemon -p "$ATHAR" testDebugUnitTest lintDebug assembleDebug assembleRelease

adb install -r --no-incremental "$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
package_info="$(adb shell dumpsys package com.ahmad.athar)"
grep -q 'versionName=1.2.0' <<< "$package_info"
adb shell am start -n com.ahmad.athar/.MainActivity
sleep 3
adb shell am force-stop com.ahmad.athar
capture_state /tmp/athar-after-upgrade

python3 - <<'PY'
import sqlite3
def read_state(path):
    db = sqlite3.connect(path + '/athar_local.db')
    profiles = db.execute('SELECT id, name FROM profiles ORDER BY id').fetchall()
    progress = db.execute('SELECT profileId, dhikrId, count, completed FROM dhikr_progress ORDER BY profileId, dhikrId').fetchall()
    return {'profiles': profiles, 'progress': progress}
before = read_state('/tmp/athar-before-upgrade')
after = read_state('/tmp/athar-after-upgrade')
assert before == after, f'Local Room data changed during update: before={before!r}; after={after!r}'
with open('/tmp/athar-before-upgrade/athar_preferences.preferences_pb', 'rb') as f:
    before_preferences = f.read()
with open('/tmp/athar-after-upgrade/athar_preferences.preferences_pb', 'rb') as f:
    after_preferences = f.read()
assert before_preferences == after_preferences, 'DataStore preferences changed during the update'
print('PASS: profile, reader progress, and local preferences survived the 1.1.0 -> 1.2.0 in-place update.')
PY

{
  echo '## In-place upgrade verification'
  echo '- Updated 1.1.0 to 1.2.0 with adb install -r.'
  echo '- Verified all profile rows and all reader progress rows are identical.'
  echo '- Verified DataStore preferences are byte-identical.'
} >> "$GITHUB_STEP_SUMMARY"

adb shell am force-stop com.ahmad.athar
adb shell pm clear com.ahmad.athar
gradle --no-daemon -p "$ATHAR" connectedDebugAndroidTest
adb shell am force-stop com.ahmad.athar
adb shell am start -n com.ahmad.athar/.MainActivity
sleep 3

mkdir -p "$WORKSPACE/apk-diagnostics"
adb exec-out screencap -p > "$WORKSPACE/apk-diagnostics/athar-home-1.2.0.png"

TOOLS="$ANDROID_HOME/build-tools/37.0.0"
RELEASE_APK="$ATHAR/app/build/outputs/apk/release/app-release.apk"
"$TOOLS/zipalign" -c -v 4 "$RELEASE_APK" > "$WORKSPACE/apk-diagnostics/release-zipalign.txt"
"$TOOLS/apksigner" verify --verbose --print-certs --min-sdk-version 26 --max-sdk-version 33 "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-signature.txt"
"$TOOLS/aapt" dump badging "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-badging.txt"
"$TOOLS/aapt" dump permissions "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-permissions.txt"
"$TOOLS/aapt" dump xmltree "$RELEASE_APK" AndroidManifest.xml > "$WORKSPACE/apk-diagnostics/release-manifest-tree.txt"
grep -q "name='com.ahmad.athar' versionCode='3' versionName='1.2.0'" "$WORKSPACE/apk-diagnostics/release-badging.txt"
grep -q '74aea5a86acda614bf6c1c073b42374422f1e10e273352fdf587d3eb1a94abc5' "$WORKSPACE/apk-diagnostics/release-signature.txt"
if grep -q 'android.permission.INTERNET' "$WORKSPACE/apk-diagnostics/release-permissions.txt"; then
  echo '::error::Athar must remain fully offline and must not request INTERNET permission.'
  exit 1
fi
cp "$RELEASE_APK" "$WORKSPACE/apk-diagnostics/athar-release.apk"
sha256sum "$WORKSPACE/apk-diagnostics/athar-release.apk" | tee "$WORKSPACE/apk-diagnostics/release-sha256.txt"

adb shell am force-stop com.ahmad.athar
adb uninstall com.ahmad.athar >/dev/null 2>&1 || true
adb install --no-incremental "$RELEASE_APK"
adb shell monkey -p com.ahmad.athar 1
sleep 2
package_info="$(adb shell dumpsys package com.ahmad.athar)"
grep -q 'versionName=1.2.0' <<< "$package_info"
echo 'Athar 1.2.0 signed release APK installed and launched on Android 13.'
