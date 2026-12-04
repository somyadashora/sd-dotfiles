# Render every prompt × scheme × directory × exit status the zsh config can
# produce, in exactly the format tests/render-prompts.bash prints, so the two
# can be compared byte for byte:
#
#   zsh -f -i tests/render-prompts.zsh 2>/dev/null > zsh.txt
#   bash --norc --noprofile -i tests/render-prompts.bash 2>/dev/null > bash.txt
#   cmp bash.txt zsh.txt
#
# The prompt is expanded with ${(%)…} (what zsh draws; the %{ %} width markers
# vanish), with the clock and history number replaced by the same fixed tokens
# as the bash side.
DOTFILES_DIR=${${(%):-%x}:A:h:h}
export DOTFILES_DIR
. "$DOTFILES_DIR/tests/fixture.sh"
HOST=testhost
unset HOSTNAME CODESPACE_NAME
HISTFILE="$SD_FIX/zsh_history"
source "$DOTFILES_DIR/zsh/.zshrc" >/dev/null 2>&1
# prompt-tc names the shell drawing it — the one intended difference between
# the two renders. tests/smoke-probe.sh checks each shell shows its own name.
__sd_tok_shell=SHELL

# Make the async git cache settle, as the bash side does.
for d in clean dirty evil; do
  cd "$HOME/$d" || exit 1
  __sd_zsh_precmd
  for _ in {1..50}; do [[ -s $__sd_git_prompt_cache_file ]] && break; sleep 0.1; done
done

render() {  # $1 = exit status to simulate
  ( exit "$1" )
  __sd_zsh_precmd
  local ps=$PROMPT
  ps=${ps//'%D{%H:%M:%S}'/HH:MM:SS}
  ps=${ps//'%!'/HIST}
  print -r -- "${(%)ps}"
}

# (not `prompt` as the loop variable: in zsh that is PROMPT itself)
for layout in sd tc minimal; do
  for scheme in default catppuccin monokai-pro tokyonight material kanagawa cyberdream; do
    "prompt-$layout" "$scheme" >/dev/null
    for d in clean dirty dirty/a/b/c/d/e plain evil; do
      cd "$HOME/$d" || exit 1
      for st in 0 1; do
        printf '### prompt=%s scheme=%s dir=%s status=%s\n' "$layout" "$scheme" "$d" "$st"
        render "$st"
      done
    done
    printf 'BAT_THEME=%s\n' "$BAT_THEME"
    printf 'FZF_DEFAULT_OPTS=%s\n' "$FZF_DEFAULT_OPTS"
  done
done
# The evil fixture's branch name runs `touch ~/PWNED` if a prompt ever
# executes it instead of printing it.
if [[ -e $HOME/PWNED ]]; then
  echo "FAIL: a branch name was executed by the prompt" >&2
  rm -rf -- "$SD_FIX"
  exit 1
fi
rm -rf -- "$SD_FIX"
