#!/usr/bin/env python3
"""Install the dedicated, bundled registration backdrop and wire it into ProfileScreen."""
from pathlib import Path
import sys

athar = Path(sys.argv[1]).resolve()
resource = athar / "app/src/main/res/drawable-nodpi/athar_registration_background.webp"
if not resource.is_file():
    raise SystemExit(f"Missing registration artwork: {resource}")
data = resource.read_bytes()
if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
    raise SystemExit("Registration artwork is not a valid WebP file")
declared = int.from_bytes(data[4:8], "little") + 8
if declared != len(data):
    raise SystemExit(f"Registration WebP length mismatch: declared={declared}, actual={len(data)}")

artwork_path = athar / "app/src/main/java/com/ahmad/athar/ui/AtharArtwork.kt"
artwork = artwork_path.read_text(encoding="utf-8")
registration_fn = "    @DrawableRes fun registrationBackground(): Int = R.drawable.athar_registration_background\n"
if "fun registrationBackground()" not in artwork:
    anchor = "    @DrawableRes fun readerBackground(): Int = R.drawable.athar_reader_background\n"
    if artwork.count(anchor) != 1:
        raise SystemExit("Could not safely extend the Athar artwork registry")
    artwork = artwork.replace(anchor, anchor + registration_fn, 1)
artwork_path.write_text(artwork, encoding="utf-8")

ui_path = athar / "app/src/main/java/com/ahmad/athar/ui/AtharApp.kt"
ui = ui_path.read_text(encoding="utf-8")
start = ui.find("private fun ProfileScreen(")
end = ui.find("\n@Composable\nprivate fun HomeScreen(", start)
if start < 0 or end < 0:
    raise SystemExit("Could not locate the complete ProfileScreen composable")
screen = ui[start:end]

if "AtharArtwork.registrationBackground()" not in screen:
    column_anchor = '    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(22.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {'
    background_column = '''    Box(Modifier.fillMaxSize()) {
        Image(
            painter = painterResource(AtharArtwork.registrationBackground()),
            contentDescription = null,
            modifier = Modifier.fillMaxSize(),
            contentScale = ContentScale.Crop
        )
        Box(
            Modifier.fillMaxSize().background(
                Brush.verticalGradient(
                    listOf(
                        MaterialTheme.colorScheme.background.copy(alpha = 0.72f),
                        MaterialTheme.colorScheme.background.copy(alpha = 0.78f),
                        MaterialTheme.colorScheme.background.copy(alpha = 0.84f)
                    )
                )
            )
        )
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(22.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {'''
    if screen.count(column_anchor) != 1:
        raise SystemExit("Could not safely wrap the ProfileScreen content")
    screen = screen.replace(column_anchor, background_column, 1)
    dialog_anchor = "\n    if (showCreate) AlertDialog("
    if screen.count(dialog_anchor) != 1:
        raise SystemExit("Could not locate ProfileScreen dialogs after the content column")
    screen = screen.replace(dialog_anchor, "\n    }\n    if (showCreate) AlertDialog(", 1)
    ui = ui[:start] + screen + ui[end:]

if "AtharArtwork.registrationBackground()" not in ui[start:end]:
    raise SystemExit("ProfileScreen is not wired to the registration backdrop")
ui_path.write_text(ui, encoding="utf-8")
print(f"PASS: registration WebP verified ({len(data)} bytes).")
print("PASS: ProfileScreen now uses its dedicated offline photographic background with a theme-aware readability overlay.")
