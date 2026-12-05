#!/bin/bash
# Antigravity CLI status line: one line, with its items spread evenly across the terminal width.
# Mirrors claude/.claude/statusline-command.sh:
#   the model and its effort level
#   the working directory and the git branch, as "<path> (<branch>)"
#   the context window usage (% and tokens)
#   the quota left, with the time until each bucket resets
# When the items do not fit, they get shorter in steps (see "Layout").

input=$(cat)
# ${#var} counts characters, not bytes, only in a UTF-8 locale
export LC_ALL=en_US.UTF-8

RESET=$'\033[0m'
BLUE=$'\033[34m'
GREEN=$'\033[32m'
CYAN=$'\033[36m'
YELLOW=$'\033[33m'
MAGENTA=$'\033[35m'
RED=$'\033[31m'

field() { jq -r "$1 // empty" <<<"$input"; }

# --- Model, effort level, working directory, and git branch ---
model=$(field '.model.display_name')
[ -n "$model" ] || model=$(field '.model.id')
effort=$(field '.model.effort')
# Display names often include "(High)" already; avoid repeating the effort level
if [ -n "$effort" ] && [ -n "$model" ]; then
  model_lower=$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]')
  effort_lower=$(printf '%s' "$effort" | tr '[:upper:]' '[:lower:]')
  [[ "$model_lower" == *"($effort_lower)"* ]] && effort=""
fi

cwd=$(field '.workspace.current_dir')
[ -n "$cwd" ] || cwd=$(field '.cwd')
branch=""
if [ -n "$cwd" ]; then
  branch=$(git -C "$cwd" --no-optional-locks branch --show-current 2>/dev/null)
  # A detached HEAD has no branch name: show the short commit
  [ -n "$branch" ] || branch=$(git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
fi

# --- Context window usage ---
used_tokens=$(field '.context_window.total_input_tokens')
window_size=$(field '.context_window.context_window_size')
used_pct=$(field '.context_window.used_percentage')
# Antigravity reports 0 when the window size is unknown
[ "$window_size" = "0" ] && window_size=""

fmt_tokens() {
  awk -v n="$1" 'BEGIN {
    if (n >= 1000000) printf "%.1fM", n/1000000
    else if (n >= 1000) printf "%.0fk", n/1000
    else printf "%d", n
  }'
}

# --- Quota left ---
fmt_duration() {
  local secs="${1%.*}"
  if [ "$secs" -le 0 ]; then
    printf "now"
  elif [ "$secs" -ge 86400 ]; then
    printf "%dd%dh" "$((secs / 86400))" "$(((secs % 86400) / 3600))"
  elif [ "$secs" -ge 3600 ]; then
    printf "%dh%dm" "$((secs / 3600))" "$(((secs % 3600) / 60))"
  else
    printf "%dm" "$((secs / 60))"
  fi
}

model_family=""
model_lc=$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]')
case "$model_lc" in
  *gemini*) model_family="gemini" ;;
  *claude*|*gpt*|*opus*|*sonnet*|*haiku*) model_family="claude|gpt" ;;
esac

quota_labels=()
quota_pcts=()
quota_resets=()
quota_colors=()
while IFS=$'\t' read -r q_key q_frac q_secs; do
  [ -n "$q_key" ] || continue
  pct=$(awk -v f="$q_frac" 'BEGIN { printf "%.0f", f * 100 }')
  reset=""
  if [ -n "$q_secs" ]; then
    q_secs_int="${q_secs%.*}"
    # Unused buckets report epoch 0 / <=0 reset_in_seconds at 100%; skip the bogus countdown
    if [ "$q_secs_int" -gt 0 ] || [ "$pct" -lt 100 ]; then
      reset=$(fmt_duration "$q_secs")
    fi
  fi
  q_key_lc=$(printf '%s' "$q_key" | tr '[:upper:]' '[:lower:]')
  case "$q_key_lc" in
    *5h*|*five*hour*|*session*|*hour*) label="S"; color="$YELLOW" ;;
    *week*|*7d*) label="W"; color="$MAGENTA" ;;
    *day*|*24h*|*daily*) label="D"; color="$YELLOW" ;;
    *) label="$q_key"; color="$MAGENTA" ;;
  esac
  [ "$pct" -le 20 ] && color="$RED"
  quota_labels+=("$label")
  quota_pcts+=("$pct")
  quota_resets+=("$reset")
  quota_colors+=("$color")
done < <(jq -r --arg fam "$model_family" '
  (.quota // {})
  | to_entries
  | map(select((.value.disabled // false) == false and .value.remaining_fraction != null))
  | (if $fam != "" then
       (map(select(.key | ascii_downcase | test($fam))) as $matched
        | if ($matched | length) > 0 then $matched else . end)
     else . end)
  | sort_by(.value.reset_in_seconds // 999999999, .key)
  | .[]
  | [.key, (.value.remaining_fraction | tostring), ((.value.reset_in_seconds // "") | tostring)]
  | @tsv
' <<<"$input" 2>/dev/null)

# --- Layout ---
# Level 0 is the full text. Level 1 shows only the context %, without the tokens. Level 2 also drops
# the countdowns. Level 3 also drops the effort level. Level 4 also shortens each folder of the path
# to its first letter, except the last two (~/d/.c/worktrees/fix-login). The first level that fits
# wins; when no level fits, level 4 goes out with one space between items.
items_at_level() {
  local level="$1" str path i
  items=()
  str="${BLUE}${model:-?}${RESET}"
  [ -n "$effort" ] && [ "$level" -lt 3 ] && str="${str} ${CYAN}(${effort})${RESET}"
  items+=("$str")
  if [ -n "$cwd" ]; then
    path="${cwd/#$HOME/~}"
    [ "$level" -ge 4 ] && path=$(awk -F/ -v OFS=/ '{ for (i = 1; i < NF - 1; i++) if ($i != "~") $i = substr($i, 1, 1 + ($i ~ /^\./)); print }' <<<"$path")
    str="${GREEN}${path}${RESET}"
    [ -n "$branch" ] && str="${str} ${MAGENTA}(${branch})${RESET}"
    items+=("$str")
  fi
  if [ -n "$used_pct" ]; then
    str="${CYAN}Ctx $(printf '%.0f' "$used_pct")%"
    [ "$level" -lt 1 ] && [ -n "$used_tokens" ] && [ -n "$window_size" ] &&
      str="${str} $(fmt_tokens "$used_tokens")/$(fmt_tokens "$window_size")"
    items+=("${str}${RESET}")
  fi
  if [ "${#quota_labels[@]}" -gt 0 ]; then
    str="Left:"
    for i in "${!quota_labels[@]}"; do
      str="${str} ${quota_colors[$i]}${quota_labels[$i]} ${quota_pcts[$i]}%"
      [ "$level" -lt 2 ] && [ -n "${quota_resets[$i]}" ] && str="${str} (${quota_resets[$i]})"
      str="${str}${RESET}"
    done
    items+=("$str")
  fi
}

# The visible width of a string: its length without the color codes
visible_width() {
  local plain="$1"
  while [[ "$plain" =~ $'\033'\[[0-9\;]*m ]]; do plain="${plain/"${BASH_REMATCH[0]}"/}"; done
  echo "${#plain}"
}

term_width=$(field '.terminal_width')
[ -n "$term_width" ] || term_width="${COLUMNS:-80}"
width=$(( term_width - 4 ))
[ "$width" -lt 20 ] && width=20

for level in 0 1 2 3 4; do
  items_at_level "$level"
  total=0
  for item in "${items[@]}"; do total=$((total + $(visible_width "$item"))); done
  gaps=$((${#items[@]} - 1))
  # Each gap is at least 2 spaces, so the items stay apart
  [ $((total + 2 * gaps)) -le "$width" ] && break
done

line="${items[0]}"
if [ "$gaps" -gt 0 ]; then
  free=$((width - total))
  [ "$free" -lt "$gaps" ] && free=$gaps
  for ((i = 1; i <= gaps; i++)); do
    # Spread the free columns evenly: the first (free % gaps) gaps get one more
    pad=$((free / gaps + (i <= free % gaps ? 1 : 0)))
    line="${line}$(printf '%*s' "$pad" '')${items[i]}"
  done
fi
printf '%s\n' "$line"
