#!/bin/bash
set -euo pipefail

# Install the nanobrew packages that this machine's profile selects. Safe to run again.
#   desktop  .Nanobrewfile, .Nanobrewfile.desktop, and Kiri (macOS only)
#   server   .Nanobrewfile only (a Mac server)
#   infra    .Nanobrewfile without casks and macOS-only formulas (a Linux server)
#   work     as desktop (the Pillar laptop, macOS)
#
# Every profile also gets Mitos, the editor, from its own installer (nanobrew does not package it).
#
# On Linux, the casks and the formulas in MACOS_ONLY are left out. The README tells how a Linux
# server gets the casks' tools.

fixed_location="$HOME/dotfiles"
profile="$(cat "$fixed_location/.work/profile" 2>/dev/null || echo desktop)"

# Formulas to skip on Linux:
#   mddog        mise installs the Linux release from GitHub
#   mole         has no Linux build
#   opencode-v2  an agent, and the infra profile gets no agents
#   stow         the bottle does not find its Perl modules after relocation; apt installs stow
MACOS_ONLY=("mddog" "mole" "opencode-v2" "stow")
# Linux-only dependencies of .Nanobrewfile formulas. Nanobrew installs the dependencies that
# Homebrew lists for macOS only, so it skips these:
#   alsa-lib, libxcb  ffmpeg
LINUX_DEPS=("alsa-lib" "libxcb")

bundle="$(mktemp)"
trap 'rm -f "$bundle"' EXIT

# Mitos (https://mitos.computer/docs/install) installs under ~/.local/share/mitos and links
# ~/.local/bin/ms, with no sudo and no shell changes. The installer checks the download against a
# SHA-256 checksum. This skips a machine that has ms, so a rerun does not upgrade it. To upgrade,
# run the installer by hand: curl -fsSL https://mitos.computer/install.sh | sh
install_mitos() {
	if [[ -x "$HOME/.local/bin/ms" ]]; then
		return 0
	fi
	curl -fsSL https://mitos.computer/install.sh | sh
}

# fx (https://fx.sh/docs/getting-started/installation) installs ~/.local/bin/fx. It updates itself,
# and `update` runs `fx upgrade`. The installer edits a shell startup file only when ~/.local/bin is
# not on PATH, and the dotfiles already put it there.
install_fx() {
	if [[ -x "$HOME/.local/bin/fx" ]]; then
		return 0
	fi
	curl -fsSL https://fx.sh/setup.sh | bash
}

# Antigravity CLI (https://antigravity.google/docs/getting-started) installs ~/.local/bin/agy.
# It updates itself, and `update` runs `agy update`.
install_agy() {
	if [[ -x "$HOME/.local/bin/agy" ]]; then
		return 0
	fi
	curl -fsSL https://antigravity.google/cli/install.sh | bash
}

# Kiri is the Docker context on every Mac. Nanobrew does not expand its architecture-specific cask URL.
install_kiri() {
	if [[ ! -x /Applications/Kiri.app/Contents/MacOS/kiri && ! -x "$HOME/Applications/Kiri.app/Contents/MacOS/kiri" ]]; then
		curl -fsSL https://runkiri.com/install.sh | KIRI_SKIP_SETUP=1 /bin/bash
	fi
}

if [[ "$(uname -s)" != "Linux" ]]; then
	nb bundle install "$fixed_location/.Nanobrewfile"
	if [[ "$profile" = "desktop" || "$profile" = "work" ]]; then
		nb bundle install "$fixed_location/.Nanobrewfile.desktop"
	fi
	install_kiri
	install_mitos
	install_fx
	install_agy
	exit 0
fi

if [[ "$profile" != "infra" ]]; then
	echo "❌ Linux supports the infra profile only: echo infra > $fixed_location/.work/profile" >&2
	exit 1
fi

# Keep the brew lines only, and drop each formula in MACOS_ONLY (with or without a tap prefix)
awk -F'"' -v skip="${MACOS_ONLY[*]}" '
	BEGIN { n = split(skip, s, " "); for (i = 1; i <= n; i++) macos[s[i]] = 1 }
	/^brew "/ { short = $2; sub(/.*\//, "", short); if (!(short in macos)) print }
' "$fixed_location/.Nanobrewfile" > "$bundle"

for dep in "${LINUX_DEPS[@]}"; do
	echo "brew \"$dep\"" >> "$bundle"
done

nb bundle install "$bundle"
install_mitos
