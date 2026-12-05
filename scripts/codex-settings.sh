#!/bin/bash
set -euo pipefail
umask 077

# Merge shared settings without rewriting Codex's project trust or runtime state.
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
# Apply the simple assignments in each shared table. Preserve all other keys.
sections = {}
section = ()
for line in base_text.splitlines(keepends=True):
    match = re.fullmatch(r"\s*\[([\w.]+)\]\s*\n?", line)
    if match:
        section = tuple(match.group(1).split('.'))
    elif re.match(r"\s*[\w-]+\s*=", line):
        key = line.split('=', 1)[0].strip()
        sections.setdefault(section, {})[key] = line

result = original
for path, assignments in sections.items():
    lines = result.splitlines(keepends=True)
    if path:
        header = '[' + '.'.join(path) + ']'
        start = next((i for i, line in enumerate(lines) if line.strip() == header), None)
        if start is None:
            result = result.rstrip() + ('\n\n' if result.strip() else '') + header + '\n'
            lines = result.splitlines(keepends=True)
            start = len(lines) - 1
        start += 1
    else:
        start = 0
    end = next((i for i in range(start, len(lines)) if lines[i].lstrip().startswith('[')), len(lines))
    part = lines[start:end]
    current_table = current
    for name in path:
        current_table = current_table.get(name, {}) if isinstance(current_table, dict) else {}
    for key, assignment in assignments.items():
        pattern = re.compile(r'^\s*' + re.escape(key) + r'\s*=.*(?:\n|$)')
        matches = [i for i, line in enumerate(part) if pattern.fullmatch(line)]
        if key in current_table and len(matches) != 1:
            raise SystemExit(f'Cannot safely update {".".join((*path, key))} in {target_path}')
        if matches:
            part[matches[0]] = assignment
        else:
            part.insert(0, assignment)
    result = ''.join(lines[:start] + part + lines[end:])

parsed = tomllib.loads(result)
def verify(expected, actual, prefix=()):
    for key, value in expected.items():
        if isinstance(value, dict):
            verify(value, actual.get(key, {}), (*prefix, key))
        elif actual.get(key) != value:
            raise SystemExit(f'Failed to preserve or apply {".".join((*prefix, key))}')
verify(base, parsed)
def local_only(existing, shared):
    return {key: local_only(value, shared.get(key, {})) if isinstance(value, dict) else value
            for key, value in existing.items() if key not in shared or isinstance(value, dict) and isinstance(shared[key], dict)}
verify(local_only(current, base), parsed)
if result == original:
    print(f'{target_path} already has the base settings')
    raise SystemExit
with tempfile.NamedTemporaryFile('w', dir=target_path.parent, delete=False) as temp:
    temp.write(result)
    temp_path = temp.name
os.replace(temp_path, target_path)
print(f'Updated {target_path}')
PY
