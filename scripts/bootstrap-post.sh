#!/usr/bin/env bash
set -euo pipefail

# Idempotent post-bootstrap task invoked by `[tasks.bootstrap]` in ~/dotfiles/mise/config.toml.
# Handles steps that are outside declarative mise bootstrap:
#   - git core.hooksPath for the dotfiles checkout
#   - agents env: vendor installer for agy + scripts/setup-agents.sh
#   - desktop env: Spaceman first-run config seed, Handy import, Vorssaint/Hidden Bar defaults

dotfiles="${DOTFILES_DIR:-$HOME/dotfiles}"

has_env() {
  local needle="$1"
  if [[ -n "${MISE_ENV:-}" ]]; then
    [[ ",${MISE_ENV}," == *",$needle,"* ]]
    return
  fi
  local rc="$HOME/.config/mise/miserc.toml"
  [[ -r "$rc" ]] && grep -qE "\"$needle\"|'$needle'" "$rc"
}

# Point git hooks at .githooks when inside a writable dotfiles git checkout.
if [[ -d "$dotfiles/.git" && -d "$dotfiles/.githooks" ]]; then
  git -C "$dotfiles" config core.hooksPath .githooks
fi

if has_env agents; then
  # Antigravity CLI uses its own vendor installer and `agy update` (not mise's registry).
  if [[ ! -x "$HOME/.local/bin/agy" ]]; then
    curl -fsSL https://antigravity.google/cli/install.sh | bash
  fi
  "$dotfiles/scripts/setup-agents.sh"
fi

if has_env desktop && [[ "$(uname -s)" == "Darwin" ]]; then
  # Spaceman edits this file from its Settings UI; seed a writable copy on first setup only.
  spaceman_dir="$HOME/Library/Application Support/Spaceman"
  if [[ ! -e "$spaceman_dir/config.toml" && ! -L "$spaceman_dir/config.toml" ]]; then
    mkdir -p "$spaceman_dir"
    cp -n "$dotfiles/spaceman/config.toml" "$spaceman_dir/config.toml"
  fi

  # Hidden Bar (needs Full Disk Access) and Vorssaint (needs quit/relaunch on diff).
  "$dotfiles/scripts/macos-defaults.sh"
  "$dotfiles/scripts/handy-settings.sh" import
fi
