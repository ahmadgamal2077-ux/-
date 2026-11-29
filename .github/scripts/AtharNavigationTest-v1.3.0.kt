package com.ahmad.athar

import android.graphics.BitmapFactory
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.espresso.Espresso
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
        repeat(4) {
            composeRule.waitForIdle()
            val ready = hasText("ابدأ رحلتك") || hasText("أهلًا بك في أثر") || hasText("إنشاء ملف جديد")
            if (!ready) Espresso.pressBack()
        }
        composeRule.waitUntil(15_000) {
            hasText("ابدأ رحلتك") || hasText("أهلًا بك في أثر") || hasText("إنشاء ملف جديد")
        }
        if (hasText("ابدأ رحلتك")) composeRule.onNodeWithText("ابدأ رحلتك").performClick()
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") || hasText("إنشاء ملف جديد") }
        if (hasText("إنشاء ملف جديد")) {
            composeRule.onNodeWithText("إنشاء ملف جديد", substring = true).performClick()
            composeRule.waitUntil(10_000) { hasText("اسم الملف") }
            composeRule.onNodeWithText("اسم الملف").performTextInput("اختبار")
            composeRule.onNodeWithText("إنشاء", substring = false).performClick()
        }
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
    }

    @Test
    fun firstRunCanReadResetTheSectionAndUseAndroidBack() {
        ensureHome()
        composeRule.onNodeWithText("أذكار الصباح").performClick()
        composeRule.waitUntil(15_000) { hasText("دعاء الصباح") }
        composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()
        composeRule.waitUntil(15_000) { hasText("تم الذكر") }
        composeRule.onNodeWithText("تم الذكر", substring = false).performClick()
        composeRule.waitUntil(15_000) { hasText("سيّد الاستغفار") }
        composeRule.onNodeWithText("سيّد الاستغفار", substring = true).assertIsDisplayed()
        Espresso.pressBack()
        composeRule.waitUntil(15_000) { hasText("أذكار القسم") && hasText("إعادة الورد") }
        composeRule.onNodeWithText("إعادة الورد", substring = false).performClick()
        composeRule.onNodeWithText("إعادة الآن", substring = false).performClick()
        composeRule.waitUntil(10_000) { hasText("0 / 1") }
        Espresso.pressBack()
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
    }

    @Test
    fun allBundledArtworkCanBeDecodedOffline() {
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
            R.drawable.athar_card_general,
            R.drawable.athar_welcome_photo,
            R.drawable.athar_tasbih_background
        )
        artwork.forEach { id ->
            val bitmap = BitmapFactory.decodeResource(resources, id)
            assertNotNull("Image resource $id must decode without network access", bitmap)
            assertTrue(bitmap.width >= 320 && bitmap.height >= 500)
            bitmap.recycle()
        }
    }

    @Test
    fun refinedHomeNavigationAndTasbihAreVisible() {
        ensureHome()
        composeRule.onNodeWithText("أهلًا بك في أثر").assertIsDisplayed()
        composeRule.onNodeWithText("مساحات الذكر").assertIsDisplayed()
        composeRule.onNodeWithText("الرئيسية").assertIsDisplayed()
        composeRule.onNodeWithText("وردي").assertIsDisplayed()
        composeRule.onNodeWithText("المسبحة").assertIsDisplayed()
        composeRule.onNodeWithText("المزيد").assertIsDisplayed()
        composeRule.onNodeWithText("المسبحة").performClick()
        composeRule.waitUntil(10_000) { hasText("اختر الذكر") }
        composeRule.onNodeWithText("اختر الذكر").assertIsDisplayed()
        composeRule.onNodeWithText("المس للعدّ").performClick()
        composeRule.waitUntil(10_000) { hasText("1") }
        composeRule.onNodeWithText("1", substring = false).assertIsDisplayed()
    }
}
