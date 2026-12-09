# Dotfiles Setup

## Profiles

The gitignored `.work/profile` file selects what a machine gets. A machine without the file is
`desktop`.

| Profile | Packages | Stow packages |
| --- | --- | --- |
| `desktop` | `.Nanobrewfile`, `.Nanobrewfile.desktop`, Kiri, Mitos, fx, and agy | all of them |
| `server` (a Mac server) | `.Nanobrewfile`, Kiri, Mitos, fx, and agy | all except kanata, librewolf, paneru, and zed |
| `infra` (a Linux server) | `.Nanobrewfile` without the casks and the macOS-only formulas | as `server`, and also not ghostty, antigravity, claude, fx, kvm-pilot, or opencode |
| `work` (the Pillar laptop) | as `desktop` | all of them |

`infra` is for a Linux server that runs services.
It gets no agent config: no Antigravity, Claude Code, opencode, fx, or T3 Code settings, no skills, and no MCP servers.
Agents run on the Mac server or a laptop and reach the Linux server through Rex.
Linux supports only `infra`.
`MACOS_ONLY` in `scripts/nanobrew-list.sh` lists the formulas that Linux skips.
`DESKTOP_ONLY`, `AGENT_ONLY`, and `MACOS_ONLY` in `scripts/install.sh` select the stow packages.

`work` is for the Pillar work laptop.
Claude Code keeps its own commit trailer there, without the shared agent identity.
The Pillar repo's own agent sync (`.scratch/agents/sync --laptop`) adds its skills, MCP server, and traces on top.
The Pillar link wins when a skill name is in both repos, and `scripts/link-agents.sh` skips it.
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
each line. A name can be a full name (`anomalyco/tap/opencode-v2`), a short name (`opencode-v2`), a
Mac App Store app name, or an installer in `scripts/install-packages.sh` (`agy`, `fx`, `kiri`, or
`mitos`). For example, the Pillar laptop skips `codex`, `opencode-v2`, and `agy`.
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
- `mddog`: mise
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
8. Launch the apps that add themselves to the login items: Hidden Bar, Pandan, Handy,
   Syncthing, Tinycast, and Vorssaint. Run `paneru install` to add the Paneru launch agent, then
   `paneru start`, and give Paneru Accessibility access when macOS asks. Paneru stops with an
   error until "Displays have separate Spaces" is on; `scripts/macos-defaults.sh` turns it on, and
   it applies after step 12.
9. Set up Tinycast: Settings > Backup > Import, and pick `tinycast/settings.tinycast`. It restores
   the settings, hotkeys (Cmd+Space), quicklinks, and the custom commands that run
   `tinycast/commands`, with Show confirmation on. `tinycast/quicklinks.json` is a readable copy of
   the quicklinks; do not import it too, or the quicklinks appear twice.
10. Set up Vorssaint: Settings > Backup > Import settings…, and pick `vorssaint/settings.plist`.
    Vorssaint restarts with the CPU temperature readout, Fan Control, and Keep Awake. Tinycast and
    Paneru do the launcher, clipboard, and window jobs.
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

Antigravity, Claude Code, opencode, and fx have shared settings in this repo.

- **Instructions:** two files in `.agents/instructions/`. `constitution.md` is the
  [Clanker Constitution](https://github.com/kenn-io/constitution), and `writing.md` is the
  [ASD-STE100 writing rules](https://gist.github.com/toppa/bf7ff49d6fc44fd4fc3337248f8f2a7e). Both
  are copies with local edits, recorded in `.agents/vendored-files.jsonc`. Another repo maintains
  them, merges upstream's changes, and publishes them here, so an edit here is lost at the next
  publish. `claude/.claude/CLAUDE.md` imports both through `~/.claude/agent-instructions`, a link
  that `scripts/link-agents.sh` makes. `antigravity/.gemini/AGENTS.md` inlines the same two files.
  opencode loads the same folder (see
  [Shared instruction and skill discovery](#shared-instruction-and-skill-discovery)).
- **Skills:** `.agents/skills/`. `scripts/link-agents.sh` links each skill into `~/.claude/skills/`
  for Claude Code, opencode, and Antigravity. The skills are copies, published here the same way as
  the instructions and recorded in `.agents/vendored-skills.jsonc`. Claude Code also syncs the
  claude.ai account skills (xlsx, pptx, and others) into `~/.claude/skills/synced/`. None of the
  harnesses shows them to the model (see [opencode plugins](#opencode-plugins) and
  [Antigravity settings](#antigravity-settings)).
- **Local sources:** the gitignored `.work/agent-sources` file changes the material on one machine.
  It adds skill folders before `.agents/skills/`, and it can replace the instructions folder. Use
  it to try a change before it is published here, or to add the skills that another checkout owns.
  The comment at the top of `scripts/link-agents.sh` gives the format. To go back to the published
  copies, remove the file and run the script again.
- **Global skill opt-out:** Create the empty file `~/dotfiles/.work/no-global-skills`. Run
  `scripts/link-agents.sh` to remove the global skill links that dotfiles still owns. The script
  keeps the instructions link, project skills, and links from other tools. Remove the file to
  enable global skill links again. Run `scripts/link-agents.sh` after the change.
- **Settings:** each agent writes its own keys to its settings file, so the file is not a link.
  `scripts/antigravity-settings.sh`, `scripts/claude-settings.sh`, `scripts/codex-settings.sh`,
  `scripts/opencode-settings.sh`, and `scripts/fx-settings.sh` merge the base files into it.
  `scripts/t3-settings.sh` does the same for the T3 Code server (see [T3 Code settings](#t3-code-settings)).

### Antigravity settings

The `antigravity` stow package links the shared global rules, hooks, and CLI status line:

- `~/.gemini/AGENTS.md`: inlines `constitution.md` and `writing.md` from `~/.claude/agent-instructions`.
- `~/.gemini/config/hooks/session-start.sh`: runs on `SessionStart` to inject Rex terminal context,
  `$AGENT_INSTRUCTIONS_FILE` when set, and the agent identity (`<model>+agy@<host>`).
- `~/.gemini/antigravity-cli/statusline.sh`: renders model, path and git branch, context usage, and
  quota left across row 1, plus a dim `stopped at HH:MM` row while idle.

`scripts/antigravity-settings.sh` merges the JSON files that Antigravity owns:

- `~/.gemini/config/skills.json`: loads `~/.claude/skills` and excludes `synced`.
- `~/.gemini/config/hooks.json`: registers the `dotfiles-session-start` hook.
- `~/.gemini/antigravity-cli/settings.json`: merges `antigravity/.gemini/antigravity-cli/settings.base.json`
  (sandboxed auto mode without prompts, fullscreen alt-screen mode, no tips or surveys, custom status line).
- `~/.gemini/antigravity-cli/keybindings.json`: merges `antigravity/.gemini/antigravity-cli/keybindings.base.json`
  (`Ctrl+-` undo and `Ctrl+.` redo to match opencode).

Run `scripts/install.sh --config-only` or `scripts/antigravity-settings.sh` after a change to the
base file. Base keys win, local keys stay, and a changed file gets a timestamped backup.

### Codex CLI

The `codex` package supplies shared defaults, hooks, and the custom status line for the CLI.
`scripts/codex-settings.sh` merges `codex/.codex/config.base.toml` into `~/.codex/config.toml`
(preserving project trust and local settings) and merges the managed `SessionStart` hooks into
`~/.codex/hooks.json` (Rex context and `codex/.codex/hooks/agent-identity.sh`). The merge needs
Python 3.11 or later. Codex runs with `sandbox_mode = "workspace-write"` and
`approval_policy = "never"`, and recognizes project `CLAUDE.md` files when `AGENTS.md` is absent.
The custom status line (`codex/.codex/statusline.py`) matches Claude Code's colors and layout, and
adds a dim `stopped at HH:MM` row while idle. Restart Codex after a settings or status line change.

`scripts/link-agents.sh` links the shared skills into `~/.agents/skills` for Codex and generates
`~/.codex/AGENTS.md` from the selected shared instruction source. Run the script again after
changing those instructions. It leaves existing files and skills it does not own in place.


### opencode and fx settings

The base files capture the shared harness preferences:

| Base file | Live file | What it holds |
| --- | --- | --- |
| `opencode/.config/opencode/opencode.base.json` | `~/.config/opencode/opencode.json` | The opencode server: the shared instructions |
| `opencode/.config/opencode/cli.base.json` | `~/.config/opencode/cli.json` | The opencode terminal client: theme, tabs, diffs, auto-accept |
| `fx/.fx/settings.base.json` | `~/.fx/settings.json` | fx: Codex `gpt-6.1-terra` with high effort |

opencode keeps its selected model in its own state, not in a settings file.
The installer applies these settings on desktop, server, and work profiles, but not infra.

Edit the base files. Run `scripts/install.sh --config-only`, or apply only these settings:

```bash
scripts/opencode-settings.sh
scripts/fx-settings.sh
```

Both scripts merge nested objects with the base keys winning, retain unlisted machine-local
keys, and back up changed files. Repeating the merge without changes does not rewrite the file.
The live files remain writable regular files. Settings changed in the harness are not
automatically captured in the base files. Credentials, sessions, history, databases, and caches
stay outside the repo. Sign in on each machine with `opencode auth` and `fx login codex`. These
scripts configure installed harnesses; they do not install the binaries.

opencode v2 runs a background service (`opencode service`) that every terminal client shares.
After a change to the settings or a plugin, run `opencode reload`.
A new plugin folder needs `opencode service restart`, which ends the sessions that run.

#### opencode plugins

`opencode/.config/opencode/plugins/` holds the plugins. opencode loads each folder in
`~/.config/opencode/plugins/`, but it skips a server plugin file that is a link. Thus stow skips the
plugins (`opencode/.stow-local-ignore`), and `scripts/opencode-settings.sh` links each plugin
folder. `scripts/install.sh` removes a link whose folder is gone.

The `agent-context` plugin has two parts:

- `server.ts` runs in the shared server. It gives the agent its identity
  (see [Agent identity](#agent-identity)). It also holds the first prompt of each new root session
  for at most 250 ms, until the entries from `tui.ts` exist. It also removes the synced claude.ai
  skills: Claude Code reads only the folders directly in `~/.claude/skills`, but opencode searches
  six folders deep and finds `synced/<account>/<skill>`. A policy cannot remove them, because it
  matches skill IDs, and the account skills change.
- `tui.ts` runs in each terminal client, so it knows the pane. It adds the Rex context (see
  [Rex support in opencode](#rex-support-in-opencode)) and records the session for
  [Rex resume](#rex-resume). It also adds the text of the file in `$AGENT_INSTRUCTIONS_FILE`,
  because opencode has no option for extra system text. A launcher sets that variable.

Each part of the context from `tui.ts` is an instruction entry on the session. An entry that
changes reaches the model at its next step. A subagent's session gets no entries from `tui.ts`.

The `status-footer` plugin replaces the omp status line and stop time. It adds two things:

- **The footer row**, after opencode's own `cwd:branch`: the context that remains, and the five-hour
  and weekly quota that remains for the provider of the selected model, with the time to each
  reset. Example: `· 62% ctx left · 5h 71% (2h10m)  7d 38% (3d4h)`. opencode already shows the
  model, the thinking level, and the branch.
- **The row above the input**: `stopped at HH:MM`, the time that the last turn ended, with the date
  when it is not today. Use it to tell whether the provider prompt cache has likely expired.
  opencode has no place under each reply, so earlier turns show no time.

`?` means unknown, `~` marks a value older than 10 minutes, and a passed reset shows `? (now)`. The
quota takes the theme's warning color at 20% or less, and its info color at 50% or less. The quota sources:

| Provider | Source | Credentials |
| --- | --- | --- |
| `openai` (a ChatGPT sign-in) | The Codex rate-limit WebSocket frames and `x-codex-*` headers on each model response | None |
| `claude-agent` | The Claude Agent SDK rate-limit event that opencode keeps on each step (`native.rateLimit.unifiedWindows`) | None |
| `opencode-go` | opencode's usage-limits call, once a minute while a Go model is selected | opencode's own. It needs an OpenCode Console sign-in (`/connect`) in the workspace of the Go subscription. A Go API key alone gives `?`. |

The server part (`server.ts`) keeps the newest value of each window in the plugin storage, so the
values survive a server restart. The TUI part (`tui.ts`) reads them through the RPC in `rpc.ts`.
openai and claude-agent quota update only on model responses. After a long pause, the values show
`~` until the next reply.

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

### Shared instruction and skill discovery

`opencode.base.json` sets `instructions` to `~/.claude/agent-instructions/*.md`, the folder that
`scripts/link-agents.sh` links. opencode also reads `~/.claude/CLAUDE.md` when there is no
`~/.config/opencode/AGENTS.md`, but it does not follow the `@` imports in that file. Without
the `instructions` setting, opencode gets only the two import lines.

opencode reads skills from `~/.claude/skills` and `~/.agents/skills`, so the links that
`scripts/link-agents.sh` makes need no second copy. Project-root `AGENTS.md` and `CLAUDE.md` work
too. In each folder, `AGENTS.md` wins when both names exist.

### Rex support in opencode

`rex skill setup` installs the Rex skill for opencode in `~/.agents/skills/rex`. Rex has no startup
hook for opencode, because opencode has no command hooks. `rex skill status` reports the hook as
`unsupported`.

The `agent-context` plugin does the work of that hook. In a Rex pane, `tui.ts` runs
`rex __internal session-start --agent opencode` and adds its text to each root session that the
pane shows. The text holds the pane's own `REX_SESSION` and `REX_BLOCK`, and the rule to name the
Rex session. Subagents do not get it, so they do not rename the parent's Rex session.

The background server's environment holds the IDs of the pane that started the service. Thus the
server part never reads Rex IDs from its environment. Each client sends its own environment to
the shell tool, so `$REX_SESSION` and `$REX_BLOCK` in the agent's commands belong to its pane.

opencode v2 reports its state to Rex itself with
[OSC 7501 program status](https://www.superlogical.com/rex/docs/build/program-status.md)
(`app=opencode`). Rex's activity indicators need no adapter.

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

Each agent uses one identity, `<model>+<harness>@<host>`, for example
`opus-5-5+claude@personal-macbook` or `gpt-6.1-sol+opencode@personal-macbook`.
The model is the model ID in lowercase, without a provider prefix, a `claude-` prefix, or a `[1m]` suffix.
The host is the Tailscale machine name, such as `personal-macbook`, from `scripts/tailnet-name.sh`.
The `+` separator is valid in an email address, and no model ID uses it.

You are the commit author.
The agent ends each commit message with `Co-Authored-By: <identity> <<identity>>`.
Claude Code's own trailer is off (`attribution.commit` is empty in `settings.base.json`).
The `work` profile keeps each harness's own commit trailer without this identity or its hook.

The SessionStart hook `claude/.claude/hooks/agent-identity.sh` reads the session model.
It writes `AGENT_IDENTITY` to `$CLAUDE_ENV_FILE`, so every Bash command gets it, also in subagents.
It also gives Claude the trailer rule as session context.
A `/model` switch keeps the identity of the session start.
`claude -p` has no session model, so the hook takes the `--model` value (an alias such as `haiku`).
Without a model, the hook keeps the fallback in `AGENT_IDENTITY` from `scripts/claude-settings.sh`.
The fallback is `<model setting>+claude@<host>`.

In opencode, the `server.ts` part of the `agent-context` plugin adds the identity and the trailer
rule to each model request. It takes the model from the request, so a model switch changes the
identity at once. opencode does not set `AGENT_IDENTITY` in the shell.

In Antigravity, the `SessionStart` hook `antigravity/.gemini/config/hooks/session-start.sh` reads
`modelName` from the hook payload and injects `<model>+agy@<host>` and the trailer rule as a
session system message. It does not set `AGENT_IDENTITY` in the shell.

In Codex, the `SessionStart` hook `codex/.codex/hooks/agent-identity.sh` reads the model from the
hook payload or `~/.codex/config.toml` and injects `<model>+codex@<host>` and the trailer rule via
`additionalContext`. It does not set `AGENT_IDENTITY` in the shell.

## Keyboard shortcuts

| Layer | Keys |
| --- | --- |
| macOS | System shortcuts, such as `Cmd+Tab` to switch apps |
| Paneru | `Meh` (`Ctrl+Option+Shift`) and `Hyper` (`Meh+Cmd`), with the existing Kanata key |
| Rex and Ghostty | `Cmd` shortcuts for panes, tabs, and terminal scrollback |
| zsh, OpenCode, Claude Code, and Mitos | `Ctrl`, `Alt` (`Option` on Mac), and app-specific sequences |

Rex and Ghostty use `Cmd+Ctrl+h/j/k/l` to focus panes. Use `Cmd+Shift+[` or
`Cmd+Shift+]` to switch their tabs. Rex uses `Cmd+Ctrl+Up/Down` to move a tab.
`Cmd+Option+Shift+F` opens a floating Rex pane. In Paneru, `Hyper+1` moves a window to the first column.
`Ctrl+Tab` reaches the terminal app, so it can switch tabs inside OpenCode.
`Alt+Left/Right` reaches the terminal app too. zsh uses those keys to move by word.

In OpenCode, `Ctrl+X f` finds text in a session. `Ctrl+Alt+A` selects the prompt.
`Ctrl+-` undoes an edit. `Ctrl+.` redoes an edit. `Ctrl+Alt+L` changes the layout
of the shortcut panel. `Ctrl+Alt+V` toggles its preview of the next keys in a sequence.
Claude Code uses `Ctrl+L` to redraw and `Ctrl+Shift+C` to copy a selection in its transcript.

Rex loads `init.lua` from the server that owns the session. Sync these dotfiles on each Rex
server. Run `rex config reload` on that server. Keep the Rex client's Option key set to send
Alt. macOS can still take global shortcuts, such as `Ctrl+Left/Right` for Spaces if enabled.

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

**opencode resumes through this repo**, because it does not report to Rex yet. Rex resume runs
`opencode --session <ID>` in each restored pane that ran opencode when the server stopped. The turn
that the stop cut off does not continue. Other programs, and processes that the agent started,
such as background shells, do not come back. It has two parts, and needs no daemon:

1. **Record:** `tui.ts` in the `agent-context` plugin writes `~/.local/state/rex-resume/<REX_BLOCK>`.
   The file holds the session ID, the directory, an empty transcript field, and the agent
   (`opencode`), separated by tabs. It records the root session that the pane shows, each time the
   pane shows another session. `opencode run` does not record.
2. **Resume:** `zsh/.zsh/rex-resume.zsh`, which `.zshrc` loads, does three things in a Rex pane:
   - At each prompt, it removes the pane's file. A prompt means that opencode no longer runs in
     the pane. A server stop ends the shell before its next prompt, so the file stays.
   - In a new login shell, it reads the pane's file and removes it. At the first prompt, it runs
     `opencode --session <ID>`, after a `cd` to the recorded directory if the shell is in another
     directory. Rex restores each pane under its old ID, so the file names the restored pane.
   - In a new login shell, it deletes files older than 30 days, which panes closed while opencode
     ran leave behind. It ignores a file that names no agent, because the old Claude Code hook wrote it.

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

Run `update` to bring the programs that these dotfiles install up to date. Run `update --check` to
see what would change, with no change made. It updates only the programs that you chose, and it
leaves out their dependencies:

- the nanobrew formulas and casks in `.Nanobrewfile`, `.Nanobrewfile.desktop`, and
  `.work/Nanobrewfile`, and nanobrew itself. nanobrew moves a dependency when a listed program needs it.
- the mise tools, and mise itself. `minimum_release_age = "7d"` in the mise config makes both skip
  a release that is less than a week old.
- Mitos, fx, agy, and Kiri. Each has its own installer or update command.
- the zsh plugin clones in `~/.zsh`, and this repo (a fast-forward pull, skipped when the repo has
  uncommitted changes).

It does not update Mac App Store apps, so leave those to macOS. It does not update Rex.app, because
the restart ends every session: the summary prints `rex-restart.sh --update HOST`, to run from
another Mac. It never writes into this repo.

The end of each run is a summary with one line for each family, and the steps that are left for you.
`update` exits 1 when a family failed. A warning does not change the exit code. Two warnings stay
until upstream fixes them:

- nanobrew cannot check `opencode-v2` and `mddog` (nanobrew issue 549, a tap formula with a Git tag).
- A formula from a tap (`leaf`, `mddog`, `opencode-v2`, `sill`) is never upgraded. nanobrew looks it up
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
| mddog (`mdd`) | nanobrew (`qu8n/tap` tap) on macOS, mise on Linux | `.config/mddog`, Rosé Pine Moon |
| mole | nanobrew core | null |
| openssl@4 | nanobrew core | null |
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
| codex | nanobrew core | `.codex`; see [Codex CLI](#codex-cli) |
| opencode-v2 (`anomalyco/tap`) | nanobrew core, macOS only | `.config/opencode`; see [Agents](#agents) |
| docker | nanobrew desktop | null |
| docker-buildx | nanobrew desktop | null |
| docker-completion | nanobrew desktop | null |
| docker-compose | nanobrew desktop | null |
| docker-credential-helper | nanobrew desktop | null |
| kanata | nanobrew desktop | `.config/kanata` |
| mas | nanobrew desktop | null |
| paneru | nanobrew desktop | `.config/paneru/paneru.toml` |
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
| Antigravity CLI (`agy`) | manual | `.gemini`; see [Antigravity settings](#antigravity-settings) |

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
