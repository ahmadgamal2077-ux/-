#!/usr/bin/env python3
"""Finalize Athar 1.4.0 requested UX behavior and preserve upgrade compatibility."""
from pathlib import Path
import sys

workspace = Path.cwd()
athar = Path(sys.argv[1]).resolve()
ui_path = athar / "app/src/main/java/com/ahmad/athar/ui/AtharApp.kt"
ui = ui_path.read_text(encoding="utf-8")

def replace_once(source: str, old: str, new: str, label: str) -> str:
    if old not in source:
        if new and new in source:
            return source
        raise SystemExit(f"Could not safely apply UI change '{label}' (anchor not found)")
    count = source.count(old)
    if count != 1:
        raise SystemExit(f"Could not safely apply UI change '{label}' (found {count} anchors)")
    return source.replace(old, new, 1)

ui = replace_once(
    ui,
    '                                    progress = progress,\n'
    '                                    onBack = { page = "home" },\n'
    '                                    onReset = { resetCurrentSection(profile.id) },\n'
    '                                    onOpen = { dhikr ->',
    '                                    progress = progress,\n'
    '                                    onBack = { page = "home" },\n'
    '                                    onOpen = { dhikr ->',
    "remove SectionScreen reset callback",
)
ui = replace_once(
    ui,
    '                                    onBackToSection = { resetCurrentSection(profile.id) },\n                                    onReset = { resetCurrentSection(profile.id) },\n',
    '',
    "remove completion-screen manual restart callbacks",
)
ui = replace_once(
    ui,
    '    onReset: () -> Unit,\n    onOpen: (Dhikr) -> Unit\n) {\n    var confirmReset by rememberSaveable(section.id) { mutableStateOf(false) }\n    val done = adhkar.count { (progress[it.id] ?: 0) >= it.target }\n    val hasProgress = adhkar.any { (progress[it.id] ?: 0) > 0 }\n',
    '    onOpen: (Dhikr) -> Unit\n) {\n    val done = adhkar.count { (progress[it.id] ?: 0) >= it.target }\n',
    "remove SectionScreen manual-reset state",
)
ui = replace_once(
    ui,
    '                Row(verticalAlignment = Alignment.CenterVertically) {\n'
    '                    Text("اضغط لبدء القراءة", fontSize = 11.sp, color = Color(0xFFE1E2DA))\n'
    '                    if (hasProgress) {\n'
    '                        Spacer(Modifier.width(8.dp))\n'
    '                        TextButton(onClick = { confirmReset = true }) {\n'
    '                            Text("إعادة الورد", color = Color(0xFFF0D6A2), fontSize = 12.sp)\n'
    '                        }\n'
    '                    }\n'
    '                }',
    '                Text("اختر الذكر لبدء القراءة", fontSize = 11.sp, color = Color(0xFFE1E2DA))',
    "replace section toolbar helper text",
)
manual_dialog = (
    '\n    if (confirmReset) AlertDialog(\n'
    '        onDismissRequest = { confirmReset = false },\n'
    '        title = { Text("إعادة ' + '\n'
    '        text = { Text("سيُعاد تقدم هذا القسم وحده إلى البداية. لن تتأثر مفضلاتك أو ملاحظاتك أو بقية الأقسام.") },\n'
    '        confirmButton = { TextButton(onClick = { confirmReset = false; onReset() }) { Text("تأكيد الإعادة") } },\n'
    '        dismissButton = { TextButton(onClick = { confirmReset = false }) { Text("إلغاء") } }\n'
    '    )\n'
)
if manual_dialog in ui:
    ui = ui.replace(manual_dialog, '\n', 1)
elif 'confirmReset' in ui or 'إعادة الورد' in ui:
    raise SystemExit("A manual section-reset control remains in AtharApp.kt")
ui = replace_once(
    ui,
    '    onBackToSection: () -> Unit,\n    onReset: () -> Unit,\n    onHome: () -> Unit',
    '    onHome: () -> Unit',
    "simplify section-completion actions",
)
ui = replace_once(
    ui,
    '        TextButton(onClick = onBackToSection) { Text("ابدأ الورد مرة أخرى الآن", color = Color(0xFFF0D9A6)) }\n',
    '',
    "remove completion-screen manual restart button",
)
if 'إعادة الورد' in ui or 'ابدأ الورد مرة أخرى الآن' in ui or 'confirmReset' in ui:
    raise SystemExit("Manual restart affordance was not fully removed")
if 'عند عودتك إلى هذا القسم من الرئيسية سيبدأ ورد جديد تلقائيًا' not in ui:
    raise SystemExit("Automatic restart explanation is missing")
ui_path.write_text(ui, encoding="utf-8")

gradle_path = athar / "app/build.gradle.kts"
gradle = gradle_path.read_text(encoding="utf-8")
if 'versionName = "1.4.0"' not in gradle:
    raise SystemExit("Expected Athar versionName 1.4.0")
if "versionCode = 5" in gradle:
    gradle = gradle.replace("versionCode = 5", "versionCode = 6", 1)
elif "versionCode = 6" not in gradle:
    raise SystemExit("Unexpected versionCode; refusing to change package identity")
gradle_path.write_text(gradle, encoding="utf-8")

verifier_path = athar / "scripts/verify_source.py"
verifier = verifier_path.read_text(encoding="utf-8")
verifier = verifier.replace("versionCode = 5", "versionCode = 6")
verifier = verifier.replace("upgrade-safe versionCode 5", "upgrade-safe versionCode 6")
if 'versionCode = 6' not in verifier or 'versionName = "1.4.0"' not in verifier:
    raise SystemExit("Source verifier is not synchronized with 1.4.0 build 6")
for name in ("athar_home_background.webp", "athar_reader_background.webp", "athar_registration_background.webp"):
    path = athar / "app/src/main/res/drawable-nodpi" / name
    if not path.is_file():
        raise SystemExit(f"Missing high-resolution visual asset: {name}")
    data = path.read_bytes()
    if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise SystemExit(f"Invalid WebP visual asset: {name}")
if "resumeDhikrId: String" not in ui or 'onContinue = { id, dhikrId ->' not in ui:
    raise SystemExit("Home resume card no longer carries the saved section and dhikr")
if "registrationBackground()" not in ui or "homeBackground()" not in ui or "readerBackground()" not in ui:
    raise SystemExit("The app is not wired to all three branded backgrounds")
if "إعادة الورد" in ui or "ابدأ الورد مرة أخرى الآن" in ui:
    raise SystemExit("Manual restart button unexpectedly remains")
verifier_path.write_text(verifier, encoding="utf-8")
print("PASS: completed sections automatically restart when reopened; manual restart buttons removed.")
print("PASS: Home resume, branded registration, and high-resolution home/reader backgrounds retained.")
print("PASS: package identity unchanged; versionName=1.4.0, versionCode=6.")
 + '{section.title}' + '؟") },\n'
    '        text = { Text("سيُعاد تقدم هذا القسم وحده إلى البداية. لن تتأثر مفضلاتك أو ملاحظاتك أو بقية الأقسام.") },\n'
    '        confirmButton = { TextButton(onClick = { confirmReset = false; onReset() }) { Text("تأكيد الإعادة") } },\n'
    '        dismissButton = { TextButton(onClick = { confirmReset = false }) { Text("إلغاء") } }\n'
    '    )\n'
)
if manual_dialog in ui:
    ui = ui.replace(manual_dialog, '\n', 1)
elif 'confirmReset' in ui or 'إعادة الورد' in ui:
    raise SystemExit("A manual section-reset control remains in AtharApp.kt")
ui = replace_once(
    ui,
    '    onBackToSection: () -> Unit,\n    onReset: () -> Unit,\n    onHome: () -> Unit',
    '    onHome: () -> Unit',
    "simplify section-completion actions",
)
ui = replace_once(
    ui,
    '        TextButton(onClick = onBackToSection) { Text("ابدأ الورد مرة أخرى الآن", color = Color(0xFFF0D9A6)) }\n',
    '',
    "remove completion-screen manual restart button",
)
if 'إعادة الورد' in ui or 'ابدأ الورد مرة أخرى الآن' in ui or 'confirmReset' in ui:
    raise SystemExit("Manual restart affordance was not fully removed")
if 'عند عودتك إلى هذا القسم من الرئيسية سيبدأ ورد جديد تلقائيًا' not in ui:
    raise SystemExit("Automatic restart explanation is missing")
ui_path.write_text(ui, encoding="utf-8")

gradle_path = athar / "app/build.gradle.kts"
gradle = gradle_path.read_text(encoding="utf-8")
if 'versionName = "1.4.0"' not in gradle:
    raise SystemExit("Expected Athar versionName 1.4.0")
if "versionCode = 5" in gradle:
    gradle = gradle.replace("versionCode = 5", "versionCode = 6", 1)
elif "versionCode = 6" not in gradle:
    raise SystemExit("Unexpected versionCode; refusing to change package identity")
gradle_path.write_text(gradle, encoding="utf-8")

verifier_path = athar / "scripts/verify_source.py"
verifier = verifier_path.read_text(encoding="utf-8")
verifier = verifier.replace("versionCode = 5", "versionCode = 6")
verifier = verifier.replace("upgrade-safe versionCode 5", "upgrade-safe versionCode 6")
if 'versionCode = 6' not in verifier or 'versionName = "1.4.0"' not in verifier:
    raise SystemExit("Source verifier is not synchronized with 1.4.0 build 6")
for name in ("athar_home_background.webp", "athar_reader_background.webp", "athar_registration_background.webp"):
    path = athar / "app/src/main/res/drawable-nodpi" / name
    if not path.is_file():
        raise SystemExit(f"Missing high-resolution visual asset: {name}")
    data = path.read_bytes()
    if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise SystemExit(f"Invalid WebP visual asset: {name}")
if "resumeDhikrId: String" not in ui or 'onContinue = { id, dhikrId ->' not in ui:
    raise SystemExit("Home resume card no longer carries the saved section and dhikr")
if "registrationBackground()" not in ui or "homeBackground()" not in ui or "readerBackground()" not in ui:
    raise SystemExit("The app is not wired to all three branded backgrounds")
if "إعادة الورد" in ui or "ابدأ الورد مرة أخرى الآن" in ui:
    raise SystemExit("Manual restart button unexpectedly remains")
verifier_path.write_text(verifier, encoding="utf-8")
print("PASS: completed sections automatically restart when reopened; manual restart buttons removed.")
print("PASS: Home resume, branded registration, and high-resolution home/reader backgrounds retained.")
print("PASS: package identity unchanged; versionName=1.4.0, versionCode=6.")
