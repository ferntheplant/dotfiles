#!/bin/bash
set -euo pipefail

# Restart the Rex server on another Mac over ssh, and optionally update Rex.app there first.
#   rex-restart.sh [--update] [--yes] SSH_HOST
#
# Rex.app starts the server with flags from its settings, then turns Tailscale on with the
# stored node name. A plain "rex server start" does neither, so the tailnet loses the host.
# This script quits Rex.app, stops the server, and opens Rex.app again, so the app starts the
# server. With --update, it first installs the newest Rex.app build from the app's own update
# feed. It checks that the new app has the same code-signing team as the installed app.
#
# The restart ends every program in the server's sessions. Rex restores the sessions with new
# shells. Run the script from a different machine: ssh keeps it alive while the server stops.

usage() {
	echo "usage: $(basename "$0") [--update] [--yes] SSH_HOST" >&2
	exit 2
}

update=false
yes=false
host=""
while [ $# -gt 0 ]; do
	case "$1" in
	--update) update=true ;;
	-y | --yes) yes=true ;;
	-h | --help) usage ;;
	-*) usage ;;
	*)
		[ -z "$host" ] || usage
		host="$1"
		;;
	esac
	shift
done
[ -n "$host" ] || usage

# The part that runs on the remote Mac. Its first argument is "status" or "restart".
remote_script() {
	cat <<'REMOTE'
set -euo pipefail
mode="$1"
update="${2:-false}"

APP=/Applications/Rex.app
APP_ID=com.superlogical.rex
VERSIONS="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions"

rex() { "$VERSIONS/Current/Rex Server.app/Contents/MacOS/rex" --autostart=false "$@"; }
# This machine's Tailscale machine name, like scripts/tailnet-name.sh. The ssh PATH is short, so add
# /opt/homebrew/bin and mise shims for jq/tailscale. Without Tailscale, use the local host name.
PATH="/opt/homebrew/bin:$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"
machine_name() {
	local cli name
	for cli in tailscale /Applications/Tailscale.app/Contents/MacOS/Tailscale; do
		command -v "$cli" >/dev/null 2>&1 || continue
		name="$("$cli" status --json 2>/dev/null | jq -r '.Self.DNSName // empty | split(".")[0]' 2>/dev/null)"
		[ -n "$name" ] && { echo "$name"; return; }
	done
	hostname -s | tr '[:upper:]' '[:lower:]'
}
log() { echo "[$(machine_name)] $*" >&2; }
# Print one line of "rex server status", or nothing while no server runs.
field() { { rex server status 2>/dev/null || true; } | sed -n "s/^$1: //p" | head -1; }
tailnet_name() { field tailscale | sed -n 's/^running · //p'; }

[ "$(uname)" = Darwin ] || { log "this script supports only macOS hosts"; exit 1; }
[ -d "$APP" ] || { log "$APP is not installed"; exit 1; }

if [ "$mode" = status ]; then
	echo "local_name=$(machine_name)"
	echo "app_build=$(defaults read "$APP/Contents/Info.plist" CFBundleVersion)"
	echo "server_pid=$(field pid)"
	echo "server_version=$(field version)"
	echo "sessions=$(field sessions)"
	echo "tailscale=$(field tailscale)"
	exit 0
fi

# Rex.app opens windows only in a logged-in desktop session.
launchctl print "gui/$(id -u)" >/dev/null 2>&1 || {
	log "no one is logged in to the desktop, so Rex.app cannot start"
	exit 1
}

tmp="$(mktemp -d)"
cleanup() {
	[ -d "$tmp/mnt" ] && hdiutil detach -quiet "$tmp/mnt" 2>/dev/null || true
	rm -rf "$tmp"
}
trap cleanup EXIT

team_of() { codesign -dv "$1" 2>&1 | sed -n 's/^TeamIdentifier=//p'; }

# Download and check the new app before anything stops, so a failed download changes nothing.
new_app=""
if [ "$update" = true ]; then
	installed="$(defaults read "$APP/Contents/Info.plist" CFBundleVersion)"
	feed="$(defaults read "$APP/Contents/Info.plist" SUFeedURL)"
	curl -fsSL -o "$tmp/appcast.xml" "$feed"
	count="$(xmllint --xpath "count(//*[local-name()='item'])" "$tmp/appcast.xml")"
	latest=0
	url=""
	for i in $(seq 1 "$count"); do
		item="//*[local-name()='item'][$i]"
		v="$(xmllint --xpath "string($item/*[local-name()='version'])" "$tmp/appcast.xml")"
		if [[ "$v" =~ ^[0-9]+$ ]] && [ "$v" -gt "$latest" ]; then
			latest="$v"
			url="$(xmllint --xpath "string($item/*[local-name()='enclosure']/@url)" "$tmp/appcast.xml")"
		fi
	done
	if [ -z "$url" ]; then
		log "the update feed $feed lists no builds"
		exit 1
	elif [ "$latest" -le "$installed" ]; then
		log "Rex.app build $installed is current (the feed's newest build is $latest)"
	else
		log "downloading Rex.app build $latest (installed: $installed)"
		curl -fsSL -o "$tmp/Rex.dmg" "$url"
		mkdir "$tmp/mnt"
		hdiutil attach -quiet -nobrowse -readonly -mountpoint "$tmp/mnt" "$tmp/Rex.dmg"
		new_app="$tmp/mnt/Rex.app"
		codesign --verify --deep --strict "$new_app" || { log "the downloaded app has a bad signature"; exit 1; }
		team="$(team_of "$APP")"
		if [ -z "$team" ] || [ "$(team_of "$new_app")" != "$team" ]; then
			log "the downloaded app is not signed by team $team"
			exit 1
		fi
		got="$(defaults read "$new_app/Contents/Info.plist" CFBundleVersion)"
		[ "$got" = "$latest" ] || { log "the download holds build $got, not $latest"; exit 1; }
	fi
fi

old_pid="$(field pid)"
old_name="$(tailnet_name)"
want_name="$(defaults read "$APP_ID" rex.server.tailnet-hostname 2>/dev/null || true)"
want_name="${want_name:-${old_name%%.*}}"

# Quit the app first. While the app runs, it starts a stopped server again at once.
if pgrep -x Rex >/dev/null; then
	log "quitting Rex.app"
	osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
	for _ in $(seq 1 15); do pgrep -x Rex >/dev/null || break; sleep 1; done
	if pgrep -x Rex >/dev/null; then
		pkill -TERM -x Rex || true
		sleep 2
	fi
	! pgrep -x Rex >/dev/null || { log "Rex.app did not quit"; exit 1; }
fi

if [ -n "$new_app" ]; then
	log "installing Rex.app build $latest"
	mv "$APP" "$tmp/Rex.old.app"
	if ! ditto "$new_app" "$APP"; then
		rm -rf "$APP"
		mv "$tmp/Rex.old.app" "$APP"
		log "the install failed, so the old Rex.app is back in place"
		exit 1
	fi
fi

if [ -n "$old_pid" ]; then
	log "stopping the Rex server (pid $old_pid)"
	rex server stop >/dev/null
fi

# The app installs its bundled server version, then starts the server and turns Tailscale on.
log "opening Rex.app"
open -g "$APP"

new_pid=""
for _ in $(seq 1 30); do
	new_pid="$(field pid)"
	[ -n "$new_pid" ] && [ "$new_pid" != "$old_pid" ] && break
	new_pid=""
	sleep 1
done
if [ -z "$new_pid" ]; then
	log "Rex.app did not start the server, so the CLI starts it"
	"$VERSIONS/Current/Rex Server.app/Contents/MacOS/rex" server start >/dev/null
fi

name=""
for _ in $(seq 1 30); do
	name="$(tailnet_name)"
	[ -n "$name" ] && break
	sleep 1
done
if [ -z "$name" ] && [ -n "$want_name" ]; then
	log "Tailscale is not on, so the CLI turns it on as $want_name"
	rex server tailscale on --hostname "$want_name" >/dev/null
	for _ in $(seq 1 30); do
		name="$(tailnet_name)"
		[ -n "$name" ] && break
		sleep 1
	done
fi

echo "server_pid=$(field pid)"
echo "server_version=$(field version)"
echo "app_build=$(defaults read "$APP/Contents/Info.plist" CFBundleVersion)"
echo "tailscale=$(field tailscale)"
echo "want_name=$want_name"
REMOTE
}

run_remote() {
	# shellcheck disable=SC2029 # The arguments must expand here, on the local machine.
	ssh -o BatchMode=yes "$host" "bash -s -- $*" < <(remote_script)
}

value() { sed -n "s/^$1=//p" <<<"$2" | head -1; }

status="$(run_remote status)"
if [ "$(value local_name "$status")" = "$("$(dirname "$0")/tailnet-name.sh")" ]; then
	echo "$host is this machine. Run the script from another machine." >&2
	exit 1
fi

echo "$host: Rex.app build $(value app_build "$status"), server $(value server_version "$status")"
echo "  sessions: $(value sessions "$status"), tailscale: $(value tailscale "$status")"

if [ "$yes" = false ]; then
	if [ ! -t 0 ]; then
		echo "Pass --yes to restart without a terminal to confirm on." >&2
		exit 1
	fi
	read -r -p "The restart ends every program in these sessions. Continue? [y/N] " answer
	[[ "$answer" =~ ^[Yy] ]] || exit 1
fi

result="$(run_remote restart "$update")"
version="$(value server_version "$result")"
tailscale="$(value tailscale "$result")"
want="$(value want_name "$result")"
echo "$host: Rex.app build $(value app_build "$result"), server $version"
echo "  tailscale: ${tailscale:-not running}"

dns="$(sed -n 's/^running · //p' <<<"$tailscale")"
if [ -z "$dns" ]; then
	echo "The server has no tailnet node, so other machines cannot reach it." >&2
	exit 1
fi
if [ -n "$want" ] && [ "${dns%%.*}" != "$want" ]; then
	echo "warning: the node is $dns, not $want. Run 'rex server tailscale rename $want' on $host." >&2
fi

# The tailnet name can take a few seconds to resolve here.
for _ in $(seq 1 30); do
	if rex -S "https://$dns" --timeout 5s whoami >/dev/null 2>&1; then
		echo "This machine reaches the server at https://$dns."
		exit 0
	fi
	sleep 2
done
echo "This machine cannot reach https://$dns. See 'rex server logs' on $host." >&2
exit 1
