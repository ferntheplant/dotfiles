#!/usr/bin/env bash
set -euo pipefail

# Idempotent post-bootstrap task invoked by `[tasks.bootstrap]` in ~/dotfiles/mise/config.toml.
# Handles steps that are outside declarative mise bootstrap:
#   - git core.hooksPath for the dotfiles checkout
#   - agents env: vendor installer for agy + scripts/setup-agents.sh
#   - desktop env: Handy import, Vorssaint/Hidden Bar defaults

dotfiles="${DOTFILES_DIR:-$HOME/dotfiles}"
resolved_env="${MISE_ENV:-$(cd "$HOME" && mise exec -- printenv MISE_ENV 2>/dev/null || true)}"

has_env() {
  [[ ",${resolved_env}," == *",$1,"* ]]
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
  # Hidden Bar (needs Full Disk Access) and Vorssaint (needs quit/relaunch on diff).
  "$dotfiles/scripts/macos-defaults.sh"
  "$dotfiles/scripts/handy-settings.sh" import

  # Passwordless check for Karabiner DriverKit + kanata LaunchDaemons (actual install needs sudo).
  if [[ -x "$dotfiles/scripts/kanata.sh" ]] && ! "$dotfiles/scripts/kanata.sh" --check; then
    printf '\n⚠️  Kanata driver or LaunchDaemons need sudo setup/update — run: %s/scripts/kanata.sh\n' "$dotfiles"
  fi
fi
