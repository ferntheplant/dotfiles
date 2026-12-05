#!/bin/bash
set -euo pipefail
umask 077

# Merge shared root settings without rewriting Codex's project trust or runtime state.
base="$HOME/dotfiles/codex/.codex/config.base.toml"
target="$HOME/.codex/config.toml"
mkdir -p "$(dirname "$target")"
python=""
for candidate in python3 python3.15 python3.14 python3.13 python3.12 python3.11 /opt/nanobrew/prefix/bin/python3; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import tomllib' >/dev/null 2>&1; then
    python="$candidate"
    break
  fi
done
if [[ -z "$python" ]]; then
  echo "Codex settings need Python 3.11 or later" >&2
  exit 1
fi
"$python" - "$base" "$target" <<'PY'
import os
from pathlib import Path
import re
import sys
import tempfile
import tomllib

base_path, target_path = map(Path, sys.argv[1:])
base_text = base_path.read_text()
base = tomllib.loads(base_text)
original = target_path.read_text() if target_path.exists() else ''
current = tomllib.loads(original)
lines = original.splitlines(keepends=True)
first_table = next((i for i, line in enumerate(lines) if line.lstrip().startswith('[')), len(lines))
root = lines[:first_table]
for key in base:
    pattern = re.compile(r'^\s*' + re.escape(key) + r'\s*=.*(?:\n|$)')
    matches = [i for i, line in enumerate(root) if pattern.fullmatch(line)]
    if key in current and len(matches) != 1:
        raise SystemExit(f'Cannot safely update {key} in {target_path}; use a simple root assignment')
    if matches:
        root[matches[0]] = ''
result = base_text.rstrip() + '\n\n' + ''.join(root).lstrip('\n') + ''.join(lines[first_table:])
parsed = tomllib.loads(result)
for key, value in base.items():
    if parsed.get(key) != value:
        raise SystemExit(f'Failed to apply {key}')
for key, value in current.items():
    if key not in base and parsed.get(key) != value:
        raise SystemExit(f'Would change local setting {key}')
if result == original:
    print(f'{target_path} already has the base settings')
    raise SystemExit
with tempfile.NamedTemporaryFile('w', dir=target_path.parent, delete=False) as temp:
    temp.write(result)
    temp_path = temp.name
os.replace(temp_path, target_path)
print(f'Updated {target_path}')
PY
