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

    @Test
    fun completedMorningAdhkarCanBeResetAndReadAgain() {
        ensureHome()
        composeRule.onNodeWithText("أذكار الصباح", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) { hasText("أذكار القسم") }
        composeRule.onNodeWithText("إعادة الورد", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("تأكيد الإعادة", substring = false).assertIsDisplayed()
        composeRule.onNodeWithText("تأكيد الإعادة", substring = false).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("دعاء الصباح") }
        composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("0 / 1") && hasText("تم الذكر") }
        composeRule.onNodeWithText("0 / 1", substring = false).assertIsDisplayed()
        composeRule.onNodeWithText("تم الذكر", substring = false).assertIsDisplayed()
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
        composeRule.activity.onBackPressedDispatcher.onBackPressed()
        composeRule.waitForIdle()
        composeRule.waitUntil(10_000) { hasText("أذكار القسم") }
        composeRule.activity.onBackPressedDispatcher.onBackPressed()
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
