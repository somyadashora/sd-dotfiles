# shellcheck shell=bash disable=SC2154  # prompt state comes from the sourced rc
# Render every prompt × scheme × directory × exit status the bash config can
# produce, one block per case, to stdout. Run it as an interactive shell so
# the rc file takes its interactive branches:
#
#   bash --norc --noprofile -i tests/render-prompts.bash [--raw] 2>/dev/null
#
# Output is the EXPANDED prompt (what the terminal receives) with bash's
# \001/\002 width markers removed and the clock / history number replaced by
# fixed tokens (and the shell's name by SHELL), so it can be diffed against
# tests/render-prompts.zsh — the two shells must draw the same bytes. --raw
# also prints the unexpanded PS1, which is what a bash-only refactor is checked
# against.
raw=0; [[ ${1:-} == --raw ]] && raw=1
DOTFILES_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export DOTFILES_DIR
# shellcheck source=fixture.sh
. "$DOTFILES_DIR/tests/fixture.sh"
HOSTNAME=testhost
unset CODESPACE_NAME
HISTFILE="$SD_FIX/bash_history"
source "$DOTFILES_DIR/bash/.bash_rc" >/dev/null 2>&1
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

# Make the async git cache settle: one prompt in each repo starts the
# background `git status`, then wait for its cache file to appear.
for d in clean dirty evil; do
  cd "$HOME/$d" || exit 1
  eval "$PROMPT_COMMAND"
  for _ in $(seq 50); do [[ -s $__sd_git_prompt_cache_file ]] && break; sleep 0.1; done
done

# prompt-zen's right side: zsh's RPROMPT, bash's zero-width block at the
# start of PS1 (ESC 7, CSI col G, the text, ESC 8). It is printed on a line of
# its own, the column checked here, so the two shells can still be compared.
zen_right() {
  local o='\[\e7\e[' rest col
  rp=''
  [[ $ps == "$o"* ]] || return 0
  rest=${ps#"$o"}
  col=${rest%%G*}
  rest=${rest#*G}
  rp=${rest%%'\e8\]'*}
  ps=${rest#*'\e8\]'}
  if (( col != COLUMNS - __sd_prompt_rvalue_width )); then
    echo "FAIL: zen right side at column $col, not $((COLUMNS - __sd_prompt_rvalue_width))" >&2
  fi
  rp=${rp@P}
}

render() {  # $1 = exit status to simulate
  ( exit "$1" )
  eval "$PROMPT_COMMAND"
  local ps=$PS1 rp
  (( raw )) && printf 'RAW %q\n' "$ps"
  zen_right
  ps=${ps//\\t/HH:MM:SS}
  ps=${ps//\\!/HIST}
  ps=${ps@P}
  ps=${ps//$'\001'/}
  ps=${ps//$'\002'/}
  printf '%s\n' "$ps"
  [[ -z $rp ]] || printf 'RPROMPT %s\n' "$rp"
}

# zen before maximus: an RPROMPT left behind by zen would show in its renders.
for prompt in sd tc minimal zen maximus; do
  for scheme in default catppuccin monokai-pro tokyonight material kanagawa cyberdream; do
    "prompt-$prompt" "$scheme" >/dev/null
    for d in clean dirty dirty/a/b/c/d/e plain evil; do
      cd "$HOME/$d" || exit 1
      for st in 0 1; do
        printf '### prompt=%s scheme=%s dir=%s status=%s\n' "$prompt" "$scheme" "$d" "$st"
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
