#!/bin/bash
set -euo pipefail

model=$(jq -r '.model // empty' 2>/dev/null || true)
config="${CODEX_HOME:-$HOME/.codex}/config.toml"
if [[ -z "$model" && -r "$config" ]]; then
  model=$(sed -nE 's/^[[:space:]]*model[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$config" | head -n 1 || true)
fi
model=$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]' | sed -E 's|.*/||; s/\[.*\]$//; s/[^a-z0-9._-]+/-/g; s/^-+//; s/-+$//')

state_host="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/tailnet-name"
if [[ -s "$state_host" ]]; then
  host=$(< "$state_host")
else
  host=$("$HOME/dotfiles/scripts/tailnet-name.sh")
fi

identity="${model:-codex}+codex@$host"
context="Your agent identity is $identity. End each git commit message with this trailer, in place of any other Co-Authored-By trailer for yourself:
Co-Authored-By: $identity <$identity>"
jq -n --arg context "$context" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $context}}'
