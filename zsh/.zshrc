# sd-dotfiles for zsh — the zsh twin of bash/.bash_rc. Same prompts, schemes,
# aliases, fzf setup and history model; the shared parts live in shell/ and
# fzf/fzf.sh, so the two shells cannot drift apart.
#
# ~/.zshrc needs only these two lines (install.sh adds them in a marked block):
#   export DOTFILES_DIR="${HOME}/.somyadashora/sd-dotfiles"
#   source "${DOTFILES_DIR}/zsh/.zshrc"

# DOTFILES_DIR normally comes from ~/.zshrc; derived from this file's own
# location when it does not, so a clone anywhere still works.
[[ -n ${DOTFILES_DIR:-} ]] || DOTFILES_DIR=${${(%):-%x}:A:h:h}
export DOTFILES_DIR

# PATH (Homebrew on macOS, ~/.local/bin, this repo's bin/), RIPGREP_CONFIG_PATH,
# PAGER — shared with bash.
source "$DOTFILES_DIR/shell/env.sh"

# Everything below is for an interactive shell. ~/.zshrc is only read by one,
# but a script may source this file for the PATH above.
[[ -o interactive ]] || return 0

# $EPOCHSECONDS for the prompt's git cache (no `date` fork per prompt).
zmodload zsh/datetime 2>/dev/null

# Emacs keys, explicitly: zsh picks vi mode by itself when $EDITOR or $VISUAL
# contains "vi" — and shell/env.sh exports EDITOR=nvim, so every zsh would
# otherwise start in vi mode with no pill. nvim-zsh is the way into vi mode.
bindkey -e

# Things bash does that zsh does not by default:
#   interactive_comments  `cmd  # note` on the command line is a comment
#   no_nomatch            an unmatched glob is passed through as typed, as in
#                         bash (curl https://x?a=1, scp host:*.log), instead
#                         of failing with "no matches found"
setopt interactive_comments no_nomatch
setopt no_beep

# Home / End / Delete / Ctrl+arrows: bash gets these from /etc/inputrc; plain
# zsh prints `~` for Delete. Both the normal- and application-mode sequences.
for __sd_km in emacs viins; do
  bindkey -M $__sd_km '^[[H'    beginning-of-line
  bindkey -M $__sd_km '^[OH'    beginning-of-line
  bindkey -M $__sd_km '^[[1~'   beginning-of-line
  bindkey -M $__sd_km '^[[F'    end-of-line
  bindkey -M $__sd_km '^[OF'    end-of-line
  bindkey -M $__sd_km '^[[4~'   end-of-line
  bindkey -M $__sd_km '^[[3~'   delete-char
  bindkey -M $__sd_km '^[[1;5C' forward-word
  bindkey -M $__sd_km '^[[1;5D' backward-word
done
unset __sd_km

# History — the same model as bash's: one file every shell appends to as each
# command is entered (INC_APPEND_HISTORY, bash's per-prompt `history -a`),
# which the fzf Ctrl+R widget searches across shells, while each shell's own
# list (up-arrow, !N) is never interleaved with the others (no SHARE_HISTORY).
# hist_ignore_space + hist_ignore_dups are bash's HISTCONTROL=ignoreboth.
HISTFILE=${HISTFILE:-$HOME/.zsh_history}
HISTSIZE=100000
SAVEHIST=200000
setopt inc_append_history hist_ignore_space hist_ignore_dups
unsetopt share_history

# Completion. Homebrew's site-functions (git, brew, rg, fd, …) go on fpath
# first. -i skips directories compaudit calls insecure instead of stopping
# the shell at a y/n question; the macOS installer fixes the permissions that
# cause that (group-writable Homebrew dirs on a multi-user Mac).
if [[ -n ${HOMEBREW_PREFIX:-} && -d $HOMEBREW_PREFIX/share/zsh/site-functions ]]; then
  fpath=("$HOMEBREW_PREFIX/share/zsh/site-functions" $fpath)
fi
autoload -Uz compinit
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/zsh" 2>/dev/null
compinit -i -d "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump-$ZSH_VERSION"
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
[[ -n ${LS_COLORS:-} ]] && zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"

# Setup fzf
# ---------
# A ~/.fzf git checkout keeps its binary there; package installs are on PATH.
__sd_path_append "$HOME/.fzf/bin"
# Key bindings (Ctrl+T / Alt+C; Ctrl+R is replaced below) + ** completion.
# `fzf --zsh` needs fzf 0.48+; older fzf ships the same scripts as files.
if (( ${+commands[fzf]} )); then
  if __sd_fzf_init=$(fzf --zsh 2>/dev/null); then
    eval "$__sd_fzf_init"
  else
    for __sd_fzf_dir in "$HOME/.fzf/shell" /usr/share/doc/fzf/examples \
        /usr/share/fzf "${PREFIX:-/usr}/share/fzf" \
        "${HOMEBREW_PREFIX:-/opt/homebrew}/opt/fzf/shell"; do
      if [[ -f $__sd_fzf_dir/key-bindings.zsh ]]; then
        source "$__sd_fzf_dir/key-bindings.zsh"
        [[ -f $__sd_fzf_dir/completion.zsh ]] && source "$__sd_fzf_dir/completion.zsh"
        break
      fi
    done
  fi
  unset __sd_fzf_init __sd_fzf_dir
fi

# fzf colors/layout/previews + fzf-git.sh, and the history-file Ctrl+R widget
source "$DOTFILES_DIR/fzf/fzf.zsh"

# zsh-abbrev-alias — the original that bash-abbrev-alias ports, same syntax:
# the abbrev-alias entries in shell/aliases.sh expand in place on space.
# Installed by the tool installers (macOS, Linux, Termux) into sd-tools.
__sd_abbrev="$HOME/.somyadashora/sd-tools/zsh-abbrev-alias/abbrev-alias.plugin.zsh"
[[ -f $__sd_abbrev ]] && source "$__sd_abbrev"
unset __sd_abbrev

source "$DOTFILES_DIR/zsh/.zsh_aliases"
source "$DOTFILES_DIR/zsh/.zsh_prompt"

# Startup prompt + color scheme for new shells (silenced). Change the prompt
# or scheme here, or per-shell with `prompt-sd <scheme>`, `prompt-zen <scheme>`
# and the rest.
prompt-zen kanagawa >/dev/null

# Fish-style suggestions and command-line highlighting. Found wherever the
# platform puts them: sd-tools (the Linux/Termux installers), Homebrew, the
# distro package (Debian/Ubuntu, then Arch). Each is optional.
# syntax-highlighting must be sourced LAST: it wraps every widget that exists
# when it loads, so anything bound after it is not highlighted.
__sd_zsh_plugin() {  # <name> — source the first copy found
  local dir
  for dir in "$HOME/.somyadashora/sd-tools/$1" \
      ${HOMEBREW_PREFIX:+"$HOMEBREW_PREFIX/share/$1"} \
      "/usr/share/$1" "/usr/share/zsh/plugins/$1" \
      ${PREFIX:+"$PREFIX/share/$1"}; do
    if [[ -f $dir/$1.zsh ]]; then
      source "$dir/$1.zsh"
      return 0
    fi
  done
  return 1
}
# Muted overlay grey, so a suggestion never reads as typed text.
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#6c7086'
__sd_zsh_plugin zsh-autosuggestions
__sd_zsh_plugin zsh-syntax-highlighting
unfunction __sd_zsh_plugin
true
