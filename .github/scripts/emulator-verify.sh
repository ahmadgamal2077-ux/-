#!/usr/bin/env bash
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:?GITHUB_WORKSPACE is required}"
ATHAR="$WORKSPACE/athar_android"
cd "$WORKSPACE"

# Keep the target app installed after instrumentation so its test data can
# be inspected and compared during the in-place upgrade.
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

# Stabilize asynchronous first-run profile creation.
python3 - <<'PYTESTPATCH'
from pathlib import Path
path = Path('athar_android/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt')
source = path.read_text(encoding='utf-8')
if 'import androidx.compose.ui.test.onAllNodesWithText' not in source:
    source = source.replace(
        'import androidx.compose.ui.test.onNodeWithText',
        'import androidx.compose.ui.test.onNodeWithText' + chr(10) + 'import androidx.compose.ui.test.onAllNodesWithText',
        1,
    )
anchor = '        composeRule.onNodeWithText("إنشاء", substring = false).performClick()'
waits = '''        composeRule.onNodeWithText("إنشاء", substring = false).performClick()
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("أهلًا بك في أثر").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("أذكار الصباح").fetchSemanticsNodes().isNotEmpty()
        }
'''
if 'composeRule.waitUntil(10_000)' not in source:
    if anchor not in source:
        raise SystemExit('First-run profile creation step not found')
    source = source.replace(anchor, waits.rstrip(), 1)
path.write_text(source, encoding='utf-8')
PYTESTPATCH

run_instrumentation_tests
adb shell am force-stop com.ahmad.athar

capture_state() {
  local out="$1"
  mkdir -p "$out"
  # Query Room through SQLite on-device. Feed SQL via stdin so the remote
  # Android shell never interprets SQL pipes or UNION keywords as shell syntax.
  cat > "$out/room-state.sql" <<'SQL'
SELECT 'P|' || id || '|' || name || '|' || createdAt FROM profiles
UNION ALL
SELECT 'R|' || profileId || '|' || dhikrId || '|' || count || '|' || completed || '|' || updatedAt FROM dhikr_progress
UNION ALL
SELECT 'F|' || profileId || '|' || dhikrId FROM favorites
UNION ALL
SELECT 'A|' || id || '|' || profileId || '|' || title || '|' || text || '|' || target || '|' || createdAt FROM personal_adhkar
UNION ALL
SELECT 'J|' || profileId || '|' || body || '|' || updatedAt FROM journal_notes
ORDER BY 1;
SQL
  echo "Capturing local Room rows into $out"
  sql_query="$(cat "$out/room-state.sql")"
  timeout 60s adb shell "run-as com.ahmad.athar sqlite3 -separator '|' databases/athar_local.db \"$sql_query\"" \
    > "$out/room-state.txt"
  tr -d '\r' < "$out/room-state.txt" > "$out/room-state.clean"
  mv "$out/room-state.clean" "$out/room-state.txt"
  test -s "$out/room-state.txt"
  timeout 30s adb shell run-as com.ahmad.athar sha256sum files/datastore/athar_preferences.preferences_pb \
    | awk '{print $1}' > "$out/preferences-sha256.txt"
  test -s "$out/preferences-sha256.txt"
}

capture_state /tmp/athar-before-upgrade
python3 - <<'PY'
from pathlib import Path
lines = Path('/tmp/athar-before-upgrade/room-state.txt').read_text(encoding='utf-8').splitlines()
assert any(line.startswith('P|') and line.split('|')[2] == 'اختبار' for line in lines), f'Expected test profile was not saved: {lines!r}'
assert any(line.startswith('R|') and '|morning_001|' in line and int(line.split('|')[3]) >= 1 for line in lines), f'Expected reader progress was not saved: {lines!r}'
print('Previous 1.1.0 app data captured through SQLite: profile and reader progress are present.')
PY

base64 --decode "$WORKSPACE/.github/scripts/apply-ivory-ui-v4.py.gz.b64" | gzip -dc > /tmp/apply-ivory-ui-v4.py
python3 /tmp/apply-ivory-ui-v4.py
# Refuse to continue unless the new UI, test, and version are actually present.
grep -q 'versionCode = 3' "$ATHAR/app/build.gradle.kts"
grep -q 'versionName = "1.2.0"' "$ATHAR/app/build.gradle.kts"
grep -q 'fun refinedHomeAndBottomNavigationAreVisible()' "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt"
tar -czf /tmp/athar-source-upgraded.tar.gz -C "$WORKSPACE" athar_android
python3 - <<'PYUITEST'
from pathlib import Path
path = Path('athar_android/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt')
source = path.read_text(encoding='utf-8')
old = '''        composeRule.waitForIdle()
        composeRule.onNodeWithText("أهلًا بك في أثر").assertIsDisplayed()'''
new = '''        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("الرئيسية").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText("الرئيسية").performClick()
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("أهلًا بك في أثر").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText("أهلًا بك في أثر").assertIsDisplayed()'''
if old in source:
    source = source.replace(old, new, 1)
path.write_text(source, encoding='utf-8')
PYUITEST
python3 "$ATHAR/scripts/verify_source.py"
gradle --no-daemon -p "$ATHAR" testDebugUnitTest lintDebug assembleDebug assembleDebugAndroidTest assembleRelease

adb install -r --no-incremental "$ATHAR/app/build/outputs/apk/debug/app-debug.apk"
package_info="$(adb shell dumpsys package com.ahmad.athar)"
grep -q 'versionName=1.2.0' <<< "$package_info"
adb shell am start -n com.ahmad.athar/.MainActivity
sleep 3
adb shell am force-stop com.ahmad.athar
capture_state /tmp/athar-after-upgrade

python3 - <<'PY'
from pathlib import Path
before = Path('/tmp/athar-before-upgrade/room-state.txt').read_text(encoding='utf-8')
after = Path('/tmp/athar-after-upgrade/room-state.txt').read_text(encoding='utf-8')
assert before == after, f'Room records changed during update:\\nbefore={before!r}\\nafter={after!r}'
before_preferences = Path('/tmp/athar-before-upgrade/preferences-sha256.txt').read_text().strip()
after_preferences = Path('/tmp/athar-after-upgrade/preferences-sha256.txt').read_text().strip()
assert before_preferences == after_preferences, 'DataStore preferences changed during the update'
print('PASS: all Room table rows and DataStore preferences survived the 1.1.0 -> 1.2.0 in-place update.')
PY

{
  echo '## In-place upgrade verification'
  echo '- Updated 1.1.0 to 1.2.0 with adb install -r.'
  echo '- Verified profiles, reading progress, favorites, personal adhkar, and journal rows are identical.'
  echo '- Verified DataStore preferences have an identical SHA-256.'
} >> "$GITHUB_STEP_SUMMARY"

adb shell am force-stop com.ahmad.athar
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
