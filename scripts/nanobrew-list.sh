#!/bin/bash
set -euo pipefail

# The nanobrew packages that this machine installs. You edit the package lists by hand; no script
# writes them:
#   .Nanobrewfile           core packages, for every profile
#   .Nanobrewfile.desktop   desktop packages and the mas lines, for the desktop and work profiles
#   .work/Nanobrewfile      packages for this machine only (gitignored; macOS only)
# The gitignored .work/nanobrew-skip names the packages that this machine does not install. Write
# one name on each line: a full name (deepanshumishraa/tap/leaf), a short name (leaf), a
# Mac App Store app name (Tailscale), or an installer in install-packages.sh (agy, kiri, mitos).
# A "#" starts a comment.
#
#   nanobrew-list.sh               print the bundle lines (brew, cask, mas) for this machine
#   nanobrew-list.sh --skips NAME  exit 0 when .work/nanobrew-skip names NAME
#   nanobrew-list.sh --check       compare the lists with what nanobrew installed here; exit 1 on a
#                                  difference. Change nothing.
#
# On Linux (the infra profile), only the core brew lines are printed, without the formulas in
# MACOS_ONLY, and with the Linux-only dependencies in LINUX_DEPS.

# comm needs the same sort order as sort.
export LC_ALL=C

dotfiles="${NANOBREW_DOTFILES:-$HOME/dotfiles}"
profile="$(cat "$dotfiles/.work/profile" 2>/dev/null || echo desktop)"
skip_file="$dotfiles/.work/nanobrew-skip"

# Formulas to skip on Linux:
#   mole              has no Linux build
#   pi-coding-agent   agents do not run on the Linux server (infra profile)
#   stow              the bottle does not find its Perl modules after relocation; apt installs stow
MACOS_ONLY=("mole" "pi-coding-agent" "stow")
# Linux-only dependencies of .Nanobrewfile formulas. Nanobrew installs the dependencies that
# Homebrew lists for macOS only, so it skips these:
#   alsa-lib, libxcb  ffmpeg
LINUX_DEPS=("alsa-lib" "libxcb")

usage() {
	echo "usage: $(basename "$0") [--skips NAME | --check]" >&2
	exit 2
}

skip_names() {
	[[ -f "$skip_file" ]] || return 0
	sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$skip_file" | grep -v '^$' || true
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
skip_names > "$tmp/skip"

# Print the lines of the lists for this machine, before the skip filter.
listed_lines() {
	if [[ "$(uname -s)" == "Linux" ]]; then
		awk -F'"' -v drop="${MACOS_ONLY[*]}" '
			BEGIN { n = split(drop, d, " "); for (i = 1; i <= n; i++) macos[d[i]] = 1 }
			/^brew "/ { short = $2; sub(/.*\//, "", short); if (!(short in macos)) print }
		' "$dotfiles/.Nanobrewfile"
		printf 'brew "%s"\n' "${LINUX_DEPS[@]}"
		return
	fi
	local files=("$dotfiles/.Nanobrewfile")
	[[ "$profile" == "desktop" || "$profile" == "work" ]] && files+=("$dotfiles/.Nanobrewfile.desktop")
	[[ -f "$dotfiles/.work/Nanobrewfile" ]] && files+=("$dotfiles/.work/Nanobrewfile")
	# The anomaly-spaceman cask requires Apple silicon and macOS 14 or later.
	local supports_spaceman=false
	if [[ "$(uname -m)" == "arm64" && "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ]]; then
		supports_spaceman=true
	fi
	awk -v spaceman="$supports_spaceman" '
		/^(brew|cask|mas) "/ && ($0 != "cask \"anomaly-spaceman\"" || spaceman == "true")
	' "${files[@]}"
}

# Keep a line when the skip file names neither its full name nor its short name.
wanted_lines() {
	listed_lines | awk -F'"' -v skipfile="$tmp/skip" '
		FILENAME == skipfile { skipped[$0] = 1; next }
		{ full = $2; short = full; sub(/.*\//, "", short); if (!(full in skipped) && !(short in skipped)) print }
	' "$tmp/skip" -
}

case "${1:-}" in
	"")
		[[ $# -eq 0 ]] || usage
		wanted_lines
		;;
	--skips)
		[[ $# -eq 2 ]] || usage
		grep -qxF -- "$2" "$tmp/skip"
		;;
	--check)
		[[ $# -eq 1 ]] || usage
		# Each name file holds "kind name" lines, where kind is brew or cask and name is the short name
		# (without a tap prefix such as saffsanity/sill/).
		wanted_lines | awk -F'"' '/^(brew|cask) "/ { n = $2; sub(/.*\//, "", n); print substr($1, 1, 4) " " n }' |
			sort -u > "$tmp/wanted"
		nb list --json 2>/dev/null |
			jq -r '.packages[] | (if .kind == "cask" then "cask" else "brew" end) + " " + (.name | sub(".*/"; ""))' |
			sort -u > "$tmp/installed"
		# A leaf is a formula that no other formula needs, so you installed it, or its parent is gone.
		{
			nb leaves 2>/dev/null | awk 'NF { n = $1; sub(/.*\//, "", n); print "brew " n }'
			grep '^cask ' "$tmp/installed"
		} | sort -u > "$tmp/chosen"
		awk '{ print "brew " $0; print "cask " $0 }' "$tmp/skip" | sort -u > "$tmp/skipped"

		missing="$(comm -23 "$tmp/wanted" "$tmp/installed")"
		unlisted="$(comm -23 "$tmp/chosen" "$tmp/wanted" | comm -23 - "$tmp/skipped")"
		skipped_here="$(comm -12 "$tmp/chosen" "$tmp/skipped")"
		drift=false
		if [[ -n "$missing" ]]; then
			drift=true
			echo "Listed for this machine, but not installed (install it, or add it to .work/nanobrew-skip):"
			printf '  %s\n' "${missing//$'\n'/$'\n  '}"
		fi
		if [[ -n "$unlisted" ]]; then
			drift=true
			echo "Installed, but in no list (add it to a list, or remove it with nb remove):"
			printf '  %s\n' "${unlisted//$'\n'/$'\n  '}"
		fi
		if [[ -n "$skipped_here" ]]; then
			drift=true
			echo "Installed, but .work/nanobrew-skip skips it:"
			printf '  %s\n' "${skipped_here//$'\n'/$'\n  '}"
		fi
		$drift && exit 1
		echo "✅ The package lists match the packages that nanobrew installed here"
		;;
	*) usage ;;
esac
