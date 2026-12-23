#!/bin/bash
set -euo pipefail

# Write app preferences that declarative `[bootstrap.settings.macos.defaults]` in
# `mise/config.desktop.toml` cannot handle cleanly (Hidden Bar requires Full Disk Access;
# Vorssaint requires quit/relaunch on diff). Safe to run again; invoked by
# `scripts/bootstrap-post.sh` on the desktop profile.

# Hidden Bar (com.dwarvesv.minimalbar). The app is sandboxed, so macOS lets only a program with Full
# Disk Access write its settings. Without that access, `defaults write` fails with "Could not write
# domain". Skip the app then, so the rest of this script still runs.
hiddenbar=com.dwarvesv.minimalbar
if defaults write "$hiddenbar" alwaysHiddenSectionEnabled -bool false 2>/dev/null; then
  defaults write "$hiddenbar" areSeparatorsHidden -bool true
  defaults write "$hiddenbar" isAutoHide -bool false
  defaults write "$hiddenbar" isAutoStart -bool true
  defaults write "$hiddenbar" numberOfSecondForAutoHide -int 5
  defaults write "$hiddenbar" useFullStatusBarOnExpandEnabled -bool true
else
  echo "⏭️  Hidden Bar settings skipped: macOS did not let this terminal write them."
  echo "   Give the terminal Full Disk Access in System Settings > Privacy & Security, then run again."
fi

# Vorssaint (com.vorssaint.utils): Cmd-Shift-4 opens Vorssaint's screenshot tool (area, with the
# capture menu) and Cmd-Shift-3 its full-screen capture, in place of the macOS screenshot keys.
# systemShortcutTakeOverKeys tells Vorssaint to turn off the matching macOS hotkeys while it runs
# and to give them back when it quits. A shortcut is "<modifiers>:<key code>", with the modifiers in
# the order control, option, shift, command (20 is the 3 key, 21 is the 4 key). Vorssaint reads
# these keys only at launch, so the script restarts it when a value changes.
vorssaint=com.vorssaint.utils
# Print the current values of the keys below, one line each
vorssaint_values() {
	local key
	for key in screenshotShortcutEnabled screenshotShortcut screenshotFullScreenShortcutEnabled \
		screenshotFullScreenShortcut systemShortcutTakeOverKeys; do
		defaults read "$vorssaint" "$key" 2>/dev/null | tr -d ' \n(),"' || true
		echo
	done
}
vorssaint_wanted=$'1\nshift+command:21\n1\nshift+command:20\nscreenshotFullScreenShortcutscreenshotShortcut'
if [[ "$(vorssaint_values)" != "$vorssaint_wanted" ]]; then
	vorssaint_running=false
	if pgrep -xq Vorssaint; then
		vorssaint_running=true
		# Quit first, so that Vorssaint does not save its old values over the new ones
		osascript -e "quit app id \"$vorssaint\""
		for _ in {1..20}; do pgrep -xq Vorssaint || break; sleep 0.25; done
	fi
	defaults write "$vorssaint" screenshotShortcutEnabled -bool true
	defaults write "$vorssaint" screenshotShortcut -string "shift+command:21"
	defaults write "$vorssaint" screenshotFullScreenShortcutEnabled -bool true
	defaults write "$vorssaint" screenshotFullScreenShortcut -string "shift+command:20"
	# Vorssaint keeps this list sorted
	defaults write "$vorssaint" systemShortcutTakeOverKeys -array screenshotFullScreenShortcut screenshotShortcut
	if [[ "$vorssaint_running" = true ]]; then
		open -b "$vorssaint"
		echo "🔁 Restarted Vorssaint to apply its screenshot shortcuts"
	fi
fi

echo "✅ Wrote Hidden Bar and Vorssaint defaults."
