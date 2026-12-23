#!/usr/bin/env bash
set -euo pipefail

# Cubby worker / remote Linux VM personal profile script.
# Referenced by `~/.config/cubby/config.jsonc` (`"profile": "~/dotfiles/scripts/cubby-profile.sh"`).
#
# Installs mise if missing, then uses `mise bootstrap --from` to clone or update ~/dotfiles,
# save `env = ["cubby"]` to ~/.config/mise/miserc.local.toml, and apply zsh, terminal CLIs,
# zsh plugins, and shell dotfiles — with zero Homebrew and without touching cubby's golden
# image agent harnesses, gh/fj, or Rex binaries.

export PATH="$HOME/.local/bin:$PATH"

dotfiles_dir="$HOME/dotfiles"
dotfiles_repo="${CUBBY_DOTFILES_REPO:-https://github.com/ferntheplant/dotfiles.git}"
dotfiles_ref="${CUBBY_DOTFILES_REF:-}"

if ! command -v mise >/dev/null 2>&1; then
  curl -fsSL https://mise.run | sh
fi

source_url="$dotfiles_repo"
if [[ -n "$dotfiles_ref" ]]; then
  source_url="${source_url}?ref=${dotfiles_ref}"
fi

mise bootstrap \
  --from "$source_url" \
  --from-dir "$dotfiles_dir" \
  -E cubby \
  --save-env \
  --update \
  --yes
