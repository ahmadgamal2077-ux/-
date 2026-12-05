#!/usr/bin/env bash
set -euo pipefail
W="$GITHUB_WORKSPACE"
A="$W/athar_android"
T="$ANDROID_HOME/build-tools/37.0.0"
mkdir -p "$W/diagnostics" "$W/release"

ARCHIVE="$W/build-input/athar-1.4.0-user-artwork-source.tar.gz"
if [[ ! -s "$ARCHIVE" ]]; then
  echo "::error::Upload build-input/athar-1.4.0-user-artwork-source.tar.gz to this branch to provide the approved user artwork source."
  exit 20
fi
tar -xzf "$ARCHIVE" -C "$W"
# Install the approved new Athar launcher artwork from the repository.
LAUNCHER_ICON="$W/.github/scripts/assets/athar_launcher_foreground.webp"
if [[ ! -s "$LAUNCHER_ICON" ]]; then
  echo "::error::The new Athar launcher artwork is missing."
  exit 22
fi
install -m 644 "$LAUNCHER_ICON" "$A/app/src/main/res/drawable/athar_launcher_foreground.webp"
python3 - "$A/app/src/main/res/drawable/athar_launcher_foreground.webp" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
data = p.read_bytes()
if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
    raise SystemExit("The new launcher icon is not a valid WebP image.")
if int.from_bytes(data[4:8], "little") + 8 != len(data):
    raise SystemExit("The new launcher icon is truncated.")
print(f"PASS: new Athar launcher icon installed ({len(data)} bytes).")
PY

# Repair the share-message newline in the supplied UI source before Kotlin compilation.
python3 - "$A/app/src/main/java/com/ahmad/athar/ui/AtharApp.kt" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text(encoding="utf-8")
bad = 'putExtra(Intent.EXTRA_TEXT, "أثر 🍃\nمساحة هادئة للأذكار والسكينة، تعمل دون اتصال بالإنترنت.")'
good = 'putExtra(Intent.EXTRA_TEXT, "أثر 🍃\\nمساحة هادئة للأذكار والسكينة، تعمل دون اتصال بالإنترنت.")'
if bad not in s:
    raise SystemExit("Expected malformed share-message string not found; refusing to alter unrelated UI code.")
s = s.replace(bad, good, 1)
p.write_text(s, encoding="utf-8")
print("PASS: repaired the multiline Arabic share-message string.")
PY
test -s "$A/app/build.gradle.kts"
test -s "$A/app/src/main/java/com/ahmad/athar/ui/AtharApp.kt"
test -s "$A/scripts/verify_source.py"

# Restore the permanent release key only after the source has been unpacked.
install -m 600 /tmp/athar-release-key.jks "$A/app/athar-release-key.jks"
install -m 600 /tmp/athar-keystore.properties "$A/keystore.properties"

# Require every requested background and icon before compiling.
required=(
 athar_home_background.webp athar_reader_background.webp
 athar_registration_background.webp athar_tasbih_background.webp
 athar_icon_add.webp athar_icon_bookmark.webp athar_icon_check.webp
 athar_icon_favorite.webp athar_icon_home.webp athar_icon_journal.webp
 athar_icon_leaf.webp athar_icon_ornament.webp athar_icon_profile.webp
 athar_icon_reset.webp athar_icon_settings.webp athar_icon_share.webp
 athar_icon_tasbih.webp
)
missing=()
for name in "${required[@]}"; do
  found="$(find "$A/app/src/main/res" -type f -name "$name" -print -quit)"
  [[ -n "$found" ]] || missing+=("$name")
done
if (( ${#missing[@]} )); then
  {
    echo "## Build 5 visual asset check"
    echo "Missing approved user artwork:"
    printf -- '- %s\n' "${missing[@]}"
  } >> "$GITHUB_STEP_SUMMARY"
  printf 'MISSING APPROVED ARTWORK: %s\n' "${missing[@]}"
  echo "::error::Refusing to produce an incomplete visual update."
  exit 21
fi

python3 - "$A/app/build.gradle.kts" "$A/scripts/verify_source.py" "$A/app/src/main/java/com/ahmad/athar/ui/AtharApp.kt" <<'PY'
from pathlib import Path
import re, sys
gradle = Path(sys.argv[1])
verifier = Path(sys.argv[2])
ui = Path(sys.argv[3])
g = gradle.read_text(encoding="utf-8")
if 'versionName = "1.4.0"' not in g:
    raise SystemExit("The supplied source archive is not based on Athar 1.4.0.")
m = re.search(r"versionCode\s*=\s*(\d+)", g)
if not m or int(m.group(1)) not in (5, 6, 7):
    raise SystemExit("Unexpected base versionCode; expected 5, 6 or 7.")
g = g.replace('versionName = "1.4.0"', 'versionName = "1.4.2"')
g = re.sub(r"versionCode\s*=\s*\d+", "versionCode = 7", g, count=1)
gradle.write_text(g, encoding="utf-8")

v = verifier.read_text(encoding="utf-8")
v = v.replace('versionName = "1.4.0"', 'versionName = "1.4.2"')
v = v.replace('versionName=1.4.0', 'versionName=1.4.2')
v = v.replace('"الإصدار 1.4.0"', '"الإصدار 1.4.2"')
v = v.replace("versionCode = 5", "versionCode = 7")
v = v.replace("versionCode = 6", "versionCode = 7")
v = v.replace("upgrade-safe versionCode 5", "upgrade-safe versionCode 7")
v = v.replace("upgrade-safe versionCode 6", "upgrade-safe versionCode 7")
verifier.write_text(v, encoding="utf-8")

u = ui.read_text(encoding="utf-8")
u = u.replace('"الإصدار 1.4.0"', '"الإصدار 1.4.2"')
ui.write_text(u, encoding="utf-8")
print("PASS: Athar base promoted to versionName 1.4.2 / versionCode 7.")
PY

python3 - "$A/app/src/main/res" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1])
names = [
 "athar_home_background.webp","athar_reader_background.webp",
 "athar_registration_background.webp","athar_tasbih_background.webp",
 "athar_icon_add.webp","athar_icon_bookmark.webp","athar_icon_check.webp",
 "athar_icon_favorite.webp","athar_icon_home.webp","athar_icon_journal.webp",
 "athar_icon_leaf.webp","athar_icon_ornament.webp","athar_icon_profile.webp",
 "athar_icon_reset.webp","athar_icon_settings.webp","athar_icon_share.webp",
 "athar_icon_tasbih.webp",
]
for name in names:
    p = next(root.rglob(name))
    data = p.read_bytes()
    if len(data) < 16 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise SystemExit(f"Invalid WebP: {p}")
    if int.from_bytes(data[4:8], "little") + 8 != len(data):
        raise SystemExit(f"Truncated WebP: {p}")
print(f"PASS: all {len(names)} approved artwork files are complete WebP images.")
PY

tar -czf "$W/athar-1.4.2-build7-source.tar.gz" -C "$W" athar_android
(
 cd "$A"
 python3 scripts/verify_source.py
 # Build both direct-install APK and Google Play App Bundle.
 gradle --no-daemon clean testDebugUnitTest lintDebug assembleRelease bundleRelease
)
APK="$A/app/build/outputs/apk/release/app-release.apk"
AAB="$A/app/build/outputs/bundle/release/app-release.aab"
test -s "$APK"
test -s "$AAB"
unzip -tqq "$AAB"
jarsigner -verify "$AAB" > "$W/diagnostics/aab-jarsigner.txt"
keytool -printcert -jarfile "$AAB" | tee "$W/diagnostics/aab-certificate.txt"
grep -qi '74:AE:A5:A8:6A:CD:A6:14:BF:6C:1C:07:3B:42:37:44:22:F1:E1:0E:27:33:52:FD:F5:87:D3:EB:1A:94:AB:C5' "$W/diagnostics/aab-certificate.txt"
cp "$AAB" "$W/release/athar-1.4.2-build7-with-new-icon.aab"
"$T/zipalign" -c -v 4 "$APK" > "$W/diagnostics/zipalign.txt"
"$T/apksigner" verify --verbose --print-certs --min-sdk-version 26 --max-sdk-version 37 "$APK" | tee "$W/diagnostics/signature.txt"
"$T/aapt" dump badging "$APK" | tee "$W/diagnostics/badging.txt"
"$T/aapt" dump permissions "$APK" | tee "$W/diagnostics/permissions.txt"
grep -q "name='com.ahmad.athar' versionCode='7' versionName='1.4.2'" "$W/diagnostics/badging.txt"
grep -q '74aea5a86acda614bf6c1c073b42374422f1e10e273352fdf587d3eb1a94abc5' "$W/diagnostics/signature.txt"
if grep -q 'android.permission.INTERNET' "$W/diagnostics/permissions.txt"; then
 echo "::error::Unexpected INTERNET permission."
 exit 1
fi
cp "$APK" "$W/release/athar-1.4.2-build7-with-new-icon.apk"
sha256sum "$W/release/athar-1.4.2-build7-with-new-icon.apk" | tee "$W/diagnostics/sha256.txt"
stat -c '%n %s bytes' "$W/release/athar-1.4.2-build7-with-new-icon.apk" | tee "$W/diagnostics/size.txt"
{
 echo "## Athar 1.4.2 Build 7 — based on supplied Build 5"
 echo "- Package: com.ahmad.athar / versionName 1.4.2 / versionCode 7."
 echo "- All 4 backgrounds, 13 requested icons and the new launcher icon validated."
 echo "- Unit tests, lint, APK and AAB release assembly, AAB signature, zipalign and permanent signing certificate verified."
 echo "- No INTERNET permission."
 cat "$W/diagnostics/size.txt"
 cat "$W/diagnostics/sha256.txt"
 cat "$W/diagnostics/badging.txt"
 echo "- Signed Android App Bundle available: release/athar-1.4.2-build7-with-new-icon.aab"
} >> "$GITHUB_STEP_SUMMARY"
