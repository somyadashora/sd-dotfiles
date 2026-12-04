# ──────────────────────────────────────────────────────────────────────────────
#  fzf for zsh — the shared config (fzf/fzf.sh) plus zsh's Ctrl+R widget.
#  Sourced from zsh/.zshrc after fzf's own key bindings are loaded, so the
#  bindkey below wins. bash's twin is fzf/fzf.bash.
# ──────────────────────────────────────────────────────────────────────────────

source "$DOTFILES_DIR/fzf/fzf.sh"

# Ctrl+R — search the history FILE, not this shell's in-memory list, which is
# the same split bash's widget makes: INC_APPEND_HISTORY (zsh/.zshrc) writes
# every command to $HISTFILE as it is entered, so this picker sees ALL shells'
# commands instantly, while each shell's own list (up-arrow, !N) stays its
# own — SHARE_HISTORY would interleave those, which is why it is off.
#
# The file is read with zsh's own `fc -R`, not sed/awk: zsh writes it
# metafied (non-ASCII bytes are escaped) and with `: <time>:0;` stamps under
# EXTENDED_HISTORY, and multi-line commands span lines. That happens in a
# subshell, on a fresh history list (`fc -p`, which writes nothing back), so
# this shell's own list is untouched. $history then iterates newest-first;
# (u) drops older duplicates, and NUL separators keep multi-line entries
# whole (--read0).
__sd_fzf_history_widget() {
  setopt localoptions pipefail no_aliases 2>/dev/null
  local histfile=${HISTFILE:-$HOME/.zsh_history} selected
  local -a picker
  picker=(fzf)
  # Same tmux popup as the other keybindings (FZF_TMUX_OPTS, word-split).
  if [[ -n $TMUX ]] && (( ${+commands[fzf-tmux]} )); then
    picker=(fzf-tmux ${=FZF_TMUX_OPTS})
  fi
  selected=$(
    {
      zmodload zsh/parameter 2>/dev/null
      fc -p /dev/null "${HISTSIZE:-100000}" 0
      fc -R "$histfile" 2>/dev/null
      print -rN -- "${(@u)${(@v)history}}"
    } |
      "${picker[@]}" --read0 --scheme=history --no-multi --query "$BUFFER" \
        --prompt='history ❯ ' --bind=ctrl-r:toggle-sort \
        --preview 'echo {}' --preview-window down:3:hidden:wrap
  )
  local ret=$?
  if (( ret == 0 )) && [[ -n $selected ]]; then
    BUFFER=$selected
    CURSOR=$#BUFFER
  fi
  zle reset-prompt
  return 0
}
if (( ${+commands[fzf]} )); then
  zle -N __sd_fzf_history_widget
  bindkey -M emacs '^R' __sd_fzf_history_widget
  bindkey -M viins '^R' __sd_fzf_history_widget
  bindkey -M vicmd '^R' __sd_fzf_history_widget
fi
