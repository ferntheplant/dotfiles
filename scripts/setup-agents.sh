#!/bin/bash
set -euo pipefail
umask 077

dotfiles="$HOME/dotfiles"
claude_home="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
codex_home="${CODEX_HOME:-$HOME/.codex}"
agy_home="$HOME/.gemini"
pi_home="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
backup=""
collector=""
push=""
# The gitignored .work/global-skills names the global skills that this machine keeps, one name on
# each line. A "#" starts a comment. The script moves every other global skill except Rex's.
keep_skills=()
if [[ -r "$dotfiles/.work/global-skills" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line//[[:space:]]/}"
    [[ -z "$line" ]] || keep_skills+=("$line")
  done < "$dotfiles/.work/global-skills"
fi
[[ ! -x "$HOME/.local/bin/otel-ondemand" ]] || printf -v collector '%q' "$HOME/.local/bin/otel-ondemand"
[[ ! -x "$HOME/.local/bin/trace-push" ]] || printf -v push '%q' "$HOME/.local/bin/trace-push"

read_json() {
  if [[ -s "$1" ]]; then
    jq . "$1"
  else
    printf '{}\n'
  fi
}

write_json() {
  local target="$1" merged="$2" current="$3" backup tmp
  if [[ "$merged" == "$current" && ! -L "$target" && -s "$target" ]]; then
    return
  fi
  mkdir -p "$(dirname "$target")"
  if [[ -s "$target" ]]; then
    backup="$target.$(date +%Y%m%d%H%M%S).bak"
    cp "$target" "$backup"
    echo "Backed up $target to $backup"
  fi
  tmp=$(mktemp "$target.XXXXXX")
  printf '%s\n' "$merged" > "$tmp"
  mv -f "$tmp" "$target"
  echo "Updated $target"
}

configure_antigravity() {
  local directory="$agy_home/config" cli="$agy_home/antigravity-cli/settings.json"
  local hooks current merged
  current=$(read_json "$directory/skills.json")
  write_json "$directory/skills.json" "$(jq -n '{entries: []}')" "$current"

  hooks=$(jq -n --arg collector "$collector" --arg push "$push" '
    def hook($command; $timeout): {type: "command", command: $command, timeout: $timeout};
    hook("python3 \"$HOME/dotfiles/scripts/agent_statusline.py\" agy-hook"; 5) as $turn
    |
    {"dotfiles-session-start": {
        SessionStart: [hook("bash ~/.gemini/config/hooks/session-start.sh"; 5)]
      },
      "dotfiles-turn-timing": {
        PreInvocation: [$turn],
        Stop: [$turn]
      }}
    + if $collector != "" or $push != "" then {
        "dotfiles-telemetry": (
          ([if $collector != "" then hook($collector; 10) else empty end,
            if $push != "" then hook($push + " all --background"; 10) else empty end]
            | {SessionStart: .})
          + if $push != "" then {Stop: [hook($push + " agy"; 10)]} else {} end
        )
      } else {} end
  ')
  current=$(read_json "$directory/hooks.json")
  write_json "$directory/hooks.json" "$hooks" "$current"

  current=$(read_json "$cli")
  merged=$(jq -n --argjson cur "$current" --slurpfile base "$dotfiles/antigravity/.gemini/antigravity-cli/settings.base.json" '
    $cur * $base[0]
    | .permissions.allow = reduce ($cur.permissions.allow // [])[] as $rule
        (.permissions.allow; if index($rule) == null then . + [$rule] else . end)
    | del(.agent)
  ')
  write_json "$cli" "$merged" "$current"
}

configure_claude() {
  local target="$claude_home/settings.json" base="$dotfiles/claude/.claude/settings.base.json"
  local current merged identity identity_command runtime rex_socket=""
  current=$(read_json "$target")
  [[ "$(uname -s)" == "Darwin" ]] && rex_socket="$HOME/Library/Application Support/rex/server.sock"
  identity="claude+claude@$tailnet_name"
  printf -v identity_command '%q' "$claude_home/hooks/agent-identity.sh"

  merged=$(jq -n -L "$dotfiles/scripts" --slurpfile base "$base" --argjson current "$current" \
    --arg collector "$collector" --arg push "$push" --arg identity "$identity" \
    --arg identity_command "bash $identity_command" --arg rex_socket "$rex_socket" '
    include "agent-hooks";
    ($current * $base[0])
    | .hooks = agent_hooks("claude"; $base[0].hooks.SessionStart[0].hooks[0];
        ($base[0].hooks.SessionStart[1].hooks[0] | .command = $identity_command); $collector; $push)
    | .hooks.Stop = [{hooks: [{
        type: "command", command: "python3 \"$HOME/dotfiles/scripts/agent_statusline.py\" claude-stop", timeout: 5
      }]}] + (.hooks.Stop // [])
    | .env = (((.env // {}) | with_entries(select(.key | test("^(OTEL_|CLAUDE_CODE_(ENABLE|ENHANCED)_TELEMETRY)"))))
        + ($base[0].env // {}))
    | .env.AGENT_IDENTITY = $identity
    # Let sandboxed commands, such as `rex ... | jq`, reach the local Rex server. Keep the sockets
    # that the live file already allows, such as a machine-only Docker socket.
    | if $rex_socket != "" then
        .sandbox.network.allowUnixSockets = ((.sandbox.network.allowUnixSockets // []) - [$rex_socket] + [$rex_socket])
      else . end
    | del(.modelSettings, .outputStyle, .pluginConfigs, .extraKnownMarketplaces, .skillOverrides,
        .theme, .preferredNotifChannel)
    | if has("enabledPlugins") then .enabledPlugins |= map_values(false) else . end
  ')

  write_json "$target" "$merged" "$current"

  # Claude stores global MCP servers with its account and project state.
  runtime="$HOME/.claude.json"
  if [[ -s "$runtime" ]]; then
    current=$(read_json "$runtime")
    if jq -e '.mcpServers | length > 0' <<<"$current" >/dev/null; then
      merged=$(jq 'del(.mcpServers)' <<<"$current")
      write_json "$runtime" "$merged" "$current"
    fi
  fi
}

configure_codex() {
  local target="$codex_home/config.toml" base="$dotfiles/codex/.codex/config.base.toml"
  local python candidate hooks_target current merged rex_command identity_command
  mkdir -p "$codex_home"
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
removed_keys = ("developer_instructions", "instructions", "model_instructions_file",
                "experimental_instructions_file", "compact_prompt", "hooks", "mcp_servers",
                "plugins")
root_end = re.search(r'^\s*\[', original, re.M)
root_end = root_end.start() if root_end else len(original)
root = original[:root_end]
for key in removed_keys:
    match = re.search(rf'^[ \t]*{key}\s*=', root, re.M)
    if match:
        # Include continuation lines of multiline strings and inline values.
        stop = match.start()
        for line in root[stop:].splitlines(keepends=True):
            stop += len(line)
            try:
                tomllib.loads(root[match.start():stop])
            except tomllib.TOMLDecodeError:
                continue
            root = root[:match.start()] + root[stop:]
            break
tables = re.split(r'(?=^[ \t]*\[)', original[root_end:], flags=re.M)
removed_tables = (r'\s*\[\[?\s*(?:hooks(?:\.(?!state[.\]])|\])'
                  r'|mcp_servers(?:\.(?!dotfiles_statusline[.\]])|\])'
                  r'|(?:plugins|skills\.config)[.\]])')
clean = root + ''.join(table for table in tables if not re.match(removed_tables, table))
current = tomllib.loads(clean)
if (any(key in current for key in removed_keys if key not in {"hooks", "mcp_servers"})
        or set(current.get("hooks", {})) - {"state"}
        or set(current.get("mcp_servers", {})) - {"dotfiles_statusline"}):
    raise SystemExit(f'Cannot safely remove global overrides from {target_path}')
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

result = clean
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
if clean != original:
    with tempfile.NamedTemporaryFile('w', prefix='config.toml.', suffix='.bak',
                                     dir=target_path.parent, delete=False) as backup:
        backup.write(original)
        print(f'Backed up {target_path} to {backup.name}')
with tempfile.NamedTemporaryFile('w', dir=target_path.parent, delete=False) as temp:
    temp.write(result)
    temp_path = temp.name
os.replace(temp_path, target_path)
print(f'Updated {target_path}')
PY

  # Keep Rex and trace hooks at stable indices so Codex can reuse its trust records.
  hooks_target="$codex_home/hooks.json"
  current=$(read_json "$hooks_target")
  rex_command="/bin/sh -c 'rex __internal session-start --agent codex --feature-session-naming=false 2>/dev/null || true'"
  printf -v identity_command '%q' "$codex_home/hooks/agent-identity.sh"

  merged=$(jq -n -L "$dotfiles/scripts" --argjson current "$current" --arg rex "$rex_command" \
    --arg collector "$collector" --arg push "$push" --arg identity "bash $identity_command" '
    include "agent-hooks";
    ([$current.hooks.SessionStart[]?.hooks[]? | select(.command == $rex)][0]
      // {type: "command", command: $rex, timeout: 5, statusMessage: "Loading Rex terminal context"}) as $hook
    | $current | .hooks = agent_hooks("codex"; $hook;
        {type: "command", command: $identity, timeout: 5, statusMessage: "Loading agent identity"};
        $collector; $push)
  ')
  write_json "$hooks_target" "$merged" "$current"
}

configure_pi() {
  local target="$pi_home/settings.json" base="$dotfiles/pi/.pi/agent/settings.base.json"
  local current merged
  current=$(read_json "$target")
  merged=$(jq -n --argjson current "$current" --slurpfile base "$base" '
    ($current * $base[0])
    | del(.skills, .extensions, .prompts, .themes, .extensionChangelogVersions,
          .enableInstallTelemetry, .showCacheMissNotices, .quietStartup)
  ')
  write_json "$target" "$merged" "$current"
}

kept_skill() {
  local name="${1##*/}" kept
  for kept in ${keep_skills[@]+"${keep_skills[@]}"}; do
    [[ "$name" != "$kept" ]] || return 0
  done
  return 1
}

archive() {
  local path="$1" destination
  [[ -e "$path" || -L "$path" ]] || return 0
  if [[ -z "$backup" ]]; then
    mkdir -p "$state"
    backup=$(mktemp -d "$state/global-agent-config.XXXXXX")
  fi
  destination="$backup${path}"
  mkdir -p "$(dirname "$destination")"
  mv "$path" "$destination"
  printf 'Moved %s to %s\n' "$path" "$destination"
}

# Move old global customizations out of the search paths before installing Rex.
configure_rex() {
  local path rule ext dir skill
  for path in \
    "$claude_home/CLAUDE.md" "$claude_home/agent-instructions" "$claude_home/rules" "$claude_home/agents" \
    "$claude_home/commands" "$claude_home/output-styles" "$claude_home/keybindings.json" \
    "$codex_home/AGENTS.md" "$codex_home/AGENTS.override.md" "$codex_home/prompts" "$codex_home/agents" \
    "$agy_home/AGENTS.md" "$agy_home/GEMINI.md" "$agy_home/config/AGENTS.md" "$agy_home/config/GEMINI.md" \
    "$agy_home/config/rules" "$agy_home/config/rules.json" "$agy_home/config/agents" "$agy_home/config/agents.json" \
    "$agy_home/config/plugins" "$agy_home/config/plugins.json" "$agy_home/config/workflows" "$agy_home/config/workflows.json" \
    "$agy_home/config/mcp_config.json" "$agy_home/antigravity-cli/keybindings.json" \
    "$pi_home/AGENTS.md" "$pi_home/AGENTS.override.md" "$pi_home/CLAUDE.md" \
    "$pi_home/SYSTEM.md" "$pi_home/APPEND_SYSTEM.md" "$pi_home/keybindings.json" \
    "$pi_home/mcp.json" "$pi_home/prompts" "$pi_home/themes" "$pi_home/npm" "$pi_home/git"; do
    archive "$path"
  done

  for rule in "$codex_home/rules/"*.rules; do
    [[ "${rule##*/}" == dotfiles-git.rules ]] || archive "$rule"
  done

  for ext in "$pi_home/extensions/"*; do
    [[ -e "$ext" || -L "$ext" ]] || continue
    [[ "${ext##*/}" == dotfiles.ts ]] || archive "$ext"
  done

  mkdir -p "$state"
  printf '%s\n' "$tailnet_name" > "$state/tailnet-name"

  for dir in "$claude_home/skills" "$HOME/.agents/skills" "$codex_home/skills" "$agy_home/config/skills" \
    "$agy_home/skills" "$agy_home/antigravity-cli/skills" "$pi_home/skills"; do
    if [[ -L "$dir" ]]; then
      archive "$dir"
      continue
    fi
    for skill in "$dir"/*; do
      if [[ "$skill" == "$claude_home/skills/rex" || "$skill" == "$HOME/.agents/skills/rex" ]] &&
        [[ ! -L "$skill" ]] && grep -qF 'Installed by "rex skill setup"' "$skill/SKILL.md" 2>/dev/null; then
        continue
      fi
      kept_skill "$skill" || archive "$skill"
    done
  done

  if command -v rex >/dev/null 2>&1; then
    rex skill setup --agent claude --agent codex --agent pi --session-naming=false
  else
    printf '%s\n' 'Rex CLI unavailable. Run this script again after installing Rex.' >&2
  fi
}

stow --dir "$dotfiles" --target "$HOME" --no-folding antigravity claude codex pi
tailnet_name=$("$dotfiles/scripts/tailnet-name.sh")
configure_antigravity
configure_claude
configure_codex
configure_pi
configure_rex

# Machine-only agent settings, such as global MCP servers. This runs last, because the steps above
# remove global MCP servers.
if [[ -x "$dotfiles/.work/setup-agents.sh" ]]; then
  "$dotfiles/.work/setup-agents.sh"
fi
