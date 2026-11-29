# Rex resume: run opencode again in a Rex pane that Rex restored after its server stopped (see
# "Rex resume" in ~/dotfiles/README.md).
#
# Rex servers from preview.25 on resume Claude Code themselves (Rex "Session Restore"), so this
# file does nothing for Claude Code. It resumes opencode, because opencode does not report to Rex yet.
#
# opencode writes ~/.local/state/rex-resume/<REX_BLOCK> while it runs in the pane, with its
# agent-context plugin. The file holds the session ID, the directory, an empty transcript field,
# and the agent, separated by tabs.
#
# - When the shell prompt comes back, opencode no longer runs in the pane, so the shell removes
#   the file. A server stop ends the shell too, so the file stays.
# - Rex restores each pane under its old ID, with a new login shell. If that shell finds the file,
#   it types `opencode --session <ID>` at its first prompt and runs it.
#   The turn that the stop cut off does not continue.

[[ -n "$REX_BLOCK" ]] || return 0

typeset -g _rex_resume_file="${XDG_STATE_HOME:-$HOME/.local/state}/rex-resume/$REX_BLOCK"
typeset -g _rex_resume_command=""

_rex_resume_forget() {
  [[ -e "$_rex_resume_file" ]] && rm -f -- "$_rex_resume_file"
}

_rex_resume_run() {
  autoload -Uz add-zle-hook-widget
  add-zle-hook-widget -d line-init _rex_resume_run
  [[ -n "$_rex_resume_command" ]] || return 0
  BUFFER="$_rex_resume_command"
  _rex_resume_command=""
  zle .accept-line
}

# Only the login shell that Rex starts in a restored pane resumes. A nested shell does not.
if [[ -o login && -o interactive ]]; then
  # Files from panes that closed while opencode ran stay behind. Delete the old ones.
  command find "${_rex_resume_file:h}" -type f -mtime +30 -delete 2>/dev/null
  if [[ -f "$_rex_resume_file" ]]; then
    IFS=$'\t\t' read -r _rex_resume_id _rex_resume_dir _rex_resume_transcript _rex_resume_agent <"$_rex_resume_file"
    rm -f -- "$_rex_resume_file"
    # A file with no agent came from the old Claude Code hook, which Rex's own resume replaced.
    if [[ "$_rex_resume_agent" == opencode && "$_rex_resume_id" =~ '^[[:alnum:]_-]+$' ]]; then
      _rex_resume_command="opencode --session $_rex_resume_id"
      if [[ -n "$_rex_resume_dir" && "$_rex_resume_dir" != "$PWD" ]]; then
        _rex_resume_command="cd ${(q)_rex_resume_dir} && $_rex_resume_command"
      fi
      autoload -Uz add-zle-hook-widget
      zle -N _rex_resume_run
      add-zle-hook-widget line-init _rex_resume_run
    fi
    unset _rex_resume_id _rex_resume_dir _rex_resume_transcript _rex_resume_agent
  fi
fi

autoload -Uz add-zsh-hook
add-zsh-hook precmd _rex_resume_forget
