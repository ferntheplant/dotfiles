#!/bin/bash
set -euo pipefail
umask 077

# Merge the shared Antigravity config into its writable files; base keys win, local keys survive:
#   ~/.gemini/config/skills.json              (shared skills from ~/.claude/skills, excluding synced/)
#   ~/.gemini/config/hooks.json               (SessionStart hook: Rex context, identity, extra instructions)
#   ~/.gemini/config/mcp_config.json          (kvm-pilot MCP server on the machine that reaches the KVM)
#   ~/.gemini/antigravity-cli/settings.json    (CLI TUI preferences and custom status line)
#   ~/.gemini/antigravity-cli/keybindings.json (CLI keybindings; agy rewrites this file on startup)
# Keep auth, sessions, caches, and machine-local settings out of the stow package.

DOTFILES="$HOME/dotfiles"
CONFIG_DIR="$HOME/.gemini/config"
CLI_DIR="$HOME/.gemini/antigravity-cli"
CLI_BASE="$DOTFILES/antigravity/.gemini/antigravity-cli/settings.base.json"
KEYBINDS_BASE="$DOTFILES/antigravity/.gemini/antigravity-cli/keybindings.base.json"

read_json() {
  local file="$1"
  if [[ -s "$file" ]]; then
    jq . "$file"
  else
    printf '{}\n'
  fi
}

write_json() {
  local target="$1" merged="$2" had_content=false backup
  mkdir -p "$(dirname "$target")"
  [[ -s "$target" ]] && had_content=true

  if [[ ! -L "$target" && "$had_content" == true && "$merged" == "$(jq . "$target" 2>/dev/null || true)" ]]; then
    echo "✅ $target already has the base settings"
    return 0
  fi

  if [[ "$had_content" == true ]]; then
    backup="$target.$(date +%Y%m%d%H%M%S).bak"
    cp "$target" "$backup"
    echo "Backed up $target to $backup"
  fi
  # Antigravity owns the live JSON files, not symlinks into the repo.
  [[ -L "$target" ]] && rm "$target"
  printf '%s\n' "$merged" > "$target"
  echo "✅ Updated $target"
}

# Save the Tailscale machine name for the SessionStart hook (sandboxes may block the Tailscale app).
state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
mkdir -p "$state"
"$DOTFILES/scripts/tailnet-name.sh" > "$state/tailnet-name"

# --- Skills manifest (~/.gemini/config/skills.json) ---
# Antigravity does not expand ~ in skills.json, so write the resolved $HOME path.
skills_target="$CONFIG_DIR/skills.json"
skills_cur=$(read_json "$skills_target")
skills_merged=$(jq -n --argjson cur "$skills_cur" --arg path "$HOME/.claude/skills" '
  {path: $path, exclude: ["synced"]} as $entry
  | ($cur.entries // []) as $entries
  | $cur + {
      entries: (
        if any($entries[]; .path == $path) then
          ($entries | map(if .path == $path then $entry else . end))
        else
          $entries + [$entry]
        end
      )
    }
')
write_json "$skills_target" "$skills_merged"

# --- Global hooks (~/.gemini/config/hooks.json) ---
hooks_target="$CONFIG_DIR/hooks.json"
hooks_cur=$(read_json "$hooks_target")
hooks_merged=$(jq -n --argjson cur "$hooks_cur" '
  $cur + {
    "dotfiles-session-start": {
      "SessionStart": [
        {
          "type": "command",
          "command": "bash ~/.gemini/config/hooks/session-start.sh",
          "timeout": 5
        }
      ]
    }
  }
')
write_json "$hooks_target" "$hooks_merged"

# --- Global MCP servers (~/.gemini/config/mcp_config.json) ---
kvm_profile=comet
if [[ ! -f "$DOTFILES/.work/kvm-pilot.zsh" ]]; then
  : # This machine does not reach the KVM.
elif security find-generic-password -s kvm-pilot -a "$kvm_profile" >/dev/null 2>&1; then
  mcp_target="$CONFIG_DIR/mcp_config.json"
  mcp_cur=$(read_json "$mcp_target")
  mcp_merged=$(jq -n --argjson cur "$mcp_cur" \
    --arg cmd "$HOME/.local/bin/kvm-pilot-mcp.sh" --arg profile "$kvm_profile" '
    $cur
    | .mcpServers = ((.mcpServers // {}) + {
        "kvm-pilot": {
          command: $cmd,
          args: [],
          env: {
            KVM_PILOT_PROFILE: $profile,
            KVM_PILOT_MCP_READ_ONLY: "1"
          }
        }
      })
  ')
  write_json "$mcp_target" "$mcp_merged"
else
  echo "⏭️  MCP server kvm-pilot skipped: the keychain has no password for $kvm_profile"
  echo "   Add it with: security add-generic-password -s kvm-pilot -a $kvm_profile -w"
fi

# --- CLI settings (~/.gemini/antigravity-cli/settings.json) ---
cli_target="$CLI_DIR/settings.json"
cli_cur=$(read_json "$cli_target")
cli_merged=$(jq -n --argjson cur "$cli_cur" --slurpfile base "$CLI_BASE" '$cur * $base[0]')
write_json "$cli_target" "$cli_merged"

# --- CLI keybindings (~/.gemini/antigravity-cli/keybindings.json) ---
# Antigravity writes a full regular file here on startup, so merge rather than symlink.
kb_target="$CLI_DIR/keybindings.json"
kb_cur=$(read_json "$kb_target")
kb_merged=$(jq -n --argjson cur "$kb_cur" --slurpfile base "$KEYBINDS_BASE" '$cur * $base[0]')
write_json "$kb_target" "$kb_merged"
