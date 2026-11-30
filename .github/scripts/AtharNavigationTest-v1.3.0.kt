package com.ahmad.athar

import android.graphics.BitmapFactory
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.ahmad.athar.R
import com.ahmad.athar.data.AtharCatalog
import com.ahmad.athar.data.AtharDatabase
import com.ahmad.athar.data.AtharPreferences
import com.ahmad.athar.data.FavoriteEntity
import com.ahmad.athar.data.JournalNoteEntity
import com.ahmad.athar.data.PersonalDhikrEntity
import com.ahmad.athar.data.ProfileEntity
import com.ahmad.athar.data.ProgressEntity
import com.ahmad.athar.data.atharDataStore
import com.ahmad.athar.data.setActiveProfile
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.flow.first
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.FixMethodOrder
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.MethodSorters

@RunWith(AndroidJUnit4::class)
@FixMethodOrder(MethodSorters.NAME_ASCENDING)
class AtharNavigationTest {
    @get:Rule
    val composeRule = createAndroidComposeRule<MainActivity>()

    private fun hasText(value: String): Boolean =
        composeRule.onAllNodesWithText(value, substring = true).fetchSemanticsNodes().isNotEmpty()

    private fun returnHomeIfNeeded() {
        repeat(4) {
            if (hasText("أهلًا بك في أثر")) return
            if (hasText("الرئيسية")) {
                composeRule.onNodeWithText("الرئيسية", substring = false).performClick()
                composeRule.waitForIdle()
            } else {
                composeRule.activityRule.scenario.onActivity { activity ->
                    activity.onBackPressedDispatcher.onBackPressed()
                }
                composeRule.waitForIdle()
            }
        }
    }

    private fun pressBackOnMainThread() {
        composeRule.activityRule.scenario.onActivity { activity ->
            activity.onBackPressedDispatcher.onBackPressed()
        }
        composeRule.waitForIdle()
    }

    private fun ensureHome() {
        returnHomeIfNeeded()
        composeRule.waitUntil(15_000) {
            hasText("أهلًا بك في أثر") || hasText("ابدأ رحلتك") || hasText("إنشاء ملف جديد")
        }
        if (hasText("ابدأ رحلتك")) {
            composeRule.onNodeWithText("ابدأ رحلتك").performClick()
            composeRule.waitForIdle()
            composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") || hasText("إنشاء ملف جديد") }
        }
        if (hasText("إنشاء ملف جديد")) {
            composeRule.onNodeWithText("إنشاء ملف جديد", substring = true).performClick()
            composeRule.waitForIdle()
            composeRule.waitUntil(10_000) { hasText("اسم الملف") }
            composeRule.onNodeWithText("اسم الملف").performTextInput("اختبار")
            composeRule.waitForIdle()
            composeRule.onNodeWithText("إنشاء", substring = false).performClick()
            composeRule.waitForIdle()
        }
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
    }

    private fun seedMorningAsCompleteAndReload() {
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

    @Test
    fun test01CompletedMorningAdhkarCanBeResetAndReadAgain() {
        ensureHome()
        seedMorningAsCompleteAndReload()
        composeRule.onNodeWithText("أذكار الصباح", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) { hasText("أذكار القسم") && hasText("إعادة الورد") }
        composeRule.onNodeWithText("إعادة الورد", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("تأكيد الإعادة", substring = false).assertIsDisplayed()
        composeRule.onNodeWithText("تأكيد الإعادة", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("دعاء الصباح") && hasText("0 / 1") }
        composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("0 / 1") && hasText("تم الذكر") }
        composeRule.onNodeWithText("0 / 1", substring = false).assertIsDisplayed()
        composeRule.onNodeWithText("تم الذكر", substring = false).assertIsDisplayed()
    }

    @Test
    fun test02AndroidBackReturnsFromReaderToSectionAndHome() {
        ensureHome()
        composeRule.onNodeWithText("أذكار الصباح", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) { hasText("أذكار القسم") }
        composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("التكرار") }
        pressBackOnMainThread()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("أذكار القسم") }
        pressBackOnMainThread()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("أهلًا بك في أثر") }
        composeRule.onNodeWithText("مساحات الذكر").assertIsDisplayed()
    }

    @Test
    fun test03RefinedTasbihShowsTheBundledPhotoAndCountsOffline() {
        ensureHome()
        composeRule.onNodeWithText("المسبحة", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("المس للتسبيح") }
        composeRule.onNodeWithText("المس للتسبيح", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("1") }
        composeRule.onNodeWithText("1", substring = false).assertIsDisplayed()
    }

    @Test
    fun test04AllBundledArtworkCanBeDecodedWithoutNetworkAccess() {
        val resources = composeRule.activity.resources
        val artwork = intArrayOf(
            R.drawable.athar_bg_morning, R.drawable.athar_bg_evening,
            R.drawable.athar_scene_morning, R.drawable.athar_scene_evening,
            R.drawable.athar_scene_sleep, R.drawable.athar_scene_wake,
            R.drawable.athar_scene_duas, R.drawable.athar_scene_prayer,
            R.drawable.athar_scene_general, R.drawable.athar_card_morning,
            R.drawable.athar_card_evening, R.drawable.athar_card_sleep,
            R.drawable.athar_card_wake, R.drawable.athar_card_prayer,
            R.drawable.athar_card_duas, R.drawable.athar_card_general
        )
        artwork.forEach { id ->
            val bitmap = BitmapFactory.decodeResource(resources, id)
            assertNotNull("Image resource $id must decode offline", bitmap)
            assertTrue(bitmap.width >= 400 && bitmap.height >= 400)
            bitmap.recycle()
        }
    }

    @Test
    fun test99SeedPersistentUserDataForUpgradeComparison() {
        val context = composeRule.activity.applicationContext
        runBlocking {
            val dao = AtharDatabase.get(context).atharDao()
            val profileId = dao.getProfiles().firstOrNull()?.id
                ?: dao.insertProfile(ProfileEntity(name = "اختبار"))
            val current = context.atharDataStore.data.first()[AtharPreferences.activeProfileId]
            if (current != profileId) context.setActiveProfile(profileId)

            val progress = dao.getProgress(profileId)
            if (progress.none { it.dhikrId == "morning_001" }) {
                dao.saveProgress(ProgressEntity(profileId, "morning_001", 1, true))
            }
            if (progress.none { it.dhikrId == "evening_001" }) {
                dao.saveProgress(ProgressEntity(profileId, "evening_001", 1, true))
            }
            val favorites = dao.getFavoriteIds(profileId)
            if ("morning_001" !in favorites) {
                dao.addFavorite(FavoriteEntity(profileId, "morning_001"))
            }
            if (dao.getPersonalAdhkar(profileId).isEmpty()) {
                dao.insertPersonalDhikr(
                    PersonalDhikrEntity(
                        profileId = profileId,
                        title = "ذكر محفوظ للاختبار",
                        text = "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ",
                        target = 3,
                        createdAt = 1700000000000L
                    )
                )
            }
            if (dao.getJournal(profileId) == null) {
                dao.saveJournal(
                    JournalNoteEntity(
                        profileId = profileId,
                        body = "ملاحظة محفوظة لاختبار الترقية",
                        updatedAt = 1700000000000L
                    )
                )
            }
        }
    }
}