#!/bin/bash
# Antigravity SessionStart hook: inject Rex terminal context, optional launcher instructions, and
# the agent identity (<model>+agy@<host>) with its Co-Authored-By commit trailer rule.
# See "Agents" and "Agent identity" in ~/dotfiles/README.md.
set -euo pipefail

input=$(cat)
messages=()

# 1. Rex terminal context (when running in a Rex pane)
if [[ -n "${REX_SESSION:-}" || -n "${REX_BLOCK:-}" ]] && command -v rex >/dev/null 2>&1; then
  rex_ctx=$(rex __internal session-start --agent agy 2>/dev/null || true)
  [[ -n "$rex_ctx" ]] && messages+=("$rex_ctx")
fi

# 2. Optional extra instructions from a launcher ($AGENT_INSTRUCTIONS_FILE)
if [[ -n "${AGENT_INSTRUCTIONS_FILE:-}" && -r "${AGENT_INSTRUCTIONS_FILE}" ]]; then
  extra_ctx=$(cat -- "$AGENT_INSTRUCTIONS_FILE" 2>/dev/null || true)
  [[ -n "$extra_ctx" ]] && messages+=("$extra_ctx")
fi

# 3. Agent identity (<model>+agy@<host>). The work profile keeps each harness's own trailer.
profile=$(cat "$HOME/dotfiles/.work/profile" 2>/dev/null || echo desktop)
if [[ "$profile" != "work" ]]; then
  model=$(jq -r '.modelName // empty' <<<"$input" 2>/dev/null || true)
  if [[ -n "$model" ]]; then
    # Normalize to a lowercase email-safe slug (e.g. "Gemini 4 Neon (High)" -> "gemini-4-neon-high")
    model=$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]' | sed -E 's|.*/||; s/\[.*\]$//; s/[^a-z0-9._-]+/-/g; s/^-+//; s/-+$//')
  fi
  [[ -n "$model" ]] || model="gemini"

  state_host="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/tailnet-name"
  host=""
  if [[ -r "$state_host" ]]; then
    host=$(tr -d '[:space:]' <"$state_host" 2>/dev/null || true)
  fi
  if [[ -z "$host" && -x "$HOME/dotfiles/scripts/tailnet-name.sh" ]]; then
    host=$("$HOME/dotfiles/scripts/tailnet-name.sh" 2>/dev/null || true)
  fi

  if [[ -n "$host" ]]; then
    identity="${model}+agy@${host}"
    messages+=("Your agent identity is ${identity}. End each git commit message with this trailer, in place of any other Co-Authored-By trailer for yourself:
Co-Authored-By: ${identity} <${identity}>")
  fi
fi

if [[ "${#messages[@]}" -eq 0 ]]; then
  printf '{}\n'
  exit 0
fi

jq -n '$ARGS.positional | {injectSteps: map({systemMessage: {systemMessage: .}})}' --args -- "${messages[@]}"
