from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
nl = chr(10)

imports = [
    "import androidx.compose.ui.test.onAllNodesWithText",
    "import androidx.compose.ui.test.performTextInput",
    "import androidx.test.espresso.Espresso"
]
for item in imports:
    if item not in source:
        anchor = "import androidx.compose.ui.test.onNodeWithText"
        if anchor not in source:
            raise SystemExit("Compose test import anchor missing")
        source = source.replace(anchor, anchor + nl + item, 1)

def replace_function(text, name, replacement):
    marker = f"    fun {name}() {{"
    start = text.find(marker)
    if start < 0:
        raise SystemExit(f"Test method not found: {name}")
    brace = text.find("{", start)
    depth = 0
    end = None
    for index in range(brace, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                end = index + 1
                break
    if end is None:
        raise SystemExit(f"Unclosed test method: {name}")
    return text[:start] + replacement + text[end:]

helper = r'''    private fun hasText(value: String): Boolean {
        return composeRule.onAllNodesWithText(value, substring = true).fetchSemanticsNodes().isNotEmpty()
    }

    private fun ensureHome() {
        composeRule.waitForIdle()
        composeRule.waitUntil(15_000) {
            hasText("ابدأ رحلتك") || hasText("أهلًا بك في أثر") || hasText("إنشاء ملف جديد")
        }
        if (hasText("ابدأ رحلتك")) {
            composeRule.onNodeWithText("ابدأ رحلتك").performClick()
        }
        composeRule.waitUntil(15_000) {
            hasText("أهلًا بك في أثر") || hasText("إنشاء ملف جديد")
        }
        if (hasText("إنشاء ملف جديد")) {
            composeRule.onNodeWithText("إنشاء ملف جديد", substring = true).performClick()
            composeRule.waitUntil(10_000) { hasText("اسم الملف") }
            composeRule.onNodeWithText("اسم الملف").performTextInput("اختبار")
            composeRule.onNodeWithText("إنشاء", substring = false).performClick()
        }
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
    }
'''
if "    private fun ensureHome()" not in source:
    marker = "    @Test"
    pos = source.find(marker, source.find("class AtharNavigationTest"))
    source = source[:pos] + helper + nl + source[pos:]

first = r'''    @Test
    fun firstRunCanReachReaderAndAdvanceWithOneTap() {
        ensureHome()
        composeRule.onNodeWithText("أذكار الصباح").performClick()
        composeRule.waitUntil(15_000) { hasText("دعاء الصباح") }
        composeRule.onNodeWithText("دعاء الصباح", substring = true).performClick()
        composeRule.waitUntil(15_000) { hasText("تم الذكر") }
        composeRule.onNodeWithText("تم الذكر", substring = false).performClick()
        composeRule.waitUntil(15_000) { hasText("سيّد الاستغفار") }
        composeRule.onNodeWithText("سيّد الاستغفار", substring = true).assertIsDisplayed()
        androidx.test.espresso.Espresso.pressBack()
        composeRule.waitUntil(15_000) { hasText("أذكار القسم") }
        androidx.test.espresso.Espresso.pressBack()
        composeRule.waitUntil(15_000) { hasText("أهلًا بك في أثر") }
    }'''
source = replace_function(source, "firstRunCanReachReaderAndAdvanceWithOneTap", first)

home = r'''    @Test
    fun refinedHomeAndBottomNavigationAreVisible() {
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
    }'''
source = replace_function(source, "refinedHomeAndBottomNavigationAreVisible", home)

path.write_text(source, encoding="utf-8")
print("Normalized Athar instrumentation navigation tests with deterministic waits and device-back assertions.")
