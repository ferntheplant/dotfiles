# compinit -C skips the security scan and the dump check. Do the full check once each day.
zmodload -F zsh/stat b:zstat
zmodload zsh/datetime
autoload -Uz compinit
zstat -A _zcompdump_mtime +mtime -- "${ZDOTDIR:-$HOME}/.zcompdump" 2>/dev/null
if (( EPOCHSECONDS - ${_zcompdump_mtime:-0} > 86400 )); then
  compinit
else
  compinit -C
fi
unset _zcompdump_mtime

export EDITOR="ms"
export STARSHIP_CONFIG="$HOME/.config/starship/starship.toml"

[[ -d "/opt/homebrew/bin" && ":$PATH:" != *":/opt/homebrew/bin:"* ]] && path+=("/opt/homebrew/bin")
[[ -d "/home/linuxbrew/.linuxbrew/bin" && ":$PATH:" != *":/home/linuxbrew/.linuxbrew/bin:"* ]] && path+=("/home/linuxbrew/.linuxbrew/bin")
[[ ":$PATH:" != *":$HOME/.local/bin:"* ]] && path+=("$HOME/.local/bin")
[[ -d "$HOME/.kiri/bin" && ":$PATH:" != *":$HOME/.kiri/bin:"* ]] && path+=("$HOME/.kiri/bin")
export PATH

alias l="eza -a --long --header --tree --level=2 --icons --no-user --git --ignore-glob='.git|*node_modules*' --time-style='relative' --no-permissions --modified"
alias l1="l --level=1 --time-style='+%y-%m-%d %H:%M'"
alias g="git"
# agy has no setting that skips its permission prompts
alias agy="agy --dangerously-skip-permissions"
alias bathelp="bat --plain --language=help"
alias -g -- --help='--help 2>&1 | bathelp'

lat() {
  local arg target="" missing=""
  local after_options=false
  for arg in "$@"; do
    if [[ "$arg" == -- && "$after_options" == false ]]; then
      after_options=true
    elif [[ "$after_options" == false && "$arg" == -* ]]; then
      continue
    elif [[ -f "$arg" || -d "$arg" ]]; then
      target="$arg"
      break
    else
      missing="$arg"
    fi
  done

  if [[ -z "$target" && -n "$missing" ]]; then
    print -u2 "lat: not a file or directory: $missing"
    return 1
  elif [[ -z "$target" || -d "$target" ]]; then
    l1 "$@"
  else
    bat "$@"
  fi
}

# Claude Code: subagents do not write progress summaries, which cost tokens
export CLAUDE_CODE_DISABLE_AGENT_PROGRESS_SUMMARIES=1

# Antigravity CLI reads the auto-compaction window at launch.
export AGY_CLI_AUTO_COMPACT_OVERRIDE=490000

# These hooks use zsh built-ins only, so they start no process after each command.
zmodload zsh/datetime
zmodload -Fm zsh/files 'b:zf_rm'

# Function to capture command start time
preexec() {
  local started
  strftime -s started "%m/%d %H:%M:%S" $EPOCHSECONDS
  print -r -- "$started" >~/.cache/starship_command_time
  export STARSHIP_COMMAND_START_SECONDS=$EPOCHSECONDS
}

# Function to check if command was long-running
precmd() {
  if [[ -n $STARSHIP_COMMAND_START_SECONDS ]]; then
    # Only keep the timestamp for commands running longer than 3 seconds
    if (( EPOCHSECONDS - STARSHIP_COMMAND_START_SECONDS < 3 )); then
      zf_rm -f ~/.cache/starship_command_time
    fi

    unset STARSHIP_COMMAND_START_SECONDS
  fi
}

source "$HOME/dotfiles/scripts/zsh-functions/loader"

# mise activate embeds PATH into its output, so key the cache on PATH too.
cached-init -e PATH mise mise activate zsh
# These init scripts come from a cache. See scripts/zsh-functions/cached-init.
cached-init fzf fzf --zsh
cached-init zoxide zoxide init zsh
cached-init starship starship init zsh

# Accept Alt+arrow directly for word movement in the shell.
bindkey -M emacs $'\e[1;3D' backward-word
bindkey -M emacs $'\e[1;3C' forward-word

# zsh-defer runs the commands after the first prompt appears, in the order given here.
# fzf-tab loads before autosuggestions, and syntax highlighting loads last.
source "$HOME/.zsh/zsh-defer/zsh-defer.plugin.zsh"

# Only load async renderers if not in SSH session
if [[ -z "$SSH_CONNECTION" ]]; then
  export CARAPACE_BRIDGES='zsh,bash,inshellisense' # optional
  zsh-defer cached-init -e CARAPACE_BRIDGES carapace carapace _carapace
  zsh-defer cached-init -d "$HOME/.config/atuin/config.toml" atuin atuin init zsh --disable-up-arrow
  zsh-defer source "$HOME/.zsh/fzf-tab/fzf-tab.plugin.zsh"
  zsh-defer source "$HOME/.zsh/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi

zsh-defer source "$HOME/.zsh/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
# Highlight colors: Rosé Pine Moon at startup. `theme light` and `theme dark` switch them later.
zsh-defer source "$HOME/.zsh/rose_pine_moon-zsh-syntax-highlighting.zsh"

# Cubby worker credential placeholders (written by cubby server inside workers).
[[ -r "$HOME/.config/cubby/harness.env" ]] && source "$HOME/.config/cubby/harness.env"

# Machine-only config (work env, aliases) from the gitignored ~/dotfiles/.work/
for f in "$HOME"/dotfiles/.work/*.zsh(N); do source "$f"; done
