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

# Make the async git cache settle: one prompt in each repo starts the
# background `git status`, then wait for its cache file to appear.
for d in clean dirty evil; do
  cd "$HOME/$d" || exit 1
  eval "$PROMPT_COMMAND"
  for _ in $(seq 50); do [[ -s $__sd_git_prompt_cache_file ]] && break; sleep 0.1; done
done

render() {  # $1 = exit status to simulate
  ( exit "$1" )
  eval "$PROMPT_COMMAND"
  local ps=$PS1
  (( raw )) && printf 'RAW %q\n' "$ps"
  ps=${ps//\\t/HH:MM:SS}
  ps=${ps//\\!/HIST}
  ps=${ps@P}
  ps=${ps//$'\001'/}
  ps=${ps//$'\002'/}
  printf '%s\n' "$ps"
}

for prompt in sd tc minimal; do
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
# The evil fixture's branch name runs `touch ~/PWNED` if a prompt ever
# executes it instead of printing it.
if [[ -e $HOME/PWNED ]]; then
  echo "FAIL: a branch name was executed by the prompt" >&2
  rm -rf -- "$SD_FIX"
  exit 1
fi
rm -rf -- "$SD_FIX"
