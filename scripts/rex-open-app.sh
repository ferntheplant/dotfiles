#!/bin/bash
set -euo pipefail

# Build ~/Applications/RexOpen.app, the macOS app that claims the rex-open:// link scheme. When you
# click a rex-open:// link in Rex, macOS starts the app, and the app runs ~/.local/bin/rex-open
# (scripts/rex-open) with the link. See "Rex links" in ~/dotfiles/README.md.
#
# Only this scheme is bound. The app declares no file types, so Finder, other terminals, and plain
# file:// links keep their own apps. Safe to run again: it rebuilds the app.
# install.sh runs this on the desktop and work profiles, on macOS.

[[ "$(uname -s)" == Darwin ]] || exit 0

dest="$HOME/Applications/RexOpen.app"
bundle_id=local.dotfiles.RexOpen
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

mkdir -p "$HOME/Applications"
rm -rf "$dest"

osacompile -o "$dest" <<'APPLESCRIPT'
-- RexOpen: LaunchServices passes a clicked rex-open:// link here, and this hands it to rex-open.
property rexOpen : (POSIX path of (path to home folder)) & ".local/bin/rex-open"

on open location theURL
	-- A missing script must say so, not fail silently on every click.
	try
		do shell script "test -x " & quoted form of rexOpen
	on error
		display notification "rex-open not found at " & rexOpen & ". Run scripts/install.sh from the dotfiles." with title "rex-open"
		return
	end try
	-- rex-open reports its own failures (a notification and a log), so its exit status is dropped.
	do shell script quoted form of rexOpen & " " & quoted form of theURL & " || true"
end open location

on run
	display notification "Click a rex-open:// link in Rex to open its file in a new tab." with title "rex-open"
end run
APPLESCRIPT

plist="$dest/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$bundle_id" "$plist"
plutil -replace CFBundleName -string RexOpen "$plist"
# Background only: no Dock icon flashing on every click
plutil -replace LSUIElement -bool true "$plist"
plutil -replace CFBundleURLTypes -json '[{"CFBundleURLName": "rex-open file link", "CFBundleURLSchemes": ["rex-open"]}]' "$plist"
# osacompile can declare every file type for an applet. Bind none: only the scheme is wanted.
plutil -remove CFBundleDocumentTypes "$plist" 2>/dev/null || true
plutil -lint -s "$plist"

codesign --force --sign - "$dest" 2>/dev/null || true
"$lsregister" -f "$dest"
echo "✅ Built $dest for rex-open:// links"
