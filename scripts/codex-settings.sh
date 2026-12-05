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

# Save the Tailscale machine name for the SessionStart identity hook.
state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
mkdir -p "$state"
"$HOME/dotfiles/scripts/tailnet-name.sh" > "$state/tailnet-name"

# Install the Rex skill stub for Codex before merging hooks.json when rex is available.
if command -v rex >/dev/null 2>&1 && [[ ! -f "$HOME/.agents/skills/rex/SKILL.md" ]]; then
  rex skill setup --agent codex --session-naming >/dev/null 2>&1 || true
fi

# Merge managed SessionStart hooks into ~/.codex/hooks.json (Rex context + agent identity).
# The work profile keeps Codex's own commit trailer and omits the identity hook.
hooks_target="$HOME/.codex/hooks.json"
[[ -s "$hooks_target" ]] || printf '{}\n' > "$hooks_target"
work=false
[[ "$(cat "$HOME/dotfiles/.work/profile" 2>/dev/null || true)" = "work" ]] && work=true

hooks_merged=$(jq -n --slurpfile cur "$hooks_target" --argjson work "$work" '
  def add_group($have; $group; $cmd):
    if any($have[]; any(.hooks[]?; .command == $cmd)) then $have else $have + [$group] end;
  def drop_cmd($have; $cmd):
    $have | map(select(any(.hooks[]?; .command == $cmd) | not));
  ($cur[0].hooks // {}) as $h
  | ($h.SessionStart // []) as $ss
  | add_group($ss;
      {hooks: [{
        type: "command",
        command: "/bin/sh -c '\''rex __internal session-start --agent codex 2>/dev/null || true'\''",
        timeout: 5,
        statusMessage: "Loading Rex terminal context"
      }]};
      "/bin/sh -c '\''rex __internal session-start --agent codex 2>/dev/null || true'\''") as $ss
  | (if $work then
       drop_cmd($ss; "bash ~/.codex/hooks/agent-identity.sh")
     else
       add_group($ss;
         {hooks: [{
           type: "command",
           command: "bash ~/.codex/hooks/agent-identity.sh",
           timeout: 5,
           statusMessage: "Loading agent identity"
         }]};
         "bash ~/.codex/hooks/agent-identity.sh")
     end) as $ss
  | $cur[0] | .hooks = ($h + {SessionStart: $ss})
')

if [[ "$hooks_merged" == "$(jq . "$hooks_target" 2>/dev/null || true)" ]]; then
  echo "$hooks_target already has the base hooks"
else
  backup="$hooks_target.$(date +%Y%m%d%H%M%S).bak"
  cp "$hooks_target" "$backup"
  printf '%s\n' "$hooks_merged" > "$hooks_target"
  echo "Updated $hooks_target (backup: $backup)"
fi
