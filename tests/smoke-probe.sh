# shellcheck shell=bash
# Sourced by tests/shell-smoke.sh inside an INTERACTIVE bash or zsh that has
# read the ~/.bashrc / ~/.zshrc install.sh wrote, so it sees exactly what a new
# terminal sees. Prints one "ok"/"FAIL" line per check and leaves stderr alone:
# the driver fails on anything a check writes there. bash 3.2 and zsh, so no
# arrays, no [[ =~ ]], no ${x@P}.

__smoke_say() {  # __smoke_say STATUS NAME — STATUS is the exit code of the check
  if [ "$1" = 0 ]; then printf 'ok    %s\n' "$2"; else printf 'FAIL  %s\n' "$2"; fi
}

# Run every prompt hook the way the shell would before drawing a prompt, and
# leave the prompt string in __smoke_ps.
__smoke_prompt() {
  if [ -n "${ZSH_VERSION:-}" ]; then
    local f
    # shellcheck disable=SC2154  # zsh's own array
    for f in $precmd_functions; do "$f"; done
    __smoke_ps=$PROMPT
  else
    eval "$PROMPT_COMMAND"
    __smoke_ps=$PS1
  fi
}

case $- in *i*) __smoke_say 0 "interactive shell" ;; *) __smoke_say 1 "interactive shell" ;; esac
[ -n "${DOTFILES_DIR:-}" ] && [ -f "$DOTFILES_DIR/shell/env.sh" ]
__smoke_say $? "DOTFILES_DIR set by the rc block (${DOTFILES_DIR:-unset})"
case ":$PATH:" in *":$DOTFILES_DIR/bin:"*) __smoke_say 0 "repo bin/ on PATH" ;; *) __smoke_say 1 "repo bin/ on PATH" ;; esac
[ -n "${HISTFILE:-}" ]; __smoke_say $? "HISTFILE set"
[ -n "${RIPGREP_CONFIG_PATH:-}" ] && [ -f "$RIPGREP_CONFIG_PATH" ]; __smoke_say $? "RIPGREP_CONFIG_PATH points at rg/ripgreprc"

# A plain directory to sit in, so the prompt has a known path and no git work.
__smoke_dir="$HOME/smoke-dir"
mkdir -p "$__smoke_dir" && cd "$__smoke_dir" || __smoke_say 1 "cd into a test dir"

for __smoke_p in prompt-sd prompt-tc prompt-minimal; do
  case "$(type "$__smoke_p" 2>/dev/null)" in
    *function*) __smoke_say 0 "$__smoke_p is a function" ;;
    *) __smoke_say 1 "$__smoke_p is a function"; continue ;;
  esac
  for __smoke_s in default catppuccin monokai-pro tokyonight material kanagawa cyberdream; do
    "$__smoke_p" "$__smoke_s" >/dev/null
    __smoke_prompt
    case "$__smoke_ps" in
      *smoke-dir*) __smoke_say 0 "$__smoke_p $__smoke_s renders the cwd" ;;
      *) __smoke_say 1 "$__smoke_p $__smoke_s renders the cwd (got: $__smoke_ps)" ;;
    esac
  done
done
# Switching a scheme also re-themes bat (and, when fzf.sh is loaded, fzf).
prompt-sd tokyonight >/dev/null
[ -n "${BAT_THEME:-}" ]; __smoke_say $? "a scheme switch exports BAT_THEME (${BAT_THEME:-unset})"
[ -n "${FZF_DEFAULT_OPTS:-}" ]; __smoke_say $? "FZF_DEFAULT_OPTS set by fzf.sh"

# The cheatsheet aliases: sed/awk/grep one-liners over repo files, which is
# exactly where GNU and BSD tools part ways. Each must print a real block and
# nothing that looks like a tool complaining.
for __smoke_a in tmux-cs git-cs fzf-cs rg-cs vim-cs herdr-cs sofle-cs; do
  __smoke_out=$(eval "$__smoke_a" 2>&1)
  __smoke_n=$(printf '%s\n' "$__smoke_out" | wc -l | tr -d ' ')
  case "$__smoke_out" in
    *"sed:"*|*"awk:"*|*"grep:"*|*"not found"*|*"No such file"*|*"illegal"*|*"invalid"*)
      __smoke_say 1 "$__smoke_a ($(printf '%s\n' "$__smoke_out" | head -n 1))" ;;
    *) [ "$__smoke_n" -ge 5 ]; __smoke_say $? "$__smoke_a prints its block ($__smoke_n lines)" ;;
  esac
done
eval ll >/dev/null; __smoke_say $? "ll (GNU --color or BSD -G, whichever ls this is)"

# git: install.sh included the alias and delta files from ~/.gitconfig.
__smoke_n=$(git config --global --get-all include.path 2>/dev/null | grep -c -e git-aliases.gitconfig -e delta.gitconfig)
[ "$__smoke_n" = 2 ]; __smoke_say $? ".gitconfig includes git-aliases + delta once each ($__smoke_n)"
__smoke_n=$(git config --get-regexp '^alias\.' 2>/dev/null | wc -l | tr -d ' ')
[ "$__smoke_n" -ge 5 ]; __smoke_say $? "git aliases resolve ($__smoke_n)"
# core.pager must work with or without delta installed (the fallback guard).
__smoke_out=$(printf 'pager-ok\n' | sh -c "$(git config --get core.pager)" 2>&1)
case "$__smoke_out" in *pager-ok*) __smoke_say 0 "core.pager runs (delta or its fallback)" ;;
  *) __smoke_say 1 "core.pager runs (got: $__smoke_out)" ;; esac

cd "$HOME" || true
unset __smoke_p __smoke_s __smoke_a __smoke_out __smoke_n __smoke_ps __smoke_dir
echo "probe done"
