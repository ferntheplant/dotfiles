autoload -U compinit
compinit

# mise installs hx with its runtime (themes, grammars) next to the binary
export EDITOR="hx"
export STARSHIP_CONFIG="$HOME/.config/starship/starship.toml"

[[ ":$PATH:" != *":/opt/nanobrew/prefix/bin:"* ]] && path+=("/opt/nanobrew/prefix/bin")
[[ ":$PATH:" != *":/opt/homebrew/bin:"* ]] && path+=("/opt/homebrew/bin")
[[ ":$PATH:" != *":$HOME/.local/bin:"* ]] && path+=("$HOME/.local/bin")
[[ ":$PATH:" != *":$HOME/.bun/bin:"* ]] && path+=("$HOME/.bun/bin")
[[ -d "$HOME/.kiri/bin" && ":$PATH:" != *":$HOME/.kiri/bin:"* ]] && path+=("$HOME/.kiri/bin")
export PATH

alias l="eza -a --long --header --tree --level=2 --icons --no-user --git --ignore-glob='.git|*node_modules*' --time-style='relative' --no-permissions --modified"
alias l1="l --level=1 --time-style='+%y-%m-%d %H:%M'"
alias g="git"
alias bathelp="bat --plain --language=help"
alias -g -- --help='--help 2>&1 | bathelp'
alias zm="zmx"
alias ghch="gh pr checks --watch"
alias ghgr="gh pr comment -b '@greptile review'"
alias ghpr="gh pr create --fill"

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

# Function to capture command start time
preexec() {
  date "+%m/%d %H:%M:%S" >~/.cache/starship_command_time
  STARSHIP_COMMAND_START_SECONDS=$(date +%s)
  export STARSHIP_COMMAND_START_SECONDS
}

# Function to check if command was long-running
precmd() {
  if [[ -n $STARSHIP_COMMAND_START_SECONDS ]]; then
    local end_seconds
    end_seconds=$(date +%s)
    local duration
    duration=$((end_seconds - STARSHIP_COMMAND_START_SECONDS))

    # Only keep the timestamp for commands running longer than 3 seconds
    if [[ duration -lt 3 ]]; then
      rm -f ~/.cache/starship_command_time
    fi

    unset STARSHIP_COMMAND_START_SECONDS
  fi
}

source "$HOME/dotfiles/scripts/zsh-functions/loader"

# Only run theme update if not in Cursor and starship config exists
if [[ -f "$HOME/.config/starship/starship.toml" ]]; then
  # Check multiple ways to detect Cursor to be more robust
  if [[ "$TERM_PROGRAM" != "cursor" ]] && \
     [[ -z "$CURSOR_SESSION" ]] && \
     [[ "$(ps -o comm= -p $PPID 2>/dev/null)" != *"cursor"* ]]; then
    if grep -q 'palette = "rose-pine-dawn"' "$HOME/.config/starship/starship.toml"; then
      theme 'light'
    else
      theme 'dark'
    fi
  fi
fi

eval "$(mise activate zsh)"
eval "$(mise hook-env)"
eval "$(fzf --zsh)"
eval "$(zoxide init zsh)"
eval "$(starship init zsh)"

# Accept Alt+arrow directly for word movement in the shell.
bindkey -M emacs $'\e[1;3D' backward-word
bindkey -M emacs $'\e[1;3C' forward-word

# Only load async renderers if not in SSH session
if [[ -z "$SSH_CONNECTION" ]]; then
  export CARAPACE_BRIDGES='zsh,bash,inshellisense' # optional
  # zstyle ':completion:*' format $'\e[3m\e[38;2;220;138;120m[ Completing %d ]\e[0m'
  source <(carapace _carapace)
  eval "$(atuin init zsh --disable-up-arrow)"
  source "$HOME/.zsh/fzf-tab/fzf-tab.plugin.zsh"
  source "/opt/nanobrew/prefix/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi

source "/opt/nanobrew/prefix/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"

# Rex resume: run Claude Code again in a pane that Rex restored after its server stopped
source "$HOME/.zsh/rex-resume.zsh"

if command -v zmx &> /dev/null; then
  eval "$(zmx completions zsh)"
fi

zms() {
  local display output query key selected session_name rc tries

  while true; do
    display=$(zmx list 2>/dev/null | awk '
      {
        name=pid=clients=dir=""
        for (i = 1; i <= NF; i++) {
          split($i, kv, "=")
          if (kv[1] == "name") name=kv[2]
          if (kv[1] == "pid") pid=kv[2]
          if (kv[1] == "clients") clients=kv[2]
          if (kv[1] == "start_dir") dir=kv[2]
        }
        printf "%-20s  pid:%-8s  clients:%-2s  %s\n", name, pid, clients, dir
      }
    ')

    output=$(
      { [[ -n "$display" ]] && echo "$display"; } | fzf \
        --print-query \
        --expect=ctrl-n,ctrl-x \
        --height=80% \
        --reverse \
        --prompt="zmx> " \
        --header="Enter: select | Ctrl-N: create new | Ctrl-X: kill hovered" \
        --preview='zmx history {1} --vt' \
        --preview-window=right:60%:follow \
        --bind='ctrl-j:down,ctrl-k:up'
    )

    rc=$?

    query=$(echo "$output" | sed -n '1p')
    key=$(echo "$output" | sed -n '2p')
    selected=$(echo "$output" | sed -n '3p')

    if [[ "$key" == "ctrl-x" ]]; then
      if [[ -n "$selected" ]]; then
        session_name=$(echo "$selected" | awk '{ print $1 }')
        zmx kill "$session_name" --force || zmx kill "$session_name"
        tries=0
        while (( tries < 40 )) && zmx list 2>/dev/null | awk -v n="$session_name" '
          {
            for (i = 1; i <= NF; i++) {
              split($i, kv, "=")
              if (kv[1] == "name" && kv[2] == n) exit 0
            }
          }
          END { exit 1 }
        '; do
          sleep 0.05
          (( tries++ ))
        done
      fi
      continue
    fi

    if [[ "$key" == "ctrl-n" && -n "$query" ]]; then
      session_name="$query"
    elif [[ $rc -eq 0 && -n "$selected" ]]; then
      session_name=$(echo "$selected" | awk '{ print $1 }')
    elif [[ -n "$query" ]]; then
      session_name="$query"
    else
      return 130
    fi

    zmx attach "$session_name"
    return
  done
}

# Vite+ bin (https://viteplus.dev); the installer used both locations over time
for f in "$HOME/.vite-plus/env" "$HOME/.config/vite-plus/env"; do
  [[ -f "$f" ]] && { . "$f"; break; }
done

# Machine-only config (work env, aliases) from the gitignored ~/dotfiles/.work/
for f in "$HOME"/dotfiles/.work/*.zsh(N); do source "$f"; done

