#!/usr/bin/env bash
set -euo pipefail

# Install or update Karabiner-DriverKit-VirtualHIDDevice and the kanata LaunchDaemons.
#
#   kanata.sh          install/update driver, LaunchDaemons, and trigger macOS permission prompts
#   kanata.sh --check  read-only drift check (no sudo); exits 1 if anything needs attention

# Pinned Karabiner-DriverKit-VirtualHIDDevice release (protocol 7, required by kanata >= 1.13.0).
KARABINER_VHID_VERSION="8.9.0"
KARABINER_VHID_SHA256="bf2416f20094346fc5400a9b82a595ca857aa51d683ceed386f1c91b47663df8"
KARABINER_VHID_URL="https://github.com/pqrs-org/Karabiner-DriverKit-VirtualHIDDevice/releases/download/v${KARABINER_VHID_VERSION}/Karabiner-DriverKit-VirtualHIDDevice-${KARABINER_VHID_VERSION}.pkg"

KARABINER_VHID_APP="/Library/Application Support/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/Applications/Karabiner-VirtualHIDDevice-Daemon.app"
KARABINER_VHID_MANAGER="/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager"
KARABINER_VHID_SOCKET="/Library/Application Support/org.pqrs/tmp/rootonly/karabiner_virtual_hid_device_service.sock"
KARABINER_PLIST_LABEL="org.pqrs.Karabiner-VirtualHIDDevice-Daemon"
KARABINER_PLIST_PATH="/Library/LaunchDaemons/${KARABINER_PLIST_LABEL}.plist"
LEGACY_KARABINER_PLISTS=(
  "/Library/LaunchDaemons/com.example.karabiner-vhiddaemon.plist"
  "/Library/LaunchDaemons/com.example.karabiner-vhidmanager.plist"
)

# Define config files to install as daemons.
# Add more config files here as needed.
CONFIG_FILES=(
  "macbook.kbd"
  "advantage.kbd"
  "agar.kbd"
)

# Base paths
USER_CONFIG_DIR="${HOME}/.config/kanata"
ROOT_CONFIG_DIR="/etc/kanata"
PLIST_DIR="/Library/LaunchDaemons"
TMPDIR_CLEANUP=""
KARABINER_VHID_PKG=""

cleanup() {
  if [[ -n "${TMPDIR_CLEANUP}" && -d "${TMPDIR_CLEANUP}" ]]; then
    rm -rf "${TMPDIR_CLEANUP}"
  fi
}
trap cleanup EXIT

CHECK_ONLY=false
for arg in "$@"; do
  case "$arg" in
    --check) CHECK_ONLY=true ;;
    -h|--help)
      sed -n '4,7p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "usage: $(basename "$0") [--check]" >&2
      exit 2
      ;;
  esac
done

say() { printf "\n\033[1m==> %s\033[0m\n" "$*"; }

die() {
  echo "ERROR: $*" >&2
  exit 1
}

resolve_kanata_bin() {
  local candidates=(
    "${HOME}/.local/bin/kanata"
    "/opt/homebrew/bin/kanata"
    "/usr/local/bin/kanata"
  )
  local candidate
  for candidate in "${candidates[@]}"; do
    if [[ -x "${candidate}" ]]; then
      echo "${candidate}"
      return 0
    fi
  done
  command -v kanata 2>/dev/null || true
}

installed_vhid_version() {
  local plist="${KARABINER_VHID_APP}/Contents/Info.plist"
  if [[ -f "${plist}" ]]; then
    defaults read "${plist}" CFBundleShortVersionString 2>/dev/null || true
  fi
}

vhid_dext_enabled() {
  local ext_list
  ext_list="$(systemextensionsctl list 2>/dev/null || true)"
  grep -qE 'org\.pqrs\.Karabiner-DriverKit-VirtualHIDDevice.*\[activated enabled\]' <<<"${ext_list}"
}

service_is_running() {
  local label="$1"
  local info
  info="$(launchctl print "system/${label}" 2>/dev/null || true)"
  grep -q "state = running" <<<"${info}"
}

service_is_loaded() {
  local label="$1"
  launchctl print "system/${label}" >/dev/null 2>&1
}

check_drift() {
  local drift=()
  local installed_ver
  installed_ver="$(installed_vhid_version)"
  if [[ "${installed_ver}" != "${KARABINER_VHID_VERSION}" ]]; then
    drift+=("Karabiner-DriverKit-VirtualHIDDevice is ${installed_ver:-not installed} (expected ${KARABINER_VHID_VERSION})")
  fi

  if ! vhid_dext_enabled; then
    drift+=("Karabiner DriverKit system extension is not activated/enabled")
  fi

  if [[ ! -d "/Applications/Karabiner-Elements.app" ]]; then
    local user_vhid_plist="${USER_CONFIG_DIR}/karabiner-vhid-daemon.plist"
    if [[ ! -f "${KARABINER_PLIST_PATH}" ]]; then
      drift+=("Missing ${KARABINER_PLIST_PATH}")
    elif [[ -f "${user_vhid_plist}" ]] && ! cmp -s "${user_vhid_plist}" "${KARABINER_PLIST_PATH}"; then
      drift+=("${KARABINER_PLIST_PATH} differs from ${user_vhid_plist}")
    fi

    if ! service_is_running "${KARABINER_PLIST_LABEL}"; then
      drift+=("${KARABINER_PLIST_LABEL} is not running")
    fi

    local legacy
    for legacy in "${LEGACY_KARABINER_PLISTS[@]}"; do
      if [[ -f "${legacy}" ]]; then
        drift+=("Legacy LaunchDaemon still present: ${legacy}")
      fi
    done
  fi

  local config_file config_name user_config root_config plist_path
  for config_file in "${CONFIG_FILES[@]}"; do
    config_name="${config_file%.kbd}"
    user_config="${USER_CONFIG_DIR}/${config_file}"
    root_config="${ROOT_CONFIG_DIR}/${config_file}"
    plist_path="${PLIST_DIR}/com.kanata.${config_name}.plist"

    [[ -f "${user_config}" ]] || continue
    if [[ ! -f "${root_config}" ]] || ! cmp -s "${user_config}" "${root_config}"; then
      drift+=("${root_config} is out of sync with ${user_config}")
    fi
    if [[ ! -f "${plist_path}" ]]; then
      drift+=("Missing ${plist_path}")
    elif ! grep -qF "<string>${KANATA_BIN}</string>" "${plist_path}"; then
      drift+=("${plist_path} does not point to ${KANATA_BIN}")
    fi
  done

  if ((${#drift[@]} > 0)); then
    echo "Kanata setup drift detected:"
    local item
    for item in "${drift[@]}"; do
      echo "  • ${item}"
    done
    return 1
  fi

  return 0
}

prepare_karabiner_vhid_pkg() {
  local installed_ver
  installed_ver="$(installed_vhid_version)"

  if [[ "${installed_ver}" == "${KARABINER_VHID_VERSION}" ]]; then
    say "Karabiner-DriverKit-VirtualHIDDevice ${KARABINER_VHID_VERSION} already installed"
    return 0
  fi

  say "Downloading Karabiner-DriverKit-VirtualHIDDevice ${KARABINER_VHID_VERSION} (currently: ${installed_ver:-none})..."

  local pkg_path actual_sha256
  TMPDIR_CLEANUP="$(mktemp -d)"
  pkg_path="${TMPDIR_CLEANUP}/Karabiner-DriverKit-VirtualHIDDevice-${KARABINER_VHID_VERSION}.pkg"

  curl -fsSL "${KARABINER_VHID_URL}" -o "${pkg_path}"

  actual_sha256="$(shasum -a 256 "${pkg_path}" | awk '{print $1}')"
  if [[ "${actual_sha256}" != "${KARABINER_VHID_SHA256}" ]]; then
    die "SHA-256 mismatch for ${pkg_path}
Expected: ${KARABINER_VHID_SHA256}
Actual:   ${actual_sha256}"
  fi

  KARABINER_VHID_PKG="${pkg_path}"
}

install_karabiner_vhid() {
  if [[ -z "${KARABINER_VHID_PKG}" ]]; then
    return 0
  fi

  say "Installing Karabiner-DriverKit-VirtualHIDDevice ${KARABINER_VHID_VERSION}..."

  # Stop any running VHID daemon immediately before replacing the package.
  sudo launchctl bootout "system/${KARABINER_PLIST_LABEL}" >/dev/null 2>&1 || true
  local legacy
  for legacy in "${LEGACY_KARABINER_PLISTS[@]}"; do
    sudo launchctl bootout system "${legacy}" >/dev/null 2>&1 || true
  done

  sudo installer -pkg "${KARABINER_VHID_PKG}" -target /

  local installed_ver
  installed_ver="$(installed_vhid_version)"
  if [[ "${installed_ver}" != "${KARABINER_VHID_VERSION}" ]]; then
    die "Expected Karabiner-DriverKit-VirtualHIDDevice ${KARABINER_VHID_VERSION} after install, found ${installed_ver:-none}"
  fi
  echo "✅ Installed Karabiner-DriverKit-VirtualHIDDevice ${installed_ver}"
}

activate_karabiner_vhid() {
  if [[ ! -x "${KARABINER_VHID_MANAGER}" ]]; then
    die "Karabiner-VirtualHIDDevice-Manager not found at: ${KARABINER_VHID_MANAGER}"
  fi

  say "Activating Karabiner DriverKit system extension..."
  sudo "${KARABINER_VHID_MANAGER}" forceActivate

  if vhid_dext_enabled; then
    echo "✅ Karabiner DriverKit system extension is activated and enabled"
  else
    echo "⚠️  Karabiner DriverKit system extension needs approval in:"
    echo "    System Settings → General → Login Items & Extensions → Driver Extensions"
  fi
}

install_karabiner_vhid_daemon() {
  # Clean up legacy com.example.* plists from older manual setups.
  local legacy
  for legacy in "${LEGACY_KARABINER_PLISTS[@]}"; do
    if [[ -f "${legacy}" ]]; then
      say "Removing legacy LaunchDaemon ${legacy}..."
      sudo launchctl bootout system "${legacy}" >/dev/null 2>&1 || true
      sudo rm -f "${legacy}"
    fi
  done

  if [[ -d "/Applications/Karabiner-Elements.app" ]]; then
    say "Karabiner-Elements is installed; skipping standalone VHID daemon plist"
    return 0
  fi

  local user_vhid_plist="${USER_CONFIG_DIR}/karabiner-vhid-daemon.plist"
  if [[ ! -f "${user_vhid_plist}" ]]; then
    die "Karabiner VHID daemon plist not found at: ${user_vhid_plist}"
  fi

  say "Installing and starting ${KARABINER_PLIST_LABEL}..."
  # Remove first and copy without xattrs so a stale com.apple.quarantine xattr
  # never causes launchd to reject the plist with error 155 / bootstrap error 5.
  sudo rm -f "${KARABINER_PLIST_PATH}"
  sudo cp -X "${user_vhid_plist}" "${KARABINER_PLIST_PATH}"
  sudo xattr -d com.apple.quarantine "${KARABINER_PLIST_PATH}" >/dev/null 2>&1 || true
  sudo chown root:wheel "${KARABINER_PLIST_PATH}"
  sudo chmod 644 "${KARABINER_PLIST_PATH}"

  sudo touch /var/log/karabiner-vhid-daemon.log
  sudo chmod 644 /var/log/karabiner-vhid-daemon.log

  sudo launchctl bootout "system/${KARABINER_PLIST_LABEL}" >/dev/null 2>&1 || true
  sleep 0.3
  if ! sudo launchctl bootstrap system "${KARABINER_PLIST_PATH}"; then
    sleep 0.5
    sudo launchctl bootstrap system "${KARABINER_PLIST_PATH}"
  fi

  # Wait briefly for the v8 IPC socket to come up.
  local waited=0
  while (( waited < 10 )); do
    if sudo test -S "${KARABINER_VHID_SOCKET}"; then
      echo "✅ ${KARABINER_PLIST_LABEL} is running and listening"
      return 0
    fi
    sleep 0.5
    waited=$((waited + 1))
  done

  echo "⚠️  ${KARABINER_PLIST_LABEL} started, but ${KARABINER_VHID_SOCKET} is not ready yet."
  echo "    Check Driver Extension approval in System Settings or /var/log/karabiner-vhid-daemon.log"
}

# Function to install a single kanata daemon
install_kanata_daemon() {
  local config_file="$1"
  local config_name="${config_file%.kbd}"  # Remove .kbd extension

  local user_config="${USER_CONFIG_DIR}/${config_file}"
  local root_config="${ROOT_CONFIG_DIR}/${config_file}"
  local label="com.kanata.${config_name}"
  local plist_path="${PLIST_DIR}/${label}.plist"
  local log_out="/var/log/kanata-${config_name}.log"
  local log_err="/var/log/kanata-${config_name}.err"

  say "Installing daemon for ${config_file}..."

  # Check if user config exists
  if [[ ! -f "${user_config}" ]]; then
    echo "⚠️  Config not found: ${user_config}, skipping..."
    return 1
  fi

  # Copy config to root-readable location
  say "  Copying config to ${root_config}..."
  sudo mkdir -p "${ROOT_CONFIG_DIR}"
  sudo cp "${user_config}" "${root_config}"
  sudo chown root:wheel "${root_config}"
  sudo chmod 644 "${root_config}"

  # Write LaunchDaemon plist (fresh file with no stale xattrs)
  say "  Writing LaunchDaemon plist to ${plist_path}..."
  sudo rm -f "${plist_path}"
  sudo tee "${plist_path}" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>Label</key>
    <string>${label}</string>

    <key>ProgramArguments</key>
    <array>
      <string>${KANATA_BIN}</string>
      <string>-c</string>
      <string>${root_config}</string>
    </array>

    <key>RunAtLoad</key>
    <false/>

    <key>KeepAlive</key>
    <true/>

    <key>StandardOutPath</key>
    <string>${log_out}</string>

    <key>StandardErrorPath</key>
    <string>${log_err}</string>
  </dict>
</plist>
EOF

  # Fix plist permissions
  say "  Fixing plist permissions..."
  sudo chown root:wheel "${plist_path}"
  sudo chmod 644 "${plist_path}"

  # Ensure logs exist
  say "  Ensuring log files exist..."
  sudo touch "${log_out}" "${log_err}"
  sudo chmod 644 "${log_out}" "${log_err}"

  # Ensure daemon is stopped cleanly; kanata-start bootstraps it on demand.
  sudo launchctl bootout "system/${label}" >/dev/null 2>&1 || true

  echo "✅ ${config_name} daemon installed"
  return 0
}

# --- Preconditions ---
if [[ "$(uname -s)" != "Darwin" ]]; then
  die "This script is for macOS only."
fi

if [[ ! -d "${USER_CONFIG_DIR}" ]]; then
  die "Kanata config directory not found at: ${USER_CONFIG_DIR}
Make sure your dotfiles install ran first."
fi

# --- Locate Kanata (installed by mise bootstrap) ---
KANATA_BIN="$(resolve_kanata_bin)"
if [[ -z "${KANATA_BIN}" || ! -x "${KANATA_BIN}" ]]; then
  die "kanata not found; run 'mise bootstrap' first."
fi

if ${CHECK_ONLY}; then
  check_drift
  exit $?
fi

say "Using kanata at: ${KANATA_BIN} ($("${KANATA_BIN}" --version 2>/dev/null || echo unknown))"

# Download and SHA-256 verify the Karabiner DriverKit package (if needed) before stopping any daemons.
prepare_karabiner_vhid_pkg

# Prompt for sudo once up front.
sudo -v

# Remember which kanata daemons were already loaded so we can bring them back up afterward.
PREVIOUSLY_LOADED_PLISTS=()
for config_file in "${CONFIG_FILES[@]}"; do
  config_name="${config_file%.kbd}"
  label="com.kanata.${config_name}"
  plist_path="${PLIST_DIR}/${label}.plist"
  if service_is_loaded "${label}"; then
    PREVIOUSLY_LOADED_PLISTS+=("${plist_path}")
    sudo launchctl bootout "system/${label}" >/dev/null 2>&1 || true
  fi
done

# --- Install & activate Karabiner-DriverKit-VirtualHIDDevice ---
install_karabiner_vhid
activate_karabiner_vhid
install_karabiner_vhid_daemon

# --- Install daemons for each config file ---
SUCCESS_COUNT=0
FAILED_CONFIGS=()

for config_file in "${CONFIG_FILES[@]}"; do
  if install_kanata_daemon "${config_file}"; then
    SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
  else
    FAILED_CONFIGS+=("${config_file}")
  fi
done

# --- Register kanata with macOS privacy permissions ---
kanata_help="$("${KANATA_BIN}" --help 2>&1 || true)"
if grep -q -- '--macos-request-permissions' <<<"${kanata_help}"; then
  say "Registering kanata for macOS privacy permissions..."
  "${KANATA_BIN}" --macos-request-permissions >/dev/null 2>&1 || true
fi

# --- Restart any daemons that were loaded before we ran ---
RESTARTED_COUNT=0
if ((${#PREVIOUSLY_LOADED_PLISTS[@]} > 0)) && sudo test -S "${KARABINER_VHID_SOCKET}"; then
  say "Restarting previously loaded kanata daemon(s)..."
  for plist_path in "${PREVIOUSLY_LOADED_PLISTS[@]}"; do
    if [[ -f "${plist_path}" ]] && sudo launchctl bootstrap system "${plist_path}"; then
      RESTARTED_COUNT=$((RESTARTED_COUNT + 1))
    fi
  done
fi

# --- Summary ---
echo
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
if [[ ${SUCCESS_COUNT} -eq ${#CONFIG_FILES[@]} ]]; then
  echo "✅ All ${SUCCESS_COUNT} kanata daemon(s) installed."
else
  echo "⚠️  ${SUCCESS_COUNT}/${#CONFIG_FILES[@]} daemon(s) installed successfully."
  if [[ ${#FAILED_CONFIGS[@]} -gt 0 ]]; then
    echo "Failed configs: ${FAILED_CONFIGS[*]}"
  fi
fi
if (( RESTARTED_COUNT > 0 )); then
  echo "✅ Restarted ${RESTARTED_COUNT} previously active kanata daemon(s)."
else
  echo "💡 Use 'Kanata Start' (Tinycast command) to start daemons for currently connected devices."
fi
echo
echo "Status:   sudo launchctl list | grep -E 'kanata|pqrs'"
echo "Logs:     tail -f /var/log/kanata-*.log"
echo "Errors:   tail -f /var/log/kanata-*.err"
echo
cat <<EOF
NOTE (macOS permissions — cannot be granted silently by scripts):
- Driver Extension (first install / major upgrade):
  System Settings → General → Login Items & Extensions → Driver Extensions
  Enable: org.pqrs.Karabiner-DriverKit-VirtualHIDDevice
- Input Monitoring:
  System Settings → Privacy & Security → Input Monitoring
  Enable: ${KANATA_BIN}
- System control (first install or after upgrading kanata):
  • macOS 27.3+: System Settings → Privacy & Security → System & App Protection Override
    Add ${KANATA_BIN} and choose "Bypass System Protections"
  • macOS ≤26:   System Settings → Privacy & Security → Accessibility
    Enable ${KANATA_BIN}
EOF
