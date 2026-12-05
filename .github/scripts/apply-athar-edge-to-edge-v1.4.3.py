#!/usr/bin/env python3
"""Apply Athar 1.4.3 edge-to-edge fix and full-height Tasbih artwork wiring."""
from pathlib import Path
import re
import sys

root = Path(sys.argv[1]).resolve()

def replace_once(text: str, old: str, new: str, label: str) -> str:
    if old not in text and new in text:
        return text
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"Refusing unsafe patch for {label}: expected 1 anchor, found {count}")
    return text.replace(old, new, 1)

activity = root / "app/src/main/java/com/ahmad/athar/MainActivity.kt"
activity.write_text('''package com.ahmad.athar

import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import com.ahmad.athar.ui.AtharApp

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Allow the app artwork to draw edge-to-edge behind Android system bars.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = android.graphics.Color.TRANSPARENT
        window.navigationBarColor = android.graphics.Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        WindowInsetsControllerCompat(window, window.decorView).apply {
            // Light system icons remain legible over Athar's dark green artwork.
            isAppearanceLightStatusBars = false
            isAppearanceLightNavigationBars = false
        }

        setContent {
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                AtharApp()
            }
        }
    }
}
''', encoding="utf-8")

ui_path = root / "app/src/main/java/com/ahmad/athar/ui/AtharApp.kt"
ui = ui_path.read_text(encoding="utf-8")
start = ui.find("    val hostView = LocalView.current\n")
end = ui.find("    BackHandler(\n", start)
if start < 0 or end < 0:
    raise SystemExit("Could not locate the old in-composition system-bar override.")
old_system_bar_block = ui[start:end]
if "hostWindow" not in old_system_bar_block or "SideEffect" not in old_system_bar_block:
    raise SystemExit("The system-bar block differs from the expected previous implementation.")
ui = ui[:start] + ui[end:]
for import_line in (
    "import android.app.Activity\n",
    "import android.content.ContextWrapper\n",
    "import androidx.compose.runtime.SideEffect\n",
    "import androidx.compose.ui.platform.LocalView\n",
):
    ui = ui.replace(import_line, "", 1)
if "import androidx.compose.foundation.layout.statusBars\n" not in ui:
    ui = replace_once(
        ui,
        "import androidx.compose.foundation.layout.navigationBars\n",
        "import androidx.compose.foundation.layout.navigationBars\nimport androidx.compose.foundation.layout.statusBars\n",
        "import statusBars inset",
    )
ui = replace_once(
    ui,
    "                            Box(Modifier.fillMaxSize().padding(padding)) {",
    "                            Box(Modifier.fillMaxSize().padding(padding).windowInsetsPadding(WindowInsets.statusBars)) {",
    "main dashboard safe content inset",
)
ui = replace_once(
    ui,
    "                        Box(Modifier.fillMaxSize().background(Color(0x16051D16)))",
    '                        Box(Modifier.fillMaxSize().background(brush = if (page == "tasbih") Brush.verticalGradient(listOf(Color(0xAA062B23), Color(0x55082F25), Color(0xCC06251F))) else Brush.verticalGradient(listOf(Color(0x16051D16), Color(0x16051D16)))))',
    "full-screen Tasbih overlay",
)
old_tasbih_background = '''    Box(Modifier.fillMaxSize()) {
        Image(
            painter = painterResource(AtharArtwork.tasbihBackground()),
            contentDescription = null,
            modifier = Modifier.fillMaxSize(),
            contentScale = ContentScale.Crop
        )
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xAA062B23), Color(0x55082F25), Color(0xCC06251F)))))
        Column(
'''
new_tasbih_background = '''    Box(Modifier.fillMaxSize()) {
        // The parent screen already draws Tasbih artwork edge-to-edge. Keeping
        // a second image here would crop it to the Scaffold's smaller content area.
        Column(
'''
ui = replace_once(ui, old_tasbih_background, new_tasbih_background, "remove duplicate Tasbih image")
ui = ui.replace('Text("الإصدار 1.4.2"', 'Text("الإصدار 1.4.3"', 1)
ui_path.write_text(ui, encoding="utf-8")

gradle_path = root / "app/build.gradle.kts"
gradle = gradle_path.read_text(encoding="utf-8")
gradle = replace_once(gradle, 'versionCode = 9', 'versionCode = 10', "version code 10")
gradle = replace_once(gradle, 'versionName = "1.4.2"', 'versionName = "1.4.3"', "version name 1.4.3")
gradle_path.write_text(gradle, encoding="utf-8")

verifier_path = root / "scripts/verify_source.py"
verifier = verifier_path.read_text(encoding="utf-8")
verifier, n1 = re.subn(
    r"^check\('versionCode = (?:9|10)' in build and 'versionName = \"1\.4\.(?:2|3)\"' in build,.*$",
    "check('versionCode = 10' in build and 'versionName = \"1.4.3\"' in build, 'Package metadata is version 1.4.3 with upgrade-safe versionCode 10')",
    verifier, count=1, flags=re.M)
if n1 != 1:
    raise SystemExit(f"Could not update verifier version assertion ({n1}).")
verifier, n2 = re.subn(
    r"^check\('\"الإصدار 1\.4\.(?:2|3)\"'.*$",
    "check('\"الإصدار 1.4.3\"' in (ROOT / 'app/src/main/java/com/ahmad/athar/ui/AtharApp.kt').read_text(encoding='utf-8'), 'In-app version label matches the APK version')",
    verifier, count=1, flags=re.M)
if n2 != 1:
    raise SystemExit(f"Could not update verifier in-app version assertion ({n2}).")
checks_anchor = "print('ATHAR SOURCE VERIFICATION')\n"
edge_checks = '''activity_text = (ROOT / 'app/src/main/java/com/ahmad/athar/MainActivity.kt').read_text(encoding='utf-8')
check('WindowCompat.setDecorFitsSystemWindows(window, false)' in activity_text, 'Window draws full-bleed behind Android system bars')
check('window.statusBarColor = android.graphics.Color.TRANSPARENT' in activity_text and 'window.navigationBarColor = android.graphics.Color.TRANSPARENT' in activity_text, 'Status and navigation bars are transparent')
check('isAppearanceLightStatusBars = false' in activity_text and 'isAppearanceLightNavigationBars = false' in activity_text, 'System bar icons remain light over dark artwork')
check('windowInsetsPadding(WindowInsets.statusBars)' in ui_text, 'Dashboard content respects the status-bar safe area')
check('if (page == "tasbih") Brush.verticalGradient' in ui_text, 'Tasbih background overlay spans the full window')
check(ui_text.count('AtharArtwork.tasbihBackground()') == 1 and ui_text.find('AtharArtwork.tasbihBackground()') < ui_text.find('private fun TasbihScreen'), 'Tasbih photo is drawn once at the full-screen parent')
check('painter = painterResource(AtharArtwork.tasbihBackground())' not in ui_text[ui_text.find('private fun TasbihScreen'):], 'Tasbih content no longer crops a duplicate background image')
'''
if "Window draws full-bleed behind Android system bars" not in verifier:
    verifier = replace_once(verifier, checks_anchor, edge_checks + checks_anchor, "add edge-to-edge regression checks")
verifier_path.write_text(verifier, encoding="utf-8")

print("PASS: transparent edge-to-edge status and navigation bars configured.")
print("PASS: Home content keeps a safe inset while backgrounds fill the window.")
print("PASS: Tasbih reuses the single full-height parent background instead of cropping a duplicate.")
print("PASS: package identity promoted to 1.4.3 / versionCode 10.")
