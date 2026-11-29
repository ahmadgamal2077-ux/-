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
  # Stop the app before capture and copy the database plus SQLite WAL files
  # directly from the app sandbox. Parse the copied database on the runner.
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
import hashlib, json, pathlib, sqlite3, sys
out = pathlib.Path(sys.argv[1])
db_path = out / "athar_local.db"
db = sqlite3.connect(str(db_path))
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
(out / "room-state.txt").write_text("\\n".join(rows) + "\\n", encoding="utf-8")
prefs = (out / "athar_preferences.preferences_pb").read_bytes()
(out / "preferences-sha256.txt").write_text(hashlib.sha256(prefs).hexdigest() + "\\n")
db.close()
print(f"Captured {len(rows)} local Room rows from {db_path.name}")
PYROOM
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
python3 - <<'PYUITEST'
from pathlib import Path

path = Path('athar_android/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt')
source = path.read_text(encoding='utf-8')
if 'import androidx.compose.ui.test.onAllNodesWithText' not in source:
    source = source.replace(
        'import androidx.compose.ui.test.onNodeWithText',
        'import androidx.compose.ui.test.onNodeWithText' + chr(10) + 'import androidx.compose.ui.test.onAllNodesWithText',
        1,
    )

def replace_function(text, name, replacement):
    marker = f'    fun {name}() {{'
    start = text.index(marker)
    brace = text.index('{', start)
    depth = 0
    end = None
    for index in range(brace, len(text)):
        if text[index] == '{':
            depth += 1
        elif text[index] == '}':
            depth -= 1
            if depth == 0:
                end = index + 1
                break
    if end is None:
        raise SystemExit(f'Unclosed Kotlin function: {name}')
    return text[:start] + replacement + text[end:]

first_run = '''    fun firstRunCanReachReaderAndAdvanceWithOneTap() {
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("ابدأ رحلتك").fetchSemanticsNodes().isNotEmpty() ||
                composeRule.onAllNodesWithText("أهلًا بك في أثر").fetchSemanticsNodes().isNotEmpty() ||
                composeRule.onAllNodesWithText("إنشاء ملف جديد").fetchSemanticsNodes().isNotEmpty()
        }
        if (composeRule.onAllNodesWithText("ابدأ رحلتك").fetchSemanticsNodes().isNotEmpty()) {
            composeRule.onNodeWithText("ابدأ رحلتك").performClick()
        }
        if (composeRule.onAllNodesWithText("إنشاء ملف جديد").fetchSemanticsNodes().isNotEmpty()) {
            composeRule.onNodeWithText("إنشاء ملف جديد", substring = true).performClick()
        }
        if (composeRule.onAllNodesWithText("اسم الملف").fetchSemanticsNodes().isNotEmpty()) {
            composeRule.onNodeWithText("اسم الملف").performTextInput("اختبار")
            composeRule.onNodeWithText("إنشاء", substring = false).performClick()
        }
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("أذكار الصباح").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText("أذكار الصباح").performClick()
        composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()
        composeRule.onNodeWithText("تم الذكر").performClick()
        composeRule.onNodeWithText("سيّد الاستغفار").assertIsDisplayed()
    }'''

home = '''    fun refinedHomeAndBottomNavigationAreVisible() {
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("ابدأ رحلتك").fetchSemanticsNodes().isNotEmpty() ||
                composeRule.onAllNodesWithText("أهلًا بك في أثر").fetchSemanticsNodes().isNotEmpty() ||
                composeRule.onAllNodesWithText("إنشاء ملف جديد").fetchSemanticsNodes().isNotEmpty()
        }
        if (composeRule.onAllNodesWithText("ابدأ رحلتك").fetchSemanticsNodes().isNotEmpty()) {
            composeRule.onNodeWithText("ابدأ رحلتك").performClick()
        }
        if (composeRule.onAllNodesWithText("إنشاء ملف جديد").fetchSemanticsNodes().isNotEmpty()) {
            composeRule.onNodeWithText("إنشاء ملف جديد", substring = true).performClick()
        }
        if (composeRule.onAllNodesWithText("اسم الملف").fetchSemanticsNodes().isNotEmpty()) {
            composeRule.onNodeWithText("اسم الملف").performTextInput("واجهة اختبار")
            composeRule.onNodeWithText("إنشاء", substring = false).performClick()
        }
        composeRule.waitUntil(10_000) {
            composeRule.onAllNodesWithText("أهلًا بك في أثر").fetchSemanticsNodes().isNotEmpty()
        }
        composeRule.onNodeWithText("أهلًا بك في أثر").assertIsDisplayed()
        composeRule.onNodeWithText("مساحات الذكر").assertIsDisplayed()
        composeRule.onNodeWithText("الرئيسية").assertIsDisplayed()
        composeRule.onNodeWithText("وردي").assertIsDisplayed()
        composeRule.onNodeWithText("المسبحة").assertIsDisplayed()
        composeRule.onNodeWithText("المزيد").assertIsDisplayed()
        composeRule.onNodeWithText("الرئيسية").performClick()
        composeRule.onNodeWithText("المسبحة").performClick()
        composeRule.onNodeWithText("اختر الذكر").assertIsDisplayed()
        composeRule.onNodeWithText("المس للعدّ").performClick()
        composeRule.onNodeWithText("1").assertIsDisplayed()
    }'''

source = replace_function(source, 'firstRunCanReachReaderAndAdvanceWithOneTap', first_run)
source = replace_function(source, 'refinedHomeAndBottomNavigationAreVisible', home)
path.write_text(source, encoding='utf-8')
print('Updated Android UI tests to seed a profile when onboarding is shown, regardless of test order.')
PYUITES
tar -czf /tmp/athar-source-upgraded.tar.gz -C "$WORKSPACE" athar_androidT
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
