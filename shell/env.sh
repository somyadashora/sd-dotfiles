# shellcheck shell=bash
# ──────────────────────────────────────────────────────────────────────────────
#  Environment shared by bash and zsh
#
#  Sourced first by bash/.bash_rc and zsh/.zshrc, in every shell (interactive
#  or not), with DOTFILES_DIR already set. Only exports and PATH — nothing
#  here prints, binds keys or depends on a terminal.
# ──────────────────────────────────────────────────────────────────────────────

# One OS probe, exported so scripts and nvim (vim.env.SD_OS) can branch on it
# without re-running uname. Feature checks (`command -v X`) are still the rule
# for tools; this is for the few things that really are per-OS (paths).
case "$(uname -s 2>/dev/null)" in
  Darwin) SD_OS=macos ;;
  Linux)
    case "${PREFIX:-}" in
      */com.termux/*) SD_OS=termux ;;
      *) SD_OS=linux ;;
    esac
    ;;
  *) SD_OS=other ;;
esac
export SD_OS

# __sd_path_prepend DIR — put DIR at the front of PATH (ignored if it does not
# exist). If DIR is already on PATH, Linux leaves it where it is: a module
# system or the rc that sourced this one may have ordered PATH on purpose. On
# macOS it is MOVED to the front, because every login shell there runs
# path_helper from /etc/zprofile (zsh) / /etc/profile (bash), which puts
# /usr/bin ahead of everything inherited — so inside tmux, Apple's old bash,
# git and vim would win over Homebrew's unless the rc puts them back.
__sd_path_prepend() {
  [ -d "$1" ] || return 0
  local p=":$PATH:"
  if [[ "$p" == *":$1:"* ]]; then
    [ "$SD_OS" = macos ] || return 0
    while [[ "$p" == *":$1:"* ]]; do
      p=${p/":$1:"/:}
    done
  fi
  p=${p#:}
  p=${p%:}
  PATH="$1${p:+:$p}"
}

# __sd_path_append DIR — add DIR at the END of PATH if missing (low priority:
# never shadows a real tool).
__sd_path_append() {
  [ -d "$1" ] || return 0
  [[ ":$PATH:" == *":$1:"* ]] || PATH="${PATH:+$PATH:}$1"
}

# Homebrew on macOS: Apple Silicon (/opt/homebrew), then Intel (/usr/local).
# Done by hand rather than `eval "$(brew shellenv)"` — the same variables,
# without starting brew (a Ruby-backed bash script) in every new shell.
# macOS only: a Linuxbrew install keeps whatever its own rc line sets up.
for __sd_brew in /opt/homebrew /usr/local; do
  if [ "$SD_OS" = macos ] && [ -x "$__sd_brew/bin/brew" ]; then
    export HOMEBREW_PREFIX="$__sd_brew"
    export HOMEBREW_CELLAR="$__sd_brew/Cellar"
    if [ -d "$__sd_brew/Homebrew/.git" ] || [ -d "$__sd_brew/Homebrew/Library" ]; then
      export HOMEBREW_REPOSITORY="$__sd_brew/Homebrew"
    else
      export HOMEBREW_REPOSITORY="$__sd_brew"
    fi
    __sd_path_prepend "$__sd_brew/sbin"
    __sd_path_prepend "$__sd_brew/bin"
    # Trailing colon = "and the system default", the same trick brew uses.
    [[ ":${MANPATH:-}:" == *":$__sd_brew/share/man:"* ]] \
      || export MANPATH="$__sd_brew/share/man${MANPATH:+:$MANPATH}:"
    [[ ":${INFOPATH:-}:" == *":$__sd_brew/share/info:"* ]] \
      || export INFOPATH="$__sd_brew/share/info:${INFOPATH:-}"
    break
  fi
done
unset __sd_brew

# Tools installed by installers/install-*-tools.sh (slang-server on macOS;
# everything on a no-sudo Linux box) — early in PATH, which is what the Linux
# installer has always asked for. Most Linux ~/.profile files already put it
# there, in which case this is a no-op.
__sd_path_prepend "$HOME/.local/bin"
# Rex (the terminal) starts its terminals with its own bin dir — the `rex` CLI
# that rex/init.lua's popups and nvim's Alt+hjkl edge handoff run — at the
# front of PATH, and asks startup files that reorder PATH to put it back. The
# Homebrew move above is such a reorder, and another `rex` (Perl's Rex deploy
# tool) must not win in a Rex terminal.
if [ -n "${REX_BIN_DIR:-}" ]; then
  __sd_path_prepend "$REX_BIN_DIR"
fi
# This repo's own commands (watch-ps, …) — last, so they never shadow a tool.
__sd_path_append "$DOTFILES_DIR/bin"
export PATH

# ripgrep defaults (smart-case, -tsv type, catppuccin colors) — rg has no
# default config location, it only reads this env var
export RIPGREP_CONFIG_PATH="$DOTFILES_DIR/rg/ripgreprc"

# Editor — nvim, for everything that opens one: git commit / rebase -i, bash's
# Ctrl+X Ctrl+E and fc, less's v, crontab -e, herdr's prefix+e (scrollback),
# Claude Code's Ctrl+G. VISUAL as well, since git, less and bash read it
# first. The first of nvim / vim / vi that is installed (graceful degradation:
# an EDITOR that is not on PATH breaks every one of those); none of them, and
# whatever was set before stays. zsh would read "vi" in the name as a request
# for vi keys; .zshrc's explicit `bindkey -e` is what keeps emacs keys.
for __sd_ed in nvim vim vi; do
  if command -v "$__sd_ed" >/dev/null 2>&1; then
    export EDITOR="$__sd_ed" VISUAL="$__sd_ed"
    break
  fi
done
unset __sd_ed

# Pager — delta only where it exists: a PAGER that is not on PATH breaks man,
# git's fallback and anything else that pages (graceful-degradation rule).
command -v delta >/dev/null 2>&1 && export PAGER=delta

# BSD ls (macOS) colors only when asked; GNU ls ignores this.
[ "$SD_OS" = macos ] && export CLICOLOR=1
true
