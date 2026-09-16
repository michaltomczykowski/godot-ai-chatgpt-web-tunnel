from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
SKIP_SUFFIXES = {".zip", ".png", ".jpg", ".jpeg", ".webp", ".exe", ".dll", ".so", ".dylib"}
# Git's own object store is binary and not part of the shipped tree; walking it
# made the check fail in every real clone.
SKIP_DIRS = {".git"}

bad = []
checked = 0

for path in ROOT.rglob("*"):
    if not path.is_file() or path.suffix.lower() in SKIP_SUFFIXES:
        continue
    if any(part in SKIP_DIRS for part in path.relative_to(ROOT).parts):
        continue
    data = path.read_bytes()
    checked += 1
    if b"\x00" in data:
        bad.append(f"{path.relative_to(ROOT)}: literal NUL byte")
        continue
    try:
        data.decode("utf-8")
    except UnicodeDecodeError as exc:
        bad.append(f"{path.relative_to(ROOT)}: invalid UTF-8 ({exc})")

if bad:
    print("Encoding check FAILED:")
    for item in bad:
        print(" -", item)
    sys.exit(1)

print(f"Encoding check OK: {checked} text files, UTF-8, no NUL bytes.")
