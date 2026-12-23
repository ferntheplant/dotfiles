# Dotfiles Setup

## Profiles

Machine setup is driven declaratively by `mise bootstrap` from the composable configs in [`mise/`](mise/).
Each machine selects its active environments via `mise bootstrap -E ... --save-env` (saved in
`~/.config/mise/miserc.local.toml`, or `~/.config/mise/miserc.toml`), and keeps machine-only
tools or packages in `~/.config/mise/conf.d/*.toml`:

| Machine / role | Active `MISE_ENV` (`--save-env`) | What it layers on top of `mise/config.toml` |
| --- | --- | --- |
| **cubby / remote VM** | `["cubby"]` | Lean shell & CLI root only, plus `apt:zsh` and `login_shell` |
| **Linux server** (`infra`) | `["dev", "infra"]` *(or `["infra"]`)* | Linux build deps, `zsh`, and optional dev toolchains; no agents or desktop apps |
| **Mac server** (`server`) | `["dev", "agents", "server", "kvm"]` | Dev toolchains, coding agent harnesses, Ghostty dotfiles, plus host `conf.d/` |
| **Personal Mac** (`desktop`) | `["dev", "agents", "desktop", "personal"]` | Dev toolchains, agents, desktop apps/defaults, and personal apps |
| **Work laptop** (`work`) | `["dev", "agents", "desktop", "work"]` | Same as desktop, plus work-only apps in `~/.config/mise/conf.d/` |

Config files in [`mise/`](mise/):

- [`mise/config.toml`](mise/config.toml): universal shell & terminal CLI root (precompiled CLIs, zsh plugins in `~/.zsh/`, core dotfiles, `[tasks.bootstrap]`)
- [`mise/config.cubby.toml`](mise/config.cubby.toml): Linux VM / `cubby` worker overlay (`scripts/cubby-profile.sh`)
- [`mise/config.dev.toml`](mise/config.dev.toml): language runtimes, `fj`, JS/TS LSPs, `1password-cli`, `mole`, `kiri`, and dev dotfiles
- [`mise/config.agents.toml`](mise/config.agents.toml): coding agent harnesses (`claude`, `codex`, `pi`, `agent-browser`, agent dotfiles; `agy` via its native installer)
- [`mise/config.desktop.toml`](mise/config.desktop.toml): shared macOS desktop apps, `mas` apps, desktop dotfiles, and macOS defaults
- [`mise/config.personal.toml`](mise/config.personal.toml): personal-only macOS apps
- [`mise/config.server.toml`](mise/config.server.toml), [`mise/config.kvm.toml`](mise/config.kvm.toml), [`mise/config.infra.toml`](mise/config.infra.toml): host-role overlays

Preview changes at any time with `mise bootstrap plan` (or `mise bootstrap --dry-run`), inspect live state with `mise bootstrap status`, and apply with `mise bootstrap`. To drop an environment and remove its dotfiles/files, run `mise bootstrap unapply <env>`.

`leave-machine` saves the Handy and Rex settings into this repo (`scripts/handy-settings.sh export`
and `scripts/rex-settings.sh export`), then prints `mise bootstrap packages status`. It changes
files only, so review the diff and commit it yourself.
`leave-machine --check` writes nothing and fails when one of the settings files is out of date.
The pre-commit hook in [`.githooks/pre-commit`](.githooks/pre-commit) runs `gitleaks` on staged changes and then runs `leave-machine --check` (`scripts/bootstrap-post.sh` points `core.hooksPath` at `.githooks`).
A stopped commit means: run `leave-machine`, stage the changes, and commit again. Use
`git commit --no-verify` to skip the check once. The `server`, `infra`, and `cubby` profiles skip the `leave-machine` check.

### Mac server

The server keeps its own host packages and services in its private homielab repo (symlinked into `~/.config/mise/conf.d/`). Rex is installed from `Rex.dmg`. After `mise bootstrap`, run `agent-browser install` once so that agents have a browser.

```bash
curl https://mise.run | sh
git clone https://github.com/ferntheplant/dotfiles ~/dotfiles
mise -C ~/dotfiles -E dev,agents,server,kvm bootstrap --save-env --yes
```

To sync after a push:

```bash
cd ~/dotfiles && git pull --ff-only && mise bootstrap
```

### Linux server

The Linux server runs Debian 13 with no desktop. Its host setup (Docker, services) lives in the private homielab repo.

```bash
curl https://mise.run | sh
git clone https://github.com/ferntheplant/dotfiles ~/dotfiles
mise -C ~/dotfiles -E dev,infra bootstrap --save-env --yes
```

To sync after a push, run `cd ~/dotfiles && git pull --ff-only && mise bootstrap`.

### Cubby / remote Linux VMs

[`scripts/cubby-profile.sh`](scripts/cubby-profile.sh) installs `mise` if missing and runs `mise bootstrap --from ... --from-dir ~/dotfiles -E cubby --save-env --update --yes` — giving you zsh, terminal CLIs, and shell dotfiles with no heavy runtimes and without touching the VM's agent harnesses, `gh`, `~/.gitconfig` credential helpers, or Rex binaries.

## Set up a new desktop Mac

1. Set the macOS settings that `[bootstrap.settings.macos]` in [`mise/config.desktop.toml`](mise/config.desktop.toml) and `scripts/macos-defaults.sh` do not set:
   - disable all notifications
   - disable the Spotlight shortcut (Tinycast uses it)
2. Sign in to the Mac App Store (so `mas:` entries install cleanly), install [mise](https://mise.jdx.dev/installing-mise.html), clone the repo, and bootstrap with this machine's environments (`personal` or `work`). `mise bootstrap` handles Xcode Command Line Tools and `/opt/homebrew` automatically:

   ```bash
   curl https://mise.run | sh
   git clone https://github.com/ferntheplant/dotfiles ~/dotfiles
   mise -C ~/dotfiles -E dev,agents,desktop,personal bootstrap --save-env --yes
   ```

3. Install the remaining manual items and import Rex settings:
   - [MesloLGS NF](https://github.com/romkatv/powerlevel10k/blob/master/font.md) (Ghostty, Rex, and Zed use it)
   - Rex from `Rex.dmg` (then run `scripts/rex-settings.sh import` and `leaf rex install`)
   - Freewrite (if used on this Mac)

4. Set up LibreWolf (`mise bootstrap` already linked `~/.librewolf/librewolf.overrides.cfg`, which keeps cookies and site data when LibreWolf closes and loads `userChrome.css`):
   - link `librewolf/userChrome.css` to `chrome/userChrome.css` in the profile (`about:profiles`)
   - install the add-ons in `librewolf/addons.json`
   - import the Vimium and Dark Reader settings from `librewolf/`
   - import `librewolf/sidebery-data.json` in Sidebery: Settings > Help > Import addon data
   - in `about:addons` > Manage Extension Shortcuts, set Sidebery's sidebar shortcut to Ctrl+B
   - link the 1Password native messaging files from
     `~/Library/Application Support/Mozilla/NativeMessagingHosts` into
     `~/Library/Application Support/librewolf/NativeMessagingHosts`
5. Launch Hidden Bar, Pandan, Handy, Syncthing, Tinycast, and Vorssaint so they can add their
   login items. On Apple silicon with macOS 14 or later, open Spaceman, grant the permission
   requested in its setup tour, and choose Start Tiling. Enable Launch at Login in the tour
   or from the Spaceman menu bar item.
   [Spaceman setup](https://github.com/anomalyco/spaceman#first-open)
6. Set up Tinycast: Settings > Backup > Import, and pick `tinycast/settings.tinycast`. It restores
   the settings, hotkeys (Cmd+Space), quicklinks, and the custom commands that run
   `tinycast/commands`, with Show confirmation on. `tinycast/quicklinks.json` is a readable copy of
   the quicklinks; do not import it too, or the quicklinks appear twice. For the Spaceman
   scratchpad, see [Spaceman setup for existing Macs](#spaceman-setup-for-existing-macs).
7. Set up Vorssaint: Settings > Backup > Import settings…, and pick `vorssaint/settings.plist`.
   Vorssaint restarts with the CPU temperature readout, Fan Control, and Keep Awake. Tinycast
   handles the launcher and clipboard. Spaceman manages windows.
8. Set up Kanata and Karabiner DriverKit (`mise bootstrap` already installed `kanata` and linked `~/.config/kanata`, and `scripts/bootstrap-post.sh` warns whenever the driver or LaunchDaemons drift):

   ```bash
   ~/dotfiles/scripts/kanata.sh
   ```

   This installs and activates the pinned `Karabiner-DriverKit-VirtualHIDDevice` package, installs the Karabiner VHID and kanata LaunchDaemons, and runs `kanata --macos-request-permissions`. Then approve the three macOS permissions (scripts cannot grant these silently):
   - **System Settings → General → Login Items & Extensions → Driver Extensions**: enable `org.pqrs.Karabiner-DriverKit-VirtualHIDDevice`
   - **System Settings → Privacy & Security → Input Monitoring**: enable `/opt/homebrew/bin/kanata`
   - **System Settings → Privacy & Security → System & App Protection Override** *(macOS 27.3+; **Accessibility** on macOS ≤26)*: add `/opt/homebrew/bin/kanata` and choose **Bypass System Protections**

9. Set up Sill (`mise bootstrap` already turned on Remote Access):
   - open Sill, and allow Screen Recording, Accessibility, and Local Network when macOS asks
   - in Sill's Settings > General, turn on Launch at login
   - pair the iPhone and the iPad again: Pair iPhone or iPad… in the Sill menu. The pairing keys
     are in the keychain, so they do not move to a new Mac.
   - away from home, the devices connect through Tailscale on TCP port 7455. Tailscale must be on
     at both ends, with Shields Up off on the Mac. Sill cannot wake a Mac that sleeps.
10. Log out and back in, so that the menu bar spacing and the Spaces setting apply.

## Set up the Forgejo CLI

`fj` ([forgejo-cli](https://codeberg.org/forgejo-contrib/forgejo-cli)) works with the Forgejo
instance on the tailnet. The examples below call its URL `https://forgejo.example`. Its releases
have no macOS build, so `mise` builds it from source with cargo (`OPENSSL_STATIC=1`), using
`openssl@4` and `pkgconf` on macOS (or `libssl-dev` / `pkg-config` on Linux) from [`mise/config.dev.toml`](mise/config.dev.toml).

`fj auth login` works only on instances it has an OAuth client for, so sign in with a token:

1. On the instance, open Settings > Applications > Generate new token. Give it **repository** read
   and write access, and **user** read access.
2. Add the token to `fj`. The command reads the token from stdin, so it does not go in the shell
   history.

   ```bash
   fj -H https://forgejo.example auth add-token
   fj -H https://forgejo.example whoami
   ```

`fj` stores the token in `keys.json`: in `~/Library/Application Support/forgejo-cli.forgejo-cli/`
on macOS, and in `~/.local/share/forgejo-cli/` on Linux. Each machine needs its own token. Inside a
clone, `fj` finds the instance from the git remote, so `-H` is not necessary there.

```bash
fj pr create          # open a pull request from the current branch
fj pr status 1        # the mergeability and CI status of pull request 1
fj actions tasks      # recent Actions runs
fj repo units prs --help   # merge styles and other pull request settings
```

## Agents

The coding agents are Claude Code (`claude`), Codex, Antigravity CLI (`agy`), and Pi (`pi`).
The shared settings disable tips and feedback prompts.
The global customizations provide Rex context, an agent identity for commits, and telemetry on
machines with the trace helpers installed. The shared settings also set the default model,
effort, and fast mode. Set prompts, skills, keybindings, and MCP servers in each project where
supported. The installer backs up existing global customizations before moving or replacing them.
The gitignored `.work/global-skills` file names the global skills that one machine keeps, one
name on each line. The installer moves every other global skill except Rex's.
The gitignored `.work/setup-agents.sh` adds the agent settings of one machine, such as global MCP
servers. `scripts/setup-agents.sh` runs it last when it exists.

### Maintain the four harnesses

Edit the tracked settings and apply them together with [setup-agents.sh](scripts/setup-agents.sh) (which `mise bootstrap` also runs automatically via `scripts/bootstrap-post.sh` when the `agents` env is active). Keep project-specific overrides in the project that needs them.

| Change | Files to review |
| --- | --- |
| Claude Code defaults | [Claude settings](claude/settings.base.json) |
| Codex defaults and Git exceptions | [Codex config](codex/config.base.toml), [Git rules](codex/rules/dotfiles-git.rules) |
| Antigravity defaults and compaction | [Antigravity settings](antigravity/antigravity-cli/settings.base.json), [zsh environment](zsh/.zshrc) |
| Pi defaults, Rex context, and footer | [Pi settings](pi/agent/settings.base.json), [Pi harness extension](pi/agent/extensions/dotfiles.ts) |
| Hook events and commands | [setup-agents.sh](scripts/setup-agents.sh), [Claude and Codex hook definitions](scripts/agent-hooks.jq) |
| Footer layout, quota, and turn timing | [Status line](scripts/agent_statusline.py), [turn timing](scripts/agent_turns.py) |

When changing a preference shared by the harnesses, review each harness's setting and how it applies.
For example, a compaction threshold change belongs in both Claude and Codex configs and in the
Antigravity environment variable. A footer layout change belongs in the shared renderer.

1. For a version update, run `scripts/update --local --check`, then `scripts/update --local` from
   the checkout. The update script upgrades Claude Code, Codex, and Pi through `mise bootstrap packages upgrade` and uses `agy update` for Antigravity. The check skips Antigravity's updater.
2. Run `scripts/setup-agents.sh` on each machine that runs the harnesses. Start new sessions in
   Rex, including a fresh zsh for `agy` so its compaction setting reaches the CLI.
3. Check the installed versions with `claude --version`, `codex --version`, `agy --version`, and `pi --version`.
   Run `rex skill status` for the Claude, Codex, and Pi integration. In Codex, review new or changed
   hooks in `/hooks` and check the selected footer provider in `/statusline`.
4. Run a short turn in each harness. Check the footer's order and spacing, the end-of-turn row,
   and the expected sandbox mode. In `agy`, check that a completed text response shows wait and
   throughput when timing is available. If an upgrade leaves just the end time, check the local
   conversation database format against the reader in `scripts/agent_turns.py`.

### Harness defaults

- **Claude Code** uses Auto mode and auto-approves sandboxed Bash commands. `rex` runs outside the
  sandbox (`excludedCommands`), and on a Mac the installer adds the Rex server socket to
  `allowUnixSockets`, so `rex` in a pipeline can reach it too. Fast mode, recaps, and subagent
  progress summaries are off through `env`. The installer keeps each key that the base file does
  not set, so a machine-only rule, such as an Auto allow rule, stays in the live settings file.
- **Codex** runs with no sandbox and never asks for approval (`danger-full-access` and `never`).
  `codex/rules/dotfiles-git.rules` preapproves the listed Git commands, for a session that
  you start with `-s workspace-write`. Review and trust new or changed hooks from `/hooks`.
- **Antigravity** runs full screen and uses Auto mode with its terminal sandbox enabled. Business
  and enterprise accounts have no Auto mode, so `toolPermission` is `always-proceed`: commands, web
  requests, and MCP tools run without a prompt unless a deny rule matches. The Git command rules allow
  the listed commands outside the sandbox when requested on supported accounts. Business and
  enterprise accounts use `unsandboxed(...)` rules for that grant. Antigravity has no setting that
  skips its prompts, so `.zshrc` aliases `agy` to `agy --dangerously-skip-permissions`. Run
  `command agy` for a session with prompts.
- **Pi** runs full screen with the `system` theme (following the terminal's palette), `codemode`
  enabled (`+codemode`), and no third-party packages. A single dotfiles extension injects Rex
  terminal context and the agent identity, tracks turn timing, and renders the shared status line.

Rex installs the Claude skill in `~/.claude/skills/rex` and the shared skill in
`~/.agents/skills/rex`, where Codex, Antigravity, and Pi discover it. Antigravity's SessionStart
hook and Pi's dotfiles extension read Rex context and set the agent identity. Claude and Codex
also use SessionStart to set the identity.

The agent settings target auto-compaction at 490,000 tokens. Antigravity reads its limit from
`AGY_CLI_AUTO_COMPACT_OVERRIDE` in the zsh configuration. Claude also compacts eligible idle
sessions while its one-hour prompt cache is warm.

On a machine with `otel-ondemand` and `trace-push`, SessionStart starts the local collector
and retries pending uploads. Stop archives the current session, and Claude and Codex also
flush at SessionEnd. The Antigravity transcript uses the existing `api-bodies/agy/` directory
in the private trace archive.

### Status lines

The footer starts with the directory and Git branch, then shows context remaining, short and
weekly quota remaining with reset times, and finally the model with its effort.
A missing percentage appears as `—`. The footer spreads its items across the terminal width.
When Claude is running Fable, its weekly figure uses Fable's allowance from Claude's local usage
cache unless the shared weekly allowance is tighter. Open Claude's `/usage` to refresh the cache.

After a turn finishes, a second row shows the local end time and an estimated text generation
rate when timing and token counts are available. The estimate uses text-producing model calls
and excludes tool execution. Claude reads timing from the local telemetry collector. Codex uses
its rollout records. Antigravity reads the completed text calls from its conversation database
and shows their total first-token wait separately from streaming throughput. If the database
format changes or timing is unavailable, the footer still shows the turn's end time.

## Agent identity

Each agent adds its identity to commits using the trailer
`Co-Authored-By: <model>+<agent>@<host> <<model>+<agent>@<host>>`.
The SessionStart hook reads the model from the session, and `scripts/tailnet-name.sh` supplies
the host name. Claude also exports `AGENT_IDENTITY` for its shell commands.

## Keyboard shortcuts

| Layer | Keys |
| --- | --- |
| macOS | System shortcuts |
| Spaceman | `Meh` (`Ctrl+Option+Shift`), `Hyper` (`Meh+Cmd`), and `Cmd+Tab` for the Desk Switcher |
| Rex and Ghostty | `Cmd` shortcuts for panes, tabs, and terminal scrollback |
| zsh, Claude Code, Codex, Antigravity, and Mitos | `Ctrl`, `Alt` (`Option` on Mac), and app-specific sequences |

Rex and Ghostty use `Cmd+Ctrl+h/j/k/l` to focus panes. Use `Cmd+Shift+[` or
`Cmd+Shift+]` to switch their tabs. Rex uses `Cmd+Ctrl+Up/Down` to move a tab.
`Cmd+Option+Shift+F` opens a floating Rex pane. In Spaceman, `Meh+1–4` and `Meh+QWER` switch
to LibreWolf, Rex, Linear, and Chats. Slack and Beeper share Chats, and Rex uses the secondary
display when attached. Unfamiliar windows such as Zed start floating. Send the focused window
to a holding workspace with `Hyper+5–9` and visit it with `Option+5–9`. `Meh+/` toggles the
workspace fullscreen layout, `Meh+=` / `Meh+-` grow and shrink the focused window, and `Option+Shift+B` balances the split.
`Ctrl+Tab` reaches the terminal app.
`Alt+Left/Right` reaches the terminal app too. zsh uses those keys to move by word.

Claude Code uses `Ctrl+L` to redraw and `Ctrl+Shift+C` to copy a selection in its transcript.

Rex loads `init.lua` from the server that owns the session. Sync these dotfiles on each Rex
server. Run `rex config reload` on that server. Keep the Rex client's Option key set to send
Alt. macOS can still take global shortcuts, such as `Ctrl+Left/Right` for Spaces if enabled.

### Spaceman setup for existing Macs

Quit any other window manager before starting Spaceman. Run `mise bootstrap` to install the desktop
cask and seed Spaceman's config, then open Spaceman and complete its setup tour. The `[dotfiles]`
entry seeds `~/Library/Application Support/Spaceman/config.toml` (`create_if_missing = true`) only
when there is no config there. On a Mac with an existing Spaceman config, merge the settings you want from
[`spaceman/config.toml`](spaceman/config.toml).

In Tinycast, use Settings > Commands > Import Raycast Scripts to import `tinycast/commands`.
Set `Meh+\` on **Spaceman Scratchpad Show or Hide** and `Hyper+\` on
**Spaceman Scratchpad Move Window**. Disable confirmation and output for both. Tinycast
imports the commands, and its shortcut recorder assigns the keys.

## Rex resume

When the Rex server stops, for example after a crash, an update, or a reboot, it restores its
sessions and panes at the next start. Each pane gets a new login shell.

**Claude Code resumes natively on a Rex server from preview.25 on.** Rex's own resume rules
([Session Restore](https://www.superlogical.com/rex/docs/features/session-restore)) need the Rex
hook that `rex skill setup` installs. The built-in `claude` rule trusts the command, so no
`init.lua` setting is needed. A Claude Code that runs in a sandbox (`agent claude`), or as
`claude -p`, does not resume. Check a pane with
`rex block call -b "$REX_BLOCK" program_resume_records`: the chosen record has `trusted: true`.
`rex server status` shows the server's version. A server restarts onto a newer installed build
only when it stops and starts again. A pane that started under an older server keeps the old
`rex` path in its `PATH`, so the Rex hook cannot report in that pane. Open a new pane to fix it.

## Restart Rex on another Mac

`scripts/rex-restart.sh` restarts the Rex server on another Mac over ssh. With `--update`, it
first installs the newest Rex.app build from the app's own update feed.

```bash
rex-restart.sh lil-homie                 # restart the server
rex-restart.sh --update pillar-macbook   # update Rex.app, then restart the server
```

The argument is an ssh host. The script shows the host's Rex.app build, server version, and
session count, then asks before the restart. `--yes` skips the question. The restart ends every
program in the server's sessions. Rex restores the sessions, and [Rex resume](#rex-resume)
starts the agents again.

Do not restart the server with `rex server stop` and `rex server start` on a Mac. Rex.app starts
the server with flags from its settings, then turns Tailscale on with the stored node name
(`rex.server.tailnet-hostname`, or a name from the computer name). `rex server start` does
neither, so other machines lose the host. `rex server tailscale on` fixes only the running server.
Also do not use `launchctl submit` for a restart: launchd runs the job again each time it exits.

The script does these steps on the host:

1. With `--update`, it downloads the newest build and checks its code signature. The new app must
   have the same signing team as the installed app. A failed check changes nothing.
2. It quits Rex.app. While the app runs, it starts a stopped server again at once.
3. It installs the new app, if there is one, and stops the server.
4. It opens Rex.app in the background. The app installs its bundled server version, starts the
   server, and turns Tailscale on. If the app does not do this, the CLI starts the server and
   turns Tailscale on with the old node name.

At the end, the script connects to the server's tailnet address from the local machine. The host
must have a desktop login, because Rex.app is a desktop app. Run the script from another machine,
because the restart ends a Rex pane on the host itself.

## Leave a machine

Export the settings that no script saves, then commit. `leave-machine` exports the Handy and Rex
settings, and prints `mise bootstrap packages status`. It changes files only: it does not commit
or push. `leave-machine --check` and the pre-commit hook fail when one of the settings files is
out of date.

```bash
cd ~/dotfiles
# LibreWolf: export Vimium and Dark Reader settings
bun librewolf/get-addons-list.js ~/Library/Application\ Support/librewolf/Profiles/<profile>
# Sidebery: Settings > Help > Export addon data, without snapshots; then drop the favicon data
jq 'del(.favicons, .favDomains, .favHashes)' ~/Downloads/sidebery-data-*.json > librewolf/sidebery-data.json
# Tinycast: Settings > Backup > Export, with only Settings & Shortcuts ticked (no clipboard
#   history, snippets, notes, or launcher learning: this repo is public) -> tinycast/settings.tinycast
# Tinycast: export the quicklinks as JSON -> tinycast/quicklinks.json
# Vorssaint: Settings > Backup > Export settings… -> vorssaint/settings.plist
leave-machine
git diff   # review, then commit
```

## Update programs

For the steps to reapply and verify the agent settings, see [Maintain the four harnesses](#maintain-the-four-harnesses).

Run `update` to bring the programs that these dotfiles install up to date. Run `update --check` to
see what would change, with no change made:

- declared bootstrap packages (`mise bootstrap packages apply` and `upgrade`)
- `mise` tools and `mise` itself (`minimum_release_age = "7d"` skips releases younger than a week)
- `agy` and Kiri through their own update commands
- declared bootstrap repos (`mise bootstrap repos update --skip-dirty`), and this repo (a fast-forward pull, skipped when the repo has uncommitted changes)

It does not update Mac App Store apps, so leave those to macOS. It does not update Rex.app, because
the restart ends every session: the summary prints `rex-restart.sh --update HOST`, to run from
another Mac. It never writes into this repo.

The end of each run is a summary with one line for each family, and the steps that are left for you.
`update` exits 1 when a family failed.

A Mac can also update other machines. Put one ssh host name on each line of the gitignored
`~/dotfiles/.work/update-hosts`. Then `update` runs `update --local` on each host after it finishes
here. The personal MacBook does this for lil-homie. `update --local` updates one machine only.

## Kiri

[Kiri](https://github.com/libracoder/kiri) runs local development containers.
[`mise/config.dev.toml`](mise/config.dev.toml) installs the Kiri cask on every Mac. The cask
installs `Kiri.app` and links the CLI. `update` uses Kiri's own updater because the cask is marked
as self-updating.

Run this once to start Kiri at login and select the `kiri` Docker context:

```bash
kiri_app=/Applications/Kiri.app
[[ -d "$kiri_app" ]] || kiri_app="$HOME/Applications/Kiri.app"
ZDOTDIR="$HOME/dotfiles/.work" "$kiri_app/Contents/MacOS/kiri" setup --use --no-domains
```

`ZDOTDIR` keeps Kiri's shell setup out of the linked `.zshrc`. The dotfiles add Kiri to `PATH`.
Open a new shell. Run `docker context show` to confirm the default context.

## Mitos

[Mitos](https://mitos.computer/) (`ms`) is installed from its GitHub releases via
[`mise/config.toml`](mise/config.toml) (`github:mitos-editor/mitos`) on every profile, and
`mise bootstrap` links its config to `~/.config/mitos`.
Open Mitos with `ms`. It is the `EDITOR` and git's editor. It uses the Rosé Pine Moon theme, and its
language servers are in `mitos/languages.toml`. Mitos reloads a file that changes on
disk (see `[editor.files.reload]` in its config reference).

## Config TODOs

- Beeper config
- hiddenbar config

## Kanata Launcher Command Template

Tinycast imports script files in the Raycast script command format (Settings > Commands > Import
Raycast Scripts), so the commands in `tinycast/commands` keep the `@raycast` metadata.

```bash
#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title myservice Restart
# @raycast.mode inline

# Optional parameters:
# @raycast.icon ♻️

# Documentation:
# @raycast.author fjorn
# @raycast.authorURL https://github.com/fjorn

# CONFIGURATION - Edit these values for your service
SERVICE_NAME="myservice"  # Change this to your service name
KEYCHAIN_SERVICE="myservice"  # Change this to your keychain service name

# Retrieve password from keychain
# Add password with: security add-generic-password -s "$KEYCHAIN_SERVICE" -a "$(id -un)" -w 'yourpassword'
# Delete password with: security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$(id -un)"

pw_account=$(id -un)
service_label="com.example.${SERVICE_NAME}"

if ! cli_password=$(security find-generic-password -w -s "$KEYCHAIN_SERVICE" -a "$pw_account" 2>/dev/null); then
  echo "❌ Could not get password from keychain"
  echo "Add password with: security add-generic-password -s '$KEYCHAIN_SERVICE' -a '$pw_account' -w 'yourpassword'"
  exit 1
fi

# Stop and start the service (launchctl stop will automatically restart if KeepAlive is true)
if echo "$cli_password" | sudo -S -k launchctl stop "$service_label" >/dev/null 2>&1; then
  echo "✅ ${SERVICE_NAME} restarted successfully!"
else
  echo "❌ Failed to restart ${SERVICE_NAME}."
  echo "Check if service exists: sudo launchctl print system/${service_label}"
  exit 1
fi
```
