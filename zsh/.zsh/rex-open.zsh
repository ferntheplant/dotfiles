# Rex links: make the file links that ripgrep and delta print in a Rex pane open the file in Rex.
# See "Rex links" in ~/dotfiles/README.md.
#
# The links use the scheme rex-open://. RexOpen.app (scripts/rex-open-app.sh) claims that scheme on a
# Mac, and it passes a clicked link to scripts/rex-open. The link names this pane ($REX_BLOCK) and
# its host, so the file opens in a new tab of this pane's session, even when the Rex app runs on
# another machine. A tool that does not take its own link format (eza, ls, and compilers print
# plain file:// links) is not covered. Run `rex-open FILE[:LINE]` by hand for those.

[[ -n "$REX_BLOCK" ]] || return 0

typeset -g _rex_open_pane="host={host}&block=$REX_BLOCK"

# ripgrep: {path}, {line}, {column}, and {host} are its own placeholders. A --hyperlink-format on
# the command line still wins, because it comes later.
rg() {
  command rg --hyperlink-format="rex-open://open{path}?line={line}&column={column}&$_rex_open_pane" "$@"
}

# delta ignores GIT_CONFIG_* (it reads git config itself) but takes link flags, so git's pager for
# this shell is delta with those flags. The link names the pane, so this cannot sit in the shared
# ~/.gitconfig. It covers git diff, log, and show. `git add -p` uses interactive.diffFilter, which
# this does not change. An existing GIT_PAGER stays.
if [[ -z "$GIT_PAGER" ]]; then
  export GIT_PAGER="delta --hyperlinks --hyperlinks-file-link-format='rex-open://open{path}?line={line}&$_rex_open_pane'"
fi
