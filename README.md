# Dotfiles Setup

## Profiles

The gitignored `.work/profile` file selects what a machine gets. A machine without the file is
`desktop`.

| Profile | Packages | Stow packages |
| --- | --- | --- |
| `desktop` | `.Nanobrewfile`, `.Nanobrewfile.desktop`, Kiri, Mitos, and agy | all of them |
| `server` (a Mac server) | `.Nanobrewfile`, Kiri, Mitos, and agy | all except kanata, librewolf, and zed |
| `infra` (a Linux server) | `.Nanobrewfile` without the casks and the macOS-only formulas | as `server`, with the agent packages, ghostty, and kvm-pilot skipped |
| `work` (the Pillar laptop) | as `desktop` | all of them |

`infra` is for a Linux server that runs services.
Agent settings, skills, and MCP servers belong on the machines that run the agents.
Agents run on the Mac server or a laptop and reach the Linux server through Rex.
Linux supports only `infra`.
`MACOS_ONLY` in `scripts/nanobrew-list.sh` lists the formulas that Linux skips.
`DESKTOP_ONLY`, `AGENT_ONLY`, and `MACOS_ONLY` in `scripts/install.sh` select the stow packages.

`work` is for the Pillar work laptop.
`install.sh` unstows each package that the profile skips, so a machine that changes its profile loses those links.
It does not uninstall a tool.

Install Nanobrew and mise first. Run `scripts/install.sh` to install Nanobrew packages, link the
dotfiles, install mise tools, and apply settings. You can run it again after a pull.

Use `scripts/install.sh --config-only` to apply the dotfiles and settings without a package install.
Use `scripts/install-packages.sh` to install packages without the dotfiles and settings.
Neither script installs Mac App Store apps. See [Set up a new desktop Mac](#set-up-a-new-desktop-mac)
for that step.

You edit the package lists by hand. No script writes them:

- `.Nanobrewfile`: core packages, for every profile
- `.Nanobrewfile.desktop`: desktop packages and the `mas` lines, for the desktop and work profiles
- `.work/Nanobrewfile` (gitignored): packages for this machine only, such as the Pillar apps

The gitignored `.work/nanobrew-skip` names the packages that a machine does not install, one name on
each line. A name can be a full name (`deepanshumishraa/tap/leaf`), a short name (`leaf`), a
Mac App Store app name, or an installer in `scripts/install-packages.sh` (`agy`, `kiri`, or
`mitos`).
`scripts/nanobrew-list.sh` prints the packages for this machine, and `install-packages.sh` installs
that list. Add a formula with no Linux build to `MACOS_ONLY` in `scripts/nanobrew-list.sh`.

`scripts/nanobrew-list.sh --check` compares the lists with the packages that nanobrew installed on
this machine. It changes nothing. It reports a listed package that is not installed, an installed
package that no list has, and an installed package that the skip file names. A formula that a
listed package needs counts as installed, so a listed dependency such as `jq` is not reported. A
leftover dependency whose parent is gone shows as unlisted: remove it with `nb remove`.

`leave-machine` saves the Handy and Rex settings into this repo (`scripts/handy-settings.sh export`
and `scripts/rex-settings.sh export`). Then it runs `scripts/nanobrew-list.sh --check`. It changes
files only, so review the diff and commit it yourself.
`leave-machine --check` writes nothing and fails when one of the settings files is out of date. A
package difference does not stop a commit.
The pre-commit hook in `.githooks/` runs that check, and `install.sh` points `core.hooksPath` at it.
A stopped commit means: run `leave-machine`, stage the changes, and commit again. Use
`git commit --no-verify` to skip the check once. The server and infra profiles skip the check.

A Mac can also have Homebrew in `/opt/homebrew`, which links to nanobrew's prefix, so the two
tools share one Cellar. Nanobrew's kegs have no Homebrew install receipt, so Homebrew's autoremove
takes them for unused dependencies: one `brew uninstall` removed most of them. The `homebrew`
package links `~/.homebrew/brew.env`, which sets `HOMEBREW_NO_AUTOREMOVE=1` for every `brew` call,
from any shell.

### Mac server

The server keeps its own apps and services (Tailscale and others) in a separate
private repo. Rex is not in Nanobrew: install it from `Rex.dmg`. After `scripts/install.sh`,
run `agent-browser install` once so that agents have a browser.

```bash
echo server > ~/dotfiles/.work/profile
cd ~/dotfiles && git pull --ff-only && scripts/install.sh # sync after a push
```

### Linux server

The Linux server runs Debian 13 with no desktop. Its host setup (Docker, the 1Password CLI) is
in the same private repo as the Mac server's. Nanobrew installs the Linux builds of most
`.Nanobrewfile` formulas. The other tools come from other sources:

- `1password-cli` (a cask): 1Password's apt repo, from the host setup
- `claude-code` (a cask): none, because agents do not run on the Linux server
- `stow`: apt
- `mole`: none, because it is a macOS app

1. Install zsh, stow, and a C compiler, make zsh the login shell, and install nanobrew. mise
   builds `fj` with cargo, which needs the compiler (`build-essential`). `nb init` must run with
   sudo: it makes the `/opt/nb` and `/opt/homebrew` links to `/opt/nanobrew/prefix`. Without
   `/opt/nb`, each package fails with `incomplete relocation`.

   ```bash
   sudo apt install -y zsh stow build-essential
   chsh -s /usr/bin/zsh
   curl -fsSL https://nanobrew.trilok.ai/install | bash
   sudo /opt/nanobrew/prefix/bin/nb init
   ```

2. Install mise. Clone the repo. Run the installer.

   ```bash
   curl https://mise.run | sh
   git clone https://github.com/ferntheplant/dotfiles ~/dotfiles
   mkdir -p ~/dotfiles/.work && echo infra > ~/dotfiles/.work/profile
   cd ~/dotfiles
   scripts/install.sh
   ```

To sync after a push, use the same command as the Mac server. The mise config has no profiles.
It installs agent-browser on the Linux server, but the installer does not configure it there.

## Set up a new desktop Mac

1. Set the macOS settings that `scripts/macos-defaults.sh` does not set:
   - key repeat timing
   - Finder: show hidden files, no tags, list view
   - disable all notifications
   - auto-hide the Dock, always show the menu bar
   - 24-hour clock in the menu bar
   - disable the Spotlight shortcut (Tinycast uses it)
2. Clone the repo. `git` comes with the Xcode command line tools.

   ```bash
   xcode-select --install
   git clone https://github.com/ferntheplant/dotfiles ~/dotfiles
   ```

3. Install [mise](https://mise.jdx.dev/installing-mise.html) with its installer.

   ```bash
   curl https://mise.run | sh
   ```

4. Install [Nanobrew](https://github.com/justrach/nanobrew).

   ```bash
   curl -fsSL https://nanobrew.trilok.ai/install | bash
   ```

5. Install the apps and fonts that no package file installs:
   - [MesloLGS NF](https://github.com/romkatv/powerlevel10k/blob/master/font.md) (Ghostty, Rex, and Zed use it)
   - Rex from `Rex.dmg`
   - the other `download` apps in the [Apps](#apps) table
6. Run the installer. Import the Rex settings. Sign in to the App Store before the `mas` command.

   ```bash
   cd ~/dotfiles
   scripts/install.sh
   scripts/rex-settings.sh import
   sed -n 's/^mas .*id: //p' .Nanobrewfile.desktop | xargs /opt/nanobrew/prefix/bin/mas install
   ```

7. Set up LibreWolf. `install.sh` already linked `~/.librewolf/librewolf.overrides.cfg`, which keeps
   cookies and site data when LibreWolf closes and loads `userChrome.css`.
   - link `librewolf/userChrome.css` to `chrome/userChrome.css` in the profile (`about:profiles`)
   - install the add-ons in `librewolf/addons.json`
   - import the Vimium and Dark Reader settings from `librewolf/`
   - import `librewolf/sidebery-data.json` in Sidebery: Settings > Help > Import addon data
   - in `about:addons` > Manage Extension Shortcuts, set Sidebery's sidebar shortcut to Ctrl+B
   - link the 1Password native messaging files from
     `~/Library/Application Support/Mozilla/NativeMessagingHosts` into
     `~/Library/Application Support/librewolf/NativeMessagingHosts`
8. Launch Hidden Bar, Pandan, Handy, Syncthing, Tinycast, and Vorssaint so they can add their
   login items. On Apple silicon with macOS 14 or later, open Spaceman, grant the permission
   requested in its setup tour, and choose Start Tiling. Enable Launch at Login in the tour
   or from the Spaceman menu bar item.
   [Spaceman setup](https://github.com/anomalyco/spaceman#first-open)
9. Set up Tinycast: Settings > Backup > Import, and pick `tinycast/settings.tinycast`. It restores
   the settings, hotkeys (Cmd+Space), quicklinks, and the custom commands that run
   `tinycast/commands`, with Show confirmation on. `tinycast/quicklinks.json` is a readable copy of
   the quicklinks; do not import it too, or the quicklinks appear twice. For the Spaceman
   scratchpad, see [Spaceman setup for existing Macs](#spaceman-setup-for-existing-macs).
10. Set up Vorssaint: Settings > Backup > Import settings…, and pick `vorssaint/settings.plist`.
    Vorssaint restarts with the CPU temperature readout, Fan Control, and Keep Awake. Tinycast
    handles the launcher and clipboard. Spaceman manages windows.
11. Set up Sill. `scripts/macos-defaults.sh` already turned on Remote Access.
    - open Sill, and allow Screen Recording, Accessibility, and Local Network when macOS asks
    - in Sill's Settings > General, turn on Launch at login
    - pair the iPhone and the iPad again: Pair iPhone or iPad… in the Sill menu. The pairing keys
      are in the keychain, so they do not move to a new Mac.
    - away from home, the devices connect through Tailscale on TCP port 7455. Tailscale must be on
      at both ends, with Shields Up off on the Mac. Sill cannot wake a Mac that sleeps.
12. Log out and back in, so that the menu bar spacing and the Spaces setting from
    `scripts/macos-defaults.sh` apply.

## Set up the Forgejo CLI

`fj` ([forgejo-cli](https://codeberg.org/forgejo-contrib/forgejo-cli)) works with the Forgejo
instance on the tailnet. The examples below call its URL `https://forgejo.example`. Its releases
have no macOS build, so `mise install` builds it from source with cargo on every machine. The build finds
OpenSSL through `pkg-config`, so `openssl@4` and `pkgconf` are in `.Nanobrewfile`. Install them
before `mise install`. On Linux, cargo also needs a C compiler: see step 1 of
[Linux server](#linux-server).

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

Edit the tracked settings and apply them together with [setup-agents.sh](scripts/setup-agents.sh).
It links the four packages, merges their writable settings, and installs Rex. The full dotfiles
installer calls the same script. Keep project-specific overrides in the project that needs them.

| Change | Files to review |
| --- | --- |
| Claude Code defaults | [Claude settings](claude/.claude/settings.base.json) |
| Codex defaults and Git exceptions | [Codex config](codex/.codex/config.base.toml), [Git rules](codex/.codex/rules/dotfiles-git.rules) |
| Antigravity defaults and compaction | [Antigravity settings](antigravity/.gemini/antigravity-cli/settings.base.json), [zsh environment](zsh/.zshrc) |
| Pi defaults, Rex context, and footer | [Pi settings](pi/.pi/agent/settings.base.json), [Pi harness extension](pi/.pi/agent/extensions/dotfiles.ts) |
| Hook events and commands | [setup-agents.sh](scripts/setup-agents.sh), [Claude and Codex hook definitions](scripts/agent-hooks.jq) |
| Footer layout, quota, and turn timing | [Status line](scripts/agent_statusline.py), [turn timing](scripts/agent_turns.py) |

When changing a preference shared by the harnesses, review each harness's setting and how it applies.
For example, a compaction threshold change belongs in both Claude and Codex configs and in the
Antigravity environment variable. A footer layout change belongs in the shared renderer.

1. For a version update, run `scripts/update --local --check`, then `scripts/update --local` from
   the checkout. The update script upgrades Claude Code, Codex, and Pi through Nanobrew and uses
   `agy update` for Antigravity. The check skips Antigravity's updater.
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
  `codex/.codex/rules/dotfiles-git.rules` preapproves the listed Git commands, for a session that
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

### T3 Code settings

T3 Code has two parts: a server (an environment) and a client (the desktop app or a browser).
Most settings belong to the server, in `~/.t3/userdata/settings.json`. Examples are the model
favorites, the default model, the branch prefix, and the provider instances. A client that connects
to a remote environment reads and writes the settings of that environment. For example, the desktop
app on personal-macbook connects to lil-homie, which runs `t3 serve --tailscale-serve-port 1222`.
Thus a change in the UI on personal-macbook goes into the file on lil-homie, not into the file on
personal-macbook.

`t3/settings.base.json` holds the shared server settings. `scripts/t3-settings.sh` keeps each
environment equal to it, so the settings are the same for each client and each host:

- `scripts/t3-settings.sh` (or `import`) publishes the themes in `t3/themes`, then merges the base
  file into `settings.json`. Base keys win, and local keys stay. `install.sh` runs it on the desktop,
  server, and work profiles. It skips a machine without `~/.t3`. The server watches the file and
  reloads it, so a restart is not necessary.
- `scripts/t3-settings.sh export` writes the live `settings.json` back to the base file. Run it on
  the machine that runs the server you changed in the UI (lil-homie), not on the client. Then review
  the diff and commit it. `leave-machine` does not run it, because the client machine has a different
  copy of the file.

Keys in the gitignored `.work/t3-settings.json` are machine-only. Import applies them over the base
file, and export keeps them out of it. Use a `~` path in a path setting, such as
`addProjectBaseDirectory`, so that the same value works on each Mac. Export also leaves out
`projectSettingsOverrides`, `projectScriptOverrides`, and `projectSettingsFolded`. The project
overrides use the project IDs of one environment, so they stay in that environment only.

Import does not undo a change that you made in the UI and did not export yet. Import and export save
the base file as they applied it in `~/.t3/userdata/settings.dotfiles-synced.json`. A key whose live
value differs from that copy and from the base file changed after the last sync. Import keeps the
live value of that key and names it. Run export to keep the change in the base file, or delete the
key from `settings.json` to take the base value.

`t3/themes/rose-pine.json` is a Rosé Pine theme: Moon is the dark palette, and Dawn is the light
variant, so T3 follows the light or dark appearance of each client. Import copies each theme into
`~/.t3/userdata/themes`, and `defaultTheme` in the base file selects it. The file name is the theme
ID. A theme file holds only colors: `name`, `appearance`, `colors` (one color for each role), and
`variants.light`.

The server writes `settings.json` atomically and stores only the keys that differ from the
defaults, so the file is not a link. T3 keeps secrets in its own secret store, not in this file.
`keybindings.json` holds only the default bindings, so the repo does not keep it. Client-only
settings, such as the appearance and speech settings, stay in the browser storage of each client.
`t3 theme set` changes the theme of the web app that the server serves, and of the desktop app on
the same machine. A desktop app shows only the published themes of its own local environment. The
personal-macbook app runs no local backend and connects to lil-homie only, so it does not see the
themes that lil-homie publishes. Import `t3/themes/rose-pine.json` once in that app's appearance
settings. The app keeps an imported theme in its own storage.

## KVM

[kvm-pilot](https://github.com/DustinTrap/kvm-pilot) is a CLI that lets you or an agent use an
IP-KVM: it reads the screen, types, clicks, and controls power. Only the machine that reaches the
KVM uses it: the one that has `~/dotfiles/.work/kvm-pilot.zsh`. Any other machine skips the
`kvm-pilot` package. The KVM is a GL.iNet Comet on the home network. It controls a gaming PC.

- **Package:** `pypi:kvm-pilot`, in a machine-only mise config in `~/.config/mise/conf.d/`, not in
  this repo's mise config. `mise install` installs the `kvm-pilot` CLI.
- **Profile:** the `kvm-pilot` stow package links `~/.config/kvm-pilot/config.toml`. The `comet`
  profile has the Comet's address and login name, and the SSH login name for the PC.
- **SSH host:** machine-only. `~/dotfiles/.work/kvm-pilot.zsh` exports `KVM_PILOT_SSH_HOST`, the PC's
  SSH address. `.zshrc` sources it for the CLI. Without it, kvm-pilot has no SSH channel to the PC.
- **Password:** the macOS keychain, as service `kvm-pilot` and account `comet`. The password is not
  in this repo. Pass it in `KVM_PILOT_PASSWD` when you run the CLI.

To set up a machine, add the password to the keychain:

```bash
security add-generic-password -s kvm-pilot -a comet -w   # prompts for the Comet admin password
```

Agents call the `kvm-pilot` CLI directly rather than an MCP server, so no per-harness MCP
registration is necessary.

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
workspace fullscreen layout and `Option+Shift+B` balances the split.
`Ctrl+Tab` reaches the terminal app.
`Alt+Left/Right` reaches the terminal app too. zsh uses those keys to move by word.

Claude Code uses `Ctrl+L` to redraw and `Ctrl+Shift+C` to copy a selection in its transcript.

Rex loads `init.lua` from the server that owns the session. Sync these dotfiles on each Rex
server. Run `rex config reload` on that server. Keep the Rex client's Option key set to send
Alt. macOS can still take global shortcuts, such as `Ctrl+Left/Right` for Spaces if enabled.

### Spaceman setup for existing Macs

If Paneru is installed, run `paneru uninstall` to remove its launch agent, then
`nb remove paneru` to remove the formula. Quit any other window manager before starting Spaceman.
Run `scripts/install.sh` to install the desktop cask and seed Spaceman's config, then open Spaceman
and complete its setup tour. The installer seeds
`~/Library/Application Support/Spaceman/config.toml` only when there is no config there.
On a Mac with an existing Spaceman config, merge the settings you want from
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
settings, and reports the packages that differ from the lists. Edit the lists by hand for a reported
package. It changes files only: it does not commit or push.
`leave-machine --check` and the pre-commit hook fail when one of the settings files is out of date.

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
see what would change, with no change made. It updates only the programs that you chose, and it
leaves out their dependencies:

- the nanobrew formulas and casks in `.Nanobrewfile`, `.Nanobrewfile.desktop`, and
  `.work/Nanobrewfile`, and nanobrew itself. nanobrew moves a dependency when a listed program needs it.
- the mise tools, and mise itself. `minimum_release_age = "7d"` in the mise config makes both skip
  a release that is less than a week old.
- Mitos, agy, and Kiri. Each has its own installer or update command.
- the zsh plugin clones in `~/.zsh`, and this repo (a fast-forward pull, skipped when the repo has
  uncommitted changes).

It does not update Mac App Store apps, so leave those to macOS. It does not update Rex.app, because
the restart ends every session: the summary prints `rex-restart.sh --update HOST`, to run from
another Mac. It never writes into this repo.

The end of each run is a summary with one line for each family, and the steps that are left for you.
`update` exits 1 when a family failed. A warning does not change the exit code. One warning stays
until upstream fixes it:

- A formula from a tap (`leaf`, `sill`) is never upgraded. nanobrew looks it up
  by its short name in the core registry, and it once replaced the tap `leaf` with an unrelated core
  formula that has the same name. Upgrade a tap formula by hand and check `nb list --versions` after.

A Mac can also update other machines. Put one ssh host name on each line of the gitignored
`~/dotfiles/.work/update-hosts`. Then `update` runs `update --local` on each host after it finishes
here. The personal MacBook does this for lil-homie. `update --local` updates one machine only.

## Kiri

[Kiri](https://github.com/libracoder/kiri) runs local development containers.
`scripts/install-packages.sh` runs the Kiri installer on every Mac profile, and skips a Mac that has
the app. Nanobrew cannot expand the architecture in the Kiri cask URL. To run the installer by hand:

```bash
curl -fsSL https://runkiri.com/install.sh | KIRI_SKIP_SETUP=1 /bin/bash
```

Run this once to start Kiri at login and select the `kiri` Docker context:

```bash
kiri_app=/Applications/Kiri.app
[[ -d "$kiri_app" ]] || kiri_app="$HOME/Applications/Kiri.app"
ZDOTDIR="$HOME/dotfiles/.work" "$kiri_app/Contents/MacOS/kiri" setup --use --no-domains
```

`ZDOTDIR` keeps Kiri's shell setup out of the linked `.zshrc`. The dotfiles add Kiri to `PATH`.
Open a new shell. Run `docker context show` to confirm the default context.

## Mitos

[Mitos](https://mitos.computer/docs/install.html) is not in Nanobrew. `scripts/install.sh` installs it
with its own installer on every profile, and skips a machine that already has `ms`. `update`
upgrades it (see [Update programs](#update-programs)). To upgrade it by hand, run the installer again:

```sh
curl -fsSL https://mitos.computer/install.sh | sh
```

`scripts/install.sh --config-only` links the Mitos config to `~/.config/mitos`.
Open Mitos with `ms`. It is the `EDITOR` and git's editor. It uses the Rosé Pine Moon theme, and its
language servers are in `mitos/.config/mitos/languages.toml`. Mitos reloads a file that changes on
disk (see `[editor.files.reload]` in its config reference).

## Config TODOs

- Beeper config
- hiddenbar config
- setup global prettier/biome with mise

Refactor all configs to not be nested in redundant `.config`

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

## Manual list of packages

TODO:

```
cat > ~/.local/bin/osc52 <<'EOF'
#!/usr/bin/env bash
printf "\033]52;c;%s\a" "$(base64 | tr -d '\n')"
EOF
```

### CLI

This list shows the command-line tools on the desktop Mac. The source column tells you how to install each tool:

- `nanobrew core`: a line in `.Nanobrewfile`; every machine gets it
- `nanobrew desktop`: a line in `.Nanobrewfile.desktop`; only the desktop profile gets it
- `mise`: a tool in `.config/mise/config.toml`; every machine gets it, the server too
- `manual`: the installer script from the vendor (see the setup steps)

| Tool | Source | Config |
| --- | --- | --- |
| atuin | nanobrew core | `.config/atuin/config.toml` |
| bash | nanobrew core | null |
| bat | nanobrew core | `.config/bat` |
| btop | nanobrew core | `.config/btop` |
| carapace | nanobrew core | `.zshrc` |
| eza | nanobrew core | `.zshrc` |
| fd | nanobrew core | null |
| ffmpeg | nanobrew core | null |
| fzf | nanobrew core | `.zshrc` |
| gh | nanobrew core | `.config/gh/config.yml` |
| git-delta | nanobrew core | `.gitconfig` |
| grep | nanobrew core | null |
| gzip | nanobrew core | null |
| httpie | nanobrew core | null |
| jq | nanobrew core | null |
| leaf | nanobrew (`deepanshumishraa/tap` tap) | `.config/leaf/config.toml` |
| less | nanobrew core | null |
| libpq | nanobrew core | null |
| mole | nanobrew core | null |
| openssl@4 | nanobrew core | null |
| pi-coding-agent | nanobrew core | `.pi/agent` |
| pkgconf | nanobrew core | null |
| ripgrep | nanobrew core | null |
| starship | nanobrew core | `.config/starship` |
| stow | nanobrew core | `dotfiles/scripts/install.sh` |
| tree | nanobrew core | null |
| unzip | nanobrew core | null |
| vivid | nanobrew core | null |
| zoxide | nanobrew core | `.zshrc` |
| zsh-autosuggestions | nanobrew core | `.zshrc` |
| zsh-syntax-highlighting | nanobrew core | `.zsh` (theme files) |
| 1password-cli | nanobrew core | null |
| claude-code | nanobrew core | `.claude` |
| codex | nanobrew core | `.codex` |
| docker | nanobrew desktop | null |
| docker-buildx | nanobrew desktop | null |
| docker-completion | nanobrew desktop | null |
| docker-compose | nanobrew desktop | null |
| docker-credential-helper | nanobrew desktop | null |
| kanata | nanobrew desktop | `.config/kanata` |
| mas | nanobrew desktop | null |
| chromedriver | nanobrew desktop | null |
| font-monaspace | nanobrew desktop | null |
| agent-browser | mise | null |
| bun | mise | `.config/mise/config.toml` |
| duckdb | mise | `.duckdbrc` |
| fj (forgejo-cli) | mise (cargo) | `keys.json`; see [Set up the Forgejo CLI](#set-up-the-forgejo-cli) |
| gitleaks | mise | null |
| go | mise | `.config/mise/config.toml` |
| just | mise | null |
| kvm-pilot | mise (pypi) | `.config/kvm-pilot/config.toml`; see [KVM](#kvm) |
| mddog (`mdd`) | mise (GitHub releases) | `.config/mddog`, Rosé Pine Moon |
| node | mise | `.config/mise/config.toml` |
| oxfmt, oxlint | mise (npm) | null |
| pnpm | mise | `.config/mise/config.toml` |
| python | mise | `.config/mise/config.toml` |
| rust | mise | `.config/mise/config.toml` |
| shellcheck | mise | null |
| typescript | mise (npm) | null |
| typescript-language-server | mise (npm) | null |
| uv | mise | `.config/mise/config.toml` |
| yq | mise | null |
| zig | mise | `.config/mise/config.toml` |
| mise | manual | `.config/mise/config.toml` |
| Mitos (`ms`) | manual | `.config/mitos`; see [Mitos](#mitos) |
| Antigravity CLI (`agy`) | manual | `.gemini` |

`typescript-language-server`, which Mitos starts, needs the `tsserver` module that
TypeScript 7 does not ship. Its mise entry adds TypeScript 6 to the server's own `node_modules`.
A project that uses TypeScript 7 keeps its TypeScript and its `tsc --lsp`.

### Apps

This list shows the apps on the desktop Mac. The source column tells you how to install each app:

- `nanobrew`: a cask in `.Nanobrewfile.desktop`
- `mas`: a Mac App Store entry in `.Nanobrewfile.desktop`
- `Kiri installer`: `scripts/install-packages.sh` runs the installer from Kiri
- `download`: a manual download from the vendor; no package file installs it

| App | Source | Config | macOS only |
| --- | --- | --- | --- |
| 1password | nanobrew | null | |
| agentsview | nanobrew | null | |
| beeper | nanobrew | null | |
| ghostty | nanobrew | `.config/ghostty` | |
| handy | nanobrew | `dotfiles/handy/settings.json` via `scripts/handy-settings.sh` | |
| hiddenbar | nanobrew | `scripts/macos-defaults.sh` | yes |
| Kiri | Kiri installer | See [Kiri](#kiri) | yes |
| librewolf | nanobrew | `.librewolf/librewolf.overrides.cfg`, `dotfiles/librewolf` | |
| sill | nanobrew (`saffsanity/sill` tap) | `scripts/macos-defaults.sh` | yes |
| Spaceman | nanobrew desktop (`anomaly-spaceman`) | `dotfiles/spaceman/config.toml` via `scripts/install.sh` | yes |
| spotify | nanobrew | null | |
| syncthing-app | nanobrew | null | |
| t3-code | nanobrew | `dotfiles/t3` via `scripts/t3-settings.sh` | |
| tinycast | nanobrew | `dotfiles/tinycast` | yes |
| vorssaint | nanobrew | `dotfiles/vorssaint/settings.plist` | yes |
| Zed | nanobrew | `.config/zed` | |
| zoom | nanobrew | null | |
| Equinox | mas | null | yes |
| Pandan | mas | null | yes |
| Tailscale | mas | null | |
| Xcode | mas | null | yes |
| Rex | download (`Rex.dmg`) | `.config/rex`, `dotfiles/rex/settings.json` via `scripts/rex-settings.sh` | |
| balenaEtcher | download | null | |
| freewrite | download | null | |
| Google Chrome | download | null | |
| Mullvad VPN | download | null | |
| Signal | download | null | |
| Steam | download | null | |
| VIA | download | null | |
| VLC | download | null | |
