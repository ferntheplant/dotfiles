#!/bin/bash
# Codex SessionStart hook: inject optional launcher instructions ($AGENT_INSTRUCTIONS_FILE) and
# the agent identity (<model>+codex@<host>) with its Co-Authored-By commit trailer rule.
# See "Agent identity" in ~/dotfiles/README.md.
set -euo pipefail

input=$(cat)
parts=()

if [[ -n "${AGENT_INSTRUCTIONS_FILE:-}" && -r "${AGENT_INSTRUCTIONS_FILE}" ]]; then
  extra=$(cat -- "$AGENT_INSTRUCTIONS_FILE" 2>/dev/null || true)
  [[ -n "$extra" ]] && parts+=("$extra")
fi

profile=$(cat "$HOME/dotfiles/.work/profile" 2>/dev/null || echo desktop)
if [[ "$profile" != "work" ]]; then
  model=$(jq -r '.model // empty' <<<"$input" 2>/dev/null || true)
  if [[ -z "$model" && -r "$HOME/.codex/config.toml" ]]; then
    model=$(sed -nE 's/^[[:space:]]*model[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$HOME/.codex/config.toml" | head -n 1 || true)
  fi
  if [[ -n "$model" ]]; then
    model=$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]' | sed -E 's|.*/||; s/\[.*\]$//; s/[^a-z0-9._-]+/-/g; s/^-+//; s/-+$//')
  fi
  [[ -n "$model" ]] || model="codex"

  state_host="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/tailnet-name"
  host=""
  if [[ -r "$state_host" ]]; then
    host=$(tr -d '[:space:]' <"$state_host" 2>/dev/null || true)
  fi
  if [[ -z "$host" && -x "$HOME/dotfiles/scripts/tailnet-name.sh" ]]; then
    host=$("$HOME/dotfiles/scripts/tailnet-name.sh" 2>/dev/null || true)
  fi

  if [[ -n "$host" ]]; then
    identity="${model}+codex@${host}"
    parts+=("Your agent identity is ${identity}. End each git commit message with this trailer, in place of any other Co-Authored-By trailer for yourself:
Co-Authored-By: ${identity} <${identity}>")
  fi
fi

if [[ "${#parts[@]}" -eq 0 ]]; then
  exit 0
fi

context=$(printf '%s\n\n' "${parts[@]}")
context="${context%$'\n\n'}"
jq -n --arg context "$context" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $context}}'
