from pathlib import Path
import re

ROOT = Path("athar_android")
if not ROOT.is_dir():
    raise SystemExit("athar_android source directory is missing")

# Use the platform splash screen (Android 12+) without relying on compat theme resources.
activity = ROOT / "app/src/main/java/com/ahmad/athar/MainActivity.kt"
text = activity.read_text(encoding="utf-8")
text = text.replace(
    "import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen\n",
    ""
)
text = text.replace("        installSplashScreen()\n", "")
activity.write_text(text, encoding="utf-8")

# The native platform splash is built into Android 12+; remove the unavailable compat dependency.
build = ROOT / "app/build.gradle.kts"
text = build.read_text(encoding="utf-8")
text = text.replace('    implementation("androidx.core:core-splashscreen:1.2.0")\n', "")
build.write_text(text, encoding="utf-8")

values = ROOT / "app/src/main/res/values"
styles = values / "styles.xml"
text = styles.read_text(encoding="utf-8")
text = re.sub(
    r'    <style name="Theme\.Athar\.Starting" parent="Theme\.SplashScreen">.*?    </style>\s*',
    '    <style name="Theme.Athar.Starting" parent="Theme.Athar">\n'
    '        <item name="android:windowBackground">@color/athar_splash_background</item>\n'
    '    </style>\n',
    text,
    flags=re.S
)
styles.write_text(text, encoding="utf-8")

v31 = values.parent / "values-v31"
v31.mkdir(parents=True, exist_ok=True)
(v31 / "styles.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<resources>\n'
    '    <style name="Theme.Athar.Starting" parent="Theme.Athar">\n'
    '        <item name="android:windowSplashScreenBackground">@color/athar_splash_background</item>\n'
    '        <item name="android:windowSplashScreenAnimatedIcon">@drawable/ic_athar_splash</item>\n'
    '        <item name="android:windowSplashScreenIconBackgroundColor">@color/athar_icon_background</item>\n'
    '    </style>\n'
    '</resources>\n',
    encoding="utf-8"
)

# Keep source verification aligned with native splash implementation.
verify = ROOT / "scripts/verify_source.py"
text = verify.read_text(encoding="utf-8")
text = text.replace(
    "check('androidx.core:core-splashscreen:1.2.0' in build, 'AndroidX splash screen compatibility library is included')",
    "check('androidx.core:core-splashscreen' not in build, 'Native Android splash does not depend on compatibility theme resources')"
)
text = text.replace(
    "check('@mipmap/ic_athar' in manifest_text and 'installSplashScreen()' in activity_text, 'Adaptive launcher icon and native Android splash screen are configured')",
    "splash_v31 = ROOT / 'app/src/main/res/values-v31/styles.xml'\n"
    "check('@mipmap/ic_athar' in manifest_text and splash_v31.is_file() and 'windowSplashScreenAnimatedIcon' in splash_v31.read_text(encoding='utf-8') and 'athar_splash_background' in (ROOT / 'app/src/main/res/values/styles.xml').read_text(encoding='utf-8'), 'Adaptive launcher icon and platform-native splash screens are configured')"
)
verify.write_text(text, encoding="utf-8")

print("Applied native platform splash patch.")
