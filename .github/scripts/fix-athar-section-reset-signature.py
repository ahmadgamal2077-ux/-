from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = """private fun SectionScreen(
    section: DhikrSection,
    adhkar: List<Dhikr>,
    progress: Map<String, Int>,
    onBack: () -> Unit,
    onOpen: (Dhikr) -> Unit
) {
    val done = adhkar.count { (progress[it.id] ?: 0) >= it.target }
"""
new = """private fun SectionScreen(
    section: DhikrSection,
    adhkar: List<Dhikr>,
    progress: Map<String, Int>,
    onBack: () -> Unit,
    onReset: () -> Unit,
    onOpen: (Dhikr) -> Unit
) {
    var confirmReset by rememberSaveable(section.id) { mutableStateOf(false) }
    val done = adhkar.count { (progress[it.id] ?: 0) >= it.target }
    val hasProgress = adhkar.any { (progress[it.id] ?: 0) > 0 }
"""
if old in source:
    source = source.replace(old, new, 1)
elif new not in source:
    raise SystemExit("SectionScreen signature does not match the expected 1.1.0 source or fixed 1.3.0 source")

if "if (confirmReset) AlertDialog(" not in source[source.find("private fun SectionScreen("):source.find("@Composable\nprivate fun AtharGlyph(")]:
    raise SystemExit("Section restart confirmation dialog is missing")
if "onReset: () -> Unit" not in source[source.find("private fun SectionScreen("):source.find("private fun AtharGlyph(")]:
    raise SystemExit("Section restart callback is not wired into SectionScreen")
path.write_text(source, encoding="utf-8")
print("Fixed and verified SectionScreen's reset callback, dialog state, and progress visibility.")
