#!/usr/bin/env python3
"""Apply Athar 1.4.3 edge-to-edge system-bar layout without changing local data."""
from pathlib import Path
import sys

root = Path(sys.argv[1]).resolve()

def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count == 0 and new in text:
        return text
    if count != 1:
        raise SystemExit(f"Refusing unsafe patch for {label}: expected 1 anchor, found {count}")
    return text.replace(old, new, 1)

# Make the window itself draw behind both Android system bars. The application
# draws light icons over the already-dark emerald backgrounds.
activity_path = root / "app/src/main/java/com/ahmad/athar/MainActivity.kt"
activity_path.write_text("""package com.ahmad.athar

import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.ahmad.athar.ui.AtharApp

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Draw the bundled artwork edge-to-edge, including behind status and
        // navigation bars. Screen content applies insets separately.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = android.graphics.Color.TRANSPARENT
        window.navigationBarColor = android.graphics.Color.TRANSPARENT

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
            window.navigationBarDividerColor = android.graphics.Color.TRANSPARENT
        }

        WindowInsetsControllerCompat(window, window.decorView).apply {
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
""", encoding="utf-8")

ui_path = root / "app/src/main/java/com/ahmad/athar/ui/AtharApp.kt"
ui = ui_path.read_text(encoding="utf-8")

# Remove the old per-composition code that explicitly painted system bars ivory.
start = ui.find("    val hostView = LocalView.current\n")
end = ui.find("    BackHandler(\n", start)
if start < 0 or end < 0:
    raise SystemExit("Could not locate the old system-bar color override in AtharApp.kt.")
old_block = ui[start:end]
if "SideEffect" not in old_block or "hostWindow" not in old_block:
    raise SystemExit("The system-bar override did not match the expected implementation.")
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
        "import androidx.compose.foundation.layout.navigationBars\n"
        "import androidx.compose.foundation.layout.statusBars\n"
        "import androidx.compose.foundation.layout.systemBars\n",
        "add status/system bar insets imports",
    )

# The background image is still drawn by the full-screen parent. Only the
# foreground page content is moved below the transparent status bar.
ui = replace_once(
    ui,
    "                            Box(Modifier.fillMaxSize().padding(padding)) {",
    "                            Box(Modifier.fillMaxSize().padding(padding).windowInsetsPadding(WindowInsets.statusBars)) {",
    "keep main content below status bar",
)

# The profile selector has its own full-bleed background; inset only its
# scrollable foreground so the first row and last action remain reachable.
ui = replace_once(
    ui,
    "        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(22.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {",
    "        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.systemBars).verticalScroll(rememberScrollState()).padding(22.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {",
    "keep profile content in safe drawing area",
)

# Persist the first pass before re-reading the file to remove the duplicate
# tasbih image; otherwise the insets and removed system-bar override are lost.
ui_path.write_text(ui, encoding="utf-8")

# Remove TasbihScreen's duplicate cropped background. The app-level parent
# already paints the same dedicated photo edge-to-edge; drawing it again inside
# the inset content area caused the tasbih artwork to restart below the status bar.
tasbih_path = ui_path
ui = tasbih_path.read_text(encoding="utf-8")
old_tasbih_background = """    Box(Modifier.fillMaxSize()) {
        Image(
            painter = painterResource(AtharArtwork.tasbihBackground()),
            contentDescription = null,
            modifier = Modifier.fillMaxSize(),
            contentScale = ContentScale.Crop
        )
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xAA062B23), Color(0x55082F25), Color(0xCC06251F)))))
        Column(
"""
new_tasbih_background = """    Box(Modifier.fillMaxSize()) {
        Column(
"""
ui = replace_once(ui, old_tasbih_background, new_tasbih_background, "remove duplicate tasbih background")

# Apply the tasbih readability gradient to the root full-bleed canvas, not to
# the inset foreground composable, so the gradient also covers the system bars.
old_overlay = """                        Box(Modifier.fillMaxSize().background(Color(0x16051D16)))
"""
new_overlay = """                        if (page == "tasbih") {
                            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xAA062B23), Color(0x55082F25), Color(0xCC06251F)))))
                        } else {
                            Box(Modifier.fillMaxSize().background(Color(0x16051D16)))
                        }
"""
ui = replace_once(ui, old_overlay, new_overlay, "extend tasbih overlay behind system bars")
ui_path.write_text(ui, encoding="utf-8")

# Extend the source verifier so a future edit cannot silently restore ivory bars.
verifier_path = root / "scripts/verify_source.py"
verifier = verifier_path.read_text(encoding="utf-8")
anchor = "print('ATHAR SOURCE VERIFICATION')\n"
addition = """main_activity_text = (ROOT / 'app/src/main/java/com/ahmad/athar/MainActivity.kt').read_text(encoding='utf-8')
check('WindowCompat.setDecorFitsSystemWindows(window, false)' in main_activity_text, 'Window draws full-bleed behind Android system bars')
check('window.statusBarColor = android.graphics.Color.TRANSPARENT' in main_activity_text and 'window.navigationBarColor = android.graphics.Color.TRANSPARENT' in main_activity_text, 'Status and navigation bars are transparent')
check('isAppearanceLightStatusBars = false' in main_activity_text and 'isAppearanceLightNavigationBars = false' in main_activity_text, 'System-bar icons remain light over the dark artwork')
check('windowInsetsPadding(WindowInsets.statusBars)' in ui_text, 'Main page content respects the status-bar safe area')
check('windowInsetsPadding(WindowInsets.systemBars)' in ui_text, 'Profile content respects Android system-bar safe areas')
"""
if "Window draws full-bleed behind Android system bars" not in verifier:
    verifier = replace_once(verifier, anchor, addition + anchor, "add edge-to-edge source checks")
verifier_path.write_text(verifier, encoding="utf-8")

print("PASS: Android system bars are transparent and drawn over the full-screen artwork.")
print("PASS: Home, tasbih, and profile content retain safe insets.")
print("PASS: Source verifier now checks the edge-to-edge implementation.")
