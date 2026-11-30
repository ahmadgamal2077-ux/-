package com.ahmad.athar

import android.graphics.BitmapFactory
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.ahmad.athar.data.AtharDatabase
import com.ahmad.athar.data.ProgressEntity
import kotlinx.coroutines.runBlocking
import com.ahmad.athar.R
import com.ahmad.athar.data.AtharCatalog
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AtharNavigationTest {
    @get:Rule
    val composeRule = createAndroidComposeRule<MainActivity>()

    private fun hasText(value: String): Boolean =
        composeRule.onAllNodesWithText(value, substring = true).fetchSemanticsNodes().isNotEmpty()

    private fun ensureHome() {
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
        composeRule.onNodeWithText("مساحات الذكر").assertIsDisplayed()
    }

    private fun pressBackOnMainThread() {
        composeRule.activityRule.scenario.onActivity { activity ->
            activity.onBackPressedDispatcher.onBackPressed()
        }
        composeRule.waitForIdle()
    }

    @Test
    fun completedMorningAdhkarStartsANewRoundWhenReopened() {
        ensureHome()
        val morning = AtharCatalog.forSection("morning")
        assertTrue("The morning section must contain adhkar", morning.isNotEmpty())

        // Complete the entire CURRENT 1.4.0 morning catalog. The 1.3.0
        // upgrade fixture only knows the older catalog, so it cannot mark
        // the three newly introduced 1.4.0 entries as completed.
        val appContext = composeRule.activity.applicationContext
        val dao = AtharDatabase.get(appContext).atharDao()
        val profileId = runBlocking { dao.getProfiles().firstOrNull()?.id }
            ?: throw AssertionError("The upgrade fixture must preserve its profile")
        val favoritesBefore = runBlocking { dao.getFavoriteIds(profileId).toSet() }
        val eveningId = AtharCatalog.forSection("evening").first().id
        val eveningCountBefore = runBlocking {
            dao.getProgress(profileId).firstOrNull { it.dhikrId == eveningId }?.count ?: 0
        }

        runBlocking {
            morning.forEach { item ->
                dao.saveProgress(ProgressEntity(profileId, item.id, item.target, true))
            }
        }

        // Reload Compose state from Room before simulating the user's tap.
        composeRule.activityRule.scenario.recreate()
        ensureHome()
        composeRule.onNodeWithText("أذكار الصباح", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) {
            hasText("أذكار القسم") && hasText("0 / ${morning.size}")
        }
        composeRule.onNodeWithText("0 / ${morning.size}", substring = false).assertIsDisplayed()
        assertTrue(
            "A reset section must not display the manual restart action",
            composeRule.onAllNodesWithText("إعادة الورد", substring = false).fetchSemanticsNodes().isEmpty()
        )

        composeRule.waitUntil(10_000) {
            runBlocking {
                dao.getProgress(profileId).none { it.dhikrId.startsWith("morning_") }
            }
        }
        val eveningCountAfter = runBlocking {
            dao.getProgress(profileId).firstOrNull { it.dhikrId == eveningId }?.count ?: 0
        }
        val favoritesAfter = runBlocking { dao.getFavoriteIds(profileId).toSet() }
        assertEquals("Resetting morning must not change evening progress", eveningCountBefore, eveningCountAfter)
        assertEquals("Resetting morning must not change favorites", favoritesBefore, favoritesAfter)

        composeRule.onNodeWithText(morning.first().title, substring = true).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) {
            hasText("التكرار") && hasText("0 / ${morning.first().target}")
        }
        composeRule.onNodeWithText("0 / ${morning.first().target}", substring = false).assertIsDisplayed()
    }

    @Test
    fun androidBackReturnsFromReaderToSectionAndHome() {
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
    fun refinedTasbihShowsTheBundledPhotoAndCountsOffline() {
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
    fun allBundledArtworkCanBeDecodedWithoutNetworkAccess() {
        val resources = composeRule.activity.resources
        val artwork = intArrayOf(
            R.drawable.athar_bg_morning,
            R.drawable.athar_bg_evening,
            R.drawable.athar_scene_morning,
            R.drawable.athar_scene_evening,
            R.drawable.athar_scene_sleep,
            R.drawable.athar_scene_wake,
            R.drawable.athar_scene_duas,
            R.drawable.athar_scene_prayer,
            R.drawable.athar_scene_general,
            R.drawable.athar_card_morning,
            R.drawable.athar_card_evening,
            R.drawable.athar_card_sleep,
            R.drawable.athar_card_wake,
            R.drawable.athar_card_prayer,
            R.drawable.athar_card_duas,
            R.drawable.athar_card_general
        )
        artwork.forEach { id ->
            val bitmap = BitmapFactory.decodeResource(resources, id)
            assertNotNull("Image resource $id must decode offline", bitmap)
            assertTrue(bitmap.width >= 400 && bitmap.height >= 400)
            bitmap.recycle()
        }
    }
}
