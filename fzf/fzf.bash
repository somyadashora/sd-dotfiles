# ──────────────────────────────────────────────────────────────────────────────
#  fzf for bash — the shared config (fzf/fzf.sh) plus bash's Ctrl+R widget.
#  Sourced from bash/.bash_rc after fzf's own key bindings are loaded, so the
#  bind below wins. zsh's twin is fzf/fzf.zsh.
# ──────────────────────────────────────────────────────────────────────────────

source "${DOTFILES_DIR:-$HOME/.somyadashora/sd-dotfiles}/fzf/fzf.sh"

# Ctrl+R — search the history FILE, not this shell's in-memory list.
# The prompt functions flush every command with `history -a` as it runs
# (see .bash_prompt/__sd_prompt_command), so this picker sees ALL shells'
# commands instantly — while each shell's in-memory history (up-arrow,
# !N) stays its own, never interleaved. Replaces the __fzf_history__
# binding installed by `eval "$(fzf --bash)"` — this file is sourced
# after that eval in .bash_rc, so our bind wins.
__sd_fzf_history_file() {
  local histfile=${HISTFILE:-$HOME/.bash_history} selected
  local picker=(fzf)
  # Same tmux popup as the other keybindings (FZF_TMUX_OPTS, word-split).
  if [[ -n $TMUX ]] && command -v fzf-tmux >/dev/null 2>&1; then
    picker=(fzf-tmux $FZF_TMUX_OPTS)
  fi
  selected=$(
    __sd_tac "$histfile" 2>/dev/null |
      grep -avE '^#[0-9]+$' |
      awk '!seen[$0]++' |
      "${picker[@]}" --scheme=history --no-multi --query "$READLINE_LINE" \
        --prompt='history ❯ ' --bind=ctrl-r:toggle-sort \
        --preview 'echo {}' --preview-window down:3:hidden:wrap
  ) || return
  READLINE_LINE=$selected
  READLINE_POINT=${#READLINE_LINE}
}
if [[ $- == *i* ]] && command -v fzf >/dev/null 2>&1; then
  bind -x '"\C-r": __sd_fzf_history_file'
fi
