#!/bin/bash

# Shared helper functions for the kanata launcher commands in tinycast/commands

# Resolve the kanata binary by absolute path. A launcher (Tinycast, without
# "Load shell environment") runs scripts with a minimal PATH
# (/usr/bin:/bin:/usr/sbin:/sbin) that does not include
# ~/.local/bin or other shell-rc PATH additions, so `command -v kanata`
# can fail here even though it works fine from an interactive shell.
resolve_kanata_bin() {
  local candidates=(
    "$HOME/.local/bin/kanata"
    "/opt/homebrew/bin/kanata"
    "/usr/local/bin/kanata"
  )
  local candidate
  for candidate in "${candidates[@]}"; do
    if [[ -x "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done

  command -v kanata 2>/dev/null
}

KANATA_BIN="$(resolve_kanata_bin)"

# Map device name to config file
# Returns config name (without .kbd extension) for a given device name
get_config_for_device() {
  local device="$1"
  case "$device" in
    "Apple Internal Keyboard"|"Magic Keyboard")
      echo "macbook"
      ;;
    "Corne-ish Zen")
      echo "zen"
      ;;
    "Agar Mini BLE (USB)")
      echo "agar"
      ;;
    "Advantage2 Keyboard")
      echo "advantage"
      ;;
    *)
      echo ""
      ;;
  esac
}

# Get list of available devices from kanata --list
# Outputs device names to stdout, one per line
get_available_devices() {
  local kanata_output

  if [[ -z "$KANATA_BIN" ]]; then
    echo "❌ Could not find kanata binary" >&2
    return 1
  fi

  if ! kanata_output=$("$KANATA_BIN" --list 2>/dev/null); then
    echo "❌ Could not run '$KANATA_BIN --list'" >&2
    return 1
  fi

  local available_devices=()
  local device

  # Check each device in our mapping - if it appears in the output, it's available
  # Explicitly list devices to avoid potential issues with associative array key expansion
  local devices=(
    "Apple Internal Keyboard"
    "Magic Keyboard"
    "Corne-ish Zen"
    "Agar Mini BLE (USB)"
    "Advantage2 Keyboard"
  )

  for device in "${devices[@]}"; do
    # Check if device name appears in kanata output (use -q for quiet, -F for fixed string)
    if echo "$kanata_output" | grep -qF "$device"; then
      available_devices+=("$device")
    fi
  done

  if [ ${#available_devices[@]} -eq 0 ]; then
    echo "❌ No keyboard devices detected" >&2
    return 1
  fi

  printf '%s\n' "${available_devices[@]}"
  return 0
}

# Get config names for currently available devices
# Outputs config names to stdout, one per line
get_configs_for_available_devices() {
  local device
  local configs=()

  # Read devices line by line to preserve device names with spaces
  while IFS= read -r device; do
    # Trim any whitespace
    device=$(echo "$device" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    [[ -z "$device" ]] && continue

    # Look up config using mapping function
    local config_name
    config_name=$(get_config_for_device "$device")

    # Add config if found and not already in list
    if [[ -n "$config_name" ]] && [[ ! " ${configs[*]} " =~ " ${config_name} " ]]; then
      configs+=("$config_name")
    fi
  done < <(get_available_devices)

  if [ ${#configs[@]} -eq 0 ]; then
    echo "⚠️  No matching kanata configs found for detected devices" >&2
    return 1
  fi

  printf '%s\n' "${configs[@]}"
  return 0
}

# Get all kanata plist paths (regardless of device connection)
# Outputs plist paths to stdout, one per line
get_all_kanata_plists() {
  local plists=()
  local plist
  for plist in /Library/LaunchDaemons/com.kanata.*.plist; do
    [[ -f "$plist" ]] && plists+=("$plist")
  done
  printf '%s\n' "${plists[@]}"
}

# Get service labels for kanata daemons that are currently loaded/running
# Requires CLI_PASSWORD to be set (e.g. via get_keychain_password)
# Outputs service labels to stdout, one per line (e.g. com.kanata.macbook)
get_running_kanata_services() {
  echo "$CLI_PASSWORD" | sudo -S -k launchctl list 2>/dev/null | grep kanata | awk '{print $3}'
}

# Get plist paths for currently available devices
# Outputs plist paths to stdout, one per line
get_plists_for_available_devices() {
  local configs
  if ! configs=($(get_configs_for_available_devices)); then
    return 1
  fi

  local plists=()
  local config
  for config in "${configs[@]}"; do
    local plist="/Library/LaunchDaemons/com.kanata.${config}.plist"
    if [ -f "$plist" ]; then
      plists+=("$plist")
    fi
  done

  if [ ${#plists[@]} -eq 0 ]; then
    echo "❌ No kanata daemons found for detected devices" >&2
    return 1
  fi

  printf '%s\n' "${plists[@]}"
  return 0
}

# Get password from keychain
# Sets CLI_PASSWORD variable on success, returns non-zero on failure
get_keychain_password() {
  local pw_name="${1:-kanata}"
  local pw_account
  pw_account=$(id -un)

  if ! CLI_PASSWORD=$(security find-generic-password -w -s "$pw_name" -a "$pw_account" 2>/dev/null); then
    echo "❌ Could not get password (error $?)" >&2
    return 1
  fi

  return 0
}

# Verify bootstrapped kanata service(s) stay running past kanata's 2s startup sleep
# and can reach the Karabiner VirtualHIDDevice daemon.
verify_kanata_services() {
  local labels=("$@")
  [[ ${#labels[@]} -eq 0 ]] && return 0

  sleep 3

  local label config log_file err_file failed=0
  for label in "${labels[@]}"; do
    config="${label#com.kanata.}"
    log_file="/var/log/kanata-${config}.log"
    err_file="/var/log/kanata-${config}.err"

    if ! launchctl print "system/${label}" 2>/dev/null | grep -q "state = running"; then
      echo "⚠️  ${label} exited immediately — check Kanata Error Log (${err_file})"
      failed=1
      continue
    fi

    if [[ -f "${log_file}" ]] && tail -n 3 "${log_file}" | grep -qE "connect_failed|output backend unavailable|Input devices released"; then
      echo "⚠️  ${label} cannot reach Karabiner VHID daemon — run ~/dotfiles/scripts/kanata.sh"
      failed=1
    fi
  done

  return $failed
}
