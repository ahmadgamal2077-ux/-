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

# Reconstruct only the brand assets committed to the isolated 1.4.0 branch.
mkdir -p /tmp/athar-asset-parts /tmp/assets
cat "$WORKSPACE"/.github/scripts/asset-parts/part-* > /tmp/athar-assets.zip.b64
base64 --decode /tmp/athar-assets.zip.b64 > /tmp/athar-assets.zip
unzip -q -o /tmp/athar-assets.zip -d /tmp/athar-asset-parts
for asset in /tmp/athar-asset-parts/*; do
  base64 -w0 "$asset" > "/tmp/assets/$(basename "$asset").b64"
done
test -s /tmp/assets/athar_home_background.webp.b64
test -s /tmp/assets/athar_reader_background.webp.b64
test -s /tmp/assets/athar_logo.webp.b64
test -s /tmp/assets/athar_launcher_foreground.webp.b64
test -s /tmp/assets/athar_splash_logo.webp.b64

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
    f"{i}    val completed = items.isNotEmpty() && items.all {{ (progress[it.id] ?: 0) >= it.target }}\n"
    f"{i}    if (completed) resetCurrentSection(profile.id) else page = \"section\"\n"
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

base64 --decode "$WORKSPACE/.github/scripts/AtharNavigationTest-v1.4.0.kt.gz.b64" | gzip -dc > "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt"

# Make the 1.4.0 test prove the completed-section re-open rule, not the retired label.
python3 - "$ATHAR/app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt" <<'PYTEST'
from pathlib import Path
import re, sys
path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
imports = [
    "import com.ahmad.athar.data.AtharCatalog",
    "import com.ahmad.athar.data.AtharDatabase",
    "import com.ahmad.athar.data.AtharPreferences",
    "import com.ahmad.athar.data.FavoriteEntity",
    "import com.ahmad.athar.data.JournalNoteEntity",
    "import com.ahmad.athar.data.PersonalDhikrEntity",
    "import com.ahmad.athar.data.ProfileEntity",
    "import com.ahmad.athar.data.ProgressEntity",
    "import com.ahmad.athar.data.atharDataStore",
    "import com.ahmad.athar.data.setActiveProfile",
    "import kotlinx.coroutines.runBlocking",
    "import kotlinx.coroutines.flow.first",
    "import org.junit.FixMethodOrder",
    "import org.junit.runners.MethodSorters",
]
for line in imports:
    if line not in source:
        idx = source.find("\n", source.find("package "))
        source = source[:idx+1] + "\n" + line + source[idx+1:]
if "@FixMethodOrder(MethodSorters.NAME_ASCENDING)" not in source:
    source = source.replace("@RunWith(AndroidJUnit4::class)", "@RunWith(AndroidJUnit4::class)\n@FixMethodOrder(MethodSorters.NAME_ASCENDING)", 1)

if "private fun pressBackOnMainThread()" not in source:
    helper = """    private fun pressBackOnMainThread() {
        composeRule.activityRule.scenario.onActivity { activity ->
            activity.onBackPressedDispatcher.onBackPressed()
        }
        composeRule.waitForIdle()
    }

"""
    source = source.replace("    private fun ensureHome() {", helper + "    private fun ensureHome() {", 1)

source = source.replace("composeRule.activity.onBackPressedDispatcher.onBackPressed()", "pressBackOnMainThread()")
old_home = """    private fun ensureHome() {
        composeRule.waitUntil(15_000) {
            hasText("أهلًا بك في أثر") || hasText("ابدأ رحلتك") || hasText("إنشاء ملف جديد")
        }"""
new_home = """    private fun ensureHome() {
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) {
            hasText("أهلًا بك في أثر") || hasText("الرئيسية") || hasText("ابدأ رحلتك") || hasText("إنشاء ملف جديد")
        }
        if (!hasText("أهلًا بك في أثر") && hasText("الرئيسية")) {
            composeRule.onNodeWithText("الرئيسية", substring = false).performClick()
            composeRule.waitForIdle()
            composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") || hasText("إنشاء ملف جديد") }
        }"""
if old_home not in source:
    raise SystemExit("Could not locate ensureHome block for Compose readiness fix")
source = source.replace(old_home, new_home, 1)
seed_helper = """    private fun seedMorningAsCompleteAndReload() {
        val context = composeRule.activity.applicationContext
        runBlocking {
            val dao = AtharDatabase.get(context).atharDao()
            val profile = dao.getProfiles().firstOrNull() ?: error("The test profile was not created")
            AtharCatalog.forSection("morning").forEach { item ->
                dao.saveProgress(ProgressEntity(profile.id, item.id, item.target, true))
            }
        }
        composeRule.activityRule.scenario.recreate()
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
    }

"""
if "private fun seedMorningAsCompleteAndReload()" not in source:
    pos = source.find("    @Test")
    if pos < 0: raise SystemExit("Could not find test insertion point")
    source = source[:pos] + seed_helper + source[pos:]

new_test = """    @Test
    fun completedMorningAdhkarStartsANewRoundWhenReopened() {
        ensureHome()
        seedMorningAsCompleteAndReload()
        composeRule.onNodeWithText("أذكار الصباح", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) { hasText("أذكار القسم") && hasText("0 / 1") }
        composeRule.onNodeWithText("0 / 1", substring = false).assertIsDisplayed()
        composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("0 / 1") && hasText("تم الذكر") }
        composeRule.onNodeWithText("0 / 1", substring = false).assertIsDisplayed()
    }
"""
pattern = re.compile(r"(?s)    @Test\s+fun completedMorningAdhkarCanBeResetAndReadAgain\(\)\s*\{.*?(?=\n    @Test|\n\})")
if pattern.search(source):
    source = pattern.sub(new_test.rstrip(), source, count=1)
elif "completedMorningAdhkarStartsANewRoundWhenReopened" not in source:
    raise SystemExit("Could not find the existing completed-morning instrumentation test")

retention = """    @Test
    fun zzSeedPersistentUserDataForUpgradeComparison() {
        val context = composeRule.activity.applicationContext
        runBlocking {
            val dao = AtharDatabase.get(context).atharDao()
            val profileId = dao.getProfiles().firstOrNull()?.id
                ?: dao.insertProfile(ProfileEntity(name = "اختبار"))
            val current = context.atharDataStore.data.first()[AtharPreferences.activeProfileId]
            if (current != profileId) context.setActiveProfile(profileId)
            val progress = dao.getProgress(profileId)
            if (progress.none { it.dhikrId == "morning_001" }) dao.saveProgress(ProgressEntity(profileId, "morning_001", 1, true))
            if (progress.none { it.dhikrId == "evening_001" }) dao.saveProgress(ProgressEntity(profileId, "evening_001", 1, true))
            if ("morning_001" !in dao.getFavoriteIds(profileId)) dao.addFavorite(FavoriteEntity(profileId, "morning_001"))
            if (dao.getPersonalAdhkar(profileId).isEmpty()) {
                dao.insertPersonalDhikr(PersonalDhikrEntity(profileId = profileId, title = "ذكر محفوظ للاختبار", text = "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ", target = 3, createdAt = 1700000000000L))
            }
            if (dao.getJournal(profileId) == null) {
                dao.saveJournal(JournalNoteEntity(profileId = profileId, body = "ملاحظة محفوظة لاختبار الترقية", updatedAt = 1700000000000L))
            }
        }
    }
"""
if "zzSeedPersistentUserDataForUpgradeComparison" not in source:
    last = source.rfind("\n}")
    if last < 0: raise SystemExit("Could not locate end of instrumentation test class")
    source = source[:last] + "\n\n" + retention + source[last:]
path.write_text(source, encoding="utf-8")
print("Updated 1.4.0 instrumentation: automatic section restart and non-empty upgrade-retention fixture.")
PYTEST
(
  cd "$ATHAR"
  grep -q 'versionName = "1.4.0"' app/build.gradle.kts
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
sleep 3

mkdir -p "$WORKSPACE/apk-diagnostics"
"$TOOLS/zipalign" -c -v 4 "$RELEASE_APK" > "$WORKSPACE/apk-diagnostics/release-zipalign.txt"
"$TOOLS/apksigner" verify --verbose --print-certs --min-sdk-version 26 --max-sdk-version 33 "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-signature.txt"
"$TOOLS/aapt" dump badging "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-badging.txt"
"$TOOLS/aapt" dump permissions "$RELEASE_APK" | tee "$WORKSPACE/apk-diagnostics/release-permissions.txt"
grep -q "name='com.ahmad.athar' versionCode='5' versionName='1.4.0'" "$WORKSPACE/apk-diagnostics/release-badging.txt"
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
 echo "- Tests cover completed-section auto restart, reader Android back, personal-wird counter, and bundled offline artwork"
 echo "- Catalog: 43 adhkar across the existing sections; source references and grades included"
 echo "- Home background, universal dhikr-reader background, logo, launcher icon, and splash artwork bundled offline"
 echo "- Package: com.ahmad.athar, versionCode 5, versionName 1.4.0"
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
