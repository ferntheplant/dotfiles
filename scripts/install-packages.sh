#!/bin/bash
set -euo pipefail

# Install the nanobrew packages that this machine's profile selects. Safe to run again.
# scripts/nanobrew-list.sh prints the packages for this machine:
#   desktop  .Nanobrewfile, .Nanobrewfile.desktop, and .work/Nanobrewfile
#   server   .Nanobrewfile and .work/Nanobrewfile (a Mac server)
#   infra    .Nanobrewfile without casks and macOS-only formulas (a Linux server)
#   work     as desktop (the Pillar laptop, macOS)
# A name in the gitignored .work/nanobrew-skip is not installed. That also applies to the
# installers below: agy, fx, kiri, and mitos.
#
# Every profile also gets Mitos, the editor, from its own installer (nanobrew does not package it).
# The Macs also get Kiri, fx, and agy from their installers.
#
# On Linux, the casks and the formulas in MACOS_ONLY (in nanobrew-list.sh) are left out. The
# README tells how a Linux server gets the casks' tools.

fixed_location="$HOME/dotfiles"
profile="$(cat "$fixed_location/.work/profile" 2>/dev/null || echo desktop)"

list="$fixed_location/scripts/nanobrew-list.sh"
# Run an installer unless .work/nanobrew-skip names it.
unless_skipped() {
	if "$list" --skips "$1"; then
		echo "⏭️  $1 skipped: .work/nanobrew-skip names it"
	else
		"$2"
	fi
}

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
	"$list" > "$bundle"
	nb bundle install "$bundle"
	unless_skipped kiri install_kiri
	unless_skipped mitos install_mitos
	unless_skipped fx install_fx
	unless_skipped agy install_agy
	exit 0
fi

if [[ "$profile" != "infra" ]]; then
	echo "❌ Linux supports the infra profile only: echo infra > $fixed_location/.work/profile" >&2
	exit 1
fi

"$list" > "$bundle"
nb bundle install "$bundle"
unless_skipped mitos install_mitos
