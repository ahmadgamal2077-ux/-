from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()

marker = "    fun section(id: String): DhikrSection"
try:
    section_index = lines.index(marker)
except ValueError as exc:
    raise SystemExit("AtharCatalog section() marker not found") from exc

cursor = section_index - 1
while cursor >= 0 and not lines[cursor].strip():
    cursor -= 1

closing_indices = []
while cursor >= 0 and lines[cursor].strip() == ")":
    closing_indices.append(cursor)
    cursor -= 1

if len(closing_indices) == 2:
    del lines[closing_indices[0]]
elif len(closing_indices) != 1:
    raise SystemExit(
        f"Expected one listOf closing parenthesis before section(), found {len(closing_indices)}"
    )

updated = "\n".join(lines) + "\n"
if "\n    )\n    )\n\n    fun section(id: String)" in updated:
    raise SystemExit("Duplicate catalog closing parenthesis remains")

path.write_text(updated, encoding="utf-8")
print("Fixed AtharCatalog: exactly one listOf closing parenthesis remains before section().")
