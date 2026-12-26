#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "[hygiene] Checking tracked files for forbidden artifacts..."
FORBIDDEN="$(git ls-files | grep -vE '^ui/assets/icons/' | grep -E '^(build|dist)/|\.(png|jpg|jpeg|webp|gif|mov|mp4|log|lock|env|pem|key|p12|DS_Store)$' || true)"
if [ -n "$FORBIDDEN" ]; then
    echo "[hygiene] ERROR: Forbidden files tracked in Git:" >&2
    echo "$FORBIDDEN" >&2
    exit 1
fi

echo "[hygiene] Scanning tracked text files for leaked secrets or personal absolute paths..."
if git grep -nE 'BEGIN [A-Z ]*PRIVATE KEY|sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|/Users/[A-Za-z0-9._-]+/' -- ':!scripts/check-hygiene.sh'; then
    echo "[hygiene] ERROR: Potential secret or hardcoded personal path found above." >&2
    exit 1
fi

echo "[hygiene] Verifying relative links in Markdown docs..."
python3 - << 'PY'
import re, sys
from pathlib import Path

root = Path(".")
docs = [root / "README.md", root / "CONTRIBUTING.md", root / "AGENTS.md"]
link_re = re.compile(r"\]\(([^)#]+)(?:#[^)]*)?\)")
missing = []

for doc in docs:
    if not doc.exists():
        continue
    text = doc.read_text(encoding="utf-8")
    for raw in link_re.findall(text):
        target = raw.strip()
        if not target or target.startswith(("http://", "https://", "mailto:")):
            continue
        resolved = (doc.parent / target).resolve()
        if not resolved.exists():
            missing.append(f"{doc}: broken link -> {target}")

if missing:
    for line in missing:
        print(f"[hygiene] ERROR: {line}", file=sys.stderr)
    sys.exit(1)

print("[hygiene] All Markdown relative links verified.")
PY

echo "[hygiene] Passed."
