#!/usr/bin/env python3
"""Add regression coverage for Athar 1.4.0 saved-progress resumption and bundled artwork."""
from pathlib import Path
import sys

path = Path(sys.argv[1]).resolve()
source = path.read_text(encoding="utf-8")
imports = (
    "import androidx.datastore.preferences.core.edit\n"
    "import com.ahmad.athar.data.AtharPreferences\n"
    "import com.ahmad.athar.data.atharDataStore\n"
)
if "import com.ahmad.athar.data.AtharPreferences" not in source:
    anchor = "import androidx.test.ext.junit.runners.AndroidJUnit4\n"
    if anchor not in source:
        raise SystemExit("Missing instrumentation import anchor")
    source = source.replace(anchor, anchor + imports, 1)

old_home = '''        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
        composeRule.onNodeWithText("مساحات الذكر").assertIsDisplayed()'''
new_home = '''        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") && hasText("أقسام الأذكار") }
        composeRule.onNodeWithText("أقسام الأذكار", substring = false).assertIsDisplayed()'''
if old_home in source:
    source = source.replace(old_home, new_home, 1)
elif new_home not in source:
    raise SystemExit("Could not align ensureHome() with current dashboard copy")

if "homeResumeCardReturnsToTheSavedIncompleteDhikrAndCount" not in source:
    anchor = '''    @Test
    fun androidBackReturnsFromReaderToSectionAndHome() {'''
    test = '''    @Test
    fun homeResumeCardReturnsToTheSavedIncompleteDhikrAndCount() {
        ensureHome()
        val morning = AtharCatalog.forSection("morning")
        val target = morning.firstOrNull { it.target > 1 }
            ?: throw AssertionError("The morning catalog needs a repeatable dhikr for resume testing")
        val context = composeRule.activity.applicationContext
        val dao = AtharDatabase.get(context).atharDao()
        val profileId = runBlocking { dao.getProfiles().firstOrNull()?.id }
            ?: throw AssertionError("The home screen must already have a local profile")
        val savedCount = 1

        runBlocking {
            dao.clearSectionProgress(profileId, "morning_")
            dao.saveProgress(ProgressEntity(profileId, target.id, savedCount, false))
            context.atharDataStore.edit { preferences ->
                preferences[AtharPreferences.lastSection(profileId)] = "morning"
                preferences[AtharPreferences.lastDhikr(profileId)] = target.id
            }
        }

        composeRule.activityRule.scenario.recreate()
        ensureHome()
        composeRule.onNodeWithText("أكمل وردك", substring = false).assertIsDisplayed().performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) {
            hasText(target.title) && hasText("$savedCount / " + target.target)
        }
        composeRule.onNodeWithText(target.title, substring = true).assertIsDisplayed()
        composeRule.onNodeWithText("$savedCount / " + target.target, substring = false).assertIsDisplayed()
    }

    @Test
    fun androidBackReturnsFromReaderToSectionAndHome() {'''
    if anchor not in source:
        raise SystemExit("Could not insert Home resume-card regression test")
    source = source.replace(anchor, test, 1)

old_art = '''            R.drawable.athar_card_general
        )'''
new_art = '''            R.drawable.athar_card_general,
            R.drawable.athar_home_background,
            R.drawable.athar_reader_background,
            R.drawable.athar_registration_background
        )'''
if old_art in source:
    source = source.replace(old_art, new_art, 1)
elif new_art not in source:
    raise SystemExit("Could not extend bundled artwork test")
path.write_text(source, encoding="utf-8")
print("PASS: Home resume regression and high-resolution backdrop tests installed.")
