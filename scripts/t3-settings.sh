#!/bin/bash
set -euo pipefail
umask 077

# Sync the T3 Code environment settings with ~/dotfiles/t3/settings.base.json.
#   t3-settings.sh [import]   publish the themes in ~/dotfiles/t3/themes, then merge the base file
#                             into this machine's settings.json; base keys win, except a key that
#                             changed here since the last sync
#   t3-settings.sh export     write this machine's settings.json back to the base file
#
# settings.json belongs to the T3 server (the environment), not to the client. A client that connects
# to a remote environment, such as the desktop app on personal-macbook connected to `t3 serve` on
# lil-homie, reads and writes the settings of lil-homie. Thus import runs on every machine, so each
# environment has the same settings, and export must run on the machine whose environment you
# changed in the UI. Client-only settings (appearance, speech) stay in the app's browser storage.
#
# The server writes the file atomically and keeps only the keys that differ from the defaults, so the
# file is not a link. The server watches the file and reloads it, so no restart is necessary.
# Keys in the gitignored ~/dotfiles/.work/t3-settings.json are machine-only: import applies them over
# the base file, and export saves their current values there instead.
#
# Import and export save the base file as they applied it in settings.dotfiles-synced.json, next to
# settings.json. Import compares each base key with that copy. When the live value differs from both
# the copy and the base file, you changed the key in the UI after the last sync, and the base file
# does not have the change yet. Import then keeps the live value and names the key. Run export to
# keep the change, or delete the key from settings.json to take the base value.

T3_HOME="${T3CODE_HOME:-$HOME/.t3}"
TARGET="${T3_SETTINGS_TARGET:-$T3_HOME/userdata/settings.json}"
BASE="${T3_SETTINGS_FILE:-$HOME/dotfiles/t3/settings.base.json}"
LOCAL="${T3_LOCAL_SETTINGS_FILE:-$HOME/dotfiles/.work/t3-settings.json}"
THEMES="${T3_THEMES_DIR:-$HOME/dotfiles/t3/themes}"
SYNCED="$(dirname "$TARGET")/settings.dotfiles-synced.json"
# Keys that record server state, not a preference: export leaves them out of the base file.
# The project overrides use the project IDs of one environment, so they mean nothing on another one.
# A migration marker must stay with its environment, so that each environment runs the migration.
STATE='["projectSettingsFolded", "projectScriptOverrides", "projectSettingsOverrides",
  "providerDisplayNamesMigrated", "githubStarPromptDismissed"]'

mode="${1:-import}"
case "$mode" in
  import | export) ;;
  *)
    echo "usage: $(basename "$0") [import|export]" >&2
    exit 2
    ;;
esac

read_json() {
  if [[ -f "$1" ]]; then jq . "$1"; else echo '{}'; fi
}

# T3 keeps removed providers in its writable settings unless the importer removes them.
without_retired_provider() {
  jq '
    (["opencode"] + [(.providerInstances // {}) | to_entries[] | select(.value.driver == "opencode") | .key]) as $retired
    | def active($id): $retired | index($id) == null;
    if has("providerInstances") then .providerInstances |= with_entries(select(active(.key))) else . end
    | if has("providerModelPreferences") then .providerModelPreferences |= with_entries(select(active(.key))) else . end
    | if has("favorites") then .favorites |= map(select(active(.provider))) else . end
    | if active(.defaultModelSelection.instanceId) then . else del(.defaultModelSelection) end
    | if active(.textGenerationModelSelection.instanceId) then . else del(.textGenerationModelSelection) end
  '
}

# Replace the file in one step, so that the server's file watcher never reads a partial file.
write_atomically() {
  local path="$1" content="$2" mode="$3" tmp
  mkdir -p "$(dirname "$path")"
  tmp="$(mktemp "$path.XXXXXX")"
  printf '%s\n' "$content" > "$tmp"
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$path"
}

# Copy each theme file into the themes folder of the environment. The server watches the folder,
# so each client can choose the theme at once. The file name is the theme ID: rose-pine.json is
# "rose-pine", which the defaultTheme key in the base file can name.
publish_themes() {
  local src dest
  for src in "$THEMES"/*.json; do
    [[ -f "$src" ]] || continue
    dest="$T3_HOME/userdata/themes/$(basename "$src")"
    if cmp -s "$src" "$dest"; then
      echo "✅ $dest is current"
    else
      write_atomically "$dest" "$(cat "$src")" 644
      echo "✅ Published $dest"
    fi
  done
}

if [[ "$mode" == "import" ]]; then
  if [[ ! -d "$T3_HOME" ]]; then
    echo "⏭️  $T3_HOME does not exist: T3 Code is not set up on this machine, skipped"
    exit 0
  fi
  publish_themes
  original="$(read_json "$TARGET")"
  current="$(without_retired_provider <<<"$original")"
  base="$(without_retired_provider < "$BASE")"
  synced="$(read_json "$SYNCED" | without_retired_provider)"
  # The base keys that changed here since the last sync. The first import has no copy, so base wins.
  kept="$(jq -n -c --argjson cur "$current" --argjson base "$base" --argjson synced "$synced" '
    [$base | keys[] as $k | select(($synced | has($k)) and $cur[$k] != $synced[$k] and $cur[$k] != $base[$k]) | $k]')"
  merged="$(jq -n --argjson cur "$current" --argjson base "$base" --argjson kept "$kept" \
    --argjson local "$(read_json "$LOCAL" | without_retired_provider)" '$cur * ($base | delpaths([$kept[] | [.]])) * $local')"
  # A kept key keeps its old copy, so the next import still sees the change.
  write_atomically "$SYNCED" "$(jq -n --argjson base "$base" --argjson synced "$synced" --argjson kept "$kept" '
    reduce $kept[] as $k ($base; .[$k] = $synced[$k])')" 600
  if [[ "$kept" != "[]" ]]; then
    echo "⚠️  Kept the live value of these keys, which changed here after the last sync: $kept"
    echo "   Run \`$(basename "$0") export\` to save them in the base file."
  fi
  if [[ "$merged" == "$original" ]]; then
    echo "✅ $TARGET already has the base settings"
    exit 0
  fi
  if [[ -f "$TARGET" ]]; then
    backup="$TARGET.$(date +%Y%m%d%H%M%S).bak"
    cp "$TARGET" "$backup"
    echo "Backed up $TARGET to $backup"
  fi
  write_atomically "$TARGET" "$merged" 600
  echo "✅ Wrote $TARGET"
  exit 0
fi

if [[ ! -f "$TARGET" ]]; then
  echo "❌ $TARGET does not exist. Run export on the machine that runs the T3 server you use." >&2
  exit 1
fi
current="$(jq --argjson state "$STATE" 'reduce $state[] as $k (.; del(.[$k]))' "$TARGET" | without_retired_provider)"
shared="$(read_json "$BASE")"
local_settings="$(read_json "$LOCAL" | without_retired_provider)"
# A machine-only key keeps the base value (or no value) in the shared file.
shared="$(jq -n --argjson cur "$current" --argjson shared "$shared" --argjson local "$local_settings" '
  reduce ($local | keys[]) as $k ($cur;
    if $shared | has($k) then .[$k] = $shared[$k] else del(.[$k]) end)')"
write_atomically "$BASE" "$shared" 644
write_atomically "$SYNCED" "$shared" 600
echo "✅ Exported $TARGET to $BASE"
if [[ "$local_settings" != "{}" ]]; then
  local_settings="$(jq -n --argjson cur "$current" --argjson local "$local_settings" '
    $local | with_entries(.key as $k | if $cur | has($k) then .value = $cur[$k] else . end)')"
  write_atomically "$LOCAL" "$local_settings" 600
  echo "✅ Exported the machine-only settings to $LOCAL"
fi
