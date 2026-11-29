from pathlib import Path
import re

ROOT = Path("athar_android")
gradle_file = ROOT / "app/build.gradle.kts"
app_file = ROOT / "app/src/main/java/com/ahmad/athar/ui/AtharApp.kt"
verify_file = ROOT / "scripts/verify_source.py"

gradle = gradle_file.read_text(encoding="utf-8")
if not re.search(r"versionCode\s*=", gradle) or not re.search(r"versionName\s*=", gradle):
    raise SystemExit("Android versionCode/versionName entries were not found")
gradle_new = re.sub(r"versionCode\s*=\s*\d+", "versionCode = 2", gradle, count=1)
gradle_new = re.sub(r'versionName\s*=\s*"[^"]+"', 'versionName = "1.1.0"', gradle_new, count=1)
if 'versionName = "1.1.0"' not in gradle_new or "versionCode = 2" not in gradle_new:
    raise SystemExit("Could not update Android versionCode/versionName")
if 'testBuildType = "upgradeTest"' not in gradle_new:
    if "android {" not in gradle_new:
        raise SystemExit("Android Gradle block missing")
    gradle_new = gradle_new.replace("android {", 'android {\n    testBuildType = "upgradeTest"', 1)
    build_types_anchor = "    buildTypes {"
    build_types = """    buildTypes {
        create("upgradeTest") {
            initWith(getByName("release"))
            signingConfig = signingConfigs.getByName("release")
            isDebuggable = true
            isMinifyEnabled = false
        }
"""
    if build_types_anchor not in gradle_new:
        raise SystemExit("Android buildTypes block missing")
    gradle_new = gradle_new.replace(build_types_anchor, build_types, 1)
gradle_file.write_text(gradle_new, encoding="utf-8")

# Compose and AndroidX instrumentation test dependencies required by androidTest.
deps_anchor = '    debugImplementation("androidx.compose.ui:ui-tooling")'
if deps_anchor not in gradle_new:
    raise SystemExit("Gradle dependency insertion point not found")
test_deps = [
    '    androidTestImplementation("androidx.compose.ui:ui-test-junit4")',
    '    debugImplementation("androidx.compose.ui:ui-test-manifest")',
    '    androidTestImplementation("androidx.test.ext:junit:1.3.0")',
    '    androidTestImplementation("androidx.test:runner:1.7.0")',
    '    add("upgradeTestImplementation", "androidx.compose.ui:ui-test-manifest")',
]
for dependency in test_deps:
    if dependency not in gradle_new:
        gradle_new = gradle_new.replace(deps_anchor, dependency + "\n" + deps_anchor, 1)
gradle_file.write_text(gradle_new, encoding="utf-8")

app = app_file.read_text(encoding="utf-8")
reset_block = """                                        if ((progress[dhikr.id] ?: 0) >= dhikr.target) {
                                            progress[dhikr.id] = 0
                                            scope.launch { dao.saveProgress(ProgressEntity(profile.id, dhikr.id, 0, false)) }
                                        }
"""
reset_count = app.count(reset_block)
if reset_count != 2:
    raise SystemExit(f"Expected the completed-dhikr reset in exactly two entry points, found {reset_count}")
app = app.replace(reset_block, "")
old_button = '            ) { Text("تم الذكر", fontSize = 18.sp, fontWeight = FontWeight.SemiBold) }'
new_button = '            ) { Text(if (count >= dhikr.target) "أُنجز هذا الذكر" else "تم الذكر", fontSize = 18.sp, fontWeight = FontWeight.SemiBold) }'
if old_button not in app:
    raise SystemExit("Reader completion button not found")
app = app.replace(old_button, new_button, 1)
app_file.write_text(app, encoding="utf-8")

# The section-list row includes its ordinal before the dhikr title; match the title as a substring.
navigation_test = ROOT / "app/src/androidTest/java/com/ahmad/athar/AtharNavigationTest.kt"
if navigation_test.exists():
    test_text = navigation_test.read_text(encoding="utf-8")
    old_lookup = 'composeRule.onNodeWithText("دعاء الصباح").performClick()'
    new_lookup = 'composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()'
    if old_lookup in test_text:
        test_text = test_text.replace(old_lookup, new_lookup, 1)
    elif new_lookup not in test_text:
        raise SystemExit("The morning dhikr UI test selector could not be found")
    navigation_test.write_text(test_text, encoding="utf-8")

# Keep the in-app version string and the package metadata in sync.
if verify_file.exists():
    verify = verify_file.read_text(encoding="utf-8")
    if "release version" not in verify.lower():
        verify += """
check('versionCode = 2' in (ROOT / 'app/build.gradle.kts').read_text(encoding='utf-8') and 'versionName = "1.1.0"' in (ROOT / 'app/build.gradle.kts').read_text(encoding='utf-8'), 'Android package metadata is version 1.1.0 with an increased versionCode')
check('"الإصدار 1.1.0"' in (ROOT / 'app/src/main/java/com/ahmad/athar/ui/AtharApp.kt').read_text(encoding='utf-8'), 'In-app version label matches the APK version')
check('progress[dhikr.id] = 0' not in (ROOT / 'app/src/main/java/com/ahmad/athar/ui/AtharApp.kt').read_text(encoding='utf-8'), 'Opening a completed dhikr no longer erases saved progress')
"""
    verify_file.write_text(verify, encoding="utf-8")

print("Applied Athar 1.1.0 consistency and progress-preservation patch.")
