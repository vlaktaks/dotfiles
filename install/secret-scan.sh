#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$REPO_ROOT"

# Scan working tree, staged changes and full Git history. Never print secret values.
if command -v gitleaks >/dev/null 2>&1; then
  GITLEAKS="$(command -v gitleaks)"
  CONFIG="$REPO_ROOT/.gitleaks.toml"
  "$GITLEAKS" dir "$REPO_ROOT" --config "$CONFIG" --redact --no-banner
  if ! git -C "$REPO_ROOT" diff --cached --quiet; then
    "$GITLEAKS" git "$REPO_ROOT" --staged --config "$CONFIG" --redact --no-banner
  else
    echo "gitleaks: no staged changes to scan" >&2
  fi
  "$GITLEAKS" git "$REPO_ROOT" --config "$CONFIG" --redact --no-banner
  exit 0
fi

echo "gitleaks not installed; running read-only fallback scan (paths only, no values)" >&2
python3 - "$REPO_ROOT" <<'PY'
import re, subprocess, sys
from pathlib import Path

root = Path(sys.argv[1])
patterns = [
    ("local-provider-api-key", re.compile(r'"(?:apiKey|api_key)"\s*:\s*"([^"{][^"]{7,})"', re.I)),
    ("magnitude-network-api-key", re.compile(r'"apiKey"\s*:\s*"([0-9a-f]{32,})"', re.I)),
]
placeholders = {"magnitude-local", "sk_omniroute", "__OMNI_API_KEY__"}
findings = []

def check(text, where):
    for name, rx in patterns:
        for m in rx.finditer(text):
            if m.group(1) in placeholders:
                continue
            findings.append((name, where))

tracked = subprocess.run(["git", "-C", str(root), "ls-files", "-z"], capture_output=True, check=True).stdout.split(b"\0")
for raw in tracked:
    if not raw:
        continue
    p = root / raw.decode()
    if p.is_file():
        try:
            check(p.read_text(encoding="utf-8", errors="ignore"), str(raw.decode()))
        except OSError:
            pass

# History: inspect every blob reachable from all refs, deduplicated by blob id.
revs = subprocess.run(["git", "-C", str(root), "rev-list", "--all", "--objects"], capture_output=True, text=True, check=True).stdout.splitlines()
seen = set()
for line in revs:
    parts = line.split(" ", 1)
    if len(parts) != 2:
        continue
    oid, path = parts
    if oid in seen:
        continue
    seen.add(oid)
    try:
        blob = subprocess.run(["git", "-C", str(root), "cat-file", "-p", oid], capture_output=True, check=True).stdout
    except subprocess.CalledProcessError:
        continue
    check(blob.decode("utf-8", errors="ignore"), f"history:{path}")

if findings:
    print("Potential secrets found (values redacted):", file=sys.stderr)
    seen_f = set()
    for name, where in findings:
        key = (name, where)
        if key in seen_f:
            continue
        seen_f.add(key)
        print(f"  - {name}: {where}", file=sys.stderr)
    sys.exit(1)
print("Fallback secret scan clean (tracked files + full history; placeholders allowlisted)", file=sys.stderr)
PY
