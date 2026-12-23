#!/usr/bin/env bash
set -euo pipefail

# Cubby worker / remote Linux VM personal profile script.
# Referenced by `~/.config/cubby/config.jsonc` (`"profile": "~/dotfiles/scripts/cubby-profile.sh"`).
#
# Ensures ~/dotfiles and mise are present, sets global MISE_ENV=cubby via ~/.config/mise/miserc.toml,
# and runs `mise bootstrap` for zsh, terminal CLIs, zsh plugins, and shell dotfiles — with zero
# Homebrew and without touching cubby's golden agent harness binaries.

export PATH="$HOME/.local/bin:$PATH"

dotfiles_dir="$HOME/dotfiles"
dotfiles_repo="${CUBBY_DOTFILES_REPO:-https://github.com/ferntheplant/dotfiles.git}"
dotfiles_ref="${CUBBY_DOTFILES_REF:-}"

if [[ ! -d "$dotfiles_dir/.git" ]]; then
  if [[ -n "$dotfiles_ref" ]]; then
    git clone --depth 1 --branch "$dotfiles_ref" "$dotfiles_repo" "$dotfiles_dir"
  else
    git clone --depth 1 "$dotfiles_repo" "$dotfiles_dir"
  fi
else
  git -C "$dotfiles_dir" pull --ff-only
fi

if ! command -v mise >/dev/null 2>&1; then
  curl -fsSL https://mise.run | sh
fi

mkdir -p "$HOME/.config/mise"
printf 'env = ["cubby"]\n' > "$HOME/.config/mise/miserc.toml"

mise trust "$dotfiles_dir"
MISE_ENV=cubby mise -C "$dotfiles_dir" bootstrap --yes
