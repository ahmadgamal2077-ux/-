from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()

marker_prefix = "fun section(id: String): DhikrSection"
section_index = next(
    (i for i, line in enumerate(lines) if line.strip().startswith(marker_prefix)),
    None,
)
if section_index is None:
    raise SystemExit("AtharCatalog section() declaration was not found")

cursor = section_index - 1
while cursor >= 0 and not lines[cursor].strip():
    cursor -= 1

# Only count the catalog's four-space close; do not count the eight-space close
# belonging to the final Dhikr(...) item.
closing_indices = []
while cursor >= 0 and lines[cursor] == "    )":
    closing_indices.append(cursor)
    cursor -= 1

if len(closing_indices) == 2:
    # The line closest to section() is the duplicate; keep the earlier listOf close.
    del lines[closing_indices[0]]
elif len(closing_indices) != 1:
    raise SystemExit(
        f"Expected one catalog listOf closing parenthesis before section(), found {len(closing_indices)}"
    )

updated = "\n".join(lines) + "\n"
if "\n    )\n    )\n\n    fun section(id: String)" in updated:
    raise SystemExit("Duplicate catalog closing parenthesis remains")

path.write_text(updated, encoding="utf-8")
print("Fixed AtharCatalog: exactly one listOf closing parenthesis remains before section().")
