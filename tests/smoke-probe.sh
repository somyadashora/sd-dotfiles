# shellcheck shell=bash
# Sourced by tests/shell-smoke.sh inside an INTERACTIVE bash or zsh that has
# read the ~/.bashrc / ~/.zshrc install.sh wrote, so it sees exactly what a new
# terminal sees. Prints one "ok"/"FAIL" line per check and leaves stderr alone:
# the driver fails on anything a check writes there. bash 3.2 and zsh, so no
# arrays, no [[ =~ ]], no ${x@P}.

__smoke_say() {  # __smoke_say STATUS NAME — STATUS is the exit code of the check
  if [ "$1" = 0 ]; then printf 'ok    %s\n' "$2"; else printf 'FAIL  %s\n' "$2"; fi
}
__smoke_if() {  # __smoke_if NAME CMD... — ok when CMD succeeds
  local name=$1
  shift
  if "$@"; then __smoke_say 0 "$name"; else __smoke_say 1 "$name"; fi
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
__smoke_if "DOTFILES_DIR set by the rc block (${DOTFILES_DIR:-unset})" \
  test -f "${DOTFILES_DIR:-/nonexistent}/shell/env.sh"
case ":$PATH:" in *":$DOTFILES_DIR/bin:"*) __smoke_say 0 "repo bin/ on PATH" ;; *) __smoke_say 1 "repo bin/ on PATH" ;; esac
__smoke_if "HISTFILE set" test -n "${HISTFILE:-}"
__smoke_if "RIPGREP_CONFIG_PATH points at rg/ripgreprc" test -f "${RIPGREP_CONFIG_PATH:-/nonexistent}"
# EDITOR / VISUAL: the first of nvim, vim, vi that is installed.
__smoke_ed=""
for __smoke_e in nvim vim vi; do
  command -v "$__smoke_e" >/dev/null 2>&1 && { __smoke_ed=$__smoke_e; break; }
done
if [ -n "$__smoke_ed" ]; then
  case "${EDITOR:-}|${VISUAL:-}" in
    "$__smoke_ed|$__smoke_ed") __smoke_say 0 "EDITOR and VISUAL are $__smoke_ed" ;;
    *) __smoke_say 1 "EDITOR and VISUAL are $__smoke_ed (got: ${EDITOR:-unset} / ${VISUAL:-unset})" ;;
  esac
fi
# ...and zsh still starts in emacs keys, though "nvim" contains "vi".
if [ -n "${ZSH_VERSION:-}" ]; then
  case "$(bindkey -lL main 2>/dev/null)" in
    *emacs*) __smoke_say 0 "zsh starts in emacs keys (EDITOR=${EDITOR:-unset})" ;;
    *) __smoke_say 1 "zsh starts in emacs keys (got: $(bindkey -lL main 2>/dev/null))" ;;
  esac
fi

# A plain directory to sit in, so the prompt has a known path and no git work.
__smoke_dir="$HOME/smoke-dir"
mkdir -p "$__smoke_dir" && cd "$__smoke_dir" || __smoke_say 1 "cd into a test dir"

for __smoke_p in prompt-sd prompt-tc prompt-minimal prompt-maximus prompt-zen; do
  case "$(type "$__smoke_p" 2>/dev/null)" in
    *function*) __smoke_say 0 "$__smoke_p is a function" ;;
    *) __smoke_say 1 "$__smoke_p is a function"; continue ;;
  esac
  for __smoke_s in default catppuccin monokai-pro tokyonight material kanagawa cyberdream; do
    "$__smoke_p" "$__smoke_s" >/dev/null
    __smoke_prompt
    # prompt-zen draws no directory: there it is the ❯ that must be there.
    case "$__smoke_p:$__smoke_ps" in
      prompt-zen:*smoke-dir*) __smoke_say 1 "prompt-zen $__smoke_s leaves the cwd out (got: $__smoke_ps)" ;;
      prompt-zen:*❯*) __smoke_say 0 "prompt-zen $__smoke_s leaves the cwd out" ;;
      prompt-zen:*) __smoke_say 1 "prompt-zen $__smoke_s draws the ❯ (got: $__smoke_ps)" ;;
      *smoke-dir*) __smoke_say 0 "$__smoke_p $__smoke_s renders the cwd" ;;
      *) __smoke_say 1 "$__smoke_p $__smoke_s renders the cwd (got: $__smoke_ps)" ;;
    esac
  done
done
# prompt-zen draws no user name.
prompt-zen >/dev/null
__smoke_prompt
case "$__smoke_ps" in
  *"${__sd_tok_user:-?}"*) __smoke_say 1 "prompt-zen leaves the user out (got: $__smoke_ps)" ;;
  *) __smoke_say 0 "prompt-zen leaves the user out" ;;
esac
# prompt-tc names the shell that draws it.
if [ -n "${ZSH_VERSION:-}" ]; then __smoke_sh=zsh; else __smoke_sh=bash; fi
prompt-tc >/dev/null
__smoke_prompt
case "$__smoke_ps" in
  *"${__tc_SH:-?}  $__smoke_sh "*) __smoke_say 0 "prompt-tc names the shell ($__smoke_sh)" ;;
  *) __smoke_say 1 "prompt-tc names the shell ($__smoke_sh; got: $__smoke_ps)" ;;
esac
# prompt-maximus found the machine it is on: on macOS that is sw_vers and
# sysctl, on Linux /etc/os-release and /proc — and names the shell, with its
# version, the way prompt-tc does.
for __smoke_a in os:"${__max_os:-}" kernel:"${__max_kernel:-}" arch:"${__max_arch:-}" \
    cores:"${__max_cores:-}" ram:"${__max_ram:-}" shell:"${__max_shell_ver:-}"; do
  __smoke_if "prompt-maximus reads the ${__smoke_a%%:*} (${__smoke_a#*:})" test -n "${__smoke_a#*:}"
done
__smoke_note=${__max_cpu:-}
__smoke_say 0 "prompt-maximus CPU model: ${__smoke_note:-(none given; the pill is left out)}"
prompt-maximus >/dev/null
__smoke_prompt
case "$__smoke_ps" in
  *"${__tc_SH:-?}  $__smoke_sh ${__max_shell_ver:-?} "*) __smoke_say 0 "prompt-maximus names the shell ($__smoke_sh ${__max_shell_ver:-})" ;;
  *) __smoke_say 1 "prompt-maximus names the shell ($__smoke_sh; got: $__smoke_ps)" ;;
esac
# Switching a scheme also re-themes bat (and, when fzf.sh is loaded, fzf).
prompt-sd tokyonight >/dev/null
__smoke_if "a scheme switch exports BAT_THEME (${BAT_THEME:-unset})" test -n "${BAT_THEME:-}"
__smoke_if "FZF_DEFAULT_OPTS set by fzf.sh" test -n "${FZF_DEFAULT_OPTS:-}"

# The cheatsheet aliases: sed/awk/grep one-liners over repo files, which is
# exactly where GNU and BSD tools part ways. Each must print a real block and
# nothing that looks like a tool complaining.
for __smoke_a in tmux-cs git-cs fzf-cs rg-cs vim-cs herdr-cs rex-cs herdr-app-cs sofle-cs; do
  __smoke_out=$(eval "$__smoke_a" 2>&1)
  __smoke_n=$(printf '%s\n' "$__smoke_out" | wc -l | tr -d ' ')
  case "$__smoke_out" in
    *"sed:"*|*"awk:"*|*"grep:"*|*"not found"*|*"No such file"*|*"illegal"*|*"invalid"*)
      __smoke_say 1 "$__smoke_a ($(printf '%s\n' "$__smoke_out" | head -n 1))" ;;
    *) __smoke_if "$__smoke_a prints its block ($__smoke_n lines)" test "$__smoke_n" -ge 5 ;;
  esac
done
__smoke_if "ll (GNU --color or BSD -G, whichever ls this is)" eval 'll >/dev/null'

# git: install.sh included the alias and delta files from ~/.gitconfig.
__smoke_n=$(git config --global --get-all include.path 2>/dev/null | grep -c -e git-aliases.gitconfig -e delta.gitconfig)
__smoke_if ".gitconfig includes git-aliases + delta once each ($__smoke_n)" test "$__smoke_n" = 2
__smoke_n=$(git config --get-regexp '^alias\.' 2>/dev/null | wc -l | tr -d ' ')
__smoke_if "git aliases resolve ($__smoke_n)" test "$__smoke_n" -ge 5
# core.pager must work with or without delta installed (the fallback guard).
__smoke_out=$(printf 'pager-ok\n' | sh -c "$(git config --get core.pager)" 2>&1)
case "$__smoke_out" in *pager-ok*) __smoke_say 0 "core.pager runs (delta or its fallback)" ;;
  *) __smoke_say 1 "core.pager runs (got: $__smoke_out)" ;; esac

cd "$HOME" || true
unset __smoke_p __smoke_s __smoke_a __smoke_out __smoke_n __smoke_ps __smoke_dir __smoke_sh __smoke_note
echo "probe done"
