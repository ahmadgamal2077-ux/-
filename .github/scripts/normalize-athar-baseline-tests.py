from pathlib import Path
import shutil
import sys

if len(sys.argv) != 2:
    raise SystemExit("Usage: normalize-athar-baseline-tests.py <target-test-file>")
source = Path(__file__).with_name("AtharNavigationTest-v1.1.0.kt")
target = Path(sys.argv[1])
if not source.is_file():
    raise SystemExit(f"Test fixture missing: {source}")
target.parent.mkdir(parents=True, exist_ok=True)
shutil.copyfile(source, target)
print(f"Installed stable Athar baseline instrumentation tests at {target}")
