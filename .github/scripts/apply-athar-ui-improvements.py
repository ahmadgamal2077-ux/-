#!/usr/bin/env python3
"""Finalize Athar 1.4.0 requested UX behavior and preserve upgrade compatibility."""
from pathlib import Path
import re
import sys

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
manual_pattern = re.compile(r'\n\s*if \(confirmReset\) AlertDialog\([\s\S]*?\n\s*\)\n')
ui, removed_dialog = manual_pattern.subn('\n', ui, count=2)
if removed_dialog != 2:
    raise SystemExit("A manual section-reset dialog remains in AtharApp.kt")

# The 1.3.0 completion screen uses two different labels: a return-to-list
# action and a separate reset action. Remove both controls and their state;
# reopening the section from Home is now the single restart path.
completion_state = '    var confirmReset by rememberSaveable(section.id) { mutableStateOf(false) }\n'
if completion_state not in ui:
    raise SystemExit("Could not locate completion-screen reset state")
ui = ui.replace(completion_state, "", 1)

back_to_section_pattern = re.compile(
    r'^\s*TextButton\(onClick = onBackToSection\)\s*\{ Text\("عرض الأذكار مرة أخرى"[^\n]*\}\n',
    re.MULTILINE,
)
ui, removed_back_button = back_to_section_pattern.subn("", ui, count=1)
if removed_back_button != 1:
    raise SystemExit("Could not safely remove completion-screen return-to-list button")

reset_button_pattern = re.compile(
    r'^\s*TextButton\(onClick = \{ confirmReset = true \}\)[^\n]*\n',
    re.MULTILINE,
)
ui, removed_completion_reset = reset_button_pattern.subn("", ui, count=1)
if removed_completion_reset != 1:
    raise SystemExit("Could not safely remove completion-screen manual reset button")

ui = replace_once(
    ui,
    '    onBackToSection: () -> Unit,\n    onReset: () -> Unit,\n    onHome: () -> Unit',
    '    onHome: () -> Unit',
    "simplify section-completion actions",
)
if 'إعادة الورد' in ui or 'عرض الأذكار مرة أخرى' in ui or 'confirmReset' in ui:
    raise SystemExit("Manual section restart affordance was not fully removed")
restart_explanation = (
    '        Text("عند عودتك إلى هذا القسم من الرئيسية سيبدأ ورد جديد تلقائيًا", color = Color(0xFFD6B87A), fontSize = 12.sp, textAlign = TextAlign.Center, lineHeight = 21.sp)\n'
    '        Spacer(Modifier.height(16.dp))\n'
)
if 'عند عودتك إلى هذا القسم من الرئيسية سيبدأ ورد جديد تلقائيًا' not in ui:
    home_button_anchor = 'Button(onClick = onHome,'
    button_position = ui.find(home_button_anchor)
    if button_position < 0:
        raise SystemExit("Could not find the completion-screen Home button for the restart explanation")
    line_start = ui.rfind('\n', 0, button_position) + 1
    ui = ui[:line_start] + restart_explanation + ui[line_start:]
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
resume_callback_ok = (
    'onContinue: (String) -> Unit' in ui
    and 'onContinue = { id ->' in ui
    and 'selectedDhikrId = resume.id' in ui
    and 'it[AtharPreferences.lastDhikr(profile.id)] = resume.id' in ui
    and 'it[AtharPreferences.lastSection(profile.id)] = id' in ui
)
legacy_resume_callback_ok = (
    "resumeDhikrId: String" in ui
    and 'onContinue = { id, dhikrId ->' in ui
)
if not (resume_callback_ok or legacy_resume_callback_ok):
    raise SystemExit("Home resume card must keep its current section and selected unread dhikr before opening the reader")
if "registrationBackground()" not in ui or "homeBackground()" not in ui or "readerBackground()" not in ui:
    raise SystemExit("The app is not wired to all three branded backgrounds")
verifier_path.write_text(verifier, encoding="utf-8")

print("PASS: completed sections automatically restart when reopened; manual restart buttons removed.")
print("PASS: Home resume, branded registration, and high-resolution home/reader backgrounds retained.")
print("PASS: package identity unchanged; versionName=1.4.0, versionCode=6.")
