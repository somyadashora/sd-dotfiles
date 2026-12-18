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
# prompt-maximus reads the machine once. Read it now, so the main loop below
# compares what each shell COLLECTED (same machine, so it must match), with
# only the shell's version pinned; COLUMNS too, which zsh defaults to 80
# without a terminal and bash leaves unset.
__max_collect
__max_shell_ver=VER
COLUMNS=200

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
  [[ -z $RPROMPT ]] || print -r -- "RPROMPT ${(%)RPROMPT}"
}

# (not `prompt` as the loop variable: in zsh that is PROMPT itself)
# zen before maximus: an RPROMPT left behind by zen would show in its renders.
for layout in sd tc minimal zen maximus; do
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
# prompt-maximus at narrowing widths, on a fixed machine so every field it
# can leave out goes at a known width wherever this runs; MAXIMUS prints what
# was collected above, field by field.
printf 'MAXIMUS %s|%s|%s|%s|%s|%s|%s|%s\n' "$__max_os" "$__max_os_ver" "$__max_kernel" \
  "$__max_arch" "$__max_cpu" "$__max_cores" "$__max_ram" "$__max_shell_ver"
__max_os=Ubuntu __max_os_ver=24.04 __max_os_icon=$__tc_OS_UBUNTU __max_kernel='Linux 6.8.0'
__max_arch=x86_64 __max_cpu='AMD EPYC 7763' __max_cores='64 cores' __max_ram='256 GB'
prompt-maximus default >/dev/null
cd "$HOME/dirty" || exit 1
for COLUMNS in 80 68 53 50 47 40; do
  printf '### prompt=maximus COLUMNS=%s\n' "$COLUMNS"
  render 0
  printf 'left out: kernel=%s osver=%s cpu=%s hist=%s\n' \
    "$__max_no_kernel" "$__max_no_osver" "$__max_no_cpu" "$__max_no_hist"
done
# prompt-zen in a window too narrow for both sides: the branch moves left.
# "+1 *1 ?1 ❯ " and " main ^1" need 22 columns: 22 fits, 21 does not.
prompt-zen default >/dev/null
for COLUMNS in 80 30 22 21; do
  printf '### prompt=zen COLUMNS=%s\n' "$COLUMNS"
  render 0
done
COLUMNS=200
# The evil fixture's branch name runs `touch ~/PWNED` if a prompt ever
# executes it instead of printing it.
if [[ -e $HOME/PWNED ]]; then
  echo "FAIL: a branch name was executed by the prompt" >&2
  rm -rf -- "$SD_FIX"
  exit 1
fi
rm -rf -- "$SD_FIX"
